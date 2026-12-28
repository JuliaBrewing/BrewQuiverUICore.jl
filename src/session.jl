# An editing session: a quiver, its file, its latest brew, and the selection.

"""
    Session(q::Quiver; path = nothing, models = (;))

An editing session of the quiver `q`, saved at `path` (or not yet saved), brewed with the
`models` of BrewingFormulas (see `brew`). It holds:

- the quiver ([`quiver`](@ref)) and its file ([`filepath`](@ref));
- its latest brew ([`result`](@ref)) and the state of the brew ([`status`](@ref)):
  [`Brewed`](@ref), or [`BrewFailed`](@ref) when the quiver was loaded in a state that does
  not brew;
- the nodes whose results changed in the last step ([`changed`](@ref)), for interfaces to
  highlight, and the [`warnings`](@ref) of the brew;
- the selection ([`selection`](@ref)): nodes and arrows;
- the history of the edits ([`History`](@ref)), for [`undo!`](@ref) and [`redo!`](@ref);
- a library of ingredients to add ([`library`](@ref), [`catalog`](@ref));
- the units its quantities are shown and typed in ([`units`](@ref)).

After an edit, the brew is updated with `rebrew!` from the earliest affected nodes, falling
back to `brew`.

See also [`open_session`](@ref), [`import_recipe`](@ref), [`save!`](@ref).
"""
mutable struct Session{H <: History}
    quiver::QuiverType
    path::Union{Nothing, String}
    models::Models
    result::Union{Nothing, BrewResult}      # (read through `_res`)
    status::Union{Brewed, BrewFailed}
    changed::Set{Symbol}
    warnings::Vector{BrewWarning}
    # warnings that are not about the brew (e.g. of the import of a recipe), kept across brews
    notes::Vector{BrewWarning}
    selection::Vector{ItemRef}
    history::H
    library::Library
    units::UnitPreferences
end

function Session(q::Quiver; path::Union{Nothing, AbstractString} = nothing,
                 models = (;), notes = BrewWarning[], history::History = History(),
                 library::Library = Library(), units::UnitPreferences = UnitPreferences())
    s = Session{typeof(history)}(q, path === nothing ? nothing : String(path), Models(models), nothing,
                BrewFailed("not brewed yet"), Set{Symbol}(), BrewWarning[],
                collect(BrewWarning, notes), ItemRef[], history, library, units)
    path === nothing || _mark_saved!(history)
    brew!(s)
    empty!(s.changed)
    return s
end

"""
    quiver(s::Session)

The quiver edited in `s`. Change it only through the edit commands, so that the brew and the
history stay consistent.
"""
quiver(s::Session) = s.quiver

"""
    filepath(s::Session)

The path of the file of the session, or `nothing` if it was never saved.
"""
filepath(s::Session) = s.path

"""
    models(s::Session) -> Models

The models of BrewingFormulas the session brews with, a `Models` of BrewQuiver (its fields
`gravity`, `bitterness`, `color`, `abv` and `refractometer`).
"""
models(s::Session) = s.models

"""
    result(s::Session)

The latest brew of the quiver (a `BrewResult`), or `nothing` if it never brewed.
"""
result(s::Session) = s.result

"""
    status(s::Session)

The state of the brew: [`Brewed`](@ref) or [`BrewFailed`](@ref).
"""
status(s::Session) = s.status
isbrewed(s::Session) = isbrewed(s.status)

"""
    changed(s::Session)

The labels of the nodes whose results (contents or leftover) changed in the last step: an
edit, an undo or a redo. Interfaces highlight them.
"""
changed(s::Session) = s.changed

"""
    warnings(s::Session)
    warnings(s::Session, label)

The warnings of the session ([`BrewWarning`](@ref)s): those of its latest brew (vessels
overfilled, the mash pH of the nodes with grain to mash, ...) and those of loading it (e.g.
the import of a recipe); or those about the node `label`. The `warnings` of the
[`NodeSummary`](@ref) of a node are the messages of those about it.
"""
warnings(s::Session) = vcat(s.notes, s.warnings)
warnings(s::Session, label::Symbol) = [w for w in warnings(s) if w.node === label]

# ---------------------------------------------------------------------------------------
# brewing

# a copy of a brew result that `rebrew!` can update without changing the original
_copy(r::BrewResult) = BrewResult(copy(r.nodes), copy(r.arrows), copy(r.order), copy(r.vessels),
                                  r.models)

# the brew of `q` after a change of the nodes `from`, given the previous brew `prev`; it
# throws if `q` does not brew
_brew(q::Quiver, models::Models, prev, ::AllNodes) = brew(q; models)
function _brew(q::Quiver, models::Models, prev, from)
    from = [n for n in from if haskey(q, n)]
    if prev !== nothing && !isempty(from)
        try
            r = _copy(prev)
            for n in from
                rebrew!(r, q, n)
            end
            return r
        catch
            # (fall back to a whole brew, which throws if the quiver does not brew)
        end
    end
    return brew(q; models)
end

# the nodes whose results differ between two brews
function _changed(old, new::BrewResult)
    old === nothing && return Set(new.order)
    out = Set{Symbol}()
    for n in new.order
        a = get(old.nodes, n, nothing)
        b = new.nodes[n]
        (a === nothing || !_same(a.contents, b.contents) || !_same(a.leftover, b.leftover)) && push!(out, n)
    end
    return out
end

# the brew of the quiver of `s` from the nodes `from` (see `_brew`), or the message of the
# error if it does not brew (replaced in the WebAssembly build, which can't read the error)
function _try_brew(s::Session, prev, from)
    try
        return first(collecting(() -> _brew(s.quiver, _models(s), prev, from)))
    catch e
        e isa InterruptException && rethrow()
        return _failure(e)
    end
end

# a copy of the quiver `q`, built again through BrewQuiver (its nodes in their order of
# construction, its arrows through the closed set of their types, its equipment), without
# `deepcopy`, which the WebAssembly build can't compile
function _copy_quiver(q::QuiverType)::QuiverType
    c = Quiver()
    for n in sort(nodes(q); by = n -> q.rank[n])
        add!(c, n, q[n].initial; vessel = vessel(q, n))
        merge!(nodeview(c, n), nodeview(q, n))
    end
    for (src, dst, a) in arrows(q)
        BrewQuiver._on_arrow(x -> connect!(c, src => dst, x), a)
    end
    for (v, e) in q.equipment
        equip!(c, v, e)
    end
    return c
end

# whether contents are the same, within rounding (the WebAssembly build compares them by
# their concrete measures, see the extension)
_same(a::Contents, b::Contents) = a ≈ b
_val(x) = Float64(ustrip(x))
_kg_of(p) = Float64(ustrip(u"kg", BrewQuiver.solid_mass(p)))

# the warnings of a brew: the vessels overfilled, and those of the mash pH of each node
function _brew_warnings(res::BrewResult, q::Quiver)
    out = BrewWarning[]
    # (as BrewQuiver's `overfilled`, without its vector of named tuples, which the WebAssembly
    # build of Julia 1.12 cannot fill)
    for n in res.order
        v = vessel(q, n)
        v === nothing && continue
        e = equipment(q, v)
        e === nothing && continue
        cap = e.capacity
        cap === nothing && continue
        c = res[n]
        vol = uconvert(u"L", BrewQuiver.mash_volume(
            BrewQuiver._on_gravity(eq -> volume(c; eq), res.models.gravity), BrewQuiver.grist(c)))
        vol > cap || continue
        push!(out, BrewWarning(n, format(vol; unit = u"L", digits = 2) * " exceed the capacity of " *
                                  format(cap; unit = u"L", digits = 2) * " of the " * String(v)))
    end
    for n in nodes(q)
        _, messages = _mash_ph(res[n])
        append!(out, BrewWarning(n, m) for m in messages)
    end
    return out
end

# install a new brew in the session
function _install!(s::Session, res::BrewResult)
    s.changed = _changed(s.result === nothing ? nothing : _res(s), res)
    s.result = res
    s.status = Brewed()
    s.warnings = _brew_warnings(res, s.quiver)
    return s
end

# try to bring the brew up to date after a change of the nodes `from`; returns the
# message of the error if the quiver does not brew (`nothing` if it brews), leaving the
# brew of the session as it was
function _rebrew!(s::Session, from)::Union{Nothing, String}
    prev = isbrewed(s) ? _res(s) : nothing
    res = _try_brew(s, prev, from)
    res isa String && return res
    _install!(s, res)
    return nothing
end

"""
    brew!(s::Session)

Brews the quiver of `s` again, entirely (e.g. after a change of its models). Returns the
state of the brew.
"""
function brew!(s::Session)
    e = _rebrew!(s, Symbol[])
    if e !== nothing
        s.status = BrewFailed(e)
        s.result = nothing
        empty!(s.changed)
        empty!(s.warnings)
    end
    return s.status
end

# ---------------------------------------------------------------------------------------
# files

"""
    open_session(path; models = (;))

A session of the quiver saved at `path` (see `writejson` of BrewQuiver).
"""
open_session(path::AbstractString; models = (;), history::History = History(),
             library::Library = Library()) =
    Session(readjson(Quiver, path); path, models, history, library)

"""
    recipe_names(path)

The names of the recipes of the BeerJSON document at `path`.
"""
recipe_names(path::AbstractString) =
    [r.name for r in something(readjson(BeerJSONParser, path).beerjson.recipes, [])]

"""
    import_recipe(path, which = 1; models = (;), kwargs...)

A new, unsaved session of the quiver of a recipe of the BeerJSON document at `path`: the
recipe `which`, by index or by name (see [`recipe_names`](@ref)). The keyword arguments go
to `Quiver(recipe; ...)` of BrewQuiver (e.g. `calibration`); a `library` completes the
records of the recipe there, and becomes the [`library`](@ref) of the session. What the
import warns about is kept in the [`warnings`](@ref) of the session.
"""
function import_recipe(path::AbstractString, which::Union{Integer, AbstractString} = 1;
                       models = (;), library::Union{Nothing, Library} = nothing, kwargs...)
    rs = something(readjson(BeerJSONParser, path).beerjson.recipes, [])
    r = _pick(rs, which, path)
    q, messages = collecting(() -> library === nothing ? Quiver(r; kwargs...) : Quiver(r; library, kwargs...))
    return Session(q; models, notes = [BrewWarning(nothing, m) for m in messages],
                   library = something(library, Library()))
end

function _pick(rs, i::Integer, path)
    1 ≤ i ≤ length(rs) || throw(ArgumentError("$path has $(length(rs)) recipes, not $i"))
    return rs[i]
end
function _pick(rs, name::AbstractString, path)
    i = findfirst(r -> r.name == name, rs)
    i === nothing && throw(ArgumentError("$path has no recipe named $(repr(name))"))
    return rs[i]
end

"""
    save!(s::Session, path = filepath(s))

Saves the quiver of `s` at `path` (with the values computed by its brew, for other readers
of the file), which becomes the path of the session. It writes what [`quiver_text`](@ref)
gives.
"""
function save!(s::Session, path::Union{Nothing, AbstractString} = s.path)
    path === nothing && throw(ArgumentError("the session has no file yet: give a path"))
    open(io -> write(io, quiver_text(s)), path, "w")
    s.path = String(path)
    mark_saved!(s)
    return s
end

"""
    quiver_text(s::Session) -> String

The file of quivers of `s` as text (see `writejson` of BrewQuiver), with the values computed
by its brew when it is brewed: what [`save!`](@ref) writes, for a frontend that saves it
itself (e.g. a browser, which downloads it). [`Session`](@ref) of
`readjson(Quiver, IOBuffer(text))` opens it again. It does not mark the session saved.
"""
function quiver_text(s::Session)
    io = IOBuffer()
    if isbrewed(s)
        writejson(io, s.quiver; results = _res(s))
    else
        writejson(io, s.quiver)
    end
    return String(take!(io))
end

# ---------------------------------------------------------------------------------------
# selection

"""
    selection(s::Session)

The selected items ([`ItemRef`](@ref)s) of `s`, in the order they were selected: the last
is the primary one, e.g. the one an inspector shows.
"""
selection(s::Session) = s.selection

"""
    select!(s::Session, refs::ItemRef...)

Selects `refs`, replacing the selection. Refs to items not in the quiver are refused.
"""
function select!(s::Session, refs::Vararg{ItemRef, N}) where {N}     # (specialized on N: WebAssembly)
    _check_refs(s, refs)
    out = ItemRef[]
    for r in refs
        _push_new!(out, r)
    end
    s.selection = out
    return s
end

# `r` pushed to `refs` unless it is there (without `unique!`, whose set of the type of the
# first element the WebAssembly build cannot make)
function _push_new!(refs::Vector{ItemRef}, r::ItemRef)
    _has(refs, r) || push!(refs, r)
    return refs
end

"""
    select!(s::Session, Add(), refs::ItemRef...)

Adds `refs` to the selection (e.g. a click with shift), as the last selected.
"""
struct Add end
function select!(s::Session, ::Add, refs::Vararg{ItemRef, N}) where {N}
    _check_refs(s, refs)
    out = ItemRef[]
    for r in s.selection
        _has(refs, r) || _push_new!(out, r)
    end
    for r in refs
        _push_new!(out, r)
    end
    s.selection = out
    return s
end

"""
    deselect!(s::Session, refs::ItemRef...)

Removes `refs` from the selection.
"""
function deselect!(s::Session, refs::Vararg{ItemRef, N}) where {N}
    out = ItemRef[]
    for r in s.selection
        _has(refs, r) || push!(out, r)
    end
    s.selection = out
    return s
end

# whether `r` is one of `refs` (a plain `Bool`, for the WebAssembly build)
function _has(refs, r::ItemRef)::Bool
    for x in refs
        (x == r) === true && return true
    end
    return false
end

"""
    clear_selection!(s::Session)

Selects nothing.
"""
clear_selection!(s::Session) = (empty!(s.selection); s)

function _check_refs(s, refs)
    for r in refs
        isvalid_ref(s.quiver, r) || _fail(() -> "$r is not in the quiver")
    end
end

# drop the refs to items no longer in the quiver (after an edit)
function _prune_selection!(s::Session)
    keep = ItemRef[]
    for r in s.selection      # (each kind of reference on its own, for the WebAssembly build)
        valid = r isa NodeRef ? isvalid_ref(s.quiver, r) : r isa ArrowRef ? isvalid_ref(s.quiver, r) : false
        valid && push!(keep, r)
    end
    s.selection = keep
    return s
end
