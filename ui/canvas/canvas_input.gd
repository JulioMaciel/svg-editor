class_name CanvasInput
extends RefCounted
## The canvas's mouse handling: the middle-button pan / click, wheel and side-button zoom (or the tool preview's scroll),
## the left / right press routing to the tools, and face pick mode's share of it (`.claude/docs/TARGET_PICK.md`). A friend of
## CanvasView: `_gui_input` forwards here, the pointer signals stay on the view and are emitted as `_canvas.xxx`.

const PICK_DOUBLE_CLICK_LATCH_MSEC := 500
const WHEEL_ZOOM_STEP := 1.1  # zoom factor of one wheel notch
const SIDE_BUTTON_NOTCHES := 5  # a side mouse button (4 in / 5 out) zooms this many wheel notches
const MIDDLE_CLICK_MOVE_TOL := 4.0  # px moved during a middle-button press before it counts as a pan drag, not a click
const PAN_GESTURE_GAIN := 8.0  # px per unit of a trackpad pan gesture delta

var panning := false
var dragging := false
var middle_press_screen := Vector2.ZERO
var middle_moved := false
var middle_alt := false  # Alt was held when the middle button went down (or comes up) -- a different gesture
var space_pan := false  # a Space + left drag is the pan in progress (ends on the left release)
var space_down: Callable = Input.is_key_pressed.bind(KEY_SPACE)  # tests swap it; key state cannot be injected headless
var pick_swallow_release := false
var pick_latch_until_msec := 0

var _canvas: CanvasView


func _init(owner: CanvasView) -> void:
	_canvas = owner


func button(mb: InputEventMouseButton) -> void:
	_canvas._cursor_screen = mb.position
	if mb.pressed and _canvas.is_inside_tree():
		_canvas.get_viewport().gui_release_focus()  # a field edited in the dock must not keep the keyboard (FocusHandback)
	if mb.button_index == MOUSE_BUTTON_LEFT and (space_pan or (mb.pressed and _space_pan_ready())):
		# Space + left drag pans exactly like a middle drag (the usual hand tool); never reaches a tool or a pick.
		space_pan = mb.pressed
		panning = mb.pressed
		middle_moved = true
		_canvas._refresh_cursor()
		_canvas.accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_MIDDLE:
		if mb.pressed:
			panning = true
			middle_press_screen = mb.position
			middle_moved = false
			middle_alt = mb.alt_pressed
			_canvas._refresh_cursor()
		else:
			panning = false
			_canvas._refresh_cursor()
			if not middle_moved:
				_canvas.middle_clicked.emit(_canvas.get_global_mouse_position(), middle_alt or mb.alt_pressed)
		_canvas.accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		if _canvas.previews.has_shape() or _canvas.previews.has_dup_scale() or _canvas.previews.has_line():
			_canvas.pointer_scrolled.emit(1)  # Alt+scroll fine-step is polled inside the tool itself
		else:
			_canvas.zoom_at(mb.position, WHEEL_ZOOM_STEP)
		_canvas.accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		if _canvas.previews.has_shape() or _canvas.previews.has_dup_scale() or _canvas.previews.has_line():
			_canvas.pointer_scrolled.emit(-1)  # Alt+scroll fine-step is polled inside the tool itself
		else:
			_canvas.zoom_at(mb.position, 1.0 / WHEEL_ZOOM_STEP)
		_canvas.accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_XBUTTON1 or mb.button_index == MOUSE_BUTTON_XBUTTON2:
		if mb.pressed:  # always a zoom: unlike the wheel it never feeds a tool preview
			var notches := SIDE_BUTTON_NOTCHES if mb.button_index == MOUSE_BUTTON_XBUTTON1 else -SIDE_BUTTON_NOTCHES
			_canvas.zoom_at(mb.position, pow(WHEEL_ZOOM_STEP, notches))
		_canvas.accept_event()
		return
	if (_canvas._face_pick_mode or pick_swallow_release or Time.get_ticks_msec() < pick_latch_until_msec) \
			and pick_button(mb):
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
		_canvas.secondary_pressed.emit(_canvas._cell_at(mb.position))
		_canvas.accept_event()
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		var cell := _canvas._cell_at(mb.position)
		if mb.pressed:
			dragging = true
			if mb.double_click:
				_canvas.pointer_double_clicked.emit(cell)
			else:
				_canvas.pointer_pressed.emit(cell, mb.shift_pressed)
		else:
			dragging = false
			_canvas.pointer_released.emit(cell)
		_canvas.accept_event()


## Face pick mode's share of `button` (middle button and wheel were already handled, so pan and
## zoom keep working). A left press is the pick -- a shape under the cursor emits `face_picked`, a miss
## emits nothing and stays armed; a right press cancels; either way the press and its release never reach
## the tools. Also swallows the release a pick press still owes and the second press of a fast
## double-click that lands just after the mode ended. Returns true when it consumed `mb`.
func pick_button(mb: InputEventMouseButton) -> bool:
	if mb.button_index == MOUSE_BUTTON_LEFT:
		if not mb.pressed:
			if _canvas._face_pick_mode or pick_swallow_release:
				pick_swallow_release = false
				_canvas.accept_event()
				return true
			return false
		if not _canvas._face_pick_mode:
			if not mb.double_click:
				return false
			pick_swallow_release = true  # the second click of a pick's double-click: eat it and its release
			_canvas.accept_event()
			return true
		pick_swallow_release = true
		pick_latch_until_msec = Time.get_ticks_msec() + PICK_DOUBLE_CLICK_LATCH_MSEC
		var fid := face_under_cursor()
		if fid != -1:
			_canvas.face_picked.emit(fid)
		_canvas.accept_event()
		return true
	if mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed and _canvas._face_pick_mode:
		_canvas.face_pick_cancelled.emit()
		_canvas.accept_event()
		return true
	return false


## The topmost visible, unlocked shape under the cursor, or -1 -- what a pick lands on.
func face_under_cursor() -> int:
	if _canvas._doc == null or _canvas._doc.is_svg():
		return -1
	return Picker.topmost_face(_canvas._doc, _canvas._cursor_screen, _canvas._cam.pan, _canvas._cam.zoom, _canvas._cam.base_cell_px)


## Space held with no text field owning the keyboard -- the hand tool's arming.
func _space_pan_ready() -> bool:
	if not space_down.call():
		return false
	var owner: Control = _canvas.get_viewport().gui_get_focus_owner()
	return owner == null or not (owner is LineEdit or owner is TextEdit)


## Trackpad pinch: zooms about the pointer.
func magnify(g: InputEventMagnifyGesture) -> void:
	_canvas.zoom_at(g.position, g.factor)
	_canvas.accept_event()


## Trackpad two-finger scroll: pans the view.
func pan_gesture(g: InputEventPanGesture) -> void:
	_canvas._cam.pan -= g.delta * PAN_GESTURE_GAIN
	_canvas._queue_view_redraw()
	_canvas.view_changed.emit()
	_canvas.accept_event()


func motion(mm: InputEventMouseMotion) -> void:
	_canvas._cursor_screen = mm.position
	if panning:
		_canvas._cam.pan += mm.relative
		if mm.position.distance_to(middle_press_screen) > MIDDLE_CLICK_MOVE_TOL:
			middle_moved = true
		_canvas._queue_view_redraw()
		_canvas.view_changed.emit()
		return
	var point: Vector2 = _canvas._cam.screen_to_world(mm.position).snappedf(0.1)
	if point != _canvas._cursor_point:
		_canvas._cursor_point = point
		_canvas.cursor_point_moved.emit(point)
	var cell := _canvas._cell_at(mm.position)
	if cell != _canvas._cursor_cell:
		_canvas._cursor_cell = cell
		_canvas.cursor_moved.emit(cell)
		_canvas._queue_hover_redraw()
	if _canvas._face_pick_mode:
		# The tools hear nothing while armed: hover is the shape a click would pick.
		var hit := face_under_cursor()
		_canvas.highlights.set_hover(SelectionModel.Kind.FACE if hit != -1 else Picker.NONE, hit)
		return
	if dragging:
		_canvas.pointer_dragged.emit(cell)
	else:
		# Re-pick on every motion (not just cell changes) — the pick tolerance is finer than a cell,
		# so proximity hover must track sub-cell movement or it misses edges within the current cell.
		_canvas.pointer_hovered.emit(cell)
