extends "res://tests/framework/node_test_case.gd"
## SvgWeldDialog: builds with no .tscn, open() seeds BOTH sliders and fires preview_requested,
## either slider drives preview_requested/weld_confirmed's (color_tolerance, anchor_tolerance) pair,
## set_report writes the readout AND grows the popup to fit it, Apply emits weld_confirmed,
## Esc/Cancel/click-outside all cancel without emitting -- same convention SvgMergeDialog uses.


func _dialog() -> SvgWeldDialog:
	var d := SvgWeldDialog.new()
	_mount(d)
	return d


func test_builds_its_controls_in_ready_with_no_scene_file() -> void:
	var d := _dialog()
	assert_not_null(d._color_slider)
	assert_not_null(d._anchor_slider)
	assert_not_null(d._result_label)
	assert_not_null(d._skipped_label)
	assert_not_null(d._compare_btn)


func test_open_seeds_both_sliders_from_the_given_start_values() -> void:
	var d := _dialog()
	d.open(0.1, 0.5)
	assert_true(is_equal_approx(d._color_slider.value, 0.1))
	assert_true(is_equal_approx(d._anchor_slider.value, 0.5))


func test_open_fires_preview_requested_immediately_with_the_seeded_values() -> void:
	var d := _dialog()
	var seen: Array[Array] = []
	d.preview_requested.connect(func(c: float, a: float) -> void: seen.append([c, a]))
	d.open(0.1, 0.5)
	assert_eq(seen.size(), 1)
	assert_true(is_equal_approx(seen[0][0], 0.1))
	assert_true(is_equal_approx(seen[0][1], 0.5))


func test_open_clears_prior_readout() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 2, "removed": 3, "anchors": 40, "anchors_after": 6}, 0.05, ["a skipped line"])
	d.open()
	assert_eq(d._result_label.text, "")
	assert_eq(d._skipped_label.text, "")


# --- set_report -------------------------------------------------------------------------------

func test_set_report_writes_nothing_to_weld_when_no_groups() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 0, "removed": 0, "pruned_groups": 0, "rejected": 0}, 0.0, [])
	assert_contains(d._result_label.text, "Nothing to weld")


func test_set_report_reports_a_fully_rejected_plan_distinctly() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 0, "removed": 0, "pruned_groups": 0, "rejected": 2}, 0.0, [])
	assert_contains(d._result_label.text, "failed to verify")


func test_set_report_writes_the_group_shape_and_anchor_counts() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 2, "removed": 3, "pruned_groups": 0, "rejected": 0,
		"anchors": 40, "anchors_after": 6}, 0.0, [])
	assert_contains(d._result_label.text, "2 group")
	assert_contains(d._result_label.text, "5 shape")
	assert_contains(d._result_label.text, "40 anchors")
	assert_contains(d._result_label.text, "6")


func test_set_report_shows_max_shift_only_when_positive() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 1, "removed": 1, "pruned_groups": 0, "rejected": 0,
		"anchors": 8, "anchors_after": 4}, 0.08, [])
	assert_contains(d._result_label.text, "max colour shift")
	assert_contains(d._result_label.text, "8.0%")

	d.set_report({"groups": 1, "removed": 1, "pruned_groups": 0, "rejected": 0,
		"anchors": 8, "anchors_after": 4}, 0.0, [])
	assert_false(d._result_label.text.contains("max colour shift"))


func test_set_report_notes_a_partial_reject_alongside_a_successful_weld() -> void:
	var d := _dialog()
	d.open()
	d.set_report({"groups": 1, "removed": 1, "pruned_groups": 0, "rejected": 1,
		"anchors": 8, "anchors_after": 4}, 0.0, [])
	assert_contains(d._result_label.text, "1 group(s) left untouched")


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

func test_apply_button_emits_weld_confirmed_with_both_current_slider_values() -> void:
	var d := _dialog()
	d.open()
	d._color_slider.value = 0.15
	d._anchor_slider.value = 0.6
	var seen: Array[Array] = []
	var cancelled := [false]
	d.weld_confirmed.connect(func(c: float, a: float) -> void: seen.append([c, a]))
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_apply_pressed()
	assert_eq(seen.size(), 1)
	assert_true(is_equal_approx(seen[0][0], 0.15))
	assert_true(is_equal_approx(seen[0][1], 0.6))
	assert_false(cancelled[0])


func test_cancel_button_emits_cancelled_not_weld_confirmed() -> void:
	var d := _dialog()
	d.open()
	var confirmed := [false]
	var cancelled := [false]
	d.weld_confirmed.connect(func(_c: float, _a: float) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_cancel_pressed()
	assert_false(confirmed[0])
	assert_true(cancelled[0])


func test_esc_cancels_without_emitting_weld_confirmed() -> void:
	var d := _dialog()
	d.open()
	var confirmed := [false]
	var cancelled := [false]
	d.weld_confirmed.connect(func(_c: float, _a: float) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	d._on_window_input(esc)
	assert_false(confirmed[0])
	assert_true(cancelled[0])


## Simulates a click-outside dismissal (hide() with no button pressed) -- must cancel, same
## convention ComponentDeleteDialog/SvgMergeDialog/SvgSimplifyDialog use.
func test_hide_without_a_button_press_cancels() -> void:
	var d := _dialog()
	d.open()
	var confirmed := [false]
	var cancelled := [false]
	d.weld_confirmed.connect(func(_c: float, _a: float) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d.hide()
	assert_false(confirmed[0])
	assert_true(cancelled[0])
