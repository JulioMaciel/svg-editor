extends "res://tests/framework/node_test_case.gd"
## SvgMergeDialog: builds with no .tscn, open() seeds the slider and fires preview_requested,
## the slider drives preview_requested/merge_confirmed's color_tolerance, set_report writes the
## readout AND grows the popup to fit it, Apply emits merge_confirmed, Esc/Cancel/click-outside all
## cancel without emitting -- same convention SvgSimplifyDialog uses.


func _dialog() -> SvgMergeDialog:
	var d := SvgMergeDialog.new()
	_mount(d)
	return d


func test_builds_its_controls_in_ready_with_no_scene_file() -> void:
	var d := _dialog()
	assert_not_null(d._slider)
	assert_not_null(d._result_label)
	assert_not_null(d._skipped_label)
	assert_not_null(d._compare_btn)


func test_open_seeds_the_slider_from_the_given_start_tolerance() -> void:
	var d := _dialog()
	d.open(0.1)
	assert_true(is_equal_approx(d._slider.value, 0.1))


func test_open_fires_preview_requested_immediately_with_the_seeded_tolerance() -> void:
	var d := _dialog()
	var seen: Array[float] = []
	d.preview_requested.connect(func(t: float) -> void: seen.append(t))
	d.open(0.1)
	assert_eq(seen.size(), 1)
	assert_true(is_equal_approx(seen[0], 0.1))


func test_open_clears_prior_readout() -> void:
	var d := _dialog()
	d.open(SvgMerge.DEFAULT_COLOR_TOLERANCE)
	d.set_report({"groups": 2, "removed": 3}, 0.05, ["a skipped line"])
	d.open(SvgMerge.DEFAULT_COLOR_TOLERANCE)
	assert_eq(d._result_label.text, "")
	assert_eq(d._skipped_label.text, "")


# --- set_report -------------------------------------------------------------------------------

func test_set_report_writes_nothing_to_merge_when_no_groups() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 0, "removed": 0, "pruned_groups": 0}, 0.0, [])
	assert_contains(d._result_label.text, "Nothing to merge")


func test_set_report_writes_the_group_and_shape_counts() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 2, "removed": 3, "pruned_groups": 0}, 0.0, [])
	assert_contains(d._result_label.text, "2 group")
	assert_contains(d._result_label.text, "5 shape")


func test_set_report_shows_max_shift_only_when_positive() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 1, "removed": 1, "pruned_groups": 0}, 0.08, [])
	assert_contains(d._result_label.text, "max colour shift")
	assert_contains(d._result_label.text, "8.0%")

	d.set_report({"groups": 1, "removed": 1, "pruned_groups": 0}, 0.0, [])
	assert_false(d._result_label.text.contains("max colour shift"))


func test_set_report_writes_the_skipped_lines() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 0, "removed": 0, "pruned_groups": 0}, 0.0,
		["group of 3 similar-colour shapes split by stacking into 2 run(s)"])
	assert_contains(d._skipped_label.text, "split by stacking")


# --- compare_held -------------------------------------------------------------------------------

func test_compare_button_emits_compare_held_true_then_false() -> void:
	var d := _dialog()
	d.open()
	var seen: Array[bool] = []
	d.compare_held.connect(func(on: bool) -> void: seen.append(on))
	d._compare_btn.button_down.emit()
	d._compare_btn.button_up.emit()
	assert_eq(seen, [true, false])


# --- Apply / Cancel / Esc / click-outside ------------------------------------------------------

func test_apply_button_emits_merge_confirmed_with_the_current_slider_value() -> void:
	var d := _dialog()
	d.open(SvgMerge.DEFAULT_COLOR_TOLERANCE)
	d._slider.value = 0.15
	var seen: Array[float] = []
	var cancelled := [false]
	d.merge_confirmed.connect(func(t: float) -> void: seen.append(t))
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_apply_pressed()
	assert_eq(seen.size(), 1)
	assert_true(is_equal_approx(seen[0], 0.15))
	assert_false(cancelled[0])


func test_cancel_button_emits_cancelled_not_merge_confirmed() -> void:
	var d := _dialog()
	d.open()
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func(_t: float) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_cancel_pressed()
	assert_false(confirmed[0])
	assert_true(cancelled[0])


func test_esc_cancels_without_emitting_merge_confirmed() -> void:
	var d := _dialog()
	d.open()
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func(_t: float) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	d._on_window_input(esc)
	assert_false(confirmed[0])
	assert_true(cancelled[0])


## Simulates a click-outside dismissal (hide() with no button pressed) -- must cancel, same
## convention ComponentDeleteDialog/SvgSimplifyDialog use.
func test_hide_without_a_button_press_cancels() -> void:
	var d := _dialog()
	d.open()
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func(_t: float) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d.hide()
	assert_false(confirmed[0])
	assert_true(cancelled[0])
