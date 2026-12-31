# Beer styles: the BJCP 2021 guidelines' vital statistics (OG, FG, ABV, IBU and color), to
# compare a product of the brew with a style.

"""
    Style

A beer style: its `id` (`"21A"`), `name` (`"American IPA"`), `category` (`"IPA"`), its
`guide` (`"BJCP 2021"`), and the ranges of its vital statistics, as `(min, max)`: `og` and
`fg` (sg), `abv` (%), `ibu` (IBU) and `srm` (SRM); `missing` for a style whose statistics
vary with its base style (fruit, spice, smoked, specialty beers, ...).
"""
struct Style
    id::String
    name::String
    category::String
    guide::String
    og::Union{Missing, Tuple{_SG, _SG}}
    fg::Union{Missing, Tuple{_SG, _SG}}
    abv::Union{Missing, Tuple{_PCT, _PCT}}
    ibu::Union{Missing, Tuple{_IBU, _IBU}}
    srm::Union{Missing, Tuple{_SRM, _SRM}}
end

Base.show(io::IO, st::Style) = print(io, "Style(", repr(st.id), ", ", repr(st.name), ")")

const _STYLES_FILE = joinpath(@__DIR__, "..", "data", "bjcp2021.tsv")
include_dependency(_STYLES_FILE)

function _read_styles(path, guide)
    out = Style[]
    rows = [split(l, '\t') for l in eachline(path) if !startswith(l, '#') && !isempty(l)]
    header = first(rows)
    for r in rows[2:end]
        c = Dict(zip(header, r))
        range(k, u) = isempty(c["$(k)_min"]) ? missing :
            (parse(Float64, c["$(k)_min"]) * u, parse(Float64, c["$(k)_max"]) * u)
        push!(out, Style(c["id"], c["name"], c["category"], guide, range("og", u"sg"), range("fg", u"sg"),
                         range("abv", u"percent"), range("ibu", u"IBU"), range("srm", u"SRM")))
    end
    return out
end

"""
    BJCP_STYLES

The 110 styles of the BJCP 2021 Beer Style Guidelines, with their vital statistics (see
[`Style`](@ref)). Beer styles © BJCP, Inc. (Beer Judge Certification Program, bjcp.org);
the data are those of the BeerJSON document of `beerjson/bjcp-json`, in `data/bjcp2021.tsv`.
They are not covered by the package's MIT License, but by the BJCP's own terms: see
`data/README.md`.
"""
const BJCP_STYLES = _read_styles(_STYLES_FILE, "BJCP 2021")

"""
    search_styles(text = "") -> Vector{Style}

The styles of [`BJCP_STYLES`](@ref) matching `text`, best first, as
[`search_ingredients`](@ref) matches names: by their name, or by their category, or by their
id (`"21A"`). With no text, all of them, in the order of the guidelines.
"""
function search_styles(text::AbstractString = "")
    isempty(strip(text)) && return copy(BJCP_STYLES)
    t = _fold(strip(text))
    found = Tuple{Int, Int, Style}[]
    for (i, st) in enumerate(BJCP_STYLES)
        r = _fold(st.id) == t ? 0 : _match_rank(st.name, text)
        r === nothing && (r = (rc = _match_rank(st.category, text); rc === nothing ? nothing : rc + 3))
        r === nothing || push!(found, (r, i, st))
    end
    return [st for (_, _, st) in sort!(found; by = x -> (x[1], x[2]))]
end

"""
    find_style(text) -> Style

The style of [`BJCP_STYLES`](@ref) whose id or name is `text` (ignoring case and accents:
`"kolsch"`), or else the
only one whose name matches it. Throws an `ArgumentError` naming the candidates when several
match, or saying that none does.
"""
function find_style(text::AbstractString)
    t = _fold(strip(text))
    isempty(t) && throw(ArgumentError("give the name or the id of a style"))
    for st in BJCP_STYLES
        (_fold(st.id) == t || _fold(st.name) == t) && return st
    end
    found = [st for st in BJCP_STYLES if _match_rank(st.name, text) !== nothing]
    length(found) == 1 && return only(found)
    isempty(found) && throw(ArgumentError("there is no style named $(repr(String(strip(text))))"))
    throw(ArgumentError("$(repr(String(strip(text)))) could be " *
                        join((repr(st.name) for st in first(found, 8)), ", ") * (length(found) > 8 ? ", ..." : "")))
end

"""
    StyleMeasure

A vital statistic of a product against a style (see [`style_check`](@ref)): its `name`
(`"OG"`, `"FG"`, `"ABV"`, `"IBU"`, `"SRM"`), the product's `value` and the style's range
`min` to `max`, as numbers in `unit` (`"sg"`, `"%"`, `"IBU"`, `"SRM"`), and whether the
value is `inside` the range. `NaN` where there is no value (the quiver does not brew) or no
range (the style's statistics vary with its base style); then it is not `inside`.
"""
struct StyleMeasure
    name::String
    value::Float64
    min::Float64
    max::Float64
    unit::String
    inside::Bool
end

"""
    StyleCheck

A product of the brew against a style, from [`style_check`](@ref): the `node`, the `style`,
its five `measures` ([`StyleMeasure`](@ref)s: OG, FG, ABV, IBU and SRM), and whether it
`fits`: every measure inside its range.
"""
struct StyleCheck
    node::Symbol
    style::Style
    measures::Vector{StyleMeasure}
    fits::Bool
end

"""
    style_check(s::Session, node, style) -> StyleCheck

The vital statistics of the contents of `node` (a product, usually) against `style` (a
[`Style`](@ref), or its id or name, see [`find_style`](@ref)): its original gravity, its
gravity (the final gravity of a beer), its ABV, IBU and color, each with the range of the
style and whether it is inside it.
"""
style_check(s::Session, node::Symbol, style::AbstractString) = style_check(s, node, find_style(style))
function style_check(s::Session, node::Symbol, st::Style)
    x = node_summary(s, node)
    measure(name, v, range, u) = begin
        val = v === missing ? NaN : Float64(ustrip(u, v))
        lo, hi = range === missing ? (NaN, NaN) : Float64.(ustrip.(u, range))
        StyleMeasure(name, val, lo, hi, unit_symbol(u), lo ≤ val ≤ hi)
    end
    ms = [measure("OG", x.original_gravity, st.og, u"sg"), measure("FG", x.gravity, st.fg, u"sg"),
          measure("ABV", x.abv, st.abv, u"percent"), measure("IBU", x.ibu, st.ibu, u"IBU"),
          measure("SRM", x.srm, st.srm, u"SRM")]
    return StyleCheck(node, st, ms, all(m -> m.inside, ms))
end
