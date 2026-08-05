extends "res://tests/framework/temp_dir_test_case.gd"
## OutlineStyleLibraryIO: save/load round-trip, missing-file fallback to an empty usable library.


func test_save_and_open_round_trip() -> void:
	var lib := OutlineStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 3)
	var path := ROOT + "/sub/outline_styles.json"
	assert_eq(OutlineStyleLibraryIO.save(lib, path), OK)
	assert_true(FileAccess.file_exists(path))
	var loaded := OutlineStyleLibraryIO.open(path)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.styles()[0].name, "Outline")


func test_open_missing_file_returns_empty_library() -> void:
	var loaded := OutlineStyleLibraryIO.open(ROOT + "/does_not_exist.json")
	assert_eq(loaded.size(), 0)
