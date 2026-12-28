# The models of BrewingFormulas a session brews with, chosen by an undoable command.

"""
    MODEL_CHOICES

The models of BrewingFormulas a session can brew with, by kind, the first being the
default (see `DEFAULT_MODELS`): `bitterness` (Tinseth, Rager), `color` (Morey, Daniels,
Mosher, Druey-Daniels, Druey-Noonan), `abv` (Balling, simple) and `gravity` (the
equivalence between sugar content and specific gravity).
"""
const MODEL_CHOICES = (
    bitterness = Any[Tinseth(), Rager()],
    color = Any[Morey(), Daniels(), Mosher(), DrueyDaniels(), DrueyNoonan()],
    abv = Any[Balling(), SimpleABV()],
    gravity = Any[SugarGravityQuad(), SugarGravity()])

# the supertype of the models of each kind
const _MODEL_TYPES = (bitterness = BitternessModel, color = ColorModel, abv = ABVModel,
                      gravity = Union{SugarGravity, SugarGravityQuad}, refractometer = RefractometerModel)

"""
    SetModels(models::NamedTuple)

Brews the session with the `models` of BrewingFormulas (overriding `DEFAULT_MODELS`; see
[`MODEL_CHOICES`](@ref)), e.g. `SetModels((bitterness = Rager(),))`. The models are not part
of the quiver, but of the session: the whole quiver is brewed again with them. Reverted by
its [`Inverse`](@ref).
"""
struct SetModels{M <: NamedTuple} <: EditCommand
    models::M
end

_model_name(m) = string(nameof(typeof(m)))

# the texts of the choices of each kind, and the labels of the kinds (concrete data, made
# once: the WebAssembly build cannot read the type of a value at run time)
const _MODEL_TEXTS = Pair{Symbol, Vector{String}}[k => String[_model_name(m) for m in ms]
                                                  for (k, ms) in pairs(MODEL_CHOICES)]
const _MODEL_LABELS = (bitterness = "bitterness", color = "color", abv = "alcohol",
                       gravity = "sugar and gravity")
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
            return SetModels(merge(s.models, NamedTuple{($k,)}(($m,))))))
    end
    for kind in keys(MODEL_CHOICES)                     # the field read by its name, not by a
        k = QuoteNode(kind)                             # symbol known only at run time
        push!(chosen_body.args, :(kind === $k && return _model_index($k, models.$kind)))
    end
    @eval function _model_index(kind::Symbol, m)
        $index_body
        return 0
    end
    @eval function _model_command(s::Session, kind::Symbol, i::Int)
        $set_body
        return nothing
    end
    @eval function _chosen_model(models::NamedTuple, kind::Symbol)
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

In the WebAssembly build a session brews with the default models, so the window shows those,
and `SetModels` is refused there.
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
describe(c::SetModels) = isempty(c.models) ? "Use the default models" :
    "Use the models " * join(("$k $(_model_name(m))" for (k, m) in pairs(c.models)), ", ")
function validate(c::SetModels, q::Quiver)
    for (k, m) in pairs(c.models)
        haskey(_MODEL_TYPES, k) || _refuse(c, "there are no models of $k: " * join(keys(_MODEL_TYPES), ", "))
        m isa _MODEL_TYPES[k] || _refuse(c, "$(_model_name(m)) is not a model of $k")
    end
end
affected(::SetModels, ::Quiver) = AllNodes()
revert_record(c::SetModels, q::Quiver) =
    throw(ArgumentError("the models are those of a session: apply SetModels to a session"))
_revert_record(s::Session, c::SetModels) = Inverse(SetModels(s.models))
perform!(s, c::SetModels) = (s.models = c.models; nothing)

"""
    models_in_use(s::Session)

The models the session brews with: `DEFAULT_MODELS` with those of the session.
"""
models_in_use(s::Session) = merge(DEFAULT_MODELS, s.models)

# the models the session brews with, and its brew (when brewed): read through these, so that
# the WebAssembly build, which brews with the default models, gives them concrete types
_models(s::Session) = models_in_use(s)
_res(s::Session) = s.result::BrewResult

"""
    set_model(s::Session, kind, model) -> SetModels
    set_model(s::Session, kind, i::Int) -> SetModels

The command that brews the session with `model` for `kind` (e.g. `:bitterness`), keeping its
other models. Given an index, the choice `i` of that kind, as [`model_choices`](@ref) lists
them, which is what a models window has.
"""
set_model(s::Session, kind::Symbol, model) = SetModels(merge(s.models, NamedTuple{(kind,)}((model,))))
function set_model(s::Session, kind::Symbol, i::Int)
    cmd = _model_command(s, kind, i)
    if cmd === nothing
        n = _model_count(kind)
        n == 0 && _fail(() -> "there are no models of $kind: " * join(keys(MODEL_CHOICES), ", "))
        _fail(() -> "$kind has $n choices of models, not $i")
    end
    return cmd
end
