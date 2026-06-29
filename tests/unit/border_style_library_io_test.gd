extends "res://tests/framework/temp_dir_test_case.gd"
## BorderStyleLibraryIO: save/load round-trip, missing-file fallback to an empty usable library.


func test_save_and_open_round_trip() -> void:
	var lib := BorderStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 3)
	var path := ROOT + "/sub/border_styles.json"
	assert_eq(BorderStyleLibraryIO.save(lib, path), OK)
	assert_true(FileAccess.file_exists(path))
	var loaded := BorderStyleLibraryIO.open(path)
	assert_eq(loaded.size(), 1)
	assert_eq(loaded.styles()[0].name, "Outline")


func test_open_missing_file_returns_empty_library() -> void:
	var loaded := BorderStyleLibraryIO.open(ROOT + "/does_not_exist.json")
	assert_eq(loaded.size(), 0)
