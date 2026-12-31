"""
    BrewQuiverUICore

The frontend-neutral core of the BrewQuiver user interfaces: an editing [`Session`](@ref) of
a quiver of BrewQuiver, with its file, its brew, the selection and (in later versions) the
edit commands, their history with undo and redo, view data and layout. Plain Julia data and
functions, shared by the frontends (the graphical interfaces of BrewQuiver).
"""
module BrewQuiverUICore

using Unitful
using UnitfulBrewing
using BrewingFormulas
using BrewQuiver
import TOML
import BeerJSON
using BeerJSON: BeerJSONParser, readjson, writejson, fromjsontext
using Logging: Logging, AbstractLogger, LogLevel, Warn, with_logger

include("brewstate.jl")
include("selection.jl")
include("commands.jl")
include("history_types.jl")
include("unit_types.jl")
include("session.jl")
include("apply.jl")
include("history.jl")
include("format.jl")
include("parse.jl")
include("views.jl")
include("layout.jl")
include("catalog.jl")
include("starter.jl")
include("templates.jl")
include("styles.jl")
include("models.jl")
include("inventory.jl")
include("units.jl")
include("inspect.jl")
include("refractometer.jl")
include("contributions.jl")
include("forms.jl")

# brew state
export AbstractBrewStatus, Brewed, BrewFailed, isbrewed, BrewWarning

# selection
export ItemRef, NodeRef, ArrowRef, isvalid_ref

# sessions
export Session, open_session, import_recipe, recipe_names, save!, quiver_text, brew!
export import_recipe_text, recipe_names_text, try_import_recipe_text, try_recipe_names_text
export ImportFailure, NOT_BEERJSON, NO_SUCH_RECIPE, NOT_IMPORTABLE
export LotContribution, lot_contributions, lot_form, LOT_FORMS
export quiver, result, status, changed, warnings, filepath, models
export selection, select!, Add, deselect!, clear_selection!

# commands
export EditCommand, CommandError, apply!
export validate, affected, describe, revert_record, brew_effect
export Rebrews, LayoutOnly, AllNodes, RevertRecord, Inverse, Snapshot
export SetInitial, SetAmount, SetIngredient, SetTemperature, SetWaterProfile, SetArrow,
    SetArrowField, Connect, RemoveArrow,
    Disconnect, AddNode, RemoveNode, RenameNode, SetVessel, Equip, SetEquipmentField, SetView,
    MoveNode, Solve

# history
export History, undo!, redo!, canundo, canredo, undo_description, redo_description, history,
    isdirty, mark_saved!, mergekey, begin_transaction!, commit!, abort!, transaction, intransaction

# view data
export format, display_digits, display_unit, parse_value, input_unit
export NodeSummary, node_summary, node_summaries, RESULT_COLUMNS, node_color, vessel_groups,
    results_table, ArrowSummary, ArrowParameter, arrow_summary, arrow_summaries, FieldSpec, fields,
    solid_rows, liquor_rows, mineral_rows, node_detail, NodeDetail, ContentsDetail, ContentRow,
    contents_detail, ArrowField, arrow_fields, edit_arrow_field!, edit_amount!, timeline_rows, vessel_bookings,
    solution_rows, SolutionRows, SolvedParameter, SolvedTarget

# layout
export layout, layout!, positions, crossings

# ingredients
export WATER_AGENTS, STARTER_LIBRARY, library, set_library!, catalog, find_ingredient,
    search_ingredients, ingredient_name, add_lot!, set_ingredient!, TEMPLATES, template, fresh_label,
    default_amount, parse_as

# styles
export Style, BJCP_STYLES, search_styles, find_style, StyleMeasure, StyleCheck, style_check
export inventory_rows, consume_stock!, save_library, export_recipes

# models
export SetModels, MODEL_CHOICES, models_in_use, set_model, ModelChoice, model_choices
export refractometer, RefractometerResult, refractometer_gravity, refractometer_final_gravity

# units
export UNIT_CHOICES, UnitPreferences, with_unit, UnitChoice, unit_choices, unit_role, preferred_unit, units, set_units!,
    units_path, load_units, save_units, contents_text, amount_role, unit_symbol

include("precompile.jl")      # (last: the workload uses the whole package)

end # module
