extends "res://tests/framework/test_case.gd"
## EdgeData: curve JSON round-trip, abs_controls for quad+cubic, sample endpoints,
## subdivide rejoining, svg_tail strings.


func test_straight_json_round_trip_omits_curve_keys() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	var d := e.to_json()
	assert_false(d.has("curve"))
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.curve, EdgeData.CurveKind.STRAIGHT)
	assert_false(e2.is_curved())


func test_outline_hidden_defaults_false_and_is_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	assert_false(e.outline_hidden)
	assert_false(e.to_json().has("outline_hidden"))


func test_outline_hidden_round_trips() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	e.outline_hidden = true
	var d := e.to_json()
	assert_eq(d["outline_hidden"], true)
	var e2 := EdgeData.from_json(d)
	assert_true(e2.outline_hidden)


func test_gradient_defaults_null_and_is_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	assert_null(e.gradient)
	assert_false(e.to_json().has("gradient"))


func test_gradient_round_trips() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	e.gradient = eg
	var d := e.to_json()
	assert_true(d.has("gradient"))
	var e2 := EdgeData.from_json(d)
	assert_not_null(e2.gradient)
	assert_eq(e2.gradient.stops.size(), 2)
	assert_eq(e2.gradient.stops[0].color, Color.RED)
	assert_eq(e2.gradient.stops[1].color, Color.BLUE)


func test_gradient_axis_straight_horizontal_is_vertical_at_midpoint() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 2.0)  # width 2.0
	var axis := e.gradient_axis(Vector2(0, 0), Vector2(10, 0))
	assert_eq(axis.size(), 2)
	# perpendicular to a horizontal line -> vertical axis, centered at the midpoint (5,0)
	assert_eq(axis[0], Vector2(5, -1))
	assert_eq(axis[1], Vector2(5, 1))


func test_gradient_axis_straight_vertical_is_horizontal_at_midpoint() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 2.0)
	var axis := e.gradient_axis(Vector2(0, 0), Vector2(0, 10))
	assert_eq(axis.size(), 2)
	# perpendicular to a vertical line -> horizontal axis, centered at the midpoint (0,5)
	var xs := [axis[0].x, axis[1].x]
	xs.sort()
	assert_eq(xs, [-1.0, 1.0])
	assert_eq(axis[0].y, 5.0)
	assert_eq(axis[1].y, 5.0)


func test_gradient_axis_length_matches_width() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 0.4)
	var axis := e.gradient_axis(Vector2(0, 0), Vector2(10, 0))
	assert_lt(absf(axis[0].distance_to(axis[1]) - 0.4), 0.0001)


func test_gradient_axis_degenerate_edge_falls_back_to_horizontal() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 2.0)
	var axis := e.gradient_axis(Vector2(3, 3), Vector2(3, 3))
	assert_eq(axis[0], Vector2(2, 3))
	assert_eq(axis[1], Vector2(4, 3))


func test_gradient_axis_quad_centered_near_curve_midpoint() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1.0)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)  # bows the curve upward
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var axis := e.gradient_axis(pa, pb)
	var curve_mid := e.sample(pa, pb, 512)[256]  # t≈0.5
	var axis_mid := (axis[0] + axis[1]) * 0.5
	assert_lt(axis_mid.distance_to(curve_mid), 0.05)
	assert_lt(absf(axis[0].distance_to(axis[1]) - 1.0), 0.0001)


func test_gradient_axis_cubic_perpendicular_to_local_tangent() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1.0)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 6)
	e.cp2 = Vector2(-2, -6)
	var pa := Vector2(0, 0)
	var pb := Vector2(10, 0)
	var axis := e.gradient_axis(pa, pb)
	# tangent at the curve's midpoint, independently derived via sample() (public API) instead of
	# reaching into the private _tangent_at_mid helper
	var pts := e.sample(pa, pb, 1000)
	var mid_i := pts.size() / 2
	var tangent := (pts[mid_i + 1] - pts[mid_i - 1]).normalized()
	var axis_dir := (axis[1] - axis[0]).normalized()
	# axis must be perpendicular to the curve's own local tangent at its midpoint
	assert_lt(absf(tangent.dot(axis_dir)), 0.01)


func test_sketch_fields_default_to_solid_and_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	assert_eq(e.roughness, 0.0)
	assert_eq(e.bowing, 0.0)
	assert_eq(e.sketch_passes, 1)
	assert_false(e.is_sketchy())
	var d := e.to_json()
	assert_false(d.has("roughness"))
	assert_false(d.has("bowing"))
	assert_false(d.has("sketch_passes"))


func test_outline_extras_default_and_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	assert_eq(e.dash_length, 0.0)
	assert_eq(e.dash_gap, 0.0)
	assert_eq(e.cap, StrokeRibbon.Cap.ROUND)
	assert_eq(e.join, StrokeRibbon.Join.ROUND)
	assert_eq(e.line_count, 1)
	assert_eq(e.line_gap, 0.0)
	assert_false(e.is_dashed())
	assert_false(e.is_multi_line())
	var d := e.to_json()
	assert_false(d.has("dash_length"))
	assert_false(d.has("dash_gap"))
	assert_false(d.has("cap"))
	assert_false(d.has("join"))
	assert_false(d.has("line_count"))
	assert_false(d.has("line_gap"))
	# regression: an edge with no extra fields set exports byte-identical to before
	assert_eq(d, {"a": 1, "b": 2, "layer": 0, "stroke": Color.RED.to_html(true), "width": 1.0})


func test_outline_extras_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	assert_true(e.is_dashed())
	assert_true(e.is_multi_line())
	var d := e.to_json()
	assert_eq(d["dash_length"], 4.0)
	assert_eq(d["dash_gap"], 2.0)
	assert_eq(d["cap"], StrokeRibbon.Cap.SQUARE)
	assert_eq(d["join"], StrokeRibbon.Join.MITER)
	assert_eq(d["line_count"], 2)
	assert_eq(d["line_gap"], 3.0)
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.dash_length, 4.0)
	assert_eq(e2.dash_gap, 2.0)
	assert_eq(e2.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e2.join, StrokeRibbon.Join.MITER)
	assert_eq(e2.line_count, 2)
	assert_eq(e2.line_gap, 3.0)


func test_sketch_fields_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1, 0.3, 0.1, 2)
	assert_true(e.is_sketchy())
	var d := e.to_json()
	assert_eq(d["roughness"], 0.3)
	assert_eq(d["bowing"], 0.1)
	assert_eq(d["sketch_passes"], 2)
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.roughness, 0.3)
	assert_eq(e2.bowing, 0.1)
	assert_eq(e2.sketch_passes, 2)


func test_quad_json_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	e.set_control_from_world(Vector2(0, 0), Vector2(10, 0), 0, Vector2(5, 3))
	var d := e.to_json()
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.curve, EdgeData.CurveKind.QUAD)
	assert_eq(e2.cp1, e.cp1)


func test_cubic_json_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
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
