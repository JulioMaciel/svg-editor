extends "res://tests/framework/test_case.gd"
## TextureLibrary: marker-color lookup/uniqueness, add/remove, JSON round-trip.


func test_recipe_for_color_matches_within_epsilon() -> void:
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0))
	var hit := lib.recipe_for_color(Color(0.201, 0.599, 0.201, 1.0), 0.02)
	assert_not_null(hit)
	assert_eq(hit.id, id)


func test_recipe_for_color_no_match_returns_null() -> void:
	var lib := TextureLibrary.new()
	lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0))
	assert_null(lib.recipe_for_color(Color.WHITE, 0.02))


func test_is_marker_available_rejects_close_color() -> void:
	var lib := TextureLibrary.new()
	lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0))
	assert_false(lib.is_marker_available(Color(0.21, 0.61, 0.21, 1.0)))
	assert_true(lib.is_marker_available(Color.WHITE))


func test_is_marker_available_ignores_self_on_edit() -> void:
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0))
	assert_true(lib.is_marker_available(Color(0.2, 0.6, 0.2, 1.0), id))


func test_remove() -> void:
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	lib.remove(id)
	assert_null(lib.get_recipe(id))
	assert_eq(lib.size(), 0)


func test_json_round_trip() -> void:
	var lib := TextureLibrary.new()
	lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0), 16.0)
	lib.add("Wood", Color(0.4, 0.25, 0.1, 1.0), 48.0)
	var d := lib.to_json()
	var lib2 := TextureLibrary.new()
	lib2.from_json(d)
	assert_eq(lib2.size(), 2)
	var names: Array[String] = []
	for r in lib2.recipes():
		names.append(r.name)
	assert_has(names, "Grass")
	assert_has(names, "Wood")
