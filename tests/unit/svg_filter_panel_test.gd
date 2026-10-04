extends "res://tests/framework/node_test_case.gd"
## SvgFilterPanel: set_scope builds one round chip per SvgFilter.palette entry, clicking a chip or
## toggling Invert/Isolate emits immediately (no debounce -- see SvgFilterPanel._emit_now), and
## set_match_count writes the readout. The debounced slider paths (tolerance/area/anchors) share the
## exact generation-guarded idiom shape_simplify_panel_test already covers -- not re-tested here.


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


## --- Layout / rebuild hygiene ---------------------------------------------------------------------

## Regression: chips were rebuilt with a bare queue_free(), which is deferred -- the old buttons
## stayed in the tree for the rest of the frame, so a tolerance change doubled the visible grid.
func test_rebuilding_chips_replaces_them_immediately() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	_colored_square(t, Color.BLUE)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	assert_eq(p._fill_chip_row.get_child_count(), 2)
	p.set_scope(rows, "all")
	assert_eq(p._fill_chip_row.get_child_count(), 2)


## Regression: the chip grid used to be an HFlowContainer inside a horizontally-disabled
## ScrollContainer, which sized it to ONE chip wide -- every chip wrapped onto its own row and the
## resulting minimum height stretched the panel over the whole canvas.
func test_chips_sit_in_a_fixed_column_grid() -> void:
	var p := _panel()
	assert_eq(p._fill_chip_row.columns, SvgFilterPanel.CHIP_COLUMNS)
	assert_eq(p._stroke_chip_row.columns, SvgFilterPanel.CHIP_COLUMNS)


func test_clear_button_enables_with_a_picked_chip_and_clears_it() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	_colored_square(t, Color.BLUE)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	assert_true(p._fill_clear_btn.disabled)
	var chip := p._fill_chip_row.get_child(0) as Button
	chip.button_pressed = true
	assert_false(p._fill_clear_btn.disabled)
	var seen: Array[SvgFilter.Criteria] = []
	p.criteria_changed.connect(func(c: SvgFilter.Criteria) -> void: seen.append(c))
	p._on_clear_fill()
	assert_eq(seen.size(), 1)
	assert_true(seen[0].fills.is_empty())
	assert_false(chip.button_pressed)
	assert_true(p._fill_clear_btn.disabled)


func test_empty_scope_shows_the_empty_label() -> void:
	var p := _panel()
	p.set_scope([], "all")
	assert_true(p._empty_label.visible)


## --- Presets ---------------------------------------------------------------------------------------

func test_slivers_preset_caps_area_at_a_fraction_of_the_largest() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)  # area 4
	var big := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(big)
	n.fill = Color.BLUE
	n.subpaths = [_square(Vector2(0, 0), Vector2(40, 40))]  # area 1600
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	var seen: Array[SvgFilter.Criteria] = []
	p.criteria_changed.connect(func(c: SvgFilter.Criteria) -> void: seen.append(c))
	p._on_preset_slivers()
	assert_eq(seen.size(), 1)
	assert_lt(seen[0].area_max, 1600.0 * SvgFilterPanel.SLIVER_FRACTION * 1.5)
	assert_gt(seen[0].area_max, 0.0)


func test_complex_preset_sets_an_anchor_floor() -> void:
	var t := SvgTree.new()
	_colored_square(t, Color.RED)  # 4 anchors
	var many := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(many)
	n.fill = Color.BLUE
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in 64:
		sp.add_anchor(Vector2(float(i), float(i % 7)))
	n.subpaths = [sp]
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	var seen: Array[SvgFilter.Criteria] = []
	p.criteria_changed.connect(func(c: SvgFilter.Criteria) -> void: seen.append(c))
	p._on_preset_complex()
	assert_eq(seen.size(), 1)
	assert_eq(seen[0].anchors_min, SvgFilterPanel.COMPLEX_ANCHORS)
	assert_eq(seen[0].anchors_max, 64)


## --- Real layout, mounted in a sized host ----------------------------------------------------------
## These two pin the exact regressions the first version shipped with: chips stacked one per row, and
## a panel tall enough to cover the whole canvas.

func _many_coloured(t: SvgTree, count: int) -> void:
	for i in count:
		# Deterministic, well-separated hues so every one survives palette() clustering as its own chip.
		_colored_square(t, Color.from_hsv(float(i) / float(count), 0.9, 0.9))


func test_the_first_ten_chips_share_one_row() -> void:
	var host := Control.new()
	host.size = Vector2(900, 600)
	_mount(host)
	var p := SvgFilterPanel.new()
	host.add_child(p)
	var t := SvgTree.new()
	_many_coloured(t, 40)
	p.set_scope(SvgFilter.stats(t, PackedInt32Array()), "all")
	await _await_frames(2)
	assert_eq(p._fill_chip_row.get_child_count(), 40)
	var first := (p._fill_chip_row.get_child(0) as Control).position
	var tenth := (p._fill_chip_row.get_child(9) as Control).position
	var eleventh := (p._fill_chip_row.get_child(10) as Control).position
	assert_eq(first.y, tenth.y, "the first ten chips belong on one row")
	assert_gt(tenth.x, first.x)
	assert_gt(eleventh.y, first.y, "the eleventh wraps to the next row")


## A page of the bottom dock never grows: a crowded palette (40 chips, a stroked node) leaves its height
## exactly as an empty scope had it -- the chips scroll inside their own short window.
func test_a_crowded_palette_never_changes_the_pages_height() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(1200, 500)
	_mount(col)
	var p := SvgFilterPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.body_height(), ContextPage.TALL_BODY_H)
	var h := p.get_combined_minimum_size().y
	var t := SvgTree.new()
	_many_coloured(t, 40)
	p.set_scope(SvgFilter.stats(t, PackedInt32Array()), "all")
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)


## The scope line is the title bar's context, and the match count its badge.
func test_the_title_bar_carries_the_scope_line_and_the_match_count() -> void:
	var p := SvgFilterPanel.new()
	_mount(p)
	var t := SvgTree.new()
	_colored_square(t, Color.RED)
	p.set_scope(SvgFilter.stats(t, PackedInt32Array()), "all")
	assert_eq(p.context_label().text, "all - 1")
	p.set_match_count(1, 1)
	assert_eq(p.badge_label().text, "1 / 1")
