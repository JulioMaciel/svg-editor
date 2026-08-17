class_name GradientHandleTool
extends Tool
## Gradient axis-handle editor -- owns exactly one interaction: dragging a gradient's p0/p1 axis
## handles on-canvas (Figma-style, HANDLE state). Everything else about converting a face to/from a
## gradient is now a one-shot PaintApply.apply_gradient call from the Paint column's "Set to
## Gradient" button (see main/editor_shell.gd), not a click here -- a press that doesn't land on a
## handle is a plain no-op.
##
## Kind/stops/colors editing happens off-canvas in the embedded GradientPanel -- see
## gradient_target_changed below, which tells the shell which face's gradient (if any) that panel
## should be showing right now. A target locks in the moment it's shown (activate(), or the shell's
## selection-driven auto-activation) and stays put -- hovering elsewhere never hides it, only
## deactivate() does (see on_hover).

## Which face's gradient (if any) the shell's GradientPanel should currently show/edit -- mirrors
## which face's axis handles the canvas shows (see set_gradient_handles call sites below). -1: none.
signal gradient_target_changed(face_id: int)

enum { IDLE, HANDLE }

var _state := IDLE
var _change_open := false
var _press_cell := Vector2i.ZERO
var _handle_face_id := -1
var _handle_idx := -1


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_gradient_handles()
		ctx.canvas.clear_handle_alignment_guides()
		ctx.canvas.mouse_default_cursor_shape = Control.CURSOR_ARROW
	gradient_target_changed.emit(-1)
	if _state == HANDLE and _change_open:
		ctx.end_change()
	_state = IDLE
	_change_open = false


## Activating this tool immediately shows handles for whatever's already hovered/selected --
## "activating the tool always shows the handles" shouldn't depend on the user having moved the
## mouse first. Once shown, the target is locked (see on_hover below) and stays -- panel + handles
## only ever go away on deactivate(), never by the mouse merely wandering off.
func activate() -> void:
	if ctx.canvas == null:
		return
	var hit := ctx.canvas.pick_at_cursor()
	var target := _gradient_handle_target(hit)
	ctx.canvas.set_gradient_handles(target)
	gradient_target_changed.emit(target)


## Esc — commit an in-progress handle drag in place. Returns true if there was one to cancel.
func cancel() -> bool:
	var had_gesture := _state == HANDLE
	if _state == HANDLE and _change_open:
		ctx.end_change()
	if ctx.canvas != null:
		ctx.canvas.clear_handle_alignment_guides()
	_state = IDLE
	_change_open = false
	return had_gesture


## Locks onto a target the first time one becomes available (selected or hovered face already
## carrying a gradient). Once locked -- canvas already showing handles for some face -- further
## hovering never re-evaluates or clears the target: the panel + handles are meant to stay exactly
## where they are until this tool is deactivated.
func on_hover(_cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE:
		return
	if ctx.canvas.gradient_handle_face_id() != -1:
		return
	var hit := ctx.canvas.pick_at_cursor()
	var target := _gradient_handle_target(hit)
	if target != -1:
		ctx.canvas.set_gradient_handles(target)
		gradient_target_changed.emit(target)


## A press that doesn't land on an existing gradient's handle is a plain no-op -- there is no more
## click-to-paint fallback (see PaintApply.apply_gradient for how a face becomes a gradient now).
func on_pressed(cell: Vector2i, _additive: bool) -> void:
	_press_cell = cell
	_try_grab_handle()


func on_dragged(cell: Vector2i) -> void:
	if _state == HANDLE:
		_drag_handle()


func on_released(_cell: Vector2i) -> void:
	if _state == HANDLE and _change_open:
		ctx.end_change()
	if ctx.canvas != null:
		ctx.canvas.clear_handle_alignment_guides()
	_state = IDLE
	_change_open = false


## The face (if any) whose gradient handles should be shown right now. The lone selected face (if
## it has a gradient) wins whenever there is one -- its handles routinely sit well outside its own
## polygon (a large radius, a repositioned axis), so hovering empty space, another face, or anything
## else while reaching for them must never drop tracking. Only when nothing suitable is selected
## does the directly-hovered face's own gradient matter (previewing an unselected gradient face
## without needing to click it first).
func _gradient_handle_target(hit: Dictionary) -> int:
	var sel := ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if sel.size() == 1:
		var f := ctx.doc.faces.get_face(sel[0])
		if f != null and f.gradient != null:
			return sel[0]
	if hit["kind"] == SelectionModel.Kind.FACE:
		var f := ctx.doc.faces.get_face(hit["id"])
		if f != null and f.gradient != null:
			return hit["id"]
	return -1


## Tries to start a HANDLE drag on the face currently shown by the canvas overlay. Returns true
## (and switches state) if the press landed on one of its handles.
func _try_grab_handle() -> bool:
	if ctx.canvas == null:
		return false
	var fid := ctx.canvas.gradient_handle_face_id()
	if fid == -1:
		return false
	var hit := ctx.canvas.pick_gradient_handle_at_cursor(fid)
	if hit["handle_idx"] == -1:
		return false
	_handle_face_id = fid
	_handle_idx = hit["handle_idx"]
	_state = HANDLE
	_change_open = false
	return true


## Moves the dragged handle to the live cursor position. Lazily opens the undo step on the first
## actual move (mirrors EditTool's Curve-mode handle drag convention). While ctx.gradient_angle_snap
## is on, the p1 (direction/radius) handle's angle around p0 rounds to the nearest 15° instead --
## p0 itself is a pivot, not a direction, so it's never angle-snapped, and an angle-snapped p1 skips
## the decimal-grid rounding below too (forcing its already-precise trig position onto the 0.1 grid
## would fight the exact-radius point of that feature). Every other case (p0 always; p1 when
## gradient_angle_snap is off) always snaps to the nearest 0.1-cell (decimal grid), same
## unconditional resolution EditTool's Curve-mode handle drag uses -- see CLAUDE.md "Decimal (0.1)
## sub-grid" -- plus a magnet-snap toward the OTHER axis handle's x/y (see _apply_handle_alignment).
func _drag_handle() -> void:
	var f := ctx.doc.faces.get_face(_handle_face_id)
	if f == null or f.gradient == null:
		return
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	var world := ctx.canvas.cursor_world()
	if _handle_idx == 1 and ctx.gradient_angle_snap:
		world = _snap_to_angle(f.gradient.p0, world)
		ctx.canvas.clear_handle_alignment_guides()
	else:
		world = (world * 10.0).round() / 10.0
		world = _apply_handle_alignment(f, world)
	f.gradient.move_point(_handle_idx, world)
	ctx.doc.emit_changed()


## Magnet-snaps a dragged gradient axis handle's raw (already decimal-grid-snapped) position toward
## the SAME face's OTHER axis handle -- p0 vs p1 are "handles of their kind in the same shape" here,
## since a face only ever has this one gradient/two handles (see EditTool._apply_handle_alignment for
## the curve-handle counterpart, and HandleAlign.snap for the shared single-point magnet math).
func _apply_handle_alignment(f: FaceData, raw: Vector2) -> Vector2:
	if ctx.canvas == null:
		return raw
	var other := f.gradient.p1 if _handle_idx == 0 else f.gradient.p0
	var candidates: Array[Vector2] = [other]
	var res := HandleAlign.snap(raw, candidates, ctx.canvas.world_align_tol())
	ctx.canvas.set_handle_alignment_guides(res["has_x"], res["x"], res["has_y"], res["y"], res["highlight"])
	return res["point"]


## Rounds `world`'s angle around `origin` to the nearest 15°, preserving its distance from origin.
func _snap_to_angle(origin: Vector2, world: Vector2) -> Vector2:
	var delta := world - origin
	if delta.length() < 0.001:
		return world
	var step := deg_to_rad(15.0)
	var angle: float = round(delta.angle() / step) * step
	return origin + Vector2(cos(angle), sin(angle)) * delta.length()
