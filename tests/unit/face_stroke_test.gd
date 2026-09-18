extends "res://tests/framework/test_case.gd"
## Tests for FaceStroke -- the shared Clipper-backed resolver behind both CanvasView's stroke draw
## and StrokeBoundarySampler's stroke bake. See .claude/docs/STROKES.md.
##
## `_square` is wound so TopologyOps.signed_area reports it POSITIVE -- this repo's canonical grid
## winding, per signed_area's own doc comment ("screen Y-down: clockwise loops are positive").


func _square(origin: Vector2, size: float) -> PackedVector2Array:
	return PackedVector2Array([
		origin, origin + Vector2(size, 0), origin + Vector2(size, size), origin + Vector2(0, size),
	])


func _square_reversed(origin: Vector2, size: float) -> PackedVector2Array:
	var sq := _square(origin, size)
	sq.reverse()
	return sq


func _bbox(pts: PackedVector2Array) -> Rect2:
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


func _area(pts: PackedVector2Array) -> float:
	var s := 0.0
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return absf(s) * 0.5


func test_winding_confirmed_positive_for_square() -> void:
	assert_gt(TopologyOps.signed_area(_square(Vector2.ZERO, 10.0)), 0.0,
		"test fixture assumption: _square must be the canonical positive winding")


func test_center_produces_one_outer_and_one_hole() -> void:
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	var holes: Array = res["holes"]
	assert_size(outers, 1)
	assert_size(holes, 1)
	assert_size(holes[0], 1, "CENTER's END_JOINED band must carry exactly one inner ring")
	var outer_box := _bbox(outers[0])
	var hole_box := _bbox((holes[0] as Array)[0])
	assert_true(outer_box.is_equal_approx(Rect2(-1, -1, 12, 12)), "outer bbox: %s" % [outer_box])
	assert_true(hole_box.is_equal_approx(Rect2(1, 1, 8, 8)), "hole bbox: %s" % [hole_box])


func test_inside_shares_outer_edge_with_input() -> void:
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.StrokeAlign.INSIDE, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	var holes: Array = res["holes"]
	assert_size(outers, 1)
	var outer_box := _bbox(outers[0])
	assert_true(outer_box.is_equal_approx(Rect2(0, 0, 10, 10)),
		"INSIDE's outer ring must be bit-for-bit the input boundary: %s" % [outer_box])
	assert_size(holes[0], 1)
	var hole_box := _bbox((holes[0] as Array)[0])
	assert_true(hole_box.is_equal_approx(Rect2(2, 2, 6, 6)), "hole bbox: %s" % [hole_box])


func test_outside_shares_inner_edge_with_input() -> void:
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	var holes: Array = res["holes"]
	assert_size(outers, 1)
	var outer_box := _bbox(outers[0])
	assert_true(outer_box.is_equal_approx(Rect2(-2, -2, 14, 14)), "outer bbox: %s" % [outer_box])
	assert_size(holes[0], 1)
	var hole_box := _bbox((holes[0] as Array)[0])
	assert_true(hole_box.is_equal_approx(Rect2(0, 0, 10, 10)),
		"OUTSIDE's hole ring must be bit-for-bit the input boundary: %s" % [hole_box])


## The delta-sign pin: OUTSIDE must GROW total area relative to the input square. This is the one
## fact this file could not verify by reading code alone (Geometry2D.offset_polygon's delta sign
## for this repo's winding convention) -- if this fails, the fix is the single normalization line
## in FaceStroke.resolve.
func test_outside_grows_area() -> void:
	var input_area := _area(_square(Vector2.ZERO, 10.0))
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	assert_not_empty(outers)
	assert_gt(_area(outers[0]), input_area)


func test_winding_reversed_input_produces_same_result() -> void:
	var fwd := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var rev := FaceStroke.resolve(_square_reversed(Vector2.ZERO, 10.0), 2.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var fwd_outers: Array = fwd["outers"]
	var rev_outers: Array = rev["outers"]
	assert_size(rev_outers, fwd_outers.size())
	assert_true(_bbox(fwd_outers[0]).is_equal_approx(_bbox(rev_outers[0])),
		"a reversed-winding input must resolve to the same band")


func test_width_zero_is_empty() -> void:
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 0.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	assert_empty(res["outers"])
	assert_empty(res["holes"])


func test_width_negative_is_empty() -> void:
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), -1.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	assert_empty(res["outers"])


func test_degenerate_two_point_ring_is_empty() -> void:
	var res := FaceStroke.resolve(PackedVector2Array([Vector2.ZERO, Vector2(10, 0)]), 1.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	assert_empty(res["outers"])


## A 3-point ring passes the ring.size() < 3 guard, but is collinear (zero area) -- not a shape
## that TopologyOps would ever actually produce (a real face is validated to have positive area),
## but Geometry2D's honest answer for it is a real thin band around the line, not nothing. Assert
## the lenient contract (no crash, valid geometry), not emptiness.
func test_degenerate_collinear_ring_produces_a_band() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(10, 0)])
	var res := FaceStroke.resolve(ring, 1.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	assert_not_empty(outers)
	for o in outers:
		var poly: PackedVector2Array = o
		assert_gt(poly.size(), 2)


## Figma behaviour: an INSIDE stroke wider than the shape's own half-thickness fills the WHOLE
## face rather than vanishing -- offset_polygon(-width) returns no inner ring to subtract, so the
## difference accumulator is left as the untouched input ring.
func test_inside_wider_than_shape_fills_whole_face() -> void:
	var res := FaceStroke.resolve(_square(Vector2.ZERO, 10.0), 20.0, FaceData.StrokeAlign.INSIDE, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	assert_not_empty(outers, "an INSIDE stroke wider than the shape must still produce geometry")
	var total := 0.0
	for o in outers:
		total += _area(o)
	assert_true(is_equal_approx(total, 100.0), "expected the whole 10x10 face (~100), got %s" % [total])


func test_pinched_loop_does_not_crash() -> void:
	# A bow-tie quad (self-crossing) -- Clipper's response to genuinely degenerate input. The only
	# hard requirement is no crash and no NaN; ring counts from a self-intersecting input are not
	# pinned to one exact shape.
	var bowtie := PackedVector2Array([Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)])
	var res := FaceStroke.resolve(bowtie, 1.0, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var outers: Array = res["outers"]
	for o in outers:
		var poly: PackedVector2Array = o
		assert_gt(poly.size(), 2, "every returned ring must have at least 3 points")
		for p in poly:
			assert_false(is_nan(p.x) or is_nan(p.y), "no NaN coordinates")


func test_geometry_join_maps_to_geometry2d_constants() -> void:
	assert_eq(FaceStroke.geometry_join(FaceData.StrokeJoin.MITER), Geometry2D.JOIN_MITER)
	assert_eq(FaceStroke.geometry_join(FaceData.StrokeJoin.ROUND), Geometry2D.JOIN_ROUND)
	assert_eq(FaceStroke.geometry_join(FaceData.StrokeJoin.BEVEL), Geometry2D.JOIN_SQUARE)


func test_outward_reach() -> void:
	assert_eq(FaceStroke.outward_reach(4.0, FaceData.StrokeAlign.INSIDE), 0.0)
	assert_eq(FaceStroke.outward_reach(4.0, FaceData.StrokeAlign.CENTER), 2.0)
	assert_eq(FaceStroke.outward_reach(4.0, FaceData.StrokeAlign.OUTSIDE), 4.0)
	assert_eq(FaceStroke.outward_reach(0.0, FaceData.StrokeAlign.OUTSIDE), 0.0)


func test_geometry_end_maps_to_geometry2d_constants() -> void:
	assert_eq(FaceStroke.geometry_end(LineData.LineCap.BUTT), Geometry2D.END_BUTT)
	assert_eq(FaceStroke.geometry_end(LineData.LineCap.ROUND), Geometry2D.END_ROUND)
	assert_eq(FaceStroke.geometry_end(LineData.LineCap.SQUARE), Geometry2D.END_SQUARE)


func test_resolve_open_too_few_points_returns_empty() -> void:
	var res := FaceStroke.resolve_open(PackedVector2Array([Vector2(0, 0)]), 2.0, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	assert_empty(res["outers"])


func test_resolve_open_zero_width_returns_empty() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var res := FaceStroke.resolve_open(pts, 0.0, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	assert_empty(res["outers"])


func test_resolve_open_butt_cap_area_is_width_times_length() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var res := FaceStroke.resolve_open(pts, 2.0, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var outers: Array = res["outers"]
	var total := 0.0
	for o in outers:
		total += _area(o)
	assert_true(is_equal_approx(total, 20.0), "expected 2x10 band (~20), got %s" % [total])


func test_resolve_open_square_cap_extends_area_by_width_squared() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var res := FaceStroke.resolve_open(pts, 2.0, FaceData.StrokeJoin.MITER, LineData.LineCap.SQUARE)
	var outers: Array = res["outers"]
	var total := 0.0
	for o in outers:
		total += _area(o)
	# band (2x10=20) + a width x (width/2) extension at each end (2x1=2 each) = 24
	assert_true(is_equal_approx(total, 24.0), "expected 2x10 band plus two square caps (~24), got %s" % [total])


func test_resolve_open_round_cap_area_lands_between_butt_and_square() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var butt := FaceStroke.resolve_open(pts, 2.0, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var round_res := FaceStroke.resolve_open(pts, 2.0, FaceData.StrokeJoin.MITER, LineData.LineCap.ROUND)
	var square := FaceStroke.resolve_open(pts, 2.0, FaceData.StrokeJoin.MITER, LineData.LineCap.SQUARE)
	var butt_area := 0.0
	for o in (butt["outers"] as Array):
		butt_area += _area(o)
	var round_area := 0.0
	for o in (round_res["outers"] as Array):
		round_area += _area(o)
	var square_area := 0.0
	for o in (square["outers"] as Array):
		square_area += _area(o)
	assert_gt(round_area, butt_area)
	assert_gt(square_area, round_area)


func test_outward_reach_open_is_half_width_regardless_of_cap() -> void:
	assert_eq(FaceStroke.outward_reach_open(4.0), 2.0)
	assert_eq(FaceStroke.outward_reach_open(0.0), 0.0)


func test_difference_is_public_and_subtracts_every_piece() -> void:
	# Pins the promoted name (_difference -> difference) so a future rename can't silently break
	# ShapeSubtract, which relies on this exact accumulator.
	var base := _square(Vector2(0, 0), 10)
	var cut: Array[PackedVector2Array] = [_square(Vector2(0, 0), 4), _square(Vector2(6, 6), 4)]
	var pieces := FaceStroke.difference([base], cut)
	var total := 0.0
	for p in pieces:
		total += absf(_area(p))
	assert_true(absf(total - (100.0 - 16.0 - 16.0)) < 0.01)
