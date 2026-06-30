class_name ReferenceTool
extends Tool
## Reference tool — repositions/rescales the pasted tracing image. A press inside the rect's body
## moves it; a press near a corner (within the view's pick tolerance) rescales it from the opposite
## corner. Operates entirely in fractional grid-cell space (the reference's placement isn't snapped
## to the integer grid, unlike art geometry). Mirrors EditTool's drag lifecycle: the undo snapshot
## is taken lazily on the first actual movement (so a click that doesn't drag costs no undo step),
## and Esc ends the gesture in place rather than rolling it back.

const MIN_SIZE := 0.5  # cells — floor so a corner can't be dragged through its opposite

var _grab := -1  # -1 none, 0..3 = corner (TL,TR,BR,BL), 4 = move
var _change_open := false
var _start_rect := Rect2()
var _press_world := Vector2.ZERO


func activate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_reference_edit(true)


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_reference_edit(false)
	_end_grab()


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	_grab = -1
	_change_open = false
	if ctx.canvas == null or ctx.doc == null or ctx.doc.reference.is_empty():
		return
	var world := ctx.canvas.cursor_world()
	_start_rect = ctx.doc.reference.rect
	_grab = _pick_grab(_start_rect, world, ctx.canvas.world_pick_tol())
	_press_world = world


func on_dragged(_cell: Vector2i) -> void:
	if _grab == -1:
		return
	var world := ctx.canvas.cursor_world()
	var new_rect := _start_rect
	if _grab == 4:
		new_rect = Rect2(_start_rect.position + (world - _press_world), _start_rect.size)
	else:
		new_rect = _resized_rect(_start_rect, _grab, world)
	if new_rect == _start_rect:
		return
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	ctx.doc.reference.rect = new_rect
	ctx.doc.emit_changed()


func on_released(_cell: Vector2i) -> void:
	if _change_open:
		ctx.end_change()
	_end_grab()


## Esc — end the gesture in place (keep whatever placement is there, like EditTool's drag cancel).
## Returns true when a grab was active.
func cancel() -> bool:
	var had_grab := _change_open
	if _change_open:
		ctx.end_change()
	_end_grab()
	return had_grab


func _end_grab() -> void:
	_grab = -1
	_change_open = false


## -1 (no grab), 0..3 for a corner within `tol` of `world`, or 4 if `world` is inside the rect (move).
static func _pick_grab(rect: Rect2, world: Vector2, tol: float) -> int:
	var corners: Array[Vector2] = [rect.position, rect.position + Vector2(rect.size.x, 0.0),
		rect.position + rect.size, rect.position + Vector2(0.0, rect.size.y)]
	for i in corners.size():
		if corners[i].distance_to(world) <= tol:
			return i
	if rect.has_point(world):
		return 4
	return -1


static func _resized_rect(start: Rect2, corner: int, world: Vector2) -> Rect2:
	var anchor := _corner_pos(start, (corner + 2) % 4)
	var x0 := minf(anchor.x, world.x)
	var y0 := minf(anchor.y, world.y)
	var x1 := maxf(anchor.x, world.x)
	var y1 := maxf(anchor.y, world.y)
	if x1 - x0 < MIN_SIZE:
		x1 = x0 + MIN_SIZE
	if y1 - y0 < MIN_SIZE:
		y1 = y0 + MIN_SIZE
	return Rect2(Vector2(x0, y0), Vector2(x1 - x0, y1 - y0))


static func _corner_pos(rect: Rect2, idx: int) -> Vector2:
	match idx:
		0:
			return rect.position
		1:
			return rect.position + Vector2(rect.size.x, 0.0)
		2:
			return rect.position + rect.size
		_:
			return rect.position + Vector2(0.0, rect.size.y)
