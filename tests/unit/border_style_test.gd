extends "res://tests/framework/test_case.gd"
## BorderStyle: plain fields + JSON round-trip.


func test_json_round_trip() -> void:
	var s := BorderStyle.new(3, "Outline", Color(0.2, 0.2, 0.2, 1.0), 4)
	var d := s.to_json()
	var s2 := BorderStyle.from_json(d)
	assert_eq(s2.id, 3)
	assert_eq(s2.name, "Outline")
	assert_eq(s2.color, Color(0.2, 0.2, 0.2, 1.0))
	assert_eq(s2.width, 4)


func test_from_json_defaults_on_missing_fields() -> void:
	var s := BorderStyle.from_json({})
	assert_eq(s.id, 0)
	assert_eq(s.name, "")
	assert_eq(s.width, 2)
	assert_eq(s.roughness, 0.0)
	assert_eq(s.bowing, 0.0)
	assert_eq(s.sketch_passes, 1)
	assert_false(s.is_sketchy())


func test_sketch_fields_round_trip() -> void:
	var s := BorderStyle.new(3, "Sketchy", Color.BLACK, 2, 0.4, 0.2, 2)
	assert_true(s.is_sketchy())
	var d := s.to_json()
	var s2 := BorderStyle.from_json(d)
	assert_eq(s2.roughness, 0.4)
	assert_eq(s2.bowing, 0.2)
	assert_eq(s2.sketch_passes, 2)


func test_default_sketch_fields_omitted_from_json() -> void:
	var s := BorderStyle.new(3, "Outline", Color.BLACK, 2)
	var d := s.to_json()
	assert_false(d.has("roughness"))
	assert_false(d.has("bowing"))
	assert_false(d.has("sketch_passes"))
