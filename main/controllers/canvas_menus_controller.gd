class_name CanvasMenusController
extends Node
## Canvas gestures that open a menu or act on the cursor's shape (.claude/docs/LAYERS_PANEL.md "Canvas middle-click hides"):
## the right-click arrange menus (Face/Shape: Copy + z-order + "Move to Layer"; Layer: the whole layer's z-order), the plain
## middle-click hide and the Alt+middle-click eyedrop. Reads the document through `ToolContext` at call time.

signal dirtied
signal action_requested(action: StringName)  ## an arrange-menu pick -> the shell's `_dispatch` table (the keys' handlers)
signal color_picked(color: Color)  ## the eyedrop's fill -> the Paint column swatch

## Arrange-menu item order (index = PopupMenu item id) -> ShortcutActions id.
const ARRANGE_ACTIONS: Array[StringName] = [
	ShortcutActions.SEL_COPY,
	ShortcutActions.SEL_BRING_TO_FRONT, ShortcutActions.SEL_BRING_FORWARD,
	ShortcutActions.SEL_SEND_BACKWARD, ShortcutActions.SEL_SEND_TO_BACK,
	ShortcutActions.SEL_MAKE_HOLE, ShortcutActions.SEL_RELEASE_HOLE,
]
## The "Move to Layer" submenu's parent item: outside ARRANGE_ACTIONS' index range, its pick reports on `_canvas_move_menu`.
const MOVE_TO_LAYER := 1000
## Layer-mode menu item order -> the matching `TopologyOps` layer z-order op. Menu-only: no keyboard binding to share.
const LAYER_LABELS: Array[String] = [
	"Bring Layer to Front", "Bring Layer Forward", "Send Layer Backward", "Send Layer to Back",
]

var tools: ToolController  ## set by the shell's `_setup_tools`

var _ctx: ToolContext
var _svc: LayersService
var _shortcuts: ShortcutMap
var _arrange_menu: PopupMenu
var _canvas_move_menu: PopupMenu  # the arrange menu's submenu: item id = layer id (`LayerMenu`)
var _layer_arrange_menu: PopupMenu


func attach_ui(ctx: ToolContext, svc: LayersService, shortcuts: ShortcutMap) -> void:
	_ctx = ctx
	_svc = svc
	_shortcuts = shortcuts
	_arrange_menu = PopupMenu.new()
	add_child(_arrange_menu)
	_arrange_menu.id_pressed.connect(_on_arrange_menu_action)
	_canvas_move_menu = PopupMenu.new()
	_canvas_move_menu.id_pressed.connect(_on_canvas_move_menu_action)
	_arrange_menu.add_child(_canvas_move_menu)
	_layer_arrange_menu = PopupMenu.new()
	add_child(_layer_arrange_menu)
	for i in LAYER_LABELS.size():
		_layer_arrange_menu.add_item(LAYER_LABELS[i], i)
	_layer_arrange_menu.id_pressed.connect(_on_layer_arrange_menu_action)


## Right-click: Layer mode opens the layer menu, Face / Shape mode the arrange menu (Vertex / Edge / Curve keep their own
## right-click meaning; Outline mode only selects). A hit not yet selected is selected first (Shape expands to its component).
func on_secondary(_cell: Vector2i) -> void:
	if tools.active_id() != ToolController.Id.EDIT or tools.in_outline_mode():
		return
	var mode := tools.edit_mode()
	if mode == EditTool.Mode.LAYER:
		_open_layer_arrange_menu()
		return
	if mode != EditTool.Mode.FACE and mode != EditTool.Mode.SHAPE:
		return
	var selection := _ctx.selection
	var hit := _ctx.canvas.pick_at_cursor_mode(mode)
	if hit["kind"] == Picker.NONE:
		return
	if not selection.has(hit["kind"], hit["id"]):
		tools.edit_tool().ensure_selected(hit["kind"], hit["id"])
	if selection.of_kind(SelectionModel.Kind.FACE).is_empty() and selection.of_kind(SelectionModel.Kind.EDGE).is_empty():
		return
	_arrange_menu.clear()
	for i in ARRANGE_ACTIONS.size():
		var action := ARRANGE_ACTIONS[i]
		var combos := _shortcuts.display_strings(action)
		var hint := " (%s)" % combos[0] if not combos.is_empty() else ""
		_arrange_menu.add_item(ShortcutActions.label(action) + hint, i)
	_arrange_menu.add_separator()
	_add_move_to_layer_submenu()
	_popup_at_cursor(_arrange_menu)


## The shape or Line under the cursor for a hide click: a vertex or plain edge hit resolves to the face under it (a Line's
## own chain edge stays the Line; `CanvasHide.targets` resolves it), then falls back to the sole shape there.
func hide_pick() -> Dictionary:
	var canvas := _ctx.canvas
	var hit := canvas.pick_at_cursor()
	var on_line_edge: bool = hit["kind"] == SelectionModel.Kind.EDGE \
			and ShapeVisibility.line_owning_edge(_ctx.doc, hit["id"]) != -1
	if (hit["kind"] == SelectionModel.Kind.VERTEX or hit["kind"] == SelectionModel.Kind.EDGE) and not on_line_edge:
		hit = canvas.pick_at_cursor_mode(EditTool.Mode.FACE)
	if hit["kind"] == Picker.NONE:
		hit = canvas.pick_at_cursor_sole_shape()
	return hit


## Hides the shape / Line under the cursor plus the rest of the selection: one undo step (`record_change`, the batch twin of
## the Layers eye toggles); nothing to hide costs none.
func hide_at_cursor() -> void:
	var doc := _ctx.doc
	if doc.is_svg():
		return
	var plan := CanvasHide.targets(doc, _ctx.selection, hide_pick())
	var shapes: Array[int] = plan["shapes"]
	var lines: Array[int] = plan["lines"]
	if shapes.is_empty() and lines.is_empty():
		return
	_ctx.record_change("Hide")
	CanvasHide.apply(doc, plan)
	doc.emit_changed()
	dirtied.emit()
	_svc.refresh()  # every hidden row's eye icon has to catch up
	DebugLog.line("[hide] middle-click shapes=%d lines=%d" % [shapes.size(), lines.size()])
	DebugLog.verbose_line("[hide] f=%s ln=%s" % [DebugLog.ids("f", shapes), DebugLog.ids("ln", lines)])


## Alt+middle-click: selects the face under the cursor (falling back to the sole shape there) and seeds the Paint swatch from
## its fill, which arms the flat live-recolor. A gradient face is left alone (`GradientPanel` edits it); no face is a no-op.
func eyedrop_at_cursor() -> void:
	var hit := _ctx.canvas.pick_at_cursor()
	if hit["kind"] == Picker.NONE:
		hit = _ctx.canvas.pick_at_cursor_sole_shape()
	if hit["kind"] != SelectionModel.Kind.FACE:
		return
	var fid: int = hit["id"]
	var f := _ctx.doc.faces.get_face(fid)
	if f == null:
		return
	if f.gradient != null:
		DebugLog.line("[gradient] alt+middle-click no-op on gradient face f%d -- edit in the panel" % fid)
		return
	_ctx.selection.select_only(SelectionModel.Kind.FACE, fid)
	color_picked.emit(f.fill)
	_ctx.color = f.fill
	DebugLog.line("[paint] select + eyedrop face f%d (alt+middle-click)" % fid)


func _popup_at_cursor(menu: PopupMenu) -> void:
	menu.popup(Rect2i(Vector2i(_ctx.canvas.get_global_mouse_position()), Vector2i.ZERO))


## Same destination list as the Layers panel's shape rows (`LayerMenu.populate`); a selection owned by one layer greys that
## layer out as a no-op. Rebuilt on every open: `_arrange_menu.clear()` drops the submenu item, and the layer tree and the
## greyed-out set follow the current document and selection.
func _add_move_to_layer_submenu() -> void:
	var disabled: Dictionary[int, bool] = {}
	var owners := _selected_layer_ids()
	if owners.size() == 1:
		disabled[owners[0]] = true
	LayerMenu.populate(_canvas_move_menu, _ctx.doc, disabled)
	_arrange_menu.add_submenu_node_item("Move to Layer", _canvas_move_menu, MOVE_TO_LAYER)


## A destination picked from the "Move to Layer" submenu (`id` is the layer id or `LayerTargets.NEW_LAYER`): moves the raw
## canvas selection there, the op the Layers panel's "Move Selection Here" runs (Shape mode's selection holds the whole
## component, Face mode just the picked faces).
func _on_canvas_move_menu_action(id: int) -> void:
	var selection := _ctx.selection
	if selection.is_empty():
		return
	_ctx.begin_change("Move to layer")
	var target := _svc.move_target(id)
	LayerEditOps.move_selection_to_layer(_ctx.doc, selection, target)
	_ctx.end_change()
	DebugLog.line("[layers] moved canvas selection to L%d" % target)
	_svc.refresh()
	_ctx.canvas.queue_redraw()


func _on_arrange_menu_action(id: int) -> void:
	if id < 0 or id >= ARRANGE_ACTIONS.size():
		return  # the "Move to Layer" parent item -- its own id_pressed carries the real action
	action_requested.emit(ARRANGE_ACTIONS[id])


## Layer mode reorders the whole LAYER (its selection holds every face on it, so a within-layer reorder would change
## nothing visible).
func _open_layer_arrange_menu() -> void:
	var hit := _ctx.canvas.pick_at_cursor_mode(EditTool.Mode.LAYER)
	if hit["kind"] == Picker.NONE:
		return
	if not _ctx.selection.has(hit["kind"], hit["id"]):
		tools.edit_tool().ensure_selected(hit["kind"], hit["id"])
	if _selected_layer_ids().is_empty():
		return
	_popup_at_cursor(_layer_arrange_menu)


## Every layer owning an edge or face of the selection, bottom -> top in the document's z-order.
func _selected_layer_ids() -> Array[int]:
	var doc := _ctx.doc
	var owned: Dictionary[int, bool] = {}
	for eid in _ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var lid := TopologyQueries.layer_of(doc, SelectionModel.Kind.EDGE, eid)
		if lid != -1:
			owned[lid] = true
	for fid in _ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var lid := TopologyQueries.layer_of(doc, SelectionModel.Kind.FACE, fid)
		if lid != -1:
			owned[lid] = true
	var out: Array[int] = []
	for lid in doc.layers.order():
		if owned.has(lid):
			out.append(lid)
	return out


## One undo step for the whole action, however many layers the selection spans. Forward walks the top layer first (backward
## the bottom one) so two selected layers can't swap past each other. The entry is pushed only once something moved: a
## layer already at that end must not leave a dead undo step.
func _on_layer_arrange_menu_action(id: int) -> void:
	var ids := _selected_layer_ids()
	if ids.is_empty():
		return
	var op: Callable = [
		ZOrderOps.bring_layer_to_front, ZOrderOps.bring_layer_forward,
		ZOrderOps.send_layer_backward, ZOrderOps.send_layer_to_back,
	][id]
	if id <= 1:
		ids.reverse()  # top-most first
	var entry := _ctx.make_entry()
	var moved := false
	for lid in ids:
		moved = op.call(_ctx.doc, lid) or moved
	if not moved:
		return
	_ctx.history.push(entry)
	_ctx.end_change()
	_svc.refresh()
	DebugLog.line("[layer-order] %s on %d layer(s)" % [LAYER_LABELS[id], ids.size()])
