# View data: summaries of nodes and arrows, details, results tables, timelines and solutions,
# as plain data with Unitful quantities, for the frontends to render (see `format`). The
# summaries and the results table have concrete types (each quantity in a fixed unit), so
# that frontends compiled to WebAssembly can use them.

# the concrete types of the quantities of the summaries: Float64 in a fixed unit
const _L = typeof(1.0u"L")
const _SG = typeof(1.0u"sg")
const _PCT = typeof(1.0u"percent")
const _IBU = typeof(1.0u"IBU")
const _SRM = typeof(1.0u"SRM")
const _DEGC = typeof(1.0u"°C")
const _VOLS = typeof(1.0u"volsCO2")
const _KG = typeof(1.0u"kg")
const _MIN = typeof(1.0u"minute")
_in(::Type{Q}, x) where {Q} = convert(Q, uconvert(unit(Q), x))
_in(::Type, ::Missing) = missing

"""
    NodeSummary

What a frontend shows of a node, from [`node_summary`](@ref):

- `label`, `vessel` (or `nothing`), `kind`: `:lot` (initial contents, e.g. a malt, the
  water), `:stage` (filled by arrows) or `:product` (a stage with no arrows leaving it);
- `contents`: a short description of the initial contents of a lot ("4.5 kg Pale ale
  malt"), else `""`;
- the results of the brew, `missing` where they do not apply (no liquid, not brewed), each
  in a fixed unit: `volume` (L), `gravity` and `original_gravity` (sg), `abv` (%), `ibu`
  (IBU), `srm` (SRM), `temperature` (°C), `carbonation` (volsCO₂, shown as "vols"), and
  `mash_ph` (a number,
  for nodes with grain to mash);
- `color`: `"#rrggbb"`, the user's color (nodeview `"color"`) or that of the beer from its
  SRM, or `nothing`;
- `warnings` (strings), whether it `changed` in the last step, whether it is `selected`.
"""
struct NodeSummary
    label::Symbol
    vessel::Union{Nothing, Symbol}
    kind::Symbol
    contents::String
    volume::Union{Missing, _L}
    gravity::Union{Missing, _SG}
    original_gravity::Union{Missing, _SG}
    abv::Union{Missing, _PCT}
    ibu::Union{Missing, _IBU}
    srm::Union{Missing, _SRM}
    temperature::Union{Missing, _DEGC}
    carbonation::Union{Missing, _VOLS}
    mash_ph::Union{Missing, Float64}
    color::Union{Nothing, String}
    warnings::Vector{String}
    changed::Bool
    selected::Bool
end

"""
    RESULT_COLUMNS

The results of a node shown in tables, in order, as `field => header` (fields of
[`NodeSummary`](@ref)).
"""
const RESULT_COLUMNS = [:volume => "Volume", :gravity => "Gravity", :original_gravity => "OG",
                        :abv => "ABV", :ibu => "IBU", :srm => "Color",
                        :temperature => "Temp.", :mash_ph => "Mash pH"]

_kind(q::Quiver, label) = !iszero(q[label].initial) && isempty(predecessors(q, label)) ? :lot :
                          isempty(successors(q, label)) ? :product : :stage

"""
    node_summary(s::Session, label) -> NodeSummary
    node_summaries(s::Session) -> Vector{NodeSummary}

The [`NodeSummary`](@ref) of the node `label`, or of all the nodes in topological order.
"""
function node_summary(s::Session, label::Symbol)
    q = s.quiver
    haskey(q, label) || throw(ArgumentError("there is no node labelled :$label"))
    kind = _kind(q, label)
    initial = q[label].initial
    r = _results(s, label)      # (the pH warnings are among those of the brew)
    return NodeSummary(label, vessel(q, label), kind,
                       kind === :lot ? contents_text(s, initial) : "", r.volume, r.gravity,
                       r.original_gravity, r.abv, r.ibu, r.srm, r.temperature, r.carbonation, r.mash_ph,
                       node_color(s, label), [w.message for w in warnings(s, label)],
                       label in s.changed, NodeRef(label) in s.selection)
end
"""
    node_summaries(s::Session) -> Vector{NodeSummary}

The [`NodeSummary`](@ref) of every node of `s`, in topological order.
"""
node_summaries(s::Session) = [node_summary(s, n) for n in nodes(s.quiver)]

# the results of a node in a summary (`missing` where they do not apply)
struct _Results
    volume::Union{Missing, _L}
    gravity::Union{Missing, _SG}
    original_gravity::Union{Missing, _SG}
    abv::Union{Missing, _PCT}
    ibu::Union{Missing, _IBU}
    srm::Union{Missing, _SRM}
    temperature::Union{Missing, _DEGC}
    carbonation::Union{Missing, _VOLS}
    mash_ph::Union{Missing, Float64}
end

function _results(s::Session, label::Symbol)
    isbrewed(s) || return _Results(missing, missing, missing, missing, missing, missing, missing, missing, missing)
    c = _res(s)[label]
    ph = first(_mash_ph(c))
    iszero(mass(c.liquid)) && return _Results(missing, missing, missing, missing, missing, missing, missing, missing, ph)
    # (each model through the closed sets of BrewQuiver, one value at a time: WebAssembly)
    # (no helper closing over the model: its type would be abstract)
    m = _models(s)
    on = BrewQuiver._on_gravity
    return _Results(_in(_L, on(eq -> volume(c; eq), m.gravity)), _in(_SG, on(eq -> gravity(c; eq), m.gravity)),
                    _in(_SG, on(eq -> original_gravity(c; eq), m.gravity)),
                    _in(_PCT, on(eq -> BrewQuiver._on_abv(x -> abv(x, c; eq), m.abv), m.gravity)),
                    _in(_IBU, on(eq -> ibu(c; eq), m.gravity)),
                    _in(_SRM, on(eq -> BrewQuiver._on_color(x -> srm(x, c; eq), m.color), m.gravity)),
                    _in(_DEGC, temperature(liquid(c))), _in(_VOLS, on(eq -> carbonation(c; eq), m.gravity)), ph)
end

# whether a solid is a grain to mash (solids are read through BrewQuiver's closed set of
# their types, so that the WebAssembly build calls their methods on concrete types)
_is_grain(p::AbstractSolid) = BrewQuiver._on_solid(_is_grain_of, p)
_is_grain_of(p::Addition{Fermentable}) = p.ingredient.kind === :grain
_is_grain_of(p) = false

# the mash pH of contents with grain to mash, and its warnings
function _mash_ph(c::Contents)
    any(_is_grain, c.solids) || return missing, String[]
    iszero(mass(c.liquid)) && return missing, String[]
    return _try_mash_ph(c)
end

# the mash pH and its warnings, or `missing` and the message of the error if it can't be
# estimated (replaced in the WebAssembly build, which can't read the error)
function _try_mash_ph(c::Contents)::Tuple{Union{Missing, Float64}, Vector{String}}
    ph, messages = try
        collecting(() -> mash_ph(c))
    catch e
        _refused(e) || rethrow()
        return missing, [_failure(e)]
    end
    return float(ph), messages
end

"""
    node_color(s::Session, label)

The display color of the node `label`, `"#rrggbb"`: the user's (nodeview `"color"`), else
that of its beer from its SRM (`srm_hex` of BrewingFormulas) when it has extract or
alcohol, else that of the fermentable of a lot of one; `nothing` otherwise (water, hops,
...), for the frontend's default.
"""
function node_color(s::Session, label::Symbol)
    c = get(nodeview(s.quiver, label), "color", nothing)
    c isa String && return c
    if isbrewed(s)
        x = _res(s)[label]
        l = x.liquid
        (iszero(l.extract) && iszero(l.alcohol)) ||
            return BrewQuiver._on_gravity(eq -> BrewQuiver._on_color(m -> srm_hex(srm(m, x; eq)), _models(s).color),
                                          _models(s).gravity)
    end
    i = s.quiver[label].initial
    (iszero(i.liquid) && length(i.solids) == 1) || return nothing
    return BrewQuiver._on_solid(_malt_hex, only(i.solids))
end

_malt_hex(p::Addition{Fermentable})::Union{Nothing, String} = srm_hex(p.ingredient.color)
_malt_hex(p)::Union{Nothing, String} = nothing

"""
    vessel_groups(s::Session) -> Vector{Pair}

The nodes grouped by vessel, `vessel => labels`, in the topological order of their first
node; the nodes in no vessel (the lots) are grouped under `nothing`.
"""
function vessel_groups(s::Session)
    out = Pair{Union{Nothing, Symbol}, Vector{Symbol}}[]
    at = Dict{Union{Nothing, Symbol}, Int}()
    for n in nodes(s.quiver)
        v = vessel(s.quiver, n)
        haskey(at, v) || (push!(out, v => Symbol[]); at[v] = length(out))
        push!(out[at[v]].second, n)
    end
    return out
end

"""
    results_table(s::Session; columns = RESULT_COLUMNS)

The results of the nodes as a table of strings: `(header, rows)`, with the header
(`"Node"`, `"Vessel"` and those of `columns`) and a row for each node, in topological
order, of its label, vessel and results, as [`format`](@ref) shows them in the units of the
session (`"–"` where they do not apply, and for a node in no vessel). The values themselves
are in the [`NodeSummary`](@ref)s.
"""
function results_table(s::Session; columns = RESULT_COLUMNS)
    header = String["Node", "Vessel"]
    for (_, h) in columns
        push!(header, h)
    end
    rows = Vector{String}[]
    for x in node_summaries(s)
        row = String[String(x.label), x.vessel === nothing ? "–" : String(x.vessel)]
        for (f, _) in columns
            push!(row, _result_text(s, x, f))
        end
        push!(rows, row)
    end
    return (header = header, rows = rows)
end

# the text of the result `f` of a summary (each field on its own, for the WebAssembly build)
function _result_text(s::Session, x::NodeSummary, f::Symbol)
    f === :volume && return format(s, x.volume)
    f === :gravity && return format(s, x.gravity)
    f === :original_gravity && return format(s, x.original_gravity)
    f === :abv && return format(s, x.abv)
    f === :ibu && return format(s, x.ibu)
    f === :srm && return format(s, x.srm)
    f === :temperature && return format(s, x.temperature)
    f === :carbonation && return format(s, x.carbonation)
    f === :mash_ph && return format(s, x.mash_ph)
    _fail(() -> "$(repr(f)) is not a result of a node: " * join((first(c) for c in RESULT_COLUMNS), ", "))
end

# ---------------------------------------------------------------------------------------
# arrows

"""
    ArrowParameter

A parameter of an arrow given in it (see [`ArrowSummary`](@ref)): its `name` (the field of
the arrow), its `label` ("stand temperature"), its `text` as [`format`](@ref) shows it in
the units of the session (`"60 min"`, `"50%"` for a fraction, `"10 min remaining"`,
`"Corn sugar"`), and its `value` as a number in its `unit` (`unit_symbol`, e.g. `"min"`;
`""` for a plain number), or `NaN` (and `unit` `""`) for a value that is not a number (a
timing, a sugar).
"""
struct ArrowParameter
    name::Symbol
    label::String
    text::String
    value::Float64
    unit::String
end

"""
    ArrowSummary

What a frontend shows of an arrow, from [`arrow_summary`](@ref): `source`, `destination`,
`index`, `kind` (`"Transfer"`, `"Boil"`, ...), `parameters` (the fields given in it, as
[`ArrowParameter`](@ref)s), its `duration` (min), and from the brew (`missing` if not
brewed) the `moved_volume` (L) and `moved_mass` (kg), and the `released_water` and
`released_co2` (kg); whether it is `selected`.
"""
struct ArrowSummary
    source::Symbol
    destination::Symbol
    index::Int
    kind::String
    parameters::Vector{ArrowParameter}
    duration::_MIN
    moved_volume::Union{Missing, _L}
    moved_mass::Union{Missing, _KG}
    released_water::Union{Missing, _KG}
    released_co2::Union{Missing, _KG}
    selected::Bool
end

"""
    arrow_summary(s::Session, source, destination, index = 1) -> ArrowSummary
    arrow_summary(s::Session, ref::ArrowRef)
    arrow_summaries(s::Session) -> Vector{ArrowSummary}

The [`ArrowSummary`](@ref) of an arrow, or of all, by source in topological order.
"""
function arrow_summary(s::Session, src::Symbol, dst::Symbol, i::Integer = 1)
    r = ArrowRef(src, dst, Int(i))
    _check_arrow_ref(s, src, dst, i)
    # (through the closed set of arrows, for the WebAssembly build)
    fs, kind, dur = BrewQuiver._on_arrow(a -> (_arrow_fields(s, src, a), _arrow_name(a), _in(_MIN, duration(a))),
                                         s.quiver[src => dst, i])
    params = _parameters(fs)
    moved = released = missing
    if isbrewed(s)
        ar = _res(s)[src => dst][i]
        moved, released = ar.moved, ar.released
    end
    return ArrowSummary(src, dst, i, kind, params, dur,
                        moved === missing ? missing :
                            BrewQuiver._on_gravity(eq -> _in(_L, volume(moved; eq)), _models(s).gravity),
                        moved === missing ? missing : _in(_KG, total_mass(moved)),
                        released === missing ? missing : _in(_KG, released.water),
                        released === missing ? missing : _in(_KG, released.co2),
                        r in s.selection)
end
arrow_summary(s::Session, r::ArrowRef) = arrow_summary(s, r.source, r.destination, r.index)
"""
    arrow_summaries(s::Session) -> Vector{ArrowSummary}

The [`ArrowSummary`](@ref) of every arrow of `s`, by source in topological order, then
destination and index.
"""
arrow_summaries(s::Session) =
    ArrowSummary[arrow_summary(s, n, d, i) for n in nodes(s.quiver) for d in successors(s.quiver, n)
                               for i in eachindex(s.quiver[n => d])]

"""
    FieldSpec

An editable field of an arrow or of a vessel, for forms (see [`fields`](@ref)): its `name`,
a `label` ("stand temperature"), its `value`, the `units` it accepts (example units, one
per dimension; empty if it is not a quantity), whether it is a `fraction` (a plain number
from 0 to 1, or a percentage), and whether it is `optional` (`nothing` allowed: then the
vessel or a default gives it).
"""
struct FieldSpec{V}
    name::Symbol
    label::String
    value::V
    units::Vector{Unitful.Units}
    fraction::Bool
    optional::Bool
end

"""
    fields(arrow_or_vessel) -> Vector{FieldSpec}

The editable fields of an arrow (set with [`SetArrowField`](@ref)) or of the equipment of a
vessel (set with [`SetEquipmentField`](@ref)).
"""
function fields(x::Union{AbstractArrow, Vessel})
    T = typeof(x)
    return [let FT = fieldtype(T, f), us = Base.uniontypes(FT)
                FieldSpec(f, _field_name(f), getfield(x, f),
                          Unitful.Units[unit(U) for U in us if U <: Unitful.Quantity && isconcretetype(U)],
                          Float64 in us, Nothing in us)
            end for f in fieldnames(T)]
end

# ---------------------------------------------------------------------------------------
# details of contents

"""
    solid_rows(contents)

The solids of `contents`, as NamedTuples `(kind, name, amount, timing)`: `kind` is
`"Portion"` (an ingredient as added; `name` is the ingredient), `"Residue"` (spent grain),
`"HopMatter"` or `"YeastCake"`; `amount` is a mass or a count; `timing` is `nothing` or a
`Remaining`/`At`.
"""
solid_rows(c::Contents) = [_solid_row(x) for x in c.solids]
_solid_row(p::Addition) = (kind = "Portion", name = p.ingredient.name, amount = p.amount, timing = p.timing)
_solid_row(r::Residue) = (kind = "Residue", name = "spent grain", amount = r.mass, timing = nothing)
_solid_row(h::HopMatter) = (kind = "HopMatter", name = "hop matter", amount = h.mass, timing = nothing)
_solid_row(y::YeastCake) = (kind = "YeastCake", name = "yeast", amount = y.mass, timing = nothing)
_solid_row(x::AbstractSolid) = (kind = string(nameof(typeof(x))), name = "", amount = missing, timing = nothing)

"""
    liquor_rows(contents)

The conserved quantities of the liquor of `contents`, as NamedTuples `(name, value)`: water,
extract, alcohol, iso-alpha acids, CO₂ and temperature.
"""
function liquor_rows(c::Contents)
    l = c.liquid
    return [(name = "water", value = l.water), (name = "extract", value = l.extract),
            (name = "alcohol", value = l.alcohol), (name = "iso-alpha acids", value = l.isoalpha),
            (name = "CO₂", value = l.co2), (name = "temperature", value = temperature(l))]
end

"""
    mineral_rows(contents)

The water profile of `contents` (see `profile`), as NamedTuples `(ion, concentration)`, or
an empty vector if it has no liquid.
"""
function mineral_rows(c::Contents)
    iszero(c.liquid.water) && return @NamedTuple{ion::String, concentration::Unitful.Quantity}[]
    p = profile(c)
    return [(ion = "calcium", concentration = p.calcium), (ion = "magnesium", concentration = p.magnesium),
            (ion = "sodium", concentration = p.sodium), (ion = "chloride", concentration = p.chloride),
            (ion = "sulfate", concentration = p.sulfate), (ion = "bicarbonate", concentration = p.bicarbonate)]
end

# ---------------------------------------------------------------------------------------
# timeline and solutions

"""
    timeline_rows(s::Session; start = 0u"minute")

The timeline of the brew (see `timeline`), as NamedTuples `(label, vessel, arrive, ready,
leave)` in topological order (`leave` is `nothing` for the products), or an empty vector if
the quiver does not brew. See also [`vessel_bookings`](@ref).
"""
function timeline_rows(s::Session; start = 0.0u"minute")
    rows = @NamedTuple{label::Symbol, vessel::Union{Nothing, Symbol}, arrive::_MIN, ready::_MIN,
                       leave::Union{Nothing, _MIN}}[]
    t = _timeline(s, start)
    t === nothing && return rows
    for n in t.order
        x = t[n]
        push!(rows, (label = n, vessel = t.vessels[n], arrive = _in(_MIN, x.arrive), ready = _in(_MIN, x.ready),
                     leave = x.leave === nothing ? nothing : _in(_MIN, x.leave)))
    end
    return rows
end

"""
    vessel_bookings(s::Session; start = 0u"minute")

When each vessel is busy, for a time × vessel chart: `vessel => [(label, from, to), ...]`
in the order of [`vessel_groups`](@ref), each node of the vessel from when it starts being
filled to when it is emptied (or the end of the timeline, for a product), with the
`makespan` and the `overlaps` (see BrewQuiver), as a NamedTuple `(vessels, makespan,
overlaps)`; `nothing` if the quiver does not brew.
"""
function vessel_bookings(s::Session; start = 0.0u"minute")
    t = _timeline(s, start)
    t === nothing && return nothing
    span = _in(_MIN, makespan(t))
    finish = _in(_MIN, start) + span
    vs = Pair{Symbol, Vector{@NamedTuple{label::Symbol, from::_MIN, to::_MIN}}}[]
    for (v, ns) in vessel_groups(s)
        v === nothing && continue
        bookings = @NamedTuple{label::Symbol, from::_MIN, to::_MIN}[]
        for n in ns
            x = t[n]
            push!(bookings, (label = n, from = _in(_MIN, x.arrive), to = x.leave === nothing ? finish : _in(_MIN, x.leave)))
        end
        push!(vs, v => bookings)
    end
    return (vessels = vs, makespan = span, overlaps = overlaps(t))
end
_timeline(s::Session, start) = isbrewed(s) ? timeline(_res(s), s.quiver; start = _in(_MIN, start)) : nothing

"""
    solution_rows(sol::Solution)
    solution_rows(s::Session, sol::Solution) -> SolutionRows

A `Solution` of [`Solve`](@ref) as plain data: `(converged, iterations, parameters,
targets)`, with `parameters` as NamedTuples `(name, value)` (e.g. `"amount of :pale"` and
its contents) and `targets` as `(node, quantity, goal, reached)`.
"""
function solution_rows(sol::Solution)
    return (converged = sol.converged, iterations = sol.iterations,
            parameters = [(name = _parameter_name(p), value = v) for (p, v) in sol.parameters],
            targets = [(node = t.node, quantity = string(nameof(t.f)), goal = t.goal, reached = r)
                       for (t, r) in sol.targets])
end
_parameter_name(p::Amount) = "amount of " * join((":$l" for l in p.labels), ", ")
_parameter_name(p::Setting) = "$(_field_name(p.field)) of $(_edge(p.edge.first, p.edge.second, p.index))"
_parameter_name(p::AbstractParameter) = string(p)

"""
    SolvedParameter

A parameter varied by [`Solve`](@ref): its `name` (e.g. `"amount of :pale, :crystal"`) and
the `text` of its value found (e.g. `"× 0.988"`, the factor of the amounts, or `"62 °C"`).
"""
struct SolvedParameter
    name::String
    text::String
end

"""
    SolvedTarget

A target of [`Solve`](@ref): its `node`, the name of its `quantity` (e.g. `"gravity"`), and
the texts of its `goal` and of the value `reached`.
"""
struct SolvedTarget
    node::Symbol
    quantity::String
    goal::String
    reached::String
end

"""
    SolutionRows

A `Solution` of [`Solve`](@ref) as concrete data (see [`solution_rows`](@ref)`(s, sol)`):
`converged`, `iterations`, `parameters` (a `Vector{SolvedParameter}`) and `targets` (a
`Vector{SolvedTarget}`).
"""
struct SolutionRows
    converged::Bool
    iterations::Int
    parameters::Vector{SolvedParameter}
    targets::Vector{SolvedTarget}
end

"""
    solution_rows(s::Session, sol::Solution)

The solution `sol` of a [`Solve`](@ref) applied to `s`, as concrete data with texts (which
the WebAssembly build can make, unlike the values of `solution_rows(sol)`): the values of the
settings found as their arrows now show them, the factor of the amounts, and the goals and
values reached.
"""
function solution_rows(s::Session, sol::Solution)
    ps = SolvedParameter[]
    for (p, v) in sol.parameters
        push!(ps, SolvedParameter(_parameter_name_of(p), _parameter_text(s, p, v)))
    end
    ts = SolvedTarget[]
    for (t, r) in sol.targets
        push!(ts, SolvedTarget(t.node, _measure_name(t), _goal_text(t.goal), _goal_text(r)))
    end
    return SolutionRows(sol.converged, sol.iterations, ps, ts)
end
# (inlined, taking values of abstract types; a parameter, a measure or a goal outside the
# closed sets is named natively only, in `_on_other`: WebAssembly)
@inline _parameter_name_of(p::AbstractParameter)::String =
    p isa Amount ? _parameter_name(p) : p isa Setting ? _parameter_name(p) : BrewQuiver._on_other(string, p)
@inline function _parameter_text(s::Session, p::AbstractParameter, v)::String
    p isa Amount && v isa Float64 && return "× " * format(v; digits = 3)
    if p isa Setting
        for f in arrow_fields(s, p.edge.first, p.edge.second, p.index)
            f.name === p.field && return f.text
        end
    end
    return ""
end

# the name of the measure of a target, and the text of a goal (or of a value reached), over
# the measures and the units of the goals of BrewQuiver (WebAssembly)
@eval @inline function _measure_name(t::Target)::String
    f = t.f
    $([:(f isa $(typeof(m)) && return $(String(nameof(m)))) for m in BrewQuiver._MEASURES]...)
    return BrewQuiver._on_other(m -> string(nameof(m)), f)
end
@eval @inline function _goal_text(x::Union{Float64, Unitful.Quantity{Float64}})::String
    x isa Float64 && return format(x)
    $([:(x isa $(typeof(1.0 * u)) && return format(x; unit = $u)) for u in unique(last.(BrewQuiver._TARGET_UNITS))]...)
    return BrewQuiver._on_other(_fmt, x)
end
