extends "res://tests/framework/temp_dir_test_case.gd"
## AtlasManifest v5: {"version":5,"page_size":,"page_dims":[{"w":,"h":},...],"shader":,
## "spread_cells":,"exported_at":,"sdf_pages":[...],"color_pages":[...],"assets":{...}} — one entry
## per exported .svgart file; every asset's rect/page applies identically to both page sets, since
## both are packed from one AtlasPacker.pack() call (see AtlasExportCoordinator). `page_size` is only
## the packing cap; `page_dims` is each page's actual cropped pixel size (AtlasWriter.trim_pages).
## `content_hash`/`exported_at` (v5) back AtlasExportCoordinator's whole-asset export cache -- `parse`/
## `read` are the reverse direction, letting run_export compare against the PREVIOUS export.
## `render_category`/`creature_facing` (v6, `creature_family` removed again at v7 -- see
## AssetClassNaming.creature_family_from_name) are sourced from AssetDocument fields at export-prep
## time -- see AssetClassNaming/AssetClassWriter and CLAUDE.md's Standing decision. `variant_index`
## (v8, default -1) lets one source_path bake N color-variant sibling entries -- see
## .claude/docs/CREATURE_COLOR_VARIANTS.md.


func test_build_shape_multi_asset() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("goblin", "creatures/goblin.svgart", 0, Rect2i(0, 0, 512, 512), 111),
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", 1, Rect2i(0, 0, 256, 256), 222),
	]
	var sdf_pages := PackedStringArray(["atlas_sdf_0.png", "atlas_sdf_1.png"])
	var color_pages := PackedStringArray(["atlas_color_0.png", "atlas_color_1.png"])
	var page_dims: Array[Vector2i] = [Vector2i(512, 512), Vector2i(256, 256)]
	var d := AtlasManifest.build(entries, sdf_pages, color_pages, 4096, page_dims, "crisp_edges_atlas.gdshader", 1.0, "2026-08-16T12:00:00")
	assert_eq(int(d["version"]), AtlasManifest.VERSION)
	assert_eq(int(d["page_size"]), 4096)
	assert_eq(String(d["shader"]), "crisp_edges_atlas.gdshader")
	assert_eq(float(d["spread_cells"]), 1.0)
	assert_eq(String(d["exported_at"]), "2026-08-16T12:00:00")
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
	assert_eq(int(goblin["content_hash"]), 111)
	var goblin_rect: Dictionary = goblin["rect"]
	assert_eq(int(goblin_rect["x"]), 0)
	assert_eq(int(goblin_rect["w"]), 512)

	var chair: Dictionary = assets["chair"]
	assert_eq(int(chair["page"]), 1)
	assert_eq(int(chair["content_hash"]), 222)


func test_write_round_trips_through_json() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", 0, Rect2i(4, 4, 64, 64), 999),
	]
	var sdf_pages := PackedStringArray(["atlas_sdf_0.png"])
	var color_pages := PackedStringArray(["atlas_color_0.png"])
	var page_dims: Array[Vector2i] = [Vector2i(72, 72)]
	var path := ROOT + "/atlas_manifest.json"
	assert_eq(AtlasManifest.write(entries, sdf_pages, color_pages, 2048, page_dims, "crisp_edges_atlas.gdshader", 1.0, "2026-08-16T12:00:00", path), OK)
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
	assert_eq(int(d["assets"]["chair"]["content_hash"]), 999)


func test_parse_reconstructs_entries_from_built_json() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("chair", "furniture/chair.svgart", 2, Rect2i(4, 8, 64, 32), 555),
	]
	var d := AtlasManifest.build(entries, PackedStringArray(["s0.png"]), PackedStringArray(["c0.png"]), 1024,
		[Vector2i(128, 128)], "shader.gdshader", 1.5, "2026-08-16T09:00:00")
	var parsed := AtlasManifest.parse(d)
	assert_true(parsed["ok"])
	assert_eq(int(parsed["version"]), AtlasManifest.VERSION)
	assert_eq(int(parsed["page_size"]), 1024)
	assert_eq(String(parsed["shader"]), "shader.gdshader")
	assert_eq(float(parsed["spread_cells"]), 1.5)
	assert_eq(String(parsed["exported_at"]), "2026-08-16T09:00:00")
	assert_eq(parsed["sdf_pages"], PackedStringArray(["s0.png"]))
	assert_eq(parsed["color_pages"], PackedStringArray(["c0.png"]))
	var page_dims: Array[Vector2i] = parsed["page_dims"]
	assert_eq(page_dims, [Vector2i(128, 128)])
	var reconstructed: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_true(reconstructed.has("chair"))
	var e: AtlasManifest.Entry = reconstructed["chair"]
	assert_eq(e.source_path, "furniture/chair.svgart")
	assert_eq(e.page, 2)
	assert_eq(e.rect, Rect2i(4, 8, 64, 32))
	assert_eq(e.content_hash, 555)


func test_build_and_parse_round_trip_render_category_fields() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("wolf_n", "wolf_n", 0, Rect2i(0, 0, 16, 16), 1, "creature", "n"),
	]
	var d := AtlasManifest.build(entries, PackedStringArray(["s0.png"]), PackedStringArray(["c0.png"]), 1024,
		[Vector2i(128, 128)], "shader.gdshader", 1.0, "2026-08-20T00:00:00")
	var asset: Dictionary = (d["assets"] as Dictionary)["wolf_n"]
	assert_eq(String(asset["render_category"]), "creature")
	assert_eq(String(asset["creature_facing"]), "n")

	var parsed := AtlasManifest.parse(d)
	var reconstructed: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	var e: AtlasManifest.Entry = reconstructed["wolf_n"]
	assert_eq(e.render_category, "creature")
	assert_eq(e.creature_facing, "n")


func test_build_and_parse_round_trip_variant_index() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("human__v0", "human.svgart", 0, Rect2i(0, 0, 16, 16), 1, "creature", "", 0),
		AtlasManifest.Entry.new("human__v1", "human.svgart", 0, Rect2i(16, 0, 16, 16), 1, "creature", "", 1),
	]
	var d := AtlasManifest.build(entries, PackedStringArray(["s0.png"]), PackedStringArray(["c0.png"]), 1024,
		[Vector2i(128, 128)], "shader.gdshader", 1.0, "2026-08-22T00:00:00")
	var assets: Dictionary = d["assets"]
	assert_eq(int((assets["human__v0"] as Dictionary)["variant_index"]), 0)
	assert_eq(int((assets["human__v1"] as Dictionary)["variant_index"]), 1)

	var parsed := AtlasManifest.parse(d)
	var reconstructed: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq((reconstructed["human__v0"] as AtlasManifest.Entry).variant_index, 0)
	assert_eq((reconstructed["human__v1"] as AtlasManifest.Entry).variant_index, 1)


## A pre-v8 asset entry has no "variant_index" key -- defaults to -1 (the "no variants" sentinel).
func test_parse_defaults_missing_variant_index_to_sentinel() -> void:
	var v7_like := {
		"version": 7, "assets": {
			"chair": {"source_path": "chair", "page": 0, "rect": {"x": 0, "y": 0, "w": 8, "h": 8}, "content_hash": 1},
		},
	}
	var parsed := AtlasManifest.parse(v7_like)
	var entries: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq(entries["chair"].variant_index, -1)


func test_build_and_parse_round_trip_terrain_fields() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("grass_a", "terrain/grass_a", 0, Rect2i(0, 0, 16, 16), 1, "terrain", "", -1, 16, "grass"),
	]
	var d := AtlasManifest.build(entries, PackedStringArray(["s0.png"]), PackedStringArray(["c0.png"]), 1024,
		[Vector2i(128, 128)], "shader.gdshader", 1.0, "2026-09-01T00:00:00")
	var asset: Dictionary = (d["assets"] as Dictionary)["grass_a"]
	assert_eq(int(asset["tile_period"]), 16)
	assert_eq(String(asset["terrain_family"]), "grass")

	var parsed := AtlasManifest.parse(d)
	var reconstructed: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	var e: AtlasManifest.Entry = reconstructed["grass_a"]
	assert_eq(e.tile_period, 16)
	assert_eq(e.terrain_family, "grass")


## A pre-v9 asset entry has neither key -- defaults to 0 / "" (the "not terrain" values).
func test_parse_defaults_missing_terrain_fields() -> void:
	var v8_like := {
		"version": 8, "assets": {
			"chair": {"source_path": "chair", "page": 0, "rect": {"x": 0, "y": 0, "w": 8, "h": 8}, "content_hash": 1},
		},
	}
	var parsed := AtlasManifest.parse(v8_like)
	var entries: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq(entries["chair"].tile_period, 0)
	assert_eq(entries["chair"].terrain_family, "")


func test_parse_defaults_missing_render_category_fields_to_empty() -> void:
	# Hand-built v5-shaped dict -- no render_category/creature_facing keys.
	var v5_like := {
		"version": 5, "assets": {
			"chair": {"source_path": "chair", "page": 0, "rect": {"x": 0, "y": 0, "w": 8, "h": 8}, "content_hash": 1},
		},
	}
	var parsed := AtlasManifest.parse(v5_like)
	var entries: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq(entries["chair"].render_category, "")
	assert_eq(entries["chair"].creature_facing, "")


## A pre-v7 asset entry's now-dead "creature_family" key is simply never read again.
func test_parse_ignores_legacy_creature_family_key() -> void:
	var v6_like := {
		"version": 6, "assets": {
			"wolf_n": {"source_path": "wolf_n", "page": 0, "rect": {"x": 0, "y": 0, "w": 8, "h": 8}, "content_hash": 1,
				"render_category": "creature", "creature_family": "wolf", "creature_facing": "n"},
		},
	}
	var parsed := AtlasManifest.parse(v6_like)
	var entries: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq(entries["wolf_n"].render_category, "creature")
	assert_eq(entries["wolf_n"].creature_facing, "n")


func test_parse_defaults_missing_content_hash_to_sentinel() -> void:
	# Hand-built v4-shaped dict -- no "content_hash" key under the asset.
	var v4_like := {
		"version": 4, "assets": {
			"chair": {"source_path": "furniture/chair.svgart", "page": 0, "rect": {"x": 0, "y": 0, "w": 8, "h": 8}},
		},
	}
	var parsed := AtlasManifest.parse(v4_like)
	assert_true(parsed["ok"])
	var entries: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq(entries["chair"].content_hash, -1)


func test_parse_not_ok_for_dict_missing_assets_key() -> void:
	var parsed := AtlasManifest.parse({})
	assert_false(parsed["ok"])
	# assert_true(bool), not assert_empty(dict) -- a Dictionary[String, Entry] (Entry is a nested,
	# non-class_name inner class) can't be var_to_str()'d for a would-be failure message (harmless,
	# but noisy engine-level stderr) even when the assertion itself passes; the framework's *_msg
	# helper eagerly formats that fallback string regardless of pass/fail, same known quirk already
	# hit elsewhere in this suite (typed containers of custom classes).
	assert_true((parsed["entries"] as Dictionary).is_empty())


func test_read_not_ok_for_missing_file() -> void:
	var parsed := AtlasManifest.read(ROOT + "/nope.json")
	assert_false(parsed["ok"])


func test_read_round_trips_through_write() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("goblin", "creatures/goblin.svgart", 0, Rect2i(0, 0, 16, 16), 77),
	]
	var path := ROOT + "/atlas_manifest.json"
	AtlasManifest.write(entries, PackedStringArray(["s0.png"]), PackedStringArray(["c0.png"]), 256,
		[Vector2i(16, 16)], "shader.gdshader", 1.0, "2026-08-16T10:00:00", path)
	var parsed := AtlasManifest.read(path)
	assert_true(parsed["ok"])
	var reconstructed: Dictionary[String, AtlasManifest.Entry] = parsed["entries"]
	assert_eq(reconstructed["goblin"].content_hash, 77)
	assert_eq(reconstructed["goblin"].rect, Rect2i(0, 0, 16, 16))
	assert_eq(String(parsed["exported_at"]), "2026-08-16T10:00:00")


## v12: each asset's frame in cells, and each page's MD5, survive a build -> parse round trip.
func test_build_and_parse_round_trip_frame_cells_and_page_md5() -> void:
	var entries: Array[AtlasManifest.Entry] = [
		AtlasManifest.Entry.new("tree", "props/tree.svgart", 0, Rect2i(2, 2, 96, 128), 5, "prop", "", -1, 0, "",
			Vector2i(12, 16), Vector2i(-6, -15)),
	]
	var page_dims: Array[Vector2i] = [Vector2i(100, 132)]
	var d := AtlasManifest.build(entries, PackedStringArray(["atlas_sdf_0.png"]), PackedStringArray(["atlas_color_0.png"]),
		1024, page_dims, "s.gdshader", 1.0, "t", PackedStringArray(["aa"]), PackedStringArray(["bb"]))
	var parsed := AtlasManifest.parse(JSON.parse_string(JSON.stringify(d)))
	var e: AtlasManifest.Entry = (parsed["entries"] as Dictionary)["tree"]
	assert_eq(e.size_cells, Vector2i(12, 16))
	assert_eq(e.origin_cells, Vector2i(-6, -15))
	assert_eq(parsed["sdf_page_md5"], PackedStringArray(["aa"]))
	assert_eq(parsed["color_page_md5"], PackedStringArray(["bb"]))
