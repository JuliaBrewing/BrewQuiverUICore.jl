# The form of the ingredient of a lot, as a closed set of symbols a frontend can switch on
# to draw it.

"""
    LOT_FORMS

The forms [`lot_form`](@ref) gives a lot, one of:

- a fermentable: `:grain` (a grain), `:sugar` (a sugar or a dry extract: a powder),
  `:extract` (a liquid extract, a honey or a juice: a syrup), `:fruit`, or `:fermentable` for
  another kind;
- a hop: `:cone` (whole: leaf, wet leaf or plug), `:pellet` (pellets or powder),
  `:extract_hop` (an extract);
- a culture: `:dry` (dry yeast), `:slurry` (liquid, a slant, a culture or the dregs);
- `:salt` and `:acid`, an agent that dissolves in the water;
- `:water`, a water (a liquid of water and its minerals, nothing more);
- `:none`, anything else: a lot of a liquid such as a wort, of several ingredients, or
  empty.
"""
const LOT_FORMS = (:grain, :sugar, :extract, :fruit, :fermentable, :cone, :pellet,
                   :extract_hop, :dry, :slurry, :salt, :acid, :water, :none)

"""
    lot_form(s::Session, lot::Symbol) -> Symbol

The form of what the lot `lot` of the session `s` holds, one of [`LOT_FORMS`](@ref): from the
kind of a fermentable, the form of a hop or of a culture, and for an agent whether it is an
acid (it takes alkalinity away) or a salt. `:none` for a node that is not a lot (it has
predecessors). Throws an `ArgumentError` if there is no node `lot`.
"""
function lot_form(s::Session, lot::Symbol)
    q = s.quiver
    haskey(q, lot) || _fail(() -> "there is no node labelled :$lot")
    isempty(predecessors(q, lot)) || return :none
    return _form(q[lot].initial)
end

function _form(c::Contents)::Symbol
    l = c.liquid
    if length(c.solids) == 1
        iszero(l) || return :none
        return BrewQuiver._on_solid(_solid_form, c.solids[1])
    end
    isempty(c.solids) || return :none
    (l.extract > 0.0u"kg" || l.alcohol > 0.0u"kg" || l.isoalpha > 0.0u"mg") && return :none
    m = l.minerals
    # (only an acid takes alkalinity away: no water nor salt does)
    m.alkalinity < 0.0u"mg" && return :acid
    l.water > 0.0u"kg" && return :water
    return iszero(m) ? :none : :salt
end

_solid_form(p::Addition)::Symbol = BrewQuiver._on_ingredient(_ingredient_form, p.ingredient)
_solid_form(p)::Symbol = :none

function _ingredient_form(f::Fermentable)::Symbol
    k = f.kind
    k === :grain && return :grain
    (k === :sugar || k === :dry_extract) && return :sugar
    (k === :extract || k === :honey || k === :juice) && return :extract
    k === :fruit && return :fruit
    return :fermentable
end
function _ingredient_form(h::Hop)::Symbol
    f = h.form
    (f === :pellet || f === :powder) && return :pellet
    f === :extract && return :extract_hop
    return :cone
end
_ingredient_form(c::Culture)::Symbol = c.form === :dry ? :dry : :slurry
_ingredient_form(::Salt)::Symbol = :salt
_ingredient_form(::Acid)::Symbol = :acid
_ingredient_form(::AbstractIngredient)::Symbol = :none
