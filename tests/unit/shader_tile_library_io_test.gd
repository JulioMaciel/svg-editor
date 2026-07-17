extends "res://tests/framework/temp_dir_test_case.gd"
## ShaderTileLibraryIO: save/load round-trip, missing-file fallback to an empty usable library.


func test_save_and_open_round_trip() -> void:
	var lib := ShaderTileLibrary.new()
	var id := lib.add("Grass", 4, 4)
	lib.get_asset(id).grid.set_cell(2, 2, ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.6, 0.6))
	var path := ROOT + "/sub/shader_tile_library.json"
	assert_eq(ShaderTileLibraryIO.save(lib, path), OK)
	assert_true(FileAccess.file_exists(path))
	var loaded := ShaderTileLibraryIO.open(path)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.assets()[0].name, "Grass")
	assert_eq(loaded.assets()[0].grid.cell(2, 2).shape, ShaderTileCell.Shape.CIRCLE)


func test_open_missing_file_returns_empty_library() -> void:
	var loaded := ShaderTileLibraryIO.open(ROOT + "/does_not_exist.json")
	assert_eq(loaded.size(), 0)
