extends "res://tests/framework/test_case.gd"
## ExactSplit: a region with holes cut into hole-free pieces whose seams match EXACTLY -- rebuilt from
## the source curves by BoundaryStitch, never refit per piece. See .claude/docs/COMPOUND_SHAPES.md.


func _square(at: Vector2, side: float) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [at, at + Vector2(side, 0), at + Vector2(side, side), at + Vector2(0, side)]:
		sp.add_anchor(p)
	return sp


## A bumpy closed curve: `n` anchors on a circle of radius `r` about `c`, each with tangent handles.
func _blob(c: Vector2, r: float, n: int = 6) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		var p := c + Vector2(cos(a), sin(a)) * r
		var t := Vector2(-sin(a), cos(a)) * r * 0.55
		sp.add_anchor(p, -t, t)
	return sp


## Summed area every pair of pieces shares -- zero for a flush split.
func _overlap(pieces: Array[SvgSubpath]) -> float:
	var total := 0.0
	for i in pieces.size():
		for j in range(i + 1, pieces.size()):
			for p in Geometry2D.intersect_polygons(pieces[i].sample(512.0), pieces[j].sample(512.0)):
				total += absf(TopologyOps.signed_area(p))
	return total


func _area(sp: SvgSubpath) -> float:
	return absf(TopologyOps.signed_area(sp.sample(512.0)))


func test_a_square_donut_splits_into_two_pieces_sharing_their_cut_points() -> void:
	var pieces := ExactSplit.split(_square(Vector2.ZERO, 10.0), [_square(Vector2(3, 3), 4.0)] as Array[SvgSubpath])
	assert_eq(pieces.size(), 2)
	# The cut runs at x = 5; each piece carries the same four points on it.
	var on_cut: Array = []
	for sp in pieces:
		var pts: Array[Vector2] = []
		for a in sp.anchors:
			if absf(a.x - 5.0) < 1e-6:
				pts.append(a)
		pts.sort_custom(func(p: Vector2, q: Vector2) -> bool: return p.y < q.y)
		on_cut.append(pts)
	assert_eq(on_cut[0], on_cut[1])
	assert_eq((on_cut[0] as Array).size(), 4)
	assert_lt(_overlap(pieces), 1e-6)
	assert_lt(absf(_area(pieces[0]) + _area(pieces[1]) - 84.0), 1e-4)


func test_a_curved_ring_splits_flush_along_the_true_curves() -> void:
	var outer := _blob(Vector2.ZERO, 10.0)
	var hole := _blob(Vector2(0.5, 0.3), 4.0, 5)
	var pieces := ExactSplit.split(outer, [hole] as Array[SvgSubpath])
	assert_gt(pieces.size(), 1)
	assert_lt(_overlap(pieces), 1e-3, "pieces meet flush -- no bulge across a cut")
	var total := 0.0
	for sp in pieces:
		total += _area(sp)
	assert_lt(absf(total - (_area(outer) - _area(hole))), 1e-2, "the pieces cover exactly the ring")
	for sp in pieces:
		assert_gt(TopologyOps.signed_area(RingRefit.sample_ring(sp)), 0.0, "wound CW-positive")


func test_pieces_come_back_largest_first() -> void:
	var pieces := ExactSplit.split(_square(Vector2.ZERO, 10.0), [_square(Vector2(1, 4), 2.0)] as Array[SvgSubpath])
	assert_eq(pieces.size(), 2)
	assert_gt(_area(pieces[0]), _area(pieces[1]))


func test_a_hole_free_outline_comes_back_whole() -> void:
	var pieces := ExactSplit.split(_square(Vector2.ZERO, 4.0), [] as Array[SvgSubpath])
	assert_eq(pieces.size(), 1)
	assert_lt(absf(_area(pieces[0]) - 16.0), 1e-6)
