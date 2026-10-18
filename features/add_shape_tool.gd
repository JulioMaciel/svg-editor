class_name AddShapeTool
extends Tool
## Creation tool: a click drops a ready-made shape (square by default; see ShapeTypes for the
## others) centered on the clicked cell (active layer, current fill; no outline -- outlines are set
## explicitly via the Layers panel's "Set Outline" action, never at creation time, see
## the Outline page's Add Outline), then emits `shape_added` (carrying the new face and the layer
## it landed on) so the shell hands off to Vertex mode for immediate deforming AND selects the fresh
## shape in the Layers panel, which is what actually scopes canvas edit focus onto it.
## The active shape is chosen via set_shape_type, one call per dedicated Add-shape toolbar button;
## the shell persists the choice via Settings.

signal shape_added(face_id: int, layer_id: int)
signal shape_type_changed(t: int)

const DEFAULT_HALF := 4
const MAX_HALF := 64  # upper clamp for scroll-resizing; ShapeTypes.grid_corners floors the low end at 1

var shape_type: int = ShapeTypes.Type.SQUARE
var _half: int = DEFAULT_HALF  # current preview/placement half-extent; scroll-adjusted, reset in deactivate()
## Capsule-only alternate orientation (rotated 90 degrees), set via right-click on the Add Capsule
## toolbar button -- see set_capsule_vertical. Ignored for every other shape_type.
var capsule_vertical: bool = false


func activate() -> void:
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())  # preview at the cursor as soon as the tool is picked


func deactivate() -> void:
	_half = DEFAULT_HALF
	capsule_vertical = false
	if ctx.canvas != null:
		ctx.canvas.previews.clear_shape()


func on_hover(cell: Vector2i) -> void:
	_show_preview(cell)


## Wheel while previewing: resize the ghost by 1 grid cell per notch (clamped to [1, MAX_HALF]).
func on_scroll(delta: int) -> void:
	_half = clampi(_half + delta, 1, MAX_HALF)
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())


func on_pressed(cell: Vector2i, _additive: bool) -> void:
	ctx.begin_change("Add shape")
	var corners := ShapeTypes.grid_corners(shape_type, ctx.doc.tile_period, cell, _half, capsule_vertical)
	var edge_curves: Array[Dictionary] = []
	if shape_type == ShapeTypes.Type.CIRCLE:
		edge_curves = ShapeTypes.circle_edge_curves(_half)
	elif shape_type == ShapeTypes.Type.CAPSULE:
		edge_curves = ShapeTypes.capsule_edge_curves(_half, capsule_vertical)
	var fid := TopologyOps.add_polygon_shape(ctx.doc, corners, ctx.active_layer, ctx.color, edge_curves)
	ctx.end_change()
	# Keep the freshly-dropped shape inside the Layers panel's edit-focus scope, if one is active --
	# otherwise the hand-off to Vertex mode below can't actually grab its vertices (a stale focus
	# snapshot from before this shape existed has no way to know it belongs in scope).
	if ctx.canvas != null:
		for v in ctx.doc.faces.get_face(fid).loop:
			ctx.canvas.scope.add_edit_focus_vertex(int(v))
	DebugLog.line("[add] %s f%d L%d at=%d,%d half=%d%s" % [ShapeTypes.label(shape_type).to_lower(), fid, ctx.active_layer, cell.x, cell.y, _half, " vertical" if capsule_vertical else ""])
	shape_added.emit(fid, ctx.active_layer)  # the shell hands off to Vertex mode, whose deactivate() clears the preview


## Switches the shape the next click drops and refreshes the ghost preview. The shell persists the
## choice via Settings in response to `shape_type_changed`.
func set_shape_type(t: int) -> void:
	if shape_type == t:
		return
	shape_type = t
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())
	shape_type_changed.emit(t)


## Right-click on the Add Capsule toolbar button toggles the next-placed capsule's orientation --
## see ToolBar.add_capsule_vertical_requested. Not persisted/settings-backed (unlike shape_type):
## always resets to horizontal on deactivate/left-click, see deactivate() and ShellToolRouter.on_toolbar.
func set_capsule_vertical(v: bool) -> void:
	if capsule_vertical == v:
		return
	capsule_vertical = v
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())


func _show_preview(cell: Vector2i) -> void:
	if ctx.canvas == null or ctx.doc == null:
		return
	var corners := ShapeTypes.grid_corners(shape_type, ctx.doc.tile_period, cell, _half, capsule_vertical)
	var sampled := PackedVector2Array()
	if shape_type == ShapeTypes.Type.CIRCLE:
		sampled = ShapeTypes.circle_preview_points(Vector2(cell), _half)
	elif shape_type == ShapeTypes.Type.CAPSULE:
		sampled = ShapeTypes.capsule_preview_points(Vector2(cell), _half, 16, capsule_vertical)
	ctx.canvas.previews.set_shape(corners, sampled)
