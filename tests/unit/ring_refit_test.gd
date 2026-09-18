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


# --- helpers ------------------------------------------------------------------------

func _circle_ring(center: Vector2, radius: float, steps: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in steps:
		var a := TAU * float(i) / float(steps)
		out.append(center + Vector2(cos(a), sin(a)) * radius)
	return out
