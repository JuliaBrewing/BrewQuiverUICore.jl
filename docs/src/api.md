# API reference

```@meta
CurrentModule = BrewQuiverUICore
```

```@docs
BrewQuiverUICore
```

```@contents
Pages = ["api.md"]
Depth = 2:2
```

## Brew state

```@docs
AbstractBrewStatus
Brewed
BrewFailed
isbrewed
BrewWarning
```

## Selection

```@docs
ItemRef
NodeRef
ArrowRef
isvalid_ref
```

## Sessions

```@docs
Session
open_session
import_recipe
import_recipe_text
recipe_names
recipe_names_text
try_import_recipe_text
try_recipe_names_text
ImportFailure
NOT_BEERJSON
NO_SUCH_RECIPE
NOT_IMPORTABLE
save!
quiver_text
brew!
quiver
result
status
changed
warnings
filepath
models
selection
select!
Add
deselect!
clear_selection!
```

## Commands

```@docs
EditCommand
CommandError
apply!
validate
affected
describe
revert_record
brew_effect
Rebrews
LayoutOnly
AllNodes
RevertRecord
Inverse
Snapshot
SetInitial
SetAmount
SetIngredient
SetTemperature
SetWaterProfile
SetArrow
SetArrowField
Connect
RemoveArrow
Disconnect
AddNode
RemoveNode
RenameNode
SetVessel
Equip
SetEquipmentField
SetView
MoveNode
Solve
```

## History

```@docs
History
undo!
redo!
canundo
canredo
undo_description
redo_description
history
isdirty
mark_saved!
mergekey
begin_transaction!
commit!
abort!
transaction
intransaction
```

## View data

```@docs
format
display_digits
display_unit
parse_value
parse_as
input_unit
NodeSummary
node_summary
node_summaries
RESULT_COLUMNS
node_color
vessel_groups
results_table
ArrowSummary
ArrowParameter
arrow_summary
arrow_summaries
FieldSpec
fields
solid_rows
liquor_rows
mineral_rows
node_detail
NodeDetail
contents_detail
ContentsDetail
ContentRow
arrow_fields
ArrowField
edit_arrow_field!
edit_amount!
timeline_rows
vessel_bookings
solution_rows
SolutionRows
SolvedParameter
SolvedTarget
```

## Layout

```@docs
layout
layout!
positions
crossings
```

## Ingredients and inventory

```@docs
WATER_AGENTS
library
set_library!
catalog
find_ingredient
ingredient_name
add_lot!
set_ingredient!
STARTER_LIBRARY
search_ingredients
fresh_label
default_amount
inventory_rows
consume_stock!
save_library
export_recipes
```

## Styles

```@docs
Style
BJCP_STYLES
search_styles
find_style
StyleCheck
StyleMeasure
style_check
```

## Templates

```@docs
TEMPLATES
template
```

## Models

```@docs
SetModels
MODEL_CHOICES
models_in_use
set_model
ModelChoice
model_choices
```

## Lot contributions

```@docs
lot_contributions
LotContribution
```

## Lot forms

```@docs
lot_form
LOT_FORMS
```

## Refractometer

```@docs
refractometer
RefractometerResult
refractometer_gravity(::Session, ::UnitfulBrewing.SugarContents)
refractometer_final_gravity(::Session, ::UnitfulBrewing.SugarContents, ::UnitfulBrewing.SugarContents)
```

## Units

```@docs
UNIT_CHOICES
UnitPreferences
with_unit
UnitChoice
unit_choices
unit_role
preferred_unit
units
set_units!
units_path
load_units
save_units
contents_text
amount_role
unit_symbol
```
