extends "res://tests/framework/node_test_case.gd"
## TargetPickPanel: the dock page Grow (and Hull / Bridge) share -- title and rows per op, the Pick
## row, the option checkbox, the report fed straight from a TargetOps.plan dictionary, Apply's enablement
## and the button signals. No document is involved: the panel holds no document reference. See
## .claude/docs/TARGET_PICK.md.


func _panel() -> TargetPickPanel:
	var p := TargetPickPanel.new()
	_mount(p)
	p.configure(TargetOps.spec(TargetOps.Op.GROW))
	return p


func test_configure_titles_and_relabels_the_rows_for_the_op() -> void:
	var p := _panel()
	assert_eq(p.title_label().text, "Grow")
	assert_eq(p.target_row().caption_label().text, "Grows")
	assert_eq(p.others_caption_label().text, "Over")
	assert_eq(p.hint_label().text, TargetOps.spec(TargetOps.Op.GROW)["hint"])
	assert_true(p.option_check().visible)
	assert_eq(p.option_check().text, "Also delete the others")


func test_an_op_with_no_option_hides_the_checkbox() -> void:
	var p := _panel()
	p.configure({"title": "Bridge", "target": "Keeps", "others": "Joins", "hint": "h"})
	assert_false(p.option_check().visible)
	assert_eq(p.title_label().text, "Bridge")


func test_configure_clears_the_previous_ops_state() -> void:
	var p := _panel()
	p.set_target("Body")
	p.set_others("3 shape(s)")
	p.set_picking(true)
	p.set_report({"refusal": "", "info": "grows over 3 shape(s)"})
	p.configure(TargetOps.spec(TargetOps.Op.GROW))
	assert_eq(p.target_row().value_label().text, "--")
	assert_eq(p.others_label().text, "--")
	assert_false(p.target_row().pick_button().button_pressed)
	assert_false(p.info_label().visible)
	assert_true(p.apply_button().disabled)


func test_set_target_and_set_others_show_a_dash_when_empty() -> void:
	var p := _panel()
	p.set_target("Body")
	p.set_others("2 shape(s)")
	assert_eq(p.target_row().value_label().text, "Body")
	assert_eq(p.others_label().text, "2 shape(s)")
	p.set_target("")
	p.set_others("")
	assert_eq(p.target_row().value_label().text, "--")
	assert_eq(p.others_label().text, "--")


func test_apply_starts_disabled() -> void:
	assert_true(_panel().apply_button().disabled)


func test_a_legal_plan_shows_the_info_line_and_enables_apply() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "guide": false, "info": "grows over 2 shape(s), 1 seam(s)"})
	assert_true(p.info_label().visible)
	assert_eq(p.info_label().text, "grows over 2 shape(s), 1 seam(s)")
	assert_false(p.note_label().visible)
	assert_false(p.apply_button().disabled)


func test_a_refusal_is_red_and_disables_apply() -> void:
	var p := _panel()
	p.set_report({"refusal": "the union would hold a hole", "guide": false, "info": "stale"})
	assert_true(p.note_label().visible)
	assert_eq(p.note_label().text, "the union would hold a hole")
	assert_eq(p.note_label().get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING)
	assert_false(p.info_label().visible, "no info line beside a refusal")
	assert_true(p.apply_button().disabled)


## A missing step is not an error: same disabled Apply, but the line reads dim.
func test_guidance_is_dim_not_red() -> void:
	var p := _panel()
	p.set_report({"refusal": "Pick the shape that grows", "guide": true})
	assert_eq(p.note_label().text, "Pick the shape that grows")
	assert_eq(p.note_label().get_theme_color(&"font_color"), ThemeProvider.COLOR_TEXT)
	assert_true(p.apply_button().disabled)


func test_an_empty_report_clears_the_lines_and_keeps_apply_off() -> void:
	var p := _panel()
	p.set_report({"refusal": "", "info": "ok"})
	p.set_report({})
	assert_false(p.note_label().visible)
	assert_false(p.info_label().visible)
	assert_true(p.apply_button().disabled)


func test_the_pick_toggle_is_forwarded() -> void:
	var p := _panel()
	var seen: Array[bool] = []
	p.pick_toggled.connect(func(on: bool) -> void: seen.append(on))
	p.target_row().pick_button().button_pressed = true
	assert_eq(seen, [true] as Array[bool])


func test_set_picking_is_silent() -> void:
	var p := _panel()
	var seen: Array[bool] = []
	p.pick_toggled.connect(func(on: bool) -> void: seen.append(on))
	p.set_picking(true)
	assert_true(p.target_row().pick_button().button_pressed)
	assert_empty(seen)


func test_the_option_checkbox_emits_but_set_option_is_silent() -> void:
	var p := _panel()
	var seen: Array[bool] = []
	p.option_toggled.connect(func(on: bool) -> void: seen.append(on))
	p.option_check().button_pressed = true
	assert_eq(seen, [true] as Array[bool])
	p.set_option(false)
	assert_false(p.option_check().button_pressed)
	assert_eq(seen, [true] as Array[bool])


func test_set_pick_enabled_greys_the_pick_button() -> void:
	var p := _panel()
	p.set_pick_enabled(false)
	assert_true(p.target_row().pick_button().disabled)


func test_apply_cancel_and_close_buttons_emit_their_signals() -> void:
	var p := _panel()
	var seen: Array[String] = []
	p.apply_requested.connect(func() -> void: seen.append("apply"))
	p.cancel_requested.connect(func() -> void: seen.append("cancel"))
	p.close_requested.connect(func() -> void: seen.append("close"))
	p.set_report({"refusal": "", "info": "ok"})
	p.apply_button().pressed.emit()
	p.cancel_button().pressed.emit()
	p.close_button().pressed.emit()
	assert_eq(seen, ["apply", "cancel", "close"] as Array[String])


## A compact operation page of the bottom dock whose height is the same for every op and every report:
## switching Grow -> Bridge (a row and the option vanish) or a wrapped refusal coming and going must not
## resize the canvas.
func test_is_a_compact_page_whose_height_ignores_the_op_and_the_report() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(900, 400)
	_mount(col)
	var p := TargetPickPanel.new()
	col.add_child(p)
	p.configure(TargetOps.spec(TargetOps.Op.GROW))
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.body_height(), ContextPage.COMPACT_BODY_H)
	var h := p.get_combined_minimum_size().y
	p.set_report({"refusal": "word ".repeat(80)})
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)
	p.configure(TargetOps.spec(TargetOps.Op.BRIDGE))
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)
