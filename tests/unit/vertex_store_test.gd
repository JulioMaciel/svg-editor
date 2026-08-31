extends "res://tests/framework/test_case.gd"
## VertexStore: id allocation, position queries, find_at reuse, JSON round-trip. Stores Vector2
## (float) positions -- whole integers are still the norm, but decimal-grid drag/nudge/insertion
## and Duplicate & Scale's Free mode all produce off-grid positions too; the store doesn't enforce
## integers.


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


## Vertex color: sparse override map, see CLAUDE.md "Vertex/edge color paint".
func test_color_defaults_to_unset() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(0, 0))
	assert_false(s.has_color(a))


func test_set_get_clear_color() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(0, 0))
	s.set_color(a, Color.RED)
	assert_true(s.has_color(a))
	assert_eq(s.get_color(a), Color.RED)
	s.clear_color(a)
	assert_false(s.has_color(a))


func test_set_color_ignored_for_unknown_id() -> void:
	var s := VertexStore.new()
	s.set_color(999, Color.RED)
	assert_false(s.has_color(999))


func test_remove_vertex_also_clears_its_color() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(0, 0))
	s.set_color(a, Color.RED)
	s.remove(a)
	assert_false(s.has_color(a))


func test_color_json_round_trip() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(0, 0))
	var b := s.add(Vector2i(1, 1))
	s.set_color(a, Color.RED)
	var d := s.to_json()
	var s2 := VertexStore.new()
	s2.from_json(d)
	assert_true(s2.has_color(a))
	assert_eq(s2.get_color(a), Color.RED)
	assert_false(s2.has_color(b))


## No vertex ever painted -- to_json must not even add a "colors" key, so an old-format file's JSON
## shape is reproduced exactly (see AssetDocument.FORMAT_VERSION 43's own doc comment).
func test_no_colors_key_when_nothing_painted() -> void:
	var s := VertexStore.new()
	s.add(Vector2i(0, 0))
	var d := s.to_json()
	assert_false(d.has("colors"))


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


func test_is_decimal() -> void:
	var s := VertexStore.new()
	var a := s.add(Vector2i(3, 2))
	var b := s.add(Vector2(3.5, 2.0))
	assert_false(s.is_decimal(a))
	assert_true(s.is_decimal(b))
