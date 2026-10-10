extends "res://tests/framework/test_case.gd"
## Tests for FaceOutline -- the shared Clipper-backed resolver behind both CanvasView's outline draw
## and AtlasBoundarySampler's outline bake. See .claude/docs/SHAPE_OUTLINES.md.
##
## `_square` is wound so TopologyOps.signed_area reports it POSITIVE -- this repo's canonical grid
## winding, per signed_area's own doc comment ("screen Y-down: clockwise loops are positive").

const Fx := preload("res://tests/framework/holes_fixture.gd")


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
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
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
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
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
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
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
## in FaceOutline.resolve.
func test_outside_grows_area() -> void:
	var input_area := _area(_square(Vector2.ZERO, 10.0))
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	var outers: Array = res["outers"]
	assert_not_empty(outers)
	assert_gt(_area(outers[0]), input_area)


func test_winding_reversed_input_produces_same_result() -> void:
	var fwd := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 2.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var rev := FaceOutline.resolve(_square_reversed(Vector2.ZERO, 10.0), 2.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var fwd_outers: Array = fwd["outers"]
	var rev_outers: Array = rev["outers"]
	assert_size(rev_outers, fwd_outers.size())
	assert_true(_bbox(fwd_outers[0]).is_equal_approx(_bbox(rev_outers[0])),
		"a reversed-winding input must resolve to the same band")


func test_width_zero_is_empty() -> void:
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 0.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_empty(res["outers"])
	assert_empty(res["holes"])


func test_width_negative_is_empty() -> void:
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), -1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_empty(res["outers"])


func test_degenerate_two_point_ring_is_empty() -> void:
	var res := FaceOutline.resolve(PackedVector2Array([Vector2.ZERO, Vector2(10, 0)]), 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_empty(res["outers"])


## A 3-point ring passes the ring.size() < 3 guard, but is collinear (zero area) -- not a shape
## that TopologyOps would ever actually produce (a real face is validated to have positive area),
## but Geometry2D's honest answer for it is a real thin band around the line, not nothing. Assert
## the lenient contract (no crash, valid geometry), not emptiness.
func test_degenerate_collinear_ring_produces_a_band() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(10, 0)])
	var res := FaceOutline.resolve(ring, 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var outers: Array = res["outers"]
	assert_not_empty(outers)
	for o in outers:
		var poly: PackedVector2Array = o
		assert_gt(poly.size(), 2)


## Figma behaviour: an INSIDE outline wider than the shape's own half-thickness fills the WHOLE
## face rather than vanishing -- offset_polygon(-width) returns no inner ring to subtract, so the
## difference accumulator is left as the untouched input ring.
func test_inside_wider_than_shape_fills_whole_face() -> void:
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 20.0, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	var outers: Array = res["outers"]
	assert_not_empty(outers, "an INSIDE outline wider than the shape must still produce geometry")
	var total := 0.0
	for o in outers:
		total += _area(o)
	assert_true(is_equal_approx(total, 100.0), "expected the whole 10x10 face (~100), got %s" % [total])


func test_pinched_loop_does_not_crash() -> void:
	# A bow-tie quad (self-crossing) -- Clipper's response to genuinely degenerate input. The only
	# hard requirement is no crash and no NaN; ring counts from a self-intersecting input are not
	# pinned to one exact shape.
	var bowtie := PackedVector2Array([Vector2(0, 0), Vector2(10, 10), Vector2(10, 0), Vector2(0, 10)])
	var res := FaceOutline.resolve(bowtie, 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var outers: Array = res["outers"]
	for o in outers:
		var poly: PackedVector2Array = o
		assert_gt(poly.size(), 2, "every returned ring must have at least 3 points")
		for p in poly:
			assert_false(is_nan(p.x) or is_nan(p.y), "no NaN coordinates")


func test_geometry_join_maps_to_geometry2d_constants() -> void:
	assert_eq(FaceOutline.geometry_join(FaceData.OutlineJoin.MITER), Geometry2D.JOIN_MITER)
	assert_eq(FaceOutline.geometry_join(FaceData.OutlineJoin.ROUND), Geometry2D.JOIN_ROUND)
	assert_eq(FaceOutline.geometry_join(FaceData.OutlineJoin.BEVEL), Geometry2D.JOIN_SQUARE)


func test_outward_reach() -> void:
	assert_eq(FaceOutline.outward_reach(4.0, FaceData.OutlineAlign.INSIDE), 0.0)
	assert_eq(FaceOutline.outward_reach(4.0, FaceData.OutlineAlign.CENTER), 2.0)
	assert_eq(FaceOutline.outward_reach(4.0, FaceData.OutlineAlign.OUTSIDE), 4.0)
	assert_eq(FaceOutline.outward_reach(0.0, FaceData.OutlineAlign.OUTSIDE), 0.0)


func test_geometry_end_maps_to_geometry2d_constants() -> void:
	assert_eq(FaceOutline.geometry_end(LineData.LineCap.BUTT), Geometry2D.END_BUTT)
	assert_eq(FaceOutline.geometry_end(LineData.LineCap.ROUND), Geometry2D.END_ROUND)
	assert_eq(FaceOutline.geometry_end(LineData.LineCap.SQUARE), Geometry2D.END_SQUARE)


func test_resolve_open_too_few_points_returns_empty() -> void:
	var res := FaceOutline.resolve_open(PackedVector2Array([Vector2(0, 0)]), 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	assert_empty(res["outers"])


func test_resolve_open_zero_width_returns_empty() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var res := FaceOutline.resolve_open(pts, 0.0, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	assert_empty(res["outers"])


func test_resolve_open_butt_cap_area_is_width_times_length() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var res := FaceOutline.resolve_open(pts, 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	var outers: Array = res["outers"]
	var total := 0.0
	for o in outers:
		total += _area(o)
	assert_true(is_equal_approx(total, 20.0), "expected 2x10 band (~20), got %s" % [total])


func test_resolve_open_square_cap_extends_area_by_width_squared() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var res := FaceOutline.resolve_open(pts, 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.SQUARE)
	var outers: Array = res["outers"]
	var total := 0.0
	for o in outers:
		total += _area(o)
	# band (2x10=20) + a width x (width/2) extension at each end (2x1=2 each) = 24
	assert_true(is_equal_approx(total, 24.0), "expected 2x10 band plus two square caps (~24), got %s" % [total])


func test_resolve_open_round_cap_area_lands_between_butt_and_square() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var butt := FaceOutline.resolve_open(pts, 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	var round_res := FaceOutline.resolve_open(pts, 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.ROUND)
	var square := FaceOutline.resolve_open(pts, 2.0, FaceData.OutlineJoin.MITER, LineData.LineCap.SQUARE)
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
	assert_eq(FaceOutline.outward_reach_open(4.0), 2.0)
	assert_eq(FaceOutline.outward_reach_open(0.0), 0.0)


func _extent(poly_list: Array, axis_min: float, axis_max: float) -> float:
	var far := 0.0
	for poly: PackedVector2Array in poly_list:
		for p in poly:
			far = maxf(far, maxf(axis_min - p.x, p.x - axis_max))
	return far


## `corner_tips` bounds what Clipper really draws: a sharp MITER corner's spike (squared off at
## MITER_LIMIT) and a SQUARE cap's corners -- the two things a uniform pad misses.
func test_corner_tips_reach_as_far_as_the_real_band() -> void:
	# A ~70 degree tip: inside the miter limit, so Clipper really mitres it (a sharper one is squared
	# off at the plain offset).
	var needle := PackedVector2Array([Vector2(0, -7), Vector2(10, 0), Vector2(0, 7)])
	var tips := FaceOutline.corner_tips(needle, 2.0, true, FaceData.OutlineJoin.MITER)
	var tip_far := 0.0
	for p in tips:
		tip_far = maxf(tip_far, p.x - 10.0)
	var band_far := _extent(Geometry2D.offset_polygon(needle, 2.0, Geometry2D.JOIN_MITER), 0.0, 10.0)
	assert_gt(band_far, 2.0, "precondition: the spike passes a uniform 2-cell pad")
	assert_true(tip_far >= band_far - 1e-3, "tips %f must cover the spike %f" % [tip_far, band_far])
	assert_true(tip_far <= 2.0 * FaceOutline.MITER_LIMIT + 1e-3)
	var chain := PackedVector2Array([Vector2(0, 0), Vector2(10, 10)])
	var cap_tips := FaceOutline.corner_tips(chain, 1.0, false, FaceData.OutlineJoin.ROUND, LineData.LineCap.SQUARE)
	var cap_far := 0.0
	for p in cap_tips:
		cap_far = maxf(cap_far, maxf(-p.x, p.x - 10.0))
	var cap_band := _extent(Geometry2D.offset_polyline(chain, 1.0, Geometry2D.JOIN_ROUND, Geometry2D.END_SQUARE), 0.0, 10.0)
	assert_true(cap_far >= cap_band - 1e-3, "cap tips %f must cover %f" % [cap_far, cap_band])
	# A right-angle corner reaches no further along an axis than the plain offset.
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	for p in FaceOutline.corner_tips(square, 1.0, true, FaceData.OutlineJoin.MITER):
		assert_true(p.x >= -1.0 - 1e-4 and p.x <= 5.0 + 1e-4 and p.y >= -1.0 - 1e-4 and p.y <= 5.0 + 1e-4, "%s" % p)
	assert_empty(FaceOutline.corner_tips(square, 1.0, true, FaceData.OutlineJoin.ROUND))


func test_difference_is_public_and_subtracts_every_piece() -> void:
	# Pins the promoted name (_difference -> difference) so a future rename can't silently break
	# ShapeSubtract, which relies on this exact accumulator.
	var base := _square(Vector2(0, 0), 10)
	var cut: Array[PackedVector2Array] = [_square(Vector2(0, 0), 4), _square(Vector2(6, 6), 4)]
	var pieces := FaceOutline.difference([base], cut)
	var total := 0.0
	for p in pieces:
		total += absf(_area(p))
	assert_true(absf(total - (100.0 - 16.0 - 16.0)) < 0.01)


# --- resolve_many: one compound's pieces outlined as ONE shape --------------------------------

## Net area of a resolve()/resolve_many() result -- every band minus its own holes.
func _band_area(res: Dictionary) -> float:
	var a := 0.0
	var outers: Array = res["outers"]
	var holes: Array = res["holes"]
	for i in outers.size():
		a += _area(outers[i])
		for h: PackedVector2Array in (holes[i] as Array):
			a -= _area(h)
	return a


## Whether `p` lies in some band of `res` (inside its outer, outside all of its holes).
func _band_covers(res: Dictionary, p: Vector2) -> bool:
	var outers: Array = res["outers"]
	var holes: Array = res["holes"]
	for i in outers.size():
		if not Geometry2D.is_point_in_polygon(p, outers[i]):
			continue
		var in_hole := false
		for h: PackedVector2Array in (holes[i] as Array):
			if Geometry2D.is_point_in_polygon(p, h):
				in_hole = true
		if not in_hole:
			return true
	return false


## The two halves of a 10x10 square split down x = 5.
func _halves() -> Array[PackedVector2Array]:
	var left := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 10), Vector2(0, 10)])
	var right := PackedVector2Array([Vector2(5, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10)])
	return [left, right]


func test_resolve_many_of_one_ring_is_resolve() -> void:
	var sq := _square(Vector2.ZERO, 10.0)
	var one: Array[PackedVector2Array] = [sq]
	for align in [FaceData.OutlineAlign.INSIDE, FaceData.OutlineAlign.CENTER, FaceData.OutlineAlign.OUTSIDE]:
		var a := FaceOutline.resolve(sq, 1.0, align, FaceData.OutlineJoin.MITER)
		var b := FaceOutline.resolve_many(one, 1.0, align, FaceData.OutlineJoin.MITER)
		assert_eq(b["outers"], a["outers"])


func test_resolve_many_outlines_the_union_not_the_cut() -> void:
	var whole := _square(Vector2.ZERO, 10.0)
	for align in [FaceData.OutlineAlign.INSIDE, FaceData.OutlineAlign.CENTER, FaceData.OutlineAlign.OUTSIDE]:
		var res := FaceOutline.resolve_many(_halves(), 1.0, align, FaceData.OutlineJoin.MITER)
		var ref := FaceOutline.resolve(whole, 1.0, align, FaceData.OutlineJoin.MITER)
		assert_lt(absf(_band_area(res) - _band_area(ref)), 0.05, "align %d band matches the whole square's" % align)
		assert_false(_band_covers(res, Vector2(5.0, 5.0)), "align %d never outlines the cut" % align)
	# CENTER straddles the rim: in on both sides of the outer edge, off the cut.
	var center := FaceOutline.resolve_many(_halves(), 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_true(_band_covers(center, Vector2(0.25, 5.0)))
	assert_true(_band_covers(center, Vector2(-0.25, 5.0)))


## An OLD compound donut (two pieces cut along x = 5 around the hole): the band runs round the outer AND the
## hole rim, not the cuts.
func test_resolve_many_outlines_a_split_donuts_hole_rim() -> void:
	var left := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 3), Vector2(3, 3), Vector2(3, 7),
		Vector2(5, 7), Vector2(5, 10), Vector2(0, 10)])
	var right := PackedVector2Array([Vector2(5, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10),
		Vector2(5, 7), Vector2(7, 7), Vector2(7, 3), Vector2(5, 3)])
	var pieces: Array[PackedVector2Array] = [left, right]
	var res := FaceOutline.resolve_many(pieces, 0.5, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_true(_band_covers(res, Vector2(0.1, 5.0)), "outer rim")
	assert_true(_band_covers(res, Vector2(3.1, 5.0)), "hole rim")
	assert_false(_band_covers(res, Vector2(5.0, 1.5)), "the cut between the outer and the hole")
	assert_false(_band_covers(res, Vector2(5.0, 5.0)), "the hole itself")
	# Outer ring perimeter 40 + hole 16, each band 0.5 wide.
	assert_lt(absf(_band_area(res) - 0.5 * (40.0 + 16.0)), 0.1)


## Pieces whose shared edge only matches to float noise still fuse (FUSE_EPS).
func test_resolve_many_fuses_a_hairline_gap() -> void:
	var rings: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 10), Vector2(0, 10)]),
		PackedVector2Array([Vector2(5.0002, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5.0002, 10)]),
	]
	var res := FaceOutline.resolve_many(rings, 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_false(_band_covers(res, Vector2(5.0, 5.0)))


func test_resolve_many_keeps_disjoint_pieces_apart() -> void:
	var rings: Array[PackedVector2Array] = [_square(Vector2.ZERO, 4.0), _square(Vector2(10, 0), 4.0)]
	var res := FaceOutline.resolve_many(rings, 1.0, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	assert_eq((res["outers"] as Array).size(), 2)
	assert_lt(absf(_band_area(res) - 2.0 * (16.0 - 4.0)), 0.05)


# --- true round corners (the Outline merge, 2026-10-06) -----------------------------------------------
# Clipper flattens a join's arc to a fixed ~0.25-unit tolerance, so an outline a fraction of a cell wide used to
# round a sharp corner off as a one-segment chamfer. `FaceOutline._detail` asks the Layer Outline's own rule of it.

func _outer_contains(res: Dictionary, p: Vector2) -> bool:
	for outer: PackedVector2Array in (res["outers"] as Array):
		if Geometry2D.is_point_in_polygon(p, outer):
			return true
	return false


## A 0.25-cell OUTSIDE band round-joined around a sharp corner is a real arc: (-0.15, -0.15) is 0.21 from the
## corner (inside the 0.25 arc) yet outside the chamfer Clipper's coarse round join cut (x + y = -0.25).
func test_a_thin_round_outside_corner_is_a_true_arc() -> void:
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 0.25, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	assert_true(_outer_contains(res, Vector2(-0.15, -0.15)))
	assert_false(_outer_contains(res, Vector2(-0.19, -0.19)), "and no further than the arc itself (0.177 on the diagonal)")


func test_a_thin_round_center_corner_is_a_true_arc() -> void:
	var res := FaceOutline.resolve(_square(Vector2.ZERO, 10.0), 0.25, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.ROUND)
	assert_true(_outer_contains(res, Vector2(-0.08, -0.08)), "0.113 from the corner, inside the 0.125 arc")
	assert_false(_outer_contains(res, Vector2(-0.1, -0.1)), "0.141 from the corner, outside it")


func test_a_thin_round_outline_of_a_union_has_true_arcs_too() -> void:
	var rings: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 10), Vector2(0, 10)]),
		PackedVector2Array([Vector2(5, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10)]),
	]
	var res := FaceOutline.resolve_many(rings, 0.25, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	assert_true(_outer_contains(res, Vector2(-0.15, -0.15)))


## A Line's round cap and round join are refined the same way: more arc vertices than the plain Clipper call.
func test_a_thin_round_line_has_a_finer_cap_than_the_plain_call() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(4, 0)])
	var res := FaceOutline.resolve_open(pts, 0.25, FaceData.OutlineJoin.ROUND, LineData.LineCap.ROUND)
	var plain := Geometry2D.offset_polyline(pts, 0.125, Geometry2D.JOIN_ROUND, Geometry2D.END_ROUND)
	assert_gt((res["outers"] as Array)[0].size(), plain[0].size())
	assert_true(_outer_contains(res, Vector2(-0.09, 0.0)), "the cap reaches half the width past the end")


## MITER and BEVEL never read the detail: the result is exactly the plain Geometry2D call's.
func test_miter_and_bevel_outlines_are_the_plain_clipper_result() -> void:
	for join: int in [FaceData.OutlineJoin.MITER, FaceData.OutlineJoin.BEVEL]:
		var ring := _square(Vector2.ZERO, 10.0)
		var jt := FaceOutline.geometry_join(join)
		var outside := FaceOutline.resolve(ring, 0.25, FaceData.OutlineAlign.OUTSIDE, join)
		var expect_outside := SvgFlatten.split_outers_and_holes(
			FaceOutline.difference(Geometry2D.offset_polygon(ring, 0.25, jt), [ring]))
		assert_eq(outside, expect_outside, "OUTSIDE join %d" % join)
		var center := FaceOutline.resolve(ring, 0.25, FaceData.OutlineAlign.CENTER, join)
		var expect_center := SvgFlatten.split_outers_and_holes(
			Geometry2D.offset_polyline(ring, 0.125, jt, Geometry2D.END_JOINED))
		assert_eq(center, expect_center, "CENTER join %d" % join)


## The outline's arc refinement IS the Layer Outline's at its default Smoothness -- one rule, two features.
func test_the_outline_detail_is_the_layer_outlines_default() -> void:
	for w: float in [0.005, 0.01, 0.05, 0.2, 0.5, 2.0, 10.0]:
		var expected := RegionBool.arc_detail(LayerOutline.fit_tol(w, OutlineRecipe.DEFAULT_SMOOTHNESS))
		assert_eq(FaceOutline._detail(w), expected, "width %s" % w)
	assert_eq(FaceOutline._detail(0.00001), RegionBool.MAX_ARC_DETAIL, "capped")
	assert_eq(FaceOutline._detail(10.0), 20.0, "a wide outline needs little refining")


# --- resolve_regions (a region with hole rings, HOLES.md) --------------------------------------------

func test_a_holed_region_band_rims_the_outer_and_the_hole() -> void:
	var region := RegionBool.make(_square(Vector2(0, 0), 10.0), [_square(Vector2(3, 3), 4.0)] as Array[PackedVector2Array])
	var res := FaceOutline.resolve_regions([region], 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	# The outer rim (11^2 - 9^2 = 40) plus the hole's rim (5^2 - 3^2 = 16).
	assert_lt(absf(_band_area(res) - 56.0), 0.1)


func test_a_holed_region_inside_band_is_winding_agnostic() -> void:
	var region := RegionBool.make(_square(Vector2(0, 0), 10.0), [_square_reversed(Vector2(3, 3), 4.0)] as Array[PackedVector2Array])
	var res := FaceOutline.resolve_regions([region], 1.0, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	# INSIDE: the region (100 - 16) minus its shrink by 1 (8^2 - 6^2 = 28) = 56.
	assert_lt(absf(_band_area(res) - 56.0), 0.1)


func test_a_hole_free_region_is_resolve_byte_for_byte() -> void:
	var ring := _square(Vector2(0, 0), 6.0)
	var one := FaceOutline.resolve(ring, 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var many := FaceOutline.resolve_regions([RegionBool.make(ring)], 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	assert_eq(one["outers"], many["outers"])


func test_covered_is_the_fill_plus_the_band_of_a_holed_region() -> void:
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(8, 0), Vector2(8, 8), Vector2(0, 8)])
	var hole := PackedVector2Array([Vector2(3, 3), Vector2(3, 5), Vector2(5, 5), Vector2(5, 3)])
	var region := RegionBool.make(outer, [hole] as Array[PackedVector2Array])
	var net := 0.0
	for c in FaceOutline.covered(region, 0.5, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER):
		net += RegionBool.net_area(c)
	assert_lt(absf(net - 80.0), 0.01)
	var half := 0.0
	for c in FaceOutline.covered(region, 1.0, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER):
		half += RegionBool.net_area(c)
	assert_lt(absf(half - 80.0), 0.01)  # reach 0.5 either way, like the 0.5 OUTSIDE
	var inside := FaceOutline.covered(region, 0.5, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	assert_eq(inside.size(), 1)
	assert_lt(absf(RegionBool.net_area(inside[0]) - 60.0), 0.01)
