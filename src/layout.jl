# Layout: a layered drawing of the quiver, by topological rank, with the nodes of each vessel
# kept together, written into the "position" of the nodeview of each node.

"""
    layout(q::Quiver; sources = :before, sweeps = 8) -> Dict{Symbol, Vector{Float64}}

A layered layout of `q`: the position `[x, y]` of each node, in abstract layout units.

- `x` is the layer (the column), so that every arrow goes from left to right. The stages
  are aligned by vessel: the vessels are ranked by the longest chain of vessels before them
  (the mash tun, then the kettles, then the fermentors, ...), the vessels of a rank share
  the same columns, and the stages of a vessel take one column each, in order; so the two
  kettles of a parti-gyle are in the same column, and so are their worts. (A stage in no
  vessel is a vessel of its own. When the vessels are used in a cycle, the layer is the
  length of the longest path from a source.) The lots (the sources) are put in the first
  column with `sources = :first`, or with `sources = :before` in the column just before
  their first destination, next to where they are used (the hops by the kettle).
- `y` is the slot in the layer, `0, 1, 2, ...` from the top. The nodes of a layer are
  ordered by the barycenter of their neighbours in the layers before and after (sweeping
  `sweeps` times), to reduce the crossings of the arrows; the nodes of the same vessel in a
  layer are kept together, and the vessels keep their order.

See [`layout!`](@ref) to write it into the nodeviews, and [`positions`](@ref).
"""
function layout(q::Quiver; sources::Symbol = :before, sweeps::Integer = 8)
    sources in (:before, :first) || _fail(() -> "sources is :before or :first, not $(repr(sources))")
    order = nodes(q)
    isempty(order) && return Dict{Symbol, Vector{Float64}}()
    vl = _vessel_layers(q, order)
    layer = vl === nothing ? _layers(q, order) : vl
    _place_sources!(layer, q, order, sources)
    # the stages first: ordered in their layers, the lots then put next to their destination
    stages = Symbol[]
    for n in order
        _islot(q, n) || push!(stages, n)
    end
    isempty(stages) && (stages = copy(order))
    instage = Set{Symbol}(stages)
    nlayers = maximum(values(layer)) + 1
    layers = [Symbol[] for _ in 1:nlayers]
    for n in stages
        push!(layers[layer[n] + 1], n)
    end
    # the rank of the vessel of each node, by first appearance
    vrank = Dict{Symbol, Int}()
    for n in order
        v = vessel(q, n)
        v === nothing || haskey(vrank, v) || (vrank[v] = length(vrank))
    end
    group = Dict{Symbol, Tuple{Int, Int}}()
    topo = Dict{Symbol, Int}()
    for (i, n) in enumerate(order)
        group[n] = _group(q, n, vrank)
        topo[n] = i
    end
    # initial order: by group, then topological order
    for l in layers
        sort!(l; by = n -> (group[n], topo[n]))
    end
    slot = Dict{Symbol, Int}()
    for l in layers, (i, n) in enumerate(l)
        slot[n] = i - 1
    end
    for k in 1:sweeps
        down = isodd(k)
        for i in (down ? (2:nlayers) : (nlayers - 1:-1:1))
            _reorder!(layers[i], q, down, instage, layer, slot, group)
            for (j, n) in enumerate(layers[i])
                slot[n] = j - 1
            end
        end
    end
    # each lot in the free slot of its layer nearest to its destinations (by the mean slot of
    # its destinations, then in order)
    taken = Set{Tuple{Int, Int}}()
    for n in stages
        push!(taken, (layer[n], slot[n]))
    end
    lots = Symbol[]
    for n in order
        n in instage || push!(lots, n)
    end
    sort!(lots; by = n -> (_target(q, n, slot), topo[n]))
    for n in lots
        t = round(Int, _target(q, n, slot))
        y = _free_slot(taken, layer[n], t)
        slot[n] = y
        push!(taken, (layer[n], y))
    end
    out = Dict{Symbol, Vector{Float64}}()
    for n in order
        out[n] = Float64[layer[n], slot[n]]
    end
    return out
end

# the neighbours of `n` in the layers before (`down`) or after it, among the stages
function _neighbours(q, n::Symbol, down::Bool, instage::Set{Symbol}, layer::Dict{Symbol, Int})
    out = Symbol[]
    if down
        for p in predecessors(q, n)
            p in instage && layer[p] < layer[n] && push!(out, p)
        end
    else
        for d in successors(q, n)
            d in instage && layer[d] > layer[n] && push!(out, d)
        end
    end
    return out
end

# the mean slot of the destinations of `n`
function _target(q, n::Symbol, slot::Dict{Symbol, Int})
    ds = successors(q, n)
    isempty(ds) && return 0.0
    total = 0.0
    for d in ds
        total += slot[d]
    end
    return total / length(ds)
end

# the free slot of layer `x` nearest to `t` (below it first, on equal distances)
function _free_slot(taken::Set{Tuple{Int, Int}}, x::Int, t::Int)
    k = 0
    while true
        y = t + k
        y ≥ 0 && !((x, y) in taken) && return y
        y = t - k
        y ≥ 0 && !((x, y) in taken) && return y
        k += 1
    end
end

# a lot: a node in no vessel without arrows into it
_islot(q, n) = vessel(q, n) === nothing && isempty(predecessors(q, n))

# the layer of each node: the longest path from a source (the lots placed afterwards)
function _layers(q::Quiver, order)
    layer = Dict{Symbol, Int}()
    for n in order
        l = 0
        for p in predecessors(q, n)
            l = max(l, layer[p] + 1)
        end
        layer[n] = l
    end
    return layer
end

# the vessel of a stage, or the stage itself for a stage in no vessel (a vessel of its own)
_unit(q, n::Symbol) = (v = vessel(q, n); v === nothing ? Symbol("#", n) : v)

# the layer of each stage, aligned by vessel (see `layout`), or `nothing` when the vessels
# are used in a cycle; the stages start at layer 1, after a column for the lots
function _vessel_layers(q::Quiver, order)::Union{Nothing, Dict{Symbol, Int}}
    stages = Symbol[]
    for n in order
        _islot(q, n) || push!(stages, n)
    end
    # the rank of each vessel: the longest chain of vessels before it
    rank = Dict{Symbol, Int}()
    for n in stages
        rank[_unit(q, n)] = 0
    end
    settled = false
    for _ in 1:length(rank)                                  # (relaxed; a cycle never settles)
        changed = false
        for n in stages, p in predecessors(q, n)
            _islot(q, p) && continue
            u, v = _unit(q, p), _unit(q, n)
            u == v || rank[u] + 1 ≤ rank[v] || (rank[v] = rank[u] + 1; changed = true)
        end
        changed || (settled = true; break)
    end
    settled || return nothing
    # the column of each stage in its vessel, and the width of each rank
    col = Dict{Symbol, Int}()
    for n in stages
        c = 0
        for p in predecessors(q, n)
            !_islot(q, p) && _unit(q, p) == _unit(q, n) && (c = max(c, col[p] + 1))
        end
        col[n] = c
    end
    nranks = maximum(values(rank)) + 1
    width = zeros(Int, nranks)
    for n in stages
        r = rank[_unit(q, n)] + 1
        width[r] = max(width[r], col[n] + 1)
    end
    start = cumsum(vcat(1, width))                         # (column 0: the lots)
    layer = Dict{Symbol, Int}()
    for n in stages
        layer[n] = start[rank[_unit(q, n)] + 1] + col[n]
    end
    # (an arrow within a vessel but against its order cannot happen; check the drawing
    # still goes left to right)
    for n in stages, p in predecessors(q, n)
        _islot(q, p) || layer[p] < layer[n] || return nothing
    end
    # a dead end alone in its vessel (a bag of spent grain, a blend): right after where it
    # comes from, rather than after all the vessels of its rank
    members = Dict{Symbol, Int}()
    for n in stages
        members[_unit(q, n)] = get(members, _unit(q, n), 0) + 1
    end
    for n in stages
        isempty(successors(q, n)) && members[_unit(q, n)] == 1 || continue
        l = -1
        for p in predecessors(q, n)
            _islot(q, p) || (l = max(l, layer[p] + 1))
        end
        l ≥ 0 && (layer[n] = l)
    end
    for n in order
        _islot(q, n) && (layer[n] = 0)
    end
    return layer
end

# the lots in the first column (`:first`), or just before their first destination
# (`:before`); then the layers start at 0
function _place_sources!(layer::Dict{Symbol, Int}, q, order, sources::Symbol)
    for n in Iterators.reverse(order)                      # (chains of lots follow)
        _islot(q, n) || continue
        ss = successors(q, n)
        isempty(ss) && continue
        first_layer = typemax(Int)
        for d in ss
            first_layer = min(first_layer, layer[d])
        end
        layer[n] = sources === :first ? 0 : max(0, first_layer - 1)
    end
    m = minimum(values(layer))
    for n in collect(keys(layer))
        layer[n] -= m
    end
    return layer
end

# the group of a node: its vessel, or for a lot the vessel of its first destination, placed
# before the stages of that vessel
function _group(q, n::Symbol, vrank::Dict{Symbol, Int})::Tuple{Int, Int}
    v = vessel(q, n)
    v === nothing || return (vrank[v], 1)
    for d in successors(q, n)
        w = vessel(q, d)
        w === nothing || return (vrank[w], 0)
    end
    return (length(vrank), 0)
end

# order a layer by barycenters of the neighbours before (`down`) or after it, keeping the
# groups together (ordered by their mean barycenter) and the groups of a vessel in order
function _reorder!(l::Vector{Symbol}, q, down::Bool, instage::Set{Symbol}, layer::Dict{Symbol, Int},
                   slot::Dict{Symbol, Int}, group::Dict{Symbol, Tuple{Int, Int}})
    bary = Dict{Symbol, Float64}()
    for n in l
        ns = _neighbours(q, n, down, instage, layer)
        if isempty(ns)
            bary[n] = Float64(slot[n])
        else
            total = 0.0
            for p in ns
                total += slot[p]
            end
            bary[n] = total / length(ns)
        end
    end
    groups = Tuple{Int, Int}[]
    for n in l
        group[n] in groups || push!(groups, group[n])
    end
    # the mean barycenter of each group, and of the first group of its vessel (the groups of
    # a vessel keep their order: a lot before its stages)
    mean = Dict{Tuple{Int, Int}, Float64}()
    for g in groups
        total, k = 0.0, 0
        for n in l
            group[n] == g && (total += bary[n]; k += 1)
        end
        mean[g] = total / k
    end
    lead = Dict{Tuple{Int, Int}, Float64}()
    for g in groups
        for h in groups
            h[1] == g[1] && (lead[g] = mean[h]; break)
        end
    end
    gorder = sort(groups; by = g -> (lead[g], g))
    rank = Dict{Tuple{Int, Int}, Int}()
    for (i, g) in enumerate(gorder)
        rank[g] = i
    end
    sort!(l; by = n -> (rank[group[n]], bary[n], slot[n]))
    return l
end

"""
    crossings(q::Quiver, positions) -> Int

The number of pairs of arrows that cross in a layered drawing with the given positions
(arrows as straight segments; arrows between the same pair of layers are compared), to
assess a layout.
"""
function crossings(q::Quiver, pos)
    es = unique((s, d) for (s, d, _) in arrows(q))
    c = 0
    for i in eachindex(es), j in i+1:length(es)
        (a, b), (u, v) = es[i], es[j]
        (pos[a][1] == pos[u][1] && pos[b][1] == pos[v][1]) || continue
        (a == u || b == v) && continue
        c += (pos[a][2] - pos[u][2]) * (pos[b][2] - pos[v][2]) < 0
    end
    return c
end

"""
    positions(s::Session) -> Dict{Symbol, Vector{Float64}}

The position of each node of `s`, `[x, y]`: its nodeview `"position"` if it has one, else
where [`layout`](@ref) would put it. Frontends draw from this, so that a quiver without
positions (e.g. an imported recipe) is drawn laid out.
"""
function positions(s::Session)
    q = s.quiver
    auto = nothing
    out = Dict{Symbol, Vector{Float64}}()
    for n in nodes(q)
        p = _stored_position(q, n)
        if p === nothing
            auto === nothing && (auto = layout(q))
            out[n] = auto[n]
        else
            out[n] = p
        end
    end
    return out
end

# the position stored in the nodeview of `n` (a vector of two numbers, as read from a file),
# or `nothing`; narrowed here, without calls on a value of an abstract type (for the
# WebAssembly build)
function _stored_position(q::Quiver, n::Symbol)::Union{Nothing, Vector{Float64}}
    p = get(nodeview(q, n), "position", nothing)
    p isa Vector{Float64} && return length(p) == 2 ? copy(p) : nothing
    if p isa Vector{Any} && length(p) == 2
        x, y = p[1], p[2]
        a = x isa Float64 ? x : x isa Int ? Float64(x) : NaN
        b = y isa Float64 ? y : y isa Int ? Float64(y) : NaN
        return Float64[a, b]
    end
    p isa Vector{Int} && length(p) == 2 && return Float64[p[1], p[2]]
    return nothing
end

"""
    layout!(s::Session; description = "Arrange the nodes", kwargs...)

Writes the [`layout`](@ref) of the quiver of `s` into the `"position"` of the nodeviews, as
one undoable step of [`MoveNode`](@ref)s (layout only: no brew). The keyword arguments go to
`layout`. Returns the positions.
"""
function layout!(s::Session; description::AbstractString = "Arrange the nodes", kwargs...)
    pos = layout(s.quiver; kwargs...)
    transaction(s, description) do
        for n in nodes(s.quiver)
            _stored_position(s.quiver, n) == pos[n] && continue
            apply!(s, MoveNode(n, pos[n]))
        end
    end
    return pos
end
