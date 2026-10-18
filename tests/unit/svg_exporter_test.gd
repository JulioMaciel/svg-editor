extends "res://tests/framework/test_case.gd"
## SvgExporter.tree_to_svg -- the other half of SvgImport. Round-tripping through both is what keeps
## the SVG kind's claim honest -- an SVG asset comes back out as real SVG, not only as this app's own
## JSON. See .claude/docs/SVG_ASSETS.md.


func _svg_tree_with_square(a: Vector2, b: Vector2) -> SvgTree:
	var t := SvgTree.new()
	var id := t.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	t.get_node(id).subpaths = [sp]
	return t


## Parses `svg` back into a tree, the way a paste would.
func _reimport(svg: String, px_per_cell: int = 16) -> SvgTree:
	return SvgImport.parse(svg, px_per_cell)["tree"]


func _only_world_points(t: SvgTree) -> PackedVector2Array:
	var list := t.draw_list()
	assert_eq(list.size(), 1, "expected exactly one drawable node")
	var n := t.get_node(int(list[0]["id"]))
	var xf: Transform2D = list[0]["xform"]
	return n.subpaths[0].transformed(xf).sample(64.0)


func _bbox_of(pts: PackedVector2Array) -> Rect2:
	var r := Rect2(pts[0], Vector2.ZERO)
	for i in range(1, pts.size()):
		r = r.expand(pts[i])
	return r


func test_tree_to_svg_emits_a_well_formed_document() -> void:
	var svg := SvgExporter.tree_to_svg(_svg_tree_with_square(Vector2.ZERO, Vector2(2, 2)), 16)
	assert_contains(svg, "<svg")
	assert_contains(svg, "viewBox")
	assert_contains(svg, "<path")
	assert_contains(svg, "</svg>")


func test_tree_to_svg_output_is_readable_by_godots_own_rasterizer() -> void:
	var img := Image.new()
	assert_eq(img.load_svg_from_string(
		SvgExporter.tree_to_svg(_svg_tree_with_square(Vector2.ZERO, Vector2(2, 2)), 16), 1.0), OK)


func test_a_square_survives_a_round_trip_at_the_same_size() -> void:
	var t := _svg_tree_with_square(Vector2(1, 1), Vector2(3, 4))
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	var box := _bbox_of(_only_world_points(back))
	assert_lt(absf(box.size.x - 2.0), 0.01)
	assert_lt(absf(box.size.y - 3.0), 0.01)


func test_a_straight_path_round_trips_without_gaining_handles() -> void:
	var back := _reimport(SvgExporter.tree_to_svg(_svg_tree_with_square(Vector2.ZERO, Vector2(2, 2)), 16), 16)
	var list := back.draw_list()
	assert_true(back.get_node(int(list[0]["id"])).subpaths[0].is_straight())


func test_a_bowed_path_round_trips_as_a_curve() -> void:
	var t := SvgTree.new()
	var id := t.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0, 2))
	sp.add_anchor(Vector2(4, 0), Vector2(0, 2), Vector2.ZERO)
	t.get_node(id).subpaths = [sp]
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	var list := back.draw_list()
	var out := back.get_node(int(list[0]["id"])).subpaths[0]
	assert_false(out.is_straight())
	# Handles live in the NODE's local units; the cells-per-pixel scale sits on the importer's root
	# transform, so the comparison has to go through the composed basis.
	var xf: Transform2D = list[0]["xform"]
	assert_lt(xf.basis_xform(out.out_handles[0]).distance_to(Vector2(0, 2)), 0.01)


func test_paint_survives_a_round_trip() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(2, 2))
	var n := t.get_node(t.roots()[0])
	n.fill = Color("336699")
	n.stroke_none = false
	n.stroke = Color("aabbcc")
	n.stroke_width = 0.5
	n.stroke_linejoin = SvgNode.LineJoin.ROUND
	n.paint_order = SvgNode.PaintOrder.STROKE_FILL
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	var bn := back.get_node(int(back.draw_list()[0]["id"]))
	assert_eq(bn.fill, Color("336699"))
	assert_false(bn.stroke_none)
	assert_eq(bn.stroke, Color("aabbcc"))
	assert_eq(bn.stroke_linejoin, SvgNode.LineJoin.ROUND)
	assert_eq(bn.paint_order, SvgNode.PaintOrder.STROKE_FILL)


func test_fill_none_and_evenodd_survive_a_round_trip() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(2, 2))
	var n := t.get_node(t.roots()[0])
	n.fill_none = true
	n.fill_rule = SvgNode.FillRule.EVENODD
	n.stroke_none = false
	n.stroke_width = 0.2
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	var bn := back.get_node(int(back.draw_list()[0]["id"]))
	assert_true(bn.fill_none)
	assert_eq(bn.fill_rule, SvgNode.FillRule.EVENODD)


func test_groups_and_nesting_survive_a_round_trip() -> void:
	var t := SvgTree.new()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).name = "Body"
	var id := t.add(SvgNode.Kind.PATH, g)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [Vector2.ZERO, Vector2(2, 0), Vector2(2, 2)]:
		sp.add_anchor(p)
	t.get_node(id).subpaths = [sp]
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	# The importer wraps everything in its own viewport root, so the group sits one level deeper.
	assert_size(back.draw_list(), 1)
	var names: Array[String] = []
	for nid in back.ids():
		names.append(back.get_node(nid).name)
	assert_has(names, "Body")


func test_a_gradient_fill_survives_a_round_trip() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(4, 4))
	var fg := FaceGradient.new()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(4, 0)
	t.get_node(t.roots()[0]).gradient = fg
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	var bn := back.get_node(int(back.draw_list()[0]["id"]))
	assert_not_null(bn.gradient)
	assert_size(bn.gradient.stops, 2)
	assert_eq(bn.gradient.stops[0].color, Color.RED)
	# The axis comes back in the node's own units, which the export scaled by px_per_cell -- what
	# matters is that it still spans the geometry. See the regression test below.
	assert_lt(absf(bn.gradient.p1.x - bn.local_bounds(64.0).size.x), 0.01)


func test_a_hidden_node_round_trips_as_display_none() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(2, 2))
	t.get_node(t.roots()[0]).visible = false
	var svg := SvgExporter.tree_to_svg(t, 16)
	assert_contains(svg, 'display="none"')
	assert_empty(_reimport(svg, 16).draw_list())


func test_unmodelled_attributes_are_re_emitted_verbatim() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(2, 2))
	t.get_node(t.roots()[0]).raw_attrs["stroke-dasharray"] = "4 2"
	assert_contains(SvgExporter.tree_to_svg(t, 16), 'stroke-dasharray="4 2"')


func test_an_empty_tree_still_emits_a_valid_document() -> void:
	var svg := SvgExporter.tree_to_svg(SvgTree.new(), 16)
	assert_contains(svg, "<svg")
	assert_contains(svg, "</svg>")
	var img := Image.new()
	assert_eq(img.load_svg_from_string(svg, 1.0), OK)


func test_a_null_tree_is_tolerated() -> void:
	assert_contains(SvgExporter.tree_to_svg(null, 16), "<svg")


## --- Regressions ---------------------------------------------------------------------------------

func test_a_gradient_axis_is_written_in_the_same_scale_as_the_geometry() -> void:
	# Regression: the defs were emitted at scale 1.0 while every path coordinate was multiplied by
	# px_per_cell, so a copied gradient rendered compressed into a 1/px_per_cell band at the corner.
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(4, 4))
	var fg := FaceGradient.new()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(4, 0)
	t.get_node(t.roots()[0]).gradient = fg
	var back := _reimport(SvgExporter.tree_to_svg(t, 16), 16)
	var bn := back.get_node(int(back.draw_list()[0]["id"]))
	# The axis has to span the shape, whatever units both ended up in.
	var width := bn.local_bounds(64.0).size.x
	assert_gt(width, 0.0)
	assert_lt(absf(bn.gradient.p1.x - width), 0.01,
		"the gradient axis must still span the geometry after a round trip")


func test_a_clip_path_survives_copy_as_svg() -> void:
	# Regression: clips were stored and honoured by the bake but never emitted, so each round trip
	# silently dropped them and the exported atlas stopped matching the copied markup.
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(4, 4))
	var clip := SvgSubpath.new()
	clip.closed = true
	for p in [Vector2(0, 0), Vector2(2, 0), Vector2(2, 4), Vector2(0, 4)]:
		clip.add_anchor(p)
	t.get_node(t.roots()[0]).clip_subpaths = [clip]
	var svg := SvgExporter.tree_to_svg(t, 16)
	assert_contains(svg, "clipPath")
	assert_contains(svg, "clip-path")
	var back := _reimport(svg, 16)
	assert_true(back.get_node(int(back.draw_list()[0]["id"])).has_clip())


func test_two_nodes_with_the_same_name_do_not_emit_a_duplicate_id() -> void:
	# Regression: the display name went straight into `id`, and two pen-tool paths both default to
	# "Path" -- invalid XML, and a node named grad<n> could shadow a real gradient def.
	var t := SvgTree.new()
	for i in 2:
		var id := t.add(SvgNode.Kind.PATH)
		var sp := SvgSubpath.new()
		sp.closed = true
		for p in [Vector2.ZERO, Vector2(2, 0), Vector2(2, 2)]:
			sp.add_anchor(p)
		t.get_node(id).subpaths = [sp]
		t.get_node(id).name = "Path"
	var svg := SvgExporter.tree_to_svg(t, 16)
	var first := svg.find('id="')
	var second := svg.find('id="', first + 1)
	assert_gt(second, -1, "expected two id attributes")
	assert_ne(svg.substr(first, svg.find('"', first + 4) - first),
		svg.substr(second, svg.find('"', second + 4) - second), "ids must be unique")


func test_a_name_with_illegal_id_characters_is_sanitized() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(2, 2))
	t.get_node(t.roots()[0]).name = "my shape"
	assert_false(SvgExporter.tree_to_svg(t, 16).contains('id="my shape"'))


func test_node_named_grad_or_clip_does_not_hang_the_id_loop() -> void:
	var t := _svg_tree_with_square(Vector2.ZERO, Vector2(2, 2))
	var id := int(t.draw_list()[0]["id"])
	t.get_node(id).name = "gradient1"
	var svg := SvgExporter.tree_to_svg(t, 16)  # a hang here times the suite out
	assert_contains(svg, "<svg")
	assert_false(svg.contains("id=\"gradient1\""), "a name inside the generated-def namespace moves out of it")
