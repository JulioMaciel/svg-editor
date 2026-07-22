class_name MirrorRegionTool
extends Tool
## Draws/resizes/moves the Mirror mode region — a rectangle of grid cells; only geometry fully
## inside it is mirrored (left half authored, right half read-only-follows). Mirror mode is on
## exactly when this region is non-degenerate (`ToolContext.mirror_active()`) — no separate on/off
## flag. The region itself is transient session state (`ToolContext.mirror_region`), never saved —
## only the resulting mirrored geometry is real, persisted document data. Press on empty space (no
## existing region, or outside its body/handles) drags out a new rectangle, committed on release.
## The resulting slave-geometry rebuild is one undo step (the region value itself isn't undo-
## tracked, only the geometry it produces). Once a region
## exists, pressing one of its 8 handles (4 corners + 4 edge-midpoints) resizes it live from the
## opposite anchor; pressing inside its body moves the whole rectangle. Right-click, or re-clicking
## the active Mirror toolbar button, clears it — the only ways to turn mirroring back off (Esc
## deliberately does NOT — see editor_shell._on_escape). Drawn/resized width is always kept even, so
## the mirror midline lands on a grid line/vertex column, never a half-cell.
## Modeled on ReferenceTool (lazy undo-open-on-first-move, Esc-ends-in-place cancel) since a mirror
## region isn't a vertex/edge/face entity Picker or EditTool's box-select machinery already covers.

enum { NONE, DRAW, RESIZE, MOVE }

# Handle indices into _handle_points(): corners + edge-midpoints, clockwise from top-left.
enum Handle { TL, T, TR, R, BR, B, BL, L }

var _state := NONE
var _change_open := false
var _press_cell := Vector2i.ZERO   # DRAW gesture's anchor cell
var _press_world := Vector2.ZERO   # MOVE gesture's press point (fractional, for a smooth delta)
var _start_rect := Rect2i()        # RESIZE/MOVE gesture's region at press time
var _grab := -1                    # Handle.* during RESIZE


func activate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_mirror_region_edit(true)
		ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_CROSS


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_mirror_region_edit(false)
		ctx.canvas.clear_mirror_region_preview()
		ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_ARROW
	_end_gesture()


## Cursor feedback so draw/resize/move read as distinct gestures before you commit to one: a
## crosshair over empty space (about to draw), resize cursors matching each handle's axis, a move
## cursor over the body. Mid-gesture the cursor just stays whatever the pre-press hover set, since
## CanvasView only emits hover while the button is up (see ToolController._on_hover wiring).
func on_hover(_cell: Vector2i) -> void:
	if ctx.canvas == null or ctx.doc == null:
		return
	var current := ctx.mirror_region
	if TopologyOps.is_region_valid(current):
		var world := ctx.canvas.cursor_world()
		var handle := _pick_handle(current, world, ctx.canvas.world_pick_tol())
		if handle != -1:
			ctx.canvas.mouse_default_cursor_shape = _handle_cursor(handle)
			return
		if Rect2(Vector2(current.position), Vector2(current.size)).has_point(world):
			ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_MOVE
			return
	ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_CROSS


## Esc — end the gesture in place (keep whatever the drag produced so far), like EditTool/
## ReferenceTool's own drag cancel. A DRAW-in-progress just abandons the preview box (nothing was
## ever committed to the document). Returns true when there was something to cancel.
func cancel() -> bool:
	if _state == DRAW:
		if ctx.canvas != null:
			ctx.canvas.clear_mirror_region_preview()
		_end_gesture()
		return true
	var had_change := _change_open
	if _change_open:
		ctx.end_change()
	_end_gesture()
	return had_change


func on_pressed(cell: Vector2i, _additive: bool) -> void:
	_end_gesture()
	if ctx.canvas == null or ctx.doc == null:
		return
	var current := ctx.mirror_region
	if TopologyOps.is_region_valid(current):
		var world := ctx.canvas.cursor_world()
		var handle := _pick_handle(current, world, ctx.canvas.world_pick_tol())
		if handle != -1:
			_grab = handle
			_start_rect = current
			_state = RESIZE
			ctx.canvas.mouse_default_cursor_shape = _handle_cursor(handle)
			return
		if Rect2(Vector2(current.position), Vector2(current.size)).has_point(world):
			_start_rect = current
			_press_world = world
			_state = MOVE
			ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_MOVE
			return
	_state = DRAW
	_press_cell = cell
	ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_CROSS
	ctx.canvas.set_mirror_region_preview(cell, cell)


func on_dragged(cell: Vector2i) -> void:
	match _state:
		DRAW:
			ctx.canvas.set_mirror_region_preview(_press_cell, cell)
		RESIZE:
			_apply_live(_resized_region(_start_rect, _grab, ctx.canvas.cursor_world()))
		MOVE:
			var delta := Vector2i((ctx.canvas.cursor_world() - _press_world).round())
			_apply_live(Rect2i(_start_rect.position + delta, _start_rect.size))


func on_released(cell: Vector2i) -> void:
	if _state == DRAW:
		ctx.canvas.clear_mirror_region_preview()
		var lo := Vector2i(mini(_press_cell.x, cell.x), mini(_press_cell.y, cell.y))
		var hi := Vector2i(maxi(_press_cell.x, cell.x), maxi(_press_cell.y, cell.y))
		var region := Rect2i(lo, hi - lo)
		# Width must be even so the mirror midline (_axis2/2) lands on a grid line/vertex column,
		# not a half-cell -- extend by 1 on whichever side is actually moving (away from the press
		# anchor), never the anchor side.
		if region.size.x % 2 != 0:
			if cell.x >= _press_cell.x:
				region.size.x += 1
			else:
				region.position.x -= 1
				region.size.x += 1
		if TopologyOps.is_region_valid(region):  # a plain click (no drag) is a no-op, not a clobber
			ctx.selection.clear()  # the symmetrize below wipes/regenerates slave-side ids
			ctx.mirror_region = region
			ctx.begin_change()
			ctx.end_change()
			DebugLog.line("[mirror-region] drew %s, mirror on" % region)
	elif _change_open:
		ctx.end_change()
		DebugLog.line("[mirror-region] %s -> %s" % ["resize" if _grab != -1 else "move", ctx.mirror_region])
	_end_gesture()


## Clears the region, turning Mirror mode off. One undo step. Shared by right-click-to-clear
## (on_secondary) and editor_shell's toolbar re-click-to-toggle-off.
func clear_region() -> void:
	if ctx.doc == null or not TopologyOps.is_region_valid(ctx.mirror_region):
		return
	ctx.mirror_region = Rect2i()
	ctx.begin_change()
	ctx.end_change()
	DebugLog.line("[mirror-region] cleared")


## Right-click — clear the region. Fast, discoverable reset; a fresh DRAW elsewhere would also
## replace it, but this needs no redraw.
func on_secondary(_cell: Vector2i) -> void:
	clear_region()


func _end_gesture() -> void:
	_state = NONE
	_change_open = false
	_grab = -1


## Writes `region` to the document (lazy undo-open on the first actual change, same convention as
## EditTool's drag/handle gestures — a click that doesn't move costs no undo step) and pushes it
## straight to the canvas's own cache (same call editor_shell._sync_mirror_ui() makes on commit) so
## the rectangle guide + resize handles — and every existing entity's slave/master dimming, which
## reads that same cache — track the drag live.
##
## Deliberately does NOT call ctx.emit_live_change() here, unlike EditTool's vertex/handle drags:
## TopologyOps.mirror_across_axis is a full wipe+rebuild of the region's slave geometry, and its
## underlying VertexStore/EdgeStore/FaceStore lookups (find_at/using_vertex/find_between) are linear
## scans — cheap for one drag tick of a small selection, but resizing/moving the region can flip
## classification for a large swath of the document every single motion event, which measurably
## lagged on real assets. The slave geometry itself just stays as it was for the duration of the
## drag (dimming still previews correctly against the live region bounds; existing slave leftovers
## outside the new bounds may show briefly undimmed until commit) — the one real mirror pass runs
## once on release, via the normal end_change() -> _after_model_change() -> _apply_mirror_if_on()
## path, same as every other discrete edit.
func _apply_live(region: Rect2i) -> void:
	if region == ctx.mirror_region:
		return
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	ctx.mirror_region = region
	if ctx.canvas != null:
		ctx.canvas.set_mirror_region(ctx.mirror_active(), true, ctx.mirror_region)


## The 8 handle points (world/fractional grid space) for `region`, clockwise from top-left —
## indices match the Handle enum.
static func _handle_points(region: Rect2i) -> Array[Vector2]:
	var tl := Vector2(region.position)
	var tr := tl + Vector2(region.size.x, 0.0)
	var br := tl + Vector2(region.size)
	var bl := tl + Vector2(0.0, region.size.y)
	return [tl, (tl + tr) * 0.5, tr, (tr + br) * 0.5, br, (br + bl) * 0.5, bl, (bl + tl) * 0.5]


## -1 (no handle), or the Handle.* index within `tol` of `world`.
static func _pick_handle(region: Rect2i, world: Vector2, tol: float) -> int:
	var pts := _handle_points(region)
	for i in pts.size():
		if pts[i].distance_to(world) <= tol:
			return i
	return -1


## The resize cursor matching a handle's drag axis — diagonal for corners, straight for edge-
## midpoints, so the cursor itself previews which way that handle moves.
static func _handle_cursor(handle: int) -> Control.CursorShape:
	match handle:
		Handle.TL, Handle.BR:
			return Control.CURSOR_FDIAGSIZE
		Handle.TR, Handle.BL:
			return Control.CURSOR_BDIAGSIZE
		Handle.T, Handle.B:
			return Control.CURSOR_VSIZE
		_:
			return Control.CURSOR_HSIZE


## `start` resized by dragging `handle` to `world`, snapped to whole cells, with a continuously
## enforced 1-cell-per-axis floor: the dragged edge is clamped against its fixed opposite anchor
## rather than the anchor being pushed, so a resize can never produce a degenerate region.
static func _resized_region(start: Rect2i, handle: int, world: Vector2) -> Rect2i:
	var x0 := start.position.x
	var y0 := start.position.y
	var x1 := x0 + start.size.x
	var y1 := y0 + start.size.y
	var wx := roundi(world.x)
	var wy := roundi(world.y)
	var free_left := handle == Handle.TL or handle == Handle.BL or handle == Handle.L
	var free_right := handle == Handle.TR or handle == Handle.R or handle == Handle.BR
	var free_top := handle == Handle.TL or handle == Handle.T or handle == Handle.TR
	var free_bottom := handle == Handle.BR or handle == Handle.B or handle == Handle.BL
	if free_left:
		x0 = mini(wx, x1 - 1)
	elif free_right:
		x1 = maxi(wx, x0 + 1)
	if free_top:
		y0 = mini(wy, y1 - 1)
	elif free_bottom:
		y1 = maxi(wy, y0 + 1)
	# Same even-width rule as the DRAW commit (see on_released) -- extend the moving edge, never
	# the fixed anchor. T/B-only handles never touch x0/x1, so the pre-existing invariant carries
	# through untouched.
	if free_left and (x1 - x0) % 2 != 0:
		x0 -= 1
	elif free_right and (x1 - x0) % 2 != 0:
		x1 += 1
	return Rect2i(x0, y0, x1 - x0, y1 - y0)
