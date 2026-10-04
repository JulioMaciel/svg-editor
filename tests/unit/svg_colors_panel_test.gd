extends "res://tests/framework/node_test_case.gd"
## SvgColorsPanel: set_scope builds one row per SvgColorSuggest.suggest() group, every row starts
## unchecked with Repaint disabled, clicking a chip sets that row's target AND checks the row,
## hovering a row emits its own ids, and set_rows keeps the user's current tolerance. Mirrors
## svg_filter_panel_test.gd's own coverage style for the sibling Filter panel.


func _panel() -> SvgColorsPanel:
	var p := SvgColorsPanel.new()
	_mount(p)
	return p


func _tree() -> SvgTree:
	return SvgTree.new()


func _square(a: Vector2, b: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for pt in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(pt)
	return sp


func _colored_square(t: SvgTree, a: Vector2, b: Vector2, color: Color) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square(a, b)]
	return n


func _rows(t: SvgTree) -> Array[Dictionary]:
	return SvgFilter.stats(t, PackedInt32Array())


## Every colour/avg chip in `row` -- CheckBox excluded (it's also a Button, but never a colour chip).
func _chips(row: Control) -> Array[Button]:
	var out: Array[Button] = []
	for child in row.get_children():
		if child is CheckBox:
			continue
		if child is Button:
			out.append(child)
	return out


func _avg_chip(row: Control) -> Button:
	for b in _chips(row):
		if b.text == "Avg":
			return b
	return null


## The first colour (non-Avg) chip -- the dominant/default-selected one.
func _first_color_chip(row: Control) -> Button:
	for b in _chips(row):
		if b.text != "Avg":
			return b
	return null


func _checkbox(row: Control) -> CheckBox:
	return row.get_child(0) as CheckBox


# --- set_scope / row building --------------------------------------------------------------------

func test_set_scope_builds_one_row_per_suggested_group() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.12, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	assert_eq(p._row_containers.size(), 1)
	assert_eq(p._group_count_label.text, "1 group")


func test_no_suggestions_shows_the_empty_label() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var p := _panel()
	p.set_scope(_rows(t), "all")
	assert_eq(p._row_containers.size(), 0)
	assert_true(p._empty_label.visible)


func test_rows_start_unchecked_and_repaint_is_disabled() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.12, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	assert_false(_checkbox(p._row_containers[0]).button_pressed)
	assert_true(p._repaint_btn.disabled)
	assert_true(p.checked_assignments().is_empty())


func test_default_target_is_the_dominant_colour() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))  # dominant (area 16)
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))  # area 4
	var p := _panel()
	p.set_scope(_rows(t), "all")
	assert_true(_first_color_chip(p._row_containers[0]).button_pressed)


# --- Chip picking -----------------------------------------------------------------------------

func test_clicking_a_non_dominant_chip_sets_the_target_and_checks_the_row() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))  # dominant
	var second_color := Color(0.15, 0.10, 0.10)
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), second_color)
	var p := _panel()
	p.set_scope(_rows(t), "all")
	var row := p._row_containers[0]
	var chips := _chips(row)
	var non_dominant: Button = null
	for c in chips:
		if c.text != "Avg" and not c.button_pressed:
			non_dominant = c
	non_dominant.button_pressed = true
	assert_true(_checkbox(row).button_pressed)
	var assignments := p.checked_assignments()
	assert_eq(assignments.size(), 1)
	assert_eq(assignments[0].color, second_color)


func test_clicking_the_avg_chip_sets_the_target_to_the_group_average() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.0, 0.0, 0.0))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.05, 0.0, 0.0))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	var row := p._row_containers[0]
	var expected_avg: Color = p._groups[0]["average"]
	_avg_chip(row).button_pressed = true
	assert_true(_checkbox(row).button_pressed)
	var assignments := p.checked_assignments()
	assert_eq(assignments[0].color, expected_avg)


func test_unchecking_the_row_drops_it_from_checked_assignments() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	var row := p._row_containers[0]
	_checkbox(row).button_pressed = true
	assert_eq(p.checked_assignments().size(), 1)
	_checkbox(row).button_pressed = false
	assert_true(p.checked_assignments().is_empty())
	assert_true(p._repaint_btn.disabled)


func test_overflow_colours_beyond_the_shown_chips_get_a_plus_k_label() -> void:
	var t := _tree()
	var sizes := [5.0, 4.0, 3.0, 2.0, 1.0]
	for i in sizes.size():
		var s: float = sizes[i]
		_colored_square(t, Vector2(0, 0), Vector2(s, s), Color(0.10 + 0.01 * i, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	assert_eq(p._row_containers.size(), 1)
	var row := p._row_containers[0]
	assert_eq(_chips(row).size(), SvgColorsPanel.COLOR_CHIPS_SHOWN + 1)  # + the Avg chip
	var found_overflow := false
	for child in row.get_children():
		if child is Label and (child as Label).text.begins_with("+"):
			found_overflow = true
	assert_true(found_overflow)


# --- Hover highlight ----------------------------------------------------------------------------

func test_hovering_a_row_emits_that_groups_own_ids() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	var seen: Array[PackedInt32Array] = []
	p.highlight_requested.connect(func(ids: PackedInt32Array) -> void: seen.append(ids))
	p._row_containers[0].mouse_entered.emit()
	assert_eq(seen.size(), 1)
	assert_true(seen[0].has(a.id))
	assert_true(seen[0].has(b.id))


func test_checking_a_row_re_emits_highlight_with_the_checked_union() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	var seen: Array[PackedInt32Array] = []
	p.highlight_requested.connect(func(ids: PackedInt32Array) -> void: seen.append(ids))
	_checkbox(p._row_containers[0]).button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0].size(), 2)


# --- Footer ---------------------------------------------------------------------------------------

func test_isolate_toggle_emits_isolate_toggled() -> void:
	var p := _panel()
	p.set_scope([], "all")
	var seen: Array[bool] = []
	p.isolate_toggled.connect(func(on: bool) -> void: seen.append(on))
	p._isolate_check.button_pressed = true
	assert_eq(seen, [true])


func test_repaint_press_emits_repaint_requested_with_checked_assignments() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	_checkbox(p._row_containers[0]).button_pressed = true
	var seen: Array[Array] = []
	p.repaint_requested.connect(func(a: Array[SvgColorSuggest.Assignment]) -> void: seen.append(a))
	p._repaint_btn.pressed.emit()
	assert_eq(seen.size(), 1)
	assert_eq((seen[0] as Array).size(), 1)


# --- set_rows ---------------------------------------------------------------------------------

func test_set_rows_keeps_the_current_tolerance() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "all")
	p._tolerance_slider.set_value_no_signal(0.2)
	p.set_rows(_rows(t))
	assert_true(is_equal_approx(p._tolerance_slider.value, 0.2))


func test_set_rows_updates_the_scope_count_keeping_the_label_prefix() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var p := _panel()
	p.set_scope(_rows(t), "selection")
	_colored_square(t, Vector2(4, 0), Vector2(6, 2), Color(0.20, 0.10, 0.10))
	p.set_rows(_rows(t))
	assert_eq(p.context_label().text, "selection - 3")


# --- layout ----------------------------------------------------------------------------------------

## A page of the bottom dock never grows: thirty suggestion rows leave its height exactly as an empty scope
## had it (the rows scroll in their own window), and Isolate / Repaint stay in the Actions column.
func test_a_long_suggestion_list_never_changes_the_pages_height() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(1200, 500)
	_mount(col)
	var p := SvgColorsPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Similar Colors")
	assert_eq(p.body_height(), ContextPage.TALL_BODY_H)
	var h := p.get_combined_minimum_size().y
	var t := _tree()
	for i in 30:
		var x := float(i) * 6.0
		_colored_square(t, Vector2(x, 0), Vector2(x + 4.0, 4.0), Color.from_hsv(float(i) / 30.0, 0.9, 0.9))
	p.set_scope(_rows(t), "all")
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)
	assert_true(p._repaint_btn.get_parent() == p.actions_box())
	assert_true(p._isolate_check.get_parent() == p.actions_box())
