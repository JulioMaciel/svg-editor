extends "res://tests/framework/test_case.gd"
## RimFit: a Layer Outline rim fitted so its straight sides stay exactly straight and each curve between
## them is fitted alone. See .claude/docs/LAYER_OUTLINES.md "Refit".

const TOL := 0.03
const STEP := 0.3


## A square of `side` cells with its corners rounded by `r` -- what a round-joined rim is -- each corner
## arc `arc_steps` chords. Clockwise on screen (y down): top-right, bottom-right, bottom-left, top-left.
func _rounded_square(side: float, r: float, arc_steps: int) -> PackedVector2Array:
	var ring := PackedVector2Array()
	var centres: Array[Vector2] = [Vector2(side - r, r), Vector2(side - r, side - r), Vector2(r, side - r), Vector2(r, r)]
	for c in 4:
		var a0 := -PI * 0.5 + PI * 0.5 * float(c)
		for k in arc_steps + 1:
			var a := a0 + (PI * 0.5) * float(k) / float(arc_steps)
			ring.append(centres[c] + Vector2(cos(a), sin(a)) * r)
	return ring


func _densified(ring: PackedVector2Array) -> PackedVector2Array:
	return RingRefit.densify(ring, STEP)


## Segment `i` of `sp` carries no handle on either end.
func _is_straight(sp: SvgSubpath, i: int) -> bool:
	return sp.out_handles[i].is_zero_approx() and sp.in_handles[(i + 1) % sp.anchors.size()].is_zero_approx()


func _straight_segments(sp: SvgSubpath) -> int:
	var count := 0
	for i in sp.anchors.size():
		if _is_straight(sp, i):
			count += 1
	return count


## How far the fitted outline strays from the ring it was fitted to.
func _max_deviation(sp: SvgSubpath, ring: PackedVector2Array) -> float:
	var worst := 0.0
	for p in sp.sample(RingRefit.SAMPLE_UNIT):
		var d := INF
		for i in ring.size():
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, ring[i], ring[(i + 1) % ring.size()])))
		worst = maxf(worst, d)
	return worst


func test_a_rounded_square_is_four_straight_sides_and_four_arcs() -> void:
	var sp := RimFit.fit(_densified(_rounded_square(4.0, 0.3, 5)), STEP, TOL)
	assert_not_null(sp)
	assert_eq(sp.anchors.size(), 8)
	assert_eq(_straight_segments(sp), 4)


func test_the_straight_sides_are_exactly_straight_and_the_fit_stays_within_the_tolerance() -> void:
	var ring := _rounded_square(4.0, 0.3, 5)
	var sp := RimFit.fit(_densified(ring), STEP, TOL)
	assert_not_null(sp)
	for i in sp.anchors.size():
		if _is_straight(sp, i):
			var a := sp.anchors[i]
			var b := sp.anchors[(i + 1) % sp.anchors.size()]
			assert_true(absf(a.x - b.x) < 1e-4 or absf(a.y - b.y) < 1e-4, "side %d is slanted" % i)
	assert_lt(_max_deviation(sp, ring), TOL)


func test_a_circle_has_no_straight_run_and_is_left_to_the_whole_ring_fit() -> void:
	var ring := PackedVector2Array()
	for i in 200:
		var t := TAU * float(i) / 200.0
		ring.append(Vector2(5, 5) + Vector2(cos(t), sin(t)) * 3.0)
	assert_null(RimFit.fit(_densified(ring), STEP, TOL))


## A miter square is four sides turning 90 degrees at each corner: four straight segments, four anchors.
func test_a_miter_square_is_four_corners() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var sp := RimFit.fit(_densified(square), STEP, TOL)
	assert_not_null(sp)
	assert_eq(sp.anchors.size(), 4)
	assert_eq(_straight_segments(sp), 4)


## A facet of a flattened curve is as long as a side -- what tells them apart is the turn to the next long
## run: a few degrees for a polygon of a circle, tens for a corner.
func test_the_facets_of_a_flattened_circle_are_not_sides() -> void:
	var ring := PackedVector2Array()
	for i in 24:  # 15 degrees a facet, each 0.8 cells long
		var t := TAU * float(i) / 24.0
		ring.append(Vector2(5, 5) + Vector2(cos(t), sin(t)) * 3.0)
	assert_null(RimFit.fit(_densified(ring), STEP, TOL))
	var octagon := PackedVector2Array()
	for i in 8:  # 45 degrees a corner: sides after all
		var t := TAU * float(i) / 8.0
		octagon.append(Vector2(5, 5) + Vector2(cos(t), sin(t)) * 3.0)
	var sp := RimFit.fit(_densified(octagon), STEP, TOL)
	assert_not_null(sp)
	assert_eq(sp.anchors.size(), 8)


## A stadium: two straight sides of 4 cells and a half circle of radius 1 at each end -- four anchors, the
## sides straight, the ends one curve each.
func test_a_stadium_is_two_straight_sides_and_two_curved_ends() -> void:
	var ring := PackedVector2Array([Vector2(1, 0), Vector2(5, 0)])
	for k in range(1, 20):
		var a := -PI * 0.5 + PI * float(k) / 20.0
		ring.append(Vector2(5, 1) + Vector2(cos(a), sin(a)))
	ring.append(Vector2(5, 2))
	ring.append(Vector2(1, 2))
	for k in range(1, 20):
		var a := PI * 0.5 + PI * float(k) / 20.0
		ring.append(Vector2(1, 1) + Vector2(cos(a), sin(a)))
	var sp := RimFit.fit(_densified(ring), STEP, TOL)
	assert_not_null(sp)
	assert_eq(sp.anchors.size(), 4)
	assert_eq(_straight_segments(sp), 2)
	assert_lt(_max_deviation(sp, ring), TOL)


## One side and one curve fit in two segments, which a face cannot be (three vertices at least): declined,
## the whole-ring fit splits it.
func test_a_ring_that_would_come_out_with_two_anchors_declines() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(0, 4)])
	for k in range(1, 40):
		var a := PI * 0.5 - PI * float(k) / 40.0
		ring.append(Vector2(0, 2) + Vector2(cos(a), sin(a)) * 2.0)
	assert_null(RimFit.fit(_densified(ring), STEP, TOL))


func test_a_free_chain_straddling_the_start_of_the_ring_is_fitted_as_one() -> void:
	# The same rounded square, started in the middle of an arc: still 8 anchors, not 9.
	var ring := _rounded_square(4.0, 0.3, 5)
	var shifted := PackedVector2Array()
	for i in ring.size():
		shifted.append(ring[(i + 3) % ring.size()])
	var sp := RimFit.fit(_densified(shifted), STEP, TOL)
	assert_not_null(sp)
	assert_eq(sp.anchors.size(), 8)


func test_degenerate_rings_decline_or_fit_but_never_crash() -> void:
	assert_null(RimFit.fit(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]), STEP, TOL))
	assert_null(RimFit.fit(PackedVector2Array(), STEP, TOL))
	var doubled := PackedVector2Array()
	for p in _rounded_square(4.0, 0.3, 5):
		doubled.append(p)
		doubled.append(p)  # every point twice: near-duplicates are cleaned first
	var sp := RimFit.fit(doubled, STEP, TOL)
	assert_true(sp == null or sp.anchors.size() >= 3)
