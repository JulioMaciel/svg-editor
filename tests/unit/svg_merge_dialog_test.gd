extends "res://tests/framework/node_test_case.gd"
## SvgMergeDialog: builds with no .tscn, open() seeds the stats/skipped lines, Apply emits
## merge_confirmed, Esc/Close/click-outside all cancel without emitting -- same convention
## ComponentDeleteDialog/SvgSimplifyDialog use.


func _dialog() -> SvgMergeDialog:
	var d := SvgMergeDialog.new()
	_mount(d)
	return d


func test_builds_its_controls_in_ready_with_no_scene_file() -> void:
	var d := _dialog()
	assert_not_null(d._stats_label)
	assert_not_null(d._skipped_label)


func test_open_seeds_the_stats_line() -> void:
	var d := _dialog()
	var groups: Array[PackedInt32Array] = [PackedInt32Array([1, 2, 3]), PackedInt32Array([4, 5])]
	d.open(groups, [])
	assert_contains(d._stats_label.text, "2 group")
	assert_contains(d._stats_label.text, "5 shape")


func test_open_seeds_the_skipped_lines() -> void:
	var d := _dialog()
	d.open([] as Array[PackedInt32Array], ["group of 3 same-colour shapes split by stacking into 2 run(s)"])
	assert_contains(d._skipped_label.text, "split by stacking")


func test_apply_button_emits_merge_confirmed() -> void:
	var d := _dialog()
	d.open([PackedInt32Array([1, 2])] as Array[PackedInt32Array], [])
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func() -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_apply_pressed()
	assert_true(confirmed[0])
	assert_false(cancelled[0])


func test_cancel_button_emits_cancelled_not_merge_confirmed() -> void:
	var d := _dialog()
	d.open([PackedInt32Array([1, 2])] as Array[PackedInt32Array], [])
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func() -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_cancel_pressed()
	assert_false(confirmed[0])
	assert_true(cancelled[0])


func test_esc_cancels_without_emitting_merge_confirmed() -> void:
	var d := _dialog()
	d.open([PackedInt32Array([1, 2])] as Array[PackedInt32Array], [])
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func() -> void: confirmed[0] = true)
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
	d.open([PackedInt32Array([1, 2])] as Array[PackedInt32Array], [])
	var confirmed := [false]
	var cancelled := [false]
	d.merge_confirmed.connect(func() -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d.hide()
	assert_false(confirmed[0])
	assert_true(cancelled[0])
