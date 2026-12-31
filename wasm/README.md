# WebAssembly probes

Entry points of BrewQuiverUICore compiled to WebAssembly with
[WasmTarget.jl](https://github.com/GroupTherapyOrg/WasmTarget.jl), run in Node and compared
with native Julia, for the web build of BrewQuiverApp.jl (Strata + WasmTarget), which runs
the engine and this package in the browser. This folder is its own environment, not a
dependency of the package. (After the probes of BrewQuiver.jl.)

```bash
julia --project=wasm -e 'using Pkg; Pkg.instantiate()'
julia --project=wasm wasm/run.jl            # all the probes, or name some: u_open u_apply
```

Julia 1.12 or 1.13 (as WasmTarget) and Node 22 or later are needed. Each probe prints its
compile time, the size of the `.wasm` and the native and wasm results, or the verifier
errors of its rejection, whose full text is written to `wasm/build/<probe>.rejection.txt`.
The run fails if a probe does not compile or its result differs from native, except for the
probes marked `gap = true`, known not to compile yet (none, now). CI runs them
(`.github/workflows/wasm.yml`).

The probes take a number or the text of a file of quivers (the single-batch template),
passed as a JavaScript string, and return a number; a text (from `format`, the results
table) is compared through a digest of its characters.

| Probe | What it computes |
|:------|:-----------------|
| `u_format(sg)` | a gravity as `format` shows it |
| `u_parse(text)` | what a user typed in place of a volume (`"2500 mL"`), in L, with `parse_as` |
| `u_prefs(kg)` | a mass of malt shown in the unit of the preferences (lb) |
| `u_open(json)` | a session opened from its file: the original gravity of the chilled wort, from its `node_summary` |
| `u_apply(json)` | the same after `apply!` of `SetAmount` |
| `u_undo(json)` | the same after the edit and `undo!` |
| `u_table(json)` | the `results_table` of the session |
| `u_style(json)` | the bottled beer against a style (`style_check`): the measures inside its ranges |
| `u_layout(json)` | the `layout` of the quiver |
| `u_timeline(json)` | the length of the brew day, from `vessel_bookings` |
| `u_inspect(json)` | the inspector: `node_detail`, `arrow_fields`, `edit_arrow_field!`, `edit_amount!`, `models_in_use` |
| `u_positions(json)` | the positions of the nodes once stored, from `positions` |
| `u_select(json)` | a color set with `SetView`, and `select!`, `Add()` and `deselect!` |
| `u_template(name)` | a new quiver from a `template`, brewed: the original gravity of its chilled wort |
| `u_catalog(json)` | `search_ingredients`, a lot added by name (`add_lot!`), connected, and its ingredient changed (`set_ingredient!`) |
| `u_units(json)` | a unit chosen by its index (`with_unit`), the choices as data (`unit_choices`), and an amount shown in it |
| `u_solve(json)` | `Solve` for an original gravity given by names, and `solution_rows(s, sol)` |
| `u_save(json)` | a lot of gypsum added and connected, the quiver written with `quiver_text` and opened again |
| `u_choose(json)` | models chosen by index (`set_model`), brewed with two different sets, solved with them, and undone |
| `u_refract(json)` | the refractometer calculator (`refractometer`) with readings typed, with the default model and with the other chosen by index |
| `u_recipe_names(json)` | the names of the recipes of a BeerJSON text (`try_recipe_names_text`): their number and a digest, or the reason of the failure; on each sample of BeerJSON.jl with a recipe, and on a text that is not JSON |
| `u_import(json)` | the first recipe of a BeerJSON text imported as a session (`try_import_recipe_text`): its nodes, first labels, bitterness and original gravity, or the reason it is not imported; and the reason for a recipe past the last; on the same texts |
| `u_contrib(json)` | what each lot gives to the beer (`lot_contributions`): its shares of the gravity points, the colour and the bitterness, its points and IBU, and their texts |
| `u_forms(json)` | the form of each lot (`lot_form`, and the `form` of `lot_contributions`), with a salt, an acid, a liquid extract, whole hops and a liquid yeast added |
| `u_saved(json)` | the saved marker of a session whose text the frontend saves: `mark_saved!`, then an edit, then undone |
| `u_models(json)` | the data of the models window (`model_choices`): the labels, the names of the choices and the one in use |

## For a frontend in the browser

- Open a session from the text of a file: `Session(readjson(Quiver, IOBuffer(text)))`. The
  file input and output of the package (opening and saving files, the units file) stays
  native; the web host gives and takes the texts.
- Parse what a user types with `parse_as(s, text, current)`, which gives a value of the type
  of `current` (a command built with it has a concrete type), not with `parse_value`, whose
  value can be of any unit.
- Build the inspector from `node_detail` (a `NodeDetail`, with the rows of the contents) and
  `arrow_fields` (`ArrowField`s), and edit what the user types in them with
  `edit_arrow_field!` and `edit_amount!`: they read it with the type of the field, so no
  value of an engine type passes through the frontend.
- Narrow a value of the view data that may be `missing` (`Union{Missing, Q}`) to its concrete
  type before using it (`x isa Q ? ustrip(x) : NaN`): `ustrip` on the union fails.
- Choose models by their index in `model_choices` (`set_model(s, kind, i)`), as a models
  window does: the session keeps BrewQuiver's `Models`, one type whatever the models in it,
  so the brew with any of them is compiled once. A model read from a `Models` has an
  abstract type: pass it to a formula through BrewQuiver's closed sets of models
  (`_on_gravity`, `_on_color`, ...), as `src/views.jl` does.
- Import a BeerJSON recipe from the text of the file the user picks, with
  `try_recipe_names_text` and `try_import_recipe_text`: a failure is an `ImportFailure`
  with a fixed reason, since an error caught has no text here.
- What differs from the native build, by the extension
  `ext/BrewQuiverUICoreWasmTargetExt.jl`:
  - the warnings of the engine are silenced (BrewQuiver's own build silences them), so the
    warnings are those of UICore (vessels overfilled), not those of the mash pH;
  - an error caught has no text of its own (a refused command says "not valid");
  - an imported recipe keeps no warnings of the import, and a `library` does not complete
    its records (BrewQuiver refuses one in this build);
  - undo and redo restore copies of the quiver and of the models, and quick successive edits are not merged
    (there is no clock).

## Keeping the code compilable

The rules of BrewQuiver's `CONTRIBUTING.md` ("WebAssembly") hold here too: no call on a value
of an abstract type (solids, ingredients, timings, arrows go through BrewQuiver's closed sets
`_on_solid`, `_on_ingredient`, `_on_timing`, `_on_arrow`; the units of the preferences
through `_on_choice`, the units typed through `_on_read_unit`), no `Any` containers, no
regular expressions, `Printf`, logging or `show` of Unitful values on the compiled paths, and
no reading of an error caught: such a function is replaced in the extension.
