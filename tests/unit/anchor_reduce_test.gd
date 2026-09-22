extends "res://tests/framework/test_case.gd"
## AnchorReduce -- the greedy anchor-removal reducer, now SVG-kind only (SvgSimplify's Pass 3; the
## grid kind moved to CurveReduce, see curve_reduce_test.gd and .claude/docs/SIMPLIFY.md). Covers the
## keep/handle result shape, the pin set, and the tolerance gate.


# --- helpers -------------------------------------------------------------------

## A closed, all-straight regular polygon.
func _polygon(n: int, radius: float = 10.0) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(Vector2(cos(a), sin(a)) * radius)
	return sp


## A closed, already-BOWED approximation of a circle (real cubic handles at every anchor) -- unlike
## a hand-authored grid polygon, SVG artwork routinely arrives already curved, so the generic tests
## below exercise a real reduction without needing the grid kind's straight-run seeding this reducer
## no longer has.
func _bowed_circle(n: int, radius: float = 10.0) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	var step := TAU / float(n)
	var k := (4.0 / 3.0) * tan(step / 4.0) * radius
	for i in n:
		var a := step * float(i)
		var pos := Vector2(cos(a), sin(a)) * radius
		var tangent := Vector2(-sin(a), cos(a))
		sp.add_anchor(pos, -tangent * k, tangent * k)
	return sp


func _square() -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		sp.add_anchor(p)
	return sp


# --- result shape --------------------------------------------------------------

func test_keep_is_ascending_in_bounds_and_parallel_to_the_handles() -> void:
	var sp := _bowed_circle(32)
	var res := AnchorReduce.reduce(sp, 0.5)
	var keep: PackedInt32Array = res["keep"]
	assert_true(bool(res["changed"]))
	assert_size(res["in_handles"], keep.size())
	assert_size(res["out_handles"], keep.size())
	var prev := -1
	for i in keep:
		assert_gt(int(i), prev)
		assert_lt(int(i), sp.anchors.size())
		prev = int(i)


func test_the_source_subpath_is_never_mutated() -> void:
	var sp := _bowed_circle(32)
	var before := sp.anchors.duplicate()
	AnchorReduce.reduce(sp, 0.5)
	assert_eq(sp.anchors, before)


func test_a_no_change_result_keeps_every_anchor_and_reports_unchanged() -> void:
	var sp := _square()
	var res := AnchorReduce.reduce(sp, 0.0001)
	assert_false(bool(res["changed"]))
	assert_size(res["keep"], 4)


func test_a_tolerance_of_zero_removes_nothing() -> void:
	var sp := _bowed_circle(32)
	var res := AnchorReduce.reduce(sp, 0.0)
	assert_false(bool(res["changed"]))
	assert_size(res["keep"], 32)


func test_a_closed_subpath_never_drops_below_three_anchors() -> void:
	var sp := _bowed_circle(24, 0.4)  # tiny: every anchor is within a huge tolerance of its neighbours
	var res := AnchorReduce.reduce(sp, 100.0)
	assert_gt((res["keep"] as PackedInt32Array).size(), 2)


# --- pinning -------------------------------------------------------------------

func test_a_pinned_anchor_always_survives() -> void:
	var sp := _bowed_circle(32)
	var pinned: Dictionary[int, bool] = {0: true, 7: true, 19: true}
	var res := AnchorReduce.reduce(sp, 5.0, pinned)
	var keep: PackedInt32Array = res["keep"]
	for i in pinned.keys():
		assert_true(keep.has(int(i)))


func test_pinning_every_anchor_reduces_nothing() -> void:
	var sp := _bowed_circle(12)
	var pinned: Dictionary[int, bool] = {}
	for i in 12:
		pinned[i] = true
	assert_false(bool(AnchorReduce.reduce(sp, 5.0, pinned)["changed"]))


## A straight run's handle stays zero at every ladder multiplier, so it can only ever collapse to a
## straight chord -- correct for the SVG kind, which is never authored out of nothing-but-straight
## edges the way a hand-drawn grid polygon is (that case is CurveReduce's own, see its test suite).
func test_a_straight_polygon_stays_straight() -> void:
	var res := AnchorReduce.reduce(_polygon(48), 0.5)
	for h: Vector2 in (res["out_handles"] as PackedVector2Array):
		assert_eq(h, Vector2.ZERO)
	for h: Vector2 in (res["in_handles"] as PackedVector2Array):
		assert_eq(h, Vector2.ZERO)


# --- the tolerance actually bounds the drift ------------------------------------

## The reducer measures each candidate against a dense sample of the ORIGINAL span, so the result
## must stay within tolerance of the source outline however many anchors folded together.
func test_the_result_stays_within_tolerance_of_the_original() -> void:
	var tol := 0.25
	var sp := _bowed_circle(64, 20.0)
	var res := AnchorReduce.reduce(sp, tol)
	assert_true(bool(res["changed"]))
	var keep: PackedInt32Array = res["keep"]
	var out := SvgSubpath.new()
	out.closed = true
	for i in keep.size():
		out.add_anchor(sp.anchors[int(keep[i])],
			(res["in_handles"] as PackedVector2Array)[i],
			(res["out_handles"] as PackedVector2Array)[i])
	var dense := out.sample(64.0)
	for p in sp.anchors:
		var best := INF
		for j in range(dense.size() - 1):
			best = minf(best, p.distance_to(
				Geometry2D.get_closest_point_to_segment(p, dense[j], dense[j + 1])))
		assert_lt(best, tol * 2.0)


func test_a_looser_tolerance_never_keeps_more_anchors() -> void:
	var tight := AnchorReduce.reduce(_bowed_circle(48), 0.05)
	var loose := AnchorReduce.reduce(_bowed_circle(48), 1.0)
	assert_lt((loose["keep"] as PackedInt32Array).size(),
		(tight["keep"] as PackedInt32Array).size() + 1)


# --- evidence decimation keeps the tolerance honest ------------------------------
## Evidence grows by CONCATENATION as anchors fold together, so an uncapped span made the reducer
## super-linear -- a 2000-anchor loop measured 21 seconds per plan (tools/bench_simplify.gd).
## MAX_EVIDENCE decimates it back to a uniform stride; this pins that the bound did not cost the
## tolerance guarantee it exists to measure.

func test_a_very_dense_subpath_still_respects_the_tolerance() -> void:
	var tol := 0.3
	var sp := _bowed_circle(400, 60.0)
	var res := AnchorReduce.reduce(sp, tol)
	assert_true(bool(res["changed"]))
	var keep: PackedInt32Array = res["keep"]
	var out := SvgSubpath.new()
	out.closed = true
	for i in keep.size():
		out.add_anchor(sp.anchors[int(keep[i])],
			(res["in_handles"] as PackedVector2Array)[i],
			(res["out_handles"] as PackedVector2Array)[i])
	var dense := out.sample(64.0)
	for p in sp.anchors:
		var best := INF
		for j in range(dense.size() - 1):
			best = minf(best, p.distance_to(
				Geometry2D.get_closest_point_to_segment(p, dense[j], dense[j + 1])))
		assert_lt(best, tol * 2.0)
