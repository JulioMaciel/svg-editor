extends "res://tests/framework/test_case.gd"
## OutlineStyle: plain fields + JSON round-trip.


func test_json_round_trip() -> void:
	var s := OutlineStyle.new(3, "Outline", Color(0.2, 0.2, 0.2, 1.0), 4)
	var d := s.to_json()
	var s2 := OutlineStyle.from_json(d)
	assert_eq(s2.id, 3)
	assert_eq(s2.name, "Outline")
	assert_eq(s2.color, Color(0.2, 0.2, 0.2, 1.0))
	assert_eq(s2.width, 4)


func test_gradient_stops_default_empty_and_omitted_from_json() -> void:
	var s := OutlineStyle.new(3, "Outline", Color.BLACK, 2)
	assert_empty(s.gradient_stops)
	assert_false(s.to_json().has("gradient_stops"))


func test_gradient_stops_round_trip() -> void:
	var s := OutlineStyle.new(3, "Outline", Color.BLACK, 2)
	s.gradient_stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	var d := s.to_json()
	assert_true(d.has("gradient_stops"))
	var s2 := OutlineStyle.from_json(d)
	assert_eq(s2.gradient_stops.size(), 2)
	assert_eq(s2.gradient_stops[0].color, Color.RED)
	assert_eq(s2.gradient_stops[1].color, Color.BLUE)


func test_gradient_tip_fade_default_false_and_omitted_from_json() -> void:
	var s := OutlineStyle.new(3, "Outline", Color.BLACK, 2)
	assert_false(s.gradient_tip_fade)
	assert_false(s.to_json().has("gradient_tip_fade"))


func test_gradient_tip_fade_round_trip() -> void:
	var s := OutlineStyle.new(3, "Outline", Color.BLACK, 2)
	s.gradient_tip_fade = true
	var d := s.to_json()
	assert_true(d.has("gradient_tip_fade"))
	var s2 := OutlineStyle.from_json(d)
	assert_true(s2.gradient_tip_fade)


func test_from_json_defaults_on_missing_fields() -> void:
	var s := OutlineStyle.from_json({})
	assert_eq(s.id, 0)
	assert_eq(s.name, "")
	assert_eq(s.width, 0.1)
	assert_eq(s.roughness, 0.0)
	assert_eq(s.bowing, 0.0)
	assert_eq(s.sketch_passes, 1)
	assert_false(s.is_sketchy())
	assert_eq(s.dash_length, 0.0)
	assert_eq(s.dash_gap, 0.0)
	assert_eq(s.cap, StrokeRibbon.Cap.ROUND)
	assert_eq(s.join, StrokeRibbon.Join.ROUND)
	assert_eq(s.line_count, 1)
	assert_eq(s.line_gap, 0.0)
	assert_false(s.is_dashed())
	assert_false(s.is_multi_line())


func test_sketch_fields_round_trip() -> void:
	var s := OutlineStyle.new(3, "Sketchy", Color.BLACK, 2, 0.4, 0.2, 2)
	assert_true(s.is_sketchy())
	var d := s.to_json()
	var s2 := OutlineStyle.from_json(d)
	assert_eq(s2.roughness, 0.4)
	assert_eq(s2.bowing, 0.2)
	assert_eq(s2.sketch_passes, 2)


func test_default_sketch_fields_omitted_from_json() -> void:
	var s := OutlineStyle.new(3, "Outline", Color.BLACK, 2)
	var d := s.to_json()
	assert_false(d.has("roughness"))
	assert_false(d.has("bowing"))
	assert_false(d.has("sketch_passes"))
	assert_false(d.has("dash_length"))
	assert_false(d.has("dash_gap"))
	assert_false(d.has("cap"))
	assert_false(d.has("join"))
	assert_false(d.has("line_count"))
	assert_false(d.has("line_gap"))


func test_dash_cap_join_lines_round_trip() -> void:
	var s := OutlineStyle.new(3, "Fence", Color.BLACK, 2, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	assert_true(s.is_dashed())
	assert_true(s.is_multi_line())
	var d := s.to_json()
	assert_eq(d["dash_length"], 4.0)
	assert_eq(d["dash_gap"], 2.0)
	assert_eq(d["cap"], StrokeRibbon.Cap.SQUARE)
	assert_eq(d["join"], StrokeRibbon.Join.MITER)
	assert_eq(d["line_count"], 2)
	assert_eq(d["line_gap"], 3.0)
	var s2 := OutlineStyle.from_json(d)
	assert_eq(s2.dash_length, 4.0)
	assert_eq(s2.dash_gap, 2.0)
	assert_eq(s2.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(s2.join, StrokeRibbon.Join.MITER)
	assert_eq(s2.line_count, 2)
	assert_eq(s2.line_gap, 3.0)
