extends "res://tests/framework/test_case.gd"
## OutlineStyleLibrary: add/remove/get, default-seed-if-empty, JSON round-trip.


func test_add_and_get() -> void:
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	var s := lib.get_style(id)
	assert_not_null(s)
	assert_eq(s.name, "Outline")
	assert_eq(s.width, 2)


func test_remove() -> void:
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	lib.remove(id)
	assert_null(lib.get_style(id))
	assert_eq(lib.size(), 0)


func test_seed_default_if_empty_adds_one_style() -> void:
	var lib := OutlineStyleLibrary.new()
	assert_eq(lib.size(), 0)
	var id := lib.seed_default_if_empty()
	assert_eq(lib.size(), 1)
	assert_eq(lib.get_style(id).name, "Outline")


func test_seed_default_if_empty_is_noop_when_not_empty() -> void:
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Custom", Color.RED, 5)
	assert_eq(lib.seed_default_if_empty(), id)
	assert_eq(lib.size(), 1)


func test_json_round_trip() -> void:
	var lib := OutlineStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 2)
	lib.add("Thick", Color.RED, 6)
	var d := lib.to_json()
	var lib2 := OutlineStyleLibrary.new()
	lib2.from_json(d)
	assert_eq(lib2.size(), 2)
	var names: Array[String] = []
	for s in lib2.styles():
		names.append(s.name)
	assert_has(names, "Outline")
	assert_has(names, "Thick")
