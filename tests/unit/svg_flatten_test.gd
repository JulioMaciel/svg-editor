extends "res://tests/framework/test_case.gd"
## SvgFlatten: the adapter that lets an SVG asset through the grid pipeline. Covers the dictionary
## shape matching AtlasBoundarySampler's exactly, fills, hole classification under both fill rules,
## stroke-to-geometry conversion, paint order, gradients, transforms, and the raster-fallback split.


func _tree() -> SvgTree:
	return SvgTree.new()


## A closed square as one subpath, wound in the given direction.
func _square(a: Vector2, b: Vector2, reverse: bool = false) -> SvgSubpath:
	var pts: Array[Vector2] = [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
	if reverse:
		pts.reverse()
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in pts:
		sp.add_anchor(p)
	return sp


func _path_node(t: SvgTree, subpaths: Array[SvgSubpath], parent: int = -1) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH, parent)
	var n := t.get_node(id)
	n.subpaths = subpaths
	return n


func _area(poly: PackedVector2Array) -> float:
	var total := 0.0
	var n := poly.size()
	for i in n:
		total += poly[i].x * poly[(i + 1) % n].y - poly[(i + 1) % n].x * poly[i].y
	return absf(total) * 0.5


func _bbox(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for i in range(1, poly.size()):
		r = r.expand(poly[i])
	return r


# --- seam contract -------------------------------------------------------------------------------

func test_returns_the_same_keys_atlas_boundary_sampler_does() -> void:
	# This parity is the whole point: AtlasExportCoordinator consumes one dictionary shape and never
	# learns which asset kind produced it.
	var grid_keys := AtlasBoundarySampler.build(AssetDocument.new()).keys()
	var svg_keys := SvgFlatten.build(_tree()).keys()
	for key in grid_keys:
		assert_has(svg_keys, key, "SvgFlatten is missing the seam key: " + str(key))


func test_all_output_arrays_stay_index_parallel() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.stroke_none = false
	n.stroke_width = 1.0
	var built := SvgFlatten.build(t)
	var count: int = (built["polygons"] as Array).size()
	assert_gt(count, 1)
	assert_size(built["holes"], count)
	assert_size(built["colors"], count)
	assert_size(built["paint"], count)
	assert_size(built["pattern_recipe_ids"], count)
	assert_size(built["tint_target"], count)


func test_empty_tree_yields_empty_arrays() -> void:
	var built := SvgFlatten.build(_tree())
	assert_empty(built["polygons"])
	assert_empty(built["colors"])


func test_null_tree_is_tolerated() -> void:
	assert_empty(SvgFlatten.build(null)["polygons"])


# --- fills ---------------------------------------------------------------------------------------

func test_a_filled_square_becomes_one_polygon_with_its_colour() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.fill = Color("336699")
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 1)
	assert_eq(_bbox(built["polygons"][0]), Rect2(0, 0, 4, 4))
	assert_eq(built["colors"][0], Color("336699"))
	assert_empty(built["holes"][0])
	assert_eq(built["pattern_recipe_ids"][0], -1)


func test_offset_translates_every_emitted_point() -> void:
	var t := _tree()
	_path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	var built := SvgFlatten.build(t, Vector2(10, 5))
	assert_eq(_bbox(built["polygons"][0]), Rect2(10, 5, 4, 4))


func test_fill_none_emits_no_polygon() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.fill_none = true
	assert_empty(SvgFlatten.build(t)["polygons"])


func test_a_hidden_node_contributes_nothing() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.visible = false
	assert_empty(SvgFlatten.build(t)["polygons"])


func test_composed_opacity_multiplies_the_fill_alpha() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).opacity = 0.5
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))], g)
	n.opacity = 0.5
	n.fill = Color(1, 1, 1, 1)
	assert_lt(absf(SvgFlatten.build(t)["colors"][0].a - 0.25), 0.001)


func test_group_transform_is_applied_to_the_geometry() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).transform = Transform2D(0.0, Vector2(10, 0))
	_path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))], g)
	assert_eq(_bbox(SvgFlatten.build(t)["polygons"][0]), Rect2(10, 0, 4, 4))


func test_paint_order_follows_the_tree_so_later_nodes_come_last() -> void:
	var t := _tree()
	_path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))]).fill = Color.RED
	_path_node(t, [_square(Vector2(1, 1), Vector2(3, 3))]).fill = Color.BLUE
	var built := SvgFlatten.build(t)
	# PolygonSdf.nearest_polygon_index walks backwards, so "on top" must be last.
	assert_eq(built["colors"][0], Color.RED)
	assert_eq(built["colors"][1], Color.BLUE)


func test_tint_target_is_carried_but_suppressed_by_a_gradient() -> void:
	var t := _tree()
	var plain := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	plain.tint_target = true
	assert_true(SvgFlatten.build(t)["tint_target"][0])
	plain.gradient = _linear_gradient()
	assert_false(SvgFlatten.build(t)["tint_target"][0])


# --- holes ---------------------------------------------------------------------------------------

func test_a_donut_becomes_one_polygon_with_one_hole() -> void:
	var t := _tree()
	# Outer and inner wound OPPOSITE ways -- how every authoring tool marks a hole under nonzero.
	_path_node(t, [_square(Vector2.ZERO, Vector2(10, 10)),
		_square(Vector2(3, 3), Vector2(7, 7), true)])
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 1)
	assert_size(built["holes"][0], 1)
	assert_eq(_bbox(built["polygons"][0]), Rect2(0, 0, 10, 10))
	assert_eq(_bbox(built["holes"][0][0]), Rect2(3, 3, 4, 4))


func test_nonzero_keeps_a_same_wound_inner_ring_solid() -> void:
	# Under nonzero, a nested ring wound the SAME way adds coverage rather than removing it, so it
	# stays its own filled polygon instead of becoming a hole.
	var t := _tree()
	_path_node(t, [_square(Vector2.ZERO, Vector2(10, 10)),
		_square(Vector2(3, 3), Vector2(7, 7))])
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 2)
	assert_empty(built["holes"][0])


func test_evenodd_makes_any_nested_ring_a_hole_regardless_of_winding() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10)),
		_square(Vector2(3, 3), Vector2(7, 7))])
	n.fill_rule = SvgNode.FillRule.EVENODD
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 1)
	assert_size(built["holes"][0], 1)


func test_evenodd_depth_two_is_solid_again() -> void:
	# Ring inside a hole is filled: odd depth is a hole, even depth is solid.
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(12, 12)),
		_square(Vector2(2, 2), Vector2(10, 10)), _square(Vector2(4, 4), Vector2(8, 8))])
	n.fill_rule = SvgNode.FillRule.EVENODD
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 2)


func test_two_side_by_side_rings_are_two_polygons_not_a_hole() -> void:
	var t := _tree()
	_path_node(t, [_square(Vector2.ZERO, Vector2(4, 4)),
		_square(Vector2(10, 0), Vector2(14, 4))])
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 2)
	assert_empty(built["holes"][0])
	assert_empty(built["holes"][1])


# --- strokes -------------------------------------------------------------------------------------

func test_a_closed_stroke_becomes_a_band_with_a_hole() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.fill_none = true
	n.stroke_none = false
	n.stroke_width = 2.0
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 1)
	assert_size(built["holes"][0], 1, "a closed stroke is a ring: it must carry its inner hole")
	# Half the width outside and half inside: outer 12x12, inner 8x8.
	var outer := _bbox(built["polygons"][0])
	assert_lt(absf(outer.size.x - 12.0), 0.01)
	var inner := _bbox(built["holes"][0][0])
	assert_lt(absf(inner.size.x - 8.0), 0.01)


func test_an_open_stroke_becomes_a_solid_quad() -> void:
	var t := _tree()
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(10, 0))
	var n := _path_node(t, [sp])
	n.fill_none = true
	n.stroke_none = false
	n.stroke_width = 2.0
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 1)
	assert_empty(built["holes"][0])
	assert_lt(absf(_area(built["polygons"][0]) - 20.0), 0.5)


func test_stroke_uses_the_stroke_colour_not_the_fill() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 1.0
	var built := SvgFlatten.build(t)
	assert_eq(built["colors"][0], Color.RED)
	assert_eq(built["colors"][1], Color.BLUE)


func test_default_paint_order_puts_the_stroke_over_the_fill() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 1.0
	var built := SvgFlatten.build(t)
	assert_eq(built["colors"][built["colors"].size() - 1], Color.BLUE)


func test_stroke_first_paint_order_puts_the_stroke_behind_the_fill() -> void:
	# This is the SVG equivalent of the grid model's old per-shape Border -- an outline sitting behind its shape,
	# with no derived geometry and no resync pass.
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 1.0
	n.paint_order = SvgNode.PaintOrder.STROKE_FILL
	var built := SvgFlatten.build(t)
	assert_eq(built["colors"][0], Color.BLUE)
	assert_eq(built["colors"][built["colors"].size() - 1], Color.RED)


func test_zero_width_stroke_emits_nothing() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.stroke_none = false
	n.stroke_width = 0.0
	assert_size(SvgFlatten.build(t)["polygons"], 1)  # the fill only


func test_stroke_width_scales_with_the_node_transform() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).transform = Transform2D.IDENTITY.scaled(Vector2(2, 2))
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(10, 0))
	var n := _path_node(t, [sp], g)
	n.fill_none = true
	n.stroke_none = false
	n.stroke_width = 1.0
	# Doubled scale: a 20-long line with a 2-wide pen.
	assert_lt(absf(_area(SvgFlatten.build(t)["polygons"][0]) - 40.0), 0.5)


func test_transform_scale_averages_the_two_axes() -> void:
	assert_eq(SvgFlatten.transform_scale(Transform2D.IDENTITY), 1.0)
	assert_eq(SvgFlatten.transform_scale(Transform2D.IDENTITY.scaled(Vector2(2, 4))), 3.0)


# --- gradients -----------------------------------------------------------------------------------

func _linear_gradient() -> FaceGradient:
	var fg := FaceGradient.new()
	fg.add_stop(0.0, Color.RED)
	fg.add_stop(1.0, Color.BLUE)
	fg.p0 = Vector2(0, 0)
	fg.p1 = Vector2(4, 0)
	return fg


func test_a_gradient_fill_produces_a_valid_per_pixel_sampler() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.gradient = _linear_gradient()
	var sampler: Callable = SvgFlatten.build(t)["paint"][0]
	assert_true(sampler.is_valid())
	var at_start: Color = sampler.call(Vector2(0, 2))
	var at_end: Color = sampler.call(Vector2(4, 2))
	assert_gt(at_start.r, at_end.r)
	assert_gt(at_end.b, at_start.b)


func test_a_flat_fill_produces_no_sampler() -> void:
	var t := _tree()
	_path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	assert_false((SvgFlatten.build(t)["paint"][0] as Callable).is_valid())


func test_the_gradient_axis_moves_with_the_node_transform_and_offset() -> void:
	# The axis must travel with the geometry, or a gradient desyncs from its own shape -- the same
	# invariant AtlasBoundarySampler keeps for a grid face.
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).transform = Transform2D(0.0, Vector2(100, 0))
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))], g)
	n.gradient = _linear_gradient()
	var sampler: Callable = SvgFlatten.build(t, Vector2(10, 0))["paint"][0]
	var at_start: Color = sampler.call(Vector2(110, 2))
	var at_end: Color = sampler.call(Vector2(114, 2))
	assert_gt(at_start.r, at_end.r)


func test_a_stroke_never_gets_a_gradient_sampler() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.gradient = _linear_gradient()
	n.stroke_none = false
	n.stroke_width = 1.0
	var paint: Array = SvgFlatten.build(t)["paint"]
	assert_true((paint[0] as Callable).is_valid())
	assert_false((paint[1] as Callable).is_valid())


# --- raster fallback -----------------------------------------------------------------------------

func test_a_raster_node_is_listed_rather_than_flattened() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.needs_raster = true
	var built := SvgFlatten.build(t)
	assert_empty(built["polygons"])
	assert_eq(built["raster_ids"], PackedInt32Array([n.id]))


func test_raster_nodes_do_not_stop_their_siblings_flattening() -> void:
	var t := _tree()
	_path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))]).needs_raster = true
	_path_node(t, [_square(Vector2(8, 0), Vector2(12, 4))])
	var built := SvgFlatten.build(t)
	assert_size(built["polygons"], 1)
	assert_size(built["raster_ids"], 1)


# --- bounds --------------------------------------------------------------------------------------

func test_bounds_covers_the_geometry() -> void:
	var t := _tree()
	_path_node(t, [_square(Vector2(2, 3), Vector2(6, 9))])
	assert_eq(SvgFlatten.bounds(t), Rect2(2, 3, 4, 6))


func test_bounds_grows_to_include_a_wide_stroke() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	n.stroke_none = false
	n.stroke_width = 4.0
	var b := SvgFlatten.bounds(t)
	assert_lt(b.position.x, -1.9)
	assert_gt(b.size.x, 13.9)


func test_bounds_of_an_empty_tree_is_empty() -> void:
	assert_eq(SvgFlatten.bounds(_tree()), Rect2())


## --- Bridged polygons (drawing only) ------------------------------------------------------------
## The canvas has no holes API, so a hole is spliced into the outer ring through a zero-width
## channel. The BAKE deliberately does not use this -- there a slit would read as a real boundary in
## the distance field.

func test_bridging_with_no_holes_returns_the_ring_untouched() -> void:
	var outer := _square(Vector2.ZERO, Vector2(10, 10)).sample(64.0)
	assert_eq(SvgFlatten.bridged_polygon(outer, []), outer)


func test_a_bridged_donut_is_one_simple_polygon_that_triangulates() -> void:
	var outer := _square(Vector2.ZERO, Vector2(10, 10)).sample(64.0)
	var hole := _square(Vector2(3, 3), Vector2(7, 7), true).sample(64.0)
	var merged := SvgFlatten.bridged_polygon(outer, [hole])
	assert_eq(merged.size(), outer.size() + hole.size() + 2, "outer + hole + both bridge duplicates")
	assert_not_empty(Geometry2D.triangulate_polygon(merged))


func test_a_bridged_donut_excludes_the_hole_from_its_area() -> void:
	var outer := _square(Vector2.ZERO, Vector2(10, 10)).sample(64.0)
	var hole := _square(Vector2(3, 3), Vector2(7, 7), true).sample(64.0)
	# 100 minus the 16 the hole removes; the bridge channel itself has zero width.
	assert_lt(absf(_area(SvgFlatten.bridged_polygon(outer, [hole])) - 84.0), 0.001)


func test_a_hole_wound_the_same_way_as_the_outer_ring_is_reversed_first() -> void:
	# Winding of an incoming hole is not guaranteed; bridging one that runs the same way as the outer
	# ring would produce a self-crossing polygon rather than a hole.
	var outer := _square(Vector2.ZERO, Vector2(10, 10)).sample(64.0)
	var hole := _square(Vector2(3, 3), Vector2(7, 7)).sample(64.0)
	assert_lt(absf(_area(SvgFlatten.bridged_polygon(outer, [hole])) - 84.0), 0.001)


func test_several_holes_all_get_bridged() -> void:
	var outer := _square(Vector2.ZERO, Vector2(20, 10)).sample(64.0)
	var h1 := _square(Vector2(2, 2), Vector2(6, 8), true).sample(64.0)
	var h2 := _square(Vector2(12, 2), Vector2(16, 8), true).sample(64.0)
	# 200 minus two 24-unit holes.
	assert_lt(absf(_area(SvgFlatten.bridged_polygon(outer, [h1, h2])) - 152.0), 0.001)


## Regression (2026-09-22, maga5's imported black outline): bridging is a CONSTRUCTION -- Eberly's +x
## ray from each hole's own rightmost vertex, rightmost hole first -- not a search for a closest pair
## that happens to be clear. The old search broke down past ~19 holes: a later bridge ran through the
## wrong copy of a vertex an earlier one had duplicated, ear clipping returned empty, and the canvas's
## self-union fallback then REFILLED every hole. Six holes per row is what exercises it: the row's
## rightmost hole bridges straight out to the outer edge, and every hole left of it then has to bridge
## THROUGH the ring that bridge left behind.
func test_many_holes_all_bridge_into_one_triangulatable_polygon() -> void:
	var outer := _rect_ring(Vector2.ZERO, Vector2(50, 50))
	var holes: Array[PackedVector2Array] = []
	for gy in 6:
		for gx in 6:
			var at := Vector2(2 + gx * 8, 2 + gy * 8)
			var h := _rect_ring(at, at + Vector2(5, 5))
			h.reverse()
			holes.append(h)
	var merged := SvgFlatten.bridged_polygon(outer, holes)
	assert_not_empty(Geometry2D.triangulate_polygon(merged), "36 holes")
	assert_lt(absf(_area(merged) - (2500.0 - 36.0 * 25.0)), 0.001)


func _rect_ring(a: Vector2, b: Vector2) -> PackedVector2Array:
	return PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])


## Regression (2026-09-20): a small hole sitting next to the FIRST hole's bridge. The first bridge
## leaves its two endpoints in the ring twice, and the plain closest-pair rule spliced the second hole
## in at the wrong copy -- a self-crossing ring, so triangulation came back empty and a layer outline
## with several holes drew nothing at all.
func test_a_hole_beside_an_earlier_bridge_still_triangulates() -> void:
	var outer := _rect_ring(Vector2(0, 0), Vector2(20, 20))
	var big := _rect_ring(Vector2(2, 2), Vector2(12, 12))
	big.reverse()
	for pos: Vector2 in [Vector2(0.3, 0.3), Vector2(1.0, 1.0), Vector2(1.5, 0.5), Vector2(2.0, 1.5), Vector2(3.0, 0.3)]:
		var small := _rect_ring(pos, pos + Vector2(0.4, 0.4))
		small.reverse()
		var merged := SvgFlatten.bridged_polygon(outer, [big, small])
		assert_not_empty(Geometry2D.triangulate_polygon(merged), "hole at %s" % pos)
		assert_lt(absf(_area(merged) - (400.0 - 100.0 - 0.16)), 0.001, "hole at %s" % pos)


## The closest vertex to the hole is across a one-unit-wide pocket (outside the polygon), so a bridge
## straight to it leaves the polygon; the channel has to go to a vertex the hole can actually see.
func test_a_bridge_never_runs_across_a_concave_pocket() -> void:
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(20, 6), Vector2(6, 6),
		Vector2(6, 7), Vector2(13, 7), Vector2(20, 7), Vector2(20, 20), Vector2(0, 20)])
	var hole := _rect_ring(Vector2(12, 4), Vector2(14, 5.8))
	var merged := SvgFlatten.bridged_polygon(outer, [hole])
	assert_not_empty(Geometry2D.triangulate_polygon(merged))
	assert_lt(absf(_area(merged) - (386.0 - 3.6)), 0.001)


## --- planarize (canvas-only recovery for a self-crossing ring) -----------------------------------
## A bowtie: (0,0) -> (4,4) -> (4,0) -> (0,4) -> close. The two diagonals cross in the middle, so the
## ring is not simple and ear-clipping can't triangulate it directly -- exactly the shape a real
## imported path's self-overlapping subpath reduces to (see CLAUDE.md "the last selected element
## goes transparent while zooming").

func _bowtie() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)])


func test_a_self_crossing_ring_fails_direct_triangulation() -> void:
	assert_empty(Geometry2D.triangulate_polygon(_bowtie()))


func test_planarize_splits_a_bowtie_into_pieces_that_all_triangulate() -> void:
	# The union collapses the two lobes into one contour pinched at the diagonals' crossing point
	# rather than two separate rings -- either shape is fine, since the point is that it triangulates.
	var pieces := SvgFlatten.planarize(_bowtie())
	assert_not_empty(pieces)
	for piece in pieces:
		assert_not_empty(Geometry2D.triangulate_polygon(piece))


## Real bug, 2026-09-19: Clipper's self-union comes back with an overshoot loop PINCHED off at a
## repeated vertex inside one output ring rather than as a separate ring. On a ~60k-cell² region
## with four such pinches, ear clipping rejected that ring exactly like the original and the canvas
## fallback drew nothing. Every piece planarize returns must now be pinch-free (no repeated vertex),
## fillable on its own, and together cover the same nonzero area.
func test_planarize_splits_a_pinched_union_into_pinch_free_pieces() -> void:
	# The bottom edge runs out past x=6, drops to y=-1, doubles back to x=5 and climbs across its own
	# path -- a small overshoot loop, the shape a cubic refit leaves across a thin neck.
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(6, -1), Vector2(5, -1),
		Vector2(5, 0), Vector2(5, 1), Vector2(10, 1), Vector2(10, 10), Vector2(0, 10)])
	var merged := Geometry2D.merge_polygons(ring, ring)
	var pinched := false
	for m in merged:
		var seen: Dictionary[Vector2, bool] = {}
		for p in m:
			pinched = pinched or seen.has(p)
			seen[p] = true
	assert_true(pinched)  # guards that this ring really exercises the pinched-union case
	var pieces := SvgFlatten.planarize(ring)
	var total := 0.0
	for piece in pieces:
		var seen_piece: Dictionary[Vector2, bool] = {}
		for p in piece:
			assert_false(seen_piece.has(p))
			seen_piece[p] = true
		assert_not_empty(Geometry2D.triangulate_polygon(piece))
		total += _area(piece)
	var merged_area := 0.0
	for m in merged:
		merged_area += _area(m)
	assert_lt(absf(total - merged_area), 0.001)


## `planarize_regions` is `planarize` before keyholing -- what an OUTLINE needs (a keyhole's channel is
## a seam to a polyline). Same regions, no bridge points added.
func test_planarize_regions_gives_each_lobe_of_a_bowtie_as_its_own_unbridged_region() -> void:
	var regions := SvgFlatten.planarize_regions(_bowtie())
	assert_gt(regions.size(), 1)
	var pieces := SvgFlatten.planarize(_bowtie())
	assert_size(pieces, regions.size())
	for i in regions.size():
		assert_empty(regions[i]["holes"] as Array)
		assert_eq(pieces[i], regions[i]["outer"])  # no hole -> keyhole is the identity


func test_planarize_leaves_an_already_simple_rings_area_unchanged() -> void:
	# Clipper is free to renormalize winding/start point, so this checks the SHAPE survived rather
	# than exact point order -- planarize is only ever called as a fallback once triangulation has
	# already failed, so an already-simple ring never actually reaches this in production.
	var square := _square(Vector2.ZERO, Vector2(4, 4)).sample(64.0)
	var pieces := SvgFlatten.planarize(square)
	assert_size(pieces, 1)
	assert_lt(absf(_area(pieces[0]) - _area(square)), 0.001)


## --- Per-node geometry (shared by the canvas and the bake) --------------------------------------

func test_node_geometry_matches_what_build_emits_for_the_same_node() -> void:
	# The canvas calls node_geometry directly; if it drifted from build(), the preview and the
	# exported asset would disagree.
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.stroke_none = false
	n.stroke_width = 1.0
	var whole := SvgFlatten.build(t)
	var one := SvgFlatten.node_geometry(n, Transform2D.IDENTITY, 1.0, Vector2.ZERO, SvgFlatten.DEFAULT_UNIT)
	assert_eq((one["polygons"] as Array).size(), (whole["polygons"] as Array).size())
	assert_eq((one["polygons"] as Array)[0], (whole["polygons"] as Array)[0])
	assert_eq((one["colors"] as Array)[1], (whole["colors"] as Array)[1])


func test_node_geometry_of_a_raster_node_is_empty() -> void:
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(4, 4))])
	n.needs_raster = true
	assert_empty(SvgFlatten.node_geometry(n, Transform2D.IDENTITY)["polygons"])


func test_node_geometry_tolerates_a_null_node() -> void:
	assert_empty(SvgFlatten.node_geometry(null, Transform2D.IDENTITY)["polygons"])


## --- Regressions ---------------------------------------------------------------------------------

func test_a_clip_that_cuts_a_hole_keeps_it_as_a_hole() -> void:
	# Regression: the clip step discarded every clockwise piece Clipper returned instead of keeping
	# it as a hole of the surviving ring, so a clip shaped like a window baked solid.
	var t := _tree()
	var n := _path_node(t, [_square(Vector2.ZERO, Vector2(10, 10))])
	# An annulus clip: outer ring with an opposite-wound ring inside it.
	var outer := _square(Vector2(1, 1), Vector2(9, 9))
	var inner := _square(Vector2(3, 3), Vector2(7, 7), true)
	n.clip_subpaths = [outer, inner]
	var entry := t.draw_list()[0]
	var geo := SvgFlatten.node_geometry(n, entry["xform"], 1.0, Vector2.ZERO, SvgFlatten.DEFAULT_UNIT,
		entry["clip"], bool(entry["clipped"]))
	var polys: Array = geo["polygons"]
	var holes: Array = geo["holes"]
	assert_size(polys, 1)
	assert_lt(absf(_area(polys[0]) - 64.0), 0.5, "the surviving ring is the clip's outer 8x8")
	assert_size(holes[0], 1, "the clip's inner ring must survive as a hole, not be discarded")


# --- ring_nesting (Make / Release Hole) ---------------------------------------------------------

func test_ring_nesting_flags_the_inner_ring_under_both_fill_rules() -> void:
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(20, 0), Vector2(20, 20), Vector2(0, 20)])
	var wound_like_outer := PackedVector2Array([Vector2(5, 5), Vector2(10, 5), Vector2(10, 10), Vector2(5, 10)])
	var wound_against := PackedVector2Array([Vector2(5, 5), Vector2(5, 10), Vector2(10, 10), Vector2(10, 5)])
	var rings: Array[PackedVector2Array] = [outer, wound_like_outer]
	assert_eq(SvgFlatten.ring_nesting(rings, SvgNode.FillRule.EVENODD)["hole"], [false, true])
	assert_eq(SvgFlatten.ring_nesting(rings, SvgNode.FillRule.NONZERO)["hole"], [false, false])
	rings = [outer, wound_against]
	assert_eq(SvgFlatten.ring_nesting(rings, SvgNode.FillRule.NONZERO)["hole"], [false, true])
	assert_eq(SvgFlatten.ring_nesting(rings, SvgNode.FillRule.NONZERO)["container"][1], 0)
