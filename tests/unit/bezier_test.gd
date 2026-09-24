extends "res://tests/framework/test_case.gd"
## Bezier: curve evaluation at the endpoints and midpoint, and the flatness-driven step count --
## specifically that it scales with the SQUARE ROOT of curvature and of the unit scale, which is the
## whole point of the rule (a barely-bowed curve stays cheap however long or zoomed-in it is; see
## CLAUDE.md "Face polygons are tessellated and triangulated once").


func test_cubic_point_hits_its_endpoints() -> void:
	var p0 := Vector2(0, 0)
	var p1 := Vector2(6, 0)
	assert_eq(Bezier.cubic_point(p0, Vector2(2, 3), Vector2(4, 3), p1, 0.0), p0)
	assert_eq(Bezier.cubic_point(p0, Vector2(2, 3), Vector2(4, 3), p1, 1.0), p1)


func test_cubic_midpoint_is_the_average_of_the_bernstein_terms() -> void:
	# B(0.5) = (p0 + 3c0 + 3c1 + p1) / 8
	var mid := Bezier.cubic_point(Vector2(0, 0), Vector2(0, 4), Vector2(4, 4), Vector2(4, 0), 0.5)
	assert_eq(mid, Vector2(2, 3))


func test_quad_point_hits_its_endpoints_and_midpoint() -> void:
	var p0 := Vector2(0, 0)
	var p1 := Vector2(4, 0)
	assert_eq(Bezier.quad_point(p0, Vector2(2, 4), p1, 0.0), p0)
	assert_eq(Bezier.quad_point(p0, Vector2(2, 4), p1, 1.0), p1)
	assert_eq(Bezier.quad_point(p0, Vector2(2, 4), p1, 0.5), Vector2(2, 2))


func test_straight_cubic_needs_only_the_minimum_steps() -> void:
	# Controls on the chord: zero second difference, so no subdivision is warranted at any zoom.
	var n := Bezier.cubic_steps(Vector2(0, 0), Vector2(1, 0), Vector2(2, 0), Vector2(3, 0), 1000.0)
	assert_eq(n, Bezier.STEPS_MIN)


func test_step_count_is_clamped_at_both_ends() -> void:
	assert_eq(Bezier.steps_for_accel(-1.0), Bezier.STEPS_MIN)
	assert_eq(Bezier.steps_for_accel(0.0), Bezier.STEPS_MIN)
	assert_eq(Bezier.steps_for_accel(1.0e12), Bezier.STEPS_MAX)


func test_step_count_grows_with_curvature() -> void:
	var gentle := Bezier.cubic_steps(Vector2(0, 0), Vector2(1, 0.2), Vector2(2, 0.2), Vector2(3, 0), 24.0)
	var sharp := Bezier.cubic_steps(Vector2(0, 0), Vector2(1, 20), Vector2(2, 20), Vector2(3, 0), 24.0)
	assert_gt(sharp, gentle)


func test_step_count_grows_with_the_unit_scale() -> void:
	var p0 := Vector2(0, 0)
	var c0 := Vector2(1, 3)
	var c1 := Vector2(2, 3)
	var p1 := Vector2(3, 0)
	assert_gt(Bezier.cubic_steps(p0, c0, c1, p1, 96.0), Bezier.cubic_steps(p0, c0, c1, p1, 6.0))


func test_step_count_scales_as_sqrt_not_linearly() -> void:
	# n = ceil(sqrt(accel * unit / (8 * flatness))): a 4x unit should cost ~2x the segments, which
	# is what keeps a zoomed-in curve-heavy asset from re-tessellating into the clamp.
	var lo := Bezier.steps_for_accel(100.0)
	var hi := Bezier.steps_for_accel(400.0)
	assert_lt(hi, lo * 3)
	assert_gt(hi, lo)


func test_flatten_cubic_includes_both_endpoints() -> void:
	var p0 := Vector2(0, 0)
	var p1 := Vector2(4, 0)
	var pts := Bezier.flatten_cubic(p0, Vector2(0, 4), Vector2(4, 4), p1, 24.0)
	assert_gt(pts.size(), 2)
	assert_eq(pts[0], p0)
	assert_eq(pts[pts.size() - 1], p1)


func test_flatten_cubic_stays_within_flatness_of_the_true_curve() -> void:
	var p0 := Vector2(0, 0)
	var c0 := Vector2(0, 6)
	var c1 := Vector2(8, 6)
	var p1 := Vector2(8, 0)
	var unit := 24.0
	var pts := Bezier.flatten_cubic(p0, c0, c1, p1, unit)
	# Sample the true curve densely; every point must sit near some segment of the polyline.
	var worst := 0.0
	for i in 201:
		var t := float(i) / 200.0
		var truth := Bezier.cubic_point(p0, c0, c1, p1, t)
		var best := INF
		for s in pts.size() - 1:
			var closest := Geometry2D.get_closest_point_to_segment(truth, pts[s], pts[s + 1])
			best = minf(best, truth.distance_to(closest))
		worst = maxf(worst, best)
	# `worst` is in cells; the bound is in the caller's scaled units.
	assert_lt(worst * unit, Bezier.FLATNESS_PX)


## A sub-range as its own cubic traces the very same curve: the piece's own t = s lands where the
## original's t0 + s * (t1 - t0) does, and an end at 0 or 1 is the original endpoint itself.
func test_cubic_segment_is_the_same_curve() -> void:
	var p0 := Vector2(0, 0)
	var c0 := Vector2(1, 3)
	var c1 := Vector2(4, -2)
	var p1 := Vector2(6, 1)
	var seg := Bezier.cubic_segment(p0, c0, c1, p1, 0.2, 0.7)
	for k in 5:
		var s := float(k) / 4.0
		var want := Bezier.cubic_point(p0, c0, c1, p1, 0.2 + s * 0.5)
		assert_true(Bezier.cubic_point(seg[0], seg[1], seg[2], seg[3], s).is_equal_approx(want))
	var head := Bezier.cubic_segment(p0, c0, c1, p1, 0.0, 0.4)
	assert_eq(head[0], p0)
	var tail := Bezier.cubic_segment(p0, c0, c1, p1, 0.4, 1.0)
	assert_eq(tail[3], p1)
