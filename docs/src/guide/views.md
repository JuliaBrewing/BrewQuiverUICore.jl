# View data and layout

```@setup views
using BrewQuiverUICore, BrewQuiver, Unitful, UnitfulBrewing
include(joinpath(pkgdir(BrewQuiverUICore), "docs", "quivers.jl"))
s = Session(single_batch())
```

Frontends render plain data with Unitful quantities, `missing` where a value does not
apply, and format them at the last moment. The summaries ([`NodeSummary`](@ref),
[`ArrowSummary`](@ref)) and the results table have concrete types, each quantity in a fixed
unit (volumes in L, gravities in sg, ...), so that frontends compiled to WebAssembly can use
them.

## Formatting and parsing

[`format`](@ref) shows a quantity with the decimals of its unit ([`display_digits`](@ref)),
in a display unit ([`display_unit`](@ref): grams below a kilogram, millilitres below a
litre):

```@example views
format.([1.0523u"sg", 23.14u"L", 0.3u"kg", 5.23u"percent", 34.6u"IBU", 4u"L/hr", 60u"minute"])
```

[`parse_value`](@ref) reads what users type, and what `format` writes:

```@example views
parse_value.(["4.8 kg", "95%", "70 min", "4 L/h", "10 min remaining", "–"])
```

A number typed without a unit is in the unit of the value it replaces, as shown
([`input_unit`](@ref)): no unit is guessed from its size.

```@example views
parse_value("25", 27.0u"L"), parse_value("2500 mL", 27.0u"L"), parse_value("250", 0.3u"kg")
```

## Preferred units

Each kind of quantity (a *role*: the amounts of malts, of hops, of cultures, of salts;
volumes, temperatures, gravities, colors, absorptions, rates) is shown and typed in the
unit of the [`UnitPreferences`](@ref) of the session ([`UNIT_CHOICES`](@ref) lists the
choices). Frontends read them from a configuration file shared by all of them
([`load_units`](@ref), [`save_units`](@ref), [`units_path`](@ref)).

```@example views
us = UnitPreferences(fermentable = u"lb", hop = u"oz", volume = u"gal", temperature = u"°F",
                     gravity = u"°P")
s2 = Session(single_batch(); units = us)
x = node_summary(s2, :wort)
(node_summary(s2, :pale).contents, format(s2, x.volume), format(s2, x.gravity),
 format(s2, x.temperature))
```

A number typed without a unit is in the unit shown, or for an empty field in the preferred
unit of its role:

```@example views
(parse_value(s2, "10", 4.5u"kg"; role = :fermentable), parse_value(s2, "1.5", nothing; role = :hop))
```

## Nodes and arrows

```@example views
x = node_summary(s, :wort)
(x.kind, format(x.volume), format(x.gravity), format(x.ibu), x.color)
```

```@example views
[(a.source, a.destination, a.index, a.kind, format(a.moved_mass)) for a in arrow_summaries(s)][1:4]
```

[`node_color`](@ref) is the user's color, or the color of the beer from its SRM, or that of
the malt of a lot. [`vessel_groups`](@ref) groups the nodes by vessel, the lots first:

```@example views
vessel_groups(s)
```

[`node_detail`](@ref) has everything an inspector shows, as a [`NodeDetail`](@ref): the
summary, the initial contents, the contents and leftover in the brew, as
[`ContentsDetail`](@ref)s (rows of solids, of the liquid and of the minerals, in the units of
the session), the arrows in and out, and for a lot its amount and ingredient:

```@example views
d = node_detail(s, :kettle)
[(r.name, r.text, r.timing) for r in d.contents.solids]
```

```@example views
p = node_detail(s, :pale)
(p.ingredient, p.amount)
```

[`edit_amount!`](@ref) sets the amount of a lot from what a user typed. The fields of an
arrow, for its inspector, are [`arrow_fields`](@ref) ([`ArrowField`](@ref)s), and
[`edit_arrow_field!`](@ref) sets one from what a user typed:

```@example views
[(f.label, f.text, f.editable) for f in arrow_fields(s, :kettle, :wort)]
```

The rows of BrewQuiver's contents, with their own values, are also given by
[`solid_rows`](@ref), [`liquor_rows`](@ref) and [`mineral_rows`](@ref):

```@example views
[(r.name, format(r.amount), format(r.timing)) for r in solid_rows(result(s)[:kettle])]
```

[`fields`](@ref) describes the fields of an arrow or of equipment, for forms, with the units
they accept:

```@example views
[(f.label, format(f.value), string.(f.units), f.optional ? "optional" : "") for f in fields(Boil())]
```

## Tables, timeline and solutions

```@example views
t = results_table(s)
t.header
```

Its rows are strings, as [`format`](@ref) shows the values in the units of the session:

```@example views
t.rows[findfirst(r -> r[1] == "wort", t.rows)]
```

The parameters of an arrow are [`ArrowParameter`](@ref)s, with their text for display and
their value as a number in a unit:

```@example views
[(p.label, p.text, p.value, p.unit) for p in arrow_summary(s, :cascade, :kettle, 2).parameters]
```

## Styles

[`style_check`](@ref) compares a product of the brew with a style of the BJCP 2021
guidelines ([`BJCP_STYLES`](@ref), found with [`find_style`](@ref) or [`search_styles`](@ref)):
the value, the range and whether it is inside, for OG, FG, ABV, IBU and color.

```@example views
c = style_check(s, :bottles, "Best Bitter")
[(m.name, round(m.value; digits = 3), m.min, m.max, m.unit, m.inside) for m in c.measures]
```

```@example views
k = only(r for r in timeline_rows(s; start = 8u"hr") if r.label == :kettle)
(k.label, k.vessel, uconvert(u"hr", k.arrive), uconvert(u"hr", k.leave))
```

```@example views
b = vessel_bookings(s)
([v for (v, _) in b.vessels], format(uconvert(u"d", b.makespan)), b.overlaps)
```

[`solution_rows`](@ref) shows the solution of a [`Solve`](@ref):

```@example views
sol = apply!(s, Solve(:fermentor => gravity => 1.050u"sg", Amount(:pale, :crystal)))
[(t.node, t.quantity, format(t.goal), format(t.reached)) for t in solution_rows(sol).targets]
```

With the session, [`solution_rows`](@ref)`(s, sol)` gives the same as concrete data with
texts ([`SolutionRows`](@ref)), which the WebAssembly build can make:

```@example views
r = solution_rows(s, sol)
([(p.name, p.text) for p in r.parameters], [(t.quantity, t.goal, t.reached) for t in r.targets])
```

## Layout

[`layout`](@ref) places each node in the layer of its longest path from a source (a lot
just before its first destination), and orders the layers by barycenters, keeping the nodes
of each vessel together:

```@example views
p = layout(quiver(s))
[n => p[n] for n in (:pale, :mash, :kettle, :wort, :fermentor)]
```

[`layout!`](@ref) writes the positions into the nodeviews as one undoable step, and
[`positions`](@ref) gives the stored positions, or the layout for the nodes without one.
[`crossings`](@ref) counts the arrows that cross:

```@example views
crossings(quiver(s), p)
```
