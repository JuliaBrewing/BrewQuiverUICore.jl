# Writing a frontend

A frontend holds a [`Session`](@ref), renders its view data, and turns what users do into
commands. These are the patterns the frontends follow, whatever draws them: a desktop
window, a page in the browser, or a terminal.

## Rendering

- Draw from [`node_summaries`](@ref), [`arrow_summaries`](@ref) and [`positions`](@ref),
  never from the quiver directly: they carry what changed, what is selected, the warnings
  and the colors.
- Get the quiver with `quiver(s)` each time: undoing a structural edit restores a snapshot,
  which replaces it.
- Highlight `changed(s)` after every step; show `status(s)` and the count of `warnings(s)`
  in a status bar, with `undo_description(s)` for the Undo menu.

## Selection

Keep the cursor in the session: `select!(s, NodeRef(:kettle))`, and
`select!(s, Add(), ref)` for a click with shift. Undo and redo restore it, a renamed node
keeps it, and removed items leave it.

## Editing

| interaction | how |
|---|---|
| a number box | parse each change with [`parse_value`](@ref) and apply it (`SetAmount`, `SetArrowField`, `SetEquipmentField`); the edits merge into one step |
| a form of several fields | apply them in a [`transaction`](@ref) |
| dragging a node | [`begin_transaction!`](@ref), a [`MoveNode`](@ref) per frame, [`commit!`](@ref) on release, [`abort!`](@ref) on Escape |
| "arrange" | [`layout!`](@ref) |
| adding a lot | a picker over [`search_ingredients`](@ref), then [`add_lot!`](@ref) with the name chosen; [`set_ingredient!`](@ref) to change it |
| a refused edit | show the message of the [`CommandError`](@ref): the session is unchanged |
| quitting, opening | ask when [`isdirty`](@ref) |
| a table of lots with what each gives to a beer | [`lot_contributions`](@ref) with the product: per lot its share of the gravity points, of the colour and of the bitterness, with their texts; a `missing` measure, with the text `""`, is a blank cell |
| a drawing of what a lot holds | [`lot_form`](@ref), or the `form` of [`lot_contributions`](@ref): one of [`LOT_FORMS`](@ref) (`:grain`, `:sugar`, `:pellet`, `:cone`, `:dry`, `:slurry`, `:salt`, `:acid`, `:water`, ...), to switch on with `===` |
| a refractometer calculator | [`refractometer`](@ref) with the readings typed, showing its `original_text` and `final_text`; the model is chosen in the models window. It is a tool beside the quiver, not part of it: nothing is stored or undone |
| importing a recipe where there are no files (a browser) | the text of the file the user picks to [`try_recipe_names_text`](@ref), a chooser when there are several, then [`try_import_recipe_text`](@ref) with the index chosen: a new unsaved session, or an [`ImportFailure`](@ref) whose fixed `reason` the page can show (the WebAssembly build cannot read an error) |
| saving where there are no files (a browser) | [`quiver_text`](@ref) for the text of the file, for the page to hand to the user, then [`mark_saved!`](@ref) |

## Data of the frontend

Keep what only your frontend needs in the nodeviews under your prefix (`"app.size"`,
`"app.folded"`), set with [`SetView`](@ref) so that it is undoable and saved with the
quiver; propose new unprefixed keys for the convention in this package.

## Engine additions

What is useful outside any interface belongs in BrewQuiver: propose it there, and wrap it
here in a command.
