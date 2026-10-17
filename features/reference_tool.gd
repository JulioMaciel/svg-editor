class_name ReferenceTool
extends Tool
## Reference tool — repositions/rescales the pasted tracing image, and (in crop mode) trims its
## source pixels. A press inside the rect's body moves it; a press near a corner (within the view's
## pick tolerance) rescales it from the opposite corner. Operates entirely in fractional grid-cell
## space (the reference's placement isn't snapped to the integer grid, unlike art geometry). Mirrors
## EditTool's drag lifecycle: the undo snapshot is taken lazily on the first actual movement (so a
## click that doesn't drag costs no undo step), and Esc ends the gesture in place rather than rolling
## it back.
##
## Crop mode (entered via ReferencePanel's Crop button -> start_crop()) reuses the exact same
## corner/body drag idiom, but against a separate _crop_rect selection overlay instead of the live
## placement — nothing is applied to the image until confirm() (Enter), and cancel() (Esc) discards
## the selection and falls back to normal move/resize. The selection is clamped to the current
## placement rect since a crop can only ever keep a sub-region of what's already shown.

const MIN_SIZE := 0.5  # cells — floor so a corner can't be dragged through its opposite

var _grab := -1  # -1 none, 0..3 = corner (TL,TR,BR,BL), 4 = move
var _change_open := false
var _start_rect := Rect2()
var _press_world := Vector2.ZERO

var _crop_mode := false
var _crop_rect := Rect2()
var _crop_grab := -1
var _crop_start_rect := Rect2()
var _crop_press_world := Vector2.ZERO


func activate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_reference_edit(true)


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_reference_edit(false)
	_end_grab()
	_exit_crop()


## Enters crop-selection mode: seeds the selection to the full current placement (the whole image)
## and shows it as a canvas overlay. No-op if there's no image to crop.
func start_crop() -> void:
	if ctx.doc == null or ctx.doc.reference.is_empty():
		return
	_crop_mode = true
	_crop_grab = -1
	_crop_rect = ctx.doc.reference.rect
	if ctx.canvas != null:
		ctx.canvas.previews.set_crop(_crop_rect)


func is_cropping() -> bool:
	return _crop_mode


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	if _crop_mode:
		_crop_grab = -1
		if ctx.canvas == null:
			return
		var world := ctx.canvas.cursor_world()
		_crop_start_rect = _crop_rect
		_crop_grab = _pick_grab(_crop_start_rect, world, ctx.canvas.world_pick_tol())
		_crop_press_world = world
		return
	_grab = -1
	_change_open = false
	if ctx.canvas == null or ctx.doc == null or ctx.doc.reference.is_empty():
		return
	var world := ctx.canvas.cursor_world()
	_start_rect = ctx.doc.reference.rect
	_grab = _pick_grab(_start_rect, world, ctx.canvas.world_pick_tol())
	_press_world = world


func on_dragged(_cell: Vector2i) -> void:
	if _crop_mode:
		if _crop_grab == -1:
			return
		var world := ctx.canvas.cursor_world()
		var new_rect := _crop_start_rect
		if _crop_grab == 4:
			new_rect = Rect2(_crop_start_rect.position + (world - _crop_press_world), _crop_start_rect.size)
		else:
			new_rect = _resized_rect(_crop_start_rect, _crop_grab, world)
		new_rect = _clamp_crop_rect(new_rect, ctx.doc.reference.rect)
		if new_rect == _crop_rect:
			return
		_crop_rect = new_rect
		if ctx.canvas != null:
			ctx.canvas.previews.set_crop(_crop_rect)
		return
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
	if _crop_mode:
		_crop_grab = -1
		return
	if _change_open:
		ctx.end_change()
	_end_grab()


## Esc — in crop mode, discards the pending selection and returns to normal move/resize. Otherwise
## ends a move/resize gesture in place (keeps whatever placement is there, like EditTool's drag
## cancel). Returns true when there was something to cancel.
func cancel() -> bool:
	if _crop_mode:
		_exit_crop()
		return true
	var had_grab := _change_open
	if _change_open:
		ctx.end_change()
	_end_grab()
	return had_grab


## Enter — applies the pending crop selection: trims the source image's pixels to the selection and
## moves the placement rect to match, as one undo step. No-op outside crop mode.
func confirm() -> void:
	if not _crop_mode:
		return
	var ref := ctx.doc.reference if ctx.doc != null else null
	if ref == null or ref.is_empty():
		_exit_crop()
		return
	var px_rect := ref.crop_px_rect(_crop_rect)
	ctx.begin_change()
	ref.crop_to(px_rect)
	ref.rect = _crop_rect
	ctx.end_change()
	_exit_crop()


func _exit_crop() -> void:
	_crop_mode = false
	_crop_grab = -1
	if ctx.canvas != null:
		ctx.canvas.previews.clear_crop()


func _end_grab() -> void:
	_grab = -1
	_change_open = false


## Keeps `r` inside `bounds` (both cell-space rects) without letting it collapse below MIN_SIZE —
## a crop selection can never extend past the image's current placement.
static func _clamp_crop_rect(r: Rect2, bounds: Rect2) -> Rect2:
	var x0 := clampf(r.position.x, bounds.position.x, bounds.end.x - MIN_SIZE)
	var y0 := clampf(r.position.y, bounds.position.y, bounds.end.y - MIN_SIZE)
	var x1 := clampf(r.end.x, x0 + MIN_SIZE, bounds.end.x)
	var y1 := clampf(r.end.y, y0 + MIN_SIZE, bounds.end.y)
	return Rect2(Vector2(x0, y0), Vector2(x1 - x0, y1 - y0))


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
