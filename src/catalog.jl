# The ingredients a session can add: those of its quiver, of its library, and the salts and
# acids of brewing water.

"""
    WATER_AGENTS

The salts and acids that can be added to water by name (see [`catalog`](@ref)): the salts
of BrewingFormulas (gypsum, calcium chloride, Epsom salt, ...) and lactic acid (88%) and
phosphoric acid (10%), as `Salt` and `Acid` ingredients of BrewQuiver.
"""
const WATER_AGENTS = AbstractIngredient[
    Salt(Gypsum()), Salt(CalciumChloride()), Salt(EpsomSalt()), Salt(MagnesiumChloride()),
    Salt(TableSalt()), Salt(BakingSoda()), Salt(Chalk()), Salt(SlakedLime()),
    Acid(LacticAcid()), Acid(PhosphoricAcid())]

"""
    library(s::Session)

The `Library` of ingredients of the session (empty unless given), whose ingredients can be
added to the quiver (see [`catalog`](@ref)). Set it with [`set_library!`](@ref).
"""
library(s::Session) = s.library

"""
    set_library!(s::Session, lib::Library)
    set_library!(s::Session, paths::AbstractString...)

Gives the session the library `lib`, or the library of the BeerJSON documents at `paths`
(their fermentables, hops and cultures; see `Library` of BrewQuiver). It is not part of the
quiver, nor of its history.
"""
set_library!(s::Session, lib::Library) = (s.library = lib; s)
set_library!(s::Session, paths::AbstractString...) = set_library!(s, Library(paths...))

"""
    catalog(s::Session) -> Dict{String, AbstractIngredient}

The ingredients that can be added to the quiver of `s`, by name: the salts and acids of
[`WATER_AGENTS`](@ref), those of the [`STARTER_LIBRARY`](@ref), of the [`library`](@ref) of
the session, and of the lots of its quiver, each taking precedence over the ones before (the
files of quivers refer to ingredients by name, so a name stands for one ingredient).
"""
function catalog(s::Session)
    out = Dict{String, AbstractIngredient}()
    for n in _catalog_names(s)
        out[n] = _ingredient(s, n)
    end
    return out
end

# The catalog without a dictionary of ingredients of an abstract type, which the WebAssembly
# build can't fill: the names, and the ingredient of a name, looked up in the order of
# precedence (the lots of the quiver, the library, the starter library, the water agents).
function _catalog_names(s::Session)::Vector{String}
    out = String[]
    seen = Set{String}()
    add(n::String) = (n in seen || (push!(seen, n); push!(out, n)); nothing)
    for i in WATER_AGENTS
        add(_name(i))
    end
    for n in keys(STARTER_LIBRARY.ingredients)
        add(n)
    end
    for n in keys(s.library.ingredients)
        add(n)
    end
    q = s.quiver
    for n in nodes(q), p in q[n].initial.solids
        l = BrewQuiver._on_solid(_lot_name, p)
        isempty(l) || add(l)
    end
    return out
end
_lot_name(p::Addition)::String = _name(p.ingredient)
_lot_name(p)::String = ""

function _ingredient(s::Session, name::String)::AbstractIngredient
    q = s.quiver
    for n in nodes(q), p in q[n].initial.solids
        i = BrewQuiver._on_solid(x -> _ingredient_named(x, name), p)
        i === nothing || return i
    end
    i = get(s.library.ingredients, name, nothing)
    i === nothing || return i
    i = get(STARTER_LIBRARY.ingredients, name, nothing)
    i === nothing || return i
    for a in WATER_AGENTS
        _name(a) == name && return a
    end
    _fail(() -> "there is no ingredient named " * _quoted(name))
end
_ingredient_named(p::Addition, name::String) = _name(p.ingredient) == name ? p.ingredient : nothing
_ingredient_named(p, name::String) = nothing

# the name of an ingredient (through the closed set of BrewQuiver: WebAssembly)
_name(i::AbstractIngredient)::String = BrewQuiver._on_ingredient(x -> x.name, i)

"""
    find_ingredient(s::Session, text) -> AbstractIngredient

The ingredient of the [`catalog`](@ref) of `s` named `text` (ignoring case), or else the
only one whose name contains it. Throws an `ArgumentError` naming the candidates when
several match, or saying that none does.
"""
find_ingredient(s::Session, text::AbstractString) = _ingredient(s, ingredient_name(s, text))

"""
    ingredient_name(s::Session, text) -> String

The name of the ingredient that [`find_ingredient`](@ref) finds for `text`, with the same
errors.
"""
function ingredient_name(s::Session, text::AbstractString)
    given = String(strip(text))
    t = lowercase(given)
    isempty(t) && _fail(() -> "give the name of an ingredient")
    found = String[]
    for n in _catalog_names(s)
        l = lowercase(n)
        l == t && return n
        occursin(t, l) && push!(found, n)
    end
    sort!(found)
    length(found) == 1 && return found[1]
    isempty(found) && _fail(() -> "there is no ingredient named " * _quoted(given))
    _fail(() -> _quoted(given) * " could be " * join([_quoted(n) for n in first(found, 8)], ", ") *
                (length(found) > 8 ? ", ..." : ""))
end
_quoted(x::String) = "\"" * x * "\""

"""
    add_lot!(s::Session, text; label = nothing) -> Symbol

Adds a lot of the ingredient that [`find_ingredient`](@ref) finds for `text`, with its
[`default_amount`](@ref), as a new node labelled `label` (or else [`fresh_label`](@ref) of
the name of the ingredient): one [`AddNode`](@ref), undone as one. Returns the label.
"""
function add_lot!(s::Session, text::AbstractString; label::Union{Nothing, Symbol} = nothing)
    name = ingredient_name(s, text)
    l = label === nothing ? fresh_label(s, name) : label
    i = _ingredient(s, name)
    # (the contents as BrewQuiver makes them: a salt or an acid dissolved in the liquid)
    BrewQuiver._on_ingredient(x -> apply!(s, AddNode(l, Contents(x => default_amount(x)), nothing)), i)
    return l
end

"""
    set_ingredient!(s::Session, label, text)

Sets the ingredient of the lot `label` to the one that [`find_ingredient`](@ref) finds for
`text` (a [`SetIngredient`](@ref)).
"""
function set_ingredient!(s::Session, label::Symbol, text::AbstractString)
    i = find_ingredient(s, text)
    BrewQuiver._on_ingredient(x -> apply!(s, SetIngredient(label, x)), i)
    return s
end

# the runs of letters and digits of `x` (without a regex: WebAssembly)
function _words(x::AbstractString)
    words = String[]
    w = IOBuffer()
    for c in x
        if isletter(c) || isdigit(c) || isnumeric(c)
            write(w, c)
        elseif position(w) > 0
            push!(words, String(take!(w)))
        end
    end
    position(w) > 0 && push!(words, String(take!(w)))
    return words
end

# ---------------------------------------------------------------------------------------
# new lots: a free label, and a starting amount

"""
    fresh_label(s::Session, base) -> Symbol

A label for a new node of `s` that no node has, from `base` (an ingredient name, or any
text): its first word, or all its words, in lower case and joined by underscores, numbered
if needed (`"Cascade"` gives `:cascade`, then `:cascade_2`, ...; `"Pale ale malt"` gives
`:pale`, then `:pale_ale_malt`, then `:pale_ale_malt_2`). A label that would not start with
a letter starts with `n_`; an empty one is `:node`.
"""
fresh_label(s::Session, base) = fresh_label(s, string(base))
function fresh_label(s::Session, base::AbstractString)
    q = s.quiver
    words = _words(lowercase(base))
    isempty(words) && push!(words, "node")
    isletter(first(words[1])) || (words[1] = "n_" * words[1])
    haskey(q, Symbol(words[1])) || return Symbol(words[1])
    length(words) > 1 && !haskey(q, Symbol(join(words, "_"))) && return Symbol(join(words, "_"))
    stem = join(words, "_")
    k = 2
    while haskey(q, Symbol(stem, "_", k))
        k += 1
    end
    return Symbol(stem, "_", k)
end

"""
    default_amount(ingredient) -> Union{Unitful.Quantity, Real}
    default_amount(s::Session, ingredient)

A starting amount for a new lot of `ingredient`: 25 g of a hop, 1 (a count) of a culture,
1 g of a salt or an acid, 1 kg of a fermentable; with a session, in the unit its
[`UnitPreferences`](@ref) give the ingredient (e.g. 0.88 oz of a hop, 2.2 lb of a malt).
"""
default_amount(::Fermentable) = 1.0u"kg"
default_amount(::Hop) = 25.0u"g"
default_amount(::Culture) = 1.0
default_amount(::Union{Salt, Acid}) = 1.0u"g"
default_amount(::AbstractIngredient) = 1.0u"kg"
function default_amount(s::Session, i::AbstractIngredient)
    a = default_amount(i)
    a isa Unitful.Quantity || return a
    u = preferred_unit(s.units, unit_role(i), a)
    return u === nothing ? a : uconvert(u, a)
end
