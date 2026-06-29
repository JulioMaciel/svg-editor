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
