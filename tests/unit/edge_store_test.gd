extends "res://tests/framework/test_case.gd"
## EdgeStore: find_between (either direction), using_vertex, JSON round-trip.


func test_find_between_either_direction() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0, Color.RED, 1)
	assert_eq(s.find_between(1, 2), e)
	assert_eq(s.find_between(2, 1), e)
	assert_eq(s.find_between(1, 3), -1)


func test_using_vertex() -> void:
	var s := EdgeStore.new()
	var e1 := s.add(1, 2, 0, Color.RED, 1)
	var e2 := s.add(2, 3, 0, Color.RED, 1)
	s.add(4, 5, 0, Color.RED, 1)
	var using := s.using_vertex(2)
	assert_size(using, 2)
	assert_has(using, e1)
	assert_has(using, e2)


func test_ids_in_layer() -> void:
	var s := EdgeStore.new()
	s.add(1, 2, 0, Color.RED, 1)
	var e := s.add(2, 3, 7, Color.RED, 1)
	assert_eq(s.ids_in_layer(7), [e])


func test_add_forwards_border_extras() -> void:
	var s := EdgeStore.new()
	var id := s.add(1, 2, 0, Color.RED, 1, -1, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var e := s.get_edge(id)
	assert_eq(e.dash_length, 4.0)
	assert_eq(e.dash_gap, 2.0)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.join, StrokeRibbon.Join.MITER)
	assert_eq(e.line_count, 2)
	assert_eq(e.line_gap, 3.0)


func test_set_layer_reassigns() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0, Color.RED, 1)
	s.set_layer(e, 5)
	assert_eq(s.ids_in_layer(0), [])
	assert_eq(s.ids_in_layer(5), [e])


func test_json_round_trip_preserves_endpoints() -> void:
	var s := EdgeStore.new()
	s.add(7, 9, 1, Color(0.1, 0.2, 0.3, 1.0), 2)
	var d := s.to_json()
	var s2 := EdgeStore.new()
	s2.from_json(d)
	assert_eq(s2.size(), 1)
	var id := s2.ids()[0]
	var e := s2.get_edge(id)
	assert_eq(e.a, 7)
	assert_eq(e.b, 9)
	assert_eq(e.width, 2)
