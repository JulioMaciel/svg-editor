extends "res://tests/framework/test_case.gd"
## EdgeStore: find_between (either direction), using_vertex, JSON round-trip, z-order
## (bring_to_front/send_to_back/bring_forward/send_backward), gradient set/clear (mirrors
## FaceStore's own gradient trio).


func _edge_gradient() -> EdgeGradient:
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	return eg


func test_set_gradient_syncs_stroke_to_first_stop() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0, Color.WHITE, 1)
	s.set_gradient(e, _edge_gradient())
	assert_true(s.has_gradient(e))
	assert_eq(s.get_edge(e).stroke, Color.RED)


func test_clear_gradient() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0, Color.WHITE, 1)
	s.set_gradient(e, _edge_gradient())
	s.clear_gradient(e)
	assert_false(s.has_gradient(e))
	assert_null(s.get_edge(e).gradient)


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


func test_add_forwards_outline_extras() -> void:
	var s := EdgeStore.new()
	var id := s.add(1, 2, 0, Color.RED, 1, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var e := s.get_edge(id)
	assert_eq(e.dash_length, 4.0)
	assert_eq(e.dash_gap, 2.0)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.join, StrokeRibbon.Join.MITER)
	assert_eq(e.line_count, 2)
	assert_eq(e.line_gap, 3.0)


func test_set_outline_hidden() -> void:
	var s := EdgeStore.new()
	var e := s.add(1, 2, 0, Color.RED, 1)
	assert_false(s.get_edge(e).outline_hidden)
	s.set_outline_hidden(e, true)
	assert_true(s.get_edge(e).outline_hidden)
	s.set_outline_hidden(e, false)
	assert_false(s.get_edge(e).outline_hidden)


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


func test_bring_to_front_and_send_to_back() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0, Color.RED, 1)
	var b := s.add(2, 3, 0, Color.RED, 1)
	var c := s.add(3, 4, 0, Color.RED, 1)
	assert_eq(s.ids_in_layer(0), [a, b, c])
	s.bring_to_front(a)
	assert_eq(s.ids_in_layer(0), [b, c, a])
	s.send_to_back(c)
	assert_eq(s.ids_in_layer(0), [c, b, a])


func test_bring_forward_and_send_backward_step_one() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0, Color.RED, 1)
	var b := s.add(2, 3, 0, Color.RED, 1)
	var c := s.add(3, 4, 0, Color.RED, 1)
	s.bring_forward(a)
	assert_eq(s.ids_in_layer(0), [b, a, c])
	s.send_backward(a)
	assert_eq(s.ids_in_layer(0), [a, b, c])


func test_bring_forward_noop_when_already_frontmost() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0, Color.RED, 1)
	var b := s.add(2, 3, 0, Color.RED, 1)
	s.bring_forward(b)
	assert_eq(s.ids_in_layer(0), [a, b])


func test_send_backward_noop_when_already_backmost() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0, Color.RED, 1)
	var b := s.add(2, 3, 0, Color.RED, 1)
	s.send_backward(a)
	assert_eq(s.ids_in_layer(0), [a, b])


func test_json_round_trip_preserves_order() -> void:
	var s := EdgeStore.new()
	var a := s.add(1, 2, 0, Color.RED, 1)
	var b := s.add(2, 3, 0, Color.RED, 1)
	s.bring_to_front(a)
	var d := s.to_json()
	var s2 := EdgeStore.new()
	s2.from_json(d)
	assert_eq(s2.ids_in_layer(0), [b, a])
