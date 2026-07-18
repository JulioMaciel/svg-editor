extends "res://tests/framework/test_case.gd"
## ShaderTileLibrary: add/remove/get/seed-default + JSON round-trip — mirrors border_style_library_test.gd.


func test_add_returns_unique_incrementing_ids() -> void:
	var lib := ShaderTileLibrary.new()
	var id1 := lib.add("A")
	var id2 := lib.add("B")
	assert_ne(id1, id2)
	assert_eq(lib.size(), 2)


func test_get_asset_and_has() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("Grass", 4, 4)
	assert_true(lib.has(id))
	assert_eq(lib.get_asset(id).name, "Grass")
	assert_eq(lib.get_asset(id).grid.width, 4)
	assert_null(lib.get_asset(999))


func test_add_defaults_to_non_tiling() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("A")
	assert_false(lib.get_asset(id).tiling)


func test_add_with_tiling_true() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("Grass", 4, 4, true)
	assert_true(lib.get_asset(id).tiling)


func test_remove() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("A")
	lib.remove(id)
	assert_false(lib.has(id))
	assert_eq(lib.size(), 0)


func test_seed_default_if_empty_adds_one_chunk_once() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.seed_default_if_empty()
	assert_eq(lib.size(), 1)
	assert_eq(lib.seed_default_if_empty(), id)  # already seeded — returns the existing one
	assert_eq(lib.size(), 1)


func test_json_round_trip() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("Rocks", 6, 6)
	lib.get_asset(id).grid.set_cell(0, 0, ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.4, 0.4))
	var lib2 := ShaderTileLibrary.new()
	lib2.from_json(lib.to_json())
	assert_eq(lib2.size(), 1)
	assert_eq(lib2.get_asset(id).name, "Rocks")
	assert_eq(lib2.get_asset(id).grid.cell(0, 0).shape, ShaderTileCell.Shape.SQUARE)
	assert_eq(lib2.ids(), lib.ids())


func test_from_json_preserves_next_id_so_new_adds_dont_collide() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("A")
	var lib2 := ShaderTileLibrary.new()
	lib2.from_json(lib.to_json())
	var new_id := lib2.add("B")
	assert_ne(new_id, id)
