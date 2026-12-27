# The view data of the inspector of a frontend, with concrete types (also for the
# WebAssembly build): the fields of an arrow, the rows of contents and the detail of a node,
# and the edits of what a user types in them.

# ---------------------------------------------------------------------------------------
# the fields of an arrow

"""
    ArrowField

A field of an arrow, for its inspector (see [`arrow_fields`](@ref)): its `name` (the field
of the arrow), its `label` ("stand temperature"), its `text` as [`format`](@ref) shows it in
the units of the session (`""` when empty), its `value` as a number in its `unit` as for an
[`ArrowParameter`](@ref) (`NaN` and `""` for a timing or a sugar), whether it is `given` (not
empty), whether it is `editable` with [`edit_arrow_field!`](@ref) (a number, a quantity, a
fraction, a timing), and whether it is `optional` (it can be emptied: the vessel or a
default gives it).
"""
struct ArrowField
    name::Symbol
    label::String
    text::String
    value::Float64
    unit::String
    given::Bool
    editable::Bool
    optional::Bool
end

"""
    arrow_fields(s::Session, source, destination, index = 1) -> Vector{ArrowField}
    arrow_fields(s::Session, ref::ArrowRef)

The fields of an arrow, in the order of the arrow, for its inspector.
"""
function arrow_fields(s::Session, src::Symbol, dst::Symbol, i::Integer = 1)
    _check_arrow_ref(s, src, dst, i)
    return BrewQuiver._on_arrow(a -> _arrow_fields(s, src, a), s.quiver[src => dst, i])
end
arrow_fields(s::Session, r::ArrowRef) = arrow_fields(s, r.source, r.destination, r.index)

_check_arrow_ref(s::Session, src::Symbol, dst::Symbol, i::Integer) =
    isvalid_ref(s.quiver, ArrowRef(src, dst, Int(i))) ||
        _fail(() -> "$(ArrowRef(src, dst, Int(i))) is not in the quiver")

# whether a type of a field is the abstract timing (resolved through the closed set of timings)
_is_timing_type(U) = U === BrewQuiver.AbstractTiming

# the fields of the arrow `a`, each read by its name (so that each has its own type)
@generated function _arrow_fields(s::Session, src::Symbol, a::A) where {A <: AbstractArrow}
    body = Expr(:block, :(out = ArrowField[]))
    for f in fieldnames(A)
        us = Base.uniontypes(fieldtype(A, f))
        name, label = QuoteNode(f), _field_name(f)
        fraction, optional = Float64 in us, Nothing in us
        value = :(getfield(a, $name))
        field = any(_is_timing_type, us) ?
                :(_timing_field(s, src, $name, $label, $value, $fraction, $optional)) :
                :(_arrow_field(s, src, $name, $label, $value, $fraction, $optional))
        push!(body.args, :(push!(out, $field)))
    end
    push!(body.args, :(return out))
    return body
end

# (no closures in a generated function)
@inline _timing_field(s, src, name, label, t, fraction, optional) =
    BrewQuiver._on_timing(v -> _arrow_field(s, src, name, label, v, fraction, optional), t)

_arrow_field(s, src, name, label, ::Nothing, fraction, optional) =
    ArrowField(name, label, "", NaN, "", false, optional, optional)
_arrow_field(s, src, name, label, v::Float64, fraction, optional) =
    ArrowField(name, label, fraction ? format(100v * u"percent") : format(v), v, "", true, true, optional)
_arrow_field(s, src, name, label, v::Unitful.Quantity, fraction, optional) =
    ArrowField(name, label, format(s, v; role = _field_role(s, src, v)), Float64(ustrip(v)),
               unit_symbol(unit(v)), true, true, optional)
_arrow_field(s, src, name, label, t::Union{Remaining, At}, fraction, optional) =
    ArrowField(name, label, format(s.units, t), NaN, "", true, true, optional)
_arrow_field(s, src, name, label, v, fraction, optional) =                   # (a sugar)
    ArrowField(name, label, format(v), NaN, "", true, false, optional)

# the role of the units of a quantity of a field of an arrow from `src`: a mass is in the
# units of what leaves `src` (its ingredient), or of a mass
_field_role(s::Session, src::Symbol, v::Unitful.Quantity) =
    v isa Unitful.Mass ? something(amount_role(s.quiver[src].initial), :mass) : unit_role(v)

# the parameters of an arrow: its fields given
function _parameters(fs::Vector{ArrowField})
    out = ArrowParameter[]
    for f in fs
        f.given && push!(out, ArrowParameter(f.name, f.label, f.text, f.value, f.unit))
    end
    return out
end

"""
    edit_arrow_field!(s::Session, source, destination, index, field, text)
    edit_arrow_field!(s::Session, ref::ArrowRef, field, text)

Sets the `field` of an arrow to what a user typed (see [`arrow_fields`](@ref)), with a
[`SetArrowField`](@ref) applied to `s`: a quantity read with [`parse_as`](@ref) in place of
the value of the field (a number without a unit in the unit it is shown in), a fraction as a
percentage (`"75%"`) or a number from 0 to 1, a timing as `"10 min remaining"` or
`"at 70 min"`, and an empty text (`""`, `"-"`) to empty an optional field. Throws an
`ArgumentError` for a text it cannot read, and the `CommandError` of a command refused.
"""
function edit_arrow_field!(s::Session, src::Symbol, dst::Symbol, i::Integer, field::Symbol, text::AbstractString)
    _check_arrow_ref(s, src, dst, i)
    t = String(text)
    BrewQuiver._on_arrow(a -> _edit_arrow_field!(s, src, dst, Int(i), a, field, t), s.quiver[src => dst, i])
    return nothing
end
edit_arrow_field!(s::Session, r::ArrowRef, field::Symbol, text::AbstractString) =
    edit_arrow_field!(s, r.source, r.destination, r.index, field, text)

# the edit of the field `name` of the arrow `a`, by the type of each field
@generated function _edit_arrow_field!(s::Session, src::Symbol, dst::Symbol, i::Int, a::A, name::Symbol,
                                       text::String) where {A <: AbstractArrow}
    body = Expr(:block)
    for f in fieldnames(A)
        us = Base.uniontypes(fieldtype(A, f))
        fname = QuoteNode(f)
        fraction, optional = Float64 in us, Nothing in us
        qs = [U for U in us if U <: Unitful.Quantity && isconcretetype(U)]
        current = :(getfield(a, $fname))
        # the quantity, of the first of its types that the unit typed fits (each type a
        # constant of the code)
        quantity = :(_not_a_fraction(text))
        for (k, Q) in Iterators.reverse(enumerate(qs))
            as_q = :(_edit_quantity_as!(s, src, dst, i, $fname, $current, text, $Q))
            quantity = k == length(qs) ? as_q : :(_typed_as($current, text, $Q) ? $as_q : $quantity)
        end
        edit = if any(_is_timing_type, us)
            :(_edit_timing!(s, src, dst, i, $fname, text, $optional))
        elseif !isempty(qs) || fraction
            :((_edit_fraction_or_empty!(s, src, dst, i, $fname, $current, text, $fraction, $optional) || $quantity; nothing))
        else
            :(_not_edited(name))
        end
        push!(body.args, :(name === $fname && return $edit))
    end
    push!(body.args, :(_no_field($(String(nameof(A))), name)))
    return body
end

_not_edited(f::Symbol) = _fail(() -> "the " * _field_name(f) * " is not edited as a text")
_no_field(kind::String, f::Symbol) = _fail(() -> "a " * kind * " has no field " * String(f))

_is_empty_text(t) = lowercase(strip(t)) in ("", "-", "–", "nothing", "none")

# an empty text or a fraction typed, applied (`true`), or else `false`
function _edit_fraction_or_empty!(s::Session, src, dst, i, f::Symbol, current, text::String, fraction::Bool,
                                  optional::Bool)
    if _is_empty_text(text)
        optional || _fail(() -> "the " * _field_name(f) * " cannot be empty")
        apply!(s, SetArrowField(src, dst, i, f, nothing))
        return true
    end
    if fraction
        r = _read_number(strip(text))
        if r !== nothing
            x, rest = r
            unit_text = strip(rest)
            unit_text == "%" && (apply!(s, SetArrowField(src, dst, i, f, x / 100)); return true)
            isempty(unit_text) && !(current isa Unitful.Quantity) && (apply!(s, SetArrowField(src, dst, i, f, x)); return true)
        end
    end
    return false
end
_not_a_fraction(text::String) = _fail(() -> "$(repr(text)) is not a fraction, e.g. 75% or 0.75")

# whether the quantity typed is of the type `Q` (a number without a unit: if `current` is)
function _typed_as(current, text::String, ::Type{Q}) where {Q}
    r = _read_number(strip(text))
    r === nothing && return false
    rest = strip(last(r))
    isempty(rest) && return current isa Q
    return _on_read_unit(u -> u !== nothing && dimension(u) == dimension(Q), _unit_name_typed(rest))
end
function _edit_quantity_as!(s::Session, src, dst, i, f::Symbol, current, text::String, ::Type{Q}) where {Q}
    c = current isa Q ? current : zero(Q)
    v = parse_as(s, text, c; role = _field_role(s, src, c))
    v === nothing && _fail(() -> "the " * _field_name(f) * " cannot be empty")
    return apply!(s, SetArrowField(src, dst, i, f, v))
end

# a timing: "10 min remaining", "at 70 min"
function _edit_timing!(s::Session, src, dst, i, f::Symbol, text::String, optional::Bool)
    if _is_empty_text(text)
        optional || _fail(() -> "the " * _field_name(f) * " cannot be empty")
        return apply!(s, SetArrowField(src, dst, i, f, nothing))
    end
    t = strip(text)
    lt = lowercase(t)
    if endswith(lt, "remaining")
        return apply!(s, SetArrowField(src, dst, i, f, Remaining(_typed_time(s, chop(t; tail = 9), text))))
    elseif startswith(lt, "at ")
        return apply!(s, SetArrowField(src, dst, i, f, At(_typed_time(s, chop(t; head = 3, tail = 0), text))))
    end
    _fail(() -> "a timing is a time, e.g. 10 min remaining or at 70 min, not $(repr(text))")
end
function _typed_time(s::Session, t::AbstractString, text::String)
    v = parse_as(s, t, 0.0u"minute")
    v === nothing && _fail(() -> "a timing is a time, e.g. 10 min remaining or at 70 min, not $(repr(text))")
    return v
end

# ---------------------------------------------------------------------------------------
# the rows of contents, and the detail of a node

"""
    ContentRow

A row of the detail of contents (see [`ContentsDetail`](@ref)): its `kind` (`"Addition"`,
`"Residue"`, `"HopMatter"`, `"YeastCake"` for a solid, `"liquid"` for a quantity of the
liquid, `"mineral"` for an ion of its water profile), its `name` (the ingredient, `"spent
grain"`, `"water"`, `"calcium"`, ...), its amount as a `text` in the units of the session,
as a `value` in its `unit` (`""` for a count), and the `timing` of an addition as a text
(`""` if none).
"""
struct ContentRow
    kind::String
    name::String
    text::String
    value::Float64
    unit::String
    timing::String
end

"""
    ContentsDetail

The detail of contents, for an inspector (see [`node_detail`](@ref)): their `text` (see
[`contents_text`](@ref)), and the rows ([`ContentRow`](@ref)s) of their `solids`, of their
`liquid` (water, extract, alcohol, iso-alpha acids, CO₂, temperature) and of the `minerals`
of its water (empty without water).
"""
struct ContentsDetail
    text::String
    solids::Vector{ContentRow}
    liquid::Vector{ContentRow}
    minerals::Vector{ContentRow}
end
Base.:(==)(a::ContentsDetail, b::ContentsDetail) =
    a.text == b.text && a.solids == b.solids && a.liquid == b.liquid && a.minerals == b.minerals

"""
    contents_detail(s::Session, contents) -> ContentsDetail

The [`ContentsDetail`](@ref) of `contents`, in the units of the session.
"""
function contents_detail(s::Session, c::Contents)
    solids = ContentRow[]
    for x in c.solids
        push!(solids, BrewQuiver._on_solid(y -> _content_row(s, y), x))
    end
    l = c.liquid
    liquid = ContentRow[_quantity_row(s, "liquid", "water", l.water), _quantity_row(s, "liquid", "extract", l.extract),
                        _quantity_row(s, "liquid", "alcohol", l.alcohol),
                        _quantity_row(s, "liquid", "iso-alpha acids", l.isoalpha),
                        _quantity_row(s, "liquid", "CO₂", l.co2),
                        _quantity_row(s, "liquid", "temperature", temperature(l))]
    minerals = ContentRow[]
    if !iszero(l.water)
        p = profile(c)
        for (ion, x) in (("calcium", p.calcium), ("magnesium", p.magnesium), ("sodium", p.sodium),
                         ("chloride", p.chloride), ("sulfate", p.sulfate), ("bicarbonate", p.bicarbonate))
            push!(minerals, _quantity_row(s, "mineral", ion, x))
        end
    end
    return ContentsDetail(contents_text(s, c), solids, liquid, minerals)
end

_quantity_row(s::Session, kind::String, name::String, x::Unitful.Quantity) =
    ContentRow(kind, name, format(s, x), Float64(ustrip(x)), unit_symbol(unit(x)), "")

_content_row(s::Session, p::Addition{<:AbstractIngredient, Float64}) =
    ContentRow("Addition", p.ingredient.name, _fmt(p.amount), p.amount, "", _timing_text(s, p))
_content_row(s::Session, p::Addition) =
    ContentRow("Addition", p.ingredient.name, format(s, p.amount; role = unit_role(p.ingredient)),
               Float64(ustrip(p.amount)), unit_symbol(unit(p.amount)), _timing_text(s, p))
_content_row(s::Session, r::Residue) = _mass_row(s, "Residue", "spent grain", r.mass)
_content_row(s::Session, h::HopMatter) = _mass_row(s, "HopMatter", "hop matter", h.mass)
_content_row(s::Session, y::YeastCake) = _mass_row(s, "YeastCake", "yeast", y.mass)
_content_row(s::Session, x) = ContentRow(String(nameof(typeof(x))), "", "", NaN, "", "")
_mass_row(s::Session, kind::String, name::String, m::Unitful.Mass) =
    ContentRow(kind, name, format(s, m; role = :mass), Float64(ustrip(m)), unit_symbol(unit(m)), "")
_timing_text(s::Session, p::Addition) =
    BrewQuiver._on_timing(t -> t === nothing ? "" : format(s.units, t), p.timing)

"""
    NodeDetail

Everything a frontend shows when inspecting a node, from [`node_detail`](@ref): its
`summary` ([`NodeSummary`](@ref)), the [`ContentsDetail`](@ref) of its `initial` contents,
of its `contents` and of its `leftover` in the brew (`nothing` if not brewed), its
`incoming` and `outgoing` arrows ([`ArrowSummary`](@ref)s), and for a lot of one ingredient
or of a liquor the text of its `amount`, set with [`edit_amount!`](@ref), and its
`ingredient` (`""` otherwise; the ingredient is `""` for a liquor).
"""
struct NodeDetail
    summary::NodeSummary
    initial::ContentsDetail
    contents::Union{Nothing, ContentsDetail}
    leftover::Union{Nothing, ContentsDetail}
    incoming::Vector{ArrowSummary}
    outgoing::Vector{ArrowSummary}
    amount::String
    ingredient::String
end

"""
    node_detail(s::Session, label) -> NodeDetail

The [`NodeDetail`](@ref) of the node `label`, in the units of the session.
"""
function node_detail(s::Session, label::Symbol)
    q = s.quiver
    sm = node_summary(s, label)
    initial = q[label].initial
    contents = leftover_ = nothing
    if isbrewed(s)
        res = _res(s)
        contents = contents_detail(s, res[label])
        leftover_ = contents_detail(s, leftover(res, label))
    end
    incoming, outgoing = ArrowSummary[], ArrowSummary[]
    for p in predecessors(q, label), i in eachindex(q[p => label])
        push!(incoming, arrow_summary(s, p, label, i))
    end
    for d in successors(q, label), i in eachindex(q[label => d])
        push!(outgoing, arrow_summary(s, label, d, i))
    end
    amount, ingredient = "", ""
    if iszero(initial.liquid) && length(initial.solids) == 1
        ingredient = BrewQuiver._on_solid(_lot_ingredient, only(initial.solids))
        isempty(ingredient) || (amount = contents_text(s, initial))
    elseif isempty(initial.solids) && !iszero(initial.liquid)
        amount = contents_text(s, initial)
    end
    return NodeDetail(sm, contents_detail(s, initial), contents, leftover_, incoming, outgoing, amount, ingredient)
end
_lot_ingredient(p::Addition)::String = p.ingredient.name
_lot_ingredient(p)::String = ""

"""
    edit_amount!(s::Session, label, text)

Sets the amount of the lot `label` to what a user typed (see the `amount` of
[`NodeDetail`](@ref)), with a [`SetAmount`](@ref) applied to `s`: read with
[`parse_as`](@ref) in place of the amount of its ingredient (a mass, or a plain number for a
count), or of the volume of its liquor (the mass, for a salt or an acid dissolved). Throws an
`ArgumentError` for a text it cannot read, and the `CommandError` of a command refused.
"""
function edit_amount!(s::Session, label::Symbol, text::AbstractString)
    t = String(text)
    x = s.quiver[label].initial
    if iszero(x.liquid) && length(x.solids) == 1
        BrewQuiver._on_solid(p -> _edit_lot_amount!(s, label, p, t), only(x.solids))
    elseif isempty(x.solids) && !iszero(x.liquid)
        if iszero(x.liquid.water)
            _apply_amount!(s, label, parse_as(s, t, uconvert(u"kg", total_mass(x)); role = :agent), t)
        else
            _apply_amount!(s, label, parse_as(s, t, uconvert(u"L", volume(x)); role = :volume), t)
        end
    else
        _fail(() -> ":$label is not a lot of one ingredient or of a liquor: set its contents instead")
    end
    return nothing
end
function _edit_lot_amount!(s::Session, label::Symbol, p::Addition{<:AbstractIngredient, Float64}, t::String)
    r = _read_number(strip(t))
    (r === nothing || !isempty(strip(last(r)))) && _fail(() -> "the amount of $(p.ingredient.name) is a count, not $(repr(t))")
    return apply!(s, SetAmount(label, first(r)))
end
_edit_lot_amount!(s::Session, label::Symbol, p::Addition, t::String) =
    _apply_amount!(s, label, parse_as(s, t, p.amount; role = unit_role(p.ingredient)), t)
_edit_lot_amount!(s::Session, label::Symbol, p, t::String) =
    _fail(() -> ":$label is not a lot of one ingredient: set its contents instead")
_apply_amount!(s::Session, label::Symbol, ::Nothing, t::String) = _fail(() -> "the amount of :$label cannot be empty")
_apply_amount!(s::Session, label::Symbol, v::Unitful.Quantity, t::String) = apply!(s, SetAmount(label, v))
