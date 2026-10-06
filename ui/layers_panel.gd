class_name LayersPanel
extends VBoxContainer
## Named-layers dock: lists layers top-first as custom-drawn rows (eye + lock glyphs, active/hover
## highlight, double-click-to-rename, drag-to-reorder, hover-only per-row delete) plus a full-width
## "Add Layer" row beneath the list. A layer with shapes on it shows a chevron; expanding it lists
## one child row per shape ("Shape 1", "Shape 2", ... or a custom name). A shape with a Border (see
## TopologyOps.add_border / .claude/docs/BORDER_SHAPES.md) has no row or tile for it: the Border is folded
## into its shape's entry (`_fold_borders`) -- its art is part of the shape's picture, a badge marks the
## shape, and Remove / Reset / Hide Border sit on the shape's own menu.
## Expand state and this panel's own multi-select persist across sessions, per asset -- see
## set_asset_key/_persist_state.
##
## Left-click a layer row or shape row to select it into this panel's own persistent multi-select
## (`_selected_shape_keys`/`_selected_layer_ids`) — a plain click replaces the selection with just
## that row, ctrl/shift-click toggles it in/out (standard multi-select idiom), so multiple layers
## and/or shapes can be selected together at once. Selecting a layer row is shorthand for selecting
## every one of its current children, so a layer's own row highlights ONLY when ALL of its children
## are selected (a partial selection leaves it unhighlighted — same idea as a tri-state checkbox
## tree); an empty layer (no children to expand into) tracks its own selected flag directly
## (`_selected_layer_ids`) since there's nothing else to derive it from. `panel_selection_changed`
## fires on every change, carrying the fully-expanded shape list — `editor_shell` resolves it into
## every vertex of the picked shapes THEMSELVES (never a neighbour sharing a corner) and feeds
## `CanvasView.set_edit_focus`, scoping which vertex handles show, which edges the Edge/Curve wireframe
## draws AND which are interactable (see CLAUDE.md "Layers panel drives handle visibility, not selection") to
## whatever's selected here; nothing selected means no restriction at all. This is deliberately
## separate from the real canvas `SelectionModel` — hovering previews on canvas (same per-element
## hover styling CanvasView already draws) without touching either selection; right-click a lone
## shape row for "Duplicate" (emits shape_duplicate_requested; the shell clones just that row's own
## shape via TopologyOps.shape_component + ClipboardOps -- NOT connected_component, which would also
## sweep in any other shape merely touching this one at a shared vertex), "Select Vertices"/"Select
## Edges"/"Select Faces"/"Select Shape" (the opt-in path to actually populate the real
## SelectionModel, switching the toolbar's Edit mode to match, see shape_select_kind_requested), or
## "Add Border" (only offered when the shape has none yet) / "Remove Border" / "Reset Border Shape" /
## "Hide Border" (once it has one). Shape rows also get their own eye toggle (editor-only hide, see
## TopologyOps.set_shape_hidden, which cascades to the shape's Border), double-click rename, and
## drag-to-reorder scoped to same layer (see TopologyOps.reorder_shape, which carries the Border along) —
## not trash-deletable, a shape is removed via its geometry, not this row.
##
## Any shape-row right-click (one row or a whole multi-select, same-layer or not) also offers
## "Move to Layer >" -- a submenu of "New Layer" plus every layer/sub-layer in this panel's own tree
## order (see LayerMenu.populate) that reassigns the whole selection onto the chosen one in a single
## undo step, the menu counterpart of dragging a shape row onto a layer row ("New Layer" mints a
## fresh default-named layer inside that same step). See shapes_move_to_layer_requested /
## _add_move_to_layer_submenu.
##
## Multiple shape rows can also be grouped: right-click on a multi-selected set of ≥2 same-layer
## rows offers "Group", which creates a SUB-LAYER (see LayerData.parent_id, TopologyOps.create_group)
## and reassigns the selected shapes onto it -- a "Group" is a sub-layer, not a separate data concept
## (see CLAUDE.md "Groups are sub-layers"), so it renders as an ordinary expandable layer row (the
## same `_Row`/`_add_layer_row` recursion any sub-layer uses) and already gets opacity/color-tag/
## delete/rename/reorder/merge-down/full drag-and-drop for free instead of a narrower bespoke row type.
##
## The top bar (LayersViewBar) switches shapes between these rows and a Grid view: an expanded
## layer's shapes as square thumbnail tiles (ShapeTile in a TileFlow), each fitted by its own bbox.
## Rows and tiles are both ShapeItem, filled and wired by one `_make_shape_item`, and found through one
## on-screen walk (`_items()`), so every gesture above works the same in either view. See
## .claude/docs/LAYERS_PANEL.md "Grid view".
##
## Ctrl+click on ANY row's eye (layer, shape, Line; row or tile) keeps that row -- and the multi-select it
## sits in -- visible and hides everything else, instead of toggling it (`visibility_solo_requested`, see
## .claude/docs/LAYERS_PANEL.md "Ctrl+click on an eye solos"); every eye's tooltip says so.
##
## Pure view — it emits intent signals and the shell mutates the document, then calls refresh().

signal add_requested
## Right-click "Add Sub-layer" on a TOP-LEVEL row only (one level of nesting, see LayerData
## .parent_id) -- adds a new sub-layer directly above `parent_id` in z-order.
signal add_sub_layer_requested(parent_id: int)
## Right-click "Move > <layer>" / "Move > To Root" on a layer row -- reparents it under the chosen
## top-level layer, or un-nests it when `new_parent_id` is -1 (see TopologyOps.move_layer_to_parent).
## Which entries are pickable is LayerMoveMenu's call (LayerStore.can_set_parent).
signal layer_move_to_parent_requested(layer_id: int, new_parent_id: int)
signal delete_requested(id: int)
signal select_requested(id: int)
signal visibility_set(id: int, visible: bool)
## Eye-toggling a layer row that's part of a 2+ multi-select applies the same on/off state to every
## other selected layer row too, instead of just the one under the mouse -- see _on_layer_eye_toggled.
signal visibility_batch_set(layer_ids: Array[int], visible: bool)
## Ctrl+click on ANY row's eye (layer, shape or Line; list row or grid tile): keep the clicked row visible
## and hide everything else -- the inverse of a plain eye click, one undo step. Each array is the rows of
## that kind to KEEP, the clicked one first: the rest of the multi-select it sits in joins it
## (_layer_batch for a layer; every highlighted shape AND Line for a leaf, _on_leaf_eye_solo). See
## VisibilitySolo and editor_shell._on_visibility_solo.
signal visibility_solo_requested(layer_ids: Array[int], seed_ids: Array[int], line_ids: Array[int])
signal lock_set(id: int, locked: bool)
signal rename_requested(id: int, new_name: String)
signal reorder_requested(id: int, to_index: int)  # to_index is a LayerStore index (bottom-first)
## A sub-layer row's "Z-index" submenu pick: move it to stack position `z` among ALL layers (1 = bottom), see
## LayerStore.set_stack_z. Only ever emitted for a pick `LayerStore.can_set_stack_z` allows.
signal layer_z_requested(id: int, z: int)
signal select_all_requested(id: int)
signal duplicate_requested(id: int)
signal copy_requested(id: int)
signal merge_down_requested(id: int)
signal move_selection_requested(id: int)
signal opacity_requested(id: int, at: Vector2)
## Right-click a layer/sub-layer row's own EYE icon specifically (not the row body) -- opens
## PreviewAlphaPopup, an app-only viewing aid separate from `opacity_requested`'s real, persisted,
## exported LayerData.opacity. See set_layer_preview_alpha's doc. `ids` is the clicked layer first,
## then every other selected layer when it sits in a 2+ multi-select (_layer_batch).
signal layer_preview_alpha_requested(ids: Array[int], at: Vector2)
signal color_tag_requested(id: int, at: Vector2)
signal color_tag_cleared(id: int)
## Right-click a side-tag item on a layer row -- see LayerData.side/side_v/side_r. `axis` is
## "h" (Left/Center/Right, writes `side`), "v" (Top/Center/Bottom, writes `side_v`), or "r"
## (Inner/Outer, writes `side_r`). Clicking the already-set value for that axis clears it back to
## "" (empty string) -- each axis is independently toggled, so setting one never touches another.
signal side_requested(id: int, axis: String, side: String)
## A plain shape-row click -- besides joining this panel's own multi-select (see
## panel_selection_changed), also marks `layer_id` the active layer for new shape creation
## (editor_shell._set_active_layer), same as clicking the layer row itself would. Emitted right
## before panel_selection_changed, so the shell settles the Edit mode (kept if one is live) before
## that selection is resolved for it.
signal shape_select_requested(layer_id: int, seed_id: int)
## Fires whenever this panel's own multi-select (layers/shapes/lines) changes -- one entry per
## selected row: `{"seed_id": int}` for a shape row, `{"layer_id": int}` for a layer/sub-layer row,
## `{"line_id": int}` for a Line row (.claude/docs/LINES.md; all three are mutually exclusive in the
## multi-select, but the consumer handles every kind regardless).
## `editor_shell._on_panel_selection_changed` resolves the rows through `PanelSelection.resolve` into
## `CanvasView.set_edit_focus` plus the live Edit mode's own handles of them in the real
## SelectionModel (Vertex mode: their vertices, Layer mode: their whole layers, ...).
signal panel_selection_changed(shapes: Array[Dictionary])
signal shape_hover_requested(seed_id: int)
signal shape_hover_cleared
## A Line row was plain-clicked -- the LineStore.Kind.LINE twin of shape_select_requested. Emitted
## right before panel_selection_changed, like it.
signal line_select_requested(layer_id: int, line_id: int)
signal line_visibility_set(line_id: int, visible: bool)
## Eye-toggling a Line row that's part of a 2+ multi-select applies the same on/off state to every
## other selected Line row too -- see _on_line_eye_toggled.
signal line_visibility_batch_set(line_ids: Array[int], visible: bool)
signal line_rename_requested(line_id: int, new_name: String)
signal line_delete_requested(line_id: int)
signal line_move_to_layer_requested(line_id: int, target_layer_id: int)
## Line row context menu "Close Path" (.claude/docs/LINES.md) -- see TopologyOps.close_line.
signal line_close_requested(line_id: int)
## Shape row context menu "Open Path" -- `edge_id` is whichever ONE boundary edge of `seed_id` is
## currently selected on the canvas (Edge mode); the item is disabled otherwise, since which edge
## gets dropped is never guessed. See TopologyOps.open_face.
signal shape_open_path_requested(seed_id: int, edge_id: int)
## Hovering a layer or sub-layer row -- preview all its own direct shapes at once, same idiom as
## shape_hover_requested (shares shape_hover_cleared for the unhover side).
signal layer_hover_requested(layer_id: int)
signal shape_visibility_set(seed_id: int, visible: bool)
## Eye-toggling a shape row that's part of a 2+ multi-select applies the same on/off state to every
## other selected shape row too -- see _on_shape_eye_toggled.
signal shape_visibility_batch_set(seed_ids: Array[int], visible: bool)
## Right-click a shape row's own EYE icon specifically (not the row body) -- opens
## PreviewAlphaPopup, an app-only viewing aid. See set_shape_preview_alpha's doc. `seed_ids` is the
## clicked shape first, then every other highlighted shape when it sits in a 2+ multi-select
## (_shape_batch).
signal shape_preview_alpha_requested(seed_ids: Array[int], at: Vector2)
signal shape_rename_requested(seed_id: int, new_name: String)
signal shape_reorder_requested(layer_id: int, seed_id: int, target_seed_id: int, before: bool)
## A _ShapeRow was dragged from a different layer and dropped directly on `target_layer_id`'s own row
## (not one of its shape children) -- moves the whole shape unit there, see
## TopologyOps.move_shape_to_layer.
signal shape_move_to_layer_requested(seed_id: int, target_layer_id: int)
## Right-click "Move to Layer > <layer>" on 1..N multi-selected shape rows -- reassigns every
## selected shape unit (its Border included, see TopologyOps.move_shape_to_layer) onto
## `target_layer_id` in one undo step. The menu counterpart of the drag-and-drop
## shape_move_to_layer_requested above, which stays single-shape; the destination list is built by
## LayerMenu.populate so it mirrors this panel's own layer/sub-layer tree. Unlike "Group", the
## selected rows need NOT share a source layer. `target_layer_id` is `LayerMenu.NEW_LAYER` for the
## menu's "New Layer" entry -- the shell mints that layer inside the same undo step.
signal shapes_move_to_layer_requested(seed_ids: Array[int], target_layer_id: int)
## Right-click "Group" on ≥2 multi-selected same-layer shape rows -- creates a sub-layer of
## `layer_id` and reassigns `member_ids` onto it (see TopologyOps.create_group, CLAUDE.md "Groups
## are sub-layers").
signal group_requested(layer_id: int, member_ids: Array[int])
signal shape_duplicate_requested(seed_id: int)
signal shape_delete_requested(seed_id: int)
## Right-click "Select ..." on a single shape row -- the opt-in counterpart to a plain click
## (see shape_select_requested above). `select_kind` is a SelectionModel.Kind to select just
## vertices/edges/faces, or the sentinel `SELECT_ALL` below for the whole connected component
## ("Select Shape"). The shell also switches the toolbar's Edit mode to match.
signal shape_select_kind_requested(seed_id: int, select_kind: int)
## Right-click "Add Border" on a single shape row that has none yet -- see TopologyOps.add_border.
signal shape_add_border_requested(seed_id: int)
## Right-click "Remove Border" on a shape row that owns one -- `seed_id` is the SHAPE's (a Border has no
## row of its own); the shell resolves its Border and deletes just that face (no cascade upward).
signal shape_remove_border_requested(seed_id: int)
## Right-click "Reset Border Shape" on a shape row that owns a Border -- drops every hand edit (moved
## vertices, hand-bent edges) so it snaps back to the pure derived offset of its parent, see
## TopologyOps.reset_border_edits. `seed_id` is the SHAPE's.
signal shape_reset_border_requested(seed_id: int)
## Right-click "Hide Border" / "Show Border" on a shape row that owns a Border -- hides or shows just the
## Border (the shape's own eye cascades to it, this is the Border-only twin). `seed_id` is the SHAPE's.
signal shape_border_hidden_requested(seed_id: int, hidden: bool)
## Right-click "Add Outline" (`on` true) / "Remove Outline" (false) on a single shape row -- the live face stroke
## (STROKES.md), applied to every member of the shape; the shell re-filters through TopologyOps.outline_*_targets.
signal shape_outline_requested(seed_id: int, on: bool)
## Right-click "Update Border" on a Layer Border shape's own row -- regenerates that layer's border
## from its recipe, discarding hand edits.
signal layer_border_update_requested(seed_id: int)
## Click on the colour swatch on a border row -- `at` anchors the colour popup (a screen position).
signal layer_border_color_requested(seed_id: int, at: Vector2)
## Right-click "Simplify" on a Layer Border shape's own row -- selects the border and opens the grid
## toolbar's Simplify panel on it, see .claude/docs/SIMPLIFY.md.
signal layer_border_simplify_requested(seed_id: int)
## The Layer Border settings panel for `layer_id`: the badge on a layer row, a click on a border row's width
## number, or "Layer Border..." in a layer row's or a border row's menu. The panel is where a border is added,
## updated, recoloured, copied, pasted and removed.
signal layer_border_settings_requested(layer_id: int)
## "Remove Layer Border" on a border row -- deletes every ring's shapes of that layer (the recipe stays).
signal layer_border_remove_requested(layer_id: int)
## "Paste Border Style" in a multi-layer menu -- applies the clipboard's recipe (copied in the settings panel,
## see has_border_style_clipboard below) to these layers, adding or regenerating their border, one undo step.
signal layers_border_paste_requested(ids: Array[int])
## "Exclude from Layer Border" / "Include in Layer Border" on a single shape row -- see
## FaceStore.set_layer_border_excluded / .claude/docs/LAYER_BORDERS.md.
signal shape_layer_border_excluded_requested(seed_id: int, value: bool)
## Right-click "Mark as Tint Target"/"Remove Tint Target" on a single shape row -- see
## FaceStore.set_tint_target / .claude/docs/CREATURE_COLOR_VARIANTS.md.
signal shape_tint_target_requested(seed_id: int, value: bool)
## Right-click a side-tag item on a single shape row -- see FaceData.side/side_v/side_r. Same
## "h"/"v"/"r" axis convention as `side_requested` above.
signal shape_side_requested(seed_id: int, axis: String, side: String)
## Right-click "Use Parent Name" on a single shape row -- see FaceData.use_parent_name/
## TopologyOps.shape_uses_parent_name.
signal shape_use_parent_name_requested(seed_id: int, value: bool)
## Right-click "Copy Painting" on a single shape row -- stashes fill/gradient/pattern_recipe from
## this face into editor_shell's session-only clipboard. See has_painting_clipboard below.
signal shape_copy_painting_requested(seed_id: int)
## Right-click "Paste Painting" on a single shape row -- only offered (enabled) once something's
## been copied this session, see has_painting_clipboard.
signal shape_paste_painting_requested(seed_id: int)
## Right-click "Make Component"/"Remove Component" on a single layer/sub-layer row -- see
## ComponentOps.set_component_master / .claude/docs/COMPONENTS.md.
signal component_master_requested(id: int, value: bool)
## Right-click "Add Instance" on a component-master row -- see ComponentOps.add_instance.
signal add_instance_requested(id: int)
## Right-click "Swap Horizontally" on an instance root row -- immediate toggle, see
## ComponentOps.set_instance_flip. Position moves via ordinary canvas drag/nudge instead (see
## EditTool/editor_shell._nudge), not a menu action.
signal instance_swap_horizontal_requested(id: int)
## Right-click "Allow Color Overrides"/"Lock Colors" on an instance root row -- see
## ComponentOps.set_instance_unlocked.
signal instance_unlocked_requested(id: int, value: bool)
## Right-click "Detach from Component" on an instance root row -- see ComponentOps.detach_instance.
signal detach_instance_requested(id: int)
## Right-click "Auto-name Children" on a layer row -- see LayerData.force_children_names/
## TopologyOps.shape_uses_parent_name.
signal force_children_names_requested(id: int, value: bool)
## Right-click "Make Component"/"Remove Component" on a single shape row -- see
## ShapeComponentOps.set_shape_component_master / .claude/docs/COMPONENTS.md's "Shape
## Components" section. Same idea as component_master_requested above, one shape at a time.
signal shape_component_master_requested(seed_id: int, value: bool)
## Right-click "Add Instance" on a Shape Component row -- see ShapeComponentOps.add_shape_instance.
## Always lands on the master's own layer -- no target to choose, unlike add_instance_requested.
signal add_shape_instance_requested(seed_id: int)
## Right-click "Swap Horizontally" on a Shape Instance row -- same immediate-toggle idiom as
## instance_swap_horizontal_requested above, see ShapeComponentOps.set_shape_instance_flip.
signal shape_instance_swap_horizontal_requested(seed_id: int)
## Right-click "Allow Color Overrides"/"Lock Colors" on a Shape Instance row -- see
## ShapeComponentOps.set_shape_instance_unlocked.
signal shape_instance_unlocked_requested(seed_id: int, value: bool)
## Right-click "Detach from Component" on a Shape Instance row -- see
## ShapeComponentOps.detach_shape_instance.
signal detach_shape_instance_requested(seed_id: int)

# --- Multi-select context menus ------------------------------------------------------------------
# Right-clicking a row that sits in a 2+ multi-select opens a menu of ONLY the actions that mean the
# same thing for every selected item; each lands as one undo step. Which actions batch, and why the
# rest stay single-row, is in .claude/docs/LAYERS_PANEL.md ("Multi-select context menus"). Every id
# list is pre-filtered to the items the action applies to.
signal shapes_duplicate_requested(seed_ids: Array[int])
signal shapes_delete_requested(seed_ids: Array[int])
## `select_kind` as in shape_select_kind_requested.
signal shapes_select_kind_requested(seed_ids: Array[int], select_kind: int)
signal shapes_add_border_requested(seed_ids: Array[int])
signal shapes_outline_requested(seed_ids: Array[int], on: bool)
signal shapes_tint_target_requested(seed_ids: Array[int], value: bool)
signal shapes_layer_border_excluded_requested(seed_ids: Array[int], value: bool)
signal shapes_paste_painting_requested(seed_ids: Array[int])
signal layers_select_all_requested(ids: Array[int])
signal layers_duplicate_requested(ids: Array[int])
signal layers_delete_requested(ids: Array[int])
signal layers_move_to_parent_requested(ids: Array[int], new_parent_id: int)
signal layers_border_add_requested(ids: Array[int])
signal layers_opacity_requested(ids: Array[int], at: Vector2)
signal layers_color_tag_requested(ids: Array[int], at: Vector2)
signal layers_color_tag_cleared(ids: Array[int])
signal lines_delete_requested(line_ids: Array[int])
signal lines_move_to_layer_requested(line_ids: Array[int], target_layer_id: int)

const SELECT_ALL := -1  # shape_select_kind_requested's select_kind sentinel for "the whole shape"

enum _MenuId { SELECT_ALL, DUPLICATE, COPY, MERGE_DOWN, MOVE_SELECTION, ADD_SUBLAYER, MOVE_TO_PARENT, OPACITY, COLOR_TAG, CLEAR_TAG,
	SIDE_H_LEFT, SIDE_H_CENTER, SIDE_H_RIGHT, SIDE_V_TOP, SIDE_V_CENTER, SIDE_V_BOTTOM, SIDE_R_INNER, SIDE_R_OUTER, FORCE_CHILDREN_NAMES, DELETE,
	MAKE_COMPONENT, REMOVE_COMPONENT, ADD_INSTANCE, SWAP_HORIZONTAL, ALLOW_OVERRIDES, LOCK_COLORS, DETACH_INSTANCE,
	ADD_LAYER_BORDER, LAYER_BORDER_SETTINGS, PASTE_BORDER_STYLE, Z_INDEX }  # Add and Paste are the multi-layer menu's batch items, Settings the single menu's one entry, Z_INDEX the sub-layer-only submenu's parent item
enum _ShapePopupMode { MULTI, SINGLE }
enum _ShapeMenuId { DUPLICATE, DELETE, SELECT_VERTICES, SELECT_EDGES, SELECT_FACES, SELECT_SHAPE, ADD_BORDER, REMOVE_BORDER, RESET_BORDER, MARK_TINT_TARGET, UNMARK_TINT_TARGET,
	SIDE_H_LEFT, SIDE_H_CENTER, SIDE_H_RIGHT, SIDE_V_TOP, SIDE_V_CENTER, SIDE_V_BOTTOM, SIDE_R_INNER, SIDE_R_OUTER, USE_PARENT_NAME, COPY_PAINTING, PASTE_PAINTING,
	MAKE_SHAPE_COMPONENT, REMOVE_SHAPE_COMPONENT, ADD_SHAPE_INSTANCE, SHAPE_SWAP_HORIZONTAL, SHAPE_ALLOW_OVERRIDES, SHAPE_LOCK_COLORS, DETACH_SHAPE_INSTANCE,
	OPEN_PATH,  # .claude/docs/LINES.md -- see shape_open_path_requested
	MOVE_TO_LAYER,  # the "Move to Layer" submenu's own parent item -- the chosen layer arrives on `_move_menu.id_pressed` instead, see _on_move_menu_action
	UPDATE_LAYER_BORDER, SIMPLIFY_LAYER_BORDER,  # .claude/docs/LAYER_BORDERS.md -- colour/width live on the row itself, see ShapeItem.border_color_requested
	LAYER_BORDER_COLOR,  # ... except in the grid view, whose tiles have no swatch: the menu carries the colour there
	LAYER_BORDER_SETTINGS, REMOVE_LAYER_BORDER,  # the border's own menu: the settings panel, Remove
	EXCLUDE_FROM_LAYER_BORDER, INCLUDE_IN_LAYER_BORDER,  # a plain shape's per-shape exclusion, see FaceData.layer_border_excluded
	TOGGLE_BORDER_HIDDEN,  # "Hide Border" / "Show Border" on a shape that owns a Border, see _add_border_items
	ADD_OUTLINE, REMOVE_OUTLINE }  # the live outline (face stroke), see _add_outline_items
## Multi-select shape menu items with no single-row twin -- the rest reuse `_ShapeMenuId`, so GROUP
## sits past its range.
enum _MultiMenuId { GROUP = 100 }

var _list := VBoxContainer.new()
var _scroll: ScrollContainer
var _active_id := -1
var _ui_order: Array[int] = []  # top-first ids from the last refresh, cached for drop-index math
var _popup: PopupMenu
var _ctx_row: _Row
## What the open layer menu acts on: `_ctx_row`'s layer, then the rest of its multi-select (`_layer_batch`).
## 2+ = the multi-select menu.
var _ctx_layer_ids: Array[int] = []
var _ctx_pos: Vector2
var _doc: AssetDocument
var _asset_key := ""  # current asset's store key -- persistence bucket for the state below, see set_asset_key
## App-only per-row viewing aid (PreviewAlphaPopup, right-click a row's eye icon) -- absent key =
## 1.0 (no override). Deliberately NOT run through _persist_state()/set_asset_key()'s Settings
## bucket like _expanded below: session-only, mirrors CanvasView's own copy (the real source of
## truth, see CanvasView.set_layer_preview_alpha's doc) purely so a row refresh() creates or re-fills
## can redraw its eye icon at the right dimmed alpha without a round-trip through editor_shell. Cleared alongside CanvasView's copy on every document switch,
## see clear_preview_alpha.
var _layer_preview_alpha: Dictionary[int, float] = {}
var _shape_preview_alpha: Dictionary[int, float] = {}
var _expanded: Dictionary = {}  # layer id -> true, persisted per asset_key (Settings.UI_LAYERS_PANEL_STATE)
## Layer ids force-expanded because a selection currently lands inside them -- tracked separately
## from `_expanded` so that force only fires once per "selection enters this layer" transition,
## letting a user's own chevron collapse afterward stick even while that same selection is still
## active. Cleared the moment the selection leaves, so the next time selection lands there it
## auto-expands again.
var _auto_expanded_layers: Dictionary = {}
## Last real canvas-selection arrays `refresh()` was called with -- purely-local UI actions
## (chevron toggle, row multi-select) call `refresh(_doc, _active_id)` with no selection args of
## their own; reusing these instead of silently defaulting to "nothing selected" keeps
## `_auto_expanded_layers` (and the row highlight logic) consistent with the real selection across a
## purely-local refresh.
var _last_sel_faces: Array[int] = []
var _last_sel_edges: Array[int] = []
var _last_sel_verts: Array[int] = []
var _last_sel_lines: Array[int] = []
## Counts refresh() passes -- lets EditorShell skip a queued rebuild the panel has already done
## since the selection last changed (see `note_selection` / editor_shell._flush_layers_refresh).
var _refresh_gen := 0
## Set once per refresh() call, read by _add_line_rows/_make_line_row -- a Line row's own scope is
## small enough (no batched borders-style lookup needed) that threading this as a parameter
## through _add_layer_row's whole recursive call chain isn't worth it; refresh() is synchronous and
## never reentrant, so a plain instance var is safe here.
var _sel_lines: Dictionary = {}
## Set once per refresh() call, like `_sel_lines`: which shape rows the canvas selection lights.
var _highlight: ShapeHighlight
var _selected_shape_keys: Dictionary = {}  # "layer:seed" -> {"layer_id","seed_id"}, this panel's own persistent multi-select
var _selected_layer_ids: Dictionary = {}  # layer_id -> true; ONLY meaningful for a childless layer (nothing to expand a selection into)
## "layer:line" -> {"layer_id","line_id"}, this panel's own persistent multi-select for Line rows --
## a SEPARATE dict from _selected_shape_keys since a line id and a face id are different id spaces
## (LineStore vs FaceStore both start at 1), so folding them into one dict risks a same-numbered
## line and face reading as the same key. See .claude/docs/LINES.md.
var _selected_line_keys: Dictionary = {}
## Ephemeral shift-range anchor -- {"kind": "layer"/"shape"/"line", "layer_id", ["seed_id"/"line_id"]}
## -- the last plain/ctrl/alt-clicked row, one end of the next shift-click's range. Not part of the
## persisted multi-select: it's interaction state, not selection, so it's never saved/restored by
## _persist_state/set_asset_key/selection_state. See _range_select.
var _range_anchor: Dictionary = {}
## Set by a shape row's `drag_started` -- see _collapse_shape_select_on_release.
var _shape_drag_began := false
## Whether editor_shell's session-only paint clipboard currently holds anything -- pushed down by
## the shell right after a Copy/Paste Painting action (never read from `_doc`, since the clipboard
## itself lives on the shell, not the document). Gates whether "Paste Painting" is enabled next
## time the context menu is built.
var has_painting_clipboard: bool = false
## Whether editor_shell's session-only Layer Border style clipboard holds a recipe -- "Paste Border Style"
## is only offered (enabled) then. Set by the shell after every copy.
var has_border_style_clipboard: bool = false
var _shape_popup: PopupMenu
var _shape_popup_mode := _ShapePopupMode.SINGLE
## The one boundary edge "Open Path" would drop, resolved when the single-select shape menu was
## built (-1 = not offered/not eligible) -- read back by _on_shape_popup_action's OPEN_PATH case.
## See .claude/docs/LINES.md.
var _open_path_edge_id := -1
## The "Move to Layer" submenu hanging off `_shape_popup` -- one item per layer/sub-layer, item id =
## layer id (see LayerMenu.populate). Rebuilt on every context-menu open, since both the layer tree
## and which rows must be grayed out depend on the current document and selection.
var _move_menu: PopupMenu
var _line_popup: PopupMenu
var _line_move_menu: PopupMenu
enum _LineMenuId { DELETE, CLOSE_PATH, MOVE_TO_LAYER }
## The "Move" cascade hanging off `_popup` (layer rows): "To Root", then the layer tree with a submenu
## per layer that has sub-layers (`LayerMoveMenu`), item id = layer id. Rebuilt -- nested submenus
## included -- on every context-menu open; `LayerMoveMenu.populate` wires `id_pressed` on every level.
var _layer_move_menu: PopupMenu
## The "Z-index" submenu hanging off `_popup` (sub-layer rows only): one radio item per sibling position,
## top first, item id = the z-index itself. Rebuilt on every context-menu open (`_add_z_submenu`).
var _z_menu: PopupMenu
var _mouse_over := false  # see try_rename_selected's doc
## The List / Grid toggle and the grid's tile size / columns (LayersViewBar owns their Settings). Built
## and parented in _init, not _ready, so an unmounted panel still knows its view mode AND frees the bar
## with itself. See .claude/docs/LAYERS_PANEL.md "Grid view".
var _view_bar := LayersViewBar.new()
## Whether the shapes on screen were built as grid tiles -- what `_on_view_changed` compares against to
## tell a mode switch (rebuild) from a size/columns change (reflow the live TileFlows only).
var _built_grid := false
## Grid view's per-shape art, rebuilt only when a shape's own geometry or paint changed.
var _thumbs := ShapeThumbnail.Cache.new()
## Builds missing / stale art a few ms per frame, on-screen items first (see ThumbnailScheduler) --
## a refresh never builds a thumbnail itself.
var _thumb_scheduler := ThumbnailScheduler.new()
## One refresh pass's memo for the thumbnail cache (each layer's paint order, see
## ShapeThumbnail.paint_order) -- read once per layer per pass however many compounds it holds.
var _refresh_thumb_memo: Dictionary = {}
## Set only while `_refresh_local` runs -- tells the thumbnail cache the document cannot have changed.
var _local_refresh := false
## One pass's cache lookups, "S:<seed>" / "L:<line>" -> `Cache.lookup` result: a unit is shown by its
## row or tile AND by its layer's composite icon, and must be looked up (fingerprinted) once.
var _pass_hits: Dictionary[String, Dictionary] = {}
## Each layer's composite-icon units in paint order ("S:<seed>" / "L:<line>"), and the reverse map a
## landing thumbnail uses to find the icons it belongs to. Rebuilt every pass.
var _icon_keys: Dictionary[int, Array] = {}
var _icon_layers_of: Dictionary[String, Array] = {}
## Layers whose composite icon must be redrawn once the landing thumbnails of this frame are in.
var _dirty_icons: Dictionary[int, bool] = {}
## The hover card (ShapeHoverCard): shown after CARD_DWELL_SEC on a tile or a row's icon.
var _card := ShapeHoverCard.new()
var _card_timer := Timer.new()
var _card_item: WeakRef  # the item the dwell is running for
const CARD_DWELL_SEC := 0.35
const CARD_POLL_SEC := 0.15  # a list row: re-check while hovered until the mouse is on its icon
## Screen position of the last shape right-click -- anchors a grid tile's "Border Color…"/"Border
## Width…" popups, which have no swatch/number of their own to anchor on.
var _shape_ctx_pos := Vector2.ZERO


func _init() -> void:
	add_child(_view_bar)
	_view_bar.changed.connect(_on_view_changed)
	_view_bar.filter_changed.connect(_on_filter_changed)
	_view_bar.expand_all_requested.connect(_on_expand_all)
	add_child(_thumb_scheduler)
	_thumb_scheduler.setup(_thumbs, func() -> Rect2:
		return _scroll.get_global_rect() if _scroll != null and _scroll.is_inside_tree() else Rect2())
	_thumb_scheduler.built.connect(_on_thumb_built)
	add_child(_card)
	add_child(_box_overlay)
	_card_timer.one_shot = true
	_card_timer.timeout.connect(_on_card_timer)
	add_child(_card_timer)


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		DebugLog.line("[layers] panel saw DRAG_END, success=%s" % [get_viewport().gui_is_drag_successful()])


func _ready() -> void:
	mouse_entered.connect(func() -> void: _mouse_over = true)
	mouse_exited.connect(func() -> void: _mouse_over = false)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: _card_hide())
	_scroll.gui_input.connect(_on_scroll_input)  # Ctrl+wheel tile size, box select (see _on_scroll_input)
	add_child(_scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	_scroll.add_child(_list)

	var add_btn := Button.new()
	add_btn.text = "+  Add Layer"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	add_child(add_btn)

	_popup = PopupMenu.new()
	_popup.id_pressed.connect(_on_popup_action)
	add_child(_popup)

	_layer_move_menu = PopupMenu.new()
	_popup.add_child(_layer_move_menu)

	_z_menu = PopupMenu.new()
	_z_menu.id_pressed.connect(_on_z_menu_action)
	_popup.add_child(_z_menu)

	_shape_popup = PopupMenu.new()
	_shape_popup.id_pressed.connect(_on_shape_popup_action)
	add_child(_shape_popup)

	_move_menu = PopupMenu.new()
	_move_menu.id_pressed.connect(_on_move_menu_action)
	_shape_popup.add_child(_move_menu)

	_line_popup = PopupMenu.new()
	_line_popup.id_pressed.connect(_on_line_popup_action)
	add_child(_line_popup)

	_line_move_menu = PopupMenu.new()
	_line_move_menu.id_pressed.connect(_on_line_move_menu_action)
	_line_popup.add_child(_line_move_menu)


## Switches which asset's persisted UI state (expand + multi-select) this panel reads/writes --
## call before refresh() whenever editor_shell adopts a different document. Loads `key`'s saved
## state (empty/defaults if never saved). Does NOT itself call refresh() or emit
## panel_selection_changed -- callers already refresh right after adopting a document; canvas edit
## focus is synced from that refresh's selection state via the normal panel_selection_changed path,
## triggered here directly since restoring a selection is otherwise a silent, signal-less mutation.
func set_asset_key(key: String) -> void:
	_asset_key = key
	var all_state: Dictionary = Settings.get_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_PANEL_STATE, {})
	var state: Dictionary = all_state.get(key, {})
	_expanded = (state.get("expanded", {}) as Dictionary).duplicate()
	_selected_shape_keys = (state.get("selected_shape_keys", {}) as Dictionary).duplicate(true)
	_selected_layer_ids = (state.get("selected_layer_ids", {}) as Dictionary).duplicate()
	_range_anchor = {}
	_auto_expanded_layers.clear()
	_thumbs.clear()  # another asset's shapes -- its ids mean nothing here
	_thumb_scheduler.cancel_all()
	_canvas_hover = {"kind": "", "id": -1}
	_drop_all_rows()  # ...and nor do its rows: no hover, flash or rename carries over to a new asset
	_emit_panel_selection()


## Re-keys this panel's persistence bucket without reloading -- used when the currently-open
## asset itself is renamed/moved (its ids and in-memory UI state are unchanged, only its store key
## is), so the state must move with it rather than being discarded and re-read from the new
## (nonexistent) key.
func rekey_asset(new_key: String) -> void:
	_asset_key = new_key
	_persist_state()


## This panel's own multi-select, as a plain Dictionary -- the same pair _persist_state writes to
## Settings, exposed so EditorShell can stash it in an undo entry and put the row highlight back on
## a restore. Deliberately NOT `expanded`: which rows are folded open is a navigation state the user
## owns, not something an undo should rearrange.
func selection_state() -> Dictionary:
	return {
		"selected_shape_keys": _selected_shape_keys.duplicate(true),
		"selected_layer_ids": _selected_layer_ids.duplicate(),
	}


## Restores what selection_state() captured. Does NOT emit panel_selection_changed (unlike
## set_asset_key's _emit_panel_selection): the shell writes the canvas edit focus and the real
## SelectionModel itself during a restore, so an emit here would just race its own caller. Callers
## refresh() afterwards to repaint the rows.
func set_selection_state(state: Dictionary) -> void:
	_selected_shape_keys = (state.get("selected_shape_keys", {}) as Dictionary).duplicate(true)
	_selected_layer_ids = (state.get("selected_layer_ids", {}) as Dictionary).duplicate()
	_persist_state()


func _persist_state() -> void:
	if _asset_key.is_empty():
		return
	var all_state: Dictionary = Settings.get_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_PANEL_STATE, {})
	all_state[_asset_key] = {
		"expanded": _expanded.duplicate(),
		"selected_shape_keys": _selected_shape_keys.duplicate(true),
		"selected_layer_ids": _selected_layer_ids.duplicate(),
	}
	Settings.set_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_PANEL_STATE, all_state)


## Starts an inline rename (same edit double-clicking a row starts) on the single row currently
## selected in this panel's own multi-select (`_selected_shape_keys`/`_selected_layer_ids`) -- but
## only while the mouse is actually over this panel (`_mouse_over`, tracked via mouse_entered/exited
## same as every row's own `_hovered`). editor_shell calls this first on every F2 press, before its
## normal ShortcutActions dispatch -- the mouse-over gate is what keeps this from stealing a
## global F2 binding when the mouse is elsewhere. Returns true if a
## rename was started (caller should treat the key as consumed).
func try_rename_selected() -> bool:
	if not _mouse_over:
		return false
	var row := _selected_single_row()
	if row == null:
		return false
	row.begin_rename()
	return true


## Every layer/sub-layer row picked in this panel's own multi-select. Read-only view of
## `_selected_layer_ids`, which has no SelectionModel twin (the selection holds only the Edit mode's
## handles of a pick, and may have been cleared since) -- so a caller scoping an action to "the
## selected layers" (the toolbar's Simplify in Layer mode) has to ask here.
func selected_layer_ids() -> Array[int]:
	var out: Array[int] = []
	for lid in _selected_layer_ids:
		out.append(int(lid))
	return out


## The one row matching this panel's own multi-select when it holds exactly one entry (a layer or a
## shape/Border) -- null on an empty or multi-selection. A linear scan over `_items()`, same idiom as
## set_layer_preview_alpha/set_shape_preview_alpha above.
func _selected_single_row() -> PanelRow:
	if _selected_shape_keys.size() + _selected_layer_ids.size() != 1:
		return null
	if not _selected_layer_ids.is_empty():
		return _layer_row_for(int(_selected_layer_ids.keys()[0]))
	var only_key: String = _selected_shape_keys.keys()[0]
	return _shape_item_for(int((_selected_shape_keys[only_key] as Dictionary)["seed_id"]))


## Every LIVE row on screen, in on-screen order, with each grid layer's tiles (a TileFlow's children)
## flattened in place, row-major -- the order a shift-range walks. The ONE walk every "find the live
## row" helper uses, so the list and grid views share them. Never returns a row queued for deletion:
## refresh() detaches what it drops before freeing it (`_commit_pass`), and the guard here keeps that
## true for anything else -- a queued row would sit in `_list` until the frame ends, and a same-frame
## lookup (a menu action's refresh, then the shell's flash_shape_warning) would land on it.
func _items() -> Array[Node]:
	var out: Array[Node] = []
	for child in _list.get_children():
		if child.is_queued_for_deletion():
			continue
		if child is TileFlow:
			out.append_array(child.get_children())
		else:
			out.append(child)
	return out


## The live row or tile for shape `seed_id`, or null when it isn't built (its layer is collapsed).
func _shape_item_for(seed_id: int) -> ShapeItem:
	for child in _items():
		if child is ShapeItem and (child as ShapeItem).seed_id == seed_id:
			return child
	return null


## The live row for layer `layer_id`, or null when it isn't built (its parent is collapsed).
func _layer_row_for(layer_id: int) -> _Row:
	for child in _items():
		if child is _Row and (child as _Row).layer_id == layer_id:
			return child
	return null


## Rebuilds the list from `doc`. `active_id` (editor_shell's "new shapes go here" target layer) is
## remembered for this panel's own internal re-refreshes but deliberately does NOT drive any row's
## highlight -- see below. Rows are top-first (top z at the top); a top-level layer's sub-layers (see
## LayerData.parent_id) render nested one indent step in, right after their parent row, sharing the
## SAME `_expanded` flag as the parent's own shapes (both show/hide together) -- one level only, a
## sub-layer never has sub-layers of its own. `selected_faces`/`selected_edges`/`selected_vertices`
## are the canvas SelectionModel's current contents (shell passes `_selection.of_kind(...)`) -- any
## shape row that owns a selected element (directly, or via one of its own edges/vertices), OR is
## part of this panel's own persistent multi-select (`_selected_shape_keys`), is drawn selected (see
## _ShapeRow `setup`'s trailing `selected` param) and its layer is auto-expanded so the highlight is
## actually visible -- mirrors canvas selection into the dock in
## both directions (see editor_shell._on_layer_shape_select) as well as this panel's own click-to-
## select. A layer row is drawn selected purely from `_selected_layer_ids` -- a DIRECT fact set by
## clicking/ctrl-clicking that row itself (see _on_layer_row_selected/_on_layer_row_multi_toggle), NOT
## inferred from whether all of its current children happen to also be individually selected.
## Called by editor_shell once PreviewAlphaPopup's alpha_changed fires -- writes the panel's own
## mirror dict, then updates the matching LIVE row's eye-icon alpha directly (a linear scan over
## `_items()`, cheap) rather than triggering a full refresh() mid-drag, which would tear down and
## rebuild every row.
func set_layer_preview_alpha(layer_id: int, alpha: float) -> void:
	_layer_preview_alpha[layer_id] = alpha
	var row := _layer_row_for(layer_id)
	if row != null:
		row.set_preview_alpha(alpha)


func set_shape_preview_alpha(seed_id: int, alpha: float) -> void:
	_shape_preview_alpha[seed_id] = alpha
	var item := _shape_item_for(seed_id)
	if item != null:
		item.set_preview_alpha(alpha)


## See _layer_preview_alpha's doc -- called by editor_shell whenever a new document is adopted,
## alongside CanvasView.clear_preview_alpha.
func clear_preview_alpha() -> void:
	_layer_preview_alpha.clear()
	_shape_preview_alpha.clear()


func refresh(doc: AssetDocument, active_id: int, selected_faces: Array[int] = [], selected_edges: Array[int] = [], selected_vertices: Array[int] = [], selected_lines: Array[int] = []) -> void:
	_refresh_gen += 1
	_card_hide()
	_doc = doc
	_active_id = active_id
	_last_sel_faces = selected_faces
	_last_sel_edges = selected_edges
	_last_sel_verts = selected_vertices
	_last_sel_lines = selected_lines
	var sel_faces: Dictionary = {}
	for f in selected_faces:
		sel_faces[f] = true
	var sel_edges: Dictionary = {}
	for e in selected_edges:
		sel_edges[e] = true
	var sel_verts: Dictionary = {}
	for v in selected_vertices:
		sel_verts[v] = true
	var sel_lines: Dictionary = {}
	for l in selected_lines:
		sel_lines[l] = true
	_sel_lines = sel_lines  # read by _add_line_rows/_make_line_row below, own-scope like the others
	_highlight = ShapeHighlight.new(doc, sel_faces, sel_edges, sel_verts, sel_lines)
	_refresh_shapes_memo.clear()  # a pass reads the document as it is NOW -- see _refresh_layer_shapes
	_refresh_borders = {}
	_refresh_parts = {}
	_refresh_thumb_memo = {}
	_built_grid = _view_bar.is_grid()
	_thumbs.begin_pass(not _local_refresh)
	_pass_nodes = {}
	_pass_list = []
	_pass_hits = {}
	_icon_keys = {}
	_icon_layers_of = {}
	_filter_shown = 0
	_match_memo = {}
	var order := doc.layers.order()
	order.reverse()  # show top layer first
	_ui_order = order  # full flat order (top-level + sub-layers) -- drop-math/bottom-most checks stay tree-agnostic
	for layer_id in order:
		if doc.layers.is_sub_layer(layer_id):
			continue  # rendered nested under its parent below, not as its own top-level row
		var l := doc.layers.get_layer(layer_id)
		if l == null:
			continue
		_add_layer_row(layer_id, l)
	_commit_pass()
	_refresh_shapes_memo.clear()
	_refresh_borders = {}
	_refresh_parts = {}
	_refresh_thumb_memo = {}
	_pass_hits = {}
	_thumbs.prune(doc)
	_scroll_to_selected_row()


## The canvas selection changed: remembered as the `_last_sel_*` every purely-local refresh() reuses,
## WITHOUT rebuilding anything. Pushed on every change, so a row click's own deferred refresh -- which
## runs after the shell already applied the click to the real selection -- draws the NEW selection,
## and the shell's queued rebuild of the same state can be skipped (`refresh_gen`).
func note_selection(faces: Array[int], edges: Array[int], verts: Array[int], lines: Array[int]) -> void:
	_last_sel_faces = faces
	_last_sel_edges = edges
	_last_sel_verts = verts
	_last_sel_lines = lines


## How many refresh() passes have run -- see `_refresh_gen`.
func refresh_gen() -> int:
	return _refresh_gen


## refresh() for a purely panel-local reason -- a row/tile click, a chevron, a context-menu select, a
## view switch. None of them can change the document, so the grid's thumbnails already validated by the
## shell's last refresh() are trusted without re-fingerprinting (ShapeThumbnail.Cache.begin_pass) --
## what keeps a tile click from paying a whole-panel signature sweep. Every document change reaches
## the panel through the shell's own refresh(), which validates.
func _refresh_local() -> void:
	_local_refresh = true
	refresh(_doc, _active_id, _last_sel_faces, _last_sel_edges, _last_sel_verts, _last_sel_lines)
	_local_refresh = false


## The List / Grid toggle, Size or Cols changed (LayersViewBar). A view switch rebuilds; a size or
## column change only reflows the live grids -- no row is rebuilt, no thumbnail re-read.
func _on_view_changed() -> void:
	if _view_bar.is_grid() != _built_grid:
		if _doc == null:
			_built_grid = _view_bar.is_grid()
			return
		_refresh_local()
		return
	for child in _list.get_children():
		if child is TileFlow and not child.is_queued_for_deletion():
			(child as TileFlow).configure(_view_bar.tile_size(), _view_bar.columns())
			_apply_extent(child as TileFlow)


## The active layer id the last refresh() drew.
func active_id() -> int:
	return _active_id


## Scrolls the panel so the first selected row (canvas selection or this panel's own multi-select)
## is visible -- a canvas click otherwise left the panel's highlight scrolled off-screen.
## ensure_control_visible no-ops when the row is already in view, so this is safe to call on every
## refresh() regardless of what triggered it. Awaits a real frame first: the rows were just
## add_child'd this same call, so a plain call_deferred fires before the VBoxContainer/
## ScrollContainer layout settles, reading a stale zero-height rect and yanking the scroll to 0
## instead of no-op'ing (this WAS a bug -- clicking any row snapped the scrollbar to the top).
func _scroll_to_selected_row() -> void:
	for child in _items():
		if child is PanelRow and (child as PanelRow).is_row_active():
			_scroll_row_into_view(child)
			return


func _scroll_row_into_view(row: Control) -> void:
	await get_tree().process_frame
	if is_instance_valid(row) and is_instance_valid(_scroll):
		_scroll.ensure_control_visible(row)


## Cheap counterpart to refresh() -- reconciles this panel's shape/line multi-select dicts
## (`_selected_shape_keys`/`_selected_line_keys`) against the CURRENT canvas selection and flips
## already-built rows' highlight in place via PanelRow.set_row_active, without freeing or rebuilding
## a single Control. This is what lets a canvas-only selection change (a grid Filter criteria tick, a
## Shape-mode marquee-select) stay in sync with the Layers panel on every change instead of only at
## occasional full refreshes -- CLAUDE.md "whole-document sweeps get a batched form" applies to a dock
## rebuild exactly as much as to a canvas redraw.
##
## `_selected_layer_ids` is NOT reconciled here except to clear it when the rebuilt shape/line dicts
## come out non-empty -- a layer pick has no SelectionModel twin to rebuild it from (the selection
## holds only the Edit mode's handles of it), so it stays exclusively click-driven; this
## only enforces the same "shape/line and layer selection are mutually exclusive" invariant every
## click handler already keeps.
##
## Returns false when a full refresh() is required instead of this cheap path:
##   * `edges`/`verts` are non-empty -- a Vertex/Edge-mode selection can highlight a shape row through
##     ShapeHighlight's vertex/edge ownership (see
##     test_refresh_activates_face_row_from_selected_boundary_vertex), which needs each row's own
##     TopologyOps.boundary_edge_ids -- not worth recomputing per row on the cheap path when the full
##     rebuild already does it once, batched, in _add_shape_rows.
##   * a selected face/line resolves to a layer (or, one level up, that layer's own parent) that
##     isn't currently expanded -- the row doesn't exist yet for set_row_active to flip; only a full
##     refresh's _add_layer_row auto-expand can build it.
##   * a face/line id doesn't resolve at all (stale) -- let refresh()'s existing dead-id tolerance
##     handle it rather than guessing.
func update_selection(faces: Array[int], edges: Array[int], verts: Array[int], lines: Array[int]) -> bool:
	if _doc == null or not edges.is_empty() or not verts.is_empty():
		return false
	if _selection_needs_full_rebuild(faces, lines):
		return false
	_last_sel_faces = faces
	_last_sel_edges = edges
	_last_sel_verts = verts
	_last_sel_lines = lines
	_reconcile_dicts_from_selection(faces, lines)
	for child in _items():
		var row := child as PanelRow
		if row == null:
			continue
		var id := _row_identity(child)
		match id.get("kind", ""):
			"shape":
				row.set_row_active(_selected_shape_keys.has(_shape_key(int(id["layer_id"]), int(id["seed_id"]))))
			"line":
				row.set_row_active(_selected_line_keys.has(_line_key(int(id["layer_id"]), int(id["line_id"]))))
			"layer":
				row.set_row_active(_selected_layer_ids.has(int(id["layer_id"])))
	_scroll_to_selected_row()
	return true


## Whether update_selection must bail to a full refresh(): a face/line id that no longer resolves, or
## one that lands in a layer (or sub-layer whose own parent) isn't currently expanded -- its row
## doesn't exist to flip yet. One level of nesting only, see LayerData.parent_id.
func _selection_needs_full_rebuild(faces: Array[int], lines: Array[int]) -> bool:
	var touched_layers: Dictionary[int, bool] = {}
	for fid in faces:
		var f := _doc.faces.get_face(fid)
		if f == null:
			return true
		touched_layers[f.layer] = true
	for lid in lines:
		var l := _doc.lines.get_line(lid)
		if l == null:
			return true
		touched_layers[l.layer] = true
	for layer_id in touched_layers:
		if not _expanded.get(layer_id, false):
			return true
		var ld := _doc.layers.get_layer(layer_id)
		if ld != null and ld.parent_id != -1 and not _expanded.get(ld.parent_id, false):
			return true
	return false


## Rebuilds `_selected_shape_keys`/`_selected_line_keys` from the given live-selection ids (the
## `SvgTreePanel._selected` mirror pattern, ported here for just these two dicts -- `_selected_layer_ids`
## stays panel-owned, see update_selection's own doc comment). Used only from update_selection's cheap
## path; refresh() deliberately does NOT call this -- several internal callers pass `_last_sel_*` right
## after writing these dicts directly themselves (e.g. _on_shape_context's collapse-to-one-row branch),
## and a rebuild from those stale args there would clobber that same write moments later.
func _reconcile_dicts_from_selection(faces: Array[int], lines: Array[int]) -> void:
	_selected_shape_keys.clear()
	for fid in faces:
		var f := _doc.faces.get_face(fid)
		if f != null:
			# A compound part has no row of its own -- it keys its primary's (.claude/docs/COMPOUND_SHAPES.md);
			# a Border keys its shape's (.claude/docs/BORDER_SHAPES.md).
			var row_fid := TopologyOps.panel_row_seed(_doc, fid)
			_selected_shape_keys[_shape_key(f.layer, row_fid)] = {"layer_id": f.layer, "seed_id": row_fid}
	_selected_line_keys.clear()
	for lid in lines:
		var l := _doc.lines.get_line(lid)
		if l != null:
			_selected_line_keys[_line_key(l.layer, lid)] = {"layer_id": l.layer, "line_id": lid}
	if not _selected_shape_keys.is_empty() or not _selected_line_keys.is_empty():
		_selected_layer_ids.clear()


## Builds one layer row (top-level, or -- called recursively once, one level only -- a sub-layer)
## plus, if expanded, its sub-layers and its own shapes.
## One refresh() pass's memo of `TopologyOps.layer_shapes` per layer, built on first ask: a pass used
## to rebuild the whole-store compound map for every layer, and every sub-layer's shapes twice (once
## for its parent's auto-expand check, once for its own rows). Cleared as the pass ends -- the
## document is free to change between refreshes.
var _refresh_shapes_memo: Dictionary[int, Array] = {}
var _refresh_parts: Dictionary = {}
var _refresh_borders: Dictionary = {}


func _refresh_layer_shapes(layer_id: int) -> Array:
	if not _refresh_shapes_memo.has(layer_id):
		if _refresh_parts.is_empty():
			_refresh_parts = {"map": TopologyOps.parts_by_primary(_doc)}
		var shapes := TopologyOps.layer_shapes_using(_doc, layer_id, _refresh_parts["map"])
		_fold_borders(shapes)
		_refresh_shapes_memo[layer_id] = shapes
	return _refresh_shapes_memo[layer_id]


## Folds each shape's own Border into its entry: `border_id` (-1 for none), the Border's face appended to
## `member_ids` (so the picture shows it behind the shape and a selected Border face lights this row) and
## its boundary edges to `edge_ids` (so a picked Border edge does too). A Border has no row or tile of its
## own (.claude/docs/BORDER_SHAPES.md). Done ONCE here, so every consumer -- rows, tiles, the layer
## composite icon, auto-expand, the thumbnail cache key -- reads the same member list; a consumer that
## saw a different list would make the cache rebuild the unit back and forth.
func _fold_borders(shapes: Array[Dictionary]) -> void:
	if _refresh_borders.is_empty():
		_refresh_borders = {"map": TopologyOps.borders_by_parent(_doc)}
	var borders: Dictionary = _refresh_borders["map"]
	for shape in shapes:
		var border_id: int = borders.get(int(shape["seed_id"]), -1)
		shape["border_id"] = border_id
		if border_id == -1:
			continue
		(shape["member_ids"] as Array).append(border_id)
		(shape["edge_ids"] as Array).append_array(TopologyOps.boundary_edge_ids(_doc, border_id))


## `show_all`: an ancestor's own name matched the name filter, so nothing below it is filtered.
func _add_layer_row(layer_id: int, l: LayerData, show_all: bool = false) -> void:
	# Name filter (LayersViewBar): a layer whose own name matches shows everything under it; any other
	# layer shows only its matching descendants, and is left out when it has none.
	var filtering := not _filter.is_empty() and not show_all
	var unfiltered := not filtering or _matches(l.name)
	if not unfiltered and not _layer_has_match(layer_id):
		return
	var indent := _SUBLAYER_INDENT if l.parent_id != -1 else 0.0
	var shapes := _refresh_layer_shapes(layer_id)
	var lines := _doc.lines.ids_in_layer(layer_id)
	var sub_layers := _doc.layers.children_of(layer_id)
	var has_selected_shape := _shapes_have_selection(layer_id, shapes)
	for sub_id in sub_layers:
		if _shapes_have_selection(sub_id, _refresh_layer_shapes(sub_id)):
			has_selected_shape = true
	# A canvas-selected Line in this layer must auto-expand it too, or its row (and therefore its
	# highlight) never gets built at all -- the Line twin of the shapes check just above.
	for lid in lines:
		if _sel_lines.has(lid):
			has_selected_shape = true
	if has_selected_shape:
		if not _auto_expanded_layers.get(layer_id, false):
			_expanded[layer_id] = true
		_auto_expanded_layers[layer_id] = true
	else:
		_auto_expanded_layers.erase(layer_id)
	# While a filter is on, every layer it shows is open (without touching the persisted `_expanded`).
	var expanded: bool = _expanded.get(layer_id, false) or not _filter.is_empty()
	# A layer with ONLY Lines (no faces, no sub-layers) still needs a clickable chevron -- without
	# `lines` here, has_shapes would read false and the chevron would never respond to a click,
	# permanently stranding its Line rows uncollapsible/unexpandable in the UI.
	var row := _make_row(layer_id, l, _selected_layer_ids.has(layer_id), not shapes.is_empty() or not sub_layers.is_empty() or not lines.is_empty(), expanded)
	row.set_indent(indent)
	_fill_layer_icon(row, layer_id)
	_pass_list.append(row)
	if not expanded:
		return
	for sub_id in sub_layers:
		var sl := _doc.layers.get_layer(sub_id)
		if sl != null:
			_add_layer_row(sub_id, sl, unfiltered)
	var entries := _shape_entries(shapes, indent)
	var line_entries := _line_entries(layer_id)
	if not unfiltered:
		var kept: Array[Dictionary] = []
		for e in entries:
			if _matches(_entry_name(layer_id, e)):
				kept.append(e)
		entries = kept
		var kept_lines: Array[Dictionary] = []
		for e in line_entries:
			if _matches(_line_name(e)):
				kept_lines.append(e)
		line_entries = kept_lines
	_filter_shown += entries.size() + line_entries.size()
	if _built_grid:
		_add_tiles(layer_id, entries, line_entries, indent)
	else:
		_add_shape_rows(layer_id, entries)
		_add_line_rows(layer_id, line_entries, indent)


# --- Name filter (LayersViewBar) ----------------------------------------------------------------
## The filter, trimmed and lower-cased -- "" = off. App-only, never persisted.
var _filter := ""
## Rows the last refresh() showed under the filter (shapes + Lines), for the `[layers] filter=` line.
var _filter_shown := 0
## One pass's "does this layer (or a sub-layer) hold a match" answers.
var _match_memo: Dictionary[int, bool] = {}


func _matches(name: String) -> bool:
	return _filter.is_empty() or name.to_lower().contains(_filter)


## A shape entry's display name -- the row's own text (ElementPaths, the one naming rule).
func _entry_name(layer_id: int, entry: Dictionary) -> String:
	return ElementPaths.shape_display_name(_doc, layer_id, _doc.faces.get_face(int(entry["seed_id"])), entry["fallback_name"])


func _line_name(entry: Dictionary) -> String:
	var l := _doc.lines.get_line(int(entry["line_id"]))
	return l.name if l != null and not l.name.is_empty() else String(entry["fallback_name"])


## Whether layer `layer_id` -- its own shapes and Lines, or a sub-layer (by name or by content) -- holds
## a filter match.
func _layer_has_match(layer_id: int) -> bool:
	if _match_memo.has(layer_id):
		return _match_memo[layer_id]
	var found := false
	for e in _shape_entries(_refresh_layer_shapes(layer_id), 0.0):
		if _matches(_entry_name(layer_id, e)):
			found = true
			break
	if not found:
		for e in _line_entries(layer_id):
			if _matches(_line_name(e)):
				found = true
				break
	if not found:
		for sub_id in _doc.layers.children_of(layer_id):
			var sl := _doc.layers.get_layer(sub_id)
			if sl != null and (_matches(sl.name) or _layer_has_match(sub_id)):
				found = true
				break
	_match_memo[layer_id] = found
	return found


## The filter text changed: rebuild and log what it shows.
func _on_filter_changed(text: String) -> void:
	var f := text.strip_edges().to_lower()
	if f == _filter:
		return
	_filter = f
	if _doc == null:
		return
	_refresh_local()
	DebugLog.line("[layers] filter=\"%s\" shown=%d" % [_filter, _filter_shown] if not _filter.is_empty() else "[layers] filter off")


## Expand all / Collapse all (LayersViewBar): every layer with anything under it opens, or all close.
## Collapsing keeps `_auto_expanded_layers`, so a selection inside a layer doesn't reopen it.
func _on_expand_all(open: bool) -> void:
	if _doc == null:
		return
	var n := 0
	if open:
		for lid in _doc.layers.order():
			if not _refresh_layer_shapes(lid).is_empty() or not _doc.layers.children_of(lid).is_empty() \
					or not _doc.lines.ids_in_layer(lid).is_empty():
				_expanded[lid] = true
				n += 1
	else:
		n = _expanded.size()
		_expanded.clear()
	_persist_state()
	_refresh_local()
	DebugLog.line("[layers] %s n=%d" % ["expand-all" if open else "collapse-all", n])


## Every direct shape unit under `layer_id` in panel order, as the dicts `_make_shape_item` builds
## from, at tree depth `indent` (0 for a top-level layer, _SUBLAYER_INDENT for a sub-layer's own
## shapes). One entry per shape: its Border is folded into it (`_fold_borders` -- `border_id`, and the
## Border's face in `member_ids`), never an entry of its own. A compound shape
## (.claude/docs/COMPOUND_SHAPES.md) is ONE entry -- its parts get none.
func _shape_entries(shapes: Array, indent: float) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var index := 0
	for shape in shapes:
		index += 1
		var seed_id: int = shape["seed_id"]
		rows.append({"seed_id": seed_id, "edge_ids": shape["edge_ids"], "member_ids": shape.get("member_ids", [seed_id]),
			"border_id": shape.get("border_id", -1), "indent": indent, "fallback_name": "Shape %d" % index})
	return rows


## List view: one row per `_shape_entries` entry.
func _add_shape_rows(layer_id: int, rows: Array[Dictionary]) -> void:
	for i in rows.size():
		var is_last := i == rows.size() - 1
		_pass_list.append(_make_shape_row(layer_id, rows[i], is_last))


## `layer_id`'s Lines in panel order as `{"line_id", "fallback_name"}` -- "Line N" counts every Line of
## the layer, so a filter never renumbers them.
func _line_entries(layer_id: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var index := 0
	for lid in _doc.lines.ids_in_layer(layer_id):
		index += 1
		out.append({"line_id": lid, "fallback_name": "Line %d" % index})
	return out


## Grid view: the layer's shape entries as tiles in one TileFlow (a shape's Border is part of its
## tile's picture, never a tile of its own), then its Lines as tiles -- the list's own order. Each
## tile's art comes from `_thumbs`; a missing or stale one is queued on `_thumb_scheduler` and drawn as
## it was (or a placeholder) until it lands.
func _add_tiles(layer_id: int, entries: Array[Dictionary], line_entries: Array[Dictionary], indent: float) -> void:
	if entries.is_empty() and line_entries.is_empty():
		return
	var flow := _take("F:%d" % layer_id, _new_tile_flow) as TileFlow
	flow.configure(_view_bar.tile_size(), _view_bar.columns())
	flow.set_margin_left(indent + _TILE_INDENT)
	var tiles: Array[Control] = []
	for entry in entries:
		tiles.append(_make_shape_tile(layer_id, entry))
	for entry in line_entries:
		tiles.append(_make_line_tile(layer_id, int(entry["line_id"]), entry["fallback_name"]))
	_sync_children(flow, tiles)
	_apply_extent(flow)
	_pass_list.append(flow)


# --- Thumbnails: tiles, row icons, layer composites ---------------------------------------------
## This pass's cache lookup of shape unit `seed_id` -- once per pass however many pictures show it; a
## missing or stale unit is queued on the scheduler (re-queued with `item`, when given, so an on-screen
## row or tile builds first).
func _shape_hit(seed_id: int, members: Array[int], item: Control) -> Dictionary:
	var key := "S:%d" % seed_id
	var hit: Dictionary = _pass_hits.get(key, {})
	if hit.is_empty():
		hit = _thumbs.lookup(_doc, seed_id, members, _refresh_thumb_memo)
		_pass_hits[key] = hit
	if not bool(hit["fresh"]) and (item != null or not _thumb_scheduler.is_queued("shape", seed_id)):
		_thumb_scheduler.request_shape(_doc, seed_id, members, item)
	return hit


## `_shape_hit`'s Line twin.
func _line_hit(line_id: int, item: Control) -> Dictionary:
	var key := "L:%d" % line_id
	var hit: Dictionary = _pass_hits.get(key, {})
	if hit.is_empty():
		hit = _thumbs.lookup_line(_doc, line_id)
		_pass_hits[key] = hit
	if not bool(hit["fresh"]) and (item != null or not _thumb_scheduler.is_queued("line", line_id)):
		_thumb_scheduler.request_line(_doc, line_id, item)
	return hit


static func _members_of(entry: Dictionary) -> Array[int]:
	var members: Array[int] = []
	for m: int in (entry["member_ids"] as Array):
		members.append(m)
	return members


## Layer `layer_id`'s composite icon: every unit of the layer and of its sub-layers, in paint order
## (layers bottom-first, a unit's Border already behind its own shape, a layer's Lines above its faces),
## drawn from the cache as the pictures land. Records which units the icon holds, so a landing redraws it.
func _fill_layer_icon(row: _Row, layer_id: int) -> void:
	var keys: Array[String] = []
	var family: Dictionary[int, bool] = {layer_id: true}
	for sub_id in _doc.layers.children_of(layer_id):
		family[sub_id] = true
	for lid in _doc.layers.order():  # bottom-first: paint order
		if not family.has(lid):
			continue
		for shape in _refresh_layer_shapes(lid):
			var seed_id: int = shape["seed_id"]
			_shape_hit(seed_id, _members_of(shape), null)
			keys.append("S:%d" % seed_id)
		for line_id in _doc.lines.ids_in_layer(lid):
			_line_hit(line_id, null)
			keys.append("L:%d" % line_id)
	_icon_keys[layer_id] = keys
	for key in keys:
		if not _icon_layers_of.has(key):
			_icon_layers_of[key] = []
		(_icon_layers_of[key] as Array).append(layer_id)
	_set_layer_icon(row, keys)


## Draws layer `row`'s composite from whatever the cache holds for `keys` now.
func _set_layer_icon(row: _Row, keys: Array) -> void:
	var parts: Array[Dictionary] = []
	var pending := false
	for key: String in keys:
		var id := int(key.substr(2))
		var thumb: Dictionary = _thumbs.cached(id) if key.begins_with("S:") else _thumbs.cached_line(id)
		if not thumb.is_empty():
			parts.append(thumb)
		if _thumb_scheduler.is_queued("shape" if key.begins_with("S:") else "line", id):
			pending = true
	row.set_icon(parts, pending)


## A thumbnail landed (ThumbnailScheduler): every live picture of that unit takes it -- its row or
## tile (and that tile's grid, when the relative scale may have moved), and, once per frame, every
## layer composite that holds it.
func _on_thumb_built(kind: String, id: int, thumb: Dictionary) -> void:
	for child in _items():
		var look: TileLook = null
		if kind == "shape" and child is ShapeItem and (child as ShapeItem).seed_id == id:
			(child as ShapeItem).set_thumb(thumb)
			look = (child as ShapeItem).look
		elif kind == "line" and child is LineItem and (child as LineItem).line_id == id:
			(child as LineItem).set_thumb(thumb)
			look = (child as LineItem).look
		if look != null and child.get_parent() is TileFlow:
			_apply_extent(child.get_parent() as TileFlow)
	var key := ("S:%d" if kind == "shape" else "L:%d") % id
	for layer_id: int in _icon_layers_of.get(key, []):
		_dirty_icons[layer_id] = true
	if not _dirty_icons.is_empty():
		_update_dirty_icons.call_deferred()


func _update_dirty_icons() -> void:
	for layer_id: int in _dirty_icons:
		var row := _layer_row_for(layer_id)
		if row != null:
			_set_layer_icon(row, _icon_keys.get(layer_id, []))
	_dirty_icons.clear()


## Relative-scale mode (LayersViewBar): every tile of `flow` spans the largest side of any unit in it,
## so they share one scale; otherwise each fits its own bbox.
func _apply_extent(flow: TileFlow) -> void:
	var extent := 0.0
	if _view_bar.is_relative():
		for c in flow.get_children():
			var look := _tile_look(c)
			if look != null and look.has_art():
				extent = maxf(extent, maxf(look.bbox.size.x, look.bbox.size.y))
	for c in flow.get_children():
		if c is ShapeItem:
			(c as ShapeItem).set_extent(extent)
		elif c is LineItem:
			(c as LineItem).set_extent(extent)


static func _tile_look(c: Node) -> TileLook:
	if c is ShapeItem:
		return (c as ShapeItem).look
	if c is LineItem:
		return (c as LineItem).look
	return null


# --- Dock gestures: Ctrl+wheel, box select ------------------------------------------------------
## Pointer input that reached the scroll area UNCONSUMED -- rows and tiles accept their own presses, so
## this is empty space: a flow's gaps and margin, the list below the last row. Connected to
## `_scroll.gui_input`, which fires BEFORE the ScrollContainer's own handling, so Ctrl+wheel can be
## taken from it (accepted) instead of scrolling.
func _on_scroll_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null:
		var wheel := mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN
		if wheel and mb.pressed and mb.ctrl_pressed:
			if _built_grid:
				_view_bar.step(1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)
				_scroll.accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_box_begin(mb.global_position, mb.ctrl_pressed)
			else:
				_box_finish()
			_scroll.accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null and _box_press:
		_box_drag(mm.global_position)
		_scroll.accept_event()


## Box select: a press on empty space arms it; a drag past BOX_THRESHOLD draws a rubber band that
## live-highlights the shape and Line items it touches (both views, across layers); the release
## selects them -- replacing the selection, or adding to it with Ctrl. Leaves only: layers and leaves
## never mix in this panel's selection. A plain click on empty space clears the selection. The band
## is kept in `_list` coordinates, so it survives the auto-scroll near the dock's edges.
const BOX_THRESHOLD := 4.0
const BOX_EDGE := 18.0  # auto-scroll zone at the scroll area's top and bottom
const BOX_SCROLL_STEP := 12
var _box_press := false
var _box_active := false
var _box_additive := false
var _box_start := Vector2.ZERO
var _box_end := Vector2.ZERO
var _box_base_shapes: Dictionary = {}
var _box_base_lines: Dictionary = {}
var _box_overlay := _BoxOverlay.new()


func _box_begin(global_pos: Vector2, additive: bool) -> void:
	_card_hide()
	_box_press = true
	_box_active = false
	_box_additive = additive
	_box_start = _to_list(global_pos)
	_box_end = _box_start
	_box_base_shapes = _selected_shape_keys.duplicate(true) if additive else {}
	_box_base_lines = _selected_line_keys.duplicate(true) if additive else {}


func _box_drag(global_pos: Vector2) -> void:
	_box_end = _to_list(global_pos)
	if not _box_active and _box_start.distance_to(_box_end) < BOX_THRESHOLD:
		return
	_box_active = true
	if _scroll != null:
		var area := _scroll.get_global_rect()
		if global_pos.y < area.position.y + BOX_EDGE:
			_scroll.scroll_vertical -= BOX_SCROLL_STEP
		elif global_pos.y > area.end.y - BOX_EDGE:
			_scroll.scroll_vertical += BOX_SCROLL_STEP
		_box_end = _to_list(global_pos)
	var hit: Dictionary[Control, bool] = {}
	for item in _box_hits():
		hit[item] = true
	for child in _items():
		var id := _row_identity(child)
		match id.get("kind", ""):
			"shape":
				(child as PanelRow).set_row_active(hit.has(child as Control) or _box_base_shapes.has(_shape_key(int(id["layer_id"]), int(id["seed_id"]))))
			"line":
				(child as PanelRow).set_row_active(hit.has(child as Control) or _box_base_lines.has(_line_key(int(id["layer_id"]), int(id["line_id"]))))
			"layer":
				(child as PanelRow).set_row_active(false)
	var r := _box_rect()
	_box_overlay.show_rect(Rect2(_list.get_global_transform() * r.position, r.size))


func _box_finish() -> void:
	if not _box_press:
		return
	_box_press = false
	_box_overlay.hide_rect()
	if not _box_active:
		if not _box_additive:
			clear_selection()  # a plain click on empty space
		return
	_box_active = false
	var hits := _box_hits()
	_selected_shape_keys = _box_base_shapes
	_selected_line_keys = _box_base_lines
	_selected_layer_ids.clear()
	for item in hits:
		var id := _row_identity(item)
		if id["kind"] == "shape":
			_selected_shape_keys[_shape_key(int(id["layer_id"]), int(id["seed_id"]))] = {"layer_id": id["layer_id"], "seed_id": id["seed_id"]}
		elif id["kind"] == "line":
			_selected_line_keys[_line_key(int(id["layer_id"]), int(id["line_id"]))] = {"layer_id": id["layer_id"], "line_id": id["line_id"]}
	_box_base_shapes = {}
	_box_base_lines = {}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()
	DebugLog.line("[layers] box n=%d%s" % [hits.size(), " add" if _box_additive else ""])


func _box_rect() -> Rect2:
	return Rect2(_box_start, Vector2.ZERO).expand(_box_end)


## Shape and Line items the band touches, in on-screen order.
func _box_hits() -> Array[Control]:
	var r := _box_rect()
	var out: Array[Control] = []
	for child in _items():
		if not (child is ShapeItem or child is LineItem):
			continue
		var c := child as Control
		if Rect2(_to_list(c.global_position), c.size).intersects(r, true):
			out.append(c)
	return out


func _to_list(global_pos: Vector2) -> Vector2:
	return _list.get_global_transform().affine_inverse() * global_pos


## The rubber band, drawn top-level in window coordinates over the dock.
class _BoxOverlay extends Control:
	var _rect := Rect2()

	func _init() -> void:
		top_level = true
		z_index = 5
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		visible = false

	func show_rect(r: Rect2) -> void:
		_rect = r
		global_position = Vector2.ZERO
		if is_inside_tree():
			size = get_viewport_rect().size
		visible = true
		queue_redraw()

	func hide_rect() -> void:
		visible = false

	func rect() -> Rect2:
		return _rect

	func _draw() -> void:
		draw_rect(_rect, ThemeProvider.COLOR_SELECT_BOX)
		draw_rect(_rect, ThemeProvider.COLOR_SELECT_BOX_BORDER, false, 1.0)


# --- Keyboard navigation ------------------------------------------------------------------------
## The item the last arrow key landed on -- where the next one starts (a shift-range keeps its anchor
## at `_range_anchor` while this moves).
var _nav_cursor: Dictionary = {}


## Arrow keys over the panel (editor_shell calls this before its shortcut dispatch, like F2): Up / Down
## move to the nearest item above / below (rows, and tiles by column -- geometry, so it crosses from a
## grid to the next layer row), Left / Right to the previous / next item in on-screen order (a grid
## row-major). A plain arrow selects the item as a click would; Shift extends a range from the anchor.
## Returns false -- the key goes on to the canvas nudge -- unless the mouse is over the panel.
func try_navigate(k: InputEventKey) -> bool:
	if not _mouse_over or _doc == null or k.ctrl_pressed or k.alt_pressed or k.meta_pressed:
		return false
	var dir := Vector2i.ZERO
	match k.keycode:
		KEY_UP:
			dir = Vector2i(0, -1)
		KEY_DOWN:
			dir = Vector2i(0, 1)
		KEY_LEFT:
			dir = Vector2i(-1, 0)
		KEY_RIGHT:
			dir = Vector2i(1, 0)
	if dir == Vector2i.ZERO:
		return false
	var items := _nav_items()
	if items.is_empty():
		return false
	var cur := _nav_find(items, _nav_cursor)
	if cur == null:
		cur = _nav_find(items, _range_anchor)
	if cur == null:
		for it in items:
			if (it as PanelRow).is_row_active():
				cur = it
				break
	var target: Control = null
	if cur == null:
		target = items[0]
	elif dir.y == 0:
		var i := items.find(cur) + dir.x
		target = items[i] if i >= 0 and i < items.size() else null
	else:
		target = _nav_vertical(cur, items, dir.y)
	if target == null:
		return true  # at an edge: consumed, nothing moves
	var id := _row_identity(target)
	if k.shift_pressed:
		if _range_anchor.is_empty() and cur != null:
			_range_anchor = _row_identity(cur)
		_range_select(id)
	else:
		_select_single(id)
	_nav_cursor = id
	_scroll_row_into_view(target)
	return true


## Every selectable item on screen (layer rows, shape and Line rows/tiles), in on-screen order.
func _nav_items() -> Array[Control]:
	var out: Array[Control] = []
	for child in _items():
		if (child is _Row or child is ShapeItem or child is LineItem) and (child as Control).is_visible_in_tree():
			out.append(child)
	return out


func _nav_find(items: Array[Control], identity: Dictionary) -> Control:
	if identity.is_empty():
		return null
	for it in items:
		if _identity_matches(_row_identity(it), identity):
			return it
	return null


## The nearest item above (`dy` -1) or below (+1) `cur`, by global centres -- straight lines first
## (sideways distance weighs double), so a tile goes to the one in its column and the last grid row
## to the next layer row.
func _nav_vertical(cur: Control, items: Array[Control], dy: int) -> Control:
	var c := cur.get_global_rect().get_center()
	var best: Control = null
	var best_score := INF
	for it in items:
		if it == cur:
			continue
		var p := it.get_global_rect().get_center()
		var along := (p.y - c.y) * float(dy)
		if along <= 1.0:
			continue
		var score := along + absf(p.x - c.x) * 2.0
		if score < best_score:
			best = it
			best_score = score
	return best


# --- Canvas hover -> item -----------------------------------------------------------------------
## What the canvas cursor is over (editor_shell._on_canvas_hover_changed): `{"kind": "shape" | "line"
## | "", "id"}` -- a shape by its unit's seed (compound primary).
var _canvas_hover: Dictionary = {"kind": "", "id": -1}


## Lights the row or tile of what the canvas cursor is over and unlights the previous one -- no
## refresh, no scroll (it would jump the dock while the user mouses over the canvas). Kept across
## refreshes: a re-filled row takes its lit state from here (`_make_shape_item` / `_make_line_item`).
func set_canvas_hover(kind: String, id: int) -> void:
	if kind == _canvas_hover["kind"] and id == int(_canvas_hover["id"]):
		return
	var prev := _canvas_hover_item()
	if prev != null:
		prev.set_external_hover(false)
	_canvas_hover = {"kind": kind, "id": id}
	var item := _canvas_hover_item()
	if item != null:
		item.set_external_hover(true)


func _canvas_hover_item() -> PanelRow:
	match String(_canvas_hover["kind"]):
		"shape":
			return _shape_item_for(int(_canvas_hover["id"]))
		"line":
			return _line_item_for(int(_canvas_hover["id"]))
	return null


## The live row or tile for Line `line_id`, or null when it isn't built.
func _line_item_for(line_id: int) -> LineItem:
	for child in _items():
		if child is LineItem and (child as LineItem).line_id == line_id:
			return child
	return null


# --- Hover card (ShapeHoverCard) ----------------------------------------------------------------
## An item was entered: (re)starts the dwell for it, hiding any card shown for another one.
func _card_arm(item: Control) -> void:
	_card.hide_card()
	_card_item = weakref(item)
	if _card_timer.is_inside_tree():
		_card_timer.start(CARD_DWELL_SEC)


## An item was left: the card (or the dwell) for it goes.
func _card_disarm(item: Control) -> void:
	var cur := _card_current()
	if cur == null or cur == item:
		_card_hide()


## Hides the card and cancels any dwell -- a press, a drag, a scroll, a refresh.
func _card_hide() -> void:
	if _card_timer.is_inside_tree():
		_card_timer.stop()
	_card.hide_card()
	_card_item = null


func _card_current() -> Control:
	return _card_item.get_ref() as Control if _card_item != null else null


## The dwell ran out: shows the card if the mouse is still on the item -- on a list row, on its icon
## (re-checked while it stays hovered: scanning names must not pop cards over the canvas).
func _on_card_timer() -> void:
	var item := _card_current()
	if item == null or not item.is_inside_tree() or not (item as PanelRow)._hovered:
		_card_hide()
		return
	if not _card_try_show(item, item.get_local_mouse_position()):
		_card_timer.start(CARD_POLL_SEC)


## Shows `item`'s card if `local_mouse` is on its hot spot (`_card_hot_rect`); false when it is not
## (the caller keeps polling). An item with no picture yet shows nothing, but counts as handled.
func _card_try_show(item: Control, local_mouse: Vector2) -> bool:
	var hot := _card_hot_rect(item)
	if not hot.has_point(local_mouse):
		return false
	var content := _card_content(item)
	if content.is_empty():
		return true
	_card.show_card(Rect2(item.get_global_rect().position + hot.position, hot.size), get_global_rect().position.x,
		content["parts"], content["title"], content["lines"])
	return true


## Where on `item` the card answers: a row's icon, a whole tile.
func _card_hot_rect(item: Control) -> Rect2:
	if item is _ShapeRow:
		return (item as _ShapeRow).icon_rect()
	if item is _LineRow:
		return (item as _LineRow).icon_rect()
	if item is _Row:
		return (item as _Row).icon_rect()
	return Rect2(Vector2.ZERO, item.size)


## `{"parts", "title", "lines"}` for `item`'s card, `{}` when it has no picture yet.
func _card_content(item: Control) -> Dictionary:
	if item is ShapeItem:
		var si := item as ShapeItem
		if not si.look.has_art():
			return {}
		var lines := PackedStringArray([si.look.size_text(), _layer_path(si.layer_id)])
		var badges := si._badge_tooltip()
		if not badges.is_empty():
			lines.append(badges)
		var parts: Array[Dictionary] = [_look_part(si.look)]
		return {"parts": parts, "title": si._name, "lines": lines}
	if item is LineItem:
		var li := item as LineItem
		if not li.look.has_art():
			return {}
		var parts: Array[Dictionary] = [_look_part(li.look)]
		return {"parts": parts, "title": li._name, "lines": PackedStringArray(["Line  ·  " + li.look.size_text(), _layer_path(li.layer_id)])}
	if item is _Row:
		var row := item as _Row
		var parts := row.icon_parts()
		var box := ThumbnailPainter.union_bbox(parts)
		if not box.has_area():
			return {}
		var shapes := 0
		var lines_n := 0
		for key: String in _icon_keys.get(row.layer_id, []):
			if key.begins_with("S:"):
				shapes += 1
			else:
				lines_n += 1
		var count := "%d shape%s" % [shapes, "" if shapes == 1 else "s"]
		if lines_n > 0:
			count += ", %d line%s" % [lines_n, "" if lines_n == 1 else "s"]
		return {"parts": parts, "title": _layer_path(row.layer_id),
			"lines": PackedStringArray([count, "%s×%s cells" % [TileLook._cells(box.size.x), TileLook._cells(box.size.y)]])}
	return {}


static func _look_part(look: TileLook) -> Dictionary:
	return {"art": look.art, "bbox": look.bbox, "lum": look.lum, "area": 1.0}


## "Layer" or "Parent / Sub-layer" -- where a unit lives.
func _layer_path(layer_id: int) -> String:
	var l: LayerData = _doc.layers.get_layer(layer_id) if _doc != null else null
	if l == null:
		return ""
	var parent: LayerData = _doc.layers.get_layer(l.parent_id) if l.parent_id != -1 else null
	return l.name if parent == null else "%s / %s" % [parent.name, l.name]


# --- Row reuse (reconcile) ----------------------------------------------------------------------
## Every row, tile and TileFlow the last refresh() built, keyed by what it shows -- "L:<layer>" layer
## row, "S:<seed>" shape row, "T:<seed>" shape tile, "N:<line>" Line row, "M:<line>" Line tile,
## "F:<layer>" a layer's TileFlow. A refresh REUSES the node under the same key (re-filled, moved into place) instead of
## freeing and rebuilding every row: cheaper per edit, no flicker, and a row's own transient state (a
## hover, a warning flash, a rename in progress) survives. Signals are wired ONCE, when a node is
## created, reading the node's CURRENT ids when they fire -- so a reused node that moved layers still
## routes to the right shape. Only nodes no longer shown are freed, right away, so `_list` never holds
## a stale row. See .claude/docs/LAYERS_PANEL.md "Grid view".
var _nodes: Dictionary[String, Control] = {}
var _pass_nodes: Dictionary[String, Control] = {}  # this pass's `_nodes`, swapped in by _commit_pass
var _pass_list: Array[Control] = []  # this pass's `_list` children, in order


## The node `key` showed last pass, or a new one from `factory` (which also wires it). Each key is
## taken at most once per pass -- a second take gets a fresh node under a distinct key.
func _take(key: String, factory: Callable) -> Control:
	var k := key
	var n: Control = null
	if _pass_nodes.has(k):
		var i := 2
		while _pass_nodes.has("%s#%d" % [key, i]):
			i += 1
		k = "%s#%d" % [key, i]
	elif _nodes.has(k) and is_instance_valid(_nodes[k]):
		n = _nodes[k]
	if n == null:
		n = factory.call()
	_pass_nodes[k] = n
	return n


## Makes `parent`'s children exactly `wanted`, in order: reparents a node that moved (a tile whose
## shape changed layer), moves the rest into place. Nodes not wanted anywhere are freed by
## `_commit_pass`, not here.
func _sync_children(parent: Node, wanted: Array[Control]) -> void:
	for i in wanted.size():
		var n := wanted[i]
		if n.get_parent() != parent:
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			parent.add_child(n)
		if n.get_index() != i:
			parent.move_child(n, i)


## Ends a refresh pass: `_list` gets this pass's rows, and every node not shown any more is detached
## and freed at once.
func _commit_pass() -> void:
	_sync_children(_list, _pass_list)
	var kept: Dictionary[Control, bool] = {}
	for k in _pass_nodes:
		kept[_pass_nodes[k]] = true
	for k in _nodes:
		var n := _nodes[k]
		if is_instance_valid(n) and not kept.has(n):
			if n.get_parent() != null:
				n.get_parent().remove_child(n)
			n.queue_free()
	_nodes = _pass_nodes
	_pass_nodes = {}
	_pass_list = []


func _new_tile_flow() -> Control:
	return TileFlow.new()


## Detaches and frees every row -- the next refresh() builds all of them fresh.
func _drop_all_rows() -> void:
	for key: String in _nodes:
		var c: Control = _nodes[key]
		if is_instance_valid(c):
			if c.get_parent() != null:
				c.get_parent().remove_child(c)
			c.queue_free()
	_nodes = {}


## True if any of `shapes` (a layer's/sub-layer's own layer_shapes entries) is currently selected.
func _shapes_have_selection(layer_id: int, shapes: Array) -> bool:
	for shape in shapes:
		if _shape_selected(layer_id, shape):
			return true
	return false


## True if `shape` (a plain layer_shapes entry) is part of this panel's own multi-select, or the canvas
## selection lights it (`ShapeHighlight`: a face of it selected, or a vertex/edge picked on its own --
## never one that only belongs to a neighbour selected whole, .claude/docs/LAYERS_PANEL.md "Row highlight").
func _shape_selected(layer_id: int, shape: Dictionary) -> bool:
	return _selected_shape_keys.has(_shape_key(layer_id, int(shape["seed_id"]))) or _highlight.lights(shape)


## Layer `layer_id`'s row for this pass -- reused (see `_take`) and re-filled.
func _make_row(layer_id: int, l: LayerData, is_active: bool, has_shapes: bool, expanded: bool) -> _Row:
	var row := _take("L:%d" % layer_id, _new_layer_row) as _Row
	row.setup(layer_id, l.name, l.visible, l.locked, is_active, l.color_tag, has_shapes, expanded,
		l.component_master, l.instance_of != -1, l.instance_unlocked, l.side, l.side_v, l.side_r)
	# A layer that HAS a Layer Border says so on its own row, collapsed or not (the border's shape rows are
	# hidden while it is) -- see .claude/docs/LAYER_BORDERS.md "UI".
	row.set_layer_border(l.border.summary() if LayerBorder.has_border(_doc, layer_id) else "")
	row.set_stack_z(_doc.layers.stack_z(layer_id), _doc.layers.count())  # 0 for a top-level layer: shows none
	row.set_preview_alpha(_layer_preview_alpha.get(layer_id, 1.0))
	row.queue_redraw()
	return row


## A new layer row, wired once -- every handler reads the row's CURRENT `layer_id` (see `_nodes`).
func _new_layer_row() -> Control:
	var row := _Row.new()
	row.selected.connect(func() -> void:
		_card_hide()
		_on_layer_row_selected(row.layer_id))
	row.multi_toggle_requested.connect(func() -> void: _on_layer_row_multi_toggle(row.layer_id))
	row.range_select_requested.connect(func() -> void: _range_select({"kind": "layer", "layer_id": row.layer_id}))
	row.toggled_visible.connect(func(on: bool) -> void: _on_layer_eye_toggled(row.layer_id, on))
	row.solo_requested.connect(func() -> void: _on_layer_eye_solo(row.layer_id))
	row.toggled_lock.connect(func(on: bool) -> void: lock_set.emit(row.layer_id, on))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(row.layer_id, t))
	row.reorder_drop.connect(_on_row_drop)
	row.shape_layer_drop_requested.connect(func(seed_id: int) -> void: _on_shape_dropped_on_layer(seed_id, row.layer_id))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_context(row, screen_pos))
	row.preview_alpha_requested.connect(func(at: Vector2) -> void: layer_preview_alpha_requested.emit(_layer_batch(row.layer_id), at))
	row.border_badge_pressed.connect(func() -> void: layer_border_settings_requested.emit(row.layer_id))
	row.chevron_toggled.connect(func() -> void: _toggle_expanded(row.layer_id))
	row.hover_entered.connect(func() -> void:
		layer_hover_requested.emit(row.layer_id)
		_card_arm(row))
	row.hover_exited.connect(func() -> void:
		shape_hover_cleared.emit()
		_card_disarm(row))
	return row


## Briefly outlines shape `seed_id`'s own row in warning red + tooltip -- used when editor_shell
## rejects a side-tag/use-parent-name change because it would collide with a sibling's composed
## name (see PanelRow.flash_warning). No-op if the row isn't currently built (e.g. its layer is
## collapsed) -- the rejection is still fully logged via DebugLog regardless.
func flash_shape_warning(seed_id: int, text: String) -> void:
	var item := _shape_item_for(seed_id)
	if item != null:
		item.flash_warning(text)


## Same as flash_shape_warning, for a layer row -- used when a force_children_names toggle is
## rejected because 2+ of its children already share the same tags.
func flash_layer_warning(layer_id: int, text: String) -> void:
	var row := _layer_row_for(layer_id)
	if row != null:
		row.flash_warning(text)


func _make_shape_row(layer_id: int, item: Dictionary, is_last: bool = true) -> _ShapeRow:
	var row := _take("S:%d" % int(item["seed_id"]), func() -> Control: return _wire_shape_item(_ShapeRow.new())) as _ShapeRow
	_make_shape_item(row, layer_id, item)
	row.set_indent(item["indent"])
	row.set_is_last(is_last)
	_apply_thumb(row, row.look, _shape_hit(row.seed_id, _members_of(item), row))
	return row


func _make_shape_tile(layer_id: int, item: Dictionary) -> ShapeTile:
	var tile := _take("T:%d" % int(item["seed_id"]), func() -> Control: return _wire_shape_item(ShapeTile.new())) as ShapeTile
	_make_shape_item(tile, layer_id, item)
	_apply_thumb(tile, tile.look, _shape_hit(tile.seed_id, _members_of(item), tile))
	return tile


func _make_line_tile(layer_id: int, line_id: int, fallback_name: String) -> LineTile:
	var tile := _take("M:%d" % line_id, func() -> Control: return _wire_line_item(LineTile.new())) as LineTile
	_make_line_item(tile, layer_id, line_id, fallback_name)
	_apply_thumb(tile, tile.look, _line_hit(line_id, tile))
	return tile


## Puts a cache `lookup` result on a tile or row icon: its cached art (stale or not) if it doesn't show
## it already, and the pending mark while a rebuild is queued.
func _apply_thumb(item: Control, look: TileLook, hit: Dictionary) -> void:
	var thumb: Dictionary = hit["thumb"]
	if not thumb.is_empty() and not is_same(look.art, thumb.get("art")):
		look.set_thumb(thumb)
	look.pending = not bool(hit["fresh"])
	item.queue_redraw()


## Fills one shape row or tile from a `_shape_entries` entry -- the ONE place a shape's display state
## is read, whichever layout shows it (the gestures are routed once, by `_wire_shape_item`).
func _make_shape_item(row: ShapeItem, layer_id: int, item: Dictionary) -> void:
	var seed_id: int = item["seed_id"]
	var f := _doc.faces.get_face(seed_id)
	var hidden := f.hidden if f != null else false
	var fallback_name: String = item["fallback_name"]
	var tint_target := f != null and f.tint_target
	var side := f.side if f != null else ""
	var side_v := f.side_v if f != null else ""
	var side_r := f.side_r if f != null else ""
	var uses_parent_name := TopologyOps.shape_uses_parent_name(_doc, f)
	var is_shape_component := f != null and f.component_master
	var is_shape_instance := f != null and f.instance_of != -1
	var shape_instance_unlocked := f != null and f.instance_unlocked
	# The one shape-row naming rule, shared with the selection report (see ElementPaths).
	var display_name := ElementPaths.shape_display_name(_doc, layer_id, f, fallback_name)
	row.setup(layer_id, seed_id, display_name, hidden,
		_shape_selected(layer_id, item), tint_target, side, side_v, side_r, uses_parent_name,
		is_shape_component, is_shape_instance, shape_instance_unlocked)
	# The shape's own Border has no row or tile: its art is in the picture, this is its badge.
	var border_id: int = item.get("border_id", -1)
	var border_face := _doc.faces.get_face(border_id) if border_id != -1 else null
	row.set_border(border_face != null, border_face != null and border_face.hidden)
	row.is_layer_border = f != null and f.layer_border
	row.set_layer_border_excluded(f != null and LayerBorderContent.is_excluded(_doc, f))
	if row.is_layer_border:
		var border_layer := _doc.layers.get_layer(layer_id)
		if border_layer != null:
			# The shape's OWN ring of the recipe: each ring has its own swatch and width.
			var ring: LayerBorderRecipe.Ring = border_layer.border.rings[clampi(
				LayerBorder.ring_of(_doc, f), 0, border_layer.border.rings.size() - 1)]
			row.set_border_recipe(ring.color, ring.width_px)
	row.set_preview_alpha(_shape_preview_alpha.get(seed_id, 1.0))
	row.set_external_hover(_canvas_hover["kind"] == "shape" and int(_canvas_hover["id"]) == seed_id)
	row.queue_redraw()


## Routes a new shape row's or tile's gestures, once -- every handler reads the item's CURRENT
## `layer_id`/`seed_id` when it fires (see `_nodes`). Returns `row`.
func _wire_shape_item(row: ShapeItem) -> ShapeItem:
	row.border_color_requested.connect(func(at: Vector2) -> void:
		if row.is_layer_border:
			layer_border_color_requested.emit(row.seed_id, at))
	row.border_settings_requested.connect(func() -> void:
		if row.is_layer_border:
			layer_border_settings_requested.emit(row.layer_id))
	row.pressed.connect(func() -> void:
		_card_hide()
		_on_shape_row_selected(row.layer_id, row.seed_id))
	row.drag_started.connect(func() -> void:
		_card_hide()
		_shape_drag_began = true)
	row.range_select_requested.connect(func() -> void: _range_select({"kind": "shape", "layer_id": row.layer_id, "seed_id": row.seed_id}))
	row.alt_select_requested.connect(func() -> void: _on_shape_alt_select(row.layer_id, row.seed_id))
	row.hover_entered.connect(func() -> void:
		shape_hover_requested.emit(row.seed_id)
		_card_arm(row))
	row.hover_exited.connect(func() -> void:
		shape_hover_cleared.emit()
		_card_disarm(row))
	row.toggled_visible.connect(func(on: bool) -> void: _on_shape_eye_toggled(row.layer_id, row.seed_id, on))
	row.solo_requested.connect(func() -> void: _on_leaf_eye_solo("shape", row.layer_id, row.seed_id))
	row.rename_committed.connect(func(t: String) -> void: shape_rename_requested.emit(row.seed_id, t))
	row.reorder_drop.connect(_on_shape_row_drop)
	row.multi_toggle_requested.connect(func() -> void: _on_shape_multi_toggle(row.layer_id, row.seed_id))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_shape_context(row.layer_id, row.seed_id, screen_pos))
	row.preview_alpha_requested.connect(func(at: Vector2) -> void: shape_preview_alpha_requested.emit(_shape_batch(row.layer_id, row.seed_id), at))
	return row


## A sub-layer row's own indent step, and the base indent added to everything nested under it (its
## own shapes) -- same 16px step as every other depth transition.
const _SUBLAYER_INDENT := 16.0
## A grid's left inset past its layer's own depth -- clears the layer row's chevron column.
const _TILE_INDENT := 12.0


func _shape_key(layer_id: int, seed_id: int) -> String:
	return "%d:%d" % [layer_id, seed_id]


## A layer row's eye toggle: while `layer_id` sits in a 2+ multi-select, applies `on` to every
## selected layer at once (one undo step, see editor_shell._on_layer_visibility_batch); otherwise
## behaves exactly as a lone toggle always did.
func _on_layer_eye_toggled(layer_id: int, on: bool) -> void:
	var ids := _layer_batch(layer_id)
	if ids.size() > 1:
		visibility_batch_set.emit(ids, on)
	else:
		visibility_set.emit(layer_id, on)


## The shape-row twin of _on_layer_eye_toggled above.
func _on_shape_eye_toggled(layer_id: int, seed_id: int, on: bool) -> void:
	var ids := _shape_batch(layer_id, seed_id)
	if ids.size() > 1:
		shape_visibility_batch_set.emit(ids, on)
	else:
		shape_visibility_set.emit(seed_id, on)


## The layers an eye gesture on `layer_id`'s row acts on: `layer_id` first, then every other
## selected layer while it sits in a 2+ multi-select -- else just itself.
func _layer_batch(layer_id: int) -> Array[int]:
	var ids: Array[int] = [layer_id]
	if _selected_layer_ids.size() > 1 and _selected_layer_ids.has(layer_id):
		for lid in _selected_layer_ids:
			if int(lid) != layer_id:
				ids.append(int(lid))
	return ids


## The shape twin of _layer_batch. The multi-select is what the dock HIGHLIGHTS
## (_highlighted_shape_keys), so a selection made on the canvas counts too.
func _shape_batch(layer_id: int, seed_id: int) -> Array[int]:
	var ids: Array[int] = [seed_id]
	var lit := _highlighted_shape_keys()
	if lit.size() > 1 and lit.has(_shape_key(layer_id, seed_id)):
		for k in lit:
			var sid := int((lit[k] as Dictionary)["seed_id"])
			if sid != seed_id:
				ids.append(sid)
	return ids


## The Line-row twin of _on_layer_eye_toggled above.
func _on_line_eye_toggled(layer_id: int, line_id: int, on: bool) -> void:
	if _selected_line_keys.size() > 1 and _selected_line_keys.has(_line_key(layer_id, line_id)):
		var ids: Array[int] = []
		for k in _selected_line_keys:
			ids.append(int((_selected_line_keys[k] as Dictionary)["line_id"]))
		line_visibility_batch_set.emit(ids, on)
	else:
		line_visibility_set.emit(line_id, on)


## A layer row's Ctrl+click on its eye: keeps the layer -- and every other selected layer while it sits in
## a 2+ multi-select, the clicked one first -- visible, everything else hidden (visibility_solo_requested).
func _on_layer_eye_solo(layer_id: int) -> void:
	var no_shapes: Array[int] = []
	var no_lines: Array[int] = []
	visibility_solo_requested.emit(_layer_batch(layer_id), no_shapes, no_lines)


## A shape's or Line's (`kind` "shape" / "line") Ctrl+click on its eye: keeps it visible -- and, while it
## sits in a 2+ multi-select, every other highlighted shape AND Line (a canvas selection can light both
## kinds at once) -- everything else hidden. The clicked row comes first in its own kind's list.
func _on_leaf_eye_solo(kind: String, layer_id: int, id: int) -> void:
	var seed_ids: Array[int] = []
	var line_ids: Array[int] = []
	var lit_shapes := _highlighted_shape_keys()
	var lit_lines := _highlighted_line_keys()
	var key := _shape_key(layer_id, id) if kind == "shape" else _line_key(layer_id, id)
	var lit_here := lit_shapes if kind == "shape" else lit_lines
	if kind == "shape":
		seed_ids.append(id)
	else:
		line_ids.append(id)
	if lit_here.has(key) and lit_shapes.size() + lit_lines.size() > 1:
		for k in lit_shapes:
			var seed_id := int((lit_shapes[k] as Dictionary)["seed_id"])
			if not seed_ids.has(seed_id):
				seed_ids.append(seed_id)
		for k in lit_lines:
			var line_id := int((lit_lines[k] as Dictionary)["line_id"])
			if not line_ids.has(line_id):
				line_ids.append(line_id)
	var no_layers: Array[int] = []
	visibility_solo_requested.emit(no_layers, seed_ids, line_ids)


## Every Line row under `layer_id`, right after its shape rows -- so panel order matches the canvas
## draw order (every Line of a layer draws above every face of that layer, .claude/docs/LINES.md).
## No child rows (no Border equivalent for a Line in v1) and no batched borders lookup
## needed, unlike _add_shape_rows.
func _add_line_rows(layer_id: int, entries: Array[Dictionary], indent: float) -> void:
	for entry in entries:
		_pass_list.append(_make_line_row(layer_id, int(entry["line_id"]), indent, entry["fallback_name"]))


func _make_line_row(layer_id: int, line_id: int, indent: float, fallback_name: String) -> _LineRow:
	var row := _take("N:%d" % line_id, func() -> Control: return _wire_line_item(_LineRow.new())) as _LineRow
	_make_line_item(row, layer_id, line_id, fallback_name)
	row.set_indent(indent)
	_apply_thumb(row, row.look, _line_hit(line_id, row))
	return row


## Fills one Line row or tile -- the Line twin of `_make_shape_item`.
func _make_line_item(row: LineItem, layer_id: int, line_id: int, fallback_name: String) -> void:
	var l := _doc.lines.get_line(line_id)
	var display_name := l.name if l != null and not l.name.is_empty() else fallback_name
	var hidden := l.hidden if l != null else false
	# Active when either this panel's OWN multi-select holds it, or the real canvas SelectionModel
	# does (a Line selected by clicking it on the canvas, not through this row) -- the same two-
	# source check _shape_selected does for a shape row.
	var selected := _selected_line_keys.has(_line_key(layer_id, line_id)) or _sel_lines.has(line_id)
	row.setup(layer_id, line_id, display_name, hidden, selected)
	row.set_external_hover(_canvas_hover["kind"] == "line" and int(_canvas_hover["id"]) == line_id)
	row.queue_redraw()


## Routes a new Line row's or tile's gestures, once -- the Line twin of `_wire_shape_item`.
func _wire_line_item(row: LineItem) -> LineItem:
	row.pressed.connect(func() -> void:
		_card_hide()
		_on_line_row_selected(row.layer_id, row.line_id))
	row.hover_entered.connect(func() -> void: _card_arm(row))
	row.hover_exited.connect(func() -> void: _card_disarm(row))
	row.toggled_visible.connect(func(on: bool) -> void: _on_line_eye_toggled(row.layer_id, row.line_id, on))
	row.solo_requested.connect(func() -> void: _on_leaf_eye_solo("line", row.layer_id, row.line_id))
	row.rename_committed.connect(func(t: String) -> void: line_rename_requested.emit(row.line_id, t))
	row.multi_toggle_requested.connect(func() -> void: _on_line_multi_toggle(row.layer_id, row.line_id))
	row.range_select_requested.connect(func() -> void: _range_select({"kind": "line", "layer_id": row.layer_id, "line_id": row.line_id}))
	row.alt_select_requested.connect(func() -> void: _on_line_alt_select(row.layer_id, row.line_id))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_line_context(row.layer_id, row.line_id, screen_pos))
	return row


func _line_key(layer_id: int, line_id: int) -> String:
	return "%d:%d" % [layer_id, line_id]


## Plain click on a Line row: replaces the whole multi-select with just this one Line -- the
## _on_shape_row_selected twin.
func _on_line_row_selected(layer_id: int, line_id: int) -> void:
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_selected_line_keys[_line_key(layer_id, line_id)] = {"layer_id": layer_id, "line_id": line_id}
	line_select_requested.emit(layer_id, line_id)
	_range_anchor = {"kind": "line", "layer_id": layer_id, "line_id": line_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Ctrl-click on a Line row: toggles just this line in/out of the multi-select -- the
## _on_shape_multi_toggle twin. Lines, shapes and layers are all mutually exclusive in this
## multi-select, matching the existing shape/layer rule.
func _on_line_multi_toggle(layer_id: int, line_id: int) -> void:
	var key := _line_key(layer_id, line_id)
	if _selected_line_keys.has(key):
		_selected_line_keys.erase(key)
	else:
		_selected_shape_keys.clear()
		_selected_layer_ids.clear()
		_selected_line_keys[key] = {"layer_id": layer_id, "line_id": line_id}
	_range_anchor = {"kind": "line", "layer_id": layer_id, "line_id": line_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Alt-click on a Line row: selects every sibling Line directly under this row's own layer -- the
## _on_shape_alt_select twin. Also becomes the new shift-range anchor.
func _on_line_alt_select(layer_id: int, line_id: int) -> void:
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	for lid in _doc.lines.ids_in_layer(layer_id):
		_selected_line_keys[_line_key(layer_id, lid)] = {"layer_id": layer_id, "line_id": lid}
	_range_anchor = {"kind": "line", "layer_id": layer_id, "line_id": line_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Right-click on a Line row: collapses the multi-select to it unless it is already part of it, then
## opens Delete / Close Path / Move to Layer -- the _on_shape_context twin, trimmed to this row's
## minimal action set (no Duplicate/Add Border/etc -- a Line has none of those). At 2+ selected Lines
## Delete and Move act on all of them; Close Path (one Line into one face) is single-only.
func _on_line_context(layer_id: int, line_id: int, screen_pos: Vector2) -> void:
	var key := _line_key(layer_id, line_id)
	if not _selected_line_keys.has(key):
		_selected_shape_keys.clear()
		_selected_layer_ids.clear()
		_selected_line_keys.clear()
		_selected_line_keys[key] = {"layer_id": layer_id, "line_id": line_id}
		_emit_panel_selection()
		_persist_state()
		_refresh_local()
	var sources: Dictionary[int, bool] = {}
	for k in _selected_line_keys:
		sources[int((_selected_line_keys[k] as Dictionary)["layer_id"])] = true
	_line_popup.clear()
	_line_popup.add_item("Delete", _LineMenuId.DELETE)
	if _selected_line_keys.size() == 1:
		_line_popup.add_item("Close Path", _LineMenuId.CLOSE_PATH)
		_line_popup.set_item_disabled(_line_popup.get_item_index(_LineMenuId.CLOSE_PATH), not TopologyOps.close_line_candidate(_doc, line_id))
	var disabled: Dictionary[int, bool] = sources if sources.size() == 1 else {}
	LayerMenu.populate(_line_move_menu, _doc, disabled)
	_line_popup.add_submenu_node_item("Move to Layer", _line_move_menu, _LineMenuId.MOVE_TO_LAYER)
	_line_popup.position = Vector2i(screen_pos)
	_line_popup.popup()


## Every Line the open Line menu acts on: the multi-select, which a right-click has just collapsed to
## the clicked row unless that row was part of it. Never "the first key" alone -- that used to send a
## multi-select's Delete/Move to whichever Line the dict listed first, not the one right-clicked.
func _ctx_line_ids() -> Array[int]:
	var ids: Array[int] = []
	for k in _selected_line_keys:
		ids.append(int((_selected_line_keys[k] as Dictionary)["line_id"]))
	return ids


func _on_line_popup_action(id: int) -> void:
	var ids := _ctx_line_ids()
	if ids.is_empty():
		return
	match id:
		_LineMenuId.DELETE:
			if ids.size() == 1:
				line_delete_requested.emit(ids[0])
			else:
				clear_selection()
				lines_delete_requested.emit(ids)
		_LineMenuId.CLOSE_PATH:
			line_close_requested.emit(ids[0])


## A destination was picked from the Line row's own "Move to Layer" submenu (`id` IS the layer id, or
## `LayerMenu.NEW_LAYER`, see LayerMenu.populate) -- the _on_move_menu_action twin. Lines already on
## the target are dropped here, so the shell's batch is never a no-op.
func _on_line_move_menu_action(id: int) -> void:
	var ids := _ctx_line_ids()
	var batch := ids.size() > 1
	var moving: Array[int] = []
	for line_id in ids:
		var l := _doc.lines.get_line(line_id)
		if l != null and l.layer != id:
			moving.append(line_id)
	clear_selection()
	if moving.is_empty():
		return
	if batch:
		lines_move_to_layer_requested.emit(moving, id)
	else:
		line_move_to_layer_requested.emit(moving[0], id)


## Resolves this panel's current multi-select into `panel_selection_changed` -- called after every
## selection mutation so editor_shell can recompute CanvasView's edit focus.
func _emit_panel_selection() -> void:
	var shapes: Array[Dictionary] = []
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		shapes.append({"seed_id": int(d["seed_id"])})
	for lid in _selected_layer_ids:
		shapes.append({"layer_id": int(lid)})
	for k in _selected_line_keys:
		var d: Dictionary = _selected_line_keys[k]
		shapes.append({"line_id": int(d["line_id"])})
	panel_selection_changed.emit(shapes)


## Row identity tuple for range-select math, read straight off the live row Control -- `_items()` is
## already in exact on-screen order (respecting whatever's currently expanded/collapsed; a grid's
## tiles row-major), so no separate flat-order bookkeeping is needed. {} for anything that isn't one
## of the three selectable kinds (a shape or a Line is a row or a tile alike).
func _row_identity(row: Node) -> Dictionary:
	if row is ShapeItem:
		var sr := row as ShapeItem
		return {"kind": "shape", "layer_id": sr.layer_id, "seed_id": sr.seed_id}
	if row is LineItem:
		var lr := row as LineItem
		return {"kind": "line", "layer_id": lr.layer_id, "line_id": lr.line_id}
	if row is _Row:
		return {"kind": "layer", "layer_id": (row as _Row).layer_id}
	return {}


func _identity_matches(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty() or a["kind"] != b["kind"]:
		return false
	match a["kind"]:
		"layer":
			return a["layer_id"] == b["layer_id"]
		"shape":
			return a["layer_id"] == b["layer_id"] and a["seed_id"] == b["seed_id"]
		"line":
			return a["layer_id"] == b["layer_id"] and a["line_id"] == b["line_id"]
	return false


## Single-row select, keyed by the same identity dict _range_select uses -- the no-anchor fallback's
## way of reusing whichever plain-click handler `target`'s kind actually needs, without the caller
## having to know which one that is.
func _select_single(target: Dictionary) -> void:
	match target["kind"]:
		"layer":
			_on_layer_row_selected(int(target["layer_id"]))
		"shape":
			_on_shape_row_selected(int(target["layer_id"]), int(target["seed_id"]))
		"line":
			_on_line_row_selected(int(target["layer_id"]), int(target["line_id"]))


## Shift-click range-select, shared by layer/shape/Line rows (the standard file-manager gesture):
## selects every row currently visible on screen between `_range_anchor` (the last plain/ctrl/alt-
## clicked row) and `target`, inclusive, replacing the whole multi-select -- so the range can span
## mixed row kinds (e.g. a layer row and the shape rows nested under it), each landing in its own
## dict same as `_emit_panel_selection` already tolerates. Falls back to a plain single-row select
## on `target` if there's no anchor yet, or the anchor's own row isn't currently on screen (its
## layer got collapsed since, or it was deleted) -- deliberately NOT updating `_range_anchor` here,
## so repeated shift-clicks keep extending/shrinking the range from the SAME original anchor, same
## as Explorer/VS Code.
func _range_select(target: Dictionary) -> void:
	var rows := _items()
	var anchor_idx := -1
	var target_idx := -1
	for i in rows.size():
		var id := _row_identity(rows[i])
		if _identity_matches(id, _range_anchor):
			anchor_idx = i
		if _identity_matches(id, target):
			target_idx = i
	if anchor_idx == -1 or target_idx == -1:
		_select_single(target)
		return
	var lo: int = min(anchor_idx, target_idx)
	var hi: int = max(anchor_idx, target_idx)
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	for i in range(lo, hi + 1):
		var id := _row_identity(rows[i])
		match id.get("kind", ""):
			"layer":
				_selected_layer_ids[int(id["layer_id"])] = true
			"shape":
				_selected_shape_keys[_shape_key(int(id["layer_id"]), int(id["seed_id"]))] = {"layer_id": id["layer_id"], "seed_id": id["seed_id"]}
			"line":
				_selected_line_keys[_line_key(int(id["layer_id"]), int(id["line_id"]))] = {"layer_id": id["layer_id"], "line_id": id["line_id"]}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Plain click on a layer row: also marks it the active layer (unrelated "new shapes go here"
## concept, unchanged) and replaces this panel's whole multi-select with just a direct marker in
## `_selected_layer_ids` for the row itself. Layers and shapes are mutually exclusive in this
## multi-select -- clears `_selected_shape_keys` outright rather than folding the layer's children
## into it.
func _on_layer_row_selected(layer_id: int) -> void:
	select_requested.emit(layer_id)
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_selected_layer_ids[layer_id] = true
	_range_anchor = {"kind": "layer", "layer_id": layer_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Ctrl-click on a layer row: toggles just this layer (via `_selected_layer_ids`) in/out of
## the multi-select, without touching other layers already selected. Layers and shapes are mutually
## exclusive -- turning a layer ON clears `_selected_shape_keys` outright (any individually-selected
## shapes are dropped), same rule `_on_shape_multi_toggle` enforces in the other direction.
func _on_layer_row_multi_toggle(layer_id: int) -> void:
	if _selected_layer_ids.has(layer_id):
		_selected_layer_ids.erase(layer_id)
	else:
		_selected_shape_keys.clear()
		_selected_line_keys.clear()
		_selected_layer_ids[layer_id] = true
	_range_anchor = {"kind": "layer", "layer_id": layer_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## `refresh()` reuses rows (`_nodes`) but still frees the ones it no longer shows and moves or
## reparents the rest -- calling it synchronously from a row's own PRESS handler (see
## `PanelRow._gui_input`'s "grab-on-press" model) can still detach or free the very Control the
## engine's automatic drag-and-drop needs to stay alive (`Viewport.gui.mouse_focus`) long enough to
## see a subsequent drag-threshold motion and call `_get_drag_data` on it -- gone too early, no drag
## ever starts, silently (this was the rule when every refresh freed every row). A single one-frame
## `call_deferred` isn't long enough either: a real press-and-HOLD-then-move gesture keeps the button
## down for many frames before crossing the drag threshold.
##
## Re-checking via a self-requeuing `call_deferred` (tried first, reverted) is NOT safe here: Godot's
## `MessageQueue.flush()` drains messages a deferred call itself enqueues within that SAME flush pass,
## not the next real frame -- so a self-requeuing `call_deferred` spins synchronously for as long as
## the button stays down, hanging/crashing the app instead of waiting a frame. `await
## get_tree().process_frame` genuinely suspends until the next real process frame, so this coroutine
## polls at most once per actual frame and can't runaway. Fire-and-forget: GDScript runs a coroutine
## started without `await` in the background, so callers keep calling this like a plain function.
func _deferred_refresh() -> void:
	_refresh_once_mouse_released()


func _refresh_once_mouse_released() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_refresh_local()


## Plain press on a shape row: replaces the whole multi-select with just this one shape -- except
## when the row already sits in a 2+ multi-select, where the press may be the start of a drag of the
## WHOLE selection (Move-to-layer by drop), so the collapse waits for the release instead.
func _on_shape_row_selected(layer_id: int, seed_id: int) -> void:
	if _adopt_highlighted_shapes(_shape_key(layer_id, seed_id)):
		_collapse_shape_select_on_release(layer_id, seed_id)
		return
	_select_single_shape(layer_id, seed_id)


## Waits for the left button to come up, then collapses to just this row -- unless a drag began in
## the meantime (`_shape_drag_began`, set by the row's `drag_started`), in which case the
## multi-select is left intact for the drop. Fire-and-forget coroutine, same idiom as
## _refresh_once_mouse_released; with the button already up (a synthetic click) it never awaits.
func _collapse_shape_select_on_release(layer_id: int, seed_id: int) -> void:
	_shape_drag_began = false
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	if _shape_drag_began:
		return
	_select_single_shape(layer_id, seed_id)


## Every shape row drawn selected -- this panel's own dict PLUS rows highlighted only because the
## canvas selection owns them (`_shape_selected`), which never land in `_selected_shape_keys` -- as
## a "layer:seed" -> {"layer_id","seed_id"} dict. A panel key naming a Border (the toolbar's Shape ->
## Vertex hand-off picks the Border that was clicked, so the edit focus lands on it) stands for its
## SHAPE's row: a Border has no row of its own, and must never count as a second selected shape beside
## the row it lights.
func _highlighted_shape_keys() -> Dictionary:
	var lit: Dictionary = {}
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		var layer_id := int(d["layer_id"])
		var seed_id := int(d["seed_id"])
		if _doc != null:
			seed_id = TopologyOps.panel_row_seed(_doc, seed_id)
		lit[_shape_key(layer_id, seed_id)] = {"layer_id": layer_id, "seed_id": seed_id}
	for child in _items():
		var row := child as ShapeItem
		if row == null or not row.is_row_active():
			continue
		lit[_shape_key(row.layer_id, row.seed_id)] = {"layer_id": row.layer_id, "seed_id": row.seed_id}
	return lit


## The Line twin of `_highlighted_shape_keys`: every Line row drawn selected -- this panel's own dict
## plus rows lit only by the canvas selection -- as a "layer:line" -> {"layer_id","line_id"} dict.
func _highlighted_line_keys() -> Dictionary:
	var lit: Dictionary = _selected_line_keys.duplicate()
	for child in _items():
		var row := child as LineItem
		if row == null or not row.is_row_active():
			continue
		lit[_line_key(row.layer_id, row.line_id)] = {"layer_id": row.layer_id, "line_id": row.line_id}
	return lit


## True when `key` is one of 2+ highlighted shape rows, first folding every highlighted row into
## `_selected_shape_keys` -- so a multi-select made on the canvas (which the dock only mirrors as
## row highlights) is acted on as the multi-select it looks like, instead of collapsing to `key`.
func _adopt_highlighted_shapes(key: String) -> bool:
	var lit := _highlighted_shape_keys()
	if lit.size() < 2 or not lit.has(key):
		return false
	_selected_layer_ids.clear()
	_selected_shape_keys = lit
	return true


## A shape row was dropped on a layer/sub-layer row. A row dragged out of a 2+ multi-select takes
## the whole selection with it (through the Move-to-Layer menu's own path), any other drag moves
## just itself.
func _on_shape_dropped_on_layer(seed_id: int, target_layer_id: int) -> void:
	var in_selection := false
	for k in _selected_shape_keys:
		if int((_selected_shape_keys[k] as Dictionary)["seed_id"]) == seed_id:
			in_selection = true
			break
	if in_selection and _selected_shape_keys.size() > 1:
		_on_move_menu_action(target_layer_id)
	else:
		shape_move_to_layer_requested.emit(seed_id, target_layer_id)


func _select_single_shape(layer_id: int, seed_id: int) -> void:
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_selected_shape_keys[_shape_key(layer_id, seed_id)] = {"layer_id": layer_id, "seed_id": seed_id}
	shape_select_requested.emit(layer_id, seed_id)
	_range_anchor = {"kind": "shape", "layer_id": layer_id, "seed_id": seed_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Ctrl-click on a shape row: toggles just this shape in/out of the multi-select. Layers and
## shapes are mutually exclusive -- selecting a shape clears `_selected_layer_ids` outright (any
## selected layer is dropped), same rule `_on_layer_row_multi_toggle` enforces in the other
## direction.
func _on_shape_multi_toggle(layer_id: int, seed_id: int) -> void:
	var key := _shape_key(layer_id, seed_id)
	if _selected_shape_keys.has(key):
		_selected_shape_keys.erase(key)
	else:
		_selected_layer_ids.clear()
		_selected_line_keys.clear()
		_selected_shape_keys[key] = {"layer_id": layer_id, "seed_id": seed_id}
	_range_anchor = {"kind": "shape", "layer_id": layer_id, "seed_id": seed_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Alt-click on a shape row: selects every sibling shape directly under this row's own layer/
## sub-layer (`TopologyOps.layer_shapes` -- direct shapes only, so a shape's Border is never
## pulled in, matching what "same level as the clicked target" means for a plain shape). Layers and
## shapes stay mutually exclusive, same as a plain click; also becomes the new shift-range anchor.
func _on_shape_alt_select(layer_id: int, seed_id: int) -> void:
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_selected_shape_keys.clear()
	for shape in TopologyOps.layer_shapes(_doc, layer_id):
		var sid: int = shape["seed_id"]
		_selected_shape_keys[_shape_key(layer_id, sid)] = {"layer_id": layer_id, "seed_id": sid}
	_range_anchor = {"kind": "shape", "layer_id": layer_id, "seed_id": seed_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Right-click on a shape row: if it isn't already part of the multi-select, right-clicking it
## replaces the multi-select with just this row (mirrors common "right-click selects first" UX).
## At 2+ rows the menu holds only what applies to every selected shape (see the multi-select block
## at the end and _multi_shape_targets).
## A lone selected row offers "Duplicate"/"Delete" (TopologyOps.shape_component's own-row-only unit --
## see editor_shell._on_layer_shape_duplicate/_on_layer_shape_delete), the "Select ..." family,
## the shape's Border items (`_add_border_items`: "Add Border", or "Remove Border"/"Reset Border
## Shape"/"Hide Border" once it has one -- a Border has no row of its own), and either "Mark as
## Tint Target" (flat fill only) or "Remove Tint Target" (already marked) -- see FaceStore.
## set_tint_target / .claude/docs/CREATURE_COLOR_VARIANTS.md; "Copy Painting"/"Paste Painting"
## (the latter disabled until has_painting_clipboard is true); "Group" is offered instead once the
## (possibly just-replaced) multi-select is ≥2 rows, all on this same layer.
func _on_shape_context(layer_id: int, seed_id: int, screen_pos: Vector2) -> void:
	_shape_ctx_pos = screen_pos
	var key := _shape_key(layer_id, seed_id)
	# A multi-select made on the canvas is only mirrored here as row highlights, so adopt it
	# rather than collapsing to this row -- the highlight is what the user sees and acts on.
	if not _selected_shape_keys.has(key) and not _adopt_highlighted_shapes(key):
		_selected_shape_keys.clear()
		_selected_layer_ids.clear()
		_selected_line_keys.clear()
		_selected_shape_keys[key] = {"layer_id": layer_id, "seed_id": seed_id}
		_emit_panel_selection()
		_persist_state()
		_refresh_local()
	if _selected_shape_keys.size() == 1:
		_shape_popup_mode = _ShapePopupMode.SINGLE
		_shape_popup.clear()
		_shape_popup.add_item("Duplicate", _ShapeMenuId.DUPLICATE)
		_shape_popup.add_item("Delete", _ShapeMenuId.DELETE)
		_add_move_to_layer_submenu()
		_shape_popup.add_separator()
		_shape_popup.add_item("Select Vertices", _ShapeMenuId.SELECT_VERTICES)
		_shape_popup.add_item("Select Edges", _ShapeMenuId.SELECT_EDGES)
		_shape_popup.add_item("Select Faces", _ShapeMenuId.SELECT_FACES)
		_shape_popup.add_item("Select Shape", _ShapeMenuId.SELECT_SHAPE)
		_shape_popup.add_separator()
		var seed_face := _doc.faces.get_face(seed_id)
		if seed_face != null and seed_face.layer_border:
			# A Layer Border shape (.claude/docs/LAYER_BORDERS.md): its recipe actions take the place
			# of Add Border/Open Path -- it is regenerated wholesale, so a per-shape Border
			# hung on it would just be wiped by the next Update. The ring's colour and width are the
			# swatch and number on the list row itself (the number opens the settings) -- only a grid
			# tile, which has neither, gets the colour here.
			_shape_popup.add_item("Layer Border…", _ShapeMenuId.LAYER_BORDER_SETTINGS)
			_shape_popup.add_item("Update Border", _ShapeMenuId.UPDATE_LAYER_BORDER)
			_shape_popup.add_item("Simplify", _ShapeMenuId.SIMPLIFY_LAYER_BORDER)
			if _built_grid:
				_shape_popup.add_item("Border Color…", _ShapeMenuId.LAYER_BORDER_COLOR)
			_shape_popup.add_separator()
			_shape_popup.add_item("Remove Layer Border", _ShapeMenuId.REMOVE_LAYER_BORDER)
		else:
			_add_border_items(seed_id)
			_add_outline_items(seed_id)
			# Open Path (.claude/docs/LINES.md) -- needs exactly one boundary edge of THIS shape
			# currently selected on the canvas (Edge mode); which edge gets dropped is never
			# guessed. Shown always, disabled otherwise, so the action stays discoverable.
			_open_path_edge_id = -1
			if _last_sel_edges.size() == 1 and TopologyOps.open_face_candidate(_doc, seed_id, _last_sel_edges[0]):
				_open_path_edge_id = _last_sel_edges[0]
			_shape_popup.add_item("Open Path", _ShapeMenuId.OPEN_PATH)
			_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.OPEN_PATH), _open_path_edge_id == -1)
		var tint_face := _doc.faces.get_face(seed_id)
		if tint_face != null:
			if tint_face.tint_target:
				_shape_popup.add_item("Remove Tint Target", _ShapeMenuId.UNMARK_TINT_TARGET)
			elif tint_face.gradient == null and tint_face.pattern_recipe == -1:
				_shape_popup.add_item("Mark as Tint Target", _ShapeMenuId.MARK_TINT_TARGET)
			# A shape of the art may be left out of its layer's border (never a border shape itself).
			if not tint_face.layer_border:
				if tint_face.layer_border_excluded:
					_shape_popup.add_item("Include in Layer Border", _ShapeMenuId.INCLUDE_IN_LAYER_BORDER)
				else:
					_shape_popup.add_item("Exclude from Layer Border", _ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER)
		_shape_popup.add_separator()
		_shape_popup.add_item("Copy Painting", _ShapeMenuId.COPY_PAINTING)
		_shape_popup.add_item("Paste Painting", _ShapeMenuId.PASTE_PAINTING)
		_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.PASTE_PAINTING), not has_painting_clipboard)
		_shape_popup.add_separator()
		var shape_side_h := tint_face.side if tint_face != null else ""
		var shape_side_v := tint_face.side_v if tint_face != null else ""
		var shape_side_r := tint_face.side_r if tint_face != null else ""
		_shape_popup.add_radio_check_item("Left", _ShapeMenuId.SIDE_H_LEFT)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_H_LEFT), shape_side_h == "left")
		_shape_popup.add_radio_check_item("Center", _ShapeMenuId.SIDE_H_CENTER)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_H_CENTER), shape_side_h == "center")
		_shape_popup.add_radio_check_item("Right", _ShapeMenuId.SIDE_H_RIGHT)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_H_RIGHT), shape_side_h == "right")
		_shape_popup.add_separator()
		_shape_popup.add_radio_check_item("Top", _ShapeMenuId.SIDE_V_TOP)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_V_TOP), shape_side_v == "top")
		_shape_popup.add_radio_check_item("Center", _ShapeMenuId.SIDE_V_CENTER)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_V_CENTER), shape_side_v == "center")
		_shape_popup.add_radio_check_item("Bottom", _ShapeMenuId.SIDE_V_BOTTOM)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_V_BOTTOM), shape_side_v == "bottom")
		_shape_popup.add_separator()
		_shape_popup.add_radio_check_item("Inner", _ShapeMenuId.SIDE_R_INNER)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_R_INNER), shape_side_r == "inner")
		_shape_popup.add_radio_check_item("Outer", _ShapeMenuId.SIDE_R_OUTER)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.SIDE_R_OUTER), shape_side_r == "outer")
		_shape_popup.add_separator()
		var owning_layer := _doc.layers.get_layer(layer_id)
		var forced := owning_layer != null and owning_layer.force_children_names
		_shape_popup.add_check_item("Use Parent Name", _ShapeMenuId.USE_PARENT_NAME)
		_shape_popup.set_item_checked(_shape_popup.get_item_index(_ShapeMenuId.USE_PARENT_NAME),
			forced or (tint_face != null and tint_face.use_parent_name))
		_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.USE_PARENT_NAME), forced)
		if tint_face != null and tint_face.instance_of != -1:
			_shape_popup.add_separator()
			_shape_popup.add_item("Swap Horizontally", _ShapeMenuId.SHAPE_SWAP_HORIZONTAL)
			if tint_face.instance_unlocked:
				_shape_popup.add_item("Lock Colors", _ShapeMenuId.SHAPE_LOCK_COLORS)
			else:
				_shape_popup.add_item("Allow Color Overrides", _ShapeMenuId.SHAPE_ALLOW_OVERRIDES)
			_shape_popup.add_item("Detach from Component", _ShapeMenuId.DETACH_SHAPE_INSTANCE)
		elif tint_face != null and tint_face.component_master:
			_shape_popup.add_separator()
			_shape_popup.add_item("Add Instance", _ShapeMenuId.ADD_SHAPE_INSTANCE)
			_shape_popup.add_item("Remove Component", _ShapeMenuId.REMOVE_SHAPE_COMPONENT)
			_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.REMOVE_SHAPE_COMPONENT),
				not ShapeComponentOps.find_shape_instances(_doc, seed_id).is_empty())
		elif ShapeComponentOps.can_become_shape_component(_doc, seed_id):
			_shape_popup.add_separator()
			_shape_popup.add_item("Make Component", _ShapeMenuId.MAKE_SHAPE_COMPONENT)
		_shape_popup.position = Vector2i(screen_pos)
		_shape_popup.popup()
		return
	# "Group" needs one common source layer (TopologyOps.create_group refuses a mixed set), but
	# "Move to Layer" does not -- every selected shape lands on the same target regardless of where
	# it came from. So a cross-layer multi-select still gets a menu, just without Group.
	var same_layer := true
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		if int(d["layer_id"]) != layer_id:
			same_layer = false
			break
	_shape_popup_mode = _ShapePopupMode.MULTI
	_shape_popup.clear()
	if same_layer:
		_shape_popup.add_item("Group", _MultiMenuId.GROUP)
	_shape_popup.add_item("Duplicate", _ShapeMenuId.DUPLICATE)
	_shape_popup.add_item("Delete", _ShapeMenuId.DELETE)
	_add_move_to_layer_submenu()
	_shape_popup.add_separator()
	_shape_popup.add_item("Select Vertices", _ShapeMenuId.SELECT_VERTICES)
	_shape_popup.add_item("Select Edges", _ShapeMenuId.SELECT_EDGES)
	_shape_popup.add_item("Select Faces", _ShapeMenuId.SELECT_FACES)
	_shape_popup.add_item("Select Shape", _ShapeMenuId.SELECT_SHAPE)
	# Offered while at least one selected shape qualifies; the action touches only those.
	var extras := false
	for menu_id: int in [_ShapeMenuId.ADD_OUTLINE, _ShapeMenuId.REMOVE_OUTLINE, _ShapeMenuId.ADD_BORDER,
			_ShapeMenuId.MARK_TINT_TARGET, _ShapeMenuId.UNMARK_TINT_TARGET,
			_ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER, _ShapeMenuId.INCLUDE_IN_LAYER_BORDER]:
		if _multi_shape_targets(menu_id).is_empty():
			continue
		if not extras:
			_shape_popup.add_separator()
			extras = true
		_shape_popup.add_item(_MULTI_SHAPE_LABELS[menu_id], menu_id)
	_shape_popup.add_separator()
	_shape_popup.add_item("Paste Painting", _ShapeMenuId.PASTE_PAINTING)
	_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.PASTE_PAINTING), not has_painting_clipboard)
	_shape_popup.position = Vector2i(screen_pos)
	_shape_popup.popup()


## An ordinary shape's Border items, appended to the already-cleared `_shape_popup`: "Add Border" while it
## has none; once it has one "Remove Border", "Reset Border Shape" (greyed until a hand edit) and "Hide
## Border" / "Show Border". A Border has no row or tile of its own, so its actions live on its shape's
## (.claude/docs/BORDER_SHAPES.md). A Shape Component instance's Border is minted/pruned from its master's
## on every resync tick (ShapeComponentOps._sync_border), so it gets neither Add, Remove nor Reset -- any
## of them would be silently undone a tick later, which reads as a bug (same reasoning that keeps an
## instance's vertex handles unshown, see .claude/docs/COMPONENTS.md); its hidden flag is never re-synced,
## so Hide / Show stays. That item is greyed while the shape itself is hidden: hiding the shape already
## hid its Border, and a visible Border behind a hidden shape is not a state to offer.
func _add_border_items(seed_id: int) -> void:
	var one: Array[int] = [seed_id]  # legality is TopologyOps.border_*_targets, shared with the Outline section
	var border_id := TopologyOps.find_border(_doc, seed_id)
	if border_id == -1:
		if not TopologyOps.border_add_targets(_doc, one).is_empty():
			_shape_popup.add_item("Add Border", _ShapeMenuId.ADD_BORDER)
		return
	if not TopologyOps.border_remove_targets(_doc, one).is_empty():
		_shape_popup.add_item("Remove Border", _ShapeMenuId.REMOVE_BORDER)
		_shape_popup.add_item("Reset Border Shape", _ShapeMenuId.RESET_BORDER)
		_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.RESET_BORDER), TopologyOps.border_reset_targets(_doc, one).is_empty())
	var border_hidden := _doc.faces.get_face(border_id).hidden
	_shape_popup.add_item("Show Border" if border_hidden else "Hide Border", _ShapeMenuId.TOGGLE_BORDER_HIDDEN)
	_shape_popup.set_item_disabled(_shape_popup.get_item_index(_ShapeMenuId.TOGGLE_BORDER_HIDDEN), TopologyOps.border_hide_targets(_doc, one, not border_hidden).is_empty())


## "Add Outline" while the shape has none, "Remove Outline" once any member of it carries one -- the live face
## stroke with the Outline section's sticky defaults. Legality is `TopologyOps.outline_*_targets`, shared with the
## Outline section; a Shape Component instance (its stroke is synced from its master), a generated Layer Border
## shape and a face on a Component instance layer are never offered either.
func _add_outline_items(seed_id: int) -> void:
	var one: Array[int] = [seed_id]
	if not TopologyOps.outline_add_targets(_doc, one).is_empty():
		_shape_popup.add_item("Add Outline", _ShapeMenuId.ADD_OUTLINE)
	if not TopologyOps.outline_remove_targets(_doc, one).is_empty():
		_shape_popup.add_item("Remove Outline", _ShapeMenuId.REMOVE_OUTLINE)


const _MULTI_SHAPE_LABELS: Dictionary[int, String] = {
	_ShapeMenuId.ADD_OUTLINE: "Add Outline",
	_ShapeMenuId.REMOVE_OUTLINE: "Remove Outline",
	_ShapeMenuId.ADD_BORDER: "Add Border",
	_ShapeMenuId.MARK_TINT_TARGET: "Mark as Tint Target",
	_ShapeMenuId.UNMARK_TINT_TARGET: "Remove Tint Target",
	_ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER: "Exclude from Layer Border",
	_ShapeMenuId.INCLUDE_IN_LAYER_BORDER: "Include in Layer Border",
}


## The multi-selected shapes a multi-select menu action applies to -- the single-row menu's own
## offer rules, per shape. A Border is never a unit of its own (it rides with its shape), so a key naming
## one -- a persisted selection from before Borders lost their rows -- is skipped, not acted on.
func _multi_shape_targets(menu_id: int) -> Array[int]:
	var all: Dictionary[int, bool] = {}
	for k in _selected_shape_keys:
		all[int((_selected_shape_keys[k] as Dictionary)["seed_id"])] = true
	var out: Array[int] = []
	for seed_id in all:
		var f := _doc.faces.get_face(seed_id)
		if f == null or f.border_of != -1:
			continue
		var ok := true
		match menu_id:
			_ShapeMenuId.ADD_OUTLINE:
				ok = not TopologyOps.outline_add_targets(_doc, [seed_id] as Array[int]).is_empty()
			_ShapeMenuId.REMOVE_OUTLINE:
				ok = not TopologyOps.outline_remove_targets(_doc, [seed_id] as Array[int]).is_empty()
			_ShapeMenuId.ADD_BORDER:
				ok = not TopologyOps.border_add_targets(_doc, [seed_id] as Array[int]).is_empty()
			_ShapeMenuId.MARK_TINT_TARGET:
				ok = not f.tint_target and f.gradient == null and f.pattern_recipe == -1
			_ShapeMenuId.UNMARK_TINT_TARGET:
				ok = f.tint_target
			_ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER:
				ok = not f.layer_border and not f.layer_border_excluded
			_ShapeMenuId.INCLUDE_IN_LAYER_BORDER:
				ok = not f.layer_border and f.layer_border_excluded
		if ok:
			out.append(seed_id)
	return out


## Appends the "Move to Layer" submenu item to the already-cleared `_shape_popup`: a leading "New
## Layer", then every layer/sub-layer in this panel's own tree order (LayerMenu.populate). The
## selection's single source layer is grayed out as a no-op; once the selection spans two or more
## layers nothing is, since moving onto any of them consolidates the rest there. The parent item is
## never disabled -- "New Layer" is a destination even in a one-layer document.
##
## Rebuilt on every open: `_shape_popup.clear()` drops the submenu ITEM (the `_move_menu` node stays
## a child of the popup), and both the layer tree and the grayed-out set are selection-dependent.
func _add_move_to_layer_submenu() -> void:
	var sources: Dictionary[int, bool] = {}
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		sources[int(d["layer_id"])] = true
	var disabled: Dictionary[int, bool] = {}
	if sources.size() == 1:
		disabled = sources
	LayerMenu.populate(_move_menu, _doc, disabled)
	_shape_popup.add_submenu_node_item("Move to Layer", _move_menu, _ShapeMenuId.MOVE_TO_LAYER)


## A destination was picked from the "Move to Layer" submenu (`id` IS the layer id, or
## `LayerMenu.NEW_LAYER` -- no shape is on that one, so the whole selection goes and the shell mints
## the layer, see LayerMenu.populate) -- reassigns every shape in this panel's own multi-select onto
## it at once, whether that's one row or many and whether or not they shared a source layer. Shapes
## already on the target are dropped here rather than in the shell, so the batch the shell gets is
## never a no-op (which would otherwise push a dead undo step, see CLAUDE.md "Every persisted
## document mutation is an undo step"). Clears the multi-select afterwards, the same one-shot
## convention every other shape-row action follows -- the keys are "layer:seed" pairs and every one
## of them just went stale.
func _on_move_menu_action(id: int) -> void:
	var seed_ids: Array[int] = []
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		if int(d["layer_id"]) != id:
			seed_ids.append(int(d["seed_id"]))
	clear_selection()
	if not seed_ids.is_empty():
		shapes_move_to_layer_requested.emit(seed_ids, id)


## Replaces this panel's whole multi-select with just one shape row, exactly as a plain click on it
## would -- minus the click's `shape_select_requested` side effects (marking the row's layer active,
## settling the Edit mode). editor_shell calls this when a freshly-created shape should
## come up already selected (see _on_shape_created), which is also what scopes CanvasView's edit
## focus onto it via `panel_selection_changed`. The row may not exist yet in the current row list
## (its layer collapsed, or the refresh for the new shape still pending) -- harmless, the key is
## what `_shape_selected` reads, and it auto-expands the owning layer on the next refresh().
func select_shape(layer_id: int, seed_id: int) -> void:
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_selected_shape_keys[_shape_key(layer_id, seed_id)] = {"layer_id": layer_id, "seed_id": seed_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Programmatic twin of a plain click on a Line row -- select_shape's own Line counterpart.
func select_line(layer_id: int, line_id: int) -> void:
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_selected_line_keys[_line_key(layer_id, line_id)] = {"layer_id": layer_id, "line_id": line_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Clears this panel's multi-select entirely -- used after a one-shot context-menu action fires
## (Duplicate, Group, "Select ...") and by editor_shell when a canvas click lands on empty space.
func clear_selection() -> void:
	_selected_shape_keys.clear()
	_selected_layer_ids.clear()
	_selected_line_keys.clear()
	_range_anchor = {}
	_emit_panel_selection()
	_persist_state()
	_refresh_local()


func _on_shape_popup_action(id: int) -> void:
	match _shape_popup_mode:
		_ShapePopupMode.MULTI:
			if id == _ShapeMenuId.MOVE_TO_LAYER:
				return  # submenu parent item -- the real action arrives on _move_menu.id_pressed
			if id == _MultiMenuId.GROUP:
				var member_ids: Array[int] = []
				var lid := -1
				for k in _selected_shape_keys:
					var d: Dictionary = _selected_shape_keys[k]
					member_ids.append(int(d["seed_id"]))
					lid = int(d["layer_id"])
				clear_selection()
				group_requested.emit(lid, member_ids)
				return
			var ids := _multi_shape_targets(id)
			clear_selection()
			if ids.is_empty():
				return
			match id:
				_ShapeMenuId.DUPLICATE:
					shapes_duplicate_requested.emit(ids)
				_ShapeMenuId.DELETE:
					shapes_delete_requested.emit(ids)
				_ShapeMenuId.SELECT_VERTICES:
					shapes_select_kind_requested.emit(ids, SelectionModel.Kind.VERTEX)
				_ShapeMenuId.SELECT_EDGES:
					shapes_select_kind_requested.emit(ids, SelectionModel.Kind.EDGE)
				_ShapeMenuId.SELECT_FACES:
					shapes_select_kind_requested.emit(ids, SelectionModel.Kind.FACE)
				_ShapeMenuId.SELECT_SHAPE:
					shapes_select_kind_requested.emit(ids, SELECT_ALL)
				_ShapeMenuId.ADD_OUTLINE:
					shapes_outline_requested.emit(ids, true)
				_ShapeMenuId.REMOVE_OUTLINE:
					shapes_outline_requested.emit(ids, false)
				_ShapeMenuId.ADD_BORDER:
					shapes_add_border_requested.emit(ids)
				_ShapeMenuId.MARK_TINT_TARGET:
					shapes_tint_target_requested.emit(ids, true)
				_ShapeMenuId.UNMARK_TINT_TARGET:
					shapes_tint_target_requested.emit(ids, false)
				_ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER:
					shapes_layer_border_excluded_requested.emit(ids, true)
				_ShapeMenuId.INCLUDE_IN_LAYER_BORDER:
					shapes_layer_border_excluded_requested.emit(ids, false)
				_ShapeMenuId.PASTE_PAINTING:
					shapes_paste_painting_requested.emit(ids)
		_ShapePopupMode.SINGLE:
			if id == _ShapeMenuId.MOVE_TO_LAYER:
				return  # submenu parent item -- the real action arrives on _move_menu.id_pressed
			var only_key: String = _selected_shape_keys.keys()[0]
			var d: Dictionary = _selected_shape_keys[only_key]
			var seed_id: int = int(d["seed_id"])
			clear_selection()
			match id:
				_ShapeMenuId.DUPLICATE:
					shape_duplicate_requested.emit(seed_id)
				_ShapeMenuId.DELETE:
					shape_delete_requested.emit(seed_id)
				_ShapeMenuId.SELECT_VERTICES:
					shape_select_kind_requested.emit(seed_id, SelectionModel.Kind.VERTEX)
				_ShapeMenuId.SELECT_EDGES:
					shape_select_kind_requested.emit(seed_id, SelectionModel.Kind.EDGE)
				_ShapeMenuId.SELECT_FACES:
					shape_select_kind_requested.emit(seed_id, SelectionModel.Kind.FACE)
				_ShapeMenuId.SELECT_SHAPE:
					shape_select_kind_requested.emit(seed_id, SELECT_ALL)
				_ShapeMenuId.ADD_OUTLINE:
					shape_outline_requested.emit(seed_id, true)
				_ShapeMenuId.REMOVE_OUTLINE:
					shape_outline_requested.emit(seed_id, false)
				_ShapeMenuId.ADD_BORDER:
					shape_add_border_requested.emit(seed_id)
				_ShapeMenuId.REMOVE_BORDER:
					shape_remove_border_requested.emit(seed_id)
				_ShapeMenuId.RESET_BORDER:
					shape_reset_border_requested.emit(seed_id)
				_ShapeMenuId.TOGGLE_BORDER_HIDDEN:
					var shape_border := _doc.faces.get_face(TopologyOps.find_border(_doc, seed_id))
					if shape_border != null:
						shape_border_hidden_requested.emit(seed_id, not shape_border.hidden)
				_ShapeMenuId.MARK_TINT_TARGET:
					shape_tint_target_requested.emit(seed_id, true)
				_ShapeMenuId.UNMARK_TINT_TARGET:
					shape_tint_target_requested.emit(seed_id, false)
				_ShapeMenuId.OPEN_PATH:
					if _open_path_edge_id != -1:
						shape_open_path_requested.emit(seed_id, _open_path_edge_id)
				_ShapeMenuId.SIDE_H_LEFT:
					shape_side_requested.emit(seed_id, "h", "" if _doc.faces.get_side(seed_id) == "left" else "left")
				_ShapeMenuId.SIDE_H_CENTER:
					shape_side_requested.emit(seed_id, "h", "" if _doc.faces.get_side(seed_id) == "center" else "center")
				_ShapeMenuId.SIDE_H_RIGHT:
					shape_side_requested.emit(seed_id, "h", "" if _doc.faces.get_side(seed_id) == "right" else "right")
				_ShapeMenuId.SIDE_V_TOP:
					shape_side_requested.emit(seed_id, "v", "" if _doc.faces.get_side_v(seed_id) == "top" else "top")
				_ShapeMenuId.SIDE_V_CENTER:
					shape_side_requested.emit(seed_id, "v", "" if _doc.faces.get_side_v(seed_id) == "center" else "center")
				_ShapeMenuId.SIDE_V_BOTTOM:
					shape_side_requested.emit(seed_id, "v", "" if _doc.faces.get_side_v(seed_id) == "bottom" else "bottom")
				_ShapeMenuId.SIDE_R_INNER:
					shape_side_requested.emit(seed_id, "r", "" if _doc.faces.get_side_r(seed_id) == "inner" else "inner")
				_ShapeMenuId.SIDE_R_OUTER:
					shape_side_requested.emit(seed_id, "r", "" if _doc.faces.get_side_r(seed_id) == "outer" else "outer")
				_ShapeMenuId.USE_PARENT_NAME:
					shape_use_parent_name_requested.emit(seed_id, not _doc.faces.get_use_parent_name(seed_id))
				_ShapeMenuId.COPY_PAINTING:
					shape_copy_painting_requested.emit(seed_id)
				_ShapeMenuId.PASTE_PAINTING:
					shape_paste_painting_requested.emit(seed_id)
				_ShapeMenuId.MAKE_SHAPE_COMPONENT:
					shape_component_master_requested.emit(seed_id, true)
				_ShapeMenuId.REMOVE_SHAPE_COMPONENT:
					shape_component_master_requested.emit(seed_id, false)
				_ShapeMenuId.ADD_SHAPE_INSTANCE:
					add_shape_instance_requested.emit(seed_id)
				_ShapeMenuId.SHAPE_SWAP_HORIZONTAL:
					shape_instance_swap_horizontal_requested.emit(seed_id)
				_ShapeMenuId.SHAPE_ALLOW_OVERRIDES:
					shape_instance_unlocked_requested.emit(seed_id, true)
				_ShapeMenuId.SHAPE_LOCK_COLORS:
					shape_instance_unlocked_requested.emit(seed_id, false)
				_ShapeMenuId.DETACH_SHAPE_INSTANCE:
					detach_shape_instance_requested.emit(seed_id)
				_ShapeMenuId.UPDATE_LAYER_BORDER:
					layer_border_update_requested.emit(seed_id)
				_ShapeMenuId.SIMPLIFY_LAYER_BORDER:
					layer_border_simplify_requested.emit(seed_id)
				_ShapeMenuId.LAYER_BORDER_COLOR:
					layer_border_color_requested.emit(seed_id, _shape_ctx_pos)
				_ShapeMenuId.LAYER_BORDER_SETTINGS:
					layer_border_settings_requested.emit(_border_layer_of(seed_id))
				_ShapeMenuId.REMOVE_LAYER_BORDER:
					layer_border_remove_requested.emit(_border_layer_of(seed_id))
				_ShapeMenuId.EXCLUDE_FROM_LAYER_BORDER:
					shape_layer_border_excluded_requested.emit(seed_id, true)
				_ShapeMenuId.INCLUDE_IN_LAYER_BORDER:
					shape_layer_border_excluded_requested.emit(seed_id, false)


## The layer a border shape's menu acts on -- its own layer (-1 for a stale seed).
func _border_layer_of(seed_id: int) -> int:
	var f := _doc.faces.get_face(seed_id)
	return f.layer if f != null else -1


func _on_shape_row_drop(dragged_layer_id: int, dragged_seed_id: int, target_layer_id: int, target_seed_id: int, before: bool) -> void:
	if dragged_layer_id != target_layer_id:
		return
	shape_reorder_requested.emit(dragged_layer_id, dragged_seed_id, target_seed_id, before)


func _toggle_expanded(layer_id: int) -> void:
	if _expanded.get(layer_id, false):
		_expanded.erase(layer_id)
	else:
		_expanded[layer_id] = true
	_persist_state()
	_refresh_local()




## Right-click on a row: builds the layer actions menu at `screen_pos`. Merge Down is disabled when
## `row` is already the bottom-most layer (nothing below to merge into); Clear Tag is disabled when
## the layer has no color tag set. "Add Sub-layer" only shows for a TOP-LEVEL row (one level of
## nesting only, see LayerData.parent_id) -- a sub-layer row omits it outright rather than showing it
## disabled. "Delete Layer" replaced the row's old hover-only trash glyph (2026-08-07, see _Row
## ._show_trash) -- disabled if deleting would leave the document with zero layers (a sub-layer only
## ever removes itself; a top-level layer's delete cascades into its own sub-layers too, see
## TopologyOps.delete_layer, so the count it must clear is 1 + however many children it has).
func _on_context(row: _Row, screen_pos: Vector2) -> void:
	_ctx_row = row
	_ctx_pos = screen_pos
	_ctx_layer_ids = _layer_batch(row.layer_id)
	if _ctx_layer_ids.size() > 1:
		_open_multi_layer_menu(screen_pos)
		return
	_popup.clear()
	_popup.add_item("Select All on Layer", _MenuId.SELECT_ALL)
	_popup.add_item("Duplicate Layer", _MenuId.DUPLICATE)
	_popup.add_item("Copy Layer", _MenuId.COPY)
	_popup.add_item("Merge Down", _MenuId.MERGE_DOWN)
	var bottom_most := not _ui_order.is_empty() and row.layer_id == _ui_order[_ui_order.size() - 1]
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.MERGE_DOWN), bottom_most)
	_popup.add_item("Move Selection Here", _MenuId.MOVE_SELECTION)
	if not _doc.layers.is_sub_layer(row.layer_id):
		_popup.add_item("Add Sub-layer", _MenuId.ADD_SUBLAYER)
	_add_move_submenu()
	if _doc.layers.is_sub_layer(row.layer_id):
		_add_z_submenu(row.layer_id)
	var l := _doc.layers.get_layer(row.layer_id)
	# Layer Border (.claude/docs/LAYER_BORDERS.md) -- ONE entry, the settings panel (the toolbar's Layer
	# Border button and the row's badge open the same one): adding, updating, copying, pasting and removing
	# the border all live there. Never on an instance layer: its faces are rewritten from the master every tick.
	if l != null and l.instance_root == -1 and not _doc.is_svg():
		_popup.add_item("Layer Border…", _MenuId.LAYER_BORDER_SETTINGS)
	if l != null and l.instance_of != -1:
		_popup.add_separator()
		_popup.add_item("Swap Horizontally", _MenuId.SWAP_HORIZONTAL)
		if l.instance_unlocked:
			_popup.add_item("Lock Colors", _MenuId.LOCK_COLORS)
		else:
			_popup.add_item("Allow Color Overrides", _MenuId.ALLOW_OVERRIDES)
		_popup.add_item("Detach from Component", _MenuId.DETACH_INSTANCE)
	elif l != null and l.component_master:
		_popup.add_separator()
		_popup.add_item("Add Instance", _MenuId.ADD_INSTANCE)
		_popup.add_item("Remove Component", _MenuId.REMOVE_COMPONENT)
		_popup.set_item_disabled(_popup.get_item_index(_MenuId.REMOVE_COMPONENT),
			not ComponentOps.find_instances(_doc, row.layer_id).is_empty())
	elif ComponentOps.can_become_component(_doc, row.layer_id):
		_popup.add_separator()
		_popup.add_item("Make Component", _MenuId.MAKE_COMPONENT)
	_popup.add_separator()
	_popup.add_item("Opacity…", _MenuId.OPACITY)
	_popup.add_item("Color Tag…", _MenuId.COLOR_TAG)
	_popup.add_item("Clear Tag", _MenuId.CLEAR_TAG)
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.CLEAR_TAG), row._color_tag.a <= 0.0)
	_popup.add_radio_check_item("Left", _MenuId.SIDE_H_LEFT)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_H_LEFT), row._side_h == "left")
	_popup.add_radio_check_item("Center", _MenuId.SIDE_H_CENTER)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_H_CENTER), row._side_h == "center")
	_popup.add_radio_check_item("Right", _MenuId.SIDE_H_RIGHT)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_H_RIGHT), row._side_h == "right")
	_popup.add_separator()
	_popup.add_radio_check_item("Top", _MenuId.SIDE_V_TOP)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_V_TOP), row._side_v == "top")
	_popup.add_radio_check_item("Center", _MenuId.SIDE_V_CENTER)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_V_CENTER), row._side_v == "center")
	_popup.add_radio_check_item("Bottom", _MenuId.SIDE_V_BOTTOM)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_V_BOTTOM), row._side_v == "bottom")
	_popup.add_separator()
	_popup.add_radio_check_item("Inner", _MenuId.SIDE_R_INNER)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_R_INNER), row._side_r == "inner")
	_popup.add_radio_check_item("Outer", _MenuId.SIDE_R_OUTER)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.SIDE_R_OUTER), row._side_r == "outer")
	_popup.add_separator()
	_popup.add_check_item("Auto-name Children", _MenuId.FORCE_CHILDREN_NAMES)
	_popup.set_item_checked(_popup.get_item_index(_MenuId.FORCE_CHILDREN_NAMES), l != null and l.force_children_names)
	_popup.add_separator()
	_popup.add_item("Delete Layer", _MenuId.DELETE)
	var remove_count := 1 + _doc.layers.children_of(row.layer_id).size()
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.DELETE), _doc.layers.count() <= remove_count)
	_popup.position = Vector2i(screen_pos)
	_popup.popup()


## Appends the "Move" cascade (`LayerMoveMenu`) to the already-cleared `_popup`, for `_ctx_layer_ids` --
## the right-clicked layer, or its whole multi-select: "To Root", then every layer outside the
## selection as the tree itself (a layer with sub-layers opens a submenu of them ending in "Inside
## <layer>"; one without is a plain item). Each entry is enabled by `LayerStore.can_set_parent`, the
## rule the move itself refuses by, so a one-level-nesting no-go (a layer with sub-layers of its own, a
## sub-layer as destination) and an already-there entry are simply grayed. The parent item is disabled
## when nothing anywhere would move -- shown-but-disabled rather than omitted, so the action stays
## discoverable.
func _add_move_submenu() -> void:
	var entries := LayerMoveMenu.plan(_doc, _ctx_layer_ids)
	LayerMoveMenu.populate(_layer_move_menu, entries, _on_layer_move_menu_action)
	_popup.add_submenu_node_item("Move", _layer_move_menu, _MenuId.MOVE_TO_PARENT)
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.MOVE_TO_PARENT), not LayerMoveMenu.any_enabled(entries))


## Appends the sub-layer-only "Z-index" submenu to the already-cleared `_popup`: one radio item per position
## in the WHOLE layer stack, top first (the panel's own order), the current one checked; an item's tooltip names
## the layer that holds that position now. Always enabled -- a sub-layer ranks against every layer, not just its
## siblings. Single-row only: a multi-select has no one position to give every layer.
func _add_z_submenu(layer_id: int) -> void:
	var order := _doc.layers.order()  # bottom -> top, so position z holds order[z - 1]
	var count := order.size()
	var current: int = _doc.layers.stack_z(layer_id)
	_z_menu.clear()
	for z in range(count, 0, -1):
		var label := str(z)
		if z == count:
			label += " (top)"
		elif z == 1:
			label += " (bottom)"
		_z_menu.add_radio_check_item(label, z)
		var index := _z_menu.item_count - 1
		_z_menu.set_item_checked(index, z == current)
		var holder := _doc.layers.get_layer(order[z - 1])
		if holder != null:
			_z_menu.set_item_tooltip(index, "Now: " + holder.name)
	_popup.add_submenu_node_item("Z-index", _z_menu, _MenuId.Z_INDEX)


## A z-index was picked in the "Z-index" submenu (`z` IS the index). Re-checked by the rule the shell moves
## by, so a stale pick or the already-checked one emits nothing and never pushes a dead undo step.
func _on_z_menu_action(z: int) -> void:
	if _ctx_layer_ids.size() != 1:
		return
	var lid := _ctx_layer_ids[0]
	if _doc.layers.can_set_stack_z(lid, z):
		layer_z_requested.emit(lid, z)


## Right-click on a layer row inside a 2+ multi-select: only the actions that mean the same thing for
## every selected layer (see .claude/docs/LAYERS_PANEL.md "Multi-select context menus"). Same item
## ids as the single-row menu; `_on_multi_layer_action` routes them.
func _open_multi_layer_menu(screen_pos: Vector2) -> void:
	_popup.clear()
	_popup.add_item("Select All on Layer", _MenuId.SELECT_ALL)
	_popup.add_item("Duplicate Layer", _MenuId.DUPLICATE)
	_add_move_submenu()
	if not _multi_layer_targets(_MenuId.ADD_LAYER_BORDER).is_empty():
		_popup.add_item("Add Layer Border", _MenuId.ADD_LAYER_BORDER)
	if has_border_style_clipboard and not _multi_layer_targets(_MenuId.PASTE_BORDER_STYLE).is_empty():
		_popup.add_item("Paste Border Style", _MenuId.PASTE_BORDER_STYLE)
	_popup.add_separator()
	_popup.add_item("Opacity…", _MenuId.OPACITY)
	_popup.add_item("Color Tag…", _MenuId.COLOR_TAG)
	_popup.add_item("Clear Tag", _MenuId.CLEAR_TAG)
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.CLEAR_TAG), _multi_layer_targets(_MenuId.CLEAR_TAG).is_empty())
	_popup.add_separator()
	_popup.add_item("Delete Layer", _MenuId.DELETE)
	var remove_count := 0
	for lid in _multi_layer_targets(_MenuId.DELETE):
		remove_count += 1 + _doc.layers.children_of(lid).size()
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.DELETE), _doc.layers.count() <= remove_count)
	_popup.position = Vector2i(screen_pos)
	_popup.popup()


## The selected layers a multi-select layer action applies to -- the single-row menu's own offer
## rules, per layer. Delete drops a sub-layer whose parent is selected too (the parent's delete
## cascades into it). Move is not here: its destinations differ per pick, so its movers are
## filtered by `LayerStore.can_set_parent` in `_on_layer_move_menu_action`.
func _multi_layer_targets(menu_id: int) -> Array[int]:
	var all: Dictionary[int, bool] = {}
	for lid in _ctx_layer_ids:
		all[lid] = true
	var out: Array[int] = []
	for lid in _ctx_layer_ids:
		var l := _doc.layers.get_layer(lid)
		if l == null:
			continue
		var ok := true
		match menu_id:
			_MenuId.DELETE:
				ok = not all.has(l.parent_id)
			_MenuId.ADD_LAYER_BORDER:
				# Only a layer with something to outline under its OWN recipe (what the batch plans with): the
				# item never offers to add a border that would be refused.
				ok = l.instance_root == -1 and not _doc.is_svg() and not LayerBorder.has_border(_doc, lid) \
					and LayerBorderContent.has_content(_doc, lid, l.border)
			_MenuId.PASTE_BORDER_STYLE:
				ok = l.instance_root == -1 and not _doc.is_svg()
			_MenuId.CLEAR_TAG:
				ok = l.color_tag.a > 0.0
		if ok:
			out.append(lid)
	return out


## A destination was picked anywhere in the "Move" cascade (`id` IS the layer id, or `LayerMoveMenu.ROOT`
## for "To Root" -- the model's -1) -- reparents the right-clicked layer, or every selected layer that
## can go there (`LayerStore.can_set_parent`, the rule the menu enabled the entry by, so the shell's
## batch is never a no-op and never pushes a dead undo step). A pick nothing can follow -- a submenu's
## own parent item, a stale id -- emits nothing.
func _on_layer_move_menu_action(id: int) -> void:
	var parent_id := LayerMoveMenu.parent_for(id)
	var ids: Array[int] = []
	for lid in _ctx_layer_ids:
		if _doc.layers.can_set_parent(lid, parent_id):
			ids.append(lid)
	if ids.is_empty():
		return
	if _ctx_layer_ids.size() > 1:
		layers_move_to_parent_requested.emit(ids, parent_id)
	else:
		layer_move_to_parent_requested.emit(ids[0], parent_id)


func _on_multi_layer_action(id: int) -> void:
	var ids := _multi_layer_targets(id)
	if ids.is_empty():
		return
	match id:
		_MenuId.SELECT_ALL:
			layers_select_all_requested.emit(ids)
		_MenuId.DUPLICATE:
			layers_duplicate_requested.emit(ids)
		_MenuId.ADD_LAYER_BORDER:
			layers_border_add_requested.emit(ids)
		_MenuId.PASTE_BORDER_STYLE:
			layers_border_paste_requested.emit(ids)
		_MenuId.OPACITY:
			layers_opacity_requested.emit(ids, _ctx_pos)
		_MenuId.COLOR_TAG:
			layers_color_tag_requested.emit(ids, _ctx_pos)
		_MenuId.CLEAR_TAG:
			layers_color_tag_cleared.emit(ids)
		_MenuId.DELETE:
			clear_selection()  # every selected id is about to go stale
			layers_delete_requested.emit(ids)


func _on_popup_action(id: int) -> void:
	if _ctx_layer_ids.size() > 1:
		_on_multi_layer_action(id)
		return
	var lid := _ctx_row.layer_id
	match id:
		_MenuId.SELECT_ALL:
			select_all_requested.emit(lid)
		_MenuId.DUPLICATE:
			duplicate_requested.emit(lid)
		_MenuId.COPY:
			copy_requested.emit(lid)
		_MenuId.MERGE_DOWN:
			merge_down_requested.emit(lid)
		_MenuId.MOVE_SELECTION:
			move_selection_requested.emit(lid)
		_MenuId.ADD_SUBLAYER:
			add_sub_layer_requested.emit(lid)
		_MenuId.MOVE_TO_PARENT:
			pass  # submenu parent item -- real action arrives on _layer_move_menu.id_pressed
		_MenuId.Z_INDEX:
			pass  # submenu parent item -- real action arrives on _z_menu.id_pressed
		_MenuId.OPACITY:
			opacity_requested.emit(lid, _ctx_pos)
		_MenuId.COLOR_TAG:
			color_tag_requested.emit(lid, _ctx_pos)
		_MenuId.CLEAR_TAG:
			color_tag_cleared.emit(lid)
		_MenuId.SIDE_H_LEFT:
			side_requested.emit(lid, "h", "" if _ctx_row._side_h == "left" else "left")
		_MenuId.SIDE_H_CENTER:
			side_requested.emit(lid, "h", "" if _ctx_row._side_h == "center" else "center")
		_MenuId.SIDE_H_RIGHT:
			side_requested.emit(lid, "h", "" if _ctx_row._side_h == "right" else "right")
		_MenuId.SIDE_V_TOP:
			side_requested.emit(lid, "v", "" if _ctx_row._side_v == "top" else "top")
		_MenuId.SIDE_V_CENTER:
			side_requested.emit(lid, "v", "" if _ctx_row._side_v == "center" else "center")
		_MenuId.SIDE_V_BOTTOM:
			side_requested.emit(lid, "v", "" if _ctx_row._side_v == "bottom" else "bottom")
		_MenuId.SIDE_R_INNER:
			side_requested.emit(lid, "r", "" if _ctx_row._side_r == "inner" else "inner")
		_MenuId.SIDE_R_OUTER:
			side_requested.emit(lid, "r", "" if _ctx_row._side_r == "outer" else "outer")
		_MenuId.FORCE_CHILDREN_NAMES:
			force_children_names_requested.emit(lid, not _doc.layers.get_force_children_names(lid))
		_MenuId.DELETE:
			delete_requested.emit(lid)
		_MenuId.MAKE_COMPONENT:
			component_master_requested.emit(lid, true)
		_MenuId.REMOVE_COMPONENT:
			component_master_requested.emit(lid, false)
		_MenuId.ADD_INSTANCE:
			add_instance_requested.emit(lid)
		_MenuId.SWAP_HORIZONTAL:
			instance_swap_horizontal_requested.emit(lid)
		_MenuId.ALLOW_OVERRIDES:
			instance_unlocked_requested.emit(lid, true)
		_MenuId.LOCK_COLORS:
			instance_unlocked_requested.emit(lid, false)
		_MenuId.DETACH_INSTANCE:
			detach_instance_requested.emit(lid)
		_MenuId.LAYER_BORDER_SETTINGS:
			layer_border_settings_requested.emit(lid)


## A row was dropped onto `target_id`: `dragged_id` moves to just before/after it in the top-first
## UI list. Converts that UI slot to a bottom-first LayerStore index (reversal of the display order).
func _on_row_drop(dragged_id: int, target_id: int, before: bool) -> void:
	var without := _ui_order.duplicate()
	without.erase(dragged_id)
	var target_idx := without.find(target_id)
	if target_idx == -1:
		return
	var insert_at := target_idx if before else target_idx + 1
	var store_index := _ui_order.size() - 1 - insert_at
	reorder_requested.emit(dragged_id, store_index)


## One layer row: chevron + name on the left (indent depth 0 of the tree), right-aligned eye/lock
## glyphs, drag-to-reorder -- layered on the shared PanelRow idiom (hover/active painting,
## hover-only trash, double-click inline rename).
class _Row extends PanelRow:
	signal selected
	signal toggled_visible(on: bool)
	## Ctrl+click on the eye -- see LayersPanel.visibility_solo_requested. Flips nothing locally.
	signal solo_requested
	signal toggled_lock(on: bool)
	signal reorder_drop(dragged_id: int, target_id: int, before: bool)
	## A _ShapeRow from a DIFFERENT layer was dropped directly on this layer row (not on one of its
	## shape children) -- moves the whole shape unit onto this layer, see LayersPanel.shape_layer_drop_requested.
	signal shape_layer_drop_requested(seed_id: int)
	signal context_requested(screen_pos: Vector2)
	## Right-click landed on the eye icon specifically -- see LayersPanel.layer_preview_alpha_requested.
	signal preview_alpha_requested(screen_pos: Vector2)
	signal chevron_toggled
	signal multi_toggle_requested
	## Shift-click -- range-select every row between the panel's current anchor and this one, see
	## LayersPanel._range_select.
	signal range_select_requested
	signal hover_entered
	signal hover_exited
	## A click on the Layer Border badge -- see LayersPanel.layer_border_settings_requested. Selects nothing.
	signal border_badge_pressed

	const CHEVRON_X := 6.0
	const CHEVRON_W := 14.0
	const NAME_X := 24.0  # where the composite icon starts (the name follows it, see _name_x)
	const ICON_SIZE := 18.0
	const ICON_GAP := 6.0
	const ICON_W := 18.0
	const DOT_GAP := 6.0  # gap between the color-tag dot and the eye icon, see _dot_cx
	const DOT_R := 6.0
	const BADGE_ICON_R := 5.0
	const BADGE_GAP := 6.0  # gap between the Component/Instance badge and the color-tag dot slot, see _badge_cx
	const SIDE_LABEL_W := 22.0  # widened to fit up to 3 axis-letters, e.g. "TLI" -- same idiom as FileSystemPanel's creature-facing letter badge
	const SIDE_FONT_SIZE := 9
	const SIDE_GAP := 6.0  # gap between the side-tag letters and the Component/Instance badge slot, see _side_cx
	const BORDER_BADGE_R := 5.0  # the Layer Border badge, see _border_badge_cx
	const BORDER_BADGE_GAP := 6.0  # gap between the Layer Border badge and the Component/Instance badge slot
	const Z_LABEL_W := 22.0  # the sub-layer z-index label in front of the name, e.g. "z2", see _name_x
	enum { DROP_NONE, DROP_BEFORE, DROP_AFTER }

	var layer_id := -1
	var _visible_on := true
	var _locked := false
	var _preview_alpha := 1.0  # app-only, see LayersPanel._layer_preview_alpha
	var _drag_marker := DROP_NONE
	## Accent-outlines the row while a cross-layer shape drag hovers over it.
	var _drop_hover := false
	var _color_tag := Color(0, 0, 0, 0)
	var _has_shapes := false
	var _shape_expanded := false
	var _is_component := false  # see ComponentOps.is_component / .claude/docs/COMPONENTS.md
	var _is_instance_root := false  # see ComponentOps.is_instance
	var _instance_unlocked := false  # only meaningful when _is_instance_root
	var _side_h := ""  # horizontal axis: "", "left", "center", "right" -- see LayerData.side
	var _side_v := ""  # vertical axis: "", "top", "center", "bottom" -- see LayerData.side_v
	var _side_r := ""  # radial axis: "", "inner", "outer" -- see LayerData.side_r
	## What this layer's Layer Border is in a few words ("5 px", `LayerBorderRecipe.summary`), "" = it has
	## none -- the badge is drawn only while this is set, see set_layer_border.
	var _layer_border_tip := ""
	## Extra indent (px) for a sub-layer row, one tree-depth step past a top-level layer -- see
	## LayersPanel._SUBLAYER_INDENT. 0 for a top-level row.
	var _indent := 0.0
	## A sub-layer's Z-index in the whole layer stack (1 = bottom) and how many layers there are; `_stack_z` 0 =
	## nothing to show (a top-level layer), see set_stack_z.
	var _stack_z := 0
	var _stack_n := 0


	func setup(id: int, l_name: String, vis: bool, locked: bool, active: bool, color_tag: Color = Color(0, 0, 0, 0), has_shapes: bool = false, expanded: bool = false,
			is_component: bool = false, is_instance_root: bool = false, instance_unlocked: bool = false, side_h: String = "", side_v: String = "", side_r: String = "") -> void:
		layer_id = id
		_name = l_name
		_visible_on = vis
		_locked = locked
		_is_active = active
		_color_tag = color_tag
		_has_shapes = has_shapes
		_shape_expanded = expanded
		_is_component = is_component
		_is_instance_root = is_instance_root
		_instance_unlocked = instance_unlocked
		_side_h = side_h
		_side_v = side_v
		_side_r = side_r


	func set_indent(v: float) -> void:
		_indent = v


	## `summary` is the layer's border recipe in words while it HAS a border (the badge shows and its tooltip
	## says so), "" while it has none.
	func set_layer_border(summary: String) -> void:
		_layer_border_tip = summary
		queue_redraw()


	## `z` is this sub-layer's Z-index among all `count` layers (1 = bottom), 0 = show none.
	func set_stack_z(z: int, count: int) -> void:
		_stack_z = z
		_stack_n = count
		queue_redraw()


	## The z-index label's explanation; "" while the row shows none.
	func z_tooltip() -> String:
		if _stack_z <= 0:
			return ""
		return "Z-index %d of %d (1 = bottom)" % [_stack_z, _stack_n]


	func has_layer_border() -> bool:
		return not _layer_border_tip.is_empty()


	## The badge's explanation ("Layer Border: 5 px -- click to edit"); "" while the layer has no border.
	func layer_border_tooltip() -> String:
		return "Layer Border: %s -- click to edit" % _layer_border_tip if has_layer_border() else ""


	## Where the name starts -- past the sub-layer's "z2" label (`_draw_z_badge`) while it shows one.
	func _name_x() -> float:
		return NAME_X + ICON_SIZE + ICON_GAP + _indent + (Z_LABEL_W if _stack_z > 0 else 0.0)


	## The layer's composite icon: every unit and Line of the layer (and its sub-layers) in paint order,
	## each `{"art", "bbox", "lum", "area"}` from the thumbnail cache -- see LayersPanel._layer_icon_parts.
	## `pending` = some of its units are still building.
	var _icon_parts: Array[Dictionary] = []
	var _icon_pending := false


	func set_icon(parts: Array[Dictionary], pending: bool) -> void:
		_icon_parts = parts
		_icon_pending = pending
		queue_redraw()


	func icon_parts() -> Array[Dictionary]:
		return _icon_parts


	func icon_rect() -> Rect2:
		return Rect2(NAME_X + _indent, (size.y - ICON_SIZE) * 0.5, ICON_SIZE, ICON_SIZE)


	func _draw_icon() -> void:
		if _icon_parts.is_empty() and not _icon_pending:
			return  # an empty layer: nothing to picture
		var r := icon_rect()
		draw_rect(r, ThumbnailPainter.well_color(ThumbnailPainter.mean_lum(_icon_parts)))
		if ThumbnailPainter.union_bbox(_icon_parts).has_area():
			ThumbnailPainter.draw_arts(self, _icon_parts, r.grow(-1.0), 1.0 if _visible_on else TileLook.HIDDEN_ALPHA)
		elif _icon_pending:
			ThumbnailPainter.draw_placeholder(self, r)


	func _font_size() -> int:
		return 15


	func _show_trash() -> bool:
		return false  # delete moved to the right-click "Delete Layer" context-menu item, 2026-08-07


	func _on_mouse_exited() -> void:
		_drag_marker = DROP_NONE
		_drop_hover = false
		super()
		hover_exited.emit()


	func _on_mouse_entered() -> void:
		super()
		hover_entered.emit()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and (_drag_marker != DROP_NONE or _drop_hover):
			_drag_marker = DROP_NONE
			_drop_hover = false
			queue_redraw()


	func _draw_content(mid_y: float) -> void:
		tooltip_text = ""  # the row's name is already drawn in full/ellipsized -- a hover tooltip just repeats it, except for a Component/Instance badge below
		if _indent > 0.0:
			_draw_tree_guide(mid_y)
		if _has_shapes:
			_draw_chevron(Vector2(CHEVRON_X + _indent, mid_y - 3.0), 3.0, _shape_expanded)
		_draw_icon()
		_draw_eye(Vector2(_eye_x() + ICON_W * 0.5, mid_y), 6.0)
		_draw_lock(Vector2(_lock_x() + ICON_W * 0.5, mid_y), 6.0)
		if _color_tag.a > 0.001:
			draw_circle(Vector2(_dot_cx(), mid_y), DOT_R, _color_tag)
			draw_arc(Vector2(_dot_cx(), mid_y), DOT_R, 0.0, TAU, 16, Color(0.0, 0.0, 0.0, 0.55), 1.2)
		if _is_component:
			tooltip_text = "Component"
			_draw_component_badge(Vector2(_badge_cx(), mid_y))
		elif _is_instance_root:
			tooltip_text = "Instance -- " + ("unlocked (colors editable)" if _instance_unlocked else "locked (readonly)")
			_draw_instance_badge(Vector2(_badge_cx(), mid_y), _instance_unlocked)
		if has_layer_border():
			var border_text := layer_border_tooltip()
			tooltip_text = border_text if tooltip_text == "" else tooltip_text + " -- " + border_text
			_draw_layer_border_badge(Vector2(_border_badge_cx(), mid_y))
		if _side_h != "" or _side_v != "" or _side_r != "":
			var side_label := _side_label()
			tooltip_text = side_label if tooltip_text == "" else tooltip_text + " -- " + side_label
			_draw_side_badge(mid_y, _side_badge_text())
		if _stack_z > 0:
			var z_text := z_tooltip()
			tooltip_text = z_text if tooltip_text == "" else tooltip_text + " -- " + z_text
			_draw_z_badge(mid_y)
		if _drag_marker != DROP_NONE:
			var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
			draw_rect(Rect2(_name_x() - 4.0, y, size.x - _name_x(), 2.0), ThemeProvider.COLOR_ACCENT, true)
		if _drop_hover:
			draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)


	## A sub-layer row's own connector up to its top-level parent's chevron column -- same dashed-
	## elbow idiom as _ShapeRow's own copy (see the chevron-drawing precedent above for why a
	## same-file duplicate beats a shared helper across these nested classes). Always drawn to the
	## row's own full height (no "_is_last" stop-short) since a top-level layer row has no
	## sibling-run concept the way shape rows do.
	func _draw_tree_guide(mid_y: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := Color(t.r, t.g, t.b, 0.25)
		var x := CHEVRON_X - 4.0 + _indent * 0.5
		draw_dashed_line(Vector2(x, 0.0), Vector2(x, size.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(x, mid_y), Vector2(icon_rect().position.x - 2.0, mid_y), col, 1.0, 3.0)


	## See LayersPanel.set_layer_preview_alpha's doc -- app-only, purely a draw-time dim of the eye
	## glyph itself, not a model mutation.
	func set_preview_alpha(v: float) -> void:
		_preview_alpha = v
		queue_redraw()


	func _draw_eye(c: Vector2, r: float) -> void:
		PanelRow.draw_eye_glyph(self, c, r, _visible_on, _preview_alpha)


	func _draw_lock(c: Vector2, r: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if _locked else Color(t.r, t.g, t.b, 0.35)
		var bw := r * 1.3
		var bh := r * 1.0
		var body := Rect2(c.x - bw * 0.5, c.y - bh * 0.1, bw, bh)
		draw_rect(body, col, false, 1.3)
		var sr := r * 0.6
		if _locked:
			draw_arc(Vector2(c.x, body.position.y), sr, PI, TAU, 12, col, 1.3)
		else:
			draw_arc(Vector2(c.x + sr * 0.45, body.position.y - sr * 0.3), sr, PI * 0.9, TAU * 0.8, 12, col, 1.3)


	## Eye/lock sit right-aligned, flush against the row's right edge (just TRASH_MARGIN of
	## clearance) -- always at the same X regardless of tree depth (only the name/chevron column
	## indents). No trash slot to sit left of anymore (2026-08-07 -- the old hover-only trash glyph
	## is gone, delete moved to the right-click menu, see _show_trash); these used to also reserve
	## TRASH_W to its left, leaving a dead gap once trash stopped drawing there, so that reservation
	## is dropped and the color-tag dot got its own slot instead (see _dot_cx).
	func _eye_x() -> float:
		return size.x - TRASH_MARGIN - ICON_W * 2.0


	func _lock_x() -> float:
		return size.x - TRASH_MARGIN - ICON_W


	func _eye_rect() -> Rect2:
		return Rect2(_eye_x(), 0.0, ICON_W, size.y)


	## Overrides the plain `tooltip_text` (set per-row in _draw_content, e.g. the Component/Instance/
	## side badges below) with a hint specific to the eye icon while the mouse sits over it -- native
	## Godot hover tooltip, not a custom Control, see PreviewAlphaPopup.
	func _get_tooltip(at_position: Vector2) -> String:
		if _eye_rect().has_point(at_position):
			return PanelRow.eye_hint(true)
		return tooltip_text


	func _lock_rect() -> Rect2:
		return Rect2(_lock_x(), 0.0, ICON_W, size.y)


	## The color-tag dot's own slot, left of the eye icon -- always shown when a tag is set (no
	## longer hover-gated: that used to dodge the hover-only trash glyph sharing the same spot, but
	## trash doesn't draw there anymore either way, see _draw_content).
	func _dot_cx() -> float:
		return _eye_x() - DOT_GAP - DOT_R


	## The Component/Instance badge's own slot, left of the color-tag dot slot -- same "always
	## reserved, only drawn when relevant" convention as _dot_cx (see _right_reserved_w).
	func _badge_cx() -> float:
		return _dot_cx() - DOT_R - BADGE_GAP - BADGE_ICON_R


	## The Layer Border badge's own slot, left of the Component/Instance badge slot -- the same "always
	## reserved, only drawn when relevant" convention (see _right_reserved_w).
	func _border_badge_cx() -> float:
		return _badge_cx() - BADGE_ICON_R - BORDER_BADGE_GAP - BORDER_BADGE_R


	## The badge's click target: its own slot, the row's full height.
	func _border_badge_rect() -> Rect2:
		return Rect2(_border_badge_cx() - BORDER_BADGE_R - 2.0, 0.0, BORDER_BADGE_R * 2.0 + 4.0, size.y)


	## The L/R side-tag letter's own slot (its right edge), left of the Layer Border badge slot -- same
	## "always reserved, only drawn when relevant" convention as _dot_cx (see _right_reserved_w).
	func _side_label_right_x() -> float:
		return _border_badge_cx() - BORDER_BADGE_R - SIDE_GAP


	## "z2" in the accent colour, directly in front of the name -- the sub-layer's z-index among its siblings.
	## It sits left of the name rather than in a right-hand slot because the right-hand slots are reserved
	## through every slot to their right (`_right_reserved_w`), which would squeeze the name. The
	## explanation is the row's tooltip_text (set in _draw_content), like every other badge.
	func _draw_z_badge(mid_y: float) -> void:
		var font := get_theme_default_font()
		if font == null:
			return
		draw_string(font, Vector2(_name_x() - Z_LABEL_W, mid_y + 4.0), "z%d" % _stack_z,
			HORIZONTAL_ALIGNMENT_LEFT, Z_LABEL_W, SIDE_FONT_SIZE + 1, ThemeProvider.COLOR_ACCENT)


	func _trash_reserved_w() -> float:
		return 0.0  # no trash column (see _show_trash): the eye/lock sit at TRASH_MARGIN


	## The eye + lock, plus the badge slots up to the leftmost one this row actually draws -- the slots keep
	## their fixed X, but the name only clears the used ones.
	func _right_reserved_w() -> float:
		var widths: Array[float] = [DOT_GAP + DOT_R * 2.0, BADGE_GAP + BADGE_ICON_R * 2.0,
			BORDER_BADGE_GAP + BORDER_BADGE_R * 2.0, SIDE_GAP + SIDE_LABEL_W]
		var drawn: Array[bool] = [_color_tag.a > 0.001, _is_component or _is_instance_root, has_layer_border(),
			_side_h != "" or _side_v != "" or _side_r != ""]
		return ICON_W * 2.0 + PanelRow.reach_through_drawn(widths, drawn)


	## A ring around a solid core -- "a rim round the art" -- marking a layer that has a Layer Border (the
	## toolbar button's glyph, small). Explanation lives in the row's own tooltip_text (set in
	## _draw_content) since there's no room for a label here; the per-shape Border badge is a square.
	func _draw_layer_border_badge(c: Vector2) -> void:
		var col := ThemeProvider.COLOR_ACCENT
		draw_arc(c, BORDER_BADGE_R - 0.8, 0.0, TAU, 16, col, 1.6)
		draw_circle(c, BORDER_BADGE_R * 0.38, col)


	## Small filled diamond marking a Component master row -- see ComponentOps.is_component /
	## .claude/docs/COMPONENTS.md. Explanation lives in the row's own tooltip_text (set in
	## _draw_content) since there's no room for a label here.
	func _draw_component_badge(c: Vector2) -> void:
		var col := ThemeProvider.COLOR_ACCENT
		var r := BADGE_ICON_R
		var pts := PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0)])
		draw_colored_polygon(pts, col)


	## Human label for the row's own tooltip -- joins whichever of the 3 axis tags are set (e.g.
	## "Top Left", "Center", "Inner") -- see LayerData.side/side_v/side_r.
	func _side_label() -> String:
		var parts := PackedStringArray()
		if _side_v != "":
			parts.append(_side_v.capitalize())
		if _side_h != "":
			parts.append(_side_h.capitalize())
		if _side_r != "":
			parts.append(_side_r.capitalize())
		return " ".join(parts)


	## Compact badge text: first letter of each set axis, vertical-then-horizontal-then-radial
	## order (e.g. "TL" for top-left, "I" for inner) -- a "center" on both the horizontal and
	## vertical axis collapses to a single "C" instead of "CC".
	func _side_badge_text() -> String:
		if _side_v == "center" and _side_h == "center":
			return "C"
		var t := ""
		if _side_v != "":
			t += _side_v.left(1).to_upper()
		if _side_h != "":
			t += _side_h.left(1).to_upper()
		if _side_r != "":
			t += _side_r.left(1).to_upper()
		return t


	## Compact multi-letter glyph marking an explicit side tag -- same idiom as FileSystemPanel's
	## creature-facing badge letter. Explanation lives in the row's own tooltip_text (set in
	## _draw_content) since there's no room for a label here.
	func _draw_side_badge(mid_y: float, text: String) -> void:
		var font := get_theme_default_font()
		if font == null:
			return
		draw_string(font, Vector2(_side_label_right_x() - SIDE_LABEL_W, mid_y + 4.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, SIDE_LABEL_W, SIDE_FONT_SIZE, ThemeProvider.COLOR_TEXT)


	## Hollow diamond marking an Instance root row -- filled center dot while locked (readonly),
	## empty while unlocked (colors editable) -- see ComponentOps.is_instance/instance_unlocked.
	func _draw_instance_badge(c: Vector2, unlocked: bool) -> void:
		var col := ThemeProvider.COLOR_ACCENT
		var r := BADGE_ICON_R
		var pts := PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0), c + Vector2(0.0, -r)])
		draw_polyline(pts, col, 1.3)
		if not unlocked:
			draw_circle(c, r * 0.32, col)


	func _chevron_rect() -> Rect2:
		return Rect2(CHEVRON_X - 4.0 + _indent, 0.0, CHEVRON_W, size.y)


	## Same 3-point-triangle chevron as FileSystemPanel's folder rows (copied, not shared, to keep
	## this a same-file change): rotated between pointing down (expanded) and right (collapsed).
	func _draw_chevron(origin: Vector2, r: float, is_expanded: bool) -> void:
		var col := ThemeProvider.COLOR_TEXT
		var pts := PackedVector2Array()
		if is_expanded:
			pts.append(origin + Vector2(0.0, r * 0.5))
			pts.append(origin + Vector2(r * 1.6, r * 0.5))
			pts.append(origin + Vector2(r * 0.8, r * 1.8))
		else:
			pts.append(origin + Vector2(r * 0.4, 0.0))
			pts.append(origin + Vector2(r * 0.4, r * 2.0))
			pts.append(origin + Vector2(r * 1.8, r * 1.0))
		draw_colored_polygon(pts, col)


	## Eye/lock/chevron hit-rects get first shot so toggling them doesn't also select/drag the row. A
	## right-click on the eye icon specifically opens PreviewAlphaPopup instead of the row's normal
	## context menu (checked first, since it's a narrower rect within the row this right-click branch
	## would otherwise always win); right-click anywhere else on the row opens the layer actions
	## context menu as before (checked before the left-button-only eye/lock/chevron logic below).
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _eye_rect().has_point(mb.position):
				preview_alpha_requested.emit(get_screen_position() + mb.position)
				return true
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if has_layer_border() and _border_badge_rect().has_point(mb.position):
			border_badge_pressed.emit()  # opens the settings panel; never selects or drags the row
			return true
		if _eye_rect().has_point(mb.position):
			if mb.ctrl_pressed:
				solo_requested.emit()
				return true
			_visible_on = not _visible_on
			toggled_visible.emit(_visible_on)
			queue_redraw()
			return true
		if _lock_rect().has_point(mb.position):
			_locked = not _locked
			toggled_lock.emit(_locked)
			queue_redraw()
			return true
		if _has_shapes and _chevron_rect().has_point(mb.position):
			chevron_toggled.emit()
			return true
		if mb.shift_pressed:
			range_select_requested.emit()
			return true
		if mb.ctrl_pressed:
			multi_toggle_requested.emit()
			return true
		return false


	## Grab-on-press, like the canvas tools: a press selects (and may become a drag).
	func _on_row_pressed() -> void:
		selected.emit()


	func _get_drag_data(at_position: Vector2) -> Variant:
		if at_position.x < icon_rect().position.x or _trash_rect().has_point(at_position) \
				or _eye_rect().has_point(at_position) or _lock_rect().has_point(at_position) \
				or (has_layer_border() and _border_badge_rect().has_point(at_position)):
			return null  # dragging from the chevron/eye/lock/badge glyphs shouldn't start a reorder
		var preview := Label.new()
		preview.text = _name
		preview.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
		set_drag_preview(preview)
		return {"layer_row_id": layer_id}


	func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
		if not (data is Dictionary):
			_drop_hover = false
			return false
		var d := data as Dictionary
		if d.has("shape_row"):
			if int(d["layer_id"]) == layer_id:
				_drop_hover = false
				return false  # already on this layer -- drop onto a shape row to reorder instead
			_drop_hover = true
			queue_redraw()
			return true
		_drop_hover = false
		if not d.has("layer_row_id"):
			return false
		if int(d["layer_row_id"]) == layer_id:
			return false
		_drag_marker = DROP_BEFORE if at_position.y < size.y * 0.5 else DROP_AFTER
		queue_redraw()
		return true


	func _drop_data(at_position: Vector2, data: Variant) -> void:
		var d := data as Dictionary
		if d.has("shape_row"):
			_drop_hover = false
			queue_redraw()
			shape_layer_drop_requested.emit(int(d["seed_id"]))
			return
		var before := at_position.y < size.y * 0.5
		_drag_marker = DROP_NONE
		queue_redraw()
		reorder_drop.emit(int(d["layer_row_id"]), layer_id, before)


## One shape child row under an expanded layer row (a top-level layer, or a sub-layer -- a "Group"
## is a sub-layer, see CLAUDE.md "Groups are sub-layers"). Name indented one tree-depth step past its
## layer (chevron/name column only -- the eye toggle stays right-aligned at the same X as every other
## row, tree depth or not). A shape's own Border is not a row: it is folded into this one (its art in the
## icon, `has_border` -> a badge, see LayersPanel._fold_borders). Renameable
## (double-click, same PanelRow inline LineEdit as a layer row) and
## drag-to-reorder within its own layer (see TopologyOps.reorder_shape). Dragged onto a DIFFERENT
## layer's own row instead moves the whole shape unit there (see TopologyOps.move_shape_to_layer,
## `_Row.shape_layer_drop_requested`) -- the same path a drag into a "Group" sub-layer's own row
## uses, no special-casing needed. Not trash-deletable -- a shape is deleted via its geometry, not
## this row. Ctrl/shift-click toggles this row into LayersPanel's local multi-select set (for
## grouping, see `_is_active` reused as the "multi-selected" highlight) instead of selecting on
## canvas; right-click offers "Group" once ≥2 rows are multi-selected (see
## LayersPanel._on_shape_context), or the Border items ("Add Border", "Remove Border", ...) for a
## lone selected row (see LayersPanel._add_border_items).
##
## The shared signals, state, glyphs and gestures live on `ShapeItem` (the grid view's `ShapeTile`
## extends it too); this class owns only the list geometry.
class _ShapeRow extends ShapeItem:
	const EYE_W := 16.0
	const NAME_X := 40.0  # where the icon starts (the name follows it, see _name_x)
	const ICON_SIZE := 18.0  # the unit's thumbnail icon, left of the name (see ShapeItem.look)
	const ICON_GAP := 6.0
	const TINT_ICON_R := 5.0
	const TINT_GAP := 6.0  # gap between the tint-target badge and the eye icon
	const BADGE_ICON_R := 5.0
	const BADGE_GAP := 6.0  # gap between the Shape Component/Instance badge and the tint-target badge slot
	const SIDE_LABEL_W := 22.0  # widened to fit up to 3 axis-letters, e.g. "TLI" -- same idiom as FileSystemPanel's creature-facing letter badge
	const SIDE_FONT_SIZE := 9
	const SIDE_GAP := 6.0  # gap between the side-tag letters and the Shape Component/Instance badge slot, see _side_label_right_x
	const _TREE_GUIDE_X0 := 12.0  # guide-line X for an indent-0 (top-level) row; a sub-layer's own indent shifts it right by exactly its indent, see _draw_tree_guide
	const BORDER_SWATCH_W := 18.0  # a Layer Border row's colour button, see set_border_recipe
	const BORDER_SWATCH_H := 12.0
	const BORDER_WIDTH_W := 24.0  # ... and its width-number button, right of the swatch
	const BORDER_CTL_GAP := 4.0
	const BORDER_FONT_SIZE := 11
	const BORDER_BADGE_R := 5.0  # the per-shape Border badge (ShapeItem.has_border), see _border_badge_cx
	const BORDER_BADGE_GAP := 6.0  # gap between the Border badge and the Shape Component/Instance badge slot

	var _indent := 0.0
	var _is_last := true


	## Extra indent (px) for a row nested one level deeper than usual (a sub-layer's own shapes).
	func set_indent(v: float) -> void:
		_indent = v


	## Whether this is the last row at its own sibling level (last shape under the layer) -- stops
	## its tree-guide line at its own midpoint instead of running its full height, see
	## _draw_tree_guide.
	func set_is_last(v: bool) -> void:
		_is_last = v


	## Right-aligned, same X regardless of tree depth -- only the name/chevron column indents.
	func _eye_x() -> float:
		return size.x - TRASH_MARGIN - EYE_W


	## Width the swatch + number take up right of the tint/badge/side slots (0 on any other row).
	## Shown as a colour swatch and a number button just left of the eye -- clicking either opens the
	## matching edit popup (the border_*_requested signals).
	func _border_ctl_w() -> float:
		if not is_layer_border:
			return 0.0
		return BORDER_CTL_GAP + BORDER_SWATCH_W + BORDER_CTL_GAP + BORDER_WIDTH_W


	func _border_width_rect() -> Rect2:
		if not is_layer_border:
			return Rect2()
		return Rect2(_eye_x() - BORDER_CTL_GAP - BORDER_WIDTH_W, 0.0, BORDER_WIDTH_W, size.y)


	func _border_swatch_rect() -> Rect2:
		if not is_layer_border:
			return Rect2()
		return Rect2(_border_width_rect().position.x - BORDER_CTL_GAP - BORDER_SWATCH_W, 0.0, BORDER_SWATCH_W, size.y)


	## "5" / "0.25" / "1.5" -- no trailing zeros; the popup's own step is 0.25.
	func _border_width_text() -> String:
		return ("%.2f" % _border_width_px).rstrip("0").rstrip(".")


	func _draw_border_controls(mid_y: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var sw := Rect2(_border_swatch_rect().position.x, mid_y - BORDER_SWATCH_H * 0.5, BORDER_SWATCH_W, BORDER_SWATCH_H)
		draw_rect(sw, _border_color, true)
		draw_rect(sw, Color(t.r, t.g, t.b, 0.55), false, 1.0)
		var wr := Rect2(_border_width_rect().position.x, mid_y - BORDER_SWATCH_H * 0.5, BORDER_WIDTH_W, BORDER_SWATCH_H)
		draw_rect(wr, Color(t.r, t.g, t.b, 0.10), true)
		draw_rect(wr, Color(t.r, t.g, t.b, 0.35), false, 1.0)
		var font := get_theme_default_font()
		if font != null:
			draw_string(font, Vector2(wr.position.x, mid_y + 4.0), _border_width_text(),
				HORIZONTAL_ALIGNMENT_CENTER, BORDER_WIDTH_W, BORDER_FONT_SIZE, ThemeProvider.COLOR_TEXT_BRIGHT)


	## Tint-target badge's own slot, left of the eye icon (and of a Layer Border row's swatch/number).
	func _tint_cx() -> float:
		return _eye_x() - _border_ctl_w() - TINT_GAP - TINT_ICON_R


	## The Shape Component/Instance badge's own slot, left of the tint-target badge slot -- same
	## "always reserved, only drawn when relevant" convention as _tint_cx.
	func _badge_cx() -> float:
		return _tint_cx() - TINT_ICON_R - BADGE_GAP - BADGE_ICON_R


	## The per-shape Border badge's own slot, left of the Shape Component/Instance badge slot -- same
	## "always reserved, only drawn when relevant" convention as _tint_cx.
	func _border_badge_cx() -> float:
		return _badge_cx() - BADGE_ICON_R - BORDER_BADGE_GAP - BORDER_BADGE_R


	## The L/R side-tag letter's own slot (its right edge), left of the Border badge slot -- same
	## "always reserved, only drawn when relevant" convention as _tint_cx.
	func _side_label_right_x() -> float:
		return _border_badge_cx() - BORDER_BADGE_R - SIDE_GAP


	## The eye (+ a Layer Border row's swatch/number), plus the badge slots up to the leftmost one this row
	## actually draws -- the slots keep their fixed X, but the name only clears the used ones.
	func _right_reserved_w() -> float:
		var widths: Array[float] = [TINT_GAP + TINT_ICON_R * 2.0, BADGE_GAP + BADGE_ICON_R * 2.0,
			BORDER_BADGE_GAP + BORDER_BADGE_R * 2.0, SIDE_GAP + SIDE_LABEL_W]
		var drawn: Array[bool] = [_tint_target, _is_shape_component or _is_shape_instance, has_border, has_side_tag()]
		return EYE_W + _border_ctl_w() + PanelRow.reach_through_drawn(widths, drawn)


	func _name_x() -> float:
		return NAME_X + ICON_SIZE + ICON_GAP + _indent


	## The thumbnail icon's square, between the tree guide and the name -- also what the hover card
	## answers to on a list row.
	func icon_rect() -> Rect2:
		return Rect2(NAME_X + _indent, (size.y - ICON_SIZE) * 0.5, ICON_SIZE, ICON_SIZE)


	func _font_size() -> int:
		return 15


	func _draw_content(mid_y: float) -> void:
		# the row's name is already drawn in full/ellipsized -- a hover tooltip would just repeat it,
		# except when a badge is showing, where the tooltip is its own explanation
		tooltip_text = _badge_tooltip()
		_draw_tree_guide(mid_y)
		look.draw_icon(self, icon_rect(), (1.0 if _visible_on else TileLook.HIDDEN_ALPHA) * _preview_alpha)
		_draw_excluded_mark(icon_rect())
		_draw_eye(Vector2(_eye_x() + EYE_W * 0.5, mid_y), 6.0, _visible_on)
		if is_layer_border:
			_draw_border_controls(mid_y)
		if _tint_target:
			_draw_tint_badge(Vector2(_tint_cx(), mid_y), TINT_ICON_R)
		_draw_kind_badge(Vector2(_badge_cx(), mid_y), BADGE_ICON_R)
		_draw_border_badge(Vector2(_border_badge_cx(), mid_y), BORDER_BADGE_R)
		if has_side_tag():
			_draw_side_badge(mid_y, _side_badge_text())
		if _drag_marker != DROP_NONE:
			var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
			draw_rect(Rect2(_name_x() - 4.0, y, size.x - _name_x(), 2.0), ThemeProvider.COLOR_ACCENT, true)


	## Dashed "elbow" connecting this row up to its parent layer's own chevron column -- copied from
	## `_Row`'s own copy (same duplicate-glyph-code precedent as _draw_eye). `_is_last` stops the
	## vertical stroke at this row's own midpoint instead of running its full height, so a run of
	## siblings reads as one continuous line down to (but not past) the last one.
	func _draw_tree_guide(mid_y: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := Color(t.r, t.g, t.b, 0.25)
		var x := _TREE_GUIDE_X0 + _indent
		draw_dashed_line(Vector2(x, 0.0), Vector2(x, mid_y if _is_last else size.y), col, 1.0, 3.0)
		var elbow_end := icon_rect().position.x - 2.0
		draw_dashed_line(Vector2(x, mid_y), Vector2(elbow_end, mid_y), col, 1.0, 3.0)


	func _eye_rect() -> Rect2:
		return Rect2(_eye_x(), 0.0, EYE_W, size.y)


	## The Layer Border controls' hints; the eye's (`LayersLeaf._get_tooltip`) and the row's own come from
	## the base.
	func _get_tooltip(at_position: Vector2) -> String:
		if _border_swatch_rect().has_point(at_position):
			return "Border color -- click to edit"
		if _border_width_rect().has_point(at_position):
			return "Border width (px) -- click for the border's settings (the panel regenerates it on Apply)"
		return super(at_position)


	## Compact multi-letter glyph marking an explicit side tag -- same idiom as FileSystemPanel's
	## creature-facing badge letter. Explanation lives in the row's own tooltip_text.
	func _draw_side_badge(mid_y: float, text: String) -> void:
		var font := get_theme_default_font()
		if font == null:
			return
		draw_string(font, Vector2(_side_label_right_x() - SIDE_LABEL_W, mid_y + 4.0), text,
			HORIZONTAL_ALIGNMENT_CENTER, SIDE_LABEL_W, SIDE_FONT_SIZE, ThemeProvider.COLOR_TEXT)


	## Right-click on the eye icon specifically opens PreviewAlphaPopup instead of the normal shape
	## context menu (checked first, same reasoning as _Row._pre_input) -- landing on the eye skips the
	## implicit select a body right-click makes via _on_shape_context.
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if _eye_rect().has_point(mb.position):
				preview_alpha_requested.emit(get_screen_position() + mb.position)
				return true
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _eye_rect().has_point(mb.position):
			_eye_pressed(mb)
			return true
		if _border_swatch_rect().has_point(mb.position):
			border_color_requested.emit(get_screen_position() + mb.position)
			return true
		if _border_width_rect().has_point(mb.position):
			border_settings_requested.emit()
			return true
		return _modifier_click(mb)


	func _get_drag_data(at_position: Vector2) -> Variant:
		if at_position.x < icon_rect().position.x or _eye_rect().has_point(at_position) \
				or _border_swatch_rect().has_point(at_position) or _border_width_rect().has_point(at_position):
			return null  # dragging from the eye glyph (or a Layer Border's swatch/number) shouldn't start a reorder
		return _begin_drag()


	func _drop_before(at_position: Vector2) -> bool:
		return at_position.y < size.y * 0.5


## A Line's list row (.claude/docs/LINES.md) -- name + eye icon + right-click context menu (Delete,
## Close Path, Move to Layer), no child rows and none of _ShapeRow's border/tint/component/side-tag/
## drag-reorder machinery. Its identity and gestures are `LineItem`'s (shared with the grid's
## `LineTile`); this class owns only the list geometry.
class _LineRow extends LineItem:
	const EYE_W := 16.0
	const NAME_X := 24.0  # where the icon starts (the name follows it, see _name_x)
	const ICON_SIZE := 18.0
	const ICON_GAP := 6.0

	var _indent := 0.0


	func set_indent(v: float) -> void:
		_indent = v


	func _eye_x() -> float:
		return size.x - TRASH_MARGIN - EYE_W


	func _right_reserved_w() -> float:
		return EYE_W


	func _name_x() -> float:
		return NAME_X + ICON_SIZE + ICON_GAP + _indent


	## The Line's thumbnail icon, left of the name -- `_ShapeRow.icon_rect`'s twin.
	func icon_rect() -> Rect2:
		return Rect2(NAME_X + _indent, (size.y - ICON_SIZE) * 0.5, ICON_SIZE, ICON_SIZE)


	func _draw_content(mid_y: float) -> void:
		look.draw_icon(self, icon_rect(), 1.0 if _visible_on else TileLook.HIDDEN_ALPHA)
		_draw_eye(Vector2(_eye_x() + EYE_W * 0.5, mid_y), 6.0, _visible_on)


	func _eye_rect() -> Rect2:
		return Rect2(_eye_x(), 0.0, EYE_W, size.y)


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _eye_rect().has_point(mb.position):
			_eye_pressed(mb)
			return true
		return _modifier_click(mb)
