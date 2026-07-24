extends "res://tests/framework/node_test_case.gd"
## ColorBar: current-color swatch round-trip/emit, color-warning outline, gradient preview
## assignment, bottom-center anchoring, and recent-colors history (push/dedupe/cap/pick).


func test_paint_color_round_trips_and_emits() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.set_paint_color(Color(0.1, 0.2, 0.3, 1.0))
	assert_eq(cb.get_paint_color(), Color(0.1, 0.2, 0.3, 1.0))
	var got: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: got.append(c))
	cb._swatch.color = Color(0.4, 0.5, 0.6, 1.0)
	cb._swatch.color_changed.emit(Color(0.4, 0.5, 0.6, 1.0))
	assert_eq(got, [Color(0.4, 0.5, 0.6, 1.0)])


func test_set_paint_color_does_not_emit() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	var emitted := false
	cb.color_changed.connect(func(_c: Color) -> void: emitted = true)
	cb.set_paint_color(Color(0.7, 0.8, 0.9, 1.0))
	assert_false(emitted)


func test_color_warning_sets_and_clears_tooltip() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.set_color_warning("Matches texture “Grass Patch”.")
	assert_eq(cb._swatch.tooltip_text, "Matches texture “Grass Patch”.")
	cb.set_color_warning("")
	assert_eq(cb._swatch.tooltip_text, "Paint color")


func test_set_gradient_preview_assigns_textures() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	var linear_tex := GradientTexture2D.new()
	var radial_tex := GradientTexture2D.new()
	cb.set_gradient_preview(linear_tex, radial_tex)
	assert_eq(cb._linear_preview.texture, linear_tex)
	assert_eq(cb._radial_preview.texture, radial_tex)


## Regression: same "call after mount+settle, not at construction time" hazard as
## ViewOptionsPanel.anchor_top_right (see that panel's own test/comment) -- once mounted and
## settled, the bar must sit centered horizontally, `margin` px up from its parent's bottom edge.
func test_anchor_bottom_center_sits_margin_from_parent_bottom_and_is_centered() -> void:
	var host := Control.new()
	host.size = Vector2(400, 300)
	_mount(host)
	var cb := ColorBar.new()
	host.add_child(cb)
	await _await_frames(2)
	cb.anchor_bottom_center(10.0)
	assert_gt(cb.size.x, 0.0)
	assert_gt(cb.size.y, 0.0)
	assert_eq(cb.position.y + cb.size.y, host.size.y - 10.0)
	assert_eq(cb.position.x + cb.size.x * 0.5, host.size.x * 0.5)


func test_history_starts_empty() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	assert_eq(cb.history(), PackedStringArray())


func test_push_history_prepends_most_recent_first() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	cb.push_history(Color.GREEN)
	assert_eq(cb.history(), PackedStringArray([Color.GREEN.to_html(true), Color.RED.to_html(true)]))


func test_push_history_repeat_color_moves_to_front_not_duplicated() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	cb.push_history(Color.GREEN)
	cb.push_history(Color.RED)
	assert_eq(cb.history(), PackedStringArray([Color.RED.to_html(true), Color.GREEN.to_html(true)]))


func test_push_history_caps_at_max() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	for i in ColorBar.MAX_HISTORY + 3:
		cb.push_history(Color.from_hsv(float(i) / float(ColorBar.MAX_HISTORY + 3), 0.5, 0.5))
	assert_eq(cb.history().size(), ColorBar.MAX_HISTORY)


func test_set_history_seeds_without_emitting() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	var emitted := false
	cb.color_changed.connect(func(_c: Color) -> void: emitted = true)
	cb.set_history(PackedStringArray([Color.RED.to_html(true), Color.BLUE.to_html(true)]))
	assert_false(emitted)
	assert_eq(cb.history(), PackedStringArray([Color.RED.to_html(true), Color.BLUE.to_html(true)]))


func test_clicking_history_swatch_emits_color_changed_and_updates_current() -> void:
	var cb := ColorBar.new()
	_mount(cb)
	cb.push_history(Color.RED)
	var got: Array[Color] = []
	cb.color_changed.connect(func(c: Color) -> void: got.append(c))
	var swatch := cb._history_row.get_child(0) as Button
	swatch.pressed.emit()
	assert_eq(got, [Color.RED])
	assert_eq(cb.get_paint_color(), Color.RED)
