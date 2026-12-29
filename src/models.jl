# The models of BrewingFormulas a session brews with, chosen by an undoable command.

"""
    MODEL_CHOICES

The models of BrewingFormulas a session can brew with, by kind, the first being the
default (see `DEFAULT_MODELS`): `bitterness` (Tinseth, Rager), `color` (Morey, Daniels,
Mosher, Druey-Daniels, Druey-Noonan), `abv` (Balling, simple), `gravity` (the
equivalence between sugar content and specific gravity) and `refractometer` (Terrill's
cubic and linear fits, for the final gravity from refractometer readings: see
[`refractometer`](@ref)).
"""
const MODEL_CHOICES = (
    bitterness = Any[Tinseth(), Rager()],
    color = Any[Morey(), Daniels(), Mosher(), DrueyDaniels(), DrueyNoonan()],
    abv = Any[Balling(), SimpleABV()],
    gravity = Any[SugarGravityQuad(), SugarGravity()],
    refractometer = Any[TerrillCubic(), TerrillLinear()])

# the supertype of the models of each kind
const _MODEL_TYPES = (bitterness = BitternessModel, color = ColorModel, abv = ABVModel,
                      gravity = BrewQuiver.GravityModel, refractometer = RefractometerModel)

"""
    SetModels(models::Models)
    SetModels(models::NamedTuple)

Brews the session with the `models` of BrewingFormulas: a `Models` of BrewQuiver, or a
NamedTuple overriding `DEFAULT_MODELS` (see [`MODEL_CHOICES`](@ref)), e.g.
`SetModels((bitterness = Rager(),))`. The models are not part of the quiver, but of the
session: the whole quiver is brewed again with them. Reverted by its [`Inverse`](@ref).
A NamedTuple with a kind that has no models, or a model of another kind, is refused with an
`ArgumentError`.
"""
struct SetModels <: EditCommand
    models::Models
end
function SetModels(m::NamedTuple)
    for (k, x) in pairs(m)
        haskey(_MODEL_TYPES, k) || _fail(() -> "there are no models of $k: " * join(keys(_MODEL_TYPES), ", "))
        x isa _MODEL_TYPES[k] || _fail(() -> "$(_model_name(x)) is not a model of $k")
    end
    return SetModels(Models(m))
end
Base.:(==)(a::SetModels, b::SetModels) = a.models == b.models

# the name of a model (of BrewingFormulas' `model_name`), or of the type of a value that is
# not a model, for the messages that refuse it
_model_name(m) = applicable(model_name, m) ? model_name(m) : string(nameof(typeof(m)))

# the texts of the choices of each kind, and the labels of the kinds (concrete data, made
# once: the WebAssembly build cannot read the type of a value at run time)
const _MODEL_TEXTS = Pair{Symbol, Vector{String}}[k => String[_model_name(m) for m in ms]
                                                  for (k, ms) in pairs(MODEL_CHOICES)]
const _MODEL_LABELS = (bitterness = "bitterness", color = "color", abv = "alcohol",
                       gravity = "sugar and gravity", refractometer = "refractometer")
const _MODEL_LABEL_LIST = Pair{Symbol, String}[k => String(getfield(_MODEL_LABELS, k))
                                               for k in keys(MODEL_CHOICES)]

# the closed sets of the choices of models: the index of the model `m` among the choices of
# `kind` (0 if it is not one), and the command that chooses the model `i` of `kind`
# (`nothing` if there is none), each branch with a model of its own concrete type
let index_body = Expr(:block), set_body = Expr(:block), chosen_body = Expr(:block)
    for (kind, choices) in pairs(MODEL_CHOICES), (i, m) in enumerate(choices)
        k = QuoteNode(kind)
        push!(index_body.args, :(kind === $k && m isa $(typeof(m)) && return $i))
        push!(set_body.args, :(kind === $k && i == $i &&
            return SetModels(_with_model(s.models, $k, $m))))
    end
    for kind in keys(MODEL_CHOICES)                     # the field read by its name, not by a
        k = QuoteNode(kind)                             # symbol known only at run time
        push!(chosen_body.args, :(kind === $k && return _model_index($k, models.$kind)))
    end
    # (inlined: `m` is read from a field of an abstract type of `Models`)
    @eval @inline function _model_index(kind::Symbol, m)
        $index_body
        return 0
    end
    @eval function _model_command(s::Session, kind::Symbol, i::Int)
        $set_body
        return nothing
    end
    @eval function _chosen_model(models::Models, kind::Symbol)
        $chosen_body
        return 0
    end
end
_model_count(kind::Symbol) = (i = findfirst(p -> p.first === kind, _MODEL_TEXTS);
                              i === nothing ? 0 : length(_MODEL_TEXTS[i].second))

"""
    ModelChoice(kind, label, choices, chosen)

The choices of models of one `kind` for a models window: the `kind` (e.g. `:bitterness`),
its `label` (e.g. `"bitterness"`), the names of its `choices` (e.g. `["Tinseth", "Rager"]`)
and the index of the one `chosen`. See [`model_choices`](@ref).
"""
struct ModelChoice
    kind::Symbol
    label::String
    choices::Vector{String}
    chosen::Int
end
Base.:(==)(a::ModelChoice, b::ModelChoice) =
    a.kind === b.kind && a.label == b.label && a.choices == b.choices && a.chosen == b.chosen

"""
    model_choices(s::Session)

The models a session can brew with, as the data of a window: a [`ModelChoice`](@ref) for
each kind, with the names of its choices and the index of the one in use (see
[`models_in_use`](@ref)). [`set_model`](@ref) takes that index.
"""
function model_choices(s::Session)
    in_use = models_in_use(s)
    out = ModelChoice[]
    for j in eachindex(_MODEL_TEXTS)
        kind, texts = _MODEL_TEXTS[j]
        push!(out, ModelChoice(kind, _MODEL_LABEL_LIST[j].second, copy(texts),
                               _chosen_model(in_use, kind)))
    end
    return out
end
# the models other than the defaults, named through the closed sets of the models of
# BrewQuiver (WebAssembly)
function describe(c::SetModels)
    m, d = c.models, DEFAULT_MODELS
    parts = String[]
    BrewQuiver._on_gravity(x -> x == d.gravity, m.gravity) ||
        push!(parts, "gravity " * BrewQuiver._on_gravity(model_name, m.gravity))
    BrewQuiver._on_bitterness(x -> x == d.bitterness, m.bitterness) ||
        push!(parts, "bitterness " * BrewQuiver._on_bitterness(model_name, m.bitterness))
    BrewQuiver._on_color(x -> x == d.color, m.color) ||
        push!(parts, "color " * BrewQuiver._on_color(model_name, m.color))
    BrewQuiver._on_abv(x -> x == d.abv, m.abv) ||
        push!(parts, "abv " * BrewQuiver._on_abv(model_name, m.abv))
    BrewQuiver._on_refractometer(x -> x == d.refractometer, m.refractometer) ||
        push!(parts, "refractometer " * BrewQuiver._on_refractometer(model_name, m.refractometer))
    return isempty(parts) ? "Use the default models" : "Use the models " * join(parts, ", ")
end
validate(c::SetModels, q::Quiver) = nothing
affected(::SetModels, ::Quiver) = AllNodes()
revert_record(c::SetModels, q::Quiver) =
    throw(ArgumentError("the models are those of a session: apply SetModels to a session"))
_revert_record(s::Session, c::SetModels) = Inverse(SetModels(s.models))
perform!(s, c::SetModels) = (s.models = c.models; nothing)

"""
    models_in_use(s::Session) -> Models

The models the session brews with (the same as [`models`](@ref)).
"""
models_in_use(s::Session) = s.models

# the models the session brews with, and its brew (when brewed)
_models(s::Session) = s.models
_res(s::Session) = s.result::BrewResult

"""
    set_model(s::Session, kind, model) -> SetModels
    set_model(s::Session, kind, i::Int) -> SetModels

The command that brews the session with `model` for `kind` (e.g. `:bitterness`), keeping its
other models. Given an index, the choice `i` of that kind, as [`model_choices`](@ref) lists
them, which is what a models window has.
"""
function set_model(s::Session, kind::Symbol, model)
    haskey(_MODEL_TYPES, kind) || _fail(() -> "there are no models of $kind: " * join(keys(_MODEL_TYPES), ", "))
    model isa _MODEL_TYPES[kind] || _fail(() -> "$(_model_name(model)) is not a model of $kind")
    return SetModels(_with_model(s.models, kind, model))
end

# the models `ms` with `m` for `kind`
function _with_model(ms::Models, kind::Symbol, m)
    kind === :gravity && return Models(m, ms.bitterness, ms.color, ms.abv, ms.refractometer)
    kind === :bitterness && return Models(ms.gravity, m, ms.color, ms.abv, ms.refractometer)
    kind === :color && return Models(ms.gravity, ms.bitterness, m, ms.abv, ms.refractometer)
    kind === :abv && return Models(ms.gravity, ms.bitterness, ms.color, m, ms.refractometer)
    kind === :refractometer && return Models(ms.gravity, ms.bitterness, ms.color, ms.abv, m)
    _fail(() -> "there are no models of $kind: " * join(keys(_MODEL_TYPES), ", "))
end

# the models as the NamedTuple that `solve!` takes, of one concrete type whatever the models
# in it (WebAssembly)
_model_tuple(ms::Models) = NamedTuple{(:gravity, :bitterness, :color, :abv, :refractometer),
    Tuple{GravityModel, BitternessModel, ColorModel, ABVModel, RefractometerModel}}(
    (ms.gravity, ms.bitterness, ms.color, ms.abv, ms.refractometer))
function set_model(s::Session, kind::Symbol, i::Int)
    cmd = _model_command(s, kind, i)
    if cmd === nothing
        n = _model_count(kind)
        n == 0 && _fail(() -> "there are no models of $kind: " * join(keys(MODEL_CHOICES), ", "))
        _fail(() -> "$kind has $n choices of models, not $i")
    end
    return cmd
end
