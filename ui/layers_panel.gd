class_name LayersPanel
extends VBoxContainer
## Named-layers dock: lists layers top-first as custom-drawn rows (eye + lock glyphs, active/hover
## highlight, double-click-to-rename, drag-to-reorder, hover-only per-row delete) plus a full-width
## "Add Layer" row beneath the list. A layer with shapes on it shows a chevron; expanding it lists
## one child row per shape ("Shape 1", "Shape 2", ... or a custom name). Expand state and this
## panel's own multi-select persist across sessions, per asset -- see set_asset_key/_persist_state.
##
## Left-click a layer row, shape row, or Group row to select it into this panel's own persistent
## multi-select (`_selected_shape_keys`/`_selected_group_ids`/`_selected_layer_ids`) — a plain click
## replaces the selection with just that row, ctrl/shift-click toggles it in/out (standard multi-
## select idiom), so multiple layers and/or shapes can be selected together at once. Selecting a
## layer row is shorthand for selecting every one of its current children (shapes + Groups), so a
## layer's own row highlights ONLY when ALL of its children are selected (a partial selection leaves
## it unhighlighted — same idea as a tri-state checkbox tree); an empty layer (no children to expand
## into) tracks its own selected flag directly (`_selected_layer_ids`) since there's nothing else to
## derive it from. `panel_selection_changed` fires on every change, carrying the fully-expanded shape
## list (a Group expands to its members, FACE and/or EDGE) — `editor_shell` resolves it into every vertex touched
## and feeds `CanvasView.set_edit_focus`, scoping which vertex handles show AND which are
## interactable (see CLAUDE.md "Layers panel drives handle visibility, not selection") to whatever's
## selected here; nothing selected means no restriction at all. This is deliberately separate from
## the real canvas `SelectionModel` — hovering previews on canvas (same per-element hover styling
## CanvasView already draws) without touching either selection; right-click a lone shape row for
## "Duplicate" (emits shape_duplicate_requested; the shell clones just that row's own shape via
## TopologyOps.shape_component + ClipboardOps -- NOT connected_component, which would also sweep in
## any other shape merely touching this one at a shared vertex) or
## "Select Vertices"/"Select Edges"/"Select Faces"/"Select Shape" (or "Select Line" for a standalone
## line row) — the opt-in path to actually populate the real SelectionModel, switching the toolbar's
## Edit mode to match (see shape_select_kind_requested). Shape rows also get their own eye toggle
## (editor-only hide, see TopologyOps.set_shape_hidden), double-click rename, and drag-to-reorder
## scoped to same layer + kind (see TopologyOps.reorder_shape) — not trash-deletable, a shape is
## removed via its geometry, not this row.
##
## Multiple shape rows -- FACE (shapes) and/or EDGE (standalone lines), freely mixed -- can also be
## grouped into a Group (see TopologyOps.create_group, GroupStore) — a layer child sibling to a shape
## row: right-click on a multi-selected set of ≥2 same-layer rows (any kind) offers "Group"; a Group
## renders as its own expandable _GroupRow (eye/rename/chevron listing its member _ShapeRows indented
## one level deeper), right-click offering "Ungroup". A member's own {"kind","seed_id"} is preserved
## through the whole selection/emission path since FaceStore/EdgeStore ids can collide. See CLAUDE.md
## "Line groups".
##
## Pure view — it emits intent signals and the shell mutates the document, then calls refresh().

signal add_requested
## Right-click "Add Sub-layer" on a TOP-LEVEL row only (one level of nesting, see LayerData
## .parent_id) -- adds a new sub-layer directly above `parent_id` in z-order.
signal add_sub_layer_requested(parent_id: int)
signal delete_requested(id: int)
signal select_requested(id: int)
signal visibility_set(id: int, visible: bool)
signal lock_set(id: int, locked: bool)
signal rename_requested(id: int, new_name: String)
signal reorder_requested(id: int, to_index: int)  # to_index is a LayerStore index (bottom-first)
signal select_all_requested(id: int)
signal duplicate_requested(id: int)
signal copy_requested(id: int)
signal merge_down_requested(id: int)
signal move_selection_requested(id: int)
signal opacity_requested(id: int, at: Vector2)
signal color_tag_requested(id: int, at: Vector2)
signal color_tag_cleared(id: int)
## A plain shape-row click -- besides joining this panel's own multi-select (see
## panel_selection_changed), also marks `layer_id` the active layer for new shape creation
## (editor_shell._set_active_layer), same as clicking the layer row itself would. Deliberately
## leaves the real canvas SelectionModel untouched; see shape_select_kind_requested below for the
## opt-in "actually select" path.
signal shape_select_requested(layer_id: int, kind: int, seed_id: int)
## Fires whenever this panel's own multi-select (layers/shapes/groups) changes -- `shapes` is every
## selected shape's/group-member's seed, as `{"kind": SelectionModel.Kind, "seed_id": int}` entries
## (a selected layer expands to all its current children; a selected Group expands to its member
## lines). `editor_shell._on_panel_selection_changed` resolves each into
## `TopologyOps.connected_component`, unions the vertices, and feeds `CanvasView.set_edit_focus`.
signal panel_selection_changed(shapes: Array[Dictionary])
signal shape_hover_requested(kind: int, seed_id: int)
signal shape_hover_cleared
signal shape_visibility_set(kind: int, seed_id: int, visible: bool)
## The per-shape outline-eye toggle (angular glyph, between the outline swatch and the shape-
## visibility eye, see _ShapeRow) -- hides just the boundary/chain edges' stroke, keeping the
## fill/shape itself visible. Only ever fired for a shape that actually has an outline
## (TopologyOps.shape_outline_info's has_outline).
signal shape_outline_visibility_set(kind: int, seed_id: int, visible: bool)
signal shape_rename_requested(kind: int, seed_id: int, new_name: String)
signal shape_reorder_requested(layer_id: int, kind: int, seed_id: int, target_kind: int, target_seed_id: int, before: bool)
## A _ShapeRow was dragged from a different layer and dropped directly on `target_layer_id`'s own row
## (not one of its shape/group children) -- moves the whole shape unit there, see
## TopologyOps.move_shape_to_layer.
signal shape_move_to_layer_requested(kind: int, seed_id: int, target_layer_id: int)
signal shape_whole_edit_requested(kind: int, seed_id: int, at: Vector2)
signal group_requested(layer_id: int, member_seeds: Array[Dictionary])  # member_seeds: {"kind","seed_id"} per member -- FaceStore/EdgeStore ids can collide, so kind must travel with each seed
signal group_select_requested(layer_id: int, member_seeds: Array[Dictionary])
signal group_visibility_set(group_id: int, visible: bool)
signal group_lock_set(group_id: int, locked: bool)
signal group_rename_requested(group_id: int, new_name: String)
signal group_duplicate_requested(group_id: int)
## A shape/line row (top-level, or another Group's member) was drag-dropped onto a Group row --
## the opt-in drag-and-drop counterpart to the multi-select-then-right-click "Group" flow (which
## still only creates a brand-new Group; this one joins an existing one). See TopologyOps.add_to_group.
signal shape_group_join_requested(kind: int, seed_id: int, group_id: int)
signal ungroup_requested(group_id: int)
signal shape_duplicate_requested(kind: int, seed_id: int)
signal shape_delete_requested(kind: int, seed_id: int)
## Right-click "Select ..." on a single shape/line row -- the opt-in counterpart to a plain click
## (see shape_select_requested above). `select_kind` is a SelectionModel.Kind to select just
## vertices/edges/faces, or the sentinel `SELECT_ALL` below for the whole connected component
## ("Select Shape"/"Select Line"). The shell also switches the toolbar's Edit mode to match.
signal shape_select_kind_requested(kind: int, seed_id: int, select_kind: int)
## Right-click "Set Outline" on a single shape/line row -- opens the shell-owned SetOutlinePopup at
## `at` to pick a template (see TopologyOps.apply_outline_style). Works on both FACE and EDGE kinds.
signal shape_set_outline_requested(kind: int, seed_id: int, at: Vector2)
## Right-click "Remove Outline" -- only offered when the row currently has one (TopologyOps
## .shape_outline_info). Resets it via TopologyOps.clear_outline.
signal shape_remove_outline_requested(kind: int, seed_id: int)

const SELECT_ALL := -1  # shape_select_kind_requested's select_kind sentinel for "the whole shape/line"

enum _MenuId { SELECT_ALL, DUPLICATE, COPY, MERGE_DOWN, MOVE_SELECTION, ADD_SUBLAYER, OPACITY, COLOR_TAG, CLEAR_TAG, DELETE }
enum _ShapePopupMode { GROUP_LINES, GROUP_ROW, DUPLICATE_SHAPE }
enum _ShapeMenuId { DUPLICATE, DELETE, SELECT_VERTICES, SELECT_EDGES, SELECT_FACES, SELECT_SHAPE, SET_OUTLINE, REMOVE_OUTLINE, EDIT_OUTLINE }
enum _GroupMenuId { DUPLICATE, UNGROUP }

var _list := VBoxContainer.new()
var _active_id := -1
var _ui_order: Array[int] = []  # top-first ids from the last refresh, cached for drop-index math
var _popup: PopupMenu
var _ctx_row: _Row
var _ctx_pos: Vector2
var _shape_ctx_pos: Vector2  # context-menu counterpart of _ctx_pos, for the shape-row popup's Set/Edit Outline items
var _doc: AssetDocument
var _asset_key := ""  # current asset's store key -- persistence bucket for the state below, see set_asset_key
var _expanded: Dictionary = {}  # layer id -> true, persisted per asset_key (Settings.UI_LAYERS_PANEL_STATE)
var _group_expanded: Dictionary = {}  # group id -> true, persisted per asset_key
## Layer/group ids force-expanded because a selection currently lands inside them -- tracked
## separately from `_expanded`/`_group_expanded` so that force only fires once per "selection enters
## this layer/group" transition, letting a user's own chevron collapse afterward stick even while
## that same selection is still active. Cleared the moment the selection leaves, so the next time
## selection lands there it auto-expands again.
var _auto_expanded_layers: Dictionary = {}
var _auto_expanded_groups: Dictionary = {}
## Last real canvas-selection arrays `refresh()` was called with -- purely-local UI actions
## (chevron toggle, row multi-select) call `refresh(_doc, _active_id)` with no selection args of
## their own; reusing these instead of silently defaulting to "nothing selected" keeps
## `_auto_expanded_layers`/`_auto_expanded_groups` (and the row highlight logic) consistent with
## the real selection across a purely-local refresh.
var _last_sel_faces: Array[int] = []
var _last_sel_edges: Array[int] = []
var _last_sel_verts: Array[int] = []
var _selected_shape_keys: Dictionary = {}  # "layer:kind:seed" -> {"layer_id","kind","seed_id"}, this panel's own persistent multi-select
var _selected_group_ids: Dictionary = {}  # group_id -> {"layer_id","seed_ids"}, same role as _selected_shape_keys for Group rows
var _selected_layer_ids: Dictionary = {}  # layer_id -> true; ONLY meaningful for a childless layer (nothing to expand a selection into)
var _shape_popup: PopupMenu
var _shape_popup_mode := _ShapePopupMode.GROUP_LINES
var _ctx_group_id := -1


func _notification(what: int) -> void:
	if what == NOTIFICATION_DRAG_END:
		DebugLog.line("[layers] panel saw DRAG_END, success=%s" % [get_viewport().gui_is_drag_successful()])


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var add_btn := Button.new()
	add_btn.text = "+  Add Layer"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	add_child(add_btn)

	_popup = PopupMenu.new()
	_popup.id_pressed.connect(_on_popup_action)
	add_child(_popup)

	_shape_popup = PopupMenu.new()
	_shape_popup.id_pressed.connect(_on_shape_popup_action)
	add_child(_shape_popup)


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
	_group_expanded = (state.get("group_expanded", {}) as Dictionary).duplicate()
	_selected_shape_keys = (state.get("selected_shape_keys", {}) as Dictionary).duplicate(true)
	_selected_group_ids = (state.get("selected_group_ids", {}) as Dictionary).duplicate(true)
	_selected_layer_ids = (state.get("selected_layer_ids", {}) as Dictionary).duplicate()
	_auto_expanded_layers.clear()
	_auto_expanded_groups.clear()
	_emit_panel_selection()


## Re-keys this panel's persistence bucket without reloading -- used when the currently-open
## asset itself is renamed/moved (its ids and in-memory UI state are unchanged, only its store key
## is), so the state must move with it rather than being discarded and re-read from the new
## (nonexistent) key.
func rekey_asset(new_key: String) -> void:
	_asset_key = new_key
	_persist_state()


func _persist_state() -> void:
	if _asset_key.is_empty():
		return
	var all_state: Dictionary = Settings.get_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_PANEL_STATE, {})
	all_state[_asset_key] = {
		"expanded": _expanded.duplicate(),
		"group_expanded": _group_expanded.duplicate(),
		"selected_shape_keys": _selected_shape_keys.duplicate(true),
		"selected_group_ids": _selected_group_ids.duplicate(true),
		"selected_layer_ids": _selected_layer_ids.duplicate(),
	}
	Settings.set_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_LAYERS_PANEL_STATE, all_state)


## Rebuilds the list from `doc`. `active_id` (editor_shell's "new shapes go here" target layer) is
## remembered for this panel's own internal re-refreshes but deliberately does NOT drive any row's
## highlight -- see below. Rows are top-first (top z at the top); a top-level layer's sub-layers (see
## LayerData.parent_id) render nested one indent step in, right after their parent row, sharing the
## SAME `_expanded` flag as the parent's own shapes (both show/hide together) -- one level only, a
## sub-layer never has sub-layers of its own. `selected_faces`/`selected_edges`/`selected_vertices`
## are the canvas SelectionModel's current contents (shell passes `_selection.of_kind(...)`) -- any
## shape row that owns a selected element (directly, or via one of its own edges/vertices), OR is
## part of this panel's own persistent multi-select (`_selected_shape_keys`/`_selected_group_ids`),
## is drawn selected (see _ShapeRow/_GroupRow `setup`'s trailing `selected` param) and its layer/group
## is auto-expanded so the highlight is actually visible -- mirrors canvas selection into the dock in
## both directions (see editor_shell._on_layer_shape_select) as well as this panel's own click-to-
## select. A layer row is drawn selected purely from `_selected_layer_ids` -- a DIRECT fact set by
## clicking/ctrl-clicking that row itself (see _on_layer_row_selected/_on_layer_row_multi_toggle), NOT
## inferred from whether all of its current children happen to also be individually selected
## (reversed 2026-08-07 -- selecting every child one at a time used to silently light up the parent
## row too, which read as a phantom, un-clicked selection).
func refresh(doc: AssetDocument, active_id: int, selected_faces: Array[int] = [], selected_edges: Array[int] = [], selected_vertices: Array[int] = []) -> void:
	_doc = doc
	_active_id = active_id
	_last_sel_faces = selected_faces
	_last_sel_edges = selected_edges
	_last_sel_verts = selected_vertices
	var sel_faces: Dictionary = {}
	for f in selected_faces:
		sel_faces[f] = true
	var sel_edges: Dictionary = {}
	for e in selected_edges:
		sel_edges[e] = true
	var sel_verts: Dictionary = {}
	for v in selected_vertices:
		sel_verts[v] = true
	for child in _list.get_children():
		child.queue_free()
	var order := doc.layers.order()
	order.reverse()  # show top layer first
	_ui_order = order  # full flat order (top-level + sub-layers) -- drop-math/bottom-most checks stay tree-agnostic
	for layer_id in order:
		if doc.layers.is_sub_layer(layer_id):
			continue  # rendered nested under its parent below, not as its own top-level row
		var l := doc.layers.get_layer(layer_id)
		if l == null:
			continue
		_add_layer_row(layer_id, l, sel_faces, sel_edges, sel_verts)


## Builds one layer row (top-level, or -- called recursively once, one level only -- a sub-layer)
## plus, if expanded, its sub-layers and its own shapes/groups.
func _add_layer_row(layer_id: int, l: LayerData, sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary) -> void:
	var indent := _SUBLAYER_INDENT if l.parent_id != -1 else 0.0
	var shapes := TopologyOps.layer_shapes(_doc, layer_id)
	var sub_layers := _doc.layers.children_of(layer_id)
	var has_selected_shape := _shapes_have_selection(layer_id, shapes, sel_faces, sel_edges, sel_verts)
	for sub_id in sub_layers:
		if _shapes_have_selection(sub_id, TopologyOps.layer_shapes(_doc, sub_id), sel_faces, sel_edges, sel_verts):
			has_selected_shape = true
	if has_selected_shape:
		if not _auto_expanded_layers.get(layer_id, false):
			_expanded[layer_id] = true
		_auto_expanded_layers[layer_id] = true
	else:
		_auto_expanded_layers.erase(layer_id)
	var expanded: bool = _expanded.get(layer_id, false)
	var row := _make_row(layer_id, l, _selected_layer_ids.has(layer_id), not shapes.is_empty() or not sub_layers.is_empty(), expanded)
	row.set_indent(indent)
	_list.add_child(row)
	if not expanded:
		return
	for sub_id in sub_layers:
		var sl := _doc.layers.get_layer(sub_id)
		if sl != null:
			_add_layer_row(sub_id, sl, sel_faces, sel_edges, sel_verts)
	_add_shape_rows(layer_id, shapes, indent, sel_faces, sel_edges, sel_verts)


## Every direct shape/group row under `layer_id`, at tree depth `indent` (0 for a top-level layer,
## _SUBLAYER_INDENT for a sub-layer's own shapes) -- the tail half of the old inline refresh() loop,
## shared by both a top-level layer and (recursively, via _add_layer_row) a sub-layer.
func _add_shape_rows(layer_id: int, shapes: Array, indent: float, sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary) -> void:
	var index := 0
	for shape in shapes:
		index += 1
		var is_last := index == shapes.size()
		if int(shape["kind"]) == TopologyOps.SHAPE_KIND_GROUP:
			var group_id: int = shape["seed_id"]
			var grow := _make_group_row(layer_id, shape, sel_faces, sel_edges, sel_verts, is_last)
			grow.set_indent(indent)
			_list.add_child(grow)
			if _group_expanded.get(group_id, false):
				var member_shapes: Array = shape["member_shapes"]
				var member_index := 0
				for member in member_shapes:
					member_index += 1
					var member_is_last := member_index == member_shapes.size()
					_list.add_child(_make_shape_row(layer_id, member, member_index, indent + _GROUP_MEMBER_INDENT, sel_faces, sel_edges, sel_verts, member_is_last, group_id))
		else:
			_list.add_child(_make_shape_row(layer_id, shape, index, indent, sel_faces, sel_edges, sel_verts, is_last))


## True if any of `shapes` (a layer's/sub-layer's own layer_shapes entries) is currently selected --
## as a side effect, also maintains _auto_expanded_groups/_group_expanded for any GROUP entry among
## them (same bookkeeping the old inline refresh() loop did).
func _shapes_have_selection(layer_id: int, shapes: Array, sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary) -> bool:
	var has_selected := false
	for shape in shapes:
		if int(shape["kind"]) == TopologyOps.SHAPE_KIND_GROUP:
			var group_id: int = int(shape["seed_id"])
			if _group_shape_selected(layer_id, shape, sel_faces, sel_edges, sel_verts):
				has_selected = true
				if not _auto_expanded_groups.get(group_id, false):
					_group_expanded[group_id] = true
				_auto_expanded_groups[group_id] = true
			else:
				_auto_expanded_groups.erase(group_id)
		elif _shape_selected(layer_id, shape, sel_faces, sel_edges, sel_verts):
			has_selected = true
	return has_selected


## True if `shape` (a plain FACE/EDGE layer_shapes entry) is part of this panel's own multi-select,
## or owns any currently-selected canvas element -- its seed face/edge directly, any of its own
## boundary/chain edges, or (Vertex mode) any vertex on one of those edges/the face loop.
func _shape_selected(layer_id: int, shape: Dictionary, sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary) -> bool:
	var kind: int = shape["kind"]
	var seed_id: int = shape["seed_id"]
	if _selected_shape_keys.has(_shape_key(layer_id, kind, seed_id)):
		return true
	if kind == SelectionModel.Kind.FACE:
		if sel_faces.has(seed_id):
			return true
		var f := _doc.faces.get_face(seed_id)
		if f != null:
			for vid in f.loop:
				if sel_verts.has(vid):
					return true
	for eid in (shape["edge_ids"] as Array):
		if sel_edges.has(eid):
			return true
		var e := _doc.edges.get_edge(eid)
		if e != null and (sel_verts.has(e.a) or sel_verts.has(e.b)):
			return true
	return false


## Same check spread across a Group entry's member chains, plus the Group entry's own multi-select
## membership (selecting the Group row itself, as opposed to individually multi-selecting each of
## its member rows).
func _group_shape_selected(layer_id: int, shape: Dictionary, sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary) -> bool:
	if _selected_group_ids.has(int(shape["seed_id"])):
		return true
	for member in (shape["member_shapes"] as Array):
		if _shape_selected(layer_id, member, sel_faces, sel_edges, sel_verts):
			return true
	return false


func _make_row(layer_id: int, l: LayerData, is_active: bool, has_shapes: bool, expanded: bool) -> _Row:
	var row := _Row.new()
	row.setup(layer_id, l.name, l.visible, l.locked, is_active, l.color_tag, has_shapes, expanded)
	row.selected.connect(func() -> void: _on_layer_row_selected(layer_id))
	row.multi_toggle_requested.connect(func() -> void: _on_layer_row_multi_toggle(layer_id))
	row.toggled_visible.connect(func(on: bool) -> void: visibility_set.emit(layer_id, on))
	row.toggled_lock.connect(func(on: bool) -> void: lock_set.emit(layer_id, on))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(layer_id, t))
	row.reorder_drop.connect(_on_row_drop)
	row.shape_layer_drop_requested.connect(func(kind: int, seed_id: int) -> void: shape_move_to_layer_requested.emit(kind, seed_id, layer_id))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_context(row, screen_pos))
	row.chevron_toggled.connect(func() -> void: _toggle_expanded(layer_id))
	return row


func _make_shape_row(layer_id: int, shape: Dictionary, index: int, indent: float,
		sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary, is_last: bool = true, member_of_group_id: int = -1) -> _ShapeRow:
	var kind: int = shape["kind"]
	var seed_id: int = shape["seed_id"]
	var custom_name := ""
	var hidden := false
	var fallback_name := "Shape %d" % index
	if kind == SelectionModel.Kind.FACE:
		var f := _doc.faces.get_face(seed_id)
		custom_name = f.name
		hidden = f.hidden
	else:
		var e := _doc.edges.get_edge(seed_id)
		custom_name = e.name
		hidden = e.hidden
		fallback_name = "Line %d" % index
	var outline_info := TopologyOps.shape_outline_info(_doc, shape["edge_ids"])
	var row := _ShapeRow.new()
	row.setup(layer_id, kind, seed_id, custom_name if not custom_name.is_empty() else fallback_name, hidden,
		_shape_selected(layer_id, shape, sel_faces, sel_edges, sel_verts),
		outline_info["has_outline"], outline_info["hidden"], outline_info["color"], outline_info["width"])
	row.set_indent(indent)
	row.set_is_last(is_last)
	if member_of_group_id != -1:
		row.set_member_of_group(member_of_group_id)
		row.group_member_drop_requested.connect(func(d_kind: int, d_seed_id: int) -> void: shape_group_join_requested.emit(d_kind, d_seed_id, member_of_group_id))
	row.pressed.connect(func() -> void: _on_shape_row_selected(layer_id, kind, seed_id))
	row.hover_entered.connect(func() -> void: shape_hover_requested.emit(kind, seed_id))
	row.hover_exited.connect(func() -> void: shape_hover_cleared.emit())
	row.toggled_visible.connect(func(on: bool) -> void: shape_visibility_set.emit(kind, seed_id, on))
	row.toggled_outline_visible.connect(func(on: bool) -> void: shape_outline_visibility_set.emit(kind, seed_id, on))
	row.rename_committed.connect(func(t: String) -> void: shape_rename_requested.emit(kind, seed_id, t))
	row.reorder_drop.connect(_on_shape_row_drop)
	row.multi_toggle_requested.connect(func() -> void: _on_shape_multi_toggle(layer_id, kind, seed_id))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_shape_context(layer_id, kind, seed_id, screen_pos))
	row.whole_line_edit_requested.connect(func(at: Vector2) -> void: shape_whole_edit_requested.emit(kind, seed_id, at))
	row.outline_edit_requested.connect(func(at: Vector2) -> void: shape_whole_edit_requested.emit(kind, seed_id, at))
	return row


## Group entries never nest (a Group's members are FACE and/or EDGE shape rows, never another
## Group) — member rows are indented one level deeper than a bare shape row, same 16px step as
## every other depth transition (layer -> shape/group -> group member).
const _GROUP_MEMBER_INDENT := 16.0
## A sub-layer row's own indent step, and the base indent added to everything nested under it (its
## own shapes/groups, at _SUBLAYER_INDENT; a sub-layer's group members, at _SUBLAYER_INDENT +
## _GROUP_MEMBER_INDENT) -- same 16px step as every other depth transition. One level only: a
## sub-layer never has its own sub-layers, see LayerData.parent_id.
const _SUBLAYER_INDENT := 16.0


func _make_group_row(layer_id: int, shape: Dictionary,
		sel_faces: Dictionary, sel_edges: Dictionary, sel_verts: Dictionary, is_last: bool = true) -> _GroupRow:
	var group_id: int = shape["seed_id"]
	var member_shapes: Array = shape["member_shapes"]
	var g := _doc.groups.get_group(group_id)
	var display := g.name if g != null and not g.name.is_empty() else "Group"
	var hidden := TopologyOps.is_group_hidden(_doc, group_id)
	var locked := g.locked if g != null else false
	var expanded: bool = _group_expanded.get(group_id, false)
	var row := _GroupRow.new()
	row.setup(layer_id, group_id, display, hidden, locked, expanded, _group_shape_selected(layer_id, shape, sel_faces, sel_edges, sel_verts))
	row.set_is_last(is_last)
	var member_seeds: Array[Dictionary] = []
	for member in member_shapes:
		member_seeds.append({"kind": int(member["kind"]), "seed_id": int(member["seed_id"])})
	row.pressed.connect(func() -> void: _on_group_row_selected(layer_id, group_id, member_seeds))
	row.multi_toggle_requested.connect(func() -> void: _on_group_multi_toggle(layer_id, group_id, member_seeds))
	row.toggled_visible.connect(func(on: bool) -> void: group_visibility_set.emit(group_id, on))
	row.toggled_lock.connect(func(on: bool) -> void: group_lock_set.emit(group_id, on))
	row.rename_committed.connect(func(t: String) -> void: group_rename_requested.emit(group_id, t))
	row.chevron_toggled.connect(func() -> void: _toggle_group_expanded(group_id))
	row.context_requested.connect(func(screen_pos: Vector2) -> void: _on_group_context(group_id, screen_pos))
	row.member_drop_requested.connect(func(kind: int, seed_id: int) -> void: shape_group_join_requested.emit(kind, seed_id, group_id))
	return row


func _shape_key(layer_id: int, kind: int, seed_id: int) -> String:
	return "%d:%d:%d" % [layer_id, kind, seed_id]


func _select_layer_children(layer_id: int, shapes: Array) -> void:
	for shape in shapes:
		if int(shape["kind"]) == TopologyOps.SHAPE_KIND_GROUP:
			var gid: int = shape["seed_id"]
			var member_seeds: Array[Dictionary] = []
			for member in (shape["member_shapes"] as Array):
				member_seeds.append({"kind": int(member["kind"]), "seed_id": int(member["seed_id"])})
			_selected_group_ids[gid] = {"layer_id": layer_id, "seed_ids": member_seeds}
		else:
			var key := _shape_key(layer_id, int(shape["kind"]), int(shape["seed_id"]))
			_selected_shape_keys[key] = {"layer_id": layer_id, "kind": int(shape["kind"]), "seed_id": int(shape["seed_id"])}


func _deselect_layer_children(layer_id: int, shapes: Array) -> void:
	for shape in shapes:
		if int(shape["kind"]) == TopologyOps.SHAPE_KIND_GROUP:
			_selected_group_ids.erase(int(shape["seed_id"]))
		else:
			_selected_shape_keys.erase(_shape_key(layer_id, int(shape["kind"]), int(shape["seed_id"])))


## Resolves this panel's current multi-select (shapes + expanded groups) into `panel_selection_changed`
## -- called after every selection mutation so editor_shell can recompute CanvasView's edit focus.
func _emit_panel_selection() -> void:
	var shapes: Array[Dictionary] = []
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		shapes.append({"kind": int(d["kind"]), "seed_id": int(d["seed_id"])})
	for gid in _selected_group_ids:
		var d: Dictionary = _selected_group_ids[gid]
		for member in (d["seed_ids"] as Array):
			var m: Dictionary = member
			shapes.append({"kind": int(m["kind"]), "seed_id": int(m["seed_id"])})
	panel_selection_changed.emit(shapes)


## Plain click on a layer row: also marks it the active layer (unrelated "new shapes go here"
## concept, unchanged) and replaces this panel's whole multi-select with just this layer's current
## children, PLUS a direct marker in `_selected_layer_ids` for the row itself -- that marker (not an
## "are all children selected" inference) is the row's own highlight, so it stays independent of
## whatever happens to its children afterward (see refresh()'s doc comment).
func _on_layer_row_selected(layer_id: int) -> void:
	select_requested.emit(layer_id)
	_selected_shape_keys.clear()
	_selected_group_ids.clear()
	_selected_layer_ids.clear()
	_selected_layer_ids[layer_id] = true
	var shapes := TopologyOps.layer_shapes(_doc, layer_id)
	if not shapes.is_empty():
		_select_layer_children(layer_id, shapes)
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Ctrl/shift-click on a layer row: toggles the whole layer (itself, via `_selected_layer_ids`, plus
## every current child) in/out of the multi-select at once, without touching anything else already
## selected -- lets a user combine a whole layer with individual shapes from elsewhere, or with other
## whole layers. `_selected_layer_ids.has(layer_id)` (a direct fact set by this same function) is the
## toggle's own on/off state, not a derived "are all children still selected" check.
func _on_layer_row_multi_toggle(layer_id: int) -> void:
	var shapes := TopologyOps.layer_shapes(_doc, layer_id)
	if _selected_layer_ids.has(layer_id):
		_selected_layer_ids.erase(layer_id)
		if not shapes.is_empty():
			_deselect_layer_children(layer_id, shapes)
	else:
		_selected_layer_ids[layer_id] = true
		if not shapes.is_empty():
			_select_layer_children(layer_id, shapes)
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## `refresh()` frees and recreates every row -- calling it synchronously from a row's own
## PRESS handler (see `PanelRow._gui_input`'s "grab-on-press" model) destroys the very Control the
## engine's automatic drag-and-drop needs to stay alive (`Viewport.gui.mouse_focus`) long enough to
## see a subsequent drag-threshold motion and call `_get_drag_data` on it -- freed too early, no
## drag ever starts, silently. A single one-frame `call_deferred` isn't long enough either: a real
## press-and-HOLD-then-move gesture keeps the button down for many frames before crossing the drag
## threshold, so the row still gets freed mid-hold, before the drag ever starts.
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
	refresh(_doc, _active_id, _last_sel_faces, _last_sel_edges, _last_sel_verts)


## Plain click on a shape row: replaces the whole multi-select with just this one shape.
func _on_shape_row_selected(layer_id: int, kind: int, seed_id: int) -> void:
	_selected_shape_keys.clear()
	_selected_group_ids.clear()
	_selected_layer_ids.clear()
	_selected_shape_keys[_shape_key(layer_id, kind, seed_id)] = {"layer_id": layer_id, "kind": kind, "seed_id": seed_id}
	shape_select_requested.emit(layer_id, kind, seed_id)
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


func _on_shape_multi_toggle(layer_id: int, kind: int, seed_id: int) -> void:
	var key := _shape_key(layer_id, kind, seed_id)
	if _selected_shape_keys.has(key):
		_selected_shape_keys.erase(key)
	else:
		_selected_shape_keys[key] = {"layer_id": layer_id, "kind": kind, "seed_id": seed_id}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Plain click on a Group row: replaces the whole multi-select with just this Group.
func _on_group_row_selected(layer_id: int, group_id: int, member_seeds: Array[Dictionary]) -> void:
	_selected_shape_keys.clear()
	_selected_group_ids.clear()
	_selected_layer_ids.clear()
	_selected_group_ids[group_id] = {"layer_id": layer_id, "seed_ids": member_seeds}
	group_select_requested.emit(layer_id, member_seeds)
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


func _on_group_multi_toggle(layer_id: int, group_id: int, member_seeds: Array[Dictionary]) -> void:
	if _selected_group_ids.has(group_id):
		_selected_group_ids.erase(group_id)
	else:
		_selected_group_ids[group_id] = {"layer_id": layer_id, "seed_ids": member_seeds}
	_emit_panel_selection()
	_persist_state()
	_deferred_refresh()


## Right-click on a shape row: if it isn't already part of the multi-select, right-clicking it
## replaces the multi-select with just this row (mirrors common "right-click selects first" UX).
## A lone selected row offers "Duplicate"/"Delete" (TopologyOps.shape_component's own-row-only unit --
## see editor_shell._on_layer_shape_duplicate/_on_layer_shape_delete);
## "Group" is offered instead once the
## (possibly just-replaced) multi-select is ≥2 rows, all on this same layer -- FACE and EDGE rows
## freely mixed — otherwise there's nothing shape-specific to show, so no menu pops at all.
func _on_shape_context(layer_id: int, kind: int, seed_id: int, screen_pos: Vector2) -> void:
	var key := _shape_key(layer_id, kind, seed_id)
	if not _selected_shape_keys.has(key):
		_selected_shape_keys.clear()
		_selected_group_ids.clear()
		_selected_layer_ids.clear()
		_selected_shape_keys[key] = {"layer_id": layer_id, "kind": kind, "seed_id": seed_id}
		_emit_panel_selection()
		_persist_state()
		refresh(_doc, _active_id, _last_sel_faces, _last_sel_edges, _last_sel_verts)
	if _selected_shape_keys.size() == 1:
		_shape_ctx_pos = screen_pos
		_shape_popup_mode = _ShapePopupMode.DUPLICATE_SHAPE
		_shape_popup.clear()
		_shape_popup.add_item("Duplicate", _ShapeMenuId.DUPLICATE)
		_shape_popup.add_item("Delete", _ShapeMenuId.DELETE)
		_shape_popup.add_separator()
		_shape_popup.add_item("Select Vertices", _ShapeMenuId.SELECT_VERTICES)
		_shape_popup.add_item("Select Edges", _ShapeMenuId.SELECT_EDGES)
		if kind == SelectionModel.Kind.FACE:
			_shape_popup.add_item("Select Faces", _ShapeMenuId.SELECT_FACES)
			_shape_popup.add_item("Select Shape", _ShapeMenuId.SELECT_SHAPE)
		else:
			_shape_popup.add_item("Select Line", _ShapeMenuId.SELECT_SHAPE)
		_shape_popup.add_separator()
		_shape_popup.add_item("Set Outline", _ShapeMenuId.SET_OUTLINE)
		var edge_ids := TopologyOps.shape_outline_edge_ids(_doc, kind, seed_id)
		if TopologyOps.shape_outline_info(_doc, edge_ids)["has_outline"]:
			_shape_popup.add_item("Remove Outline", _ShapeMenuId.REMOVE_OUTLINE)
			_shape_popup.add_item("Edit Outline", _ShapeMenuId.EDIT_OUTLINE)
		_shape_popup.position = Vector2i(screen_pos)
		_shape_popup.popup()
		return
	for k in _selected_shape_keys:
		var d: Dictionary = _selected_shape_keys[k]
		if int(d["layer_id"]) != layer_id:
			return
	_shape_popup_mode = _ShapePopupMode.GROUP_LINES
	_shape_popup.clear()
	_shape_popup.add_item("Group", 0)
	_shape_popup.position = Vector2i(screen_pos)
	_shape_popup.popup()


func _on_group_context(group_id: int, screen_pos: Vector2) -> void:
	_ctx_group_id = group_id
	_shape_popup_mode = _ShapePopupMode.GROUP_ROW
	_shape_popup.clear()
	_shape_popup.add_item("Duplicate", _GroupMenuId.DUPLICATE)
	_shape_popup.add_item("Ungroup", _GroupMenuId.UNGROUP)
	_shape_popup.position = Vector2i(screen_pos)
	_shape_popup.popup()


## Clears this panel's multi-select entirely (used after a one-shot context-menu action fires --
## Duplicate, Group, or a "Select ..." action -- the action's done, nothing stays highlighted).
func _clear_panel_selection() -> void:
	_selected_shape_keys.clear()
	_selected_group_ids.clear()
	_selected_layer_ids.clear()
	_emit_panel_selection()
	_persist_state()
	refresh(_doc, _active_id, _last_sel_faces, _last_sel_edges, _last_sel_verts)


func _on_shape_popup_action(id: int) -> void:
	match _shape_popup_mode:
		_ShapePopupMode.GROUP_LINES:
			var member_seeds: Array[Dictionary] = []
			var lid := -1
			for k in _selected_shape_keys:
				var d: Dictionary = _selected_shape_keys[k]
				member_seeds.append({"kind": int(d["kind"]), "seed_id": int(d["seed_id"])})
				lid = int(d["layer_id"])
			_clear_panel_selection()
			group_requested.emit(lid, member_seeds)
		_ShapePopupMode.GROUP_ROW:
			match id:
				_GroupMenuId.DUPLICATE:
					group_duplicate_requested.emit(_ctx_group_id)
				_GroupMenuId.UNGROUP:
					ungroup_requested.emit(_ctx_group_id)
		_ShapePopupMode.DUPLICATE_SHAPE:
			var only_key: String = _selected_shape_keys.keys()[0]
			var d: Dictionary = _selected_shape_keys[only_key]
			_clear_panel_selection()
			match id:
				_ShapeMenuId.DUPLICATE:
					shape_duplicate_requested.emit(int(d["kind"]), int(d["seed_id"]))
				_ShapeMenuId.DELETE:
					shape_delete_requested.emit(int(d["kind"]), int(d["seed_id"]))
				_ShapeMenuId.SELECT_VERTICES:
					shape_select_kind_requested.emit(int(d["kind"]), int(d["seed_id"]), SelectionModel.Kind.VERTEX)
				_ShapeMenuId.SELECT_EDGES:
					shape_select_kind_requested.emit(int(d["kind"]), int(d["seed_id"]), SelectionModel.Kind.EDGE)
				_ShapeMenuId.SELECT_FACES:
					shape_select_kind_requested.emit(int(d["kind"]), int(d["seed_id"]), SelectionModel.Kind.FACE)
				_ShapeMenuId.SELECT_SHAPE:
					shape_select_kind_requested.emit(int(d["kind"]), int(d["seed_id"]), SELECT_ALL)
				_ShapeMenuId.SET_OUTLINE:
					shape_set_outline_requested.emit(int(d["kind"]), int(d["seed_id"]), _shape_ctx_pos)
				_ShapeMenuId.REMOVE_OUTLINE:
					shape_remove_outline_requested.emit(int(d["kind"]), int(d["seed_id"]))
				_ShapeMenuId.EDIT_OUTLINE:
					shape_whole_edit_requested.emit(int(d["kind"]), int(d["seed_id"]), _shape_ctx_pos)


func _on_shape_row_drop(dragged_layer_id: int, dragged_kind: int, dragged_seed_id: int, target_layer_id: int, target_kind: int, target_seed_id: int, before: bool) -> void:
	if dragged_layer_id != target_layer_id:
		return
	shape_reorder_requested.emit(dragged_layer_id, dragged_kind, dragged_seed_id, target_kind, target_seed_id, before)


func _toggle_expanded(layer_id: int) -> void:
	if _expanded.get(layer_id, false):
		_expanded.erase(layer_id)
	else:
		_expanded[layer_id] = true
	_persist_state()
	refresh(_doc, _active_id, _last_sel_faces, _last_sel_edges, _last_sel_verts)


func _toggle_group_expanded(group_id: int) -> void:
	if _group_expanded.get(group_id, false):
		_group_expanded.erase(group_id)
	else:
		_group_expanded[group_id] = true
	_persist_state()
	refresh(_doc, _active_id, _last_sel_faces, _last_sel_edges, _last_sel_verts)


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
	_popup.add_separator()
	_popup.add_item("Opacity…", _MenuId.OPACITY)
	_popup.add_item("Color Tag…", _MenuId.COLOR_TAG)
	_popup.add_item("Clear Tag", _MenuId.CLEAR_TAG)
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.CLEAR_TAG), row._color_tag.a <= 0.0)
	_popup.add_separator()
	_popup.add_item("Delete Layer", _MenuId.DELETE)
	var remove_count := 1 + _doc.layers.children_of(row.layer_id).size()
	_popup.set_item_disabled(_popup.get_item_index(_MenuId.DELETE), _doc.layers.count() <= remove_count)
	_popup.position = Vector2i(screen_pos)
	_popup.popup()


func _on_popup_action(id: int) -> void:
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
		_MenuId.OPACITY:
			opacity_requested.emit(lid, _ctx_pos)
		_MenuId.COLOR_TAG:
			color_tag_requested.emit(lid, _ctx_pos)
		_MenuId.CLEAR_TAG:
			color_tag_cleared.emit(lid)
		_MenuId.DELETE:
			delete_requested.emit(lid)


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
	signal toggled_lock(on: bool)
	signal reorder_drop(dragged_id: int, target_id: int, before: bool)
	## A _ShapeRow from a DIFFERENT layer was dropped directly on this layer row (not on one of its
	## shape children) -- moves the whole shape unit onto this layer, see LayersPanel.shape_layer_drop_requested.
	signal shape_layer_drop_requested(kind: int, seed_id: int)
	signal context_requested(screen_pos: Vector2)
	signal chevron_toggled
	signal multi_toggle_requested

	const CHEVRON_X := 6.0
	const CHEVRON_W := 14.0
	const NAME_X := 24.0
	const ICON_W := 18.0
	const DOT_GAP := 6.0  # gap between the color-tag dot and the eye icon, see _dot_cx
	const DOT_R := 6.0
	enum { DROP_NONE, DROP_BEFORE, DROP_AFTER }

	var layer_id := -1
	var _visible_on := true
	var _locked := false
	var _drag_marker := DROP_NONE
	## Accent-outlines the row while a cross-layer shape drag hovers over it -- see _GroupRow's own
	## copy of this idiom for the same "move onto a different container" gesture.
	var _drop_hover := false
	var _color_tag := Color(0, 0, 0, 0)
	var _has_shapes := false
	var _shape_expanded := false
	## Extra indent (px) for a sub-layer row, one tree-depth step past a top-level layer -- see
	## LayersPanel._SUBLAYER_INDENT. 0 for a top-level row.
	var _indent := 0.0


	func setup(id: int, l_name: String, vis: bool, locked: bool, active: bool, color_tag: Color = Color(0, 0, 0, 0), has_shapes: bool = false, expanded: bool = false) -> void:
		layer_id = id
		_name = l_name
		_visible_on = vis
		_locked = locked
		_is_active = active
		_color_tag = color_tag
		_has_shapes = has_shapes
		_shape_expanded = expanded


	func set_indent(v: float) -> void:
		_indent = v


	func _name_x() -> float:
		return NAME_X + _indent


	func _font_size() -> int:
		return 15


	func _show_trash() -> bool:
		return false  # delete moved to the right-click "Delete Layer" context-menu item, 2026-08-07


	func _on_mouse_exited() -> void:
		_drag_marker = DROP_NONE
		_drop_hover = false
		super()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and (_drag_marker != DROP_NONE or _drop_hover):
			_drag_marker = DROP_NONE
			_drop_hover = false
			queue_redraw()


	func _draw_content(mid_y: float) -> void:
		tooltip_text = ""  # the row's name is already drawn in full/ellipsized -- a hover tooltip just repeats it
		if _indent > 0.0:
			_draw_tree_guide(mid_y)
		if _has_shapes:
			_draw_chevron(Vector2(CHEVRON_X + _indent, mid_y - 3.0), 3.0, _shape_expanded)
		_draw_eye(Vector2(_eye_x() + ICON_W * 0.5, mid_y), 6.0)
		_draw_lock(Vector2(_lock_x() + ICON_W * 0.5, mid_y), 6.0)
		if _color_tag.a > 0.001:
			draw_circle(Vector2(_dot_cx(), mid_y), DOT_R, _color_tag)
			draw_arc(Vector2(_dot_cx(), mid_y), DOT_R, 0.0, TAU, 16, Color(0.0, 0.0, 0.0, 0.55), 1.2)
		if _drag_marker != DROP_NONE:
			var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
			draw_rect(Rect2(_name_x() - 4.0, y, size.x - _name_x(), 2.0), ThemeProvider.COLOR_ACCENT, true)
		if _drop_hover:
			draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)


	## A sub-layer row's own connector up to its top-level parent's chevron column -- same dashed-
	## elbow idiom as _ShapeRow/_GroupRow's own copies (see the chevron-drawing precedent above for
	## why a same-file duplicate beats a shared helper across these nested classes). Always drawn to
	## the row's own full height (no "_is_last" stop-short) since a top-level layer row has no
	## sibling-run concept the way shape/group rows do.
	func _draw_tree_guide(mid_y: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := Color(t.r, t.g, t.b, 0.25)
		var x := CHEVRON_X - 4.0 + _indent * 0.5
		draw_dashed_line(Vector2(x, 0.0), Vector2(x, size.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(x, mid_y), Vector2(_name_x() - 4.0, mid_y), col, 1.0, 3.0)


	func _draw_eye(c: Vector2, r: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if _visible_on else Color(t.r, t.g, t.b, 0.35)
		if _visible_on:
			var pts := PackedVector2Array()
			for i in 17:
				var ang := float(i) / 16.0 * TAU
				pts.append(c + Vector2(cos(ang) * r, sin(ang) * r * 0.55))
			draw_polyline(pts, col, 1.4)
			draw_circle(c, r * 0.32, col)
		else:
			draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.4)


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


	func _lock_rect() -> Rect2:
		return Rect2(_lock_x(), 0.0, ICON_W, size.y)


	## The color-tag dot's own slot, left of the eye icon -- always shown when a tag is set (no
	## longer hover-gated: that used to dodge the hover-only trash glyph sharing the same spot, but
	## trash doesn't draw there anymore either way, see _draw_content).
	func _dot_cx() -> float:
		return _eye_x() - DOT_GAP - DOT_R


	func _right_reserved_w() -> float:
		return ICON_W * 2.0 + DOT_GAP + DOT_R * 2.0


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
	## right-click opens the layer actions context menu instead (checked before the left-button-only
	## eye/lock/chevron logic below).
	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _eye_rect().has_point(mb.position):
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
		if mb.ctrl_pressed or mb.shift_pressed:
			multi_toggle_requested.emit()
			return true
		return false


	## Grab-on-press, like the canvas tools: a press selects (and may become a drag).
	func _on_row_pressed() -> void:
		selected.emit()


	func _get_drag_data(at_position: Vector2) -> Variant:
		if at_position.x < _name_x() or _trash_rect().has_point(at_position) \
				or _eye_rect().has_point(at_position) or _lock_rect().has_point(at_position):
			return null  # dragging from the chevron/eye/lock glyphs shouldn't start a reorder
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
				return false  # already on this layer -- drop onto a shape/group row to reorder instead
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
			shape_layer_drop_requested.emit(int(d["kind"]), int(d["seed_id"]))
			return
		var before := at_position.y < size.y * 0.5
		_drag_marker = DROP_NONE
		queue_redraw()
		reorder_drop.emit(int(d["layer_row_id"]), layer_id, before)


## One shape child row under an expanded layer row (or an expanded Group row, one indent level
## deeper — see `_indent`): name indented one tree-depth step past its parent (chevron/name column
## only -- the eye toggle stays right-aligned at the same X as every other row, tree depth or not).
## Renameable (double-click, same PanelRow inline LineEdit as a layer
## row) and drag-to-reorder within its own layer + kind (see TopologyOps.reorder_shape -- cross-kind
## has no visual effect, so drops onto a different-kind row are rejected outright). Dragged onto a
## DIFFERENT layer's own row instead (not one of that layer's shape/group children) moves the whole
## shape unit there (see TopologyOps.move_shape_to_layer, `_Row.shape_layer_drop_requested`) -- a
## grouped shape is implicitly ungrouped by this, since a Group's members must share its layer (see
## add_to_group). Not trash-deletable -- a shape is deleted via its geometry, not this row. Ctrl/shift-click toggles this row
## into LayersPanel's local multi-select set (for grouping, see `_is_active` reused as the "multi-
## selected" highlight) instead of selecting on canvas; right-click offers "Group" once ≥2 rows are
## multi-selected (see LayersPanel._on_shape_context). Middle-click on a line (EDGE-kind) row opens
## the whole-line raw-stroke editor for every segment at once (`whole_line_edit_requested`) -- the
## Layers-panel counterpart to shift+click on canvas; a FACE-kind row ignores middle-click.
class _ShapeRow extends PanelRow:
	signal pressed
	signal hover_entered
	signal hover_exited
	signal toggled_visible(on: bool)
	## The dedicated outline-visibility eye button (angular glyph, sits between the outline swatch and
	## the shape-visibility eye) was pressed -- only ever emitted when `_has_outline` is true, see
	## `_outline_eye_rect`.
	signal toggled_outline_visible(on: bool)
	## The outline-swatch button (between the name and the outline-eye) was pressed -- opens the whole-
	## shape outline editor, screen_pos is where to anchor the popup. Only ever emitted when
	## `_has_outline` is true, see `_outline_rect`.
	signal outline_edit_requested(screen_pos: Vector2)
	signal context_requested(screen_pos: Vector2)
	signal multi_toggle_requested
	## Middle-click on a line (EDGE-kind) row -- LayersPanel routes this to the whole-line raw-stroke
	## editor (every segment at once), in contrast to middle-clicking one segment on canvas which
	## edits just that segment. Never emitted for a FACE-kind row.
	signal whole_line_edit_requested(screen_pos: Vector2)
	## dragged_layer_id/kind/seed_id describe the row that was picked up; target_kind/seed_id are
	## this row's own -- LayersPanel resolves `before` into an actual reorder from these.
	signal reorder_drop(dragged_layer_id: int, dragged_kind: int, dragged_seed_id: int, target_layer_id: int, target_kind: int, target_seed_id: int, before: bool)
	## A shape row was dropped onto THIS row while this row is itself a Group member (`_member_group_id
	## != -1`, see `set_member_of_group`) -- dropping "inside" a group, between/onto its existing
	## members, joins the SAME group as if it had been dropped on the Group's own header row instead
	## (see `_GroupRow.member_drop_requested`) rather than reordering, since `add_to_group` has no
	## position concept. kind/seed_id are the DRAGGED row's own.
	signal group_member_drop_requested(kind: int, seed_id: int)

	const EYE_W := 16.0
	const OUTLINE_W := 48.0  # outline-swatch button (opens the outline editor), sits left of the outline-eye
	const OUTLINE_GAP := 4.0
	const NAME_X := 40.0
	const _TREE_GUIDE_X0 := 12.0  # guide-line X for an indent-0 (top-level) row; a Group member's own indent shifts it right by exactly its indent, see _draw_tree_guide
	enum { DROP_NONE, DROP_BEFORE, DROP_AFTER }

	var layer_id := -1
	var kind := -1
	var seed_id := -1
	var _visible_on := true
	var _has_outline := false
	var _outline_on := true
	var _outline_color := Color.WHITE
	var _outline_width := 1.0
	var _drag_marker := DROP_NONE
	var _indent := 0.0
	var _is_last := true
	## -1 for a top-level row; the owning Group's id for a member row (one level indented) -- see
	## `group_member_drop_requested`.
	var _member_group_id := -1


	## `selected` drives the base PanelRow "active" bg highlight -- true if this shape mirrors the
	## canvas SelectionModel (owns a currently-selected element) OR is part of the Layers panel's own
	## persistent multi-select (LayersPanel._selected_shape_keys) -- see CLAUDE.md "Layers panel
	## drives handle visibility, not selection". `has_outline`/`outline_hidden`/`outline_color`/
	## `outline_width` (see TopologyOps.shape_outline_info) drive the outline-swatch (opens the
	## editor) and the outline-eye button (toggles visibility) -- `has_outline` false (no real
	## stroke to show) leaves both blank and inert.
	func setup(p_layer_id: int, p_kind: int, p_seed_id: int, p_name: String, hidden: bool, selected: bool = false,
			has_outline: bool = false, outline_hidden: bool = false, outline_color: Color = Color.WHITE, outline_width: float = 1.0) -> void:
		layer_id = p_layer_id
		kind = p_kind
		seed_id = p_seed_id
		_name = p_name
		_visible_on = not hidden
		_is_active = selected
		_has_outline = has_outline
		_outline_on = not outline_hidden
		_outline_color = outline_color
		_outline_width = outline_width


	## Extra indent (px) for a row nested one level deeper than usual (a Group's member lines).
	func set_indent(v: float) -> void:
		_indent = v


	## Marks this row as a member of Group `id` -- switches `_can_drop_data`/`_drop_data` from
	## sibling-reorder semantics to "join this same group" (see `group_member_drop_requested`).
	func set_member_of_group(id: int) -> void:
		_member_group_id = id


	## Whether this is the last row at its own sibling level (last top-level shape/group under the
	## layer, or last member under a Group) -- stops its tree-guide line at its own midpoint instead
	## of running its full height, see _draw_tree_guide.
	func set_is_last(v: bool) -> void:
		_is_last = v


	## Right-aligned, same X regardless of tree depth -- only the name/chevron column indents.
	func _eye_x() -> float:
		return size.x - TRASH_MARGIN - EYE_W


	## Dedicated outline-visibility toggle (angular eye glyph) -- sits just left of the shape-
	## visibility eye.
	func _outline_eye_x() -> float:
		return _eye_x() - OUTLINE_GAP - EYE_W


	## Sits in the gap between the name and the outline-eye -- reserved via _right_reserved_w() below
	## so the name's own ellipsis math never overlaps it.
	func _outline_x() -> float:
		return _outline_eye_x() - OUTLINE_GAP - OUTLINE_W


	func _right_reserved_w() -> float:
		return OUTLINE_W + OUTLINE_GAP + EYE_W + OUTLINE_GAP


	func _name_x() -> float:
		return NAME_X + _indent


	func _font_size() -> int:
		return 15


	func _show_trash() -> bool:
		return false


	func _on_mouse_exited() -> void:
		_drag_marker = DROP_NONE
		super()
		hover_exited.emit()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _drag_marker != DROP_NONE:
			_drag_marker = DROP_NONE
			queue_redraw()


	func _draw_content(mid_y: float) -> void:
		tooltip_text = ""  # the row's name is already drawn in full/ellipsized -- a hover tooltip just repeats it
		_draw_tree_guide(mid_y)
		_draw_outline_toggle(Vector2(_outline_x() + OUTLINE_W * 0.5, mid_y), 18.0)
		if _has_outline:
			_draw_eye_angular(Vector2(_outline_eye_x() + EYE_W * 0.5, mid_y), 6.0, _outline_on)
		_draw_eye(Vector2(_eye_x() + EYE_W * 0.5, mid_y), 6.0, _visible_on)
		if _drag_marker != DROP_NONE:
			var y := 0.0 if _drag_marker == DROP_BEFORE else size.y - 2.0
			draw_rect(Rect2(_name_x() - 4.0, y, size.x - _name_x(), 2.0), ThemeProvider.COLOR_ACCENT, true)


	## Dashed "elbow" connecting this row up to its parent column (the layer's own chevron for a
	## top-level row, or the owning Group's chevron for a member row, one level further right --
	## `_indent` already encodes which) -- copied across _ShapeRow/_GroupRow (same duplicate-glyph-
	## code precedent as _draw_eye above). `_is_last` stops the vertical stroke at this row's own
	## midpoint instead of running its full height, so a run of siblings reads as one continuous line
	## down to (but not past) the last one.
	func _draw_tree_guide(mid_y: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := Color(t.r, t.g, t.b, 0.25)
		var x := _TREE_GUIDE_X0 + _indent
		draw_dashed_line(Vector2(x, 0.0), Vector2(x, mid_y if _is_last else size.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(x, mid_y), Vector2(_name_x() - 4.0, mid_y), col, 1.0, 3.0)


	## Same shape as _Row._draw_eye (copied, not shared -- these are separate nested classes; see
	## the chevron-drawing precedent on _Row for why a same-file duplicate beats a shared helper here).
	func _draw_eye(c: Vector2, r: float, on: bool) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if on else Color(t.r, t.g, t.b, 0.35)
		if on:
			var pts := PackedVector2Array()
			for i in 17:
				var ang := float(i) / 16.0 * TAU
				pts.append(c + Vector2(cos(ang) * r, sin(ang) * r * 0.55))
			draw_polyline(pts, col, 1.4)
			draw_circle(c, r * 0.32, col)
		else:
			draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.4)


	## The dedicated outline-visibility toggle's glyph -- an angular (straight-edged) eye, deliberately
	## distinct from _draw_eye's rounded shape-visibility glyph so the two buttons read as different
	## actions at a glance. Same on/off/dim convention as _draw_eye otherwise.
	func _draw_eye_angular(c: Vector2, r: float, on: bool) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if on else Color(t.r, t.g, t.b, 0.35)
		if on:
			var pts := PackedVector2Array([
				c + Vector2(-r, 0.0), c + Vector2(0.0, -r * 0.6), c + Vector2(r, 0.0),
				c + Vector2(0.0, r * 0.6), c + Vector2(-r, 0.0)])
			draw_polyline(pts, col, 1.4)
			var s := r * 0.3
			draw_rect(Rect2(c.x - s, c.y - s, s * 2.0, s * 2.0), col, true)
		else:
			draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.4)


	## A short line sample at the shape's own resolved stroke color/width -- same "swatch shows the
	## real render" idiom as OutlinePanel's own style-row previews. Clicking it opens the whole-shape
	## outline editor (see `outline_edit_requested`); visibility is the separate outline-eye button's
	## job, this only dims (not hides) to reflect the current on/off state. Blank -- no glyph, no hit
	## target -- when the shape has no outline to edit (see `_has_outline`, TopologyOps.shape_outline_info).
	func _draw_outline_toggle(c: Vector2, r: float) -> void:
		if not _has_outline:
			return
		var col := _outline_color
		if not _outline_on:
			col = Color(col.r, col.g, col.b, col.a * 0.35)
		draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, clampf(_outline_width * 6.0, 1.5, 10.0))


	func _outline_rect() -> Rect2:
		return Rect2(_outline_x(), 0.0, OUTLINE_W, size.y)


	func _outline_eye_rect() -> Rect2:
		return Rect2(_outline_eye_x(), 0.0, EYE_W, size.y)


	func _eye_rect() -> Rect2:
		return Rect2(_eye_x(), 0.0, EYE_W, size.y)


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index == MOUSE_BUTTON_MIDDLE:
			if kind == SelectionModel.Kind.EDGE:
				whole_line_edit_requested.emit(get_screen_position() + mb.position)
				return true
			return false
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _eye_rect().has_point(mb.position):
			_visible_on = not _visible_on
			toggled_visible.emit(_visible_on)
			queue_redraw()
			return true
		if _has_outline and _outline_eye_rect().has_point(mb.position):
			_outline_on = not _outline_on
			toggled_outline_visible.emit(_outline_on)
			queue_redraw()
			return true
		if _has_outline and _outline_rect().has_point(mb.position):
			outline_edit_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.ctrl_pressed or mb.shift_pressed:
			multi_toggle_requested.emit()
			return true
		return false


	func _on_row_pressed() -> void:
		DebugLog.line("[layers] shape row pressed kind=%d seed=%d" % [kind, seed_id])
		pressed.emit()


	func _on_mouse_entered() -> void:
		super()
		hover_entered.emit()


	func _get_drag_data(at_position: Vector2) -> Variant:
		if at_position.x < _name_x() or _eye_rect().has_point(at_position) or \
				(_has_outline and (_outline_rect().has_point(at_position) or _outline_eye_rect().has_point(at_position))):
			DebugLog.line("[layers] drag_data refused (eye/outline/left-of-name) kind=%d seed=%d" % [kind, seed_id])
			return null  # dragging from the eye/outline glyph shouldn't start a reorder
		var preview := Label.new()
		preview.text = _name
		preview.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
		set_drag_preview(preview)
		DebugLog.line("[layers] drag_data started kind=%d seed=%d" % [kind, seed_id])
		return {"shape_row": true, "layer_id": layer_id, "kind": kind, "seed_id": seed_id}


	func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
		if not (data is Dictionary) or not (data as Dictionary).has("shape_row"):
			return false
		var d := data as Dictionary
		if int(d["layer_id"]) != layer_id:
			return false
		if _member_group_id != -1:
			# Group-join semantics (see group_member_drop_requested): any kind, no reorder marker --
			# add_to_group has no position concept, so this just mirrors the Group header's own accept.
			# FACE and EDGE ids are independent counters, so comparing raw seed_id across kinds (the
			# reorder path's same-row guard below) would misfire on a coincidental collision -- kind
			# must match too before treating this as "dropped onto itself".
			if int(d["kind"]) == kind and int(d["seed_id"]) == seed_id:
				return false
			return true
		if int(d["seed_id"]) == seed_id:
			return false
		if int(d["kind"]) != kind:
			return false  # different kind -- no reorder op maps onto this, see reorder_shape
		_drag_marker = DROP_BEFORE if at_position.y < size.y * 0.5 else DROP_AFTER
		queue_redraw()
		return true


	func _drop_data(at_position: Vector2, data: Variant) -> void:
		var d := data as Dictionary
		if _member_group_id != -1:
			DebugLog.line("[layers] shape row group-join drop_data kind=%d seed=%d -> group=%d (via member seed=%d)" % [int(d["kind"]), int(d["seed_id"]), _member_group_id, seed_id])
			group_member_drop_requested.emit(int(d["kind"]), int(d["seed_id"]))
			return
		var before := at_position.y < size.y * 0.5
		_drag_marker = DROP_NONE
		queue_redraw()
		DebugLog.line("[layers] shape row REORDER drop_data dragged_seed=%d -> target_seed=%d before=%s" % [int(d["seed_id"]), seed_id, before])
		reorder_drop.emit(int(d["layer_id"]), int(d["kind"]), int(d["seed_id"]), layer_id, kind, seed_id, before)


## One Group row -- a layer child sibling to a shape row, grouping multiple shapes (FACE and/or
## EDGE, see TopologyOps.create_group). Chevron expands to list its member _ShapeRows (one indent
## level deeper, see LayersPanel._GROUP_MEMBER_INDENT); eye toggle cascades hidden to every member
## (TopologyOps.set_group_hidden); lock toggle gates Picker hit-testing for every member the same
## way a locked layer does (own stored field, GroupData.locked -- not derived from members, see
## GroupData's own doc comment); renameable like any other row; not trash-deletable -- right-click
## offers "Duplicate" (TopologyOps.duplicate_group, an offset copy as a brand-new Group) and
## "Ungroup" (dissolves it, leaving the members untouched) instead. Also a drop target: dragging a
## _ShapeRow (top-level, or another Group's member) onto this row joins/moves it into this Group
## (`member_drop_requested` -> LayersPanel.shape_group_join_requested -> TopologyOps.add_to_group) --
## same-layer only, accent-outlined while a valid drag hovers (`_drop_hover`). This row itself isn't
## a drag source (no _get_drag_data override) -- a whole Group can't be dragged into another Group.
class _GroupRow extends PanelRow:
	signal pressed
	signal toggled_visible(on: bool)
	signal toggled_lock(on: bool)
	signal chevron_toggled
	signal context_requested(screen_pos: Vector2)
	signal multi_toggle_requested
	## A _ShapeRow (top-level or another Group's member) was dropped onto this row -- kind/seed_id are
	## the DRAGGED shape's own; this row's own `group_id` is already known to the LayersPanel wiring
	## it up, so it's not carried in the signal (same idiom `pressed`/`multi_toggle_requested` use).
	signal member_drop_requested(kind: int, seed_id: int)

	const EYE_W := 16.0
	const CHEVRON_X := 22.0
	const CHEVRON_W := 14.0
	const NAME_X := 40.0
	const _TREE_GUIDE_X0 := 12.0  # see _ShapeRow's own copy of this constant

	var layer_id := -1
	var group_id := -1
	var _visible_on := true
	var _locked := false
	var _expanded := false
	var _drop_hover := false
	var _is_last := true
	## Extra indent (px) when this Group lives on a sub-layer rather than a top-level layer -- see
	## LayersPanel._SUBLAYER_INDENT. 0 for a Group on a top-level layer.
	var _indent := 0.0


	func setup(p_layer_id: int, p_group_id: int, p_name: String, hidden: bool, locked: bool, expanded: bool, selected: bool = false) -> void:
		layer_id = p_layer_id
		group_id = p_group_id
		_name = p_name
		_visible_on = not hidden
		_locked = locked
		_expanded = expanded
		_is_active = selected


	## Whether this is the last top-level row under the layer -- see _ShapeRow.set_is_last.
	func set_is_last(v: bool) -> void:
		_is_last = v


	func set_indent(v: float) -> void:
		_indent = v


	func _name_x() -> float:
		return NAME_X + _indent


	func _font_size() -> int:
		return 15


	func _show_trash() -> bool:
		return false


	func _right_reserved_w() -> float:
		return EYE_W * 2.0


	func _draw_content(mid_y: float) -> void:
		tooltip_text = ""  # the row's name is already drawn in full/ellipsized -- a hover tooltip just repeats it
		_draw_tree_guide(mid_y)
		_draw_chevron(Vector2(CHEVRON_X + _indent, mid_y - 3.0), 3.0, _expanded)
		_draw_eye(Vector2(_eye_x() + EYE_W * 0.5, mid_y), 6.0)
		_draw_lock(Vector2(_lock_x() + EYE_W * 0.5, mid_y), 6.0)
		if _drop_hover:
			draw_rect(Rect2(Vector2.ZERO, size), ThemeProvider.COLOR_ACCENT, false, 2.0)


	## Copied from _ShapeRow._draw_tree_guide (same duplicate-glyph-code precedent as _draw_eye
	## above).
	func _draw_tree_guide(mid_y: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := Color(t.r, t.g, t.b, 0.25)
		var x := _TREE_GUIDE_X0 + _indent
		draw_dashed_line(Vector2(x, 0.0), Vector2(x, mid_y if _is_last else size.y), col, 1.0, 3.0)
		draw_dashed_line(Vector2(x, mid_y), Vector2(CHEVRON_X - 4.0 + _indent, mid_y), col, 1.0, 3.0)


	## Copied from _Row/_ShapeRow (see the chevron-drawing precedent on _Row for why a same-file
	## duplicate beats a shared helper across these nested classes).
	func _draw_eye(c: Vector2, r: float) -> void:
		var t := ThemeProvider.COLOR_TEXT
		var col := t if _visible_on else Color(t.r, t.g, t.b, 0.35)
		if _visible_on:
			var pts := PackedVector2Array()
			for i in 17:
				var ang := float(i) / 16.0 * TAU
				pts.append(c + Vector2(cos(ang) * r, sin(ang) * r * 0.55))
			draw_polyline(pts, col, 1.4)
			draw_circle(c, r * 0.32, col)
		else:
			draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 1.4)


	## Copied from _Row._draw_lock (same duplicate-glyph-code precedent as _draw_eye above).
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


	## Eye/lock sit right-aligned, just before the row's right edge (no trash slot to sit left of,
	## unlike _Row) -- eye first, lock closest to the edge, same left-to-right order as _Row.
	func _eye_x() -> float:
		return size.x - TRASH_MARGIN - EYE_W * 2.0


	func _lock_x() -> float:
		return size.x - TRASH_MARGIN - EYE_W


	func _eye_rect() -> Rect2:
		return Rect2(_eye_x(), 0.0, EYE_W, size.y)


	func _lock_rect() -> Rect2:
		return Rect2(_lock_x(), 0.0, EYE_W, size.y)


	func _chevron_rect() -> Rect2:
		return Rect2(CHEVRON_X - 4.0 + _indent, 0.0, CHEVRON_W, size.y)


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			context_requested.emit(get_screen_position() + mb.position)
			return true
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _eye_rect().has_point(mb.position):
			_visible_on = not _visible_on
			toggled_visible.emit(_visible_on)
			queue_redraw()
			return true
		if _lock_rect().has_point(mb.position):
			_locked = not _locked
			toggled_lock.emit(_locked)
			queue_redraw()
			return true
		if _chevron_rect().has_point(mb.position):
			chevron_toggled.emit()
			return true
		if mb.ctrl_pressed or mb.shift_pressed:
			multi_toggle_requested.emit()
			return true
		return false


	func _on_row_pressed() -> void:
		pressed.emit()


	func _on_mouse_exited() -> void:
		_drop_hover = false
		super()


	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_END and _drop_hover:
			_drop_hover = false
			queue_redraw()


	## Accepts a dropped _ShapeRow (top-level or another Group's member) on the same layer -- adding
	## it to (or, if it already belongs to a different Group, moving it into) this Group. See
	## TopologyOps.add_to_group. Rejects a different-layer drop the same way _ShapeRow's own
	## _can_drop_data does for reorder.
	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		if not (data is Dictionary) or not (data as Dictionary).has("shape_row"):
			_drop_hover = false
			return false
		var d := data as Dictionary
		if int(d["layer_id"]) != layer_id:
			DebugLog.line("[layers] group can_drop rejected: layer mismatch drag_layer=%d group_layer=%d" % [int(d["layer_id"]), layer_id])
			_drop_hover = false
			return false
		if not _drop_hover:
			DebugLog.line("[layers] group can_drop ACCEPTED group=%d seed=%d" % [group_id, int(d["seed_id"])])
		_drop_hover = true
		queue_redraw()
		return true


	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		_drop_hover = false
		queue_redraw()
		var d := data as Dictionary
		DebugLog.line("[layers] group drop_data kind=%d seed=%d -> group=%d" % [int(d["kind"]), int(d["seed_id"]), group_id])
		member_drop_requested.emit(int(d["kind"]), int(d["seed_id"]))
