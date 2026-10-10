extends "res://tests/framework/test_case.gd"
## RegionBool: chained Clipper booleans over outer-ring-plus-holes regions, re-entered as keyholes
## between steps. See .claude/docs/LAYER_OUTLINES.md.


func _sq(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


func _reg(ring: PackedVector2Array) -> Dictionary:
	return RegionBool.make(ring)


# --- union ---------------------------------------------------------------------

func test_overlapping_squares_union_into_one_region() -> void:
	var u := RegionBool.union([_reg(_sq(0, 0, 2, 2)), _reg(_sq(1, 1, 3, 3))])
	assert_eq(u.size(), 1)
	assert_empty(u[0]["holes"])
	assert_lt(absf(RegionBool.net_area(u[0]) - 7.0), 0.001)


func test_disjoint_squares_stay_two_regions() -> void:
	var u := RegionBool.union([_reg(_sq(0, 0, 1, 1)), _reg(_sq(5, 5, 6, 6))])
	assert_eq(u.size(), 2)


func test_edge_sharing_squares_merge() -> void:
	var u := RegionBool.union([_reg(_sq(0, 0, 1, 1)), _reg(_sq(1, 0, 2, 1))])
	assert_eq(u.size(), 1)
	assert_lt(absf(RegionBool.net_area(u[0]) - 2.0), 0.001)


func test_four_bars_enclosing_a_gap_union_into_one_region_with_a_hole() -> void:
	var bars: Array[Dictionary] = [
		_reg(_sq(0, 0, 4, 1)), _reg(_sq(3, 0, 4, 4)), _reg(_sq(0, 3, 4, 4)), _reg(_sq(0, 0, 1, 4)),
	]
	var u := RegionBool.union(bars)
	assert_eq(u.size(), 1)
	assert_eq((u[0]["holes"] as Array).size(), 1)
	assert_lt(absf(RegionBool.net_area(u[0]) - 12.0), 0.001)


func test_a_late_input_bridging_two_earlier_regions_fuses_all_three() -> void:
	# The first two don't touch; the third overlaps both -- the fixpoint pass must catch the one it
	# skipped before the merge grew.
	var u := RegionBool.union([_reg(_sq(0, 0, 1, 1)), _reg(_sq(3, 0, 4, 1)), _reg(_sq(0.5, 0, 3.5, 1))])
	assert_eq(u.size(), 1)


func test_an_island_inside_a_hole_stays_its_own_region() -> void:
	var ring := RegionBool.make(_sq(0, 0, 10, 10), [_sq(2, 2, 8, 8)] as Array[PackedVector2Array])
	var u := RegionBool.union([ring, _reg(_sq(4, 4, 6, 6))])
	assert_eq(u.size(), 2)


# --- classify --------------------------------------------------------------------

## A ring wound the other way -- how Clipper marks a hole (clockwise, `is_polygon_clockwise`).
func _rev(ring: PackedVector2Array) -> PackedVector2Array:
	var r := ring.duplicate()
	r.reverse()
	return r


func test_classify_attaches_a_nested_hole_to_its_smallest_container() -> void:
	# Outer ring 0..10 with hole 1..9, island 3..7 with hole 4..6: the island's hole must NOT be
	# attached to the big outer ring (split_outers_and_holes' first-match rule would).
	var rings: Array[PackedVector2Array] = [
		_sq(0, 0, 10, 10), _rev(_sq(1, 1, 9, 9)), _sq(3, 3, 7, 7), _rev(_sq(4, 4, 6, 6))]
	var regs := RegionBool.classify(rings)
	assert_eq(regs.size(), 2)
	for r in regs:
		assert_eq((r["holes"] as Array).size(), 1)
	var small := regs[0] if RegionBool.bbox(regs[0]["outer"]).size.x < 5.0 else regs[1]
	assert_eq(RegionBool.bbox((small["holes"] as Array)[0]), Rect2(4, 4, 2, 2))


## The configuration behind a 2026-09-23 regression: hole-ness used to come from nesting depth, judged
## by one probe point 1e-6 of an edge inside the ring's longest edge. With an island sitting on that
## edge the verdict hinges on a ray-parity call a hair from the island's boundary -- right on this
## exact input, wrong on maga3's line-art outline, where RegionBool.grow filled a 55-cell^2 hole back
## in. Orientation decides hole-ness now, and the island (smaller than the hole) can never own it, so
## this holds whatever the probe would have said.
func test_classify_keeps_a_hole_whose_longest_edge_carries_an_island() -> void:
	var outer := _sq(0, 0, 20, 10)
	# A trapezoid, so its bottom edge is STRICTLY the longest -- the old probe's pick.
	var hole := _rev(PackedVector2Array([Vector2(2, 2), Vector2(18, 2), Vector2(17, 4), Vector2(3, 4)]))
	var island := PackedVector2Array([Vector2(2, 2), Vector2(18, 2), Vector2(10, 3)])  # on that edge
	var regs := RegionBool.classify([outer, hole, island] as Array[PackedVector2Array])
	assert_eq(regs.size(), 2)
	var big := regs[0] if RegionBool.net_area(regs[0]) > RegionBool.net_area(regs[1]) else regs[1]
	assert_eq((big["holes"] as Array).size(), 1)
	assert_lt(absf(RegionBool.net_area(big) - (200.0 - 30.0)), 0.001)  # the trapezoid is 30 cells^2


## The orientation rule on real Clipper output: a square minus an inner square is one region with
## one hole, whatever order Clipper lists the two rings in.
func test_classify_reads_holes_from_clipper_output() -> void:
	var regs := RegionBool.classify(Geometry2D.clip_polygons(_sq(0, 0, 10, 10), _sq(3, 3, 7, 7)))
	assert_eq(regs.size(), 1)
	assert_eq((regs[0]["holes"] as Array).size(), 1)
	assert_lt(absf(RegionBool.net_area(regs[0]) - 84.0), 0.001)


func test_split_touching_turns_a_slit_ring_into_outer_plus_hole() -> void:
	# The exact shape Clipper returned for a donut band: [A, B, <hole from B>, B, A, <outer from A>].
	var a := Vector2(10.0625, 0.0)
	var b := Vector2(10.0, 0.061)
	var ring := PackedVector2Array([a, b, Vector2(10, 0), Vector2(0, 0), Vector2(0, 10), Vector2(10, 10), b,
		a, Vector2(10.0625, 10.0), Vector2(0, 10.0625), Vector2(-0.0625, 0), Vector2(0, -0.0625)])
	var pieces := RegionBool.split_touching(ring)
	assert_eq(pieces.size(), 2)
	var regs := RegionBool.classify([ring] as Array[PackedVector2Array])
	assert_eq(regs.size(), 1)
	assert_eq((regs[0]["holes"] as Array).size(), 1)


## Real bug (2026-09-19): an annulus region (a subject with its own hole, keyholed for the cut) cut
## by a single external shape can fragment into a big remainder plus tiny slivers that share a
## whole EDGE with it (not just a vertex) -- the routine shape of Clipper output split at a keyhole
## bridge. `_ring_depth_and_container`'s old probe (`rings[i][0]`, a raw vertex) landed exactly on
## that shared edge and read as "inside" the sliver, inverting the 24.5-area remainder into a
## "hole" of a 1.9-area triangle -- net area went from ~26.5 down to 0.05. Geometry captured
## verbatim from the failing case (Subtract Z on a real asset: a diamond target with a diamond
## hole, cut by one overlapping shape).
func test_classify_does_not_invert_a_big_remainder_into_a_tiny_slivers_hole() -> void:
	var target := PackedVector2Array([Vector2(-0.366192, -4.9826), Vector2(4.9826, -0.366192),
		Vector2(0.366192, 4.9826), Vector2(-4.9826, 0.366192)])
	var hole := PackedVector2Array([Vector2(-0.2, -2.5), Vector2(2.5, -0.2), Vector2(0.2, 2.5), Vector2(-2.5, 0.2)])
	var cutter := PackedVector2Array([Vector2(-0.626728, -2.745238), Vector2(3.773919, -3.941174),
		Vector2(4.969855, 0.459473), Vector2(0.569208, 1.655409)])
	var before := RegionBool.make(target, [hole] as Array[PackedVector2Array])
	var result := RegionBool.difference([before], [RegionBool.make(cutter)])
	var total := 0.0
	for r in result:
		total += RegionBool.net_area(r)
	assert_gt(total, 26.0)  # the true remainder (~26.53), not the ~0.05 a misclassified hole gives


## Real bug (2026-09-19), same root cause hit a second way: chaining 3+ cuts against an annulus, in
## the specific front-to-back order Subtract Z accumulates them, can produce an intermediate result
## where TWO sibling pieces share a whole edge from an EARLIER cut's own keyhole bridge -- not the
## final cut. Order matters because each cut's classify() only sees that step's own output; a
## different cut order fragments differently and can dodge or hit the shared-edge case at a
## different step. Geometry + exact cut order captured verbatim from the failing case.
func test_classify_survives_a_chained_cut_that_shares_an_edge_mid_chain() -> void:
	var target := PackedVector2Array([Vector2(-2.56517, 3.640498), Vector2(-4.435349, -0.401253),
		Vector2(-1.870179, -4.041751), Vector2(2.56517, -3.640498), Vector2(4.435349, 0.401253),
		Vector2(1.870179, 4.041751)])
	var hole := PackedVector2Array([Vector2(-1.3, 1.8), Vector2(-2.2, -0.2), Vector2(-0.9, -2.0),
		Vector2(1.3, -1.8), Vector2(2.2, 0.2), Vector2(0.9, 2.0)])
	var cutter0 := PackedVector2Array([Vector2(-1.140555, 4.160573), Vector2(-4.764082, 4.239619),
		Vector2(-5.958991, 0.817867), Vector2(-3.073957, -1.375939), Vector2(-0.096, 0.689968)])
	var cutter1 := PackedVector2Array([Vector2(1.399571, -0.41942), Vector2(-1.201827, -2.041545),
		Vector2(-0.462971, -5.016886), Vector2(2.595066, -5.233623), Vector2(3.74618, -2.392233)])
	var cutter2 := PackedVector2Array([Vector2(-1.323751, -2.132963), Vector2(-3.94295, -3.760262),
		Vector2(-1.224069, -5.214906)])
	var before := RegionBool.make(target, [hole] as Array[PackedVector2Array])
	# Front-to-back accumulation order, exactly as ShapeSubtract.plan_z builds each job's `cuts`.
	var cuts: Array[Dictionary] = [RegionBool.make(cutter2), RegionBool.make(cutter1), RegionBool.make(cutter0)]
	var result := RegionBool.difference([before], cuts)
	var total := 0.0
	for r in result:
		total += RegionBool.net_area(r)
	assert_gt(total, 17.0)  # the true remainder (~18.49), not the ~0.0 a lost region gives


func test_a_donut_band_comes_back_as_two_regions_each_with_one_hole() -> void:
	var donut := RegionBool.make(_sq(0, 0, 10, 10), [_sq(2.5, 2.5, 7.5, 7.5)] as Array[PackedVector2Array])
	var grown := RegionBool.grow(donut, 0.0625)
	var band := RegionBool.difference(RegionBool.union(grown), [donut])
	assert_eq(band.size(), 2)
	for r in band:
		assert_eq((r["holes"] as Array).size(), 1)


# --- difference ------------------------------------------------------------------

func test_an_enclosed_cut_becomes_a_hole() -> void:
	var d := RegionBool.difference([_reg(_sq(0, 0, 4, 4))], [_reg(_sq(1, 1, 3, 3))])
	assert_eq(d.size(), 1)
	assert_eq((d[0]["holes"] as Array).size(), 1)
	assert_lt(absf(RegionBool.net_area(d[0]) - 12.0), 0.001)


func test_a_second_cut_after_a_hole_keeps_the_hole() -> void:
	# The bug FaceOutline.difference-style ring-by-ring iteration has: after the first cut makes a
	# hole, the next cut must not treat that hole ring as a standalone solid polygon.
	var d := RegionBool.difference([_reg(_sq(0, 0, 10, 10))],
		[_reg(_sq(1, 1, 3, 3)), _reg(_sq(6, 6, 8, 8))])
	assert_eq(d.size(), 1)
	assert_eq((d[0]["holes"] as Array).size(), 2)
	assert_lt(absf(RegionBool.net_area(d[0]) - 92.0), 0.001)


func test_a_cut_through_the_middle_splits_a_region() -> void:
	var d := RegionBool.difference([_reg(_sq(0, 0, 5, 1))], [_reg(_sq(2, -1, 3, 2))])
	assert_eq(d.size(), 2)


# --- grow ------------------------------------------------------------------------

func test_grow_enlarges_the_bbox_by_delta() -> void:
	var g := RegionBool.grow(_reg(_sq(0, 0, 2, 2)), 0.25)
	assert_eq(g.size(), 1)
	var box := RegionBool.bbox(g[0]["outer"])
	assert_lt(absf(box.position.x + 0.25), 0.001)
	assert_lt(absf(box.end.x - 2.25), 0.001)


func test_grow_shrinks_a_hole() -> void:
	var ring := RegionBool.make(_sq(0, 0, 10, 10), [_sq(2, 2, 8, 8)] as Array[PackedVector2Array])
	var g := RegionBool.grow(ring, 1.0)
	assert_eq(g.size(), 1)
	var holes: Array = g[0]["holes"]
	assert_eq(holes.size(), 1)
	var hb := RegionBool.bbox(holes[0])
	assert_lt(absf(hb.position.x - 3.0), 0.01)
	assert_lt(absf(hb.end.x - 7.0), 0.01)


func test_grow_closes_a_hole_narrower_than_twice_delta() -> void:
	var ring := RegionBool.make(_sq(0, 0, 10, 10), [_sq(4, 4, 5, 5)] as Array[PackedVector2Array])
	var g := RegionBool.grow(ring, 1.0)
	assert_eq(g.size(), 1)
	assert_empty(g[0]["holes"])


func test_grow_is_winding_independent() -> void:
	var cw := _sq(0, 0, 2, 2)
	var ccw := cw.duplicate()
	ccw.reverse()
	var a := RegionBool.bbox(RegionBool.grow(_reg(cw), 0.5)[0]["outer"])
	var b := RegionBool.bbox(RegionBool.grow(_reg(ccw), 0.5)[0]["outer"])
	assert_lt(a.position.distance_to(b.position), 0.001)
	assert_lt(a.size.distance_to(b.size), 0.001)
	assert_lt(absf(a.size.x - 3.0), 0.001)


## A cut carrying its keyhole precomputed (`with_key`, Subtract Z's front shapes) gives exactly the
## result a plain one does -- it only skips re-bridging it for every subject.
func test_a_precomputed_keyhole_cut_matches_the_plain_one() -> void:
	var holes: Array[PackedVector2Array] = [_sq(3, 3, 4, 4), _sq(6, 3, 7, 4)]
	var cut := RegionBool.make(_sq(2, 2, 8, 5), holes)
	var subjects: Array[Dictionary] = [_reg(_sq(0, 0, 10, 10))]
	var plain := RegionBool.difference(subjects, [cut])
	var keyed := RegionBool.difference(subjects, [RegionBool.with_key(cut)])
	assert_eq(keyed.size(), plain.size())
	for i in plain.size():
		assert_eq(keyed[i]["outer"], plain[i]["outer"])
		assert_eq((keyed[i]["holes"] as Array).size(), (plain[i]["holes"] as Array).size())


# --- narrower_than -------------------------------------------------------------

func test_narrower_than_is_true_for_a_ring_that_holds_no_disk_of_that_width() -> void:
	assert_true(RegionBool.narrower_than(_sq(0, 0, 0.3, 10), 0.4), "a long thin slit")
	assert_false(RegionBool.narrower_than(_sq(0, 0, 0.5, 0.5), 0.4))


func test_narrower_than_ignores_winding() -> void:
	var ring := _sq(0, 0, 0.3, 10)
	ring.reverse()
	assert_true(RegionBool.narrower_than(ring, 0.4))
	var wide := _sq(0, 0, 2, 2)
	wide.reverse()
	assert_false(RegionBool.narrower_than(wide, 0.4))


## Collinear points have no winding, and Clipper GROWS such a ring for a negative offset -- a flat ring
## must still count as narrower than anything.
func test_narrower_than_is_true_for_a_zero_area_ring() -> void:
	var flat := PackedVector2Array([Vector2(20, 50), Vector2(50, 50), Vector2(80, 50)])
	assert_true(RegionBool.narrower_than(flat, 0.05))


## An annulus narrower than `w` is narrow though its outer alone is not -- a hole's rim left showing
## round a cover a hair smaller than it.
func test_region_narrower_than_sees_a_thin_annulus() -> void:
	var thin := RegionBool.make(_sq(0, 0, 10, 10), [_sq(0.1, 0.1, 9.9, 9.9)] as Array[PackedVector2Array])
	assert_true(RegionBool.region_narrower_than(thin, 0.4))
	var thick := RegionBool.make(_sq(0, 0, 10, 10), [_sq(2, 2, 8, 8)] as Array[PackedVector2Array])
	assert_false(RegionBool.region_narrower_than(thick, 0.4))
	assert_false(RegionBool.region_narrower_than(RegionBool.make(_sq(0, 0, 1, 1)), 0.4))


# --- offset_polygon / offset_polyline detail ---------------------------------------------------

func test_offset_polygon_at_detail_one_is_the_plain_call() -> void:
	var ring := _sq(0, 0, 4, 4)
	for join: int in [Geometry2D.JOIN_ROUND, Geometry2D.JOIN_MITER, Geometry2D.JOIN_SQUARE]:
		assert_eq(RegionBool.offset_polygon(ring, 0.25, join), Geometry2D.offset_polygon(ring, 0.25, join))


func test_offset_polyline_only_refines_a_round_join_or_cap() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])
	for combo: Array in [[Geometry2D.JOIN_MITER, Geometry2D.END_BUTT], [Geometry2D.JOIN_SQUARE, Geometry2D.END_SQUARE]]:
		assert_eq(RegionBool.offset_polyline(pts, 0.125, combo[0], combo[1], 40.0),
			Geometry2D.offset_polyline(pts, 0.125, combo[0], combo[1]), "no arcs, no refinement")
	var plain := Geometry2D.offset_polyline(pts, 0.125, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT)
	var fine := RegionBool.offset_polyline(pts, 0.125, Geometry2D.JOIN_ROUND, Geometry2D.END_BUTT, 40.0)
	assert_gt(fine[0].size(), plain[0].size())
	var cap_plain := Geometry2D.offset_polyline(pts, 0.125, Geometry2D.JOIN_MITER, Geometry2D.END_ROUND)
	var cap_fine := RegionBool.offset_polyline(pts, 0.125, Geometry2D.JOIN_MITER, Geometry2D.END_ROUND, 40.0)
	assert_gt(cap_fine[0].size(), cap_plain[0].size())


func test_arc_detail_is_one_over_the_tolerance_within_bounds() -> void:
	assert_eq(RegionBool.arc_detail(0.05), 20.0)
	assert_eq(RegionBool.arc_detail(10.0), 1.0, "never below the plain call")
	assert_eq(RegionBool.arc_detail(0.0), RegionBool.MAX_ARC_DETAIL)
