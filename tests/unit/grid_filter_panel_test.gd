extends "res://tests/framework/node_test_case.gd"
## GridFilterPanel: set_scope builds one round chip per GridFilter.palette entry (FILL, OUTLINE
## COLOUR) and one text toggle per GridFilter.layers_in/roles_in/paints_in/outlines_in/sides_in entry
## (LAYER/ROLE/PAINT/OUTLINE/SIDE), each self-hiding when the scope offers no real choice on that
## axis. Clicking a chip or toggling Invert/Isolate emits immediately (no debounce -- see
## GridFilterPanel._emit_now).
## The debounced slider paths (tolerance/area/anchors) share the exact generation-guarded idiom
## shape_simplify_panel_test/fit_canvas_panel_test already cover -- not re-tested here. See
## .claude/docs/FILTER.md.


func _panel() -> GridFilterPanel:
	var p := GridFilterPanel.new()
	_mount(p)
	return p


func _doc() -> AssetDocument:
	return AssetDocument.new()


func _square_face(doc: AssetDocument, color: Color, layer: int = 0) -> int:
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(2, 0))
	var v3 := doc.vertices.add(Vector2(2, 2))
	var v4 := doc.vertices.add(Vector2(0, 2))
	return doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, color)


func test_set_scope_builds_one_chip_per_distinct_fill_colour() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	_square_face(doc, Color.RED)
	_square_face(doc, Color.BLUE)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	assert_eq(p._fill_chip_row.get_child_count(), 2)


func test_clicking_a_fill_chip_emits_criteria_changed_with_that_colour() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	_square_face(doc, Color.BLUE)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	var seen: Array[GridFilter.Criteria] = []
	p.criteria_changed.connect(func(c: GridFilter.Criteria) -> void: seen.append(c))
	var chip := p._fill_chip_row.get_child(0) as Button
	var expected_color: Color = (p._fill_palette[0] as Dictionary)["color"]
	chip.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0].fills, [expected_color] as Array[Color])
	chip.button_pressed = false
	assert_eq(seen.size(), 2)
	assert_true(seen[1].fills.is_empty())


func test_invert_and_isolate_emit_immediately() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	var seen: Array[GridFilter.Criteria] = []
	p.criteria_changed.connect(func(c: GridFilter.Criteria) -> void: seen.append(c))
	p._invert_check.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_true(seen[0].invert)
	var isolate_seen: Array[bool] = []
	p.isolate_toggled.connect(func(on: bool) -> void: isolate_seen.append(on))
	p._isolate_check.button_pressed = true
	assert_eq(isolate_seen, [true] as Array[bool])


func test_set_match_count_readout() -> void:
	var p := _panel()
	p.set_match_count(3, 10)
	assert_eq(p._match_label.text, "3 / 10")


# --- LAYER / ROLE / PAINT / SIDE self-hiding ----------------------------------------------------

func test_layer_section_hidden_when_scope_spans_one_layer() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	_square_face(doc, Color.BLUE)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._layer_section.visible)


func test_layer_section_shows_one_toggle_per_layer_when_scope_spans_two() -> void:
	var doc := _doc()
	var l2 := doc.layers.add("Second")
	_square_face(doc, Color.RED, 0)
	_square_face(doc, Color.RED, l2)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_true(p._layer_section.visible)
	assert_eq(p._layer_toggle_row.get_child_count(), 2)
	var second := p._layer_toggle_row.get_child(1) as Button
	assert_eq(second.text, "Second")


func test_role_section_hidden_when_scope_is_all_normal() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._role_section.visible)


func test_role_section_shows_normal_and_instance_when_scope_has_a_component() -> void:
	var doc := _doc()
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(4, 4))
	var v4 := doc.vertices.add(Vector2(0, 4))
	doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), 0, Color.RED)
	var w1 := doc.vertices.add(Vector2(10, 0))
	var w2 := doc.vertices.add(Vector2(14, 0))
	var w3 := doc.vertices.add(Vector2(14, 4))
	var w4 := doc.vertices.add(Vector2(10, 4))
	var master := doc.faces.add(PackedInt32Array([w1, w2, w3, w4]), 0, Color.BLUE)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_true(p._role_section.visible)
	assert_eq(p._role_toggle_row.get_child_count(), 2)


func test_paint_section_hidden_when_scope_is_all_flat() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._paint_section.visible)


func test_paint_section_shows_flat_and_gradient() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var gradient_fid := _square_face(doc, Color.BLUE)
	doc.faces.get_face(gradient_fid).gradient = FaceGradient.new()
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_true(p._paint_section.visible)
	assert_eq(p._paint_toggle_row.get_child_count(), 2)


func test_outline_section_hidden_when_scope_is_all_unoutlined() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._outline_section.visible)


func test_outline_section_shows_outlined_and_unoutlined() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var outlined_fid := _square_face(doc, Color.BLUE)
	doc.faces.set_outline(outlined_fid, 1.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_true(p._outline_section.visible)
	assert_eq(p._outline_toggle_row.get_child_count(), 2)


func test_outline_color_section_hidden_when_nothing_in_scope_is_outlined() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._outline_color_section.visible)


## Unlike OUTLINE (which needs BOTH outlined and unoutlined present to be worth offering), OUTLINE
## COLOUR shows as soon as a single face is outlined -- the same rule SvgFilterPanel's own OUTLINE
## chip section uses.
func test_outline_color_section_shows_with_a_single_outlined_face() -> void:
	var doc := _doc()
	var outlined_fid := _square_face(doc, Color.RED)
	doc.faces.set_outline(outlined_fid, 1.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_true(p._outline_color_section.visible)
	assert_eq(p._outline_chip_row.get_child_count(), 1)


func test_clicking_an_outline_toggle_emits_criteria_with_outlined_true() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var outlined_fid := _square_face(doc, Color.BLUE)
	doc.faces.set_outline(outlined_fid, 1.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var rows := GridFilter.stats(doc, PackedInt32Array())
	var p := _panel()
	p.set_scope(rows, "all")
	var seen: Array[GridFilter.Criteria] = []
	p.criteria_changed.connect(func(c: GridFilter.Criteria) -> void: seen.append(c))
	# The Outlined entry's own index -- GridFilter.outlines_in is first-seen order, and the first face
	# added (unoutlined) is seen first, so entry 0 is "false" and entry 1 is "true".
	var outlined_idx := -1
	for i in p._outline_entries.size():
		if bool((p._outline_entries[i] as Dictionary)["outlined"]):
			outlined_idx = i
	var btn := p._outline_toggle_row.get_child(outlined_idx) as Button
	btn.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0].outlined, [true] as Array[bool])


func test_side_section_hidden_when_scope_has_no_tag() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._side_section.visible)


func test_side_section_shows_only_the_tagged_axis_row() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Color.RED)
	doc.faces.get_face(fid).side = "left"
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_true(p._side_section.visible)
	assert_true(p._side_h_row.visible)
	assert_eq(p._side_h_row.get_child_count(), 1)
	assert_false(p._side_v_row.visible)
	assert_false(p._side_r_row.visible)
	var chip := p._side_h_row.get_child(0) as Button
	assert_eq(chip.text, "Left")


func test_clicking_a_side_toggle_emits_the_prefixed_token() -> void:
	var doc := _doc()
	var fid := _square_face(doc, Color.RED)
	doc.faces.get_face(fid).side = "left"
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	var seen: Array[GridFilter.Criteria] = []
	p.criteria_changed.connect(func(c: GridFilter.Criteria) -> void: seen.append(c))
	var chip := p._side_h_row.get_child(0) as Button
	chip.button_pressed = true
	assert_eq(seen.size(), 1)
	assert_eq(seen[0].sides, ["h:left"] as Array[String])


# --- set_scope resets / rebuild regression ------------------------------------------------------

func test_set_scope_resets_every_control_to_no_constraint() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	_square_face(doc, Color.BLUE)
	var p := _panel()
	var rows := GridFilter.stats(doc, PackedInt32Array())
	p.set_scope(rows, "all")
	(p._fill_chip_row.get_child(0) as Button).button_pressed = true
	p._invert_check.button_pressed = true
	p.set_scope(rows, "all")  # a fresh open/re-scope must clear the previous picks
	var c := p.criteria()
	assert_true(c.fills.is_empty())
	assert_false(c.invert)


func test_fill_chip_rebuild_replaces_rather_than_doubles() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)
	_square_face(doc, Color.BLUE)
	var p := _panel()
	var rows := GridFilter.stats(doc, PackedInt32Array())
	p.set_scope(rows, "all")
	assert_eq(p._fill_chip_row.get_child_count(), 2)
	p.set_scope(rows, "all")  # rebuilding against the same rows must not accumulate stale chips
	assert_eq(p._fill_chip_row.get_child_count(), 2)


func test_fill_chip_grid_honours_chip_columns() -> void:
	var p := _panel()
	assert_eq(p._fill_chip_row.columns, GridFilterPanel.CHIP_COLUMNS)


# --- Presets ------------------------------------------------------------------------------------

func test_slivers_preset_caps_the_max_area_slider() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)  # area 4
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(10, 0))
	var v3 := doc.vertices.add(Vector2(10, 10))
	var v4 := doc.vertices.add(Vector2(0, 10))
	doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), 0, Color.BLUE)  # area 100
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	p._on_preset_slivers()
	assert_eq(p._area_min_slider.value, 0.0)
	assert_lt(p._area_max_slider.value, GridFilterPanel.AREA_STEPS)


func test_complex_preset_raises_the_min_anchors_slider() -> void:
	var doc := _doc()
	_square_face(doc, Color.RED)  # 4 vertices
	var p := _panel()
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	p._on_preset_complex()
	assert_eq(p._anchors_min_slider.value, p._anchors_min_slider.max_value)


# --- Layout (a page of the bottom dock) --------------------------------------------------------

## The dense page of the bottom dock: titled, a TALL fixed height, and the scope never changes it -- a plain
## scope and a busy one (many facets showing) are the same height, the facets just add or remove columns.
func test_is_a_tall_page_whose_height_ignores_the_scope() -> void:
	var col := VBoxContainer.new()
	col.size = Vector2(1200, 500)
	_mount(col)
	var p := GridFilterPanel.new()
	col.add_child(p)
	await _await_frames(2)
	assert_true(p is ContextPage)
	assert_eq(p.title_label().text, "Filter")
	assert_eq(p.body_height(), ContextPage.TALL_BODY_H)
	var h := p.get_combined_minimum_size().y
	var doc := _doc()
	_square_face(doc, Color.RED)
	_square_face(doc, Color.BLUE)
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	await _await_frames(2)
	assert_eq(p.get_combined_minimum_size().y, h)


## The scope line is the title bar's context, and the match count its badge.
func test_the_title_bar_carries_the_scope_line_and_the_match_count() -> void:
	var p := _panel()
	var doc := _doc()
	_square_face(doc, Color.RED)
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "selection")
	assert_eq(p.context_label().text, "selection - 1")
	p.set_match_count(0, 1)
	assert_eq(p.badge_label().text, "0 / 1")
	assert_true(p.badge_label().visible)


## A facet column hides itself once every facet in it has (no gap, no stranded rule): a one-colour,
## one-layer scope leaves only FILL's chips and the geometry sliders.
func test_a_facet_column_hides_with_its_facets() -> void:
	var p := _panel()
	var doc := _doc()
	_square_face(doc, Color.RED)
	p.set_scope(GridFilter.stats(doc, PackedInt32Array()), "all")
	assert_false(p._layer_section.visible)
	assert_false(p._layer_section.get_parent().get_parent().visible)  # its whole column
	assert_true(p._fill_section.get_parent().get_parent().visible)
