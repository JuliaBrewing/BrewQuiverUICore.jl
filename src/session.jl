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
    recipe_names_text(text)

The names of the recipes of the BeerJSON document at `path`, or in the text `text` (as a
frontend without files has it: a browser reads the file the user picks). Both read the
document as BeerJSON.jl's `fromjsontext` does, and throw what it throws when the text is not
a BeerJSON document. See [`try_recipe_names_text`](@ref) for a failure as a value.
"""
recipe_names(path::AbstractString) = recipe_names_text(read(path, String))
recipe_names_text(text::AbstractString) = _recipe_names(_beerjson(text).beerjson.recipes)
@doc (@doc recipe_names) recipe_names_text

# the BeerJSON document of a text, with the numeric types of the documents BeerJSON.jl reads
# (`fromjsontext` compiles to WebAssembly)
_beerjson(text::AbstractString) = fromjsontext(BeerJSONParser{Int, Float64}, text)

# the names of the recipes of a document (its `recipes`, `nothing` when it has none)
_recipe_names(::Nothing) = String[]
_recipe_names(rs::AbstractVector) = String[r.name for r in rs]

# the index of the recipe `which` (by index or by name) among `rs`, 0 if there is none
_recipe_index(::Nothing, which) = 0
_recipe_index(rs::AbstractVector, i::Integer) = 1 ≤ i ≤ length(rs) ? Int(i) : 0
function _recipe_index(rs::AbstractVector, name::AbstractString)
    for i in eachindex(rs)
        rs[i].name == name && return i
    end
    return 0
end

"""
    import_recipe(path, which = 1; models = (;), library = nothing, kwargs...)
    import_recipe_text(text, which = 1; models = (;), library = nothing, kwargs...)

A new, unsaved session of the quiver of a recipe of the BeerJSON document at `path`, or in
the text `text`: the recipe `which`, by index or by name (see [`recipe_names`](@ref)). The
keyword arguments go to `Quiver(recipe; ...)` of BrewQuiver (e.g. `calibration`); a
`library` completes the records of the recipe there, and becomes the [`library`](@ref) of
the session. What the import warns about is kept in the [`warnings`](@ref) of the session.
Throws an `ArgumentError` if there is no such recipe, and what BrewQuiver throws for a
recipe it refuses. See [`try_import_recipe_text`](@ref) for a failure as a value.

In the WebAssembly build the import keeps no warnings (BrewQuiver drops them there), and a
`library` does not complete the records of the recipe (BrewQuiver refuses one there): it is
only the library of the session.
"""
import_recipe(path::AbstractString, which::Union{Integer, AbstractString} = 1; kwargs...) =
    _import_recipe(read(path, String), which, path; kwargs...)
import_recipe_text(text::AbstractString, which::Union{Integer, AbstractString} = 1; kwargs...) =
    _import_recipe(text, which, "the document"; kwargs...)
@doc (@doc import_recipe) import_recipe_text

function _import_recipe(text, which, where; models = (;), library::Union{Nothing, Library} = nothing,
                        kwargs...)
    rs = _beerjson(text).beerjson.recipes
    i = _recipe_index(rs, which)
    (i == 0 || rs === nothing) && _no_recipe(rs, which, where)
    return _import(rs[i], models, library; kwargs...)
end

# the error of a recipe that is not there
_no_recipe(rs, i::Integer, where) =
    _fail(() -> "$where has $(rs === nothing ? 0 : length(rs)) recipes, not $i")
_no_recipe(rs, name::AbstractString, where) = _fail(() -> "$where has no recipe named \"$name\"")

# the session of a recipe, with what its import warned about (nothing in the WebAssembly
# build, where `collecting` is replaced)
function _import(r, models, library; kwargs...)
    q, messages = collecting(() -> _quiver_of(r, library; kwargs...))
    return Session(q; models, notes = BrewWarning[BrewWarning(nothing, m) for m in messages],
                   library = library === nothing ? Library() : library)
end

# the quiver of a recipe, with its records completed by a library (not in the WebAssembly
# build, where the extension replaces the method with a library)
_quiver_of(r, ::Nothing; kwargs...) = Quiver(r; kwargs...)
_quiver_of(r, library::Library; kwargs...) = Quiver(r; library, kwargs...)

"""
    ImportFailure

Why an import of a recipe from a text failed, as [`try_import_recipe_text`](@ref) and
[`try_recipe_names_text`](@ref) give it: its `reason`, one of the fixed texts
[`NOT_BEERJSON`](@ref), [`NO_SUCH_RECIPE`](@ref) and [`NOT_IMPORTABLE`](@ref).
"""
struct ImportFailure
    reason::String
end

"""
    NOT_BEERJSON
    NO_SUCH_RECIPE
    NOT_IMPORTABLE

The reasons of an [`ImportFailure`](@ref): the text is not a BeerJSON document; it has no
recipe `which`; BrewQuiver cannot import the recipe (e.g. a souring mash step, or no
ingredients).
"""
const NOT_BEERJSON = "not a BeerJSON document"
const NO_SUCH_RECIPE = "no such recipe"
const NOT_IMPORTABLE = "the recipe cannot be imported"
@doc (@doc NOT_BEERJSON) NO_SUCH_RECIPE
@doc (@doc NOT_BEERJSON) NOT_IMPORTABLE

"""
    try_recipe_names_text(text) -> Union{Vector{String}, ImportFailure}
    try_import_recipe_text(text, which = 1; models = (;), library = nothing, kwargs...)
        -> Union{Session, ImportFailure}

[`recipe_names_text`](@ref) and [`import_recipe_text`](@ref), giving an
[`ImportFailure`](@ref) instead of throwing: the text is not a BeerJSON document
([`NOT_BEERJSON`](@ref)), it has no recipe `which` ([`NO_SUCH_RECIPE`](@ref)), or the
recipe cannot be imported ([`NOT_IMPORTABLE`](@ref)). For a frontend compiled to
WebAssembly, which cannot read the message of an error it catches. As for
`import_recipe_text`, the WebAssembly build keeps no warnings of the import, and a `library`
does not complete the records of the recipe there.
"""
function try_recipe_names_text(text::AbstractString)::Union{Vector{String}, ImportFailure}
    doc = _try_beerjson(text)
    doc === nothing && return ImportFailure(NOT_BEERJSON)
    return _recipe_names(doc.beerjson.recipes)
end

function try_import_recipe_text(text::AbstractString, which::Union{Integer, AbstractString} = 1;
                                models = (;), library::Union{Nothing, Library} = nothing,
                                kwargs...)::Union{Session, ImportFailure}
    doc = _try_beerjson(text)
    doc === nothing && return ImportFailure(NOT_BEERJSON)
    rs = doc.beerjson.recipes
    rs === nothing && return ImportFailure(NO_SUCH_RECIPE)
    i = _recipe_index(rs, which)
    i == 0 && return ImportFailure(NO_SUCH_RECIPE)
    s = _try_import(rs[i], models, library; kwargs...)
    return s === nothing ? ImportFailure(NOT_IMPORTABLE) : s
end

@doc (@doc try_recipe_names_text) try_import_recipe_text

# the document of a text, or `nothing` if it is not one (the error is not read: WebAssembly)
function _try_beerjson(text)
    try
        return _beerjson(text)
    catch
        return nothing
    end
end

# the session of a recipe, or `nothing` if it cannot be imported
function _try_import(r, models, library; kwargs...)::Union{Nothing, Session}
    try
        return _import(r, models, library; kwargs...)
    catch
        return nothing
    end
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
