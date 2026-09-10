extends "res://tests/framework/node_test_case.gd"
## SvgSimplifyDialog: builds with no .tscn, seeds from open()'s scope/tolerance, the slider drives
## Options.tolerance_texels, Simplify emits simplify_confirmed with the checkbox/slider state, and
## Esc/Close both cancel without emitting -- same convention ComponentDeleteDialog uses.


func _dialog() -> SvgSimplifyDialog:
	var d := SvgSimplifyDialog.new()
	_mount(d)
	return d


func _tree_with_one_node() -> SvgTree:
	var t := SvgTree.new()
	t.add(SvgNode.Kind.PATH)
	return t


func test_builds_its_controls_in_ready_with_no_scene_file() -> void:
	var d := _dialog()
	assert_not_null(d._structure_check)
	assert_not_null(d._degenerate_check)
	assert_not_null(d._reduce_check)
	assert_not_null(d._hidden_check)
	assert_not_null(d._slider)
	assert_true(d._structure_check.button_pressed)
	assert_true(d._degenerate_check.button_pressed)
	assert_true(d._reduce_check.button_pressed)
	assert_true(d._hidden_check.button_pressed)


func test_open_seeds_the_scope_label_for_a_selection() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array([7, 8, 9]), 16)
	assert_contains(d._scope_label.text, "Selection")
	assert_contains(d._scope_label.text, "3")


func test_open_seeds_the_scope_label_for_the_whole_document() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	assert_contains(d._scope_label.text, "Whole document")


func test_open_seeds_the_slider_from_the_given_start_tolerance() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16, 0.4)
	assert_true(is_equal_approx(d._slider.value, 0.4))
	assert_true(is_equal_approx(d.options().tolerance_texels, 0.4))


func test_the_slider_drives_options_tolerance_texels() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	d._slider.value = 1.25
	assert_true(is_equal_approx(d.options().tolerance_texels, 1.25))


func test_checkbox_state_carries_into_options() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	d._structure_check.button_pressed = false
	d._hidden_check.button_pressed = false
	var opts := d.options()
	assert_false(opts.structure)
	assert_true(opts.degenerate)
	assert_true(opts.reduce_anchors)
	assert_false(opts.drop_hidden)


func test_simplify_button_emits_simplify_confirmed_with_the_current_options() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	d._reduce_check.button_pressed = false
	d._slider.value = 0.6
	var seen: Array[SvgSimplify.Options] = []
	d.simplify_confirmed.connect(func(opts: SvgSimplify.Options) -> void: seen.append(opts))
	d._on_simplify_pressed()
	assert_eq(seen.size(), 1)
	assert_false(seen[0].reduce_anchors)
	assert_true(is_equal_approx(seen[0].tolerance_texels, 0.6))


func test_close_button_emits_cancelled_not_simplify_confirmed() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	var confirmed := [false]
	var cancelled := [false]
	d.simplify_confirmed.connect(func(_opts: SvgSimplify.Options) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_close_pressed()
	assert_false(confirmed[0])
	assert_true(cancelled[0])


func test_esc_cancels_without_emitting_simplify_confirmed() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	var confirmed := [false]
	var cancelled := [false]
	d.simplify_confirmed.connect(func(_opts: SvgSimplify.Options) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.keycode = KEY_ESCAPE
	d._on_window_input(esc)
	assert_false(confirmed[0])
	assert_true(cancelled[0])


## Simulates a click-outside dismissal (hide() with no button pressed) -- must cancel, same
## convention ComponentDeleteDialog/RenderCategoryPopup use.
func test_hide_without_a_button_press_cancels() -> void:
	var d := _dialog()
	d.open(_tree_with_one_node(), PackedInt32Array(), 16)
	var confirmed := [false]
	var cancelled := [false]
	d.simplify_confirmed.connect(func(_opts: SvgSimplify.Options) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d.hide()
	assert_false(confirmed[0])
	assert_true(cancelled[0])
