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


func test_style_defaults_to_unlinked_and_is_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	assert_eq(e.style, -1)
	assert_false(e.to_json().has("style"))


func test_linked_style_round_trips() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1, 7)
	var d := e.to_json()
	assert_eq(d["style"], 7)
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.style, 7)


func test_from_json_defaults_style_to_unlinked() -> void:
	var e := EdgeData.from_json({"a": 1, "b": 2})
	assert_eq(e.style, -1)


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


func test_mirror_of_defaults_to_unlinked_and_is_omitted_from_json() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	assert_eq(e.mirror_of, -1)
	assert_false(e.to_json().has("mirror_of"))


func test_mirror_of_round_trips() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1)
	e.mirror_of = 7
	var d := e.to_json()
	assert_eq(d["mirror_of"], 7)
	var e2 := EdgeData.from_json(d)
	assert_eq(e2.mirror_of, 7)


func test_from_json_defaults_mirror_of_to_unlinked() -> void:
	var e := EdgeData.from_json({"a": 1, "b": 2})
	assert_eq(e.mirror_of, -1)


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
	# regression: an edge with only style/no new fields set exports byte-identical to before
	assert_eq(d, {"a": 1, "b": 2, "layer": 0, "stroke": Color.RED.to_html(true), "width": 1})


func test_outline_extras_round_trip() -> void:
	var e := EdgeData.new(1, 2, 0, Color.RED, 1, -1, 0.0, 0.0, 1,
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
	var e := EdgeData.new(1, 2, 0, Color.RED, 1, -1, 0.3, 0.1, 2)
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
