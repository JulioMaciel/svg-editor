class_name AngleGauge
extends Control
## A semicircular "speedometer" dial (colored red->green risk-gradient band, tick marks, a needle,
## and a digital read-out) for picking a value on a fixed step grid by click/drag -- draw + hit-test
## are both self-contained here, same "no external layout dependency" shape CanvasView's on-canvas
## overlays use. Used by ChainSelectAnglePanel for the double-click chain-select angle threshold.
##
## Angle convention: Godot's own draw_arc/draw_line take angles in its native screen convention
## (0 = right, increasing = clockwise, since +Y is down) -- `_raw_theta(t)` maps the gauge's [0,1]
## sweep fraction (0 = left end, 1 = right end) through the TOP (matching the reference "rainbow"
## gauge shape) onto that native convention: -PI (left) -> -PI/2 (top) -> 0 (right). Hit-testing
## inverts the same formula from a raw `atan2(dy, dx)`, so drawing and input always agree.

signal value_changed(v: int)

const _BAND_COLORS: Array[Color] = [
	Color("e53935"), Color("fb8c00"), Color("fdd835"),
	Color("c0ca33"), Color("7cb342"), Color("43a047"),
]
const _MAJOR_STEP := 90  # value-degrees between tick marks
const _BAND_WIDTH := 10.0
const _BOTTOM_MARGIN := 4.0
const _SIDE_MARGIN := 4.0

var min_value := 0
var max_value := 360
var step := 15
var value := 45

var _dragging := false


func _init() -> void:
	custom_minimum_size = Vector2(150, 84)
	mouse_filter = Control.MOUSE_FILTER_STOP


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_dragging = event.pressed
		if event.pressed:
			_set_from_mouse(event.position)
		accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_set_from_mouse(event.position)
		accept_event()


## Seeds the gauge's value (e.g. from Settings at boot) without emitting value_changed.
func set_value(v: int) -> void:
	var snapped := _snap(v)
	if snapped == value:
		return
	value = snapped
	queue_redraw()


## Public seam (mirrors what a real click/drag does, but callable directly from tests without
## depending on real InputEvent delivery) -- converts a raw local-space point the same way
## _gui_input does, and DOES emit value_changed on an actual change, same as a real drag.
func set_from_local_point(pos: Vector2) -> void:
	_set_from_mouse(pos)


func _set_from_mouse(pos: Vector2) -> void:
	var d := pos - _center()
	var raw_theta := atan2(d.y, d.x)
	# Valid sweep is raw_theta in [-PI, 0] (left through top to right, see class doc). A drag into
	# the bottom half (raw_theta > 0) clamps to whichever end it's nearer: past the bottom-most
	# point (PI/2) snaps to the left end, short of it snaps to the right end.
	if raw_theta > 0.0:
		raw_theta = -PI if raw_theta >= PI * 0.5 else 0.0
	var t := clampf((raw_theta + PI) / PI, 0.0, 1.0)
	var raw_value := float(min_value) + t * float(max_value - min_value)
	var new_value := _snap(int(round(raw_value)))
	if new_value == value:
		return
	value = new_value
	queue_redraw()
	value_changed.emit(value)


func _snap(v: int) -> int:
	var stepped := int(round(float(v - min_value) / float(step))) * step + min_value
	return clampi(stepped, min_value, max_value)


## Draw and hit-test both size themselves off `custom_minimum_size`, NOT the live `size` --
## nothing in this control's container chain ever grants it more room than its declared minimum
## (no SIZE_EXPAND_FILL flag anywhere between it and ChainSelectAnglePanel), but a Container's
## top-down child-resize pass is deferred a frame behind a visibility/size change that triggers it
## (unlike the bottom-up get_combined_minimum_size() query, which is always fresh) -- reading
## `size` here risked one real frame of drawing at a stale (often zero) size right after
## ChainSelectAnglePanel expands. `custom_minimum_size` is set once in _init() and never changes,
## so it's always correct immediately.
func _gauge_size() -> Vector2:
	return custom_minimum_size


func _radius() -> float:
	var s := _gauge_size()
	return minf(s.x * 0.5 - _SIDE_MARGIN, s.y - _BOTTOM_MARGIN - 6.0)


func _center() -> Vector2:
	var s := _gauge_size()
	return Vector2(s.x * 0.5, s.y - _BOTTOM_MARGIN)


## Gauge angle (Godot's native draw convention) for sweep fraction `t` (0 = left end, 1 = right
## end, 0.5 = top) -- see class doc.
static func _raw_theta(t: float) -> float:
	return PI * t - PI


func _draw() -> void:
	var center := _center()
	var r := _radius()
	var r_mid := r - _BAND_WIDTH * 0.5
	var n := _BAND_COLORS.size()
	for i in n:
		var theta0 := _raw_theta(float(i) / float(n))
		var theta1 := _raw_theta(float(i + 1) / float(n))
		draw_arc(center, r_mid, theta0, theta1, 12, _BAND_COLORS[i], _BAND_WIDTH)

	var span := max_value - min_value
	var n_ticks := span / _MAJOR_STEP if span > 0 else 0
	for i in n_ticks + 1:
		var t := float(i) / float(n_ticks) if n_ticks > 0 else 0.0
		var theta := _raw_theta(t)
		var dir := Vector2(cos(theta), sin(theta))
		draw_line(center + dir * (r - _BAND_WIDTH - 2.0), center + dir * (r + 2.0), ThemeProvider.COLOR_TEXT, 1.5)

	var t_val := 0.0 if span == 0 else float(value - min_value) / float(span)
	var theta_v := _raw_theta(t_val)
	var dir_v := Vector2(cos(theta_v), sin(theta_v))
	draw_line(center, center + dir_v * r_mid, ThemeProvider.COLOR_TEXT_BRIGHT, 2.5)
	draw_circle(center, 4.0, ThemeProvider.COLOR_TEXT_BRIGHT)

	var font := get_theme_default_font()
	if font != null:
		draw_string(font, Vector2(0.0, center.y - 2.0), "%d°" % value,
			HORIZONTAL_ALIGNMENT_CENTER, _gauge_size().x, 12, ThemeProvider.COLOR_TEXT_BRIGHT)
