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
probes marked `gap = true`, known not to compile yet. CI runs them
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

A value of the view data that may be `missing` (`Union{Missing, Q}`) is narrowed to its
concrete type before it is used (`x isa Q ? ustrip(x) : NaN`): `ustrip` on the union fails in
the WebAssembly build.

The file input and output of the package (opening and saving files, the units file) stays
native: the web host gives the text of a file instead.
