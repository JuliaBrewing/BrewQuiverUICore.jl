# The probes of the WebAssembly build: small entry points of BrewQuiverUICore with a Float64
# or String argument and a Float64 result, compiled with WasmTarget.jl, run in Node and
# compared with native Julia. See README.md.

using Unitful, UnitfulBrewing, BrewingFormulas, BrewQuiver, BrewQuiverUICore, WasmTarget
import BeerJSON

# the file of quivers of the single-batch template, as the app gives it to a session
const SINGLE_BATCH = let io = IOBuffer()
    writejson(io, template("single batch"))
    String(take!(io))
end

# a session from the text of a file of quivers
session_of(json::String) = Session(readjson(Quiver, IOBuffer(json)))

# a text as a number, to compare texts through Float64 results: the sum of its code units,
# each weighted by its position
function digest(t::String)
    d = 0.0
    i = 0
    for c in codeunits(t)
        i += 1
        d += i * Float64(c)
    end
    return d
end

# a gravity of a summary in sg, `NaN` where it does not apply: the value is narrowed to its
# concrete type first (`ustrip` on a `Union{Missing, ...}` fails in the WebAssembly build)
sg_of(x::Union{Missing, typeof(1.0u"sg")}) = x isa typeof(1.0u"sg") ? Float64(ustrip(x)) : NaN
# (the same for bitterness and alcohol)
ibu_of(x::Union{Missing, BrewQuiverUICore._IBU}) = x isa BrewQuiverUICore._IBU ? Float64(ustrip(x)) : NaN
pct_of(x::Union{Missing, BrewQuiverUICore._PCT}) = x isa BrewQuiverUICore._PCT ? Float64(ustrip(x)) : NaN

# a gravity as `format` shows it (its digest)
u_format(sg::Float64) = digest(format(sg * u"sg"))

# what a user typed in place of a volume of 27 L, as a volume in L: "25", "2500 mL", "6 gal"
u_parse(text::String) = (v = parse_as(text, 27.0u"L"); v === nothing ? NaN : Float64(ustrip(v)))

# a mass shown in the unit the preferences give malts (lb)
u_prefs(kg::Float64) = digest(format(UnitPreferences(; fermentable = u"lb"), kg * u"kg"; role = :fermentable))

# a session opened from its file: the original gravity of the chilled wort, from its summary
u_open(json::String) = sg_of(node_summary(session_of(json), :chilled).original_gravity)

# the same after an edit: the pale malt set to `kg`, with the command of the session
function u_apply(json::String)
    s = session_of(json)
    apply!(s, SetAmount(:pale, 5.0u"kg"))
    return sg_of(node_summary(s, :chilled).original_gravity)
end

# the same after the edit and its undo: back to the gravity before it
function u_undo(json::String)
    s = session_of(json)
    apply!(s, SetAmount(:pale, 5.0u"kg"))
    undo!(s)
    return sg_of(node_summary(s, :chilled).original_gravity)
end

# the results table of a session (the digest of its cells)
function u_table(json::String)
    t = results_table(session_of(json))
    d = 0.0
    for row in t.rows, cell in row
        d += digest(cell)
    end
    return d
end

# the bottled beer against a style (American Pale Ale): how many of its five measures are
# inside the ranges
u_style(json::String) = Float64(count(m -> m.inside, style_check(session_of(json), :bottles, find_style("18B")).measures))

# the layout of the quiver: the sum of the columns and rows of its nodes
function u_layout(json::String)
    p = layout(quiver(session_of(json)))
    d = 0.0
    for v in values(p)
        d += v[1] + 10v[2]
    end
    return d
end

# the length of the brew day, in hours, from the bookings of the vessels
u_timeline(json::String) = ustrip(u"hr", vessel_bookings(session_of(json)).makespan)

# the inspector: the detail of the kettle and of a lot, the fields of the boil, edits of what
# a user types in them (a time, an amount), and a gravity through the models in use (the
# digest of their texts)
function u_inspect(json::String)
    s = session_of(json)
    edit_arrow_field!(s, :kettle, :wort, 1, :time, "75")
    edit_amount!(s, :pale, "5 kg")
    d = 0.0
    k = node_detail(s, :kettle)
    for r in k.contents.solids
        d += digest(r.text) + digest(r.timing)
    end
    for r in k.contents.liquid
        d += digest(r.text)
    end
    p = node_detail(s, :pale)
    d += digest(p.amount) + digest(p.ingredient)
    for f in arrow_fields(s, :kettle, :wort)
        d += digest(f.text) + (f.editable ? 1.0 : 0.0)
    end
    for a in k.incoming
        d += digest(a.kind)
    end
    # (the model read through the closed set of BrewQuiver: its field has an abstract type)
    plato = BrewQuiver._on_gravity(eq -> uconvert(u"°P", 1.050u"sg", eq), models_in_use(s).gravity)
    return d + Float64(ustrip(plato))
end

# the positions of the nodes, once stored (in the nodeviews): the sum of their coordinates
function u_positions(json::String)
    s = session_of(json)
    layout!(s)
    d = 0.0
    for v in values(positions(s))
        d += v[1] + 10v[2]
    end
    return d
end

# the view of a node and the selection: a color set (`SetView`), a node and an arrow selected,
# one added and one removed; the number selected and the digest of the color
function u_select(json::String)
    s = session_of(json)
    apply!(s, SetView(:kettle, "color", "#aa3300"))
    select!(s, NodeRef(:kettle), ArrowRef(:kettle, :wort, 1))
    select!(s, Add(), NodeRef(:wort), NodeRef(:kettle))
    deselect!(s, ArrowRef(:kettle, :wort, 1))
    c = node_color(s, :kettle)
    return 100.0 * length(selection(s)) + (c isa String ? digest(c) : 0.0)
end

# a new quiver from a template (by its name), brewed: the original gravity of its chilled wort
u_template(name::String) = sg_of(node_summary(Session(template(name)), :chilled).original_gravity)

# the catalog: a search, a lot added by name (found, labelled, with its default amount),
# connected, and its ingredient changed; the number found, the label and the brew
function u_catalog(json::String)
    s = session_of(json)
    found = search_ingredients(s, "pale")
    l = add_lot!(s, "cascad")
    apply!(s, Connect(l, :kettle, Transfer(20u"g"; remaining = 15u"minute")))
    set_ingredient!(s, l, "Saaz")
    ibu = node_summary(s, :chilled).ibu
    # (narrowed before `ustrip`: on the `Union{Missing, ...}` itself the WebAssembly build
    # gives no number)
    return 1000.0 * length(found) + digest(String(l)) + (ibu isa Missing ? -1.0 : ustrip(ibu))
end

# the units window: a unit chosen by its index, the choices as data, and an amount shown in it
function u_units(json::String)
    s = session_of(json)
    set_units!(s, with_unit(units(s), :hop, 4))
    cs = unit_choices(s)
    hop = cs[2]
    return 100.0 * length(cs) + 10.0 * hop.chosen + digest(hop.choices[hop.chosen]) +
           digest(node_detail(s, :cascade).amount)
end

# the solver: the grain bill scaled for an original gravity given by the names of its measure
# and unit (as a solver window gives them), and the solution as data
function u_solve(json::String)
    s = session_of(json)
    sol = apply!(s, Solve(Target[Target(:chilled, "gravity", 13.0, "plato")], Amount(:pale, :crystal)))
    r = solution_rows(s, sol)
    t = r.targets[1]
    return (r.converged ? 1000.0 : 0.0) + digest(r.parameters[1].name * r.parameters[1].text) +
           digest(t.quantity * t.goal * t.reached) + digest(node_detail(s, :pale).amount)
end

# saving: a lot of gypsum added by name and connected to the mash, the quiver written to the
# text of its file (with the values of its brew) and opened again; the digest of the text and
# the sulfate of the mash of the session opened again
function u_save(json::String)
    s = session_of(json)
    l = add_lot!(s, "gypsum")
    apply!(s, Connect(l, :mash))
    text = quiver_text(s)
    s2 = session_of(text)
    return digest(text) + ustrip(u"mg/L", profile(result(s2)[:mash]).sulfate)
end

# the saved marker where the frontend saves the text itself: a session edited and its text
# taken, marked saved, edited again and undone; 1 for dirty and 0 for clean at the three
# moments, as the digits of the result (10, for clean, dirty, clean again)
function u_saved(json::String)
    s = session_of(json)
    apply!(s, SetAmount(:pale, 4.7u"kg"))
    quiver_text(s)
    mark_saved!(s)
    marked = isdirty(s) ? 1.0 : 0.0
    apply!(s, SetAmount(:pale, 4.8u"kg"))
    edited = isdirty(s) ? 1.0 : 0.0
    undo!(s)
    return 100.0 * marked + 10.0 * edited + (isdirty(s) ? 1.0 : 0.0)
end

# the models window: its data, the label and the names of the choices of each kind and the
# index of the one in use
function u_models(json::String)
    s = session_of(json)
    d = 0.0
    for c in model_choices(s)
        d += digest(c.label) + 1000.0 * c.chosen
        for t in c.choices
            d += digest(t)
        end
    end
    return d
end

# models chosen by their index, as a models window does, and brewed: Rager, Daniels and
# SugarGravity, then Mosher and SimpleABV with them, the bitterness, color and alcohol of the
# chilled wort and of the beer with each set; then solved with those models; and undone
function u_choose(json::String)
    s = session_of(json)
    x = 0.0
    apply!(s, set_model(s, :bitterness, 2))
    apply!(s, set_model(s, :color, 2))
    apply!(s, set_model(s, :gravity, 2))
    n = node_summary(s, :chilled)
    x += ibu_of(n.ibu) + digest(n.color)
    apply!(s, set_model(s, :color, 3))
    apply!(s, set_model(s, :abv, 2))
    b = node_summary(s, :beer)
    x += digest(b.color) + pct_of(b.abv)
    sol = apply!(s, Solve(Target[Target(:chilled, "gravity", 13.0, "plato")], Amount(:pale, :crystal)))
    x += digest(solution_rows(s, sol).targets[1].reached)
    for _ in 1:6
        undo!(s)
    end
    return x + 10.0 * sum(c.chosen for c in model_choices(s))
end

# the refractometer calculator: readings typed, the gravities and their texts with the
# default model, then with Terrill's linear fit chosen by its index; a reading left empty
function u_refract(json::String)
    s = session_of(json)
    r = refractometer(s, "12", "6.5")
    x = sg_of(r.final_gravity) + digest(r.original_text) + digest(r.final_text) + digest(r.model)
    apply!(s, set_model(s, :refractometer, 2))
    r = refractometer(s, "12 Brix", "6.5")
    x += sg_of(r.final_gravity) + digest(r.final_text) + digest(r.model)
    r = refractometer(s, "12", "")
    return x + (r.final_gravity === nothing ? 1000.0 : 0.0) + digest(r.original_text)
end

# what each lot gives to the beer: the shares, the points, the IBU and the texts of each lot
# (narrowed before use: a measure is `missing` where it does not apply)
f_or(x::Union{Missing, Float64}) = x isa Float64 ? x : -1.0
function u_contrib(json::String)
    s = session_of(json)
    d = 0.0
    for c in lot_contributions(s, :beer)
        d += digest(String(c.label)) + 1000.0 * (f_or(c.gravity) + f_or(c.color) + f_or(c.bitterness))
        d += f_or(c.gravity_points) + ibu_or(c.ibu)
        d += digest(c.gravity_text) + digest(c.color_text) + digest(c.bitterness_text)
    end
    return d
end

# the forms of the lots: those of the single batch, and of a lot of each other form added
# (a salt, an acid, a liquid extract, whole hops, a liquid yeast; as `Contents`: building
# them from `ingredient => amount` reads a caught error), as their places in LOT_FORMS
function form_index(f::Symbol)
    for (i, x) in enumerate(LOT_FORMS)
        x === f && return i
    end
    return 0
end
function u_forms(json::String)
    s = session_of(json)
    apply!(s, AddNode(:gypsum, Contents(Salt(Gypsum()) => 4.0u"g")))
    apply!(s, AddNode(:lactic, Contents(Acid(LacticAcid(); name = "Lactic acid") => 2.0u"mL")))
    apply!(s, AddNode(:lme, Contents(Fermentable("LME"; kind = :extract) => 1.0u"kg")))
    apply!(s, AddNode(:whole, Contents(Hop("Whole"; alpha = 0.05, form = :leaf) => 0.01u"kg")))
    apply!(s, AddNode(:liquid_yeast, Contents(Culture("Liquid"; form = :liquid) => 1.0)))
    d = 0.0
    for (k, n) in enumerate(nodes(s.quiver))
        d += k * form_index(lot_form(s, n))
    end
    for c in lot_contributions(s, :beer)
        d += 100.0 * form_index(c.form)
    end
    return d
end

# The texts of the sample documents of BeerJSON.jl that hold a recipe (those BrewQuiver
# refuses to import included), and a text that is not JSON: the probes of the import of a
# recipe from a text are run on each
function recipe_samples()
    samples = joinpath(pkgdir(BeerJSON), "test", "samples")
    out = String["{ not json"]
    for d in sort!(readdir(samples; join = true))
        isdir(d) || continue
        for name in sort!(readdir(d))
            endswith(name, ".json") || continue
            text = read(joinpath(d, name), String)
            r = try_recipe_names_text(text)
            r isa Vector{String} && !isempty(r) && push!(out, text)
        end
    end
    return out
end
const RECIPE_SAMPLES = recipe_samples()

# a quantity of a summary, -1 where it does not apply (narrowed to its concrete type first)
ibu_or(x::Union{Missing, BrewQuiverUICore._IBU}) = x isa BrewQuiverUICore._IBU ? Float64(ustrip(x)) : -1.0
sg_or(x::Union{Missing, typeof(1.0u"sg")}) = x isa typeof(1.0u"sg") ? Float64(ustrip(x)) : -1.0

# the names of the recipes of a text: their number and a digest of them, or the reason of the
# failure
function u_recipe_names(json::String)
    r = try_recipe_names_text(json)
    r isa ImportFailure && return digest(r.reason)
    d = 1000.0 * length(r)
    for n in r
        d += digest(n)
    end
    return d
end

# the first recipe of a text imported as a session (or the reason it is not): the number of
# its nodes, its first labels, and the bitterness and original gravity of its last node; and
# the reason a recipe past the last is not there
function u_import(json::String)
    d = 0.0
    s = try_import_recipe_text(json)
    if s isa ImportFailure
        d += digest(s.reason)
    else
        ns = node_summaries(s)
        d += 1000.0 * length(ns)
        for i in 1:min(3, length(ns))
            d += digest(String(ns[i].label))
        end
        d += ibu_or(ns[end].ibu) + sg_or(ns[end].original_gravity)
    end
    f = try_import_recipe_text(json, 99)
    return d + (f isa ImportFailure ? 10.0 * digest(f.reason) : 0.0)
end

# the entries compiled for the probes with a String: taking a JavaScript string
for f in (:u_parse, :u_open, :u_apply, :u_undo, :u_table, :u_style, :u_layout, :u_timeline, :u_inspect,
          :u_positions, :u_select, :u_template, :u_catalog, :u_units, :u_solve, :u_save, :u_saved, :u_models, :u_choose, :u_refract, :u_recipe_names, :u_import, :u_contrib, :u_forms)
    @eval $(Symbol(f, :_js))(x::WasmTarget.WasmExternRef) = $f(WasmTarget.from_js_string(x))
end

# the probes: name, function, argument types and arguments, and whether it is a known gap
# (not compiling yet: reported, without failing the run); `js` is the entry compiled for a
# probe with a String. `args` is one tuple of arguments, or a vector of them: the module is
# then compiled once and called on each, and each result compared with native
const PROBES = [
    (name = "u_format", f = u_format, types = (Float64,), args = (1.0523,), js = nothing, gap = false),
    (name = "u_parse", f = u_parse, types = (String,), args = ("2500 mL",), js = u_parse_js, gap = false),
    (name = "u_prefs", f = u_prefs, types = (Float64,), args = (4.5,), js = nothing, gap = false),
    (name = "u_open", f = u_open, types = (String,), args = (SINGLE_BATCH,), js = u_open_js, gap = false),
    (name = "u_apply", f = u_apply, types = (String,), args = (SINGLE_BATCH,), js = u_apply_js, gap = false),
    (name = "u_undo", f = u_undo, types = (String,), args = (SINGLE_BATCH,), js = u_undo_js, gap = false),
    (name = "u_table", f = u_table, types = (String,), args = (SINGLE_BATCH,), js = u_table_js, gap = false),
    (name = "u_style", f = u_style, types = (String,), args = (SINGLE_BATCH,), js = u_style_js, gap = false),
    (name = "u_layout", f = u_layout, types = (String,), args = (SINGLE_BATCH,), js = u_layout_js, gap = false),
    (name = "u_timeline", f = u_timeline, types = (String,), args = (SINGLE_BATCH,), js = u_timeline_js, gap = false),
    (name = "u_inspect", f = u_inspect, types = (String,), args = (SINGLE_BATCH,), js = u_inspect_js, gap = false),
    (name = "u_positions", f = u_positions, types = (String,), args = (SINGLE_BATCH,), js = u_positions_js, gap = false),
    (name = "u_select", f = u_select, types = (String,), args = (SINGLE_BATCH,), js = u_select_js, gap = false),
    (name = "u_template", f = u_template, types = (String,), args = ("single batch",), js = u_template_js, gap = false),
    (name = "u_catalog", f = u_catalog, types = (String,), args = (SINGLE_BATCH,), js = u_catalog_js, gap = false),
    (name = "u_units", f = u_units, types = (String,), args = (SINGLE_BATCH,), js = u_units_js, gap = false),
    (name = "u_solve", f = u_solve, types = (String,), args = (SINGLE_BATCH,), js = u_solve_js, gap = false),
    (name = "u_save", f = u_save, types = (String,), args = (SINGLE_BATCH,), js = u_save_js, gap = false),
    (name = "u_choose", f = u_choose, types = (String,), args = (SINGLE_BATCH,), js = u_choose_js, gap = false),
    (name = "u_refract", f = u_refract, types = (String,), args = (SINGLE_BATCH,), js = u_refract_js, gap = false),
    (name = "u_recipe_names", f = u_recipe_names, types = (String,), args = [(t,) for t in RECIPE_SAMPLES],
     js = u_recipe_names_js, gap = false),
    (name = "u_import", f = u_import, types = (String,), args = [(t,) for t in RECIPE_SAMPLES],
     js = u_import_js, gap = false),
    (name = "u_contrib", f = u_contrib, types = (String,), args = (SINGLE_BATCH,), js = u_contrib_js, gap = false),
    (name = "u_forms", f = u_forms, types = (String,), args = (SINGLE_BATCH,), js = u_forms_js, gap = false),
    (name = "u_saved", f = u_saved, types = (String,), args = (SINGLE_BATCH,), js = u_saved_js, gap = false),
    (name = "u_models", f = u_models, types = (String,), args = (SINGLE_BATCH,), js = u_models_js, gap = false),
]
