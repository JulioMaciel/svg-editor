extends "res://tests/framework/node_test_case.gd"
## SvgSimplifyDialog: builds with no .tscn, seeds from open()'s scope/tolerance, the slider drives
## Options.tolerance_texels, `preview_requested`/`compare_held` fire on load and on control changes,
## `set_report` writes the readout AND grows the popup to fit it, Simplify emits simplify_confirmed
## with the checkbox/slider state, and Esc/Close/click-outside all cancel without emitting -- same
## convention ComponentDeleteDialog uses.
##
## The dialog holds no tree itself (see its own class doc) -- open() takes a plain scope
## count/is_selection pair instead of a tree+scope+px_per_cell triple.


func _dialog() -> SvgSimplifyDialog:
	var d := SvgSimplifyDialog.new()
	_mount(d)
	return d


func test_builds_its_controls_in_ready_with_no_scene_file() -> void:
	var d := _dialog()
	assert_not_null(d._structure_check)
	assert_not_null(d._degenerate_check)
	assert_not_null(d._reduce_check)
	assert_not_null(d._hidden_check)
	assert_not_null(d._slider)
	assert_not_null(d._compare_btn)
	assert_true(d._structure_check.button_pressed)
	assert_true(d._degenerate_check.button_pressed)
	assert_true(d._reduce_check.button_pressed)
	assert_true(d._hidden_check.button_pressed)


func test_open_seeds_the_scope_label_for_a_selection() -> void:
	var d := _dialog()
	d.open(3, true, 0.25)
	assert_contains(d._scope_label.text, "Selection")
	assert_contains(d._scope_label.text, "3")


func test_open_seeds_the_scope_label_for_the_whole_document() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	assert_contains(d._scope_label.text, "Whole document")


func test_open_seeds_the_slider_from_the_given_start_tolerance() -> void:
	var d := _dialog()
	d.open(1, false, 0.4)
	assert_true(is_equal_approx(d._slider.value, 0.4))
	assert_true(is_equal_approx(d.options().tolerance_texels, 0.4))


func test_the_slider_drives_options_tolerance_texels() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	d._slider.value = 1.25
	assert_true(is_equal_approx(d.options().tolerance_texels, 1.25))


func test_checkbox_state_carries_into_options() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	d._structure_check.button_pressed = false
	d._hidden_check.button_pressed = false
	var opts := d.options()
	assert_false(opts.structure)
	assert_true(opts.degenerate)
	assert_true(opts.reduce_anchors)
	assert_false(opts.drop_hidden)


# --- preview_requested / compare_held ------------------------------------------------------------

func test_open_fires_preview_requested_immediately_with_the_seeded_options() -> void:
	var d := _dialog()
	var seen: Array[SvgSimplify.Options] = []
	d.preview_requested.connect(func(o: SvgSimplify.Options) -> void: seen.append(o))
	d.open(1, false, 0.4)
	assert_eq(seen.size(), 1)
	assert_true(is_equal_approx(seen[0].tolerance_texels, 0.4))


func test_a_checkbox_toggle_is_reflected_in_options_right_away() -> void:
	# _mount gives this fixture a live SceneTree, so the toggle's own preview_requested is
	# debounced (a SceneTreeTimer, not synchronous) -- but options() itself never waits on that.
	var d := _dialog()
	d.open(1, false, 0.25)
	d._structure_check.button_pressed = false
	assert_false(d.options().structure)


func test_compare_button_emits_compare_held_true_then_false() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	var seen: Array[bool] = []
	d.compare_held.connect(func(on: bool) -> void: seen.append(on))
	d._compare_btn.button_down.emit()
	d._compare_btn.button_up.emit()
	assert_eq(seen, [true, false])


# --- set_report -----------------------------------------------------------------------------------

func test_set_report_writes_nothing_to_simplify_when_not_changed() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	d.set_report({"changed": false})
	assert_contains(d._result_label.text, "Nothing to simplify")


func test_set_report_writes_the_before_after_counts() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	d.set_report({"changed": true, "nodes": 10, "subpaths": 20, "anchors": 300,
		"nodes_after": 4, "subpaths_after": 6, "anchors_after": 40, "warnings": []})
	assert_contains(d._result_label.text, "10 nodes")
	assert_contains(d._result_label.text, "4, 6, 40")


func test_set_report_appends_warning_lines() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	d.set_report({"changed": true, "nodes": 1, "subpaths": 1, "anchors": 1,
		"nodes_after": 1, "subpaths_after": 1, "anchors_after": 1,
		"warnings": ["hidden-shape pass skipped: too many nodes"]})
	assert_contains(d._result_label.text, "hidden-shape pass skipped")


## The sizing regression this dialog shipped with: `open()` sizes the popup before the real readout
## text exists, and a `maxi(content_h, 260)` floor masked the gap. A multi-line report (readout +
## several warnings) must not exceed the box's own measured minimum height.
func test_a_tall_report_grows_the_popup_to_fit_its_own_content() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
	d.popup_centered(Vector2i(340, 260))
	d.set_report({"changed": true, "nodes": 1, "subpaths": 1, "anchors": 1,
		"nodes_after": 1, "subpaths_after": 1, "anchors_after": 1,
		"warnings": ["warning one", "warning two", "warning three", "warning four", "warning five"]})
	var content_h := int(d._box.get_combined_minimum_size().y) + 16
	assert_true(d.size.y >= mini(content_h, d.get_tree().root.size.y))


# --- Simplify / Cancel / Esc / click-outside -------------------------------------------------------

func test_simplify_button_emits_simplify_confirmed_with_the_current_options() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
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
	d.open(1, false, 0.25)
	var confirmed := [false]
	var cancelled := [false]
	d.simplify_confirmed.connect(func(_opts: SvgSimplify.Options) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d._on_close_pressed()
	assert_false(confirmed[0])
	assert_true(cancelled[0])


func test_esc_cancels_without_emitting_simplify_confirmed() -> void:
	var d := _dialog()
	d.open(1, false, 0.25)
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
	d.open(1, false, 0.25)
	var confirmed := [false]
	var cancelled := [false]
	d.simplify_confirmed.connect(func(_opts: SvgSimplify.Options) -> void: confirmed[0] = true)
	d.cancelled.connect(func() -> void: cancelled[0] = true)
	d.hide()
	assert_false(confirmed[0])
	assert_true(cancelled[0])
