extends "res://tests/framework/temp_dir_test_case.gd"
## TextureLibraryIO: save/load round-trip, missing-file fallback to an empty usable library.


func test_save_and_open_round_trip() -> void:
	var lib := TextureLibrary.new()
	lib.add("Grass", Color(0.2, 0.6, 0.2, 1.0), 16.0)
	var path := ROOT + "/sub/texture_library.json"
	assert_eq(TextureLibraryIO.save(lib, path), OK)
	assert_true(FileAccess.file_exists(path))
	var loaded := TextureLibraryIO.open(path)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.recipes()[0].name, "Grass")


func test_open_missing_file_returns_empty_library() -> void:
	var loaded := TextureLibraryIO.open(ROOT + "/does_not_exist.json")
	assert_eq(loaded.size(), 0)
