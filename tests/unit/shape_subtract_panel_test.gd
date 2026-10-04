extends "res://tests/framework/node_test_case.gd"
## ShapeSubtractPanel: the read-only pick summary, the log-mapped MIN_AREA..MAX_AREA min-area
## slider, the report readout driving Apply's enablement, and Cancel/Close. The debounced slider
## path shares GridFilterPanel/SvgFilterPanel's exact generation-guarded idiom -- not re-tested here
## beyond confirming the tree-less synchronous fallback. See .claude/docs/SUBTRACT.md.


func _panel() -> ShapeSubtractPanel:
	var p := ShapeSubtractPanel.new()
	_mount(p)
	return p


# --- the pick summary ------------------------------------------------------------

func test_picks_start_blank() -> void:
	var p := _panel()
	assert_eq(p.cutter_label().text, "--")
	assert_eq(p.targets_label().text, "--")


func test_set_picks_names_the_cutter_and_counts_the_targets() -> void:
	var p := _panel()
	p.set_picks("Arm", 3)
	assert_eq(p.cutter_label().text, "Arm")
	assert_eq(p.targets_label().text, "3 shape(s)")


func test_set_picks_names_subtract_zs_whole_asset_fallback() -> void:
	var p := _panel()
	p.set_picks("", 4, true)
	assert_eq(p.targets_label().text, "4 shape(s), whole asset")


func test_an_empty_pick_clears_the_summary() -> void:
	var p := _panel()
	p.set_picks("Arm", 3)
	p.set_picks("", 0)
	assert_eq(p.cutter_label().text, "--")
	assert_eq(p.targets_label().text, "--")


# --- the cutter row (a TargetPickRow, TARGET_PICK.md) ---------------------------------------------

func test_the_cutter_row_is_a_pick_row_named_cutter() -> void:
	var p := _panel()
	assert_eq(p.cutter_row().caption_label().text, "Cutter")
	assert_true(p.cutter_row().pick_button().toggle_mode)
	assert_eq(p.cutter_label().get_parent(), p.cutter_row(), "the label seam is the row's own value label")


func test_the_pick_button_emits_pick_toggled() -> void:
	var p := _panel()
	var seen: Array[bool] = []
	p.pick_toggled.connect(func(on: bool) -> void: seen.append(on))
	p.cutter_row().pick_button().button_pressed = true
	p.cutter_row().pick_button().button_pressed = false
	assert_eq(seen, [true, false] as Array[bool])


func test_set_picking_and_set_pick_enabled_are_silent_and_drive_the_button() -> void:
	var p := _panel()
	var seen: Array[bool] = []
	p.pick_toggled.connect(func(on: bool) -> void: seen.append(on))
	p.set_picking(true)
	assert_true(p.cutter_row().pick_button().button_pressed)
	assert_eq(p.cutter_row().pick_button().text, TargetPickRow.PICKING_TEXT)
	p.set_pick_enabled(false)
	assert_true(p.cutter_row().pick_button().disabled)
	assert_empty(seen)


func test_guidance_reads_dim_and_a_real_refusal_red() -> void:
	var p := _panel()
	p.set_report({"refusal": ShapeSubtract.GUIDE_PICK, "guide": true})
	assert_eq(p._refusal_label.get_theme_color(&"font_color"), ThemeProvider.COLOR_TEXT)
	p.set_report({"refusal": "Nothing left to cut", "guide": false})
	assert_eq(p._refusal_label.get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING)
	assert_true(p.apply_button().disabled)


## The hint names the new two-step flow, in plain Subtract and (unchanged) in Z.
func test_the_plain_hint_says_pick_the_cutter() -> void:
	var p := _panel()
	p.set_mode(false)
	assert_eq(p._hint_label.text, "Select the shapes to cut, then pick the cutter")

# --- the slider --------------------------------------------------------------------

## The raw HSlider is log-space (0..AREA_LOG_STEPS); `min_area()` is what actually matters -- it must
## span the full MIN_AREA..MAX_AREA range and start at DEFAULT_AREA.
func test_slider_spans_min_area_to_max_area_log_mapped() -> void:
	var p := _panel()
	assert_lt(absf(p.min_area() - ShapeSubtract.DEFAULT_AREA), 0.001)
	p.area_slider().value = p.area_slider().min_value
	assert_lt(absf(p.min_area() - ShapeSubtract.MIN_AREA), 0.001)
	p.area_slider().value = p.area_slider().max_value
	assert_lt(absf(p.min_area() - ShapeSubtract.MAX_AREA), 0.001)


## A real Subtract Z case (2026-09-19): a fringe/tassel overlay perforates a solid backdrop into
## several disconnected slivers under 51 cells² each -- the slider must be able to reach past them
## without also reaching the hundreds-of-cells² regions that are real content, not garbage.
func test_slider_reaches_a_fifty_cell_sliver_without_reaching_a_five_hundred_cell_region() -> void:
	var p := _panel()
	p.area_slider().value = p.area_slider().max_value
	assert_gt(p.min_area(), 51.0)


func test_slider_change_handler_emits_min_area_changed_synchronously_without_a_tree() -> void:
	# Not mounted -- get_tree() == null, so _schedule_update's synchronous fallback fires. Calls
	# the slider's own value_changed handler directly rather than setting Range.value: an HSlider
	# never added to a tree doesn't emit value_changed at all (a plain Godot Range/Node fact, not
	# specific to this panel), which is exactly the scope GridFilterPanel's own header note
	# restricts its debounce testing to ("not re-tested here").
	var p := ShapeSubtractPanel.new()
	var got: Array[float] = []
	p.min_area_changed.connect(func(a: float) -> void: got.append(a))
	p.area_slider().value = p.area_slider().max_value  # stores it even though value_changed won't fire unmounted
	p._on_area_changed(p.area_slider().max_value)
	assert_eq(got.size(), 1)
	assert_lt(absf(got[0] - ShapeSubtract.MAX_AREA), 0.001)


# --- the report --------------------------------------------------------------------

func test_set_report_counts_regions_parts_and_kept_curves_and_enables_apply() -> void:
	var p := _panel()
	p.set_report({
		"refusal": "", "changed": true, "faces": [{}, {}], "outers": 3,
		"parts": 1, "discarded": 2, "vanished": 0, "flattened": 0, "refit": 2,
	})
	assert_false(p.apply_button().disabled)
	assert_contains(p.report_text(), "2 shape(s) -> 3 region(s)")
	assert_contains(p.report_text(), "1 split around a hole")
	assert_contains(p.report_text(), "2 kept curves")
	assert_contains(p.report_text(), "2 dropped")


func test_set_report_warns_only_when_a_curve_was_actually_lost() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": true, "faces": [{}], "outers": 1, "flattened": 0, "refit": 1})
	assert_false(p.report_text().contains("could not keep their curves"))
	p.set_report({"refusal": "", "changed": true, "faces": [{}], "outers": 1, "flattened": 1, "refit": 0})
	assert_contains(p.report_text(), "1 curved shape(s) could not keep their curves")


func test_set_report_with_a_refusal_disables_apply_and_shows_the_reason() -> void:
	var p := _panel()
	p.set_report({"refusal": "Select 2+ shapes -- the front one cuts the rest", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Select 2+ shapes -- the front one cuts the rest")


func test_set_report_with_nothing_changed_and_no_refusal_says_so() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Nothing to subtract")


func test_cancel_and_close_buttons_emit() -> void:
	var p := _panel()
	var got_cancel: Array[bool] = []
	var got_close: Array[bool] = []
	p.cancel_requested.connect(func() -> void: got_cancel.append(true))
	p.close_requested.connect(func() -> void: got_close.append(true))
	p.cancel_button().emit_signal("pressed")
	p.close_button().emit_signal("pressed")
	assert_eq(got_cancel.size(), 1)
	assert_eq(got_close.size(), 1)


# --- the two modes (Subtract / Subtract Z) -----------------------------------------
# One panel serves both toolbar buttons -- their plan dictionaries are the same shape, so only the
# labels differ. See .claude/docs/SUBTRACT.md "Subtract Z".

func test_set_mode_z_retitles_and_hides_the_cutter_row() -> void:
	var p := _panel()
	assert_false(p.is_z_mode())
	p.set_mode(true)
	assert_true(p.is_z_mode())
	assert_false(p.cutter_label().get_parent().visible)  # no single cutter to name in Z mode
	p.set_mode(false)
	assert_false(p.is_z_mode())
	assert_true(p.cutter_label().get_parent().visible)


## The report is shared verbatim between the two modes -- Apply still keys off `changed` alone.
func test_z_mode_still_reports_and_enables_apply() -> void:
	var p := _panel()
	p.set_mode(true)
	p.set_picks("", 2)
	assert_eq(p.targets_label().text, "2 shape(s)")
	p.set_report({"changed": true, "faces": [{}, {}], "outers": 3})
	assert_false(p.apply_button().disabled)
	assert_contains(p.report_text(), "2 shape(s) -> 3 region(s)")


## Switching mode moves the slider to that op's own default: Z keeps every visible region, so its
## default is the floor; plain Subtract keeps its 0.1.
func test_a_mode_switch_moves_the_slider_to_that_modes_default() -> void:
	var p := _panel()
	assert_lt(absf(p.min_area() - ShapeSubtract.DEFAULT_AREA), 0.001)
	p.set_mode(true)
	assert_lt(absf(p.min_area() - ShapeSubtract.Z_DEFAULT_AREA), 0.0001)
	p.set_mode(false)
	assert_lt(absf(p.min_area() - ShapeSubtract.DEFAULT_AREA), 0.001)


## A shape Z leaves as it is (a Border, a Stroke, a ring that will not rebuild exactly) is named, not
## silently skipped.
func test_z_report_counts_the_shapes_kept_as_is() -> void:
	var p := _panel()
	p.set_mode(true)
	p.set_report({"changed": true, "faces": [{}], "outers": 1, "kept_border": 2, "kept_stroke": 1, "kept_complex": 1})
	assert_contains(p.report_text(), "4 kept as is")


# --- layout --------------------------------------------------------------------

## A compact operation page of the bottom dock: titled per mode, and the same height in both modes and for
## any report (Z hides the cutter row; a wrapped refusal scrolls inside the readout) -- the canvas must not
## resize under the user's slider.
func test_is_a_compact_page_whose_height_ignores_the_mode_and_the_report() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(900, 400)
	_mount(col)
	var p := ShapeSubtractPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Subtract Shapes")
	assert_eq(p.body_height(), ContextPage.COMPACT_BODY_H)
	var h := p.get_combined_minimum_size().y
	p.set_report({"refusal": "word ".repeat(80)})
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)
	p.set_mode(true)
	await _await_frames(2)
	assert_eq(p.title_label().text, "Subtract Z")
	assert_eq(p.get_combined_minimum_size().y, h)
