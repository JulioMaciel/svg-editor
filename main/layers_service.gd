class_name LayersService
extends RefCounted
## What the Layers-panel handler controllers (`LayerRowsController`, `ShapeRowsController`,
## `ComponentsController`) share: repainting the panel, the active layer, the Edit mode a row click keeps, and
## the "Move to Layer > New Layer" target. `layers`, `tools` and `activate` are filled in by the shell once they
## exist (`activate` is the shell's `_set_active_layer`, which also drives the status bar and the Outline page).

var ctx: ToolContext
var layers: LayersPanel
var tools: ToolController
var activate: Callable


func _init(tool_context: ToolContext) -> void:
	ctx = tool_context


## Rebuilds every panel row from the document and the selection.
func refresh() -> void:
	var sel := ctx.selection
	layers.refresh(ctx.doc, ctx.active_layer, sel.of_kind(SelectionModel.Kind.FACE),
		sel.of_kind(SelectionModel.Kind.EDGE), sel.of_kind(SelectionModel.Kind.VERTEX),
		sel.of_kind(SelectionModel.Kind.LINE))


## `refresh` once the left mouse button is up. A refresh frees every row, so one fired mid-press from a row's own
## handler would kill the drag the engine is about to start. Polls once per real frame (a self-requeuing
## `call_deferred` would spin inside one message-queue flush); fire-and-forget.
func refresh_deferred() -> void:
	_refresh_once_mouse_released()


func _refresh_once_mouse_released() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await (Engine.get_main_loop() as SceneTree).process_frame
	refresh()


func set_active(id: int) -> void:
	activate.call(id)


func top_layer() -> int:
	var order := ctx.doc.layers.order()
	return order[order.size() - 1] if not order.is_empty() else 0


## A Layers-panel row click keeps whatever Edit mode is live; only with none (another tool active, or editing
## toggled off) does it switch to `fallback` -- Layer for a layer row, Shape for a shape / Line row.
func ensure_edit_mode(fallback: int) -> void:
	if tools.active_id() != ToolController.Id.EDIT:
		tools.set_edit_mode(fallback)


## The Edit mode a panel pick mirrors for: the live one, or Shape (the whole rows) when another tool is active.
func panel_mirror_mode() -> int:
	return tools.edit_mode() if tools.active_id() == ToolController.Id.EDIT else EditTool.Mode.SHAPE


## The layer a "Move to Layer" pick lands on. `LayerTargets.NEW_LAYER` mints a fresh top-level layer and makes it
## active; any other id passes through. Call INSIDE the caller's begin_change/end_change (the layer and the move
## are ONE undo step) and only once there is something to move -- a refused move must not leave an empty layer.
func move_target(target_layer_id: int) -> int:
	if target_layer_id != LayerTargets.NEW_LAYER:
		return target_layer_id
	var id := ctx.doc.layers.add()
	set_active(id)
	DebugLog.line("[layers] new L%d" % id)
	return id


## Picks one panel row (`{"seed_id"}` or `{"line_id"}` on `layer_id`) and selects the WHOLE row whatever the live Edit mode is --
## the programmatic twin of a row click (which selects only the live mode's handles). `with_vertices` is false for Vertex
## mode: a press on a selected handle drags the whole selection, so a Shape -> Vertex switch must not start with vertices
## selected (faces and edges stay; the Paint panel still targets the shape).
func pick_row_whole(layer_id: int, row: Dictionary, with_vertices: bool) -> void:
	if row.has("line_id"):
		layers.sel.select_line(layer_id, int(row["line_id"]))
	else:
		layers.sel.select_shape(layer_id, int(row["seed_id"]))
	var r := PanelSelection.resolve(ctx.doc, [row], EditTool.Mode.SHAPE)
	ctx.selection.select_sets(r["vertices"] if with_vertices else PackedInt32Array(), r["edges"], r["faces"],
		r["lines"])
