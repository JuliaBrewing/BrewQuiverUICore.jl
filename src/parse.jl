# Parsing what a user types into a value: the inverse of `format`, for the text boxes and
# prompts of the frontends.

# the symbols shown by `format` that Unitful does not read, and the aliases of units that
# need a symbol hard to type (°C, °F, °P, °L) or that brewers write otherwise; a letter that
# Unitful reads as another unit (C coulomb, F farad, P poise) means here the unit of brewing
const _UNIT_WORDS = Dict(
    "%" => "percent", "min" => "minute", "mins" => "minute", "h" => "hr", "hrs" => "hr",
    "days" => "d", "day" => "d", "l" => "L", "ml" => "mL",
    # temperatures
    "C" => "°C", "c" => "°C", "degC" => "°C", "ºC" => "°C", "°c" => "°C",
    "F" => "°F", "f" => "°F", "degF" => "°F", "ºF" => "°F", "°f" => "°F",
    # gravities and colors
    "P" => "°P", "plato" => "°P", "Plato" => "°P", "degP" => "°P", "ºP" => "°P",
    "brix" => "Brix", "SG" => "sg", "srm" => "SRM", "ebc" => "EBC",
    "lovibond" => "°L", "Lovibond" => "°L", "degL" => "°L", "ºL" => "°L",
    # others
    "ibu" => "IBU", "lbs" => "lb", "ppm" => "mg/L",
    # a carbonation: "vols" is what brewers call volumes of CO₂
    "vol" => "volsCO2", "vols" => "volsCO2", "volsCO₂" => "volsCO2")

const _NUMBER = r"^\s*([-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?)\s*(.*?)\s*$"

"""
    parse_value(text; unit = nothing) -> value
    parse_value(text, current) -> value

What a user typed, as a value for an edit command: a quantity (`"4.8 kg"`, `"1.050 sg"`,
`"95%"`, `"70 min"`, `"4 L/h"`, `"80 °C"`, `"2.4 vols"`, any unit of Unitful or
UnitfulBrewing, and aliases for the units with symbols hard to type or that brewers write
otherwise: `C` and `F` for °C and °F (`"70 C"`, `"158F"`), `P` or `plato` for °P,
`lovibond` for °L, `srm`, `ebc`, `brix`, `ibu`, `SG`, `vol`, `lbs`, `ppm`), a plain number (`"2"`, `"0.95"`), `nothing` (`""`, `"-"`, `"–"`,
`"nothing"`, `"none"`: leave it to the vessel or the default), a timing
(`"10 min remaining"`, `"at 70 min"`), or `true`/`false`. It reads what [`format`](@ref)
writes. Throws an `ArgumentError` with a readable message otherwise.

A number typed without a unit is in `unit`, if given: with `unit = u"L"`, `"25"` is 25 L,
and `"2500 mL"` is 2500 mL. With the `current` value of what is edited, it is in the unit
that value is shown in (see [`display_unit`](@ref)): `"25"` replacing 27 L is 25 L,
`"250"` replacing 300 g is 250 g, and `"5 remaining"` replacing `10 min remaining` is 5
minutes remaining. No unit is guessed from the size of the number.

The value is checked and converted by the command it goes to (e.g. a percentage becomes a
fraction in [`SetArrowField`](@ref)).
"""
parse_value(text::AbstractString, current) = parse_value(text; unit = input_unit(current))

function parse_value(text::AbstractString; unit::Union{Nothing, Unitful.Units} = nothing)
    t = strip(text)
    lowercase(t) in ("", "-", "–", "nothing", "none") && return nothing
    lowercase(t) == "true" && return true
    lowercase(t) == "false" && return false
    m = match(r"^(.*?)\s+remaining$"i, t)
    m === nothing || return Remaining(_time(parse_value(m[1]; unit), text))
    m = match(r"^at\s+(.*)$"i, t)
    m === nothing || return At(_time(parse_value(m[1]; unit), text))
    m = match(_NUMBER, t)
    m === nothing && throw(ArgumentError("$(repr(String(text))) is not a number with a unit, e.g. 4.8 kg"))
    x = parse(Float64, m[1])
    isempty(m[2]) && return unit === nothing ? x : x * unit
    return x * _unit(m[2], text)
end

"""
    input_unit(current)

The unit a number typed without one is read in, when it replaces `current` (see
[`parse_value`](@ref)): the unit `current` is shown in, for a quantity or a timing;
`nothing` for anything else.
"""
input_unit(x::Unitful.Quantity) = display_unit(x)
input_unit(t::Union{Remaining, At}) = input_unit(t.time)
input_unit(x) = nothing

function _unit(u::AbstractString, text)
    s = join((get(_UNIT_WORDS, w, w) for w in split(u, r"(?=[/*·^ ])|(?<=[/*·^ ])")), "")
    s = replace(s, "·" => "*", r"\s+" => "*")
    x = try
        uparse(s; unit_context = [Unitful, UnitfulBrewing])
    catch
        nothing
    end
    # ("1/h" is read as a quantity of 1)
    x isa Unitful.Quantity && isone(ustrip(x)) && (x = unit(x))
    x isa Unitful.Units || throw(ArgumentError("$(repr(String(u))) in $(repr(String(text))) is not a unit"))
    return x
end

_time(t::Unitful.Time, text) = t
_time(t, text) = throw(ArgumentError("a timing is a time, e.g. 10 min remaining or at 70 min, not $(repr(String(text)))"))

# ---------------------------------------------------------------------------------------
# parsing in place of a value of a known type, for the WebAssembly build: without regular
# expressions, nor Base's parsing of numbers (a C call), nor Unitful's of units (`Meta.parse`)

# the number at the start of `t` (`[+-]digits[.digits][e[+-]digits]`) and the rest of `t`,
# or `nothing`
function _read_number(t::AbstractString)
    s = String(t)
    i, n = firstindex(s), lastindex(s)
    j = i
    j <= n && s[j] in ('+', '-') && (j = nextind(s, j))
    mantissa, digits, frac, e10, seen = Int64(0), 0, false, 0, false
    start = j
    while j <= n && (isdigit(s[j]) || (s[j] == '.' && !frac))
        c = s[j]
        if c == '.'
            frac = true
        elseif c == '0' && mantissa == 0
            frac && (e10 -= 1)                             # (leading zeros: not digits)
            seen = true
        else
            if digits < 18
                mantissa = 10mantissa + (c - '0')
                digits += 1
                frac && (e10 -= 1)
            elseif !frac
                e10 += 1                                   # (digits beyond 18 dropped)
            end
            seen = true
        end
        j = nextind(s, j)
    end
    seen || return nothing                                 # (no digit: "", ".", "+")
    if j <= n && s[j] in ('e', 'E')
        k = nextind(s, j)
        sign = 1
        k <= n && s[k] in ('+', '-') && (sign = s[k] == '-' ? -1 : 1; k = nextind(s, k))
        if k <= n && isdigit(s[k])
            e = 0
            while k <= n && isdigit(s[k])
                e = 10e + (s[k] - '0')
                k = nextind(s, k)
            end
            e10 += sign * e
            j = k
        end
    end
    x = _decimal(mantissa, e10, s[i:prevind(s, j)])
    return (s[i] == '-' ? -x : x), s[j:end]
end

const _POWERS_OF_TEN = (1.0, 1e1, 1e2, 1e3, 1e4, 1e5, 1e6, 1e7, 1e8, 1e9, 1e10, 1e11, 1e12, 1e13,
                        1e14, 1e15, 1e16, 1e17, 1e18, 1e19, 1e20, 1e21, 1e22)

# a decimal `mantissa × 10^e10`, correctly rounded when the mantissa has at most 53 bits and
# the power of ten is exact (as for anything typed); else by Base's parsing of `text`
function _decimal(mantissa::Int64, e10::Int, text::String)
    if mantissa <= 2^53 && -22 <= e10 <= 22
        return e10 >= 0 ? Float64(mantissa) * _POWERS_OF_TEN[e10 + 1] : Float64(mantissa) / _POWERS_OF_TEN[1 - e10]
    end
    return _slow_decimal(mantissa, e10, text)
end
_slow_decimal(mantissa, e10, text) = abs(parse(Float64, text))

# the units read by name, generated as a chain: `f(unit)` for the unit named `name` (after
# the aliases of `_UNIT_WORDS`), `f(nothing)` for another name
const _READ_UNITS = ["kg", "g", "mg", "lb", "oz", "L", "mL", "hL", "gal", "qt", "bbl", "°C", "°F", "K",
                     "sg", "°P", "Brix", "SRM", "EBC", "°L", "IBU", "percent", "volsCO2", "mg/L",
                     "minute", "hr", "d", "s", "L/kg", "qt/lb", "L/hr", "gal/hr", "hr^-1", "L/minute"]
let body = Expr(:block)
    for name in _READ_UNITS
        push!(body.args, :(name == $name && return f(@u_str($name))))
    end
    @eval function _on_read_unit(f, name::AbstractString)
        $body
        return f(nothing)
    end
end

# the name of a unit as typed, normalized: aliases, and the spellings of rates
function _unit_name_typed(u::AbstractString)
    t = String(strip(u))
    t = get(_UNIT_WORDS, t, t)
    t in ("L/h", "l/h", "L/hour") && return "L/hr"
    t in ("gal/h",) && return "gal/hr"
    t in ("1/h", "/h", "h^-1", "1/hr") && return "hr^-1"
    t in ("L/min", "l/min") && return "L/minute"
    t in ("ppm",) && return "mg/L"
    return t
end

"""
    parse_as(text, current; unit = display_unit(current), eq = DEFAULT_MODELS.gravity)

What a user typed in place of `current` (a quantity), as a value of the type of `current`:
the number in the unit typed (one of the units of brewing, with the aliases of
[`parse_value`](@ref)), or in `unit` without one, converted to the unit of `current`;
gravities through the equivalence `eq`. `nothing` for an empty text (`""`, `"-"`,
`"nothing"`). Throws an `ArgumentError` for a text that is not such a quantity. For the
WebAssembly build, where the value must have a concrete type.
"""
function parse_as(text::AbstractString, current::Q; unit = display_unit(current),
                  eq = DEFAULT_MODELS.gravity)::Union{Nothing, Q} where {Q <: Unitful.Quantity}
    t = strip(text)
    lowercase(t) in ("", "-", "–", "nothing", "none") && return nothing
    r = _read_number(t)
    r === nothing && _fail(() -> "$(repr(String(text))) is not a number with a unit, e.g. 4.8 kg")
    x, rest = r
    isempty(strip(rest)) && return _typed(x * unit, Q, eq, text)
    return _on_read_unit(u -> u === nothing ? _not_a_unit(rest, text) : _typed(x * u, Q, eq, text),
                         _unit_name_typed(rest))
end

_not_a_unit(u, text) = _fail(() -> "$(repr(String(strip(u)))) in $(repr(String(text))) is not a unit")

# the quantity `x` as one of type `Q`, gravities converted through the equivalence `eq`
function _typed(x::Unitful.Quantity, ::Type{Q}, eq, text) where {Q}
    u = unit(Q)
    dimension(x) == dimension(u) && return convert(Q, uconvert(u, x))
    unit_role(x) === :gravity && unit_role(u) === :gravity && return convert(Q, uconvert(u, x, eq))
    _fail(() -> "$(repr(String(text))) is not a quantity in $(unit_symbol(u))")
end
