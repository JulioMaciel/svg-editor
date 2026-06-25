extends "res://tests/framework/test_case.gd"
## FaceStore: using_vertex, set_fill, JSON round-trip (loop preserved).


func test_using_vertex() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.GREEN)
	assert_has(s.using_vertex(2), f)
	assert_empty(s.using_vertex(9))


func test_set_fill() -> void:
	var s := FaceStore.new()
	var f := s.add(PackedInt32Array([1, 2, 3]), 0, Color.WHITE)
	s.set_fill(f, Color.BLUE)
	assert_eq(s.get_face(f).fill, Color.BLUE)


func test_json_round_trip() -> void:
	var s := FaceStore.new()
	s.add(PackedInt32Array([1, 2, 3, 4]), 2, Color(0.5, 0.5, 0.5, 1.0))
	var d := s.to_json()
	var s2 := FaceStore.new()
	s2.from_json(d)
	var id := s2.ids()[0]
	var f := s2.get_face(id)
	assert_eq(f.loop, PackedInt32Array([1, 2, 3, 4]))
	assert_eq(f.layer, 2)
