# Notes for agents working on BrewQuiverUICore.jl

## Version

After a release (a tag `v0.0.x`), the first change to the package bumps the version: its PR
sets `version = "0.0.(x+1)"` in `Project.toml`. Later PRs keep that version until the
maintainer tags it. Never bump otherwise, and never move to `0.1.0`: that is the
maintainer's decision.

## WebAssembly

What a frontend calls must compile with WasmTarget.jl: see `wasm/README.md`, and run the
probes of `wasm/probes.jl` (on Julia 1.12, as CI does) for what you change.
