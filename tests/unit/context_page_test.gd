extends "res://tests/framework/node_test_case.gd"
## ContextPage -- the operation-page scaffold of the bottom ContextDock: the title bar (title, context line,
## badge, close), the Controls zone of section columns, the Readout and Actions zones, the shared
## Apply/Cancel pair, and above all the FIXED HEIGHT rule. See .claude/docs/CONTEXT_DOCK.md.


## A page with one section, a readout label and the shared Apply/Cancel pair -- what the compact ops are.
func _page() -> ContextPage:
	var p := ContextPage.new()
	p.set_title("Demo")
	p.add_section("Strength", Button.new(), 120.0)
	p._readout_label()
	p._add_apply_cancel("Apply", "Do it", "Never mind")
	return p


func _column(width: float = 1000.0) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.size = Vector2(width, 400)
	_mount(col)
	return col


# --- title bar ---------------------------------------------------------------------------------------

func test_the_title_bar_carries_title_context_badge_and_close() -> void:
	var p := ContextPage.new()
	_mount(p)
	p.set_title("Filter")
	p.set_context("selection - 14")
	assert_eq(p.title_label().text, "Filter")
	assert_eq(p.context_label().text, "selection - 14")
	assert_false(p.badge_label().visible)  # no badge until it has text
	p.set_badge("7 / 24", true)
	assert_true(p.badge_label().visible)
	assert_eq(p.badge_label().text, "7 / 24")
	p.set_badge("")
	assert_false(p.badge_label().visible)
	var got: Array[bool] = []
	p.close_requested.connect(func() -> void: got.append(true))
	p.close_button().pressed.emit()
	assert_eq(got.size(), 1)


## `add_title_control` seats a control right after the title (before the context line and the close button) -- the
## Outline pages put their Shape | Layer switch there.
func test_add_title_control_sits_right_after_the_title() -> void:
	var p := ContextPage.new()
	_mount(p)
	var sw := Button.new()
	p.add_title_control(sw)
	var bar := p.title_label().get_parent()
	assert_eq(sw.get_parent(), bar)
	assert_eq(sw.get_index(), p.title_label().get_index() + 1)
	assert_eq(p.close_button().get_parent(), bar)
	assert_lt(sw.get_index(), p.close_button().get_index())


# --- Controls zone -----------------------------------------------------------------------------------

func test_sections_are_columns_with_a_rule_between_them() -> void:
	var p := ContextPage.new()
	_mount(p)
	var a := p.add_section("A", Button.new(), 100.0)
	var b := p.add_section("B", Button.new(), 100.0)
	var c := p.add_section("C", Button.new(), 100.0, false)
	var row := a.get_parent()
	assert_true(row == b.get_parent())
	# a, rule, b, c -- the third asked for no rule, so the gap alone separates it.
	assert_eq(row.get_child_count(), 4)
	assert_true(row.get_child(1) is VSeparator)
	assert_true(row.get_child(3) == c)
	assert_eq(a.custom_minimum_size.x, 100.0)


func test_a_group_column_hides_once_every_part_has() -> void:
	var p := ContextPage.new()
	_mount(p)
	var one := VBoxContainer.new()
	var two := VBoxContainer.new()
	one.add_child(Label.new())
	two.add_child(Label.new())
	var column := p.add_group([one, two], 100.0)
	assert_true(column.visible)
	one.visible = false
	assert_true(column.visible)  # one part still shows
	two.visible = false
	assert_false(column.visible)
	one.visible = true
	assert_true(column.visible)


## A group whose parts are all hidden from the start is hidden from the start (no gap on first show).
func test_a_group_of_hidden_parts_starts_hidden() -> void:
	var p := ContextPage.new()
	_mount(p)
	var part := VBoxContainer.new()
	part.visible = false
	var column := p.add_group([part], 100.0)
	assert_false(column.visible)


# --- Readout and Actions zones -----------------------------------------------------------------------

func test_a_zone_shows_only_while_it_holds_something() -> void:
	var p := ContextPage.new()
	_mount(p)
	assert_false(p.readout_scroll().visible)
	assert_false(p.actions_zone().visible)
	p._readout_label()
	assert_true(p.readout_scroll().visible)
	p._add_action(Button.new())
	assert_true(p.actions_zone().visible)


func test_apply_and_cancel_emit_their_signals_and_apply_starts_disabled() -> void:
	var p := _page()
	_mount(p)
	assert_true(p.apply_button().disabled)
	assert_false(p.cancel_button().disabled)
	assert_eq(p.apply_button().tooltip_text, "Do it")
	var seen: Array[String] = []
	p.apply_requested.connect(func() -> void: seen.append("apply"))
	p.cancel_requested.connect(func() -> void: seen.append("cancel"))
	p.apply_button().pressed.emit()
	p.cancel_button().pressed.emit()
	assert_eq(seen, ["apply", "cancel"] as Array[String])
	# Cancel sits above the primary, which hugs the bottom of the Actions column.
	assert_true(p.actions_box().get_child(0) == p.cancel_button())
	assert_true(p.actions_box().get_child(1) == p.apply_button())


## The readout label wraps at READOUT_TEXT_W, so a long report grows the label, never the page.
func test_a_readout_label_wraps_at_the_readout_width() -> void:
	var p := ContextPage.new()
	_mount(p)
	var l := p._readout_label()
	assert_eq(l.autowrap_mode, TextServer.AUTOWRAP_WORD_SMART)
	assert_eq(l.custom_minimum_size.x, ContextPage.READOUT_TEXT_W)
	var warn := p._readout_label(true)
	assert_ne(warn.get_theme_color(&"font_color"), l.get_theme_color(&"font_color"))


func test_the_range_row_wires_the_slider_and_its_value_label() -> void:
	var p := ContextPage.new()
	_mount(p)
	var slider := HSlider.new()
	var value := Label.new()
	var got: Array[float] = []
	var row := p._range_row("amt", slider, value, 0.0, 10.0, 1.0, 4.0, func(v: float) -> void: got.append(v),
		28.0, 150.0, 60.0)
	p.add_section("", row)  # in the tree, so the slider emits value_changed
	assert_eq(slider.value, 4.0)
	assert_eq(slider.min_value, 0.0)
	assert_eq(slider.max_value, 10.0)
	assert_eq(slider.custom_minimum_size.x, 150.0)
	assert_eq(value.custom_minimum_size.x, 60.0)
	assert_eq(row.get_child_count(), 3)
	slider.value = 7.0
	assert_eq(got, [7.0] as Array[float])


# --- the fixed height --------------------------------------------------------------------------------

func test_the_height_is_the_title_bar_plus_the_body_height() -> void:
	var p := _page()
	_mount(p)
	assert_eq(p.body_height(), ContextPage.COMPACT_BODY_H)
	var compact := p.get_combined_minimum_size().y
	p.set_body_height(ContextPage.TALL_BODY_H)
	assert_eq(p.get_combined_minimum_size().y, compact - ContextPage.COMPACT_BODY_H + ContextPage.TALL_BODY_H)


## The rule the whole dock rests on: nothing a panel puts into a zone changes the page's height -- it
## scrolls inside the zone instead -- or the canvas would resize under the user's cursor mid-drag.
func test_content_never_changes_the_pages_height() -> void:
	var col := _column()
	var p := _page()
	col.add_child(p)
	await _await_frames(2)
	var h := p.get_combined_minimum_size().y
	for i in 12:  # a tall controls column, a wall of readout text, a stack of extra actions
		var tall := VBoxContainer.new()
		for j in 10:
			tall.add_child(Button.new())
		p.add_section("", tall, 90.0)
	var long_report := p._readout_label()
	long_report.text = "word ".repeat(400)
	for i in 8:
		p._add_action(Button.new())
	await _await_frames(3)
	assert_eq(p.get_combined_minimum_size().y, h)
	assert_eq(p.size.y, h)


# --- a narrow dock -----------------------------------------------------------------------------------

## Controls scrolls, the readout and the actions do not: on a canvas narrower than the controls need,
## Apply/Cancel stay inside the page, reachable (the dock must also not push the columns to its right).
func test_a_narrow_page_scrolls_its_controls_and_keeps_the_actions_reachable() -> void:
	var col := _column(520.0)
	var p := _page()
	col.add_child(p)
	p.add_section("Wide", Button.new(), 1400.0)  # far wider than the page
	await _await_frames(3)
	assert_lt(p.size.x, 521.0)  # the page did not widen to its content
	var page_right := p.get_global_rect().end.x
	assert_true(p.apply_button().get_global_rect().end.x <= page_right + 0.5)
	assert_true(p.cancel_button().get_global_rect().end.x <= page_right + 0.5)
	assert_true(p.controls_scroll().get_global_rect().end.x <= page_right + 0.5)
	var bar := p.controls_scroll().get_h_scroll_bar()
	assert_gt(bar.max_value, p.controls_scroll().size.x)  # there IS more controls width to scroll to


## A dense page narrows its readout: the scroll and every label (already added or added later) follow.
func test_set_readout_width_resizes_the_zone_and_its_labels() -> void:
	var p := ContextPage.new()
	_mount(p)
	var early := p._readout_label()
	p.set_readout_width(160.0)
	var late := p._readout_label()
	assert_eq(p.readout_scroll().custom_minimum_size.x, 160.0)
	assert_eq(early.custom_minimum_size.x, 160.0 - ContextPage.READOUT_TEXT_MARGIN)
	assert_eq(late.custom_minimum_size.x, 160.0 - ContextPage.READOUT_TEXT_MARGIN)
