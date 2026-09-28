class_name DockResizeHandle
extends Control
## A thin vertical grip on a dock column's LEFT edge: dragging it left widens the column, right
## narrows it, clamped to [min width, MAX_FRACTION of the window]. The width IS the column's
## `custom_minimum_size.x` -- the HBox docks fit their content beyond that floor, so raising the floor
## is what widens one, and the canvas (the one expand-fill child) gives up the room. Remembered per
## column slug (`UI_DOCK_WIDTH_PREFIX`) on release, restored on construction. Lives INSIDE its column
## so hiding the column (ribbon toggle) hides the grip too.

const W := 5.0
const MAX_FRACTION := 0.6

var _target: Control
var _min_width := 0.0
var _key := &""
var _dragging := false
var _start_mouse_x := 0.0
var _start_width := 0.0
var _hovered := false
## Test seam: a fixed upper bound in px instead of MAX_FRACTION of the window (a headless test's
## window is far narrower than the dock). Negative = derive it from the window.
var max_width_override := -1.0


func _init(target: Control, min_width: float, slug: String) -> void:
	_target = target
	_min_width = min_width
	_key = StringName(SettingsKeys.UI_DOCK_WIDTH_PREFIX + slug)
	custom_minimum_size = Vector2(W, 0.0)
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_HSIZE
	mouse_entered.connect(func() -> void:
		_hovered = true
		queue_redraw())
	mouse_exited.connect(func() -> void:
		_hovered = false
		queue_redraw())
	var saved := Settings.get_int(SettingsKeys.SECTION_UI, _key, 0)
	if saved > 0:
		_target.custom_minimum_size = Vector2(maxf(float(saved), _min_width), _target.custom_minimum_size.y)


func width() -> float:
	return _target.custom_minimum_size.x


## Sets the column's width floor, clamped; returns the width applied.
func set_width(w: float) -> float:
	var cw := clampf(w, _min_width, maxf(_min_width, _max_width()))
	_target.custom_minimum_size = Vector2(cw, _target.custom_minimum_size.y)
	return cw


func is_dragging() -> bool:
	return _dragging


func _max_width() -> float:
	if max_width_override >= 0.0:
		return max_width_override
	if not is_inside_tree():
		return INF
	return get_viewport().get_visible_rect().size.x * MAX_FRACTION


func _gui_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed:
			_dragging = true
			_start_mouse_x = mb.global_position.x
			_start_width = maxf(_target.size.x, width())
		elif _dragging:
			_dragging = false
			_commit()
		queue_redraw()
		accept_event()
		return
	var mm := event as InputEventMouseMotion
	if mm != null and _dragging:
		set_width(_start_width - (mm.global_position.x - _start_mouse_x))
		accept_event()


func _commit() -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, _key, roundi(width()))
	DebugLog.line("[dock] %s width=%d" % [String(_key).trim_prefix(SettingsKeys.UI_DOCK_WIDTH_PREFIX), roundi(width())])


func _draw() -> void:
	if _hovered or _dragging:
		draw_rect(Rect2(W * 0.5 - 1.0, 0.0, 2.0, size.y), ThemeProvider.COLOR_ACCENT)
