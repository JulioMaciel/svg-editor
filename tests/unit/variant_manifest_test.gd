extends "res://tests/framework/temp_dir_test_case.gd"
## VariantManifest: writes the {"version":1,"variants":{...}} shape to disk.


func test_write_produces_expected_shape() -> void:
	var manifest := {"north.svg": {"facing": "north"}, "south.svg": {"facing": "south"}}
	var path := ROOT + "/variants.json"
	assert_eq(VariantManifest.write(manifest, path), OK)
	assert_true(FileAccess.file_exists(path))
	var f := FileAccess.open(path, FileAccess.READ)
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	assert_eq(typeof(parsed), TYPE_DICTIONARY)
	var d: Dictionary = parsed
	assert_eq(int(d.get("version", 0)), 1)
	var variants: Dictionary = d.get("variants", {})
	assert_eq(String(variants["north.svg"]["facing"]), "north")
	assert_eq(String(variants["south.svg"]["facing"]), "south")
