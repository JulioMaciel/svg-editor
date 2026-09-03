extends "res://tests/framework/test_case.gd"
## EdgeData: curve JSON round-trip, abs_controls for quad+cubic, sample endpoints,
## subdivide rejoining, svg_tail strings.


func test_straight_json_round_trip_omits_curve_keys() -> void:
	var e := EdgeData.new(1, 2, 0)
	var d := e.to_json()
	assert_false(d.has("curve"))
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.curve, EdgeData.CurveKind.STRAIGHT)
	assert_false(e2.is_curved())


func test_hidden_defaults_false_and_is_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0)
	assert_false(e.hidden)
	assert_false(e.to_json().has("hidden"))


func test_hidden_round_trips() -> void:
	var e := EdgeData.new(1, 2, 0)
	e.hidden = true
	var d := e.to_json()
	assert_eq(d["hidden"], true)
	var e2 := EdgeData.from_json(d)
	assert_true(e2.hidden)


func test_name_defaults_empty_and_is_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0)
	assert_eq(e.name, "")
	assert_false(e.to_json().has("name"))


func test_name_round_trips() -> void:
	var e := EdgeData.new(1, 2, 0)
	e.name = "Border"
	var d := e.to_json()
	assert_eq(d["name"], "Border")
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.name, "Border")


## Regression: an edge with no curve/hidden/name set round-trips to exactly its structural fields
## -- no stray stroke/width/dash/cap/join/gradient keys survive.
func test_plain_edge_json_is_just_structural_fields() -> void:
	var e := EdgeData.new(1, 2, 0)
	var d := e.to_json()
	assert_eq(d, {"a": 1, "b": 2, "layer": 0})


func test_quad_json_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0)
	e.set_control_from_world(Vector2(0, 0), Vector2(10, 0), 0, Vector2(5, 3))
	var d := e.to_json()
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.curve, EdgeData.CurveKind.QUAD)
	assert_eq(e2.cp1, e.cp1)


func test_cubic_json_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0)
	e.set_control_from_world(Vector2(0, 0), Vector2(10, 0), 0, Vector2(2, 4))
	e.set_control_from_world(Vector2(0, 0), Vector2(10, 0), 1, Vector2(8, -4))
	var d := e.to_json()
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(e2.cp1, e.cp1)
	assert_eq(e2.cp2, e.cp2)


func test_abs_controls_quad_offset_from_midpoint() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 3)
	var controls := e.abs_controls(Vector2(0, 0), Vector2(10, 0))
	assert_eq(controls.size(), 1)
	assert_eq(controls[0], Vector2(5, 3))


func test_abs_controls_cubic_offset_from_endpoints() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 4)
	e.cp2 = Vector2(-2, -4)
	var controls := e.abs_controls(Vector2(0, 0), Vector2(10, 0))
	assert_eq(controls.size(), 2)
	assert_eq(controls[0], Vector2(2, 4))
	assert_eq(controls[1], Vector2(8, -4))


func test_sample_hits_both_endpoints() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 5)
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var pts := e.sample(pa, pb, 8)
	assert_eq(pts[0], pa)
	assert_eq(pts[pts.size() - 1], pb)
	assert_gt(pts.size(), 2)


func test_straight_sample_is_just_endpoints() -> void:
	var e := EdgeData.new()
	var pts := e.sample(Vector2(0, 0), Vector2(10, 0), 8)
	assert_eq(pts.size(), 2)


func test_subdivide_quad_halves_rejoin_original_split_point() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var full := e.sample(pa, pb, 512)
	var mid_t := 0.4
	var result := e.subdivide(pa, pb, mid_t)
	var split: Vector2 = result["split"]
	# the split point should lie on the original curve near t=0.4
	var nearest := INF
	for p in full:
		nearest = minf(nearest, p.distance_to(split))
	assert_lt(nearest, 0.01)


func test_subdivide_cubic_halves_rejoin_original_split_point() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 6)
	e.cp2 = Vector2(-2, -6)
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var full := e.sample(pa, pb, 64)
	var result := e.subdivide(pa, pb, 0.5)
	var split: Vector2 = result["split"]
	var nearest := INF
	for p in full:
		nearest = minf(nearest, p.distance_to(split))
	assert_lt(nearest, 0.05)


func test_subdivide_straight_splits_at_midpoint() -> void:
	var e := EdgeData.new()
	var result := e.subdivide(Vector2(0, 0), Vector2(10, 0), 0.5)
	assert_eq(result["split"], Vector2(5, 0))
	assert_eq(int(result["curve_a"]["curve"]), EdgeData.CurveKind.STRAIGHT)


func test_nearest_t_straight_projects_onto_chord() -> void:
	var e := EdgeData.new()
	assert_eq(e.nearest_t(Vector2(0, 0), Vector2(10, 0), Vector2(3, 5)), 0.3)
	assert_eq(e.nearest_t(Vector2(0, 0), Vector2(10, 0), Vector2(-5, 0)), 0.0)  # clamped
	assert_eq(e.nearest_t(Vector2(0, 0), Vector2(10, 0), Vector2(15, 0)), 1.0)  # clamped


func test_nearest_t_curved_finds_closest_sample() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var t := e.nearest_t(pa, pb, Vector2(5, 1.5), 64)  # the curve's actual t=0.5 point
	assert_lt(absf(t - 0.5), 0.05)


func test_cycle_kind_wraps_through_all_three() -> void:
	var e := EdgeData.new()
	assert_eq(e.curve, EdgeData.CurveKind.STRAIGHT)
	e.cycle_kind()
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)
	e.cycle_kind()
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	e.cycle_kind()
	assert_eq(e.curve, EdgeData.CurveKind.STRAIGHT)


func test_svg_tail_straight_is_line_command() -> void:
	var e := EdgeData.new()
	assert_eq(e.svg_tail(Vector2(0, 0), Vector2(10, 0), 16.0), "L 160,0")


func test_svg_tail_quad_is_q_command() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 2)
	assert_eq(e.svg_tail(Vector2(0, 0), Vector2(2, 0), 1.0), "Q 1,2 2,0")


func test_svg_tail_cubic_is_c_command() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, 1)
	e.cp2 = Vector2(-1, -1)
	assert_eq(e.svg_tail(Vector2(0, 0), Vector2(2, 0), 1.0), "C 1,1 1,-1 2,0")


func test_oriented_svg_tail_from_a_matches_svg_tail() -> void:
	var e := EdgeData.new(1, 2)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var pa := Vector2(0, 0)
	var pb := Vector2(2, 0)
	assert_eq(e.oriented_svg_tail(1, pa, pb, 1.0), e.svg_tail(pa, pb, 1.0))


func test_oriented_svg_tail_quad_from_b_keeps_control_flips_destination() -> void:
	var e := EdgeData.new(1, 2)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var pa := Vector2(0, 0)
	var pb := Vector2(2, 0)
	assert_eq(e.oriented_svg_tail(2, pa, pb, 1.0), "Q 1,1 0,0")


func test_oriented_svg_tail_cubic_from_b_swaps_handle_order() -> void:
	var e := EdgeData.new(1, 2)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(0, 1)   # abs = a + cp1 = (0,1)
	e.cp2 = Vector2(0, -1)  # abs = b + cp2 = (2,-1)
	var pa := Vector2(0, 0)
	var pb := Vector2(2, 0)
	assert_eq(e.oriented_svg_tail(2, pa, pb, 1.0), "C 2,-1 0,1 0,0")


## --- Multi-handle extras -------------------------------------------------------------------


func test_effective_cp_is_primary_when_no_extras() -> void:
	var e := EdgeData.new()
	e.cp1 = Vector2(1, 2)
	e.cp2 = Vector2(3, 4)
	assert_eq(e.effective_cp1(), Vector2(1, 2))
	assert_eq(e.effective_cp2(), Vector2(3, 4))


func test_effective_cp_averages_primary_and_extras() -> void:
	var e := EdgeData.new()
	e.cp1 = Vector2(0, 0)
	e.extra_cp1.append(Vector2(3, 0))
	assert_eq(e.effective_cp1(), Vector2(1.5, 0))
	e.extra_cp1.append(Vector2(0, 6))
	assert_eq(e.effective_cp1(), Vector2(1, 2))


func test_quad_multi_handle_curve_matches_single_handle_at_average() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var multi := EdgeData.new()
	multi.curve = EdgeData.CurveKind.QUAD
	multi.cp1 = Vector2(0, 8)  # "orange" alone
	multi.extra_cp1.append(Vector2(0, 2))  # "red" alone (pink handle in the reference image)
	var solo := EdgeData.new()
	solo.curve = EdgeData.CurveKind.QUAD
	solo.cp1 = (Vector2(0, 8) + Vector2(0, 2)) / 2.0  # the "green" averaged curve
	assert_eq(multi.abs_controls(pa, pb), solo.abs_controls(pa, pb))
	assert_eq(multi.sample(pa, pb, 16), solo.sample(pa, pb, 16))
	assert_eq(multi.svg_tail(pa, pb, 10.0), solo.svg_tail(pa, pb, 10.0))


func test_cubic_multi_handle_curve_matches_single_handle_at_average() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var multi := EdgeData.new()
	multi.curve = EdgeData.CurveKind.CUBIC
	multi.cp1 = Vector2(2, 6)
	multi.cp2 = Vector2(-2, -6)
	multi.extra_cp1.append(Vector2(2, 2))
	multi.extra_cp2.append(Vector2(-2, 0))
	var solo := EdgeData.new()
	solo.curve = EdgeData.CurveKind.CUBIC
	solo.cp1 = (Vector2(2, 6) + Vector2(2, 2)) / 2.0
	solo.cp2 = (Vector2(-2, -6) + Vector2(-2, 0)) / 2.0
	assert_eq(multi.abs_controls(pa, pb), solo.abs_controls(pa, pb))
	assert_eq(multi.svg_tail(pa, pb, 10.0), solo.svg_tail(pa, pb, 10.0))


func test_handle_points_lists_primary_then_extras_per_slot() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(0, 1)
	e.cp2 = Vector2(0, -1)
	e.extra_cp1.append(Vector2(0, 3))
	e.extra_cp2.append(Vector2(0, -3))
	e.extra_cp2.append(Vector2(0, -5))
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var pts := e.handle_points(pa, pb)
	# order: primary cp1, extra_cp1[0], primary cp2, extra_cp2[0], extra_cp2[1]
	assert_eq(pts.size(), 5)
	assert_eq(pts[0], Vector2(0, 1))
	assert_eq(pts[1], Vector2(0, 3))
	assert_eq(pts[2], Vector2(10, -1))
	assert_eq(pts[3], Vector2(10, -3))
	assert_eq(pts[4], Vector2(10, -5))
	assert_false(e.handle_is_extra(0))
	assert_true(e.handle_is_extra(1))
	assert_false(e.handle_is_extra(2))
	assert_true(e.handle_is_extra(3))
	assert_true(e.handle_is_extra(4))


func test_add_extra_handle_returns_matching_flat_index() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var idx1 := e.add_extra_handle(0, pa, pb, Vector2(0, 3))
	assert_eq(idx1, 1)  # right after primary cp1 (index 0)
	var idx2 := e.add_extra_handle(1, pa, pb, Vector2(10, -3))
	assert_eq(idx2, 3)  # primary cp1, extra cp1, primary cp2, then this one
	var pts := e.handle_points(pa, pb)
	assert_eq(pts[idx1], Vector2(0, 3))
	assert_eq(pts[idx2], Vector2(10, -3))


func test_add_extra_handle_noop_on_straight_edge() -> void:
	var e := EdgeData.new()
	var idx := e.add_extra_handle(0, Vector2(0, 0), Vector2(10, 0), Vector2(5, 3))
	assert_eq(idx, -1)
	assert_empty(e.extra_cp1)


func test_add_extra_handle_slot1_noop_when_not_cubic() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	var idx := e.add_extra_handle(1, Vector2(0, 0), Vector2(10, 0), Vector2(5, 3))
	assert_eq(idx, -1)
	assert_empty(e.extra_cp2)


func test_set_control_from_world_writes_extra_handle_offset() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.extra_cp1.append(Vector2.ZERO)
	e.set_control_from_world(Vector2(0, 0), Vector2(10, 0), 1, Vector2(5, 4))
	assert_eq(e.extra_cp1[0], Vector2(0, 4))


func test_remove_extra_handle_drops_just_that_one() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	e.extra_cp1.append(Vector2(0, 2))
	e.extra_cp1.append(Vector2(0, 3))
	e.remove_extra_handle(1)  # first extra
	assert_eq(e.extra_cp1.size(), 1)
	assert_eq(e.extra_cp1[0], Vector2(0, 3))


func test_remove_extra_handle_noop_on_primary() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	e.extra_cp1.append(Vector2(0, 2))
	e.remove_extra_handle(0)  # the primary, index 0
	assert_eq(e.cp1, Vector2(0, 1))
	assert_eq(e.extra_cp1.size(), 1)


func test_extra_handles_omitted_from_json_when_empty() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var d := e.to_json()
	assert_false(d.has("extra_cp1"))
	assert_false(d.has("extra_cp2"))


func test_extra_handles_round_trip_through_json() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, 1)
	e.cp2 = Vector2(-1, -1)
	e.extra_cp1.append(Vector2(2, 2))
	e.extra_cp2.append(Vector2(-2, -2))
	e.extra_cp2.append(Vector2(-3, -3))
	var d := e.to_json()
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.extra_cp1, e.extra_cp1)
	assert_eq(e2.extra_cp2, e.extra_cp2)


func test_handle_anchors_match_each_handles_own_slot() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(0, 1)
	e.cp2 = Vector2(0, -1)
	e.extra_cp1.append(Vector2(0, 3))
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var anchors := e.handle_anchors(pa, pb)
	assert_eq(anchors[0], pa)  # primary cp1
	assert_eq(anchors[1], pa)  # extra cp1, same slot
	assert_eq(anchors[2], pb)  # primary cp2


func test_subdivide_drops_extra_handles_on_both_halves() -> void:
	# insert_vertex_on_edge always rebuilds fresh EdgeData for each half from subdivide()'s dict,
	# which only ever carries {curve, cp1, cp2} -- extras are a deliberate, documented simplification.
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)
	e.extra_cp1.append(Vector2(0, 2))
	var result := e.subdivide(Vector2(0, 0), Vector2(10, 0), 0.5)
	assert_false(result["curve_a"].has("extra_cp1"))
	assert_false(result["curve_b"].has("extra_cp1"))


# --- set_kind_converted -----------------------------------------------------------------------

func test_set_kind_converted_returns_false_and_mutates_nothing_when_already_that_kind() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)
	e.extra_cp1.append(Vector2(0, 2))
	assert_false(e.set_kind_converted(Vector2(0, 0), Vector2(10, 0), EdgeData.CurveKind.QUAD))
	assert_eq(e.cp1, Vector2(0, 6))
	assert_size(e.extra_cp1, 1)  # extras survive a no-op; only a real conversion clears them


## QUAD -> CUBIC is an exact degree elevation, so every sampled point must be unchanged.
func test_set_kind_converted_quad_to_cubic_is_exact() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(2, 6)
	var before := e.sample(pa, pb, 16)
	assert_true(e.set_kind_converted(pa, pb, EdgeData.CurveKind.CUBIC))
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	var after := e.sample(pa, pb, 16)
	assert_eq(after.size(), before.size())
	for i in before.size():
		assert_lt(before[i].distance_to(after[i]), 0.0001)


## The elevation must fold the extras' blended contribution in before dropping them, not just
## elevate the bare primary cp1 -- otherwise a multi-handle quad visibly snaps back on conversion.
func test_set_kind_converted_quad_to_cubic_uses_blended_control() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 8)
	e.extra_cp1.append(Vector2(0, 0))  # blended control is the mean: (0, 4)
	var before := e.sample(pa, pb, 16)
	assert_true(e.set_kind_converted(pa, pb, EdgeData.CurveKind.CUBIC))
	assert_empty(e.extra_cp1)
	var after := e.sample(pa, pb, 16)
	for i in before.size():
		assert_lt(before[i].distance_to(after[i]), 0.0001)


## CUBIC -> QUAD is a least-squares degree reduction: necessarily lossy (a quadratic cannot be an
## S-curve), but the fitted curve must stay close for an ordinary single-lobe bow. Worst observed
## deviation on this 4-deep bow across a 10-wide chord is ~0.38 cells, out near t=0.25/0.75; the
## midpoint itself is matched exactly (see the round-trip test below for the lossless direction).
func test_set_kind_converted_cubic_to_quad_stays_close() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 4)
	e.cp2 = Vector2(-2, 4)
	var before := e.sample(pa, pb, 16)
	assert_true(e.set_kind_converted(pa, pb, EdgeData.CurveKind.QUAD))
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)
	assert_eq(e.cp2, Vector2.ZERO)
	var after := e.sample(pa, pb, 16)
	for i in before.size():
		assert_lt(before[i].distance_to(after[i]), 0.4)
	# The reduction is exact at the curve's own midpoint, which is what makes it read as "the same
	# bow" rather than a different one.
	assert_lt(before[8].distance_to(after[8]), 0.0001)


## Round-tripping through the exact direction must be lossless: elevate then reduce lands back on
## the original quadratic control point.
func test_set_kind_converted_quad_cubic_quad_round_trips() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1.5, 5)
	e.set_kind_converted(pa, pb, EdgeData.CurveKind.CUBIC)
	e.set_kind_converted(pa, pb, EdgeData.CurveKind.QUAD)
	assert_lt(e.cp1.distance_to(Vector2(1.5, 5)), 0.0001)


## STRAIGHT -> CUBIC puts the two handles on the 1/3 and 2/3 chord points -- NOT on the vertices
## (Vector2.ZERO offsets), where they'd be unpickable -- and the curve stays a straight line.
func test_set_kind_converted_straight_to_cubic_uses_third_chord_handles() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(9, 0)
	var e := EdgeData.new()
	assert_true(e.set_kind_converted(pa, pb, EdgeData.CurveKind.CUBIC))
	var pts := e.handle_points(pa, pb)
	assert_eq(pts.size(), 2)
	assert_eq(pts[0], Vector2(3, 0))
	assert_eq(pts[1], Vector2(6, 0))
	for p in e.sample(pa, pb, 16):
		assert_lt(absf(p.y), 0.0001)  # still perfectly straight


func test_set_kind_converted_straight_to_quad_leaves_handle_on_the_midpoint() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	assert_true(e.set_kind_converted(pa, pb, EdgeData.CurveKind.QUAD))
	assert_eq(e.cp1, Vector2.ZERO)
	assert_eq(e.handle_points(pa, pb)[0], Vector2(5, 0))


func test_set_kind_converted_to_straight_zeroes_both_controls() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 4)
	e.cp2 = Vector2(-2, 4)
	assert_true(e.set_kind_converted(Vector2(0, 0), Vector2(10, 0), EdgeData.CurveKind.STRAIGHT))
	assert_eq(e.curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(e.cp1, Vector2.ZERO)
	assert_eq(e.cp2, Vector2.ZERO)


## Every conversion clears extras: an extra is an offset from its slot's anchor, and each
## conversion moves that anchor, so carrying one over would silently relocate it.
func test_set_kind_converted_clears_extra_handles() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 4)
	e.cp2 = Vector2(-2, 4)
	e.extra_cp1.append(Vector2(1, 1))
	e.extra_cp2.append(Vector2(-1, 1))
	assert_true(e.set_kind_converted(pa, pb, EdgeData.CurveKind.QUAD))
	assert_empty(e.extra_cp1)
	assert_empty(e.extra_cp2)


# --- mirror_slot (the Curve panel's "Mirror Ends" action) --------------------------------------

## Only the along-chord component flips; the perpendicular one is copied as-is, so the edge ends up
## symmetric about its own middle rather than S-curved.
func test_mirror_slot_copies_slot0_onto_slot1_reflected() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, -4)
	e.cp2 = Vector2(-1, 1)  # whatever was there is replaced
	assert_true(e.mirror_slot(pa, pb, 0))
	assert_eq(e.cp2, Vector2(-3, -4))
	# both handles now sit the same distance in from their own endpoint, at the same height
	var pts := e.handle_points(pa, pb)
	assert_eq(pts[0], Vector2(3, -4))
	assert_eq(pts[1], Vector2(7, -4))


func test_mirror_slot_copies_slot1_onto_slot0() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(9, 9)
	e.cp2 = Vector2(-3, -4)
	assert_true(e.mirror_slot(Vector2(0, 0), Vector2(10, 0), 1))
	assert_eq(e.cp1, Vector2(3, -4))


## The mirrored curve must actually be symmetric: sampling it forwards and backwards gives the same
## point set. Uses a diagonal chord so the reflection can't accidentally pass by axis alignment.
func test_mirror_slot_makes_the_curve_symmetric_on_a_diagonal_chord() -> void:
	var pa := Vector2(0, 0)
	var pb := Vector2(6, 6)
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, -1)
	assert_true(e.mirror_slot(pa, pb, 0))
	var pts := e.sample(pa, pb, 16)
	var mid := (pa + pb) * 0.5
	for i in pts.size():
		# point i and its mirror across the chord's perpendicular bisector must coincide
		var j := pts.size() - 1 - i
		var reflected := pts[j] - (pb - pa).normalized() * ((pts[j] - mid).dot((pb - pa).normalized()) * 2.0)
		assert_lt(pts[i].distance_to(reflected), 0.0001)


func test_mirror_slot_carries_extra_handles_across_replacing_the_targets() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, -4)
	e.extra_cp1.append(Vector2(1, -2))
	e.extra_cp2.append(Vector2(5, 5))  # stale, replaced wholesale
	e.extra_cp2.append(Vector2(6, 6))
	assert_true(e.mirror_slot(Vector2(0, 0), Vector2(10, 0), 0))
	assert_eq(e.extra_cp2, [Vector2(-1, -2)] as Array[Vector2])


func test_mirror_slot_refuses_non_cubic_and_degenerate_chords() -> void:
	var quad := EdgeData.new()
	quad.curve = EdgeData.CurveKind.QUAD
	quad.cp1 = Vector2(0, 4)
	assert_false(quad.mirror_slot(Vector2(0, 0), Vector2(10, 0), 0))
	assert_eq(quad.cp2, Vector2.ZERO)
	var straight := EdgeData.new()
	assert_false(straight.mirror_slot(Vector2(0, 0), Vector2(10, 0), 0))
	var cubic := EdgeData.new()
	cubic.curve = EdgeData.CurveKind.CUBIC
	assert_false(cubic.mirror_slot(Vector2(3, 3), Vector2(3, 3), 0))


func test_handle_slot_maps_flat_index_to_its_slot() -> void:
	var e := EdgeData.new()
	e.curve = EdgeData.CurveKind.CUBIC
	e.extra_cp1.append(Vector2(1, 1))
	assert_eq(e.handle_slot(0), 0)  # primary cp1
	assert_eq(e.handle_slot(1), 0)  # its extra, same slot
	assert_eq(e.handle_slot(2), 1)  # primary cp2
	assert_eq(e.handle_slot(99), 0)  # out of range falls back to the always-present slot 0
