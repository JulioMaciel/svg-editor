extends "res://tests/framework/test_case.gd"
## RegionBool: chained Clipper booleans over outer-ring-plus-holes regions, re-entered as keyholes
## between steps. See .claude/docs/LAYER_BORDERS.md.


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

func test_classify_attaches_a_nested_hole_to_its_smallest_container() -> void:
	# Outer ring 0..10 with hole 1..9, island 3..7 with hole 4..6: the island's hole must NOT be
	# attached to the big outer ring (split_outers_and_holes' first-match rule would).
	var rings: Array[PackedVector2Array] = [
		_sq(0, 0, 10, 10), _sq(1, 1, 9, 9), _sq(3, 3, 7, 7), _sq(4, 4, 6, 6)]
	var regs := RegionBool.classify(rings)
	assert_eq(regs.size(), 2)
	for r in regs:
		assert_eq((r["holes"] as Array).size(), 1)
	var small := regs[0] if RegionBool.bbox(regs[0]["outer"]).size.x < 5.0 else regs[1]
	assert_eq(RegionBool.bbox((small["holes"] as Array)[0]), Rect2(4, 4, 2, 2))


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
	# The bug FaceStroke.difference-style ring-by-ring iteration has: after the first cut makes a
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
