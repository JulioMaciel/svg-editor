extends "res://tests/framework/test_case.gd"
## Tests for BezierFit — refitting an SvgSubpath to fewer cubic segments within a tolerance.
## Covers the fast path (already-sparse shapes stay byte-identical), corner preservation, real
## anchor reduction on over-anchored input (polygonal + already-cubic circles), straightening of
## collinear fits, and the closed-result >= 3 anchor safety net.


func _regular_polygon(center: Vector2, radius: float, n: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(center + Vector2(cos(a), sin(a)) * radius)
	return sp


## A closed circle made of `n` already-cubic arcs (standard kappa handle-length construction) --
## unlike `_regular_polygon`, every anchor is already smooth (zero corner angle).
func _circle_arcs(center: Vector2, radius: float, n: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	var seg_angle := TAU / float(n)
	var k := (4.0 / 3.0) * tan(seg_angle / 4.0) * radius
	for i in n:
		var a := seg_angle * float(i)
		var p := center + Vector2(cos(a), sin(a)) * radius
		var tangent := Vector2(-sin(a), cos(a))
		sp.add_anchor(p, -tangent * k, tangent * k)
	return sp


func _polygon_area(sp: SvgSubpath) -> float:
	var pts := sp.sample(64.0)
	var area := 0.0
	var n := pts.size()
	for i in n:
		var a := pts[i]
		var b := pts[(i + 1) % n]
		area += a.x * b.y - b.x * a.y
	return absf(area) * 0.5


## Max distance from `center` to any densely-sampled point of `sp` -- how far a fitted "circle"
## bulges outward from its true radius.
func _max_radial_deviation(sp: SvgSubpath, center: Vector2, radius: float) -> float:
	var pts := sp.sample(64.0)
	var worst := 0.0
	for p in pts:
		worst = maxf(worst, absf(p.distance_to(center) - radius))
	return worst


# --- fast path: already-sparse shapes are untouched -------------------------------------------

func test_square_is_returned_unchanged() -> void:
	var sp := _regular_polygon(Vector2.ZERO, 10.0, 4)
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_eq(out.anchors.size(), 4)
	assert_eq(out.anchors, sp.anchors)
	assert_eq(out.in_handles, sp.in_handles)
	assert_eq(out.out_handles, sp.out_handles)


func test_triangle_is_returned_unchanged() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(5.0, 9.0))
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_eq(out.anchors, sp.anchors)


func test_open_two_point_line_is_returned_unchanged() -> void:
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_eq(out.anchors.size(), 2)
	assert_eq(out.anchors, sp.anchors)


# --- real anchor reduction ---------------------------------------------------------------------

func test_dense_polygon_circle_reduces_anchor_count() -> void:
	var sp := _regular_polygon(Vector2.ZERO, 50.0, 64)
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_true(out.closed)
	assert_lt(out.anchors.size(), 64)
	assert_gt(out.anchors.size(), 2)
	# Area is preserved within a couple percent -- a robust aggregate check that the fit didn't
	# collapse the shape, only its vertex count.
	var area_before := _polygon_area(sp)
	var area_after := _polygon_area(out)
	assert_lt(absf(area_after - area_before) / area_before, 0.03)


func test_dense_polygon_circle_stays_close_to_its_radius() -> void:
	var sp := _regular_polygon(Vector2.ZERO, 50.0, 64)
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_lt(_max_radial_deviation(out, Vector2.ZERO, 50.0), 2.0)


func test_already_cubic_circle_reduces_segment_count() -> void:
	var sp := _circle_arcs(Vector2.ZERO, 50.0, 16)
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_true(out.closed)
	assert_lt(out.anchors.size(), 16)
	assert_gt(out.anchors.size(), 2)


func test_reduction_uses_cubic_edges() -> void:
	var sp := _regular_polygon(Vector2.ZERO, 50.0, 64)
	var out := BezierFit.fit_subpath(sp, 0.5)
	var any_curved := false
	for i in out.in_handles.size():
		if out.in_handles[i] != Vector2.ZERO or out.out_handles[i] != Vector2.ZERO:
			any_curved = true
	assert_true(any_curved)


# --- corners survive exactly --------------------------------------------------------------------

## A square with an extra collinear midpoint on one edge: the midpoint is not a corner and folds
## away, but the four real 90-degree corners stay fixed at their exact original positions.
func test_collinear_midpoint_is_removed_corners_kept() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(5.0, 0.0))  # collinear midpoint
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(10.0, 10.0))
	sp.add_anchor(Vector2(0.0, 10.0))
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_eq(out.anchors.size(), 4)
	for corner in [Vector2(0.0, 0.0), Vector2(10.0, 0.0), Vector2(10.0, 10.0), Vector2(0.0, 10.0)]:
		assert_true(out.anchors.has(corner), "expected corner %s to survive" % corner)


## A collinear run fits to a straight (zero-handle) edge, not a visually-flat cubic.
func test_collinear_run_straightens_to_zero_handles() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(5.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(10.0, 10.0))
	sp.add_anchor(Vector2(0.0, 10.0))
	var out := BezierFit.fit_subpath(sp, 0.5)
	var bottom_i := out.anchors.find(Vector2(0.0, 0.0))
	assert_ne(bottom_i, -1)
	assert_eq(out.out_handles[bottom_i], Vector2.ZERO)


## A right-angle "D" shape (straight edge + a dense polyline semicircle) keeps both hard corners
## even though the arc side is fit into far fewer segments.
func test_corner_between_straight_and_curved_side_survives() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, -20.0))
	sp.add_anchor(Vector2(0.0, 20.0))  # straight side
	# A dense polyline semicircle on +X, from (0,20) back around to (0,-20).
	var steps := 20
	for i in range(1, steps):
		var t := float(i) / float(steps)
		var a := PI * 0.5 - PI * t
		sp.add_anchor(Vector2(cos(a), sin(a)) * 20.0)
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_true(out.anchors.has(Vector2(0.0, -20.0)))
	assert_true(out.anchors.has(Vector2(0.0, 20.0)))
	assert_lt(out.anchors.size(), sp.anchors.size())


# --- safety nets --------------------------------------------------------------------------------

func test_tiny_polygon_keeps_at_least_three_anchors_and_its_area() -> void:
	# 32 vertices, not 8: enough that per-vertex turn angle (~11 degrees) is well under
	# CORNER_ANGLE_DEG, so this exercises the real fit + MAX_REL_TOLERANCE cap rather than the
	# all-corners fast path (a regular octagon's 45-degree turn would itself count as a corner).
	var sp := _regular_polygon(Vector2.ZERO, 0.3, 32)
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_true(out.closed)
	assert_gt(out.anchors.size(), 2)
	var area_before := _polygon_area(sp)
	var area_after := _polygon_area(out)
	assert_lt(absf(area_after - area_before) / area_before, 0.1)


func test_open_endpoints_are_always_fixed() -> void:
	var sp := _regular_polygon(Vector2.ZERO, 50.0, 33)
	sp.closed = false  # an open 33-point near-circle arc
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_eq(out.anchors[0], sp.anchors[0])
	assert_eq(out.anchors[out.anchors.size() - 1], sp.anchors[sp.anchors.size() - 1])


func test_null_and_degenerate_input() -> void:
	assert_null(BezierFit.fit_subpath(null, 0.5))
	var one := SvgSubpath.new()
	one.add_anchor(Vector2.ZERO)
	var out := BezierFit.fit_subpath(one, 0.5)
	assert_eq(out.anchors.size(), 1)


## A closed TWO-anchor lens (two bowed segments -- how a mouth or an eyelid is often drawn) is padded
## to 3 anchors by an exact midpoint split, so a grid face can hold it; it used to come back as-is and
## SvgToGrid dropped it as "collapsed" (the viking draft's mouth, 2026-09-23).
func test_closed_two_anchor_lens_is_padded_to_three_anchors_exactly() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0), Vector2(3.0, -4.0), Vector2(3.0, 4.0))
	sp.add_anchor(Vector2(10.0, 0.0), Vector2(-3.0, 4.0), Vector2(-3.0, -4.0))
	var out := BezierFit.fit_subpath(sp, 0.5)
	assert_true(out.closed)
	assert_eq(out.anchors.size(), 3)
	# An exact de Casteljau split: the outline samples to the same shape (to sampling noise).
	assert_true(absf(_polygon_area(out) - _polygon_area(sp)) < _polygon_area(sp) * 0.01)
	assert_eq(sp.anchors.size(), 2)  # the input is untouched


func test_closed_two_anchor_straight_subpath_is_left_alone() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	assert_eq(BezierFit.fit_subpath(sp, 0.5).anchors.size(), 2)


## Regression (2026-10-11): the least-squares step only rejected NEGATIVE handle lengths, so a sparse run could come back
## with handles many chords long -- a ballooned control polygon (Trace Image's fits inflated `SvgToGrid.world_bounds` 4x
## and so picked a 4x smaller conversion scale). This is a real offender from a traced character: the rounded end of a
## vertical bar, which fitted with a 3.3-chord handle before the cap. No handle may exceed two chords.
func test_a_rounded_bar_end_never_produces_a_runaway_handle() -> void:
	var sp := SvgSubpath.new()
	for p in [Vector2(224.0, 327.0), Vector2(224.1484, 335.8516), Vector2(224.8203, 337.1797), Vector2(226.1133, 337.8164),
			Vector2(226.8867, 337.8164), Vector2(228.1797, 337.1797), Vector2(228.8516, 335.8516), Vector2(229.0, 327.0)]:
		sp.add_anchor(p)
	var out := BezierFit.fit_subpath(sp, 0.75)
	for i in out.segment_count():
		var j: int = (i + 1) % out.size()
		var limit: float = out.anchors[i].distance_to(out.anchors[j]) * 2.0 + 0.0001
		assert_true(out.out_handles[i].length() <= limit and out.in_handles[j].length() <= limit,
			"segment %d: handles %f / %f over a limit of %f" % [i, out.out_handles[i].length(), out.in_handles[j].length(), limit])
