extends "res://tests/framework/node_test_case.gd"
## FitCanvasPanel -- the Fit Canvas overlay. Covers the target slider over the asset's own ladder,
## the Detail slider, the shared debounce, the report readout fed straight from a FitCanvas.plan()
## dictionary, Apply's enablement, and the button signals. No document is involved: the panel holds
## no document reference at all. See .claude/docs/FIT_CANVAS.md.


func _panel() -> FitCanvasPanel:
	var p := FitCanvasPanel.new()
	_mount(p)
	return p


func _ladder(p: FitCanvasPanel) -> void:
	p.set_ladder(PackedInt32Array([8, 16, 32]), Vector2i(48, 37), 64)


# --- the ladder ----------------------------------------------------------------

func test_with_no_ladder_the_slider_is_locked_and_the_target_is_zero() -> void:
	var p := _panel()
	assert_eq(p.target_cells(), 0)
	assert_false(p.target_slider().editable)
	assert_eq(p.target_text(), "--")


func test_set_ladder_selects_the_largest_option_and_names_the_current_frame() -> void:
	var p := _panel()
	_ladder(p)
	assert_eq(p.target_cells(), 32)
	assert_eq(p.target_text(), "32 cells")
	assert_true(p.target_slider().editable)
	assert_eq(int(p.target_slider().max_value), 2)
	assert_contains(p.now_text(), "48 x 37")
	assert_contains(p.now_text(), "fits 64")


func test_set_ladder_keeps_the_previous_target_while_it_is_still_offered() -> void:
	var p := _panel()
	_ladder(p)
	p.target_slider().set_value_no_signal(1.0)
	assert_eq(p.target_cells(), 16)
	p.set_ladder(PackedInt32Array([8, 16, 32, 64]), Vector2i(90, 80), 128)  # the asset grew
	assert_eq(p.target_cells(), 16)
	p.set_ladder(PackedInt32Array([8]), Vector2i(12, 12), 16)  # 16 is gone -> the largest left
	assert_eq(p.target_cells(), 8)


func test_set_ladder_never_emits() -> void:
	var p := FitCanvasPanel.new()
	var hits: Array[int] = []
	p.params_changed.connect(func() -> void: hits.append(1))
	p.set_ladder(PackedInt32Array([8, 16]), Vector2i(20, 20), 32)
	assert_empty(hits)
	p.free()


# --- the controls --------------------------------------------------------------

func test_detail_starts_at_the_default_and_spans_zero_to_a_hundred() -> void:
	var p := _panel()
	assert_eq(p.strength(), FitCanvas.DEFAULT_STRENGTH)
	assert_eq(p.detail_slider().min_value, 0.0)
	assert_eq(p.detail_slider().max_value, 100.0)


func test_detail_zero_reads_off() -> void:
	var p := _panel()
	p.detail_slider().value = 0.0
	assert_eq(p._detail_value.text, "off")
	p.detail_slider().value = 45.0
	assert_eq(p._detail_value.text, "45%")


func test_whole_cells_starts_off_and_follows_the_checkbox() -> void:
	var p := _panel()
	assert_false(p.whole_cells())
	p.whole_cells_box().button_pressed = true
	assert_true(p.whole_cells())


## GridFilterPanel's generation-guarded debounce, synchronous when there is no tree -- which is also
## what makes it testable unmounted. All three controls share ONE signal, since they share one plan.
func test_every_control_debounces_into_one_params_changed_when_there_is_no_tree() -> void:
	var p := FitCanvasPanel.new()
	var hits: Array[int] = []
	p.params_changed.connect(func() -> void: hits.append(1))
	p._on_detail_changed(60.0)
	p._on_target_changed(0.0)
	p._schedule_update()
	assert_eq(hits.size(), 3)
	p.free()


# --- the report ----------------------------------------------------------------

func _plan_dict() -> Dictionary:
	return {"refusal": "", "changed": true, "before_frame": Vector2i(48, 37),
		"after_frame": Vector2i(31, 24), "before_bake": Vector2i(256, 197),
		"after_bake": Vector2i(248, 192), "before_texels": 5.3, "after_texels": 8.0,
		"before_vertices": 812, "after_vertices": 344, "shapes_simplified": 6, "curved": 90}


func test_apply_starts_disabled_and_stays_disabled_for_an_unchanged_plan() -> void:
	var p := _panel()
	assert_true(p.apply_button().disabled)
	p.set_report({"refusal": "", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "Already fits")


func test_a_changed_plan_enables_apply_and_shows_frame_density_and_vertices() -> void:
	var p := _panel()
	p.set_report(_plan_dict())
	assert_false(p.apply_button().disabled)
	assert_contains(p.report_text(), "48 x 37 -> 31 x 24 cells")
	assert_contains(p.report_text(), "5.3 -> 8.0 texels/cell")
	assert_contains(p.report_text(), "812 -> 344")
	assert_contains(p.report_text(), "58%")  # (812-344)/812
	assert_contains(p.report_text(), "6 shape(s) simplified")


func test_the_atlas_footprint_is_the_bake_area_ratio() -> void:
	var p := _panel()
	var d := _plan_dict()
	d["before_bake"] = Vector2i(256, 256)
	d["after_bake"] = Vector2i(128, 128)
	p.set_report(d)
	assert_contains(p.report_text(), "atlas area 25%")


func test_a_refused_plan_shows_its_reason_and_disables_apply() -> void:
	var p := _panel()
	p.set_report(_plan_dict())
	p.set_report({"refusal": "8 cells is too small for this asset", "changed": false})
	assert_true(p.apply_button().disabled)
	assert_contains(p.report_text(), "too small")


## Shapes the snap repair nudged back into shape are reported as part of the result, not as a warning.
func test_nudged_shapes_are_counted_in_the_detail_line() -> void:
	var p := _panel()
	var d := _plan_dict()
	d["rescued"] = 1
	d["repaired"] = 2
	p.set_report(d)
	assert_contains(p.report_text(), "3 shape(s) nudged on the 0.1 grid")


func test_warnings_appear_and_are_cleared_when_they_stop_applying() -> void:
	var p := _panel()
	var d := _plan_dict()
	d["budget_exceeded"] = true
	d["borders_frozen"] = 2
	d["snap_reverted"] = 1
	d["borders_lost"] = 1
	d["degraded"] = 2
	p.set_report(d)
	assert_contains(p.report_text(), "Too many vertices")
	assert_contains(p.report_text(), "2 Border(s)")
	assert_contains(p.report_text(), "whole-cell grid")
	assert_contains(p.report_text(), "Layer Border(s) could not be rebuilt")
	assert_contains(p.report_text(), "2 shape(s) cross themselves at this size")
	p.set_report(_plan_dict())
	assert_false(p.report_text().contains("Too many vertices"))  # cleared, not just hidden


# --- buttons -------------------------------------------------------------------

func test_the_buttons_emit_their_own_signals() -> void:
	var p := _panel()
	var got: Array[String] = []
	p.apply_requested.connect(func() -> void: got.append("apply"))
	p.cancel_requested.connect(func() -> void: got.append("cancel"))
	p.close_requested.connect(func() -> void: got.append("close"))
	p.set_report(_plan_dict())  # Apply is disabled until a plan changes something
	p.apply_button().pressed.emit()
	p.cancel_button().pressed.emit()
	p.close_button().pressed.emit()
	assert_eq(got, ["apply", "cancel", "close"])


## A compact operation page of the bottom dock: titled, and a fixed height whatever the plan reports (its
## detail and warning lines are many and long -- they scroll inside the readout instead of resizing the canvas).
func test_is_a_compact_page_whose_height_ignores_the_report() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(900, 400)
	_mount(col)
	var p := FitCanvasPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Fit Canvas")
	assert_eq(p.body_height(), ContextPage.COMPACT_BODY_H)
	var h := p.get_combined_minimum_size().y
	p.set_report({"refusal": "word ".repeat(120)})
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)
