class_name AddShapeTool
extends Tool
## Creation tool: a click drops a ready-made shape (square by default; see ShapeTypes for the
## others) centered on the clicked cell (active layer, current fill; the active border style's
## color/width for the outline, linked by id), then emits `shape_added` so the shell hands off to
## Vertex mode for immediate deforming.
## The active shape can be changed with set_shape_type/cycle_shape_type (double-press-A) or picked
## directly from the toolbar's right-click panel; the shell persists the choice via Settings.

signal shape_added
signal shape_type_changed(t: int)

const DEFAULT_HALF := 4
const MAX_HALF := 64  # upper clamp for scroll-resizing; ShapeTypes.grid_corners floors the low end at 1

var shape_type: int = ShapeTypes.Type.SQUARE
var _half: int = DEFAULT_HALF  # current preview/placement half-extent; scroll-adjusted, reset in deactivate()


func activate() -> void:
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())  # preview at the cursor as soon as the tool is picked


func deactivate() -> void:
	_half = DEFAULT_HALF
	if ctx.canvas != null:
		ctx.canvas.clear_shape_preview()


func on_hover(cell: Vector2i) -> void:
	_show_preview(cell)


## Wheel while previewing: resize the ghost by 1 grid cell per notch (clamped to [1, MAX_HALF]).
func on_scroll(delta: int) -> void:
	_half = clampi(_half + delta, 1, MAX_HALF)
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())


func on_pressed(cell: Vector2i, _additive: bool) -> void:
	ctx.begin_change()
	var corners := ShapeTypes.grid_corners(shape_type, ctx.doc.tile_period, cell, _half)
	var fid := TopologyOps.add_polygon_shape(
		ctx.doc, corners, ctx.active_layer, ctx.color, ctx.stroke_color, ctx.width, ctx.border_style,
		ctx.roughness, ctx.bowing, ctx.sketch_passes,
		ctx.dash_length, ctx.dash_gap, ctx.cap, ctx.join, ctx.line_count, ctx.line_gap)
	ctx.end_change()
	DebugLog.line("[add] %s f%d at %d,%d" % [ShapeTypes.label(shape_type), fid, cell.x, cell.y])
	shape_added.emit()  # the shell hands off to Vertex mode, whose deactivate() clears the preview


## Switches the shape the next click drops and refreshes the ghost preview. The shell persists the
## choice via Settings and updates the toolbar glyph in response to `shape_type_changed`.
func set_shape_type(t: int) -> void:
	if shape_type == t:
		return
	shape_type = t
	if ctx.canvas != null:
		_show_preview(ctx.canvas.cursor_cell())
	shape_type_changed.emit(t)


## Double-press-A: rotate to the next shape in ShapeTypes.ORDER.
func cycle_shape_type() -> void:
	set_shape_type(ShapeTypes.next(shape_type))


func _show_preview(cell: Vector2i) -> void:
	if ctx.canvas == null or ctx.doc == null:
		return
	ctx.canvas.set_shape_preview(ShapeTypes.grid_corners(shape_type, ctx.doc.tile_period, cell, _half))
