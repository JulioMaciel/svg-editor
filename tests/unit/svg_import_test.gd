extends "res://tests/framework/test_case.gd"
## SvgImport: the six basic shapes, the viewBox/px_per_cell viewport mapping, nested transforms,
## style inheritance and the style-beats-attribute rule, gradients (including objectBoundingBox
## units and href stop inheritance), the raster-fallback flagging, and tolerance of junk input.


func _tree(svg: String, px_per_cell: int = 16) -> SvgTree:
	var r := SvgImport.parse(svg, px_per_cell)
	return r["tree"]


func _warnings(svg: String) -> PackedStringArray:
	var r := SvgImport.parse(svg, 16)
	return r["warnings"]


## The one PATH node in a document, with its composed transform already applied to a copy of its
## geometry -- what actually lands on the canvas.
func _only_path(t: SvgTree) -> Dictionary:
	var list := t.draw_list()
	assert_eq(list.size(), 1, "expected exactly one drawable node")
	return list[0]


func _world_points(t: SvgTree) -> PackedVector2Array:
	var entry := _only_path(t)
	var n := t.get_node(int(entry["id"]))
	var xf: Transform2D = entry["xform"]
	return n.subpaths[0].transformed(xf).sample(64.0)


func _bbox(pts: PackedVector2Array) -> Rect2:
	var r := Rect2(pts[0], Vector2.ZERO)
	for i in range(1, pts.size()):
		r = r.expand(pts[i])
	return r


func _wrap(body: String, extra: String = "") -> String:
	return '<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" %s>%s</svg>' % [extra, body]


# --- viewport ------------------------------------------------------------------------------------

func test_px_per_cell_scales_user_units_into_cells() -> void:
	# A 32x32-unit rect at 16 px per cell is 2x2 cells.
	var pts := _world_points(_tree(_wrap('<rect x="0" y="0" width="32" height="32"/>'), 16))
	assert_eq(_bbox(pts), Rect2(0, 0, 2, 2))


func test_view_box_offset_and_scale_are_folded_into_the_root() -> void:
	# viewBox 0 0 32 32 mapped onto a 64x64 viewport doubles everything; then /16 gives cells.
	var svg := _wrap('<rect x="0" y="0" width="16" height="16"/>', 'viewBox="0 0 32 32"')
	assert_eq(_bbox(_world_points(_tree(svg, 16))), Rect2(0, 0, 2, 2))


func test_view_box_min_x_y_shifts_the_origin() -> void:
	var svg := _wrap('<rect x="10" y="10" width="16" height="16"/>', 'viewBox="10 10 64 64"')
	assert_eq(_bbox(_world_points(_tree(svg, 16))), Rect2(0, 0, 1, 1))


func test_missing_width_height_falls_back_to_the_view_box_size() -> void:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32"/></svg>'
	assert_eq(_bbox(_world_points(_tree(svg, 16))), Rect2(0, 0, 2, 2))


func test_width_with_a_px_unit_parses() -> void:
	var svg := '<svg xmlns="http://www.w3.org/2000/svg" width="64px" height="64px" viewBox="0 0 32 32"><rect width="16" height="16"/></svg>'
	assert_eq(_bbox(_world_points(_tree(svg, 16))), Rect2(0, 0, 2, 2))


# --- shapes --------------------------------------------------------------------------------------

func test_rect_becomes_a_closed_four_anchor_subpath() -> void:
	var t := _tree(_wrap('<rect x="0" y="0" width="16" height="16"/>'))
	var n := t.get_node(int(_only_path(t)["id"]))
	assert_size(n.subpaths, 1)
	assert_true(n.subpaths[0].closed)
	assert_eq(n.subpaths[0].size(), 4)


func test_rounded_rect_uses_eight_anchors_and_stays_inside_its_box() -> void:
	var t := _tree(_wrap('<rect x="0" y="0" width="32" height="32" rx="8"/>'))
	var n := t.get_node(int(_only_path(t)["id"]))
	assert_eq(n.subpaths[0].size(), 8)
	var box := _bbox(_world_points(t))
	assert_lt(absf(box.size.x - 2.0), 0.01)
	assert_lt(absf(box.size.y - 2.0), 0.01)


func test_rect_rx_mirrors_to_ry_when_only_one_is_given() -> void:
	var t := _tree(_wrap('<rect width="32" height="32" ry="8"/>'))
	assert_eq(t.get_node(int(_only_path(t)["id"])).subpaths[0].size(), 8)


func test_zero_size_rect_draws_nothing() -> void:
	assert_true(_tree(_wrap('<rect width="0" height="10"/>')).is_empty()
		or _tree(_wrap('<rect width="0" height="10"/>')).draw_list().is_empty())


func test_circle_becomes_a_closed_four_anchor_subpath_of_the_right_size() -> void:
	var t := _tree(_wrap('<circle cx="16" cy="16" r="16"/>'))
	var n := t.get_node(int(_only_path(t)["id"]))
	assert_true(n.subpaths[0].closed)
	assert_eq(n.subpaths[0].size(), 4)
	var box := _bbox(_world_points(t))
	assert_lt(absf(box.size.x - 2.0), 0.01)


func test_circle_points_lie_on_the_circle() -> void:
	var t := _tree(_wrap('<circle cx="32" cy="32" r="32"/>'), 32)
	for p in _world_points(t):
		assert_lt(absf(p.distance_to(Vector2(1, 1)) - 1.0), 0.001)


func test_ellipse_uses_independent_radii() -> void:
	var box := _bbox(_world_points(_tree(_wrap('<ellipse cx="32" cy="16" rx="32" ry="16"/>'))))
	assert_lt(absf(box.size.x - 4.0), 0.01)
	assert_lt(absf(box.size.y - 2.0), 0.01)


func test_line_becomes_an_open_two_anchor_subpath() -> void:
	var t := _tree(_wrap('<line x1="0" y1="0" x2="16" y2="16"/>'))
	var n := t.get_node(int(_only_path(t)["id"]))
	assert_false(n.subpaths[0].closed)
	assert_eq(n.subpaths[0].size(), 2)


func test_polyline_is_open_and_polygon_is_closed() -> void:
	var open := _tree(_wrap('<polyline points="0,0 16,0 16,16"/>'))
	var closed := _tree(_wrap('<polygon points="0,0 16,0 16,16"/>'))
	assert_false(open.get_node(int(_only_path(open)["id"])).subpaths[0].closed)
	assert_true(closed.get_node(int(_only_path(closed)["id"])).subpaths[0].closed)


func test_path_d_is_parsed() -> void:
	var t := _tree(_wrap('<path d="M0 0 L16 0 L16 16 Z"/>'))
	var n := t.get_node(int(_only_path(t)["id"]))
	assert_true(n.subpaths[0].closed)
	assert_eq(n.subpaths[0].size(), 3)


func test_multi_subpath_d_yields_several_subpaths() -> void:
	var t := _tree(_wrap('<path d="M0 0 L8 0 L8 8 Z M16 16 L24 16 L24 24 Z"/>'))
	assert_size(t.get_node(int(_only_path(t)["id"])).subpaths, 2)


# --- structure and transforms --------------------------------------------------------------------

func test_groups_nest_and_only_paths_are_drawn() -> void:
	var t := _tree(_wrap('<g><g><rect width="16" height="16"/></g></g>'))
	assert_eq(t.size(), 4)  # root + 2 groups + 1 path
	assert_size(t.draw_list(), 1)


func test_group_transform_composes_onto_children() -> void:
	var svg := _wrap('<g transform="translate(16,0)"><rect width="16" height="16"/></g>')
	assert_eq(_bbox(_world_points(_tree(svg))).position, Vector2(1, 0))


func test_nested_transforms_compose_in_order() -> void:
	var svg := _wrap('<g transform="translate(32,0)"><g transform="scale(2)"><rect width="16" height="16"/></g></g>')
	var box := _bbox(_world_points(_tree(svg)))
	assert_eq(box.position, Vector2(2, 0))
	assert_eq(box.size, Vector2(2, 2))


func test_matrix_transform_parses() -> void:
	var svg := _wrap('<rect width="16" height="16" transform="matrix(2 0 0 2 16 0)"/>')
	var box := _bbox(_world_points(_tree(svg)))
	assert_eq(box.position, Vector2(1, 0))
	assert_eq(box.size, Vector2(2, 2))


func test_rotate_about_a_centre_parses() -> void:
	# 180 degrees about (16,16) maps the 0..32 box onto itself.
	var svg := _wrap('<rect width="32" height="32" transform="rotate(180 16 16)"/>')
	var box := _bbox(_world_points(_tree(svg)))
	assert_lt(box.position.distance_to(Vector2.ZERO), 0.001)
	assert_lt(box.size.distance_to(Vector2(2, 2)), 0.001)


func test_id_and_inkscape_label_become_the_node_name() -> void:
	var t := _tree(_wrap('<g id="arm"><rect id="hand" width="8" height="8"/></g>'))
	var names: Array[String] = []
	for id in t.ids():
		names.append(t.get_node(id).name)
	assert_has(names, "arm")
	assert_has(names, "hand")


func test_inkscape_label_wins_over_id() -> void:
	var t := _tree(_wrap('<g id="layer1" inkscape:label="Body"><rect width="8" height="8"/></g>'))
	var names: Array[String] = []
	for id in t.ids():
		names.append(t.get_node(id).name)
	assert_has(names, "Body")


# --- paint ---------------------------------------------------------------------------------------

func _paint_node(body: String) -> SvgNode:
	var t := _tree(_wrap(body))
	return t.get_node(int(_only_path(t)["id"]))


func test_default_fill_is_black_per_the_spec() -> void:
	assert_eq(_paint_node('<rect width="8" height="8"/>').fill, Color.BLACK)


func test_hex_fill_parses() -> void:
	assert_eq(_paint_node('<rect width="8" height="8" fill="#ff8800"/>').fill, Color("ff8800"))


func test_short_hex_fill_parses() -> void:
	assert_eq(_paint_node('<rect width="8" height="8" fill="#f80"/>').fill, Color("ff8800"))


func test_named_colour_parses() -> void:
	assert_eq(_paint_node('<rect width="8" height="8" fill="red"/>').fill, Color.RED)


func test_rgb_function_parses() -> void:
	_assert_color(_paint_node('<rect width="8" height="8" fill="rgb(255,136,0)"/>').fill, Color("ff8800"))


func test_rgb_percentages_parse() -> void:
	_assert_color(_paint_node('<rect width="8" height="8" fill="rgb(100%,0%,0%)"/>').fill, Color.RED)


func test_fill_none_sets_fill_none_not_a_clear_colour() -> void:
	var n := _paint_node('<rect width="8" height="8" fill="none"/>')
	assert_true(n.fill_none)
	assert_false(n.has_fill())


func test_fill_opacity_multiplies_the_alpha() -> void:
	assert_lt(absf(_paint_node('<rect width="8" height="8" fill="#ffffff" fill-opacity="0.5"/>').fill.a - 0.5), 0.01)


func test_style_attribute_beats_a_presentation_attribute() -> void:
	assert_eq(_paint_node('<rect width="8" height="8" fill="#ff0000" style="fill:#00ff00"/>').fill,
		Color.GREEN)


func test_fill_inherits_from_an_ancestor_group() -> void:
	var t := _tree(_wrap('<g fill="#00ff00"><rect width="8" height="8"/></g>'))
	assert_eq(t.get_node(int(_only_path(t)["id"])).fill, Color.GREEN)


func test_a_child_overrides_an_inherited_fill() -> void:
	var t := _tree(_wrap('<g fill="#00ff00"><rect width="8" height="8" fill="#0000ff"/></g>'))
	assert_eq(t.get_node(int(_only_path(t)["id"])).fill, Color.BLUE)


func test_current_color_resolves_against_the_inherited_color_property() -> void:
	var t := _tree(_wrap('<g color="#00ff00"><rect width="8" height="8" fill="currentColor"/></g>'))
	assert_eq(t.get_node(int(_only_path(t)["id"])).fill, Color.GREEN)


func test_stroke_is_off_unless_declared() -> void:
	assert_true(_paint_node('<rect width="8" height="8"/>').stroke_none)


func test_stroke_colour_width_join_and_cap_parse() -> void:
	var n := _paint_node('<rect width="8" height="8" stroke="#123456" stroke-width="3" stroke-linejoin="round" stroke-linecap="square"/>')
	assert_false(n.stroke_none)
	assert_eq(n.stroke, Color("123456"))
	assert_eq(n.stroke_width, 3.0)
	assert_eq(n.stroke_linejoin, SvgNode.LineJoin.ROUND)
	assert_eq(n.stroke_linecap, SvgNode.LineCap.SQUARE)


func test_stroke_width_defaults_to_one_when_only_a_colour_is_given() -> void:
	assert_eq(_paint_node('<rect width="8" height="8" stroke="#000"/>').stroke_width, 1.0)


func test_fill_rule_evenodd_parses() -> void:
	assert_eq(_paint_node('<rect width="8" height="8" fill-rule="evenodd"/>').fill_rule,
		SvgNode.FillRule.EVENODD)


func test_paint_order_stroke_first_is_recorded() -> void:
	# This is the SVG equivalent of the grid model's old per-shape Border: the outline sits BEHIND the fill.
	assert_eq(_paint_node('<rect width="8" height="8" stroke="#000" paint-order="stroke fill"/>').paint_order,
		SvgNode.PaintOrder.STROKE_FILL)


func test_opacity_lands_on_the_node() -> void:
	assert_lt(absf(_paint_node('<rect width="8" height="8" opacity="0.25"/>').opacity - 0.25), 0.001)


func test_display_none_hides_the_node() -> void:
	var t := _tree(_wrap('<rect width="8" height="8" display="none"/>'))
	assert_empty(t.draw_list())


func test_visibility_hidden_inherits_to_children() -> void:
	var t := _tree(_wrap('<g visibility="hidden"><rect width="8" height="8"/></g>'))
	assert_empty(t.draw_list())


# --- gradients -----------------------------------------------------------------------------------

func test_linear_gradient_fill_is_resolved() -> void:
	var body := '<defs><linearGradient id="g1"><stop offset="0" stop-color="#ff0000"/><stop offset="1" stop-color="#0000ff"/></linearGradient></defs><rect width="32" height="32" fill="url(#g1)"/>'
	var n := _paint_node(body)
	assert_not_null(n.gradient)
	assert_eq(n.gradient.kind, FaceGradient.Kind.LINEAR)
	assert_size(n.gradient.stops, 2)
	assert_eq(n.gradient.stops[0].color, Color.RED)
	assert_eq(n.gradient.stops[1].color, Color.BLUE)


func test_gradient_defined_after_its_use_still_resolves() -> void:
	# The two-pass design exists for this: a defs block at the bottom of the file is common.
	var body := '<rect width="32" height="32" fill="url(#g1)"/><defs><linearGradient id="g1"><stop offset="0" stop-color="#ff0000"/><stop offset="1" stop-color="#0000ff"/></linearGradient></defs>'
	assert_not_null(_paint_node(body).gradient)


func test_object_bounding_box_units_map_onto_the_shape() -> void:
	# The default units are fractions of the shape's own bbox: x1=0..x2=1 spans it left to right.
	var body := '<defs><linearGradient id="g1"><stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/></linearGradient></defs><rect x="0" y="0" width="32" height="32" fill="url(#g1)"/>'
	var n := _paint_node(body)
	assert_eq(n.gradient.p0, Vector2(0, 0))
	assert_eq(n.gradient.p1, Vector2(32, 0))


func test_user_space_on_use_units_are_taken_literally() -> void:
	var body := '<defs><linearGradient id="g1" gradientUnits="userSpaceOnUse" x1="4" y1="0" x2="20" y2="0"><stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/></linearGradient></defs><rect width="32" height="32" fill="url(#g1)"/>'
	var n := _paint_node(body)
	assert_eq(n.gradient.p0, Vector2(4, 0))
	assert_eq(n.gradient.p1, Vector2(20, 0))


func test_radial_gradient_becomes_a_centre_and_radius() -> void:
	var body := '<defs><radialGradient id="g1" gradientUnits="userSpaceOnUse" cx="10" cy="10" r="5"><stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/></radialGradient></defs><rect width="32" height="32" fill="url(#g1)"/>'
	var n := _paint_node(body)
	assert_eq(n.gradient.kind, FaceGradient.Kind.RADIAL)
	assert_eq(n.gradient.p0, Vector2(10, 10))
	assert_lt(absf(n.gradient.p0.distance_to(n.gradient.p1) - 5.0), 0.001)


func test_gradient_href_inherits_stops() -> void:
	var body := '<defs><linearGradient id="base"><stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/></linearGradient><linearGradient id="g2" href="#base" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="8" y2="0"/></defs><rect width="32" height="32" fill="url(#g2)"/>'
	var n := _paint_node(body)
	assert_not_null(n.gradient)
	assert_size(n.gradient.stops, 2)
	assert_eq(n.gradient.p1, Vector2(8, 0))


func test_gradient_xlink_href_also_inherits_stops() -> void:
	var body := '<defs><linearGradient id="base"><stop offset="0" stop-color="#f00"/><stop offset="1" stop-color="#00f"/></linearGradient><linearGradient id="g2" xlink:href="#base"/></defs><rect width="32" height="32" fill="url(#g2)"/>'
	assert_size(_paint_node(body).gradient.stops, 2)


func test_stop_opacity_and_percentage_offsets_parse() -> void:
	var body := '<defs><linearGradient id="g1"><stop offset="0%" stop-color="#f00" stop-opacity="0.5"/><stop offset="100%" stop-color="#00f"/></linearGradient></defs><rect width="32" height="32" fill="url(#g1)"/>'
	var n := _paint_node(body)
	assert_lt(absf(n.gradient.stops[0].color.a - 0.5), 0.01)
	assert_eq(n.gradient.stops[1].offset, 1.0)


func test_stop_style_attribute_is_read() -> void:
	var body := '<defs><linearGradient id="g1"><stop offset="0" style="stop-color:#00ff00"/><stop offset="1" stop-color="#00f"/></linearGradient></defs><rect width="32" height="32" fill="url(#g1)"/>'
	assert_eq(_paint_node(body).gradient.stops[0].color, Color.GREEN)


func test_unresolvable_gradient_reference_degrades_to_no_fill_with_a_warning() -> void:
	var n := _paint_node('<rect width="8" height="8" fill="url(#missing)"/>')
	assert_true(n.fill_none)
	assert_not_empty(_warnings(_wrap('<rect width="8" height="8" fill="url(#missing)"/>')))


# --- raster fallback -----------------------------------------------------------------------------

func test_text_is_kept_as_a_raster_node_not_dropped() -> void:
	var t := _tree(_wrap('<text x="0" y="10">hi</text>'))
	var list := t.draw_list()
	assert_size(list, 1)
	assert_true(t.get_node(int(list[0]["id"])).needs_raster)


func test_image_is_kept_as_a_raster_node() -> void:
	var t := _tree(_wrap('<image x="0" y="0" width="8" height="8" href="a.png"/>'))
	assert_size(t.draw_list(), 1)


func test_filter_reference_flags_the_node_for_raster() -> void:
	var t := _tree(_wrap('<rect width="8" height="8" filter="url(#f)"/>'))
	assert_true(t.get_node(int(_only_path(t)["id"])).needs_raster)


func test_dasharray_is_preserved_as_a_raw_attribute_with_a_warning() -> void:
	var body := '<rect width="8" height="8" stroke="#000" stroke-dasharray="4 2"/>'
	var t := _tree(_wrap(body))
	assert_eq(t.get_node(int(_only_path(t)["id"])).raw_attrs["stroke-dasharray"], "4 2")
	assert_not_empty(_warnings(_wrap(body)))


# --- tolerance -----------------------------------------------------------------------------------

func test_non_xml_input_returns_an_empty_tree_and_a_warning() -> void:
	var r := SvgImport.parse("this is not svg at all", 16)
	assert_true((r["tree"] as SvgTree).is_empty())
	assert_not_empty(r["warnings"])


func test_empty_document_warns_rather_than_erroring() -> void:
	assert_not_empty(_warnings('<svg xmlns="http://www.w3.org/2000/svg"></svg>'))


func test_unknown_element_is_transparent_and_its_children_survive() -> void:
	var t := _tree(_wrap('<unknownThing><rect width="8" height="8"/></unknownThing>'))
	assert_size(t.draw_list(), 1)


func test_title_and_desc_are_skipped_without_affecting_siblings() -> void:
	var t := _tree(_wrap('<title>An asset</title><desc>notes</desc><rect width="8" height="8"/>'))
	assert_size(t.draw_list(), 1)


func test_self_closing_and_paired_elements_both_close_their_scope() -> void:
	# A self-closing element has no END event; mishandling that corrupts the parent stack and would
	# reparent everything after it.
	var t := _tree(_wrap('<g transform="translate(16,0)"><rect width="8" height="8"/></g><rect width="8" height="8"/>'))
	var list := t.draw_list()
	assert_size(list, 2)
	# The second rect is OUTSIDE the translated group, so its transform must not carry the offset.
	var second: Transform2D = list[1]["xform"]
	assert_eq(second * Vector2.ZERO, Vector2.ZERO)


## Per-channel colour comparison with a tolerance -- rgb() channels divide by 255, so an exact
## assert_eq against a hex literal fails on the last bit. Color has no distance_to.
func _assert_color(actual: Color, expected: Color, tol: float = 0.01) -> void:
	var off := maxf(maxf(absf(actual.r - expected.r), absf(actual.g - expected.g)),
		maxf(absf(actual.b - expected.b), absf(actual.a - expected.a)))
	assert_lt(off, tol, "expected ~%s, got %s" % [expected, actual])


## --- clip paths ----------------------------------------------------------------------------------
## Resolved to real geometry rather than flagged for raster. That matters more than it sounds: Figma
## wraps EVERY export in a root group clipped to the artboard rect, so treating a clip as "needs
## raster" would flag the whole document.

func test_a_clip_path_resolves_to_geometry_not_a_raster_flag() -> void:
	var body := '<defs><clipPath id="c"><rect x="0" y="0" width="16" height="32"/></clipPath></defs>'
	body += '<rect width="32" height="32" clip-path="url(#c)"/>'
	var t := _tree(_wrap(body))
	var n := t.get_node(int(_only_path(t)["id"]))
	assert_false(n.needs_raster)
	assert_true(n.has_clip())
	assert_size(n.clip_subpaths, 1)


func test_a_clip_path_declared_after_its_use_still_resolves() -> void:
	var body := '<rect width="32" height="32" clip-path="url(#c)"/>'
	body += '<defs><clipPath id="c"><rect width="16" height="32"/></clipPath></defs>'
	assert_true(_tree(_wrap(body)).get_node(int(_only_path(_tree(_wrap(body)))["id"])).has_clip())


func test_a_clip_actually_cuts_the_flattened_geometry() -> void:
	var body := '<defs><clipPath id="c"><rect x="0" y="0" width="16" height="32"/></clipPath></defs>'
	body += '<rect width="32" height="32" fill="#ff0000" clip-path="url(#c)"/>'
	var built := SvgFlatten.build(_tree(_wrap(body)))
	assert_size(built["polygons"], 1)
	# 32 user units at 16 px/cell is 2 cells; the clip keeps the left half.
	assert_lt(absf(_bbox(built["polygons"][0]).size.x - 1.0), 0.01)


func test_a_clip_that_contains_the_art_is_a_no_op() -> void:
	# The common Figma case: a root group clipped to the whole artboard.
	var plain := SvgFlatten.build(_tree(_wrap('<rect width="32" height="32" fill="#f00"/>')))
	var body := '<defs><clipPath id="c"><rect x="-10" y="-10" width="100" height="100"/></clipPath></defs>'
	body += '<g clip-path="url(#c)"><rect width="32" height="32" fill="#f00"/></g>'
	var clipped := SvgFlatten.build(_tree(_wrap(body)))
	assert_size(clipped["polygons"], 1)
	assert_eq(_bbox(clipped["polygons"][0]), _bbox(plain["polygons"][0]))


func test_a_clip_on_a_group_applies_to_its_children() -> void:
	var body := '<defs><clipPath id="c"><rect x="0" y="0" width="16" height="32"/></clipPath></defs>'
	body += '<g clip-path="url(#c)"><rect width="32" height="32" fill="#f00"/></g>'
	var built := SvgFlatten.build(_tree(_wrap(body)))
	assert_size(built["polygons"], 1)
	assert_lt(absf(_bbox(built["polygons"][0]).size.x - 1.0), 0.01)


func test_nested_clips_intersect() -> void:
	var body := '<defs><clipPath id="a"><rect x="0" y="0" width="16" height="32"/></clipPath>'
	body += '<clipPath id="b"><rect x="0" y="0" width="32" height="16"/></clipPath></defs>'
	body += '<g clip-path="url(#a)"><rect width="32" height="32" fill="#f00" clip-path="url(#b)"/></g>'
	var built := SvgFlatten.build(_tree(_wrap(body)))
	assert_size(built["polygons"], 1)
	var box := _bbox(built["polygons"][0])
	assert_lt(absf(box.size.x - 1.0), 0.01)
	assert_lt(absf(box.size.y - 1.0), 0.01)


func test_a_clip_that_excludes_everything_removes_the_geometry() -> void:
	var body := '<defs><clipPath id="c"><rect x="100" y="100" width="8" height="8"/></clipPath></defs>'
	body += '<rect width="32" height="32" fill="#f00" clip-path="url(#c)"/>'
	assert_empty(SvgFlatten.build(_tree(_wrap(body)))["polygons"])


func test_a_clip_shape_honours_its_own_transform() -> void:
	var body := '<defs><clipPath id="c"><rect width="16" height="32" transform="translate(16,0)"/></clipPath></defs>'
	body += '<rect width="32" height="32" fill="#f00" clip-path="url(#c)"/>'
	var built := SvgFlatten.build(_tree(_wrap(body)))
	assert_size(built["polygons"], 1)
	# The clip moved to the right half, so the surviving piece starts at 1 cell.
	assert_lt(absf(_bbox(built["polygons"][0]).position.x - 1.0), 0.01)


func test_a_clip_made_of_a_path_works_too() -> void:
	var body := '<defs><clipPath id="c"><path d="M0 0 L16 0 L16 32 L0 32 Z"/></clipPath></defs>'
	body += '<rect width="32" height="32" fill="#f00" clip-path="url(#c)"/>'
	var built := SvgFlatten.build(_tree(_wrap(body)))
	assert_size(built["polygons"], 1)
	assert_lt(absf(_bbox(built["polygons"][0]).size.x - 1.0), 0.01)


func test_an_unresolvable_clip_reference_warns_and_is_ignored() -> void:
	var body := '<rect width="32" height="32" clip-path="url(#missing)"/>'
	var t := _tree(_wrap(body))
	assert_false(t.get_node(int(_only_path(t)["id"])).has_clip())
	assert_not_empty(_warnings(_wrap(body)))


func test_an_object_bounding_box_clip_is_skipped_with_a_warning() -> void:
	# Its units are fractions of the referencing element's bbox, which is not known during the
	# pre-pass; applying it in the wrong space would silently mangle the art.
	var body := '<defs><clipPath id="c" clipPathUnits="objectBoundingBox"><rect width="0.5" height="1"/></clipPath></defs>'
	body += '<rect width="32" height="32" clip-path="url(#c)"/>'
	var t := _tree(_wrap(body))
	assert_false(t.get_node(int(_only_path(t)["id"])).has_clip())
	assert_not_empty(_warnings(_wrap(body)))


func test_a_mask_still_flags_for_raster() -> void:
	var t := _tree(_wrap('<rect width="8" height="8" mask="url(#m)"/>'))
	assert_true(t.get_node(int(_only_path(t)["id"])).needs_raster)


func test_a_clip_survives_a_json_round_trip() -> void:
	var body := '<defs><clipPath id="c"><rect x="0" y="0" width="16" height="32"/></clipPath></defs>'
	body += '<rect width="32" height="32" clip-path="url(#c)"/>'
	var t := _tree(_wrap(body))
	var back := SvgTree.new()
	back.from_json(t.to_json())
	assert_true(back.get_node(int(_only_path(back)["id"])).has_clip())


## --- Regressions ---------------------------------------------------------------------------------

func test_skew_transforms_are_matched_case_insensitively() -> void:
	# Regression: SVG spells these skewX/skewY, but the match arms were lowercase and the function
	# name was never lowered, so every skew silently became identity.
	var svg := _wrap('<g transform="skewX(45)"><rect width="16" height="16"/></g>')
	var box := _bbox(_world_points(_tree(svg, 16)))
	assert_gt(box.size.x, 1.5, "a 45-degree x-skew must widen the shape")
	var svg_y := _wrap('<g transform="skewY(45)"><rect width="16" height="16"/></g>')
	assert_gt(_bbox(_world_points(_tree(svg_y, 16))).size.y, 1.5)


func test_two_nodes_sharing_a_clip_path_get_independent_geometry() -> void:
	# Regression: the collected clip array was assigned by reference, so every node referencing one
	# <clipPath> aliased a single set of live SvgSubpath objects.
	var body := '<defs><clipPath id="c"><rect width="16" height="32"/></clipPath></defs>'
	body += '<rect width="32" height="32" clip-path="url(#c)"/>'
	body += '<rect width="32" height="32" clip-path="url(#c)"/>'
	var t := _tree(_wrap(body))
	var list := t.draw_list()
	assert_size(list, 2)
	var a := t.get_node(int(list[0]["id"]))
	var b := t.get_node(int(list[1]["id"]))
	assert_true(a.has_clip())
	assert_true(b.has_clip())
	assert_ne(a.clip_subpaths, b.clip_subpaths, "the arrays must not be the same instance")
	a.clip_subpaths[0].anchors[0] = Vector2(99, 99)
	assert_ne(b.clip_subpaths[0].anchors[0], Vector2(99, 99),
		"editing one node's clip must not rewrite another's")


func test_absurd_group_nesting_is_cut_off_with_a_warning() -> void:
	var depth := SvgImport.MAX_NESTING + 40
	var svg := '<svg xmlns="http://www.w3.org/2000/svg">' + "<g>".repeat(depth) + '<rect width="1" height="1"/>' + "</g>".repeat(depth) + "</svg>"
	var res := SvgImport.parse(svg)
	var found := false
	for w in res["warnings"]:
		found = found or String(w).contains("Nested deeper")
	assert_true(found)
	assert_lt((res["tree"] as SvgTree).size(), SvgImport.MAX_NESTING + 5)
