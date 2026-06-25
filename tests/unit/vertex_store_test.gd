extends "res://tests/framework/test_case.gd"
## VertexStore: id allocation, position queries, find_at reuse, JSON round-trip.


func test_add_returns_unique_ids() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(1, 2))
	var b := s.add(Vector2i(3, 4))
	assert_ne(a, b)
	assert_eq(s.size(), 2)
	assert_eq(s.get_pos(a), Vector2i(1, 2))


func test_find_at_returns_existing_or_minus_one() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(5, 5))
	assert_eq(s.find_at(Vector2i(5, 5)), a)
	assert_eq(s.find_at(Vector2i(9, 9)), -1)


func test_remove() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(0, 0))
	s.remove(a)
	assert_false(s.has(a))
	assert_eq(s.size(), 0)


func test_set_pos() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(0, 0))
	s.set_pos(a, Vector2i(7, 8))
	assert_eq(s.get_pos(a), Vector2i(7, 8))


func test_json_round_trip() -> void:
	var s := VertexStore.new()
	s.add(Vector2i(1, 1))
	s.add(Vector2i(2, 3))
	var d := s.to_json()
	var s2 := VertexStore.new()
	s2.from_json(d)
	assert_eq(s2.size(), 2)
	assert_ne(s2.find_at(Vector2i(2, 3)), -1)
