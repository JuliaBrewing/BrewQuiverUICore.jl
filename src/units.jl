# Preferred units: in which unit each kind of quantity is shown, and read when typed without
# one; per role (the masses of malts, of hops, ...), kept in a configuration file shared by
# the frontends.

"""
    with_unit(p::UnitPreferences, role, unit)

The preferences `p` with `unit` for `role` (one of its [`UNIT_CHOICES`](@ref), or `:auto`
where it is one).
"""
function with_unit(p::UnitPreferences, role::Symbol, u)
    role in keys(UNIT_CHOICES) ||       # (not `haskey`, which the WebAssembly build can't compile)
        _fail(() -> "$(repr(role)) is not a role of units: " * join(keys(UNIT_CHOICES), ", "))
    i = _choice_index(role, u)
    i == 0 && _fail(() -> "$u is not a unit for $role: " * join(_unit_name.(UNIT_CHOICES[role]), ", "))
    index = copy(p.index)
    index[role] = i
    return UnitPreferences(index)
end

_unit_name(u::Unitful.Units) = unit_symbol(u)
_unit_name(::Symbol) = "auto"

"""
    with_unit(p::UnitPreferences, role, index::Int)

The preferences `p` with the choice `index` of `role`, counted in its
[`UNIT_CHOICES`](@ref) as [`unit_choices`](@ref) lists them (e.g. the choice of a menu).
"""
function with_unit(p::UnitPreferences, role::Symbol, i::Int)
    n = _choice_count(role)
    n == 0 && _fail(() -> "$(repr(role)) is not a role of units: " * join(keys(UNIT_CHOICES), ", "))
    1 <= i <= n || _fail(() -> "$role has $n choices of units, not $i")
    index = copy(p.index)
    index[role] = i
    return UnitPreferences(index)
end

"""
    UnitChoice

A role of units as a units window shows it (see [`unit_choices`](@ref)): `role` (e.g.
`:hop`), `label` (e.g. `"hops"`), the texts of its `choices` (e.g. `["g", "mg", "kg", "oz",
"lb"]`, `"auto"` for the unit by size) and the index of the one `chosen`.
"""
struct UnitChoice
    role::Symbol
    label::String
    choices::Vector{String}
    chosen::Int
end
Base.:(==)(a::UnitChoice, b::UnitChoice) =
    a.role === b.role && a.label == b.label && a.choices == b.choices && a.chosen == b.chosen

# the texts of the choices of each role, and the labels of the roles (concrete data, made
# once: the WebAssembly build can't print the units)
const _UNIT_TEXTS = Pair{Symbol, Vector{String}}[r => String[_unit_name(u) for u in cs]
                                                for (r, cs) in pairs(UNIT_CHOICES)]
const _ROLE_LABELS = (fermentable = "malts and sugars", hop = "hops", culture = "yeast",
    agent = "salts and acids", mass = "other masses", volume = "volumes",
    temperature = "temperatures", gravity = "gravities", color = "colors",
    absorption = "absorption", rate = "rates")
const _ROLE_LABEL_LIST = Pair{Symbol, String}[r => String(getfield(_ROLE_LABELS, r)) for r in keys(UNIT_CHOICES)]

function _choice_count(role::Symbol)
    for (r, texts) in _UNIT_TEXTS
        r === role && return length(texts)
    end
    return 0
end

"""
    unit_choices(p::UnitPreferences) -> Vector{UnitChoice}
    unit_choices(s::Session)

The roles of units with their choices and the one chosen in `p` (or in the
[`units`](@ref) of `s`), in the order of [`UNIT_CHOICES`](@ref): the data of a units window.
Change one with [`with_unit`](@ref)`(p, role, index)` and [`set_units!`](@ref).
"""
function unit_choices(p::UnitPreferences)
    out = UnitChoice[]
    for k in eachindex(_UNIT_TEXTS)
        r, texts = _UNIT_TEXTS[k]
        push!(out, UnitChoice(r, _ROLE_LABEL_LIST[k].second, copy(texts), p.index[r]))
    end
    return out
end

# the closed sets of the choices of units: the index of the unit `u` among the choices of
# `role` (0 if it is not one), and `f(x, unit)` for the choice `i` of `role`, each branch
# with a unit of its own concrete type (`:auto` for the choice of the unit by the size)
let index_body = Expr(:block), on_body = Expr(:block)
    for (role, choices) in pairs(UNIT_CHOICES), (i, u) in enumerate(choices)
        c = u isa Symbol ? QuoteNode(u) : u
        push!(index_body.args, :(role === $(QuoteNode(role)) && _same_unit(u, $c) && return $i))
        push!(on_body.args, :(role === $(QuoteNode(role)) && i == $i && return f(x, $c)))
    end
    @eval function _choice_index(role::Symbol, u)
        $index_body
        return 0
    end
    @eval function _on_choice(f, x, role::Symbol, i::Int)
        $on_body
        return f(x, :auto)
    end
end
_same_unit(a::Symbol, b::Symbol) = a === b
_same_unit(a::Unitful.Units, b::Unitful.Units) = a == b
_same_unit(a, b) = false

# ---------------------------------------------------------------------------------------
# roles

"""
    unit_role(x) -> Union{Symbol, Nothing}
    unit_role(ingredient) -> Symbol

The role of a quantity by its dimension or unit (`:mass`, `:volume`, `:temperature`,
`:gravity`, `:color`, `:absorption`, `:rate`), or `nothing` for those shown in their own
unit (times, bitterness, concentrations, ...); or the role of the amounts of an ingredient
(`:fermentable`, `:hop`, `:culture`, `:agent`).
"""
unit_role(x::Unitful.Quantity) = unit_role(unit(x))
function unit_role(u::Unitful.Units)
    d = dimension(u)
    d == dimension(u"kg") && return :mass
    d == dimension(u"L") && return :volume
    d == dimension(u"K") && return :temperature
    (u == u"sg" || d == dimension(u"°P")) && return :gravity
    d == dimension(u"SRM") && return :color
    d == dimension(u"L/kg") && return :absorption
    d == dimension(u"L/hr") && return :rate
    return nothing
end
unit_role(::Fermentable) = :fermentable
unit_role(::Hop) = :hop
unit_role(::Culture) = :culture
unit_role(::Union{Salt, Acid}) = :agent
unit_role(x) = nothing

"""
    amount_role(contents) -> Union{Symbol, Nothing}

The role of the amount of a lot (see [`unit_role`](@ref)): that of its ingredient for a lot
of one, `:agent` for a salt or an acid dissolved, else `nothing`.
"""
function amount_role(c::Contents)
    length(c.solids) == 1 && return BrewQuiver._on_solid(_amount_role, only(c.solids))
    isempty(c.solids) && iszero(c.liquid.water) && return :agent
    return nothing
end
_amount_role(p::Addition)::Union{Nothing, Symbol} = unit_role(p.ingredient)
_amount_role(p)::Union{Nothing, Symbol} = nothing

"""
    preferred_unit(p::UnitPreferences, role, x = nothing)

The unit `x` (a quantity of `role`) is shown in by the preferences `p`: the unit of the
role, or for `:auto` the [`display_unit`](@ref) of `x` (or kg, L when there is no `x`).
`nothing` when there is no role, or when the role's unit does not fit `x` (e.g. a count).
"""
function preferred_unit(p::UnitPreferences, role, x = nothing)
    role === nothing && return x isa Unitful.Quantity ? display_unit(x) : nothing
    u = p[role]
    u === :auto && return x isa Unitful.Quantity ? display_unit(x) : UNIT_CHOICES[role][2]
    x isa Unitful.Quantity && !_fits(x, u) && return display_unit(x)
    return u
end

# whether `x` can be shown in `u` (gravities through an equivalence)
_fits(x, u) = dimension(x) == dimension(u) || (unit_role(x) === :gravity && unit_role(u) === :gravity)

# ---------------------------------------------------------------------------------------
# formatting and parsing with preferences

# `x` in the unit `u`, converting gravities with the equivalence `eq`
function _in_unit(x, u, eq)
    dimension(x) == dimension(u) && return uconvert(u, x)
    return uconvert(u, x, eq)
end

"""
    format(p::UnitPreferences, x; role = unit_role(x), eq = DEFAULT_MODELS.gravity)
    format(s::Session, x; role = unit_role(x))

`x` as a string, in the unit the preferences `p` (or those of the session `s`) give its
`role` (see [`preferred_unit`](@ref)): e.g. a malt in lb, a hop in oz, a volume in gal.
Gravities are converted with the equivalence `eq` (that of the models of the session).
Anything else is shown by [`format`](@ref).
"""
function format(p::UnitPreferences, x::Unitful.Quantity; role = unit_role(x), eq = DEFAULT_MODELS.gravity)
    role === nothing && return format(x)
    haskey(p.index, role) || return format(x)
    return _on_choice((x, u) -> _format_in(x, u, eq), x, role, p.index[role])
end

# `x` shown in the unit `u` of a choice: in the unit that suits its size for `:auto`, or when
# `u` does not fit it (e.g. a count)
_format_in(x, ::Symbol, eq) = format(x)
_format_in(x, u::Unitful.Units, eq) = _fits(x, u) ? format(_in_unit(x, u, eq); unit = u) : format(x)
format(p::UnitPreferences, t::Remaining; kwargs...) = format(p, t.time; kwargs...) * " remaining"
format(p::UnitPreferences, t::At; kwargs...) = "at " * format(p, t.time; kwargs...)
format(p::UnitPreferences, x; kwargs...) = format(x)
format(s::Session, x; role = unit_role(x)) =
    BrewQuiver._on_gravity(eq -> format(s.units, x; role, eq), _models(s).gravity)

"""
    input_unit(p::UnitPreferences, current; role = unit_role(current))

The unit a number typed without one is read in, when it replaces `current`, with the
preferences `p`: the unit `current` is shown in, or with no current value (`nothing`), the
preferred unit of `role`.
"""
input_unit(p::UnitPreferences, current::Unitful.Quantity; role = unit_role(current)) =
    preferred_unit(p, role, current)
input_unit(p::UnitPreferences, t::Union{Remaining, At}; role = nothing) = input_unit(p, t.time)
input_unit(p::UnitPreferences, ::Nothing; role = nothing) =
    role === nothing ? nothing : preferred_unit(p, role)
input_unit(p::UnitPreferences, x; role = nothing) = nothing

"""
    parse_value(s::Session, text, current; role = unit_role(current))

What a user typed to replace `current` in the session `s`: a number without a unit is in
the unit `current` is shown in with the preferences of `s`, or with no current value in the
preferred unit of `role` (see [`input_unit`](@ref)).
"""
parse_value(s::Session, text::AbstractString, current; role = unit_role(current)) =
    parse_value(text; unit = input_unit(s.units, current; role))

"""
    parse_as(s::Session, text, current; role = unit_role(current))

What a user typed in place of `current` (a quantity) in the session `s`, as a value of the
type of `current` (see [`parse_as`](@ref)): a number without a unit is in the unit
`current` is shown in with the preferences of `s`; gravities converted through the
equivalence of its models. For the WebAssembly build.
"""
function parse_as(s::Session, text::AbstractString, current::Unitful.Quantity; role = unit_role(current))
    return BrewQuiver._on_gravity(eq -> _parse_as(s, text, current, role, eq), _models(s).gravity)
end
function _parse_as(s::Session, text, current, role, eq)
    (role === nothing || !haskey(s.units.index, role)) && return parse_as(text, current; eq)
    return _on_choice((c, u) -> parse_as(text, c; unit = u === :auto || !_fits(c, u) ? display_unit(c) : u, eq),
                      current, role, s.units.index[role])
end

# ---------------------------------------------------------------------------------------
# the preferences of a session, and the configuration file

"""
    units(s::Session)

The [`UnitPreferences`](@ref) of the session. Set them with [`set_units!`](@ref).
"""
units(s::Session) = s.units

"""
    set_units!(s::Session, p::UnitPreferences)

Shows and reads the quantities of `s` in the units of `p`. Not part of the quiver, nor of
its history.
"""
set_units!(s::Session, p::UnitPreferences) = (s.units = p; s)
unit_choices(s::Session) = unit_choices(s.units)

"""
    units_path()

The configuration file of the preferred units, shared by the frontends:
`brewquiver/units.toml` in `XDG_CONFIG_HOME`, or `~/.config`.
"""
units_path() = joinpath(get(ENV, "XDG_CONFIG_HOME", joinpath(homedir(), ".config")), "brewquiver", "units.toml")

"""
    load_units(path = units_path()) -> UnitPreferences

The preferences of the file at `path` (TOML, `role = "unit"`, e.g. `fermentable = "lb"`),
or the defaults if there is no such file.
"""
function load_units(path::AbstractString = units_path())
    isfile(path) || return UnitPreferences()
    d = TOML.parsefile(path)
    units = Dict{Symbol, Union{Symbol, Unitful.Units}}()
    for (r, name) in get(d, "units", d)
        r = Symbol(r)
        haskey(UNIT_CHOICES, r) || throw(ArgumentError("$path: $(repr(r)) is not a role of units"))
        u = findfirst(u -> _unit_name(u) == name || string(u) == name, UNIT_CHOICES[r])
        u === nothing && throw(ArgumentError("$path: $(repr(name)) is not a unit for $r"))
        units[r] = UNIT_CHOICES[r][u]
    end
    return UnitPreferences(units)
end

"""
    save_units(p::UnitPreferences, path = units_path())

Writes the preferences `p` to the configuration file at `path`.
"""
function save_units(p::UnitPreferences, path::AbstractString = units_path())
    mkpath(dirname(path))
    d = Dict("units" => Dict(String(r) => _unit_name(p[r]) for r in keys(UNIT_CHOICES)))
    open(io -> TOML.print(io, d; sorted = true), path, "w")
    return path
end

"""
    contents_text(s::Session, contents)

A short description of the contents of a lot, in the units of the session:
`"4.5 kg Pale ale malt"` (or `"9.92 lb Pale ale malt"`), `"1 × US-05"`, `"16.0 L"`.
"""
function contents_text(s::Session, c::Contents)
    p = s.units
    if isempty(c.solids) && !iszero(c.liquid)
        iszero(c.liquid.water) && return format(s, total_mass(c); role = :agent)
        return format(s, uconvert(u"L", volume(c)); role = :volume)
    elseif iszero(c.liquid) && length(c.solids) == 1
        return BrewQuiver._on_solid(x -> _addition_text(s, x), only(c.solids))
    end
    return iszero(c) ? "nothing" : "new contents"
end
_addition_text(s, x::Addition{<:AbstractIngredient, Float64}) = _fmt(x.amount) * " × " * x.ingredient.name
_addition_text(s, x::Addition) = format(s, x.amount; role = unit_role(x.ingredient)) * " " * x.ingredient.name
_addition_text(s, x) = "new contents"
