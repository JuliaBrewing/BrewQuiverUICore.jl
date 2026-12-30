# Compiles the probes of probes.jl to WebAssembly with WasmTarget.jl, runs them in Node and
# compares them with native Julia. Run with `julia --project=wasm wasm/run.jl [names...]`
# from the package folder; it exits with an error if a probe that is not a known gap does not
# compile or differs from native. (After the probes of BrewQuiver.jl.)

using WasmTarget
include("probes.jl")

const BUILD = joinpath(@__DIR__, "build")
mkpath(BUILD)

# the verifier errors of a rejection: its summary and the root errors (not cascading)
function verifier_errors(msg)
    summary = match(r"TrimVerifier summary: [^\n]*", msg)
    roots = [m.match for m in eachmatch(r"Verifier error #\d+[^\n]*", msg)
             if !occursin("(cascading", m.match) && !occursin("(same root site", m.match)]
    return summary === nothing ? "" : summary.match, roots
end

# the entry compiled for a probe: its function, or its entry taking JavaScript strings
entry(p) = WasmTarget.Entry(something(p.js, p.f), map(T -> T === String ? WasmTarget.WasmExternRef : T, p.types);
                            name = p.name)

# the argument sets of a probe: its `args`, or each of them when it is a vector of tuples (the
# module is compiled once, and called on each)
argsets(p) = p.args isa AbstractVector ? p.args : [p.args]

# the JSON of an argument
jsonarg(a) = a isa String ? BrewQuiver.JSON.json(a) : repr(a)

function probe(p; verbose = true)
    sets = argsets(p)
    natives = [p.f(a...) for a in sets]
    t0 = time()
    bytes = try
        WasmTarget.compile([entry(p)]; config = WasmTarget.Config(exception_mode = :control))
    catch err
        err isa WasmTarget.RejectionError || rethrow()
        err
    end
    t = round(time() - t0; digits = 1)
    if bytes isa WasmTarget.RejectionError
        msg = sprint(showerror, bytes)
        write(joinpath(BUILD, p.name * ".rejection.txt"), msg)
        summary, roots = verifier_errors(msg)
        println("$(p.name): rejected after $t s: $summary", p.gap ? " (a known gap)" : "")
        verbose && foreach(r -> println("  ", first(r, 300)), first(roots, 12))
        return (name = p.name, ok = p.gap)
    end
    file = joinpath(BUILD, p.name * ".wasm")
    write(file, bytes)
    # (all the argument sets in one run: a sequence of calls of the entry)
    callsfile = joinpath(BUILD, p.name * ".calls.json")
    write(callsfile, "{\"calls\":[" * join(("[" * join([jsonarg(p.name); [jsonarg(x) for x in a]], ",") * "]"
                                             for a in sets), ",") * "]}")
    out = read(`node $(joinpath(@__DIR__, "run.mjs")) $file calls $callsfile`, String)
    m = match(r"\"results\":\[([^\]]*)\]", out)
    wasms = m === nothing ? Float64[] :
            [something(tryparse(Float64, x), NaN) for x in split(m.captures[1], ",")]
    ok = length(wasms) == length(natives) && all(wasms .=== natives)
    if length(sets) == 1
        println("$(p.name): compiled in $t s, $(length(bytes)) bytes; native $(only(natives)), wasm ",
                isempty(wasms) ? "none" : first(wasms), ok ? ", identical" : ", DIFFERENT",
                ok && p.gap ? " (no longer a gap: set gap = false)" : "")
    else
        same = count(i -> i <= length(wasms) && wasms[i] === natives[i], eachindex(natives))
        println("$(p.name): compiled in $t s, $(length(bytes)) bytes; $same of $(length(natives)) ",
                "argument sets identical to native", ok && p.gap ? " (no longer a gap: set gap = false)" : "")
        ok || for i in eachindex(natives)
            w = i <= length(wasms) ? wasms[i] : NaN
            w === natives[i] || println("  set $i: native $(natives[i]), wasm $w")
        end
    end
    return (name = p.name, ok)
end

names = isempty(ARGS) ? [p.name for p in PROBES] : ARGS
results = [probe(p) for p in PROBES if p.name in names]
failed = [r.name for r in results if !r.ok]
isempty(failed) || error("probes failed: " * join(failed, ", "))
