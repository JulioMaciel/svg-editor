extends "res://tests/framework/test_case.gd"
## SvgNode: the has_fill/has_stroke gates the flattener branches on, the explicit SVG-keyword to
## Geometry2D-enum mappings (the two enums do NOT share an order), local bounds from the real
## sampled curve, and the sparse JSON form.


func _path_with_square() -> SvgNode:
	var n := SvgNode.new(1, SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(2, 0))
	sp.add_anchor(Vector2(2, 2))
	sp.add_anchor(Vector2(0, 2))
	n.subpaths = [sp]
	return n


func test_defaults_are_filled_and_unstroked() -> void:
	var n := _path_with_square()
	assert_true(n.has_fill())
	assert_false(n.has_stroke())
	assert_false(n.is_group())


func test_fill_none_removes_the_fill() -> void:
	var n := _path_with_square()
	n.fill_none = true
	assert_false(n.has_fill())


func test_group_never_fills_or_strokes() -> void:
	var g := SvgNode.new(1, SvgNode.Kind.GROUP)
	g.stroke_none = false
	g.stroke_width = 2.0
	assert_true(g.is_group())
	assert_false(g.has_fill())
	assert_false(g.has_stroke())


func test_geometryless_path_never_fills_or_strokes() -> void:
	var n := SvgNode.new(1, SvgNode.Kind.PATH)
	n.stroke_none = false
	n.stroke_width = 1.0
	assert_false(n.has_fill())
	assert_false(n.has_stroke())


func test_zero_width_stroke_does_not_bake() -> void:
	var n := _path_with_square()
	n.stroke_none = false
	n.stroke_width = 0.0
	assert_false(n.has_stroke())
	n.stroke_width = 0.25
	assert_true(n.has_stroke())


func test_linejoin_maps_to_geometry2d_join_types() -> void:
	var n := _path_with_square()
	n.stroke_linejoin = SvgNode.LineJoin.MITER
	assert_eq(n.geometry_join(), Geometry2D.JOIN_MITER)
	n.stroke_linejoin = SvgNode.LineJoin.ROUND
	assert_eq(n.geometry_join(), Geometry2D.JOIN_ROUND)
	n.stroke_linejoin = SvgNode.LineJoin.BEVEL
	assert_eq(n.geometry_join(), Geometry2D.JOIN_SQUARE)


func test_linecap_maps_to_geometry2d_end_types() -> void:
	var n := _path_with_square()
	n.stroke_linecap = SvgNode.LineCap.BUTT
	assert_eq(n.geometry_end(), Geometry2D.END_BUTT)
	n.stroke_linecap = SvgNode.LineCap.ROUND
	assert_eq(n.geometry_end(), Geometry2D.END_ROUND)
	n.stroke_linecap = SvgNode.LineCap.SQUARE
	assert_eq(n.geometry_end(), Geometry2D.END_SQUARE)


func test_local_bounds_covers_the_geometry() -> void:
	assert_eq(_path_with_square().local_bounds(), Rect2(0, 0, 2, 2))


func test_local_bounds_follows_a_bow_past_the_anchor_hull() -> void:
	var n := SvgNode.new(1, SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0, 4))
	sp.add_anchor(Vector2(4, 0), Vector2(0, 4), Vector2.ZERO)
	n.subpaths = [sp]
	assert_gt(n.local_bounds(24.0).size.y, 2.0)


func test_local_bounds_of_empty_node_is_empty() -> void:
	assert_eq(SvgNode.new(1, SvgNode.Kind.PATH).local_bounds(), Rect2())


func test_json_omits_defaults() -> void:
	var d := SvgNode.new(3, SvgNode.Kind.PATH).to_json()
	assert_false(d.has("name"))
	assert_false(d.has("hidden"))
	assert_false(d.has("locked"))
	assert_false(d.has("opacity"))
	assert_false(d.has("xf"))
	assert_false(d.has("stroke"))
	assert_false(d.has("paint_order"))
	assert_false(d.has("needs_raster"))


func test_json_round_trip_preserves_paint_and_transform() -> void:
	var n := _path_with_square()
	n.name = "Leaf"
	n.visible = false
	n.locked = true
	n.opacity = 0.4
	n.transform = Transform2D(0.5, Vector2(3, 7))
	n.fill = Color("112233ff")
	n.fill_rule = SvgNode.FillRule.EVENODD
	n.stroke_none = false
	n.stroke = Color("445566ff")
	n.stroke_width = 0.75
	n.stroke_linejoin = SvgNode.LineJoin.ROUND
	n.stroke_linecap = SvgNode.LineCap.SQUARE
	n.paint_order = SvgNode.PaintOrder.STROKE_FILL
	n.tint_target = true

	var back := SvgNode.from_json(n.id, n.to_json())
	assert_eq(back.name, "Leaf")
	assert_false(back.visible)
	assert_true(back.locked)
	assert_eq(back.opacity, 0.4)
	assert_eq(back.transform, n.transform)
	assert_eq(back.fill, n.fill)
	assert_eq(back.fill_rule, SvgNode.FillRule.EVENODD)
	assert_false(back.stroke_none)
	assert_eq(back.stroke, n.stroke)
	assert_eq(back.stroke_width, 0.75)
	assert_eq(back.stroke_linejoin, SvgNode.LineJoin.ROUND)
	assert_eq(back.stroke_linecap, SvgNode.LineCap.SQUARE)
	assert_eq(back.paint_order, SvgNode.PaintOrder.STROKE_FILL)
	assert_true(back.tint_target)
	assert_size(back.subpaths, 1)


func test_json_round_trip_preserves_a_gradient_fill() -> void:
	var n := _path_with_square()
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.RADIAL
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(1, 1)
	fg.p1 = Vector2(2, 1)
	n.gradient = fg
	var back := SvgNode.from_json(n.id, n.to_json())
	assert_not_null(back.gradient)
	assert_eq(back.gradient.kind, FaceGradient.Kind.RADIAL)
	assert_size(back.gradient.stops, 2)
	assert_eq(back.gradient.p0, Vector2(1, 1))


func test_raw_attrs_survive_a_round_trip_uninterpreted() -> void:
	var n := _path_with_square()
	n.raw_attrs["data-figma-id"] = "42:7"
	n.raw_attrs["mix-blend-mode"] = "multiply"
	var back := SvgNode.from_json(n.id, n.to_json())
	assert_eq(back.raw_attrs["data-figma-id"], "42:7")
	assert_eq(back.raw_attrs["mix-blend-mode"], "multiply")


func test_clone_is_independent_including_gradient_and_subpaths() -> void:
	var n := _path_with_square()
	n.gradient = FaceGradient.new()
	n.gradient.add_stop(0.0, Color.RED)
	n.raw_attrs["k"] = "v"
	var c := n.clone()
	c.subpaths[0].anchors[0] = Vector2(9, 9)
	c.gradient.p0 = Vector2(5, 5)
	c.raw_attrs["k"] = "changed"
	assert_eq(n.subpaths[0].anchors[0], Vector2(0, 0))
	assert_eq(n.gradient.p0, Vector2.ZERO)
	assert_eq(n.raw_attrs["k"], "v")
