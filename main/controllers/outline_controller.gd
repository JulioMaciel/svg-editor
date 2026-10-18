class_name OutlineController
extends Node
## Outline mode and its dock page (.claude/docs/OUTLINE.md): a SELECT-ONLY Edit mode whose page has two faces
## sharing one Shape | Layer switch -- the pick unit (`EditTool.unit()`). The page is open exactly while the mode
## is active (`sync_mode`). Owns `scope`, the mode / page lifecycle, the middle-click layer climb and the two faces
## (`ShapeOutlineFace`, `LayerOutlineFace`); the shell wires every `signal` below and calls the hub hooks
## (`sync_mode`, `on_selection_changed`, `sync_panel`, `queue_replan`, ...) in its own fixed order.

signal page_opening(panel: Control)  ## the dock holds one page: the shell closes the sibling op pages
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)
signal active_layer_requested(layer_id: int)  ## the shell's `_set_active_layer`, called synchronously
signal layers_refresh_requested
signal layers_deferred_refresh_requested  ## a badge click arrives mid-press on a row: never free the rows under it
signal tool_ui_refresh_requested
signal outline_tool_requested  ## the Outline mode button, as if clicked
signal dirtied

const CLIMB_TOL_PX := 6.0  ## a second middle-click within this many screen px of the first continues the climb

var scope: int = OutlineScopeSwitch.Scope.SHAPE  ## which face shows and what Outline mode picks (shapes | layers)
var op: OpScope
var shape_face: ShapeOutlineFace
var layer_face: LayerOutlineFace
var _ctx: ToolContext
var _climb_at := Vector2.ZERO  ## where the last climb click landed
var _climb_layer := -1  ## the layer it selected (-1 = no climb running)
var _climb_faces: Array[int] = []  ## and the face selection it left: the same spot with that selection still in place goes UP


## Builds both faces' panels into the dock. The sticky outline / Line defaults are seeded BEFORE the Shape face, which
## reads them. Must run after `op.tools` exists only for the hooks below, not for the build itself.
func attach_ui(dock: ContextDock, ctx: ToolContext, op_scope: OpScope) -> void:
	_ctx = ctx
	op = op_scope
	shape_face = ShapeOutlineFace.new(self, ctx)
	layer_face = LayerOutlineFace.new(self, ctx)
	layer_face.attach_ui(dock)
	_seed_defaults()
	shape_face.attach_ui(dock)


func _seed_defaults() -> void:
	var s := SettingsKeys.SECTION_UI
	_ctx.outline_default_width = float(Settings.get_int(s, SettingsKeys.UI_OUTLINE_DEFAULT_WIDTH_MILLI, SettingsKeys.DEFAULT_OUTLINE_DEFAULT_WIDTH_MILLI)) / 1000.0
	_ctx.outline_default_align = Settings.get_int(s, SettingsKeys.UI_OUTLINE_DEFAULT_ALIGN, SettingsKeys.DEFAULT_OUTLINE_DEFAULT_ALIGN)
	_ctx.outline_default_join = Settings.get_int(s, SettingsKeys.UI_OUTLINE_DEFAULT_JOIN, SettingsKeys.DEFAULT_OUTLINE_DEFAULT_JOIN)
	_ctx.outline_default_color = Settings.get_color(s, SettingsKeys.UI_OUTLINE_DEFAULT_COLOR, SettingsKeys.DEFAULT_OUTLINE_DEFAULT_COLOR)
	_ctx.line_default_width = float(Settings.get_int(s, SettingsKeys.UI_LINE_DEFAULT_WIDTH_MILLI, SettingsKeys.DEFAULT_LINE_DEFAULT_WIDTH_MILLI)) / 1000.0
	_ctx.line_default_join = Settings.get_int(s, SettingsKeys.UI_LINE_DEFAULT_JOIN, SettingsKeys.DEFAULT_LINE_DEFAULT_JOIN)
	_ctx.line_default_cap = Settings.get_int(s, SettingsKeys.UI_LINE_DEFAULT_CAP, SettingsKeys.DEFAULT_LINE_DEFAULT_CAP)
	_ctx.line_default_color = Settings.get_color(s, SettingsKeys.UI_LINE_DEFAULT_COLOR, SettingsKeys.DEFAULT_LINE_DEFAULT_COLOR)


## The Layers panel's outline requests (badge, menus): the shell hands over the panel, the controller owns the wiring.
func connect_layers(layers: LayersPanel) -> void:
	layers.shape_outline_requested.connect(shape_face.on_shape_outline_requested)
	layers.shapes_outline_requested.connect(shape_face.on_shapes_outline)
	layers.layer_outline_settings_requested.connect(show_on_layer)
	layers.layers_outline_add_requested.connect(layer_face.on_layers_add_requested)
	layers.layers_outline_paste_requested.connect(layer_face.on_layers_paste_requested)
	layers.shape_layer_outline_excluded_requested.connect(layer_face.on_shape_excluded_requested)
	layers.shapes_layer_outline_excluded_requested.connect(layer_face.on_shapes_excluded)


# --- Mode and page -------------------------------------------------------------------------------------------


## Whether the Outline page is showing, on either face.
func is_open() -> bool:
	if shape_face == null:
		return false
	return (shape_face.panel != null and shape_face.panel.visible) or (layer_face.panel != null and layer_face.panel.visible)


## Whether the Edit tool is in Outline mode (the Mode bar's button), whichever pick unit it resolves to.
func in_mode() -> bool:
	return op.tools.in_outline_mode()


## The page follows the mode: opens it (the other op pages make room) on the face `scope` names when the mode is
## entered, closes it when the mode is left. Called from `_refresh_tool_ui`, so every way of changing the mode lands here.
func sync_mode() -> void:
	var doc := _ctx.doc
	var want := in_mode() and doc != null and not doc.is_svg()
	if want:
		op.tools.set_outline_layers(scope == OutlineScopeSwitch.Scope.LAYER)
	if want and not is_open():
		page_opening.emit(shape_face.panel)
		show_face()
		shape_face.log_line("open")
	elif not want and is_open():
		close()


## Another page takes the dock (`_close_op_pages(keep)`): Outline mode ends with the page.
func on_page_opening(keep: Control) -> void:
	if shape_face == null:
		return
	if keep != shape_face.panel and keep != layer_face.panel and is_open():
		leave_mode()


## Leaves Outline mode for Shape mode (the page's X, Esc on the Layer face, another op page opening): the page closes with it.
func leave_mode() -> void:
	if in_mode():
		op.tools.set_edit_mode(EditTool.Mode.SHAPE)
	elif is_open():
		close()


## Makes `new_scope` the Outline's scope and pick unit; while the page is open the other face takes over (the Layer
## face's draft, ghost and colour popup are cancelled, the Shape face's live edit is flushed). `how` ("manual" the
## user's flip, "request" a badge / menu) is the log line's.
func set_scope(new_scope: int, how: String) -> void:
	var changed := new_scope != scope
	scope = new_scope
	op.tools.set_outline_layers(new_scope == OutlineScopeSwitch.Scope.LAYER)
	if changed:
		DebugLog.line("[outline] scope=%s %s" % ["layer" if new_scope == OutlineScopeSwitch.Scope.LAYER else "shape", how])
	sync_switches()
	if is_open():
		show_face()
	if changed:
		tool_ui_refresh_requested.emit()  # the pick unit changed: everything keyed on the edit unit re-reads it


## The Shape | Layer switch was flipped by the user (either face's).
func on_scope_picked(new_scope: int) -> void:
	set_scope(new_scope, "manual")


## Keeps the Shape | Layer switch of BOTH faces on the current scope (silent).
func sync_switches() -> void:
	if shape_face.panel != null:
		shape_face.panel.scope_switch().set_scope(scope)
	if layer_face.panel != null:
		layer_face.panel.scope_switch().set_scope(scope)


## Shows the face `scope` names and hides the other.
func show_face() -> void:
	sync_switches()
	if scope == OutlineScopeSwitch.Scope.LAYER:
		layer_face.open(_ctx.active_layer)
		return
	shape_face.show_face()
	layer_face.close()


## What opening the Layer face means for the Outline as a whole: it is the scope (and the pick unit), the other face is hidden.
func enter_layer_face() -> void:
	scope = OutlineScopeSwitch.Scope.LAYER
	op.tools.set_outline_layers(true)
	sync_switches()
	shape_face.hide_face()


## Opens the Outline on the Layer face for `layer_id`: the layer row's badge and its menu's "Layer Outline..." land
## here. The layer becomes the active one first (the page, the status bar and the Layers highlight always agree on one
## layer); the mode is entered if it was not active, and the face wraps that LAYER, never the selection.
func show_on_layer(layer_id: int) -> void:
	var doc := _ctx.doc
	if doc == null or doc.is_svg() or doc.layers.get_layer(layer_id) == null:
		return
	if _ctx.active_layer != layer_id:
		active_layer_requested.emit(layer_id)
		layers_deferred_refresh_requested.emit()
	if scope != OutlineScopeSwitch.Scope.LAYER:
		DebugLog.line("[outline] scope=layer request")
	scope = OutlineScopeSwitch.Scope.LAYER
	op.tools.set_outline_layers(true)
	sync_switches()
	if in_mode():
		layer_face.open(layer_id)
		tool_ui_refresh_requested.emit()
	else:
		outline_tool_requested.emit()  # the mode opens the face on the active layer


## Closes the Outline page whichever face is showing (the Shape face flushes its live edit, the Layer face cancels its
## draft). It does not touch the mode: `leave_mode` does, and `sync_mode` closes the page when the mode ends.
func close() -> void:
	shape_face.hide_face()
	layer_face.close()


## The page's X: closing the page ends the mode.
func on_close_requested() -> void:
	DebugLog.line("[outline] close")
	leave_mode()


# --- Shell hub hooks -----------------------------------------------------------------------------------------


## `_refresh_for_document`: FIRST, so `_set_active_layer` below cannot retarget the face across a document swap.
func on_document_swapping() -> void:
	layer_face.close()


## `_apply_document_kind`: a live drag is abandoned (not committed) as the document is swapped; the page acts on grid
## faces, meaningless on an SVG doc; a new document starts on the Shape face.
func on_document_kind_changed() -> void:
	shape_face.edit.cancel()
	close()
	scope = OutlineScopeSwitch.Scope.SHAPE
	op.tools.set_outline_layers(false)
	sync_switches()


## Esc: the Layer face reverts its draft (the mode stays; a second Esc falls through).
func handle_escape() -> bool:
	if layer_face.panel != null and layer_face.panel.visible and layer_face.has_edits():
		layer_face.on_cancel()
		return true
	return false


## Undo / redo replaces the document under a live drag and an open draft.
func cancel_live_edit() -> void:
	shape_face.edit.cancel()


func close_layer_face_for_restore() -> void:
	if layer_face.panel != null and layer_face.panel.visible:
		layer_face.close()  # the draft, its plan and the ghost all describe a document that just changed
		layer_face.reopen.call_deferred()  # Outline mode keeps its face: re-opened once the history entry has landed


func refresh_wrap_count() -> void:
	if layer_face != null:
		layer_face.refresh_wrap_count()


func on_selection_changed() -> void:
	shape_face.resync_edit()
	shape_face.sync_panel()
	follow_selected_layer()


func sync_panel() -> void:
	if shape_face != null:
		shape_face.sync_panel()


func queue_replan() -> void:
	if layer_face != null and layer_face.panel != null and layer_face.panel.visible:
		layer_face.queue_replan()  # the art under the draft changed: the cached plan and the ghost are stale


func follow_active_layer() -> void:
	if layer_face != null:
		layer_face.follow_active_layer()


## Outline mode on its Layer scope: a canvas pick of a layer (the pick unit selects the layer's whole art) makes that
## layer the active one, so the Layer face edits it and follows. Art of several layers, or nothing, leaves it alone.
func follow_selected_layer() -> void:
	var doc := _ctx.doc
	if doc == null or not in_mode() or scope != OutlineScopeSwitch.Scope.LAYER:
		return
	var layer := -1
	for fid in _ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if layer != -1 and f.layer != layer:
			return
		layer = f.layer
	for lid in _ctx.selection.of_kind(SelectionModel.Kind.LINE):
		var ln := doc.lines.get_line(lid)
		if ln == null:
			continue
		if layer != -1 and ln.layer != layer:
			return
		layer = ln.layer
	if layer != -1 and layer != _ctx.active_layer and doc.layers.has(layer):
		active_layer_requested.emit(layer)


## Outline mode's middle-click: selects the LAYER of the shape under the cursor (the Layer scope's pick: the face flips
## to the Layer face and the layer becomes the active one); a second click on the same spot, with that selection still
## in place, climbs to the parent layer and selects it with its sub-layers; at the top it stays. Moving the cursor or
## any other selection starts over from the shape's own layer. Layers nest one level deep, so a climb is at most two
## steps. `pick` is the shell's hide-pick (the shape or Line under the cursor).
func climb(at: Vector2, pick: Callable) -> void:
	var doc := _ctx.doc
	if doc == null or doc.is_svg():
		return
	var up := _climb_layer != -1 and at.distance_to(_climb_at) <= CLIMB_TOL_PX and _ctx.active_layer == _climb_layer \
		and _ctx.selection.of_kind(SelectionModel.Kind.FACE) == _climb_faces
	var layer := -1
	if up:
		var current := doc.layers.get_layer(_climb_layer)
		if current == null or current.parent_id == -1:
			return  # already at the top: it stays
		layer = current.parent_id
	else:
		var hit: Dictionary = pick.call()
		if hit["kind"] == Picker.NONE:
			return
		layer = TopologyQueries.layer_of(doc, hit["kind"], hit["id"])
		if not doc.layers.has(layer):
			return
	var comp := TopologyQueries.layer_tree_component(doc, layer) if up else TopologyQueries.layer_component(doc, layer)
	active_layer_requested.emit(layer)
	if scope != OutlineScopeSwitch.Scope.LAYER:
		set_scope(OutlineScopeSwitch.Scope.LAYER, "request")  # flips the face and the pick unit
	_ctx.selection.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["faces"]), PackedInt32Array())
	_climb_at = at
	_climb_layer = layer
	_climb_faces = _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	DebugLog.line("[outline] pick layer L%d%s" % [layer, " (up)" if up else ""])
