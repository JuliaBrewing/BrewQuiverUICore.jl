# Loaded with WasmTarget.jl: replaces, in the WebAssembly build only, what WebAssembly can't
# compile. The native methods are untouched. See wasm/README.md.
module BrewQuiverUICoreWasmTargetExt

using BrewQuiverUICore, BrewQuiver, WasmTarget
const UI = BrewQuiverUICore

# the session brews with the default models (the choice of models stays native: each choice
# would compile the brew again), so its models and its brew have concrete types
WasmTarget.@wasm_overlay UI._models(s::UI.Session) = BrewQuiver.DEFAULT_MODELS
WasmTarget.@wasm_overlay UI.models_in_use(s::UI.Session) = BrewQuiver.DEFAULT_MODELS
WasmTarget.@wasm_overlay UI._res(s::UI.Session) =
    s.result::BrewQuiver.BrewResult{typeof(BrewQuiver.DEFAULT_MODELS)}

# so the models window (`model_choices`) shows the default models here, and the command that
# would change them is refused rather than taken and then ignored by the brew
const OTHER_MODELS = "not in the web version, which brews with the default models"
WasmTarget.@wasm_overlay UI.validate(c::UI.SetModels, q::BrewQuiver.Quiver) =
    throw(UI.CommandError("Use other models", OTHER_MODELS))
WasmTarget.@wasm_overlay UI.set_model(s::UI.Session, kind::Symbol, i::Int) =
    throw(UI.CommandError("Use other models", OTHER_MODELS))

# the warnings of the engine go through logging natively, which this build can't compile;
# the engine silences them in this build
WasmTarget.@wasm_overlay UI.collecting(f) = (f(), String[])

# errors caught can't be read: the functions that catch them catch any, as a refusal with a
# message of its own
const NO_TEXT = "not valid (the WebAssembly build has no text for it)"

WasmTarget.@wasm_overlay function UI._try_brew(s::UI.Session, prev, from)
    try
        return first(UI.collecting(() -> UI._brew(s.quiver, UI._models(s), prev, from)))
    catch
        return "the quiver does not brew"
    end
end

WasmTarget.@wasm_overlay function UI._try_perform!(s::UI.Session, cmd::UI.EditCommand, rec)
    try
        return UI.perform!(s, cmd)
    catch
        rec isa UI.Snapshot && UI._revert!(s, rec)
        throw(UI.CommandError(UI.describe(cmd), NO_TEXT))
    end
end

WasmTarget.@wasm_overlay function UI._try_mash_ph(c::BrewQuiver.Contents)::Tuple{Union{Missing, Float64}, Vector{String}}
    try
        return float(UI.mash_ph(c)), String[]
    catch
        return missing, String[NO_TEXT]
    end
end

# the arguments not valid: thrown with a message of its own (the messages print values)
WasmTarget.@wasm_overlay function UI._fail(message)
    @inline
    throw(ArgumentError("not valid (the WebAssembly build has no text for it)"))
end

# the nodes changed by a brew: compared by their total mass, the volume and the temperature
# of their liquid and the mass of each solid (natively by `≈` of BrewQuiver, which this
# build can't compile)
WasmTarget.@wasm_overlay function UI._same(a::BrewQuiver.Contents, b::BrewQuiver.Contents)
    close(x, y) = isapprox(x, y; rtol = 1e-8, atol = 1e-10)
    close(UI._val(total_mass(a)), UI._val(total_mass(b))) || return false
    close(UI._val(volume(a.liquid)), UI._val(volume(b.liquid))) || return false
    close(UI._val(temperature(a.liquid)), UI._val(temperature(b.liquid))) || return false
    length(a.solids) == length(b.solids) || return false
    for i in eachindex(a.solids)
        close(BrewQuiver._on_solid(UI._kg_of, a.solids[i]), BrewQuiver._on_solid(UI._kg_of, b.solids[i])) || return false
    end
    return true
end


# the history keeps copies of the quiver (its commands can't be dispatched on later): before
# each step, to undo it, and after it, to redo it
WasmTarget.@wasm_overlay UI._record_before(s::UI.Session, cmd::UI.EditCommand) =
    UI.QuiverCopy(UI._copy_quiver(s.quiver))
WasmTarget.@wasm_overlay UI._with_after(step::UI.Applied, s::UI.Session) =
    UI.Applied(step.command, step.record, step.affected, step.description, step.key, step.layout,
               UI._copy_quiver(s.quiver))

WasmTarget.@wasm_overlay function UI._revert_steps!(s::UI.Session, steps::Vector{UI.Applied})
    isempty(steps) && return s
    rec = first(steps).record::UI.QuiverCopy
    s.quiver = UI._copy_quiver(rec.quiver)
    UI._all_layout(steps) ? empty!(s.changed) : UI._restore_brew!(s, UI.AllNodes())
    return s
end

WasmTarget.@wasm_overlay function UI._redo_steps!(s::UI.Session, steps::Vector{UI.Applied})
    s.quiver = UI._copy_quiver(last(steps).after::UI.QuiverType)
    return steps
end


# no clock in this build: edits are not merged (the time is never within the window)
WasmTarget.@wasm_overlay UI._now(h::UI.History) = NaN


# the numbers typed beyond the exact fast path of their parsing (more than 15 significant
# digits, or powers of ten beyond 1e22): by the powers of ten (natively by Base's parsing,
# a C call)
WasmTarget.@wasm_overlay UI._slow_decimal(mantissa, e10, text) = Float64(mantissa) * 10.0^e10

end
