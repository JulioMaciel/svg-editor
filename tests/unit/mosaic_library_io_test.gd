extends "res://tests/framework/temp_dir_test_case.gd"
## MosaicLibraryIO: save/load round-trip, missing-file fallback to an empty usable library.


func test_save_and_open_round_trip() -> void:
	var lib := MosaicLibrary.new()
	var id := lib.add("Grass", 4, 4)
	lib.get_asset(id).grid.set_cell(2, 2, MosaicCell.new(MosaicCell.Shape.CIRCLE, 0.6, 0.6))
	var path := ROOT + "/sub/mosaic_library.json"
	assert_eq(MosaicLibraryIO.save(lib, path), OK)
	assert_true(FileAccess.file_exists(path))
	var loaded := MosaicLibraryIO.open(path)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.assets()[0].name, "Grass")
	assert_eq(loaded.assets()[0].grid.cell(2, 2).shape, MosaicCell.Shape.CIRCLE)


func test_open_missing_file_returns_empty_library() -> void:
	var loaded := MosaicLibraryIO.open(ROOT + "/does_not_exist.json")
	assert_eq(loaded.size(), 0)
