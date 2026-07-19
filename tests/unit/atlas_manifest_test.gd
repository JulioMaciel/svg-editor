extends "res://tests/framework/temp_dir_test_case.gd"
## AtlasManifest v4: {"version":4,"page_size":,"page_dims":[{"w":,"h":},...],"shader":,
## "spread_cells":,"sdf_pages":[...],"color_pages":[...],"assets":{...}} — one entry per exported
## .svgart file; every asset's rect/page applies identically to both page sets, since both are
## packed from one AtlasPacker.pack() call (see AtlasExportCoordinator). `page_size` is only the
## packing cap; `page_dims` is each page's actual cropped pixel size (AtlasWriter.trim_pages).


func test_build_shape_multi_asset() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("goblin", "creatures/goblin.svgart", 0, Rect2i(0, 0, 512, 512)),
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", 1, Rect2i(0, 0, 256, 256)),
	]
	var sdf_pages := PackedStringArray(["atlas_sdf_0.png", "atlas_sdf_1.png"])
	var color_pages := PackedStringArray(["atlas_color_0.png", "atlas_color_1.png"])
	var page_dims: Array[Vector2i] = [Vector2i(512, 512), Vector2i(256, 256)]
	var d := AtlasManifest.build(entries, sdf_pages, color_pages, 4096, page_dims, "crisp_edges_atlas.gdshader", 1.0)
	assert_eq(int(d["version"]), 4)
	assert_eq(int(d["page_size"]), 4096)
	assert_eq(String(d["shader"]), "crisp_edges_atlas.gdshader")
	assert_eq(float(d["spread_cells"]), 1.0)
	assert_eq(d["sdf_pages"], ["atlas_sdf_0.png", "atlas_sdf_1.png"])
	assert_eq(d["color_pages"], ["atlas_color_0.png", "atlas_color_1.png"])

	var dims: Array = d["page_dims"]
	assert_eq(dims.size(), 2)
	var page0_dims: Dictionary = dims[0]
	assert_eq(int(page0_dims["w"]), 512)
	assert_eq(int(page0_dims["h"]), 512)
	var page1_dims: Dictionary = dims[1]
	assert_eq(int(page1_dims["w"]), 256)
	assert_eq(int(page1_dims["h"]), 256)

	var assets: Dictionary = d["assets"]
	assert_eq(assets.size(), 2)
	var goblin: Dictionary = assets["goblin"]
	assert_eq(String(goblin["source_path"]), "creatures/goblin.svgart")
	assert_eq(int(goblin["page"]), 0)
	var goblin_rect: Dictionary = goblin["rect"]
	assert_eq(int(goblin_rect["x"]), 0)
	assert_eq(int(goblin_rect["w"]), 512)

	var chair: Dictionary = assets["chair"]
	assert_eq(int(chair["page"]), 1)


func test_write_round_trips_through_json() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", 0, Rect2i(4, 4, 64, 64)),
	]
	var sdf_pages := PackedStringArray(["atlas_sdf_0.png"])
	var color_pages := PackedStringArray(["atlas_color_0.png"])
	var page_dims: Array[Vector2i] = [Vector2i(72, 72)]
	var path := ROOT + "/atlas_manifest.json"
	assert_eq(AtlasManifest.write(entries, sdf_pages, color_pages, 2048, page_dims, "crisp_edges_atlas.gdshader", 1.0, path), OK)
	assert_true(FileAccess.file_exists(path))
	var f := FileAccess.open(path, FileAccess.READ)
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	assert_eq(typeof(parsed), TYPE_DICTIONARY)
	var d: Dictionary = parsed
	assert_eq(int(d["page_size"]), 2048)
	var round_tripped_dims: Dictionary = d["page_dims"][0]
	assert_eq(int(round_tripped_dims["w"]), 72)
	assert_eq(int(round_tripped_dims["h"]), 72)
	assert_eq(d["sdf_pages"], ["atlas_sdf_0.png"])
	assert_eq(d["color_pages"], ["atlas_color_0.png"])
	var rect: Dictionary = d["assets"]["chair"]["rect"]
	assert_eq(int(rect["w"]), 64)
