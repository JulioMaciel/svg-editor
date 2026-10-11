extends "res://tests/framework/node_test_case.gd"
## TraceWorkspace (.claude/docs/RASTER_TRACE.md): presets, knobs, the readout and the empty state. The controller driving it
## is `trace_image_controller_test.gd`.


func _workspace() -> TraceWorkspace:
	var w := TraceWorkspace.new()
	_mount(w)
	return w


func _plan(colors: int) -> Dictionary:
	var palette := PackedColorArray()
	for i in colors:
		palette.append(Color.from_hsv(float(i) / 12.0, 0.7, 0.8))
	return {"palette": palette, "refusal": "", "report": {"colors": colors, "shapes": colors, "rings": 20,
		"anchors": 1500, "w": 384, "h": 256, "ms": 612}}


func test_a_preset_sets_the_three_sliders_and_reads_as_pressed() -> void:
	var w := _workspace()
	var changed: Array = []
	w.params_changed.connect(func() -> void: changed.append(true))
	w.apply_preset(0)
	assert_eq(w.colors(), 6)
	assert_eq(w.smooth(), 1.25)
	assert_eq(w.min_area(), 12)
	assert_true(w.preset_pressed(0))
	assert_false(w.preset_pressed(1))
	assert_size(changed, 1)


func test_moving_a_slider_off_a_preset_unpresses_it() -> void:
	var w := _workspace()
	w.apply_preset(1)
	assert_true(w.preset_pressed(1))
	w._colors_slider.value = 13.0
	assert_false(w.preset_pressed(1))
	w._colors_slider.value = 12.0
	assert_true(w.preset_pressed(1), "back on the numbers: pressed again")


func test_reset_returns_to_balanced_with_the_background_removed() -> void:
	var w := _workspace()
	w.seed_knobs(3, 2.0, 30, false, 512)
	w.reset_knobs()
	assert_eq(w.colors(), 12)
	assert_eq(w.smooth(), 0.75)
	assert_eq(w.min_area(), 6)
	assert_true(w.drop_background())
	assert_eq(w.working_side(), 384)


func test_seeding_the_knobs_emits_nothing() -> void:
	var w := _workspace()
	var changed: Array = []
	w.params_changed.connect(func() -> void: changed.append(true))
	w.seed_knobs(20, 0.5, 3, true, 256)
	assert_empty(changed)
	assert_eq(w.working_side(), 256)
	assert_true(w.preset_pressed(2))


func test_an_unknown_working_size_falls_back_to_the_middle_one() -> void:
	var w := _workspace()
	w.seed_knobs(12, 0.75, 6, true, 999)
	assert_eq(w.working_side(), 384)


func test_a_good_report_shows_figures_and_every_colour_and_arms_accept() -> void:
	var w := _workspace()
	w.set_report(_plan(5), "")
	assert_true(w.summary_text().contains("5 colours"))
	assert_true(w.summary_text().contains("1.5k anchors"))
	assert_eq(w.swatch_count(), 5)
	assert_true(w.is_accept_enabled())
	assert_eq(w.refusal_text(), "")


func test_a_refusal_shows_why_and_keeps_accept_off() -> void:
	var w := _workspace()
	w.set_report(_plan(3), "")
	w.set_report({"refusal": "nothing opaque to trace", "report": {}, "palette": PackedColorArray()}, "")
	assert_true(w.refusal_text().contains("nothing opaque to trace"))
	assert_eq(w.swatch_count(), 0)
	assert_false(w.is_accept_enabled())


func test_busy_turns_accept_off() -> void:
	var w := _workspace()
	w.set_report(_plan(2), "")
	w.set_busy(true)
	assert_false(w.is_accept_enabled())
	assert_true(w.view.is_busy())
	w.set_busy(false)
	assert_false(w.view.is_busy())


func test_without_an_image_the_empty_state_shows_and_the_view_modes_are_off() -> void:
	var w := _workspace()
	assert_true(w.empty_state_visible())
	assert_false(w.view.visible)
	var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
	img.fill(Color.WHITE)
	w.set_source(img, "clipboard")
	assert_false(w.empty_state_visible())
	assert_true(w.view.visible)
	assert_false(w.is_accept_enabled(), "no trace yet")
	w.set_source(null, "")
	assert_true(w.empty_state_visible())


func test_the_buttons_emit_their_requests() -> void:
	var w := _workspace()
	var got: Array[String] = []
	w.accept_requested.connect(func() -> void: got.append("accept"))
	w.cancel_requested.connect(func() -> void: got.append("cancel"))
	w.set_report(_plan(2), "")
	w.accept_button().pressed.emit()
	w.cancel_button().pressed.emit()
	assert_eq(got, ["accept", "cancel"] as Array[String])
