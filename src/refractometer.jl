# The refractometer calculator: gravities from refractometer readings, with the model the
# session uses. A tool a frontend offers beside the quiver, not part of it: no node, arrow or
# step of the history is involved, and nothing is stored.

const _BRIX = typeof(1.0u"Brix")
const _PLATO = typeof(1.0u"°P")

"""
    refractometer_gravity(s::Session, reading; wcf = 1.04)

The gravity, in `°P`, of an unfermented wort from the refractometer `reading` (in `Brix`),
corrected by the wort correction factor `wcf` (see BrewingFormulas'
`refractometer_gravity`, which this gives in the session `s`). No model is involved: the
reading of an unfermented wort is its sugar content, read higher by `wcf`.
"""
BrewingFormulas.refractometer_gravity(s::Session, reading::UnitfulBrewing.SugarContents; wcf::Real = 1.04) =
    refractometer_gravity(reading; wcf)

"""
    refractometer_final_gravity(s::Session, initial, final; wcf = 1.04)

The apparent final gravity, in `sg`, estimated from the refractometer readings (in `Brix`)
of the wort before fermentation, `initial`, and of the fermented beer, `final`, with the
refractometer model of the session `s` (see [`models`](@ref), and BrewingFormulas'
`refractometer_final_gravity`).
"""
BrewingFormulas.refractometer_final_gravity(s::Session, initial::UnitfulBrewing.SugarContents, final::UnitfulBrewing.SugarContents;
                                            wcf::Real = 1.04) =
    BrewQuiver._on_refractometer(m -> refractometer_final_gravity(m, initial, final; wcf),
                                 s.models.refractometer)

"""
    RefractometerResult

What [`refractometer`](@ref) gives a refractometer calculator: the readings it read, the
gravities computed from them, and those gravities as the session shows them (`""` where
there is none).

- `initial`, `final`: the readings in Brix (`nothing` if left empty);
- `original_gravity`: the gravity of the wort from `initial`, in `°P`;
- `final_gravity`: the apparent final gravity from both readings, in `sg`;
- `original_text`, `final_text`: those gravities formatted with the units of the session;
- `model`: the name of the refractometer model used.
"""
struct RefractometerResult
    initial::Union{Nothing, _BRIX}
    final::Union{Nothing, _BRIX}
    original_gravity::Union{Nothing, _PLATO}
    final_gravity::Union{Nothing, _SG}
    original_text::String
    final_text::String
    model::String
end

"""
    refractometer(s::Session, initial::AbstractString, final::AbstractString = ""; wcf = 1.04)
        -> RefractometerResult

The refractometer calculator of the session `s`, from what a user typed: the reading of the
wort before fermentation, `initial`, and of the fermented beer, `final`, in Brix (a number
without a unit is in Brix). It gives the gravity of the wort from `initial`, and the
apparent final gravity from both, with the refractometer model of `s` (chosen like the
other models: see [`model_choices`](@ref)) and the wort correction factor `wcf`. A reading
left empty gives no gravity; text that is not a reading is refused with an `ArgumentError`,
as by [`parse_as`](@ref). Nothing is stored: the quiver and its history are untouched.
"""
function refractometer(s::Session, initial::AbstractString, final::AbstractString = ""; wcf::Real = 1.04)
    bi = parse_as(initial, 0.0u"Brix"; unit = u"Brix")
    bf = parse_as(final, 0.0u"Brix"; unit = u"Brix")
    og = bi === nothing ? nothing : _in(_PLATO, refractometer_gravity(s, bi; wcf))
    fg = bi === nothing || bf === nothing ? nothing : _in(_SG, refractometer_final_gravity(s, bi, bf; wcf))
    return RefractometerResult(bi, bf, og, fg, og === nothing ? "" : format(s, og),
                               fg === nothing ? "" : format(s, fg),
                               BrewQuiver._on_refractometer(BrewQuiver._model_name, s.models.refractometer))
end
