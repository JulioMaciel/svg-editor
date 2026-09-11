extends "res://tests/framework/node_test_case.gd"
## SvgFilterPanel: set_scope builds one round chip per SvgFilter.palette entry, clicking a chip or
## toggling Invert/Isolate emits immediately (no debounce -- see SvgFilterPanel._emit_now), and
## set_match_count writes the readout. The debounced slider paths (tolerance/area/anchors) share the
## exact generation-guarded idiom SvgMergeDialog._schedule_preview already covers -- not re-tested
## here.


func _panel() -> SvgFilterPanel:
	var p := SvgFilterPanel.new()
	_mount(p)
	return p


func _square(a: Vector2, b: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	return sp


func _colored_square(t: SvgTree, color: Color) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square(Vector2(0, 0), Vector2(2, 2))]
	return n


func test_set_scope_builds_one_chip_per_distinct_fill_colour() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	_colored_square(t, Color.RED)
	_colored_square(t, Color.BLUE)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	assert_eq(p._fill_chip_row.get_child_count(), 2)


func test_clicking_a_fill_chip_emits_criteria_changed_with_that_colour() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	_colored_square(t, Color.BLUE)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	var seen: Array[SvgFilter.Criteria] = []
	p.criteria_changed.connect(func(c: SvgFilter.Criteria) -> void: seen.append(c))
	var chip := p._fill_chip_row.get_child(0) as Button
	var expected_color: Color = (p._fill_palette[0] as Dictionary)["color"]
	chip.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0].fills, [expected_color] as Array[Color])
	chip.button_pressed = false
	assert_eq(seen.size(), 2)
	assert_true(seen[1].fills.is_empty())


func test_invert_toggle_emits_criteria_with_invert_true() -> void:
	var p := _panel()
	p.set_scope([], "all")
	var seen: Array[SvgFilter.Criteria] = []
	p.criteria_changed.connect(func(c: SvgFilter.Criteria) -> void: seen.append(c))
	p._invert_check.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_true(seen[0].invert)


func test_set_match_count_writes_the_readout() -> void:
	var p := _panel()
	p.set_match_count(3, 10)
	assert_eq(p._match_label.text, "3 / 10")


func test_isolate_toggle_emits_isolate_toggled() -> void:
	var p := _panel()
	var seen: Array[bool] = []
	p.isolate_toggled.connect(func(on: bool) -> void: seen.append(on))
	p._isolate_check.button_pressed = true
	assert_eq(seen, [true])
	p._isolate_check.button_pressed = false
	assert_eq(seen, [true, false])


func test_stroke_section_hidden_when_scope_has_no_stroke() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	assert_false(p._stroke_section.visible)


func test_stroke_section_shown_when_scope_has_a_stroked_node() -> void:
	var t := SvgTree.new()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill_none = true
	n.stroke_none = false
	n.stroke_width = 1.0
	n.stroke = Color.BLACK
	n.subpaths = [_square(Vector2(0, 0), Vector2(2, 2))]
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	assert_true(p._stroke_section.visible)
	assert_eq(p._stroke_chip_row.get_child_count(), 1)


func test_set_scope_resets_criteria_to_no_constraint() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	var c := p.criteria()
	assert_true(c.fills.is_empty())
	assert_false(c.invert)
	assert_eq(c.area_min, -1.0)
	assert_eq(c.anchors_min, -1)
