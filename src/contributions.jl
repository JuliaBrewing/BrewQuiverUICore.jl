# What each lot contributes to a product: its share of the gravity points, of the colour and
# of the bitterness, as view data for a table of lots (BrewQuiver's `contributions`).

"""
    LotContribution

What a lot gives to a product, as [`lot_contributions`](@ref) has it for a table of lots.
Each measure is `missing`, with the text `""`, where it does not apply to the lot (the
bitterness of a malt, the gravity and the colour of a hop), so that a table leaves the cell
blank rather than showing a zero:

- `label`: the lot; `form`, the form of what it holds (see [`lot_form`](@ref));
- `gravity`: its share, 0 to 1, of the extract behind the original gravity of the product;
  `gravity_points`, the points of that original gravity it gives (the share times
  1000 × (OG − 1), in sg);
- `color`: its share of the colour units of the product (lb × °L: the colour of the product
  is not proportional to them, so no colour is given for a lot);
- `bitterness`: its share of the iso-alpha acids of the product; `ibu`, the bitterness it
  gives (the share times the IBU of the product);
- `gravity_text`, `color_text`, `bitterness_text`: those as a table shows them, e.g.
  `"62% · 31.2 points"`, `"45%"`, `"80% · 24.1 IBU"`.

A measure applies to a lot that gives some of it, and to a lot of a kind that can (a
fermentable for the gravity and the colour, a hop for the bitterness), even if none of it
reaches the product.
"""
struct LotContribution
    label::Symbol
    form::Symbol
    gravity::Union{Missing, Float64}
    gravity_points::Union{Missing, Float64}
    gravity_text::String
    color::Union{Missing, Float64}
    color_text::String
    bitterness::Union{Missing, Float64}
    ibu::Union{Missing, _IBU}
    bitterness_text::String
end

"""
    lot_contributions(s::Session, product::Symbol) -> Vector{LotContribution}

What each lot of the session `s` gives to the `product` (a node, normally a beer: in a
parti-gyle each beer has its own), in the order of the brew: its share of the gravity
points, of the colour and of the bitterness of the product, and the points and the IBU it
gives (see [`LotContribution`](@ref), and BrewQuiver's `contributions`, which works them out
exactly by following what each lot releases into the liquid). While the session is not
brewed, every measure is `missing`. Throws an `ArgumentError` if there is no node `product`.
"""
function lot_contributions(s::Session, product::Symbol)
    q = s.quiver
    haskey(q, product) || _fail(() -> "there is no node labelled :$product")
    out = LotContribution[]
    if !isbrewed(s)
        for n in nodes(q)
            isempty(predecessors(q, n)) && push!(out, _no_contribution(n, _form(q[n].initial)))
        end
        return out
    end
    res = _res(s)
    c = res[product]
    g = _models(s).gravity
    points = BrewQuiver._on_gravity(eq -> 1000.0 * (ustrip(u"sg", original_gravity(c; eq)) - 1.0), g)
    total_ibu = BrewQuiver._on_gravity(eq -> _in(_IBU, ibu(c; eq)), g)
    for x in contributions(res, q, product)
        kind = _lot_kind_of(q[x.lot].initial)
        fermentable, hop = kind == "fermentable", kind == "hop"
        has_g = fermentable || x.extract > 0.0u"kg"
        has_c = fermentable || x.color > 0.0
        has_b = hop || x.isoalpha > 0.0u"mg"
        gp = x.extract_share * points
        b = x.isoalpha_share * total_ibu
        push!(out, LotContribution(x.lot, _form(q[x.lot].initial),
            has_g ? x.extract_share : missing, has_g ? gp : missing,
            has_g ? _percent(x.extract_share) * " · " * format(gp; digits = 1) * " points" : "",
            has_c ? x.color_share : missing, has_c ? _percent(x.color_share) : "",
            has_b ? x.isoalpha_share : missing, has_b ? b : missing,
            has_b ? _percent(x.isoalpha_share) * " · " * format(ustrip(b); digits = 1) * " IBU" : ""))
    end
    return out
end

_no_contribution(n::Symbol, form::Symbol) =
    LotContribution(n, form, missing, missing, "", missing, "", missing, missing, "")

# a share as a percentage
_percent(x::Float64) = format(100.0 * x; digits = 0) * "%"

# the kind of the ingredient of a lot ("fermentable", "hop", ...), "" for a lot of no single
# ingredient (water, a salt dissolved, a liquid)
_lot_kind_of(c::Contents)::String =
    length(c.solids) == 1 ? BrewQuiver._on_solid(_lot_kind, c.solids[1]) : ""
