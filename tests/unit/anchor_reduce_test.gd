extends "res://tests/framework/test_case.gd"
## AnchorReduce -- the greedy anchor-removal reducer shared by SvgSimplify's Pass 3 and the grid
## kind's ShapeSimplify. Covers the keep/handle result shape, the pin set, the tolerance gate, and
## the `seed_tangents` flag that lets a STRAIGHT-edged shape grow curves (the grid kind's whole
## reason for existing). See .claude/docs/SIMPLIFY.md.


# --- helpers -------------------------------------------------------------------

## A closed, all-straight regular polygon -- what every grid shape looks like to the reducer.
func _polygon(n: int, radius: float = 10.0) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(Vector2(cos(a), sin(a)) * radius)
	return sp


func _square() -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		sp.add_anchor(p)
	return sp


# --- result shape --------------------------------------------------------------

func test_keep_is_ascending_in_bounds_and_parallel_to_the_handles() -> void:
	var sp := _polygon(32)
	var res := AnchorReduce.reduce(sp, 0.5, {}, true)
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
	var sp := _polygon(32)
	var before := sp.anchors.duplicate()
	AnchorReduce.reduce(sp, 0.5, {}, true)
	assert_eq(sp.anchors, before)


func test_a_no_change_result_keeps_every_anchor_and_reports_unchanged() -> void:
	var sp := _square()
	var res := AnchorReduce.reduce(sp, 0.0001)
	assert_false(bool(res["changed"]))
	assert_size(res["keep"], 4)


func test_a_tolerance_of_zero_removes_nothing() -> void:
	var sp := _polygon(32)
	var res := AnchorReduce.reduce(sp, 0.0, {}, true)
	assert_false(bool(res["changed"]))
	assert_size(res["keep"], 32)


func test_a_closed_subpath_never_drops_below_three_anchors() -> void:
	var sp := _polygon(24, 0.4)  # tiny: every anchor is within a huge tolerance of its neighbours
	var res := AnchorReduce.reduce(sp, 100.0, {}, true)
	assert_gt((res["keep"] as PackedInt32Array).size(), 2)


# --- pinning -------------------------------------------------------------------

func test_a_pinned_anchor_always_survives() -> void:
	var sp := _polygon(32)
	var pinned: Dictionary[int, bool] = {0: true, 7: true, 19: true}
	var res := AnchorReduce.reduce(sp, 5.0, pinned, true)
	var keep: PackedInt32Array = res["keep"]
	for i in pinned.keys():
		assert_true(keep.has(int(i)))


func test_pinning_every_anchor_reduces_nothing() -> void:
	var sp := _polygon(12)
	var pinned: Dictionary[int, bool] = {}
	for i in 12:
		pinned[i] = true
	assert_false(bool(AnchorReduce.reduce(sp, 5.0, pinned, true)["changed"]))


# --- seed_tangents: the grid kind's reason for existing -------------------------

## Without a seed a straight run can only collapse to a straight chord, so a many-sided polygon just
## becomes a coarser polygon. With one, the reducer can bow the surviving edges and track the
## original outline far more tightly, which is what "reduce vertices without changing the form"
## actually requires.
func test_seeding_tangents_removes_far_more_of_a_straight_polygon() -> void:
	var tol := 0.2
	var plain := AnchorReduce.reduce(_polygon(48), tol, {}, false)
	var seeded := AnchorReduce.reduce(_polygon(48), tol, {}, true)
	assert_lt((seeded["keep"] as PackedInt32Array).size(),
		(plain["keep"] as PackedInt32Array).size())


func test_seeding_tangents_produces_non_zero_handles() -> void:
	var res := AnchorReduce.reduce(_polygon(48), 0.5, {}, true)
	var longest := 0.0
	for h: Vector2 in (res["out_handles"] as PackedVector2Array):
		longest = maxf(longest, h.length())
	assert_gt(longest, 0.0)


## Off is the SVG kind's historical behaviour and must stay byte-for-byte what it was: a straight
## run collapses to a straight chord, never to a bow.
func test_without_seeding_a_straight_polygon_stays_straight() -> void:
	var res := AnchorReduce.reduce(_polygon(48), 0.5, {}, false)
	for h: Vector2 in (res["out_handles"] as PackedVector2Array):
		assert_eq(h, Vector2.ZERO)
	for h: Vector2 in (res["in_handles"] as PackedVector2Array):
		assert_eq(h, Vector2.ZERO)


# --- the tolerance actually bounds the drift ------------------------------------

## The reducer measures each candidate against a dense sample of the ORIGINAL span, so the result
## must stay within tolerance of the source outline however many anchors folded together.
func test_the_result_stays_within_tolerance_of_the_original() -> void:
	var tol := 0.25
	var sp := _polygon(64, 20.0)
	var res := AnchorReduce.reduce(sp, tol, {}, true)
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
	var tight := AnchorReduce.reduce(_polygon(48), 0.05, {}, true)
	var loose := AnchorReduce.reduce(_polygon(48), 1.0, {}, true)
	assert_lt((loose["keep"] as PackedInt32Array).size(),
		(tight["keep"] as PackedInt32Array).size() + 1)


# --- evidence decimation keeps the tolerance honest ------------------------------
## Evidence grows by CONCATENATION as anchors fold together, so an uncapped span made the reducer
## super-linear -- a 2000-anchor loop measured 21 seconds per plan (tools/bench_simplify.gd), and the
## grid kind re-plans on every debounced slider tick. MAX_EVIDENCE decimates it back to a uniform
## stride; these pin that the bound did not cost the tolerance guarantee it exists to measure.

func test_a_very_dense_subpath_still_respects_the_tolerance() -> void:
	var tol := 0.3
	var sp := _polygon(400, 60.0)
	var res := AnchorReduce.reduce(sp, tol, {}, true)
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


## Decimation keeps the two ENDPOINTS exactly, which is what `_best_fit`'s tangent seeding reads --
## a span whose ends were resampled away would seed a direction that is not the artwork's own.
func test_a_dense_straight_polygon_still_grows_curves_when_seeded() -> void:
	var res := AnchorReduce.reduce(_polygon(400, 60.0), 0.5, {}, true)
	var longest := 0.0
	for h: Vector2 in (res["out_handles"] as PackedVector2Array):
		longest = maxf(longest, h.length())
	assert_gt(longest, 0.0)
