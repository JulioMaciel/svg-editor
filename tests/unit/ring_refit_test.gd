extends "res://tests/framework/test_case.gd"
## RingRefit: the shared "flat ring -> curved grid loop" primitive -- fitting, the drift gate, anchor
## snapping with handle absorption, and the STRAIGHT-vs-CUBIC mint decision.
## See .claude/docs/SUBTRACT.md.


# --- fit_ring ------------------------------------------------------------------

func test_a_sampled_circle_refits_to_a_handful_of_segments() -> void:
	var ring := _circle_ring(Vector2.ZERO, 4.0, 48)
	var sp := RingRefit.fit_ring(ring)
	assert_not_null(sp)
	assert_true(sp.closed)
	assert_lt(sp.anchors.size(), 12)  # 48 samples in, a handful of cubics out
	assert_true(RingRefit.is_curved(sp))
	var area_before := absf(TopologyOps.signed_area(ring))
	var area_after := absf(TopologyOps.signed_area(RingRefit.sample_ring(sp)))
	assert_lt(absf(area_after - area_before), 0.5)


func test_a_rectangle_round_trips_through_the_all_corner_fast_path() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 3), Vector2(0, 3)])
	var sp := RingRefit.fit_ring(ring)
	assert_not_null(sp)
	assert_eq(sp.anchors.size(), 4)
	assert_false(RingRefit.is_curved(sp))
	assert_eq(sp.anchors, ring)


func test_too_few_points_is_refused() -> void:
	assert_null(RingRefit.fit_ring(PackedVector2Array([Vector2(0, 0), Vector2(1, 1)])))


func test_drift_gate_can_be_skipped_for_a_caller_running_its_own() -> void:
	# SvgWeld's contract: the fit still happens, only the area check is the caller's business.
	var ring := _circle_ring(Vector2.ZERO, 4.0, 48)
	assert_not_null(RingRefit.fit_ring(ring, RingRefit.DEFAULT_TOL, false))


func test_within_drift_rejects_a_grossly_wrong_fit() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var way_off := RingRefit.straight_subpath(PackedVector2Array([
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
	assert_false(RingRefit.within_drift(ring, way_off, RingRefit.DEFAULT_TOL))


# --- snap_anchors ----------------------------------------------------------------

func test_anchors_land_on_the_decimal_grid_and_handles_absorb_the_rounding() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.03, 0.04), Vector2(-0.5, 0.0), Vector2(0.5, 0.0))
	sp.add_anchor(Vector2(4.07, 0.02), Vector2(-0.5, 0.0), Vector2(0.5, 0.0))
	sp.add_anchor(Vector2(2.01, 3.06), Vector2(-0.5, 0.0), Vector2(0.5, 0.0))
	var out := RingRefit.snap_anchors(sp)
	assert_not_null(out)
	assert_eq(out.anchors.size(), 3)
	for i in out.anchors.size():
		var p := out.anchors[i]
		assert_lt(absf(p.x * 10.0 - roundf(p.x * 10.0)), 0.0001)
		assert_lt(absf(p.y * 10.0 - roundf(p.y * 10.0)), 0.0001)
		# The ABSOLUTE control points are unmoved -- only the endpoints shifted.
		assert_lt((p + out.out_handles[i]).distance_to(sp.anchors[i] + sp.out_handles[i]), 0.0001)
		assert_lt((p + out.in_handles[i]).distance_to(sp.anchors[i] + sp.in_handles[i]), 0.0001)


func test_anchors_collapsing_onto_one_point_are_merged() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(4, 0))
	sp.add_anchor(Vector2(4.01, 0.01))  # snaps onto (4.0, 0.0), the previous anchor
	sp.add_anchor(Vector2(2, 3))
	var out := RingRefit.snap_anchors(sp)
	assert_not_null(out)
	assert_eq(out.anchors.size(), 3)


func test_fewer_than_three_distinct_anchors_is_refused() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(0.01, 0))
	sp.add_anchor(Vector2(0.02, 0.01))
	assert_null(RingRefit.snap_anchors(sp))


# --- mint_loop --------------------------------------------------------------------

func test_mint_writes_cubic_handles_in_edgedatas_own_frame() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0, -2))
	sp.add_anchor(Vector2(4, 0), Vector2(0, -2), Vector2.ZERO)
	sp.add_anchor(Vector2(2, 3))
	var loop := RingRefit.mint_loop(doc, sp, layer)
	assert_eq(loop.size(), 3)
	var eid := doc.edges.find_between(int(loop[0]), int(loop[1]))
	var e := doc.edges.get_edge(eid)
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(e.cp1, Vector2(0, -2))
	assert_eq(e.cp2, Vector2(0, -2))
	# ...and the two handle-less sides stayed straight.
	assert_false(doc.edges.get_edge(doc.edges.find_between(int(loop[1]), int(loop[2]))).is_curved())


func test_a_collinear_run_mints_straight_not_a_flat_looking_cubic() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var sp := SvgSubpath.new()
	sp.closed = true
	# Handles ON the chord -- the shape BezierFit leaves behind when it compresses a collinear run.
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(1.3, 0))
	sp.add_anchor(Vector2(4, 0), Vector2(-1.3, 0), Vector2.ZERO)
	sp.add_anchor(Vector2(2, 3))
	var loop := RingRefit.mint_loop(doc, sp, layer)
	var e := doc.edges.get_edge(doc.edges.find_between(int(loop[0]), int(loop[1])))
	assert_false(e.is_curved())


func test_mint_always_takes_fresh_vertices() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var existing := doc.vertices.add(Vector2(0, 0))
	var sp := RingRefit.straight_subpath(PackedVector2Array([
		Vector2(0, 0), Vector2(4, 0), Vector2(2, 3)]))
	var loop := RingRefit.mint_loop(doc, sp, layer)
	for v in loop:
		assert_ne(int(v), existing)


func test_mint_refuses_a_degenerate_subpath() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	assert_empty(RingRefit.mint_loop(doc, null, layer))
	var two := RingRefit.straight_subpath(PackedVector2Array([Vector2(0, 0), Vector2(1, 0)]))
	assert_empty(RingRefit.mint_loop(doc, two, layer))


## "Simple" is the renderer's own criterion -- the ear clip CanvasView's fill cache runs -- so it
## must accept any plain polygon and reject a self-crossing one.
func test_is_simple_ring_accepts_a_plain_polygon_and_rejects_a_self_crossing_one() -> void:
	assert_true(RingRefit.is_simple_ring(PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])))
	assert_false(RingRefit.is_simple_ring(PackedVector2Array([Vector2(0, 0), Vector2(4, 4), Vector2(4, 0), Vector2(0, 4)])))
	assert_false(RingRefit.is_simple_ring(PackedVector2Array([Vector2(0, 0), Vector2(4, 0)])))


## A thin 4x1 bar whose bottom side was "fitted" as a cubic bulging up through the top side -- the
## overshoot-across-a-thin-neck shape a real refit produced (2026-09-19). `untangle` must straighten
## the two segments taking part in the crossing back onto the ring's own points, keep the right
## side's harmless outward bow, and come back simple.
func test_untangle_straightens_only_the_crossing_segments() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(4, 0), Vector2(4, 1),
		Vector2(2, 1), Vector2(0, 1)])
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(1, 3))        # bottom: bows up through y=1
	sp.add_anchor(Vector2(4, 0), Vector2(-1, 3), Vector2(0.3, 0.3))  # right: bows outward only
	sp.add_anchor(Vector2(4, 1), Vector2(0.3, -0.3), Vector2.ZERO)
	sp.add_anchor(Vector2(0, 1))
	assert_false(RingRefit.is_simple_ring(RingRefit.sample_ring(sp)))
	assert_true(RingRefit.crossing_segments(sp).has(0))

	var fixed := RingRefit.untangle(sp, ring)
	assert_not_null(fixed)
	assert_true(RingRefit.is_simple_ring(RingRefit.sample_ring(fixed)))
	assert_true(fixed.anchors.has(Vector2(2, 0)))  # the bottom run came back along the ring's own points
	assert_true(RingRefit.is_curved(fixed))        # ...while the right side kept its bow


func test_crossing_segments_and_untangle_accept_a_finer_sample_unit() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(4, 0), Vector2(4, 1),
		Vector2(2, 1), Vector2(0, 1)])
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(1, 3))
	sp.add_anchor(Vector2(4, 0), Vector2(-1, 3), Vector2(0.3, 0.3))
	sp.add_anchor(Vector2(4, 1), Vector2(0.3, -0.3), Vector2.ZERO)
	sp.add_anchor(Vector2(0, 1))
	assert_true(RingRefit.crossing_segments(sp, 1024.0).has(0))
	assert_true(RingRefit.is_simple_ring(RingRefit.sample_ring(RingRefit.untangle(sp, ring, 1024.0))))


func test_untangle_refuses_anchors_that_are_not_ring_points() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		sp.add_anchor(p)
	assert_null(RingRefit.untangle(sp, PackedVector2Array([Vector2(1, 1), Vector2(2, 1), Vector2(2, 2)])))


# --- helpers ------------------------------------------------------------------------

func _circle_ring(center: Vector2, radius: float, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in steps:
		var a := TAU * float(i) / float(steps)
		out.append(center + Vector2(cos(a), sin(a)) * radius)
	return out


# --- Layer Border support (.claude/docs/LAYER_BORDERS.md) ---------------------------

func test_snap_anchors_at_a_hundredth_keeps_two_decimals() -> void:
	var sp := RingRefit.straight_subpath(PackedVector2Array([
		Vector2(0.063, 0.0), Vector2(4.0, 0.061), Vector2(2.0, 3.0)]))
	var out := RingRefit.snap_anchors(sp, 100.0)
	assert_eq(out.anchors[0], Vector2(0.06, 0.0))
	assert_eq(out.anchors[1], Vector2(4.0, 0.06))
	# ...while the default is still exactly the 0.1 grid.
	assert_eq(RingRefit.snap_anchors(sp).anchors[0], Vector2(0.1, 0.0))


func test_densify_caps_every_side_without_moving_the_corners() -> void:
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)])
	var dense := RingRefit.densify(ring, 0.25)
	for i in dense.size():
		assert_lt(dense[i].distance_to(dense[(i + 1) % dense.size()]), 0.2501)
	for p in ring:
		assert_true(dense.has(p))


func test_mint_straight_eps_is_a_parameter() -> void:
	# A cubic bowed 0.01 off its chord: straight at the default 0.02, curved at a tighter epsilon.
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0.33, 0.01))
	sp.add_anchor(Vector2(1, 0), Vector2(-0.33, 0.01), Vector2.ZERO)
	sp.add_anchor(Vector2(0.5, 1))
	var doc := AssetDocument.new()
	var loose := RingRefit.mint_loop(doc, sp, 0)
	assert_false(doc.edges.get_edge(doc.edges.find_between(int(loose[0]), int(loose[1]))).is_curved())
	var tight := RingRefit.mint_loop(doc, sp, 0, 0.005)
	assert_true(doc.edges.get_edge(doc.edges.find_between(int(tight[0]), int(tight[1]))).is_curved())


## Anchors that are ring points but NOT in ring order would lap the ring: `_straighten` walked almost
## the whole ring for every bad segment, each pass multiplying the anchor count, and Subtract Z on
## maga5.5_grid never returned (2026-09-24). Such a fit is refused -- the caller falls back to the
## flat ring -- and promptly.
func test_untangle_refuses_anchors_out_of_ring_order_instead_of_lapping() -> void:
	var ring := PackedVector2Array()
	for i in 12:
		var a := TAU * float(i) / 12.0
		ring.append(Vector2(cos(a), sin(a)) * 3.0)
	var sp := SvgSubpath.new()
	sp.closed = true
	for k in [0, 6, 3, 9]:  # every one a ring point, visited back and forth
		sp.add_anchor(ring[k])
	var t0 := Time.get_ticks_msec()
	assert_null(RingRefit.untangle(sp, ring))
	assert_lt(Time.get_ticks_msec() - t0, 500)
