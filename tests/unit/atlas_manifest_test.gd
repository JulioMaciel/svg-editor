extends "res://tests/framework/temp_dir_test_case.gd"
## AtlasManifest: builds/writes the {"version":1,"page_size":,"pages":[...],"assets":{...}} shape.


func test_build_shape_multi_asset_nesting() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("goblin", "creatures/goblin.svgart", "north",
			{"facing": "north"}, 0, Rect2i(0, 0, 512, 512)),
		AtlasManifest.Entry.new("goblin", "creatures/goblin.svgart", "south",
			{"facing": "south"}, 0, Rect2i(512, 0, 512, 512)),
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", "chair",
			{}, 1, Rect2i(0, 0, 256, 256)),
	]
	var pages := PackedStringArray(["atlas_0.png", "atlas_1.png"])
	var d := AtlasManifest.build(entries, pages, 4096)
	assert_eq(int(d["version"]), 1)
	assert_eq(int(d["page_size"]), 4096)
	assert_eq(d["pages"], ["atlas_0.png", "atlas_1.png"])

	var assets: Dictionary = d["assets"]
	assert_eq(assets.size(), 2)
	var goblin: Dictionary = assets["goblin"]
	assert_eq(String(goblin["source_path"]), "creatures/goblin.svgart")
	var goblin_variants: Dictionary = goblin["variants"]
	assert_eq(goblin_variants.size(), 2)
	var north: Dictionary = goblin_variants["north"]
	assert_eq(String(north["tags"]["facing"]), "north")
	assert_eq(int(north["page"]), 0)
	var north_rect: Dictionary = north["rect"]
	assert_eq(int(north_rect["x"]), 0)
	assert_eq(int(north_rect["w"]), 512)
	var south_rect: Dictionary = goblin_variants["south"]["rect"]
	assert_eq(int(south_rect["x"]), 512)

	var chair: Dictionary = assets["chair"]
	var chair_variant: Dictionary = chair["variants"]["chair"]
	assert_true(chair_variant["tags"].is_empty())
	assert_eq(int(chair_variant["page"]), 1)


func test_write_round_trips_through_json() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", "chair",
			{}, 0, Rect2i(4, 4, 64, 64)),
	]
	var pages := PackedStringArray(["atlas_0.png"])
	var path := ROOT + "/atlas_manifest.json"
	assert_eq(AtlasManifest.write(entries, pages, 2048, path), OK)
	assert_true(FileAccess.file_exists(path))
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	assert_eq(typeof(parsed), TYPE_DICTIONARY)
	var d: Dictionary = parsed
	assert_eq(int(d["page_size"]), 2048)
	var rect: Dictionary = d["assets"]["chair"]["variants"]["chair"]["rect"]
	assert_eq(int(rect["w"]), 64)
