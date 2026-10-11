extends "res://tests/framework/node_test_case.gd"
## TraceView (.claude/docs/RASTER_TRACE.md): the shared zoom / pan of original and traced, the four layouts and the
## slider divider. Pure view maths -- nothing is rendered.


func _view(w: float = 406.0, h: float = 200.0) -> TraceView:
	var v := TraceView.new()
	_mount(v)
	v.size = Vector2(w, h)
	var img := Image.create(100, 50, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	v.set_source(img)
	return v


## The source pixel under `at` (view coordinates) in the pane holding it.
func _source_point(v: TraceView, at: Vector2) -> Vector2:
	var layer: Control = v._layer_at(at)
	var xf: Dictionary = v._origin_and_scale(layer)
	return (at - layer.position - (xf["origin"] as Vector2)) / float(xf["scale"])


func _click(pressed: bool, at: Vector2) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.position = at
	return e


func _motion(at: Vector2, rel: Vector2 = Vector2.ZERO) -> InputEventMouseMotion:
	var e := InputEventMouseMotion.new()
	e.position = at
	e.relative = rel
	return e


func test_fit_puts_the_whole_image_in_each_pane() -> void:
	var v := _view()
	# Side by side: two 200 x 200 panes (a 6 px gap); a 100 x 50 image fits by width.
	assert_true(absf(v.view_scale() - 200.0 / 100.0 * TraceView.FIT_MARGIN) < 0.001, str(v.view_scale()))
	assert_eq(v.zoom(), 1.0)
	assert_eq(v.pan(), Vector2.ZERO)


func test_wheel_zoom_keeps_the_point_under_the_cursor_fixed() -> void:
	var v := _view()
	var cursor := Vector2(60.0, 80.0)
	var before := _source_point(v, cursor)
	v.zoom_at(cursor, 2.0)
	assert_true(v.zoom() > 1.9)
	var after := _source_point(v, cursor)
	assert_true(before.distance_to(after) < 0.01, "%s -> %s" % [before, after])


func test_the_other_pane_follows_the_same_zoom_and_pan() -> void:
	var v := _view()
	v.zoom_at(Vector2(60.0, 80.0), 3.0)
	var left := _source_point(v, Vector2(30.0, 70.0))
	var right := _source_point(v, Vector2(30.0 + 206.0, 70.0))
	assert_true(left.distance_to(right) < 0.01, "the same spot of both panes shows the same image point")


func test_zoom_is_clamped_both_ways() -> void:
	var v := _view()
	for i in 80:
		v.zoom_at(Vector2(100.0, 100.0), 2.0)
	assert_eq(v.zoom(), TraceView.MAX_ZOOM)
	for i in 80:
		v.zoom_at(Vector2(100.0, 100.0), 0.5)
	assert_eq(v.zoom(), TraceView.MIN_ZOOM)


func test_fit_and_actual_size() -> void:
	var v := _view()
	v.zoom_at(Vector2(60.0, 80.0), 4.0)
	v.fit()
	assert_eq(v.zoom(), 1.0)
	assert_eq(v.pan(), Vector2.ZERO)
	v.actual_size()
	assert_true(absf(v.view_scale() - 1.0) < 0.01, str(v.view_scale()))


func test_a_drag_pans_and_cannot_fling_the_image_away() -> void:
	var v := _view()
	v._gui_input(_click(true, Vector2(50.0, 50.0)))
	v._gui_input(_motion(Vector2(70.0, 60.0), Vector2(20.0, 10.0)))
	assert_eq(v.pan(), Vector2(20.0, 10.0))
	v._gui_input(_motion(Vector2(9000.0, 60.0), Vector2(9000.0, 0.0)))
	assert_true(v.pan().x < 1000.0, "clamped: %s" % v.pan())
	v._gui_input(_click(false, Vector2(50.0, 50.0)))
	v._gui_input(_motion(Vector2(90.0, 60.0), Vector2(5.0, 0.0)))
	assert_true(v.pan().x < 1000.0, "released: a motion no longer pans")


func test_the_modes_lay_the_panes_out() -> void:
	var v := _view(400.0, 200.0)
	assert_true(v._left.visible and v._right.visible)
	assert_true(v._right.position.x > v._left.size.x, "a gap between the side-by-side panes")
	v.set_mode(TraceView.Mode.SLIDER)
	assert_eq(v._left.size.x, 400.0)
	assert_eq(v._right.position.x, 200.0, "the divider starts in the middle")
	assert_eq((v._right.area as Rect2).position.x, -200.0, "the traced pane draws as if it were the full width")
	v.set_mode(TraceView.Mode.ORIGINAL)
	assert_true(v._left.visible)
	assert_false(v._right.visible)
	v.set_mode(TraceView.Mode.TRACED)
	assert_false(v._left.visible)
	assert_true(v._right.visible)
	assert_eq(v._right.size.x, 400.0)


func test_the_slider_divider_follows_a_drag_and_stays_inside() -> void:
	var v := _view(400.0, 200.0)
	v.set_mode(TraceView.Mode.SLIDER)
	v._gui_input(_click(true, Vector2(200.0, 100.0)))
	v._gui_input(_motion(Vector2(100.0, 100.0)))
	assert_true(absf(v.split() - 0.25) < 0.001, str(v.split()))
	assert_eq(v._right.position.x, 100.0)
	v._gui_input(_motion(Vector2(-500.0, 100.0)))
	assert_eq(v.split(), 0.02)
	v._gui_input(_click(false, Vector2(0.0, 100.0)))
	assert_eq(v.pan(), Vector2.ZERO, "grabbing the divider never pans")


func test_a_new_source_refits_and_forgets_the_old_art() -> void:
	var v := _view()
	v.zoom_at(Vector2(60.0, 80.0), 4.0)
	var img := Image.create(30, 30, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	v.set_source(img)
	assert_eq(v.zoom(), 1.0)
	assert_false(v.has_art())
	v.set_source(null)
	assert_false(v.has_source())
