extends "res://tests/framework/test_case.gd"
## VertexStore: id allocation, position queries, find_at reuse, JSON round-trip. Stores Vector2
## (float) positions -- every tool except Duplicate & Scale's Free mode only ever writes whole
## integers, but the store itself doesn't enforce that (see CLAUDE.md "Vertices stay integer grid
## coords, always").


func test_add_returns_unique_ids() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(1, 2))
	var b := s.add(Vector2i(3, 4))
	assert_ne(a, b)
	assert_eq(s.size(), 2)
	assert_eq(s.get_pos(a), Vector2(1, 2))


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
	assert_eq(s.get_pos(a), Vector2(7, 8))


func test_json_round_trip() -> void:
	var s := VertexStore.new()
	s.add(Vector2i(1, 1))
	s.add(Vector2i(2, 3))
	var d := s.to_json()
	var s2 := VertexStore.new()
	s2.from_json(d)
	assert_eq(s2.size(), 2)
	assert_ne(s2.find_at(Vector2i(2, 3)), -1)


## Duplicate & Scale's Free mode is the one caller that stores genuinely off-grid positions -- the
## store itself must hold and round-trip them exactly, with no silent rounding anywhere.
func test_fractional_position_round_trips_exactly() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2(3.5, 2.25))
	assert_eq(s.get_pos(a), Vector2(3.5, 2.25))
	var d := s.to_json()
	var s2 := VertexStore.new()
	s2.from_json(d)
	assert_eq(s2.get_pos(a), Vector2(3.5, 2.25))
	assert_eq(s2.find_at(Vector2(3.5, 2.25)), a)
