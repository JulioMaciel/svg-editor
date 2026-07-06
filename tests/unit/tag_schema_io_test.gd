extends "res://tests/framework/temp_dir_test_case.gd"
## TagSchemaIO: save/load round-trip, missing-file fallback to an empty usable schema.


func test_save_and_open_round_trip() -> void:
	var schema := TagSchema.new()
	schema.add_key("facing")
	schema.add_value("facing", "north")
	var path := ROOT + "/sub/tag_schema.json"
	assert_eq(TagSchemaIO.save(schema, path), OK)
	assert_true(FileAccess.file_exists(path))
	var loaded := TagSchemaIO.open(path)
	assert_true(loaded.has_key("facing"))
	assert_has(Array(loaded.values_for("facing")), "north")


func test_open_missing_file_returns_empty_schema() -> void:
	var loaded := TagSchemaIO.open(ROOT + "/does_not_exist.json")
	assert_empty(loaded.keys())
