# The preferred units (see units.jl), defined before the session that holds them.

const _U = Union{Symbol, Unitful.Units}   # (a unit, or :auto)

"""
    UNIT_CHOICES

The units each kind of quantity (a *role*) can be shown and typed in, the first being the
default; `:auto` shows a mass or a volume in the unit that suits its size (kg or g, L or mL,
see [`display_unit`](@ref)):

| role | quantities | choices |
|---|---|---|
| `fermentable` | amounts of malts, sugars | auto, kg, g, lb, oz |
| `hop` | amounts of hops | g, mg, kg, oz, lb |
| `culture` | masses of yeast (counts stay counts) | g, mg, kg, oz |
| `agent` | salts and acids | g, mg, oz |
| `mass` | other masses (the liquor, the solids left) | auto, kg, g, lb, oz |
| `volume` | water, wort, beer | auto, L, mL, hL, gal, qt, bbl |
| `temperature` | | °C, °F |
| `gravity` | | sg, °P, Brix |
| `color` | | SRM, EBC, °L |
| `absorption` | grain and hop absorption | L/kg, qt/lb |
| `rate` | evaporation, drain rate | L/hr, gal/hr |
"""
const UNIT_CHOICES = (
    fermentable = _U[:auto, u"kg", u"g", u"lb", u"oz"],
    hop = _U[u"g", u"mg", u"kg", u"oz", u"lb"],
    culture = _U[u"g", u"mg", u"kg", u"oz"],
    agent = _U[u"g", u"mg", u"oz"],
    mass = _U[:auto, u"kg", u"g", u"lb", u"oz"],
    volume = _U[:auto, u"L", u"mL", u"hL", u"gal", u"qt", u"bbl"],
    temperature = _U[u"°C", u"°F"],
    gravity = _U[u"sg", u"°P", u"Brix"],
    color = _U[u"SRM", u"EBC", u"°L"],
    absorption = _U[u"L/kg", u"qt/lb"],
    rate = _U[u"L/hr", u"gal/hr"])

"""
    UnitPreferences(; role = unit, ...)

The unit each role is shown and typed in (see [`UNIT_CHOICES`](@ref)), the defaults for
those not given: e.g. `UnitPreferences(fermentable = u"lb", hop = u"oz", volume = u"gal",
temperature = u"°F")`. A [`Session`](@ref) has its preferences ([`units`](@ref)), read by
frontends from a configuration file ([`load_units`](@ref)).
"""
struct UnitPreferences
    # the choice of each role: its index in `UNIT_CHOICES` (concrete, for the WebAssembly
    # build; the units themselves are reached through `_on_choice`)
    index::Dict{Symbol, Int}
end
# the defaults: the first choice of each role
function _default_units()
    index = Dict{Symbol, Int}()
    for r in keys(UNIT_CHOICES)
        index[r] = 1
    end
    return UnitPreferences(index)
end
UnitPreferences(; kwargs...) = _with_units(_default_units(), values(kwargs))
function UnitPreferences(d::AbstractDict)
    p = _default_units()
    for (r, u) in d
        p = with_unit(p, Symbol(r), u)
    end
    return p
end

# the preferences `p` with the units of a NamedTuple `role = unit, ...` (unrolled: each unit
# keeps its concrete type)
_with_units(p, ::NamedTuple{()}) = p
_with_units(p, nt::NamedTuple) = _with_units(with_unit(p, first(keys(nt)), first(nt)), Base.tail(nt))

Base.getindex(p::UnitPreferences, role::Symbol) = UNIT_CHOICES[role][p.index[role]]
Base.:(==)(a::UnitPreferences, b::UnitPreferences) = a.index == b.index

# an argument not valid, with a message made only when it is thrown (the WebAssembly build,
# which can't print every value, throws it with a message of its own)
_fail(message) = throw(ArgumentError(message()))

