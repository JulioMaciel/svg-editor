extends Node
## One-shot headless seeder + exporter: adds 3 sample terrain assets to the asset library as the
## reference example for the terrain render category (see .claude/docs/TERRAINS.md) -- two "grass"
## family members ("grass_a"/"grass_b", proving TerrainAssets.fill()'s seeded per-tile variant pick
## actually alternates between them) plus one "dirt_a" single-member terrain (its family left unset,
## proving AssetClassNaming.terrain_family_of's own-name fallback path, not just the explicit-field
## one) -- then runs a full Atlas Export so stronghold's generated assets_demo.gd actually fills a
## real region with them (see AssetClassWriter.build_demo_scene_source's own terrain band-fill).
## Safe to re-run: always overwrites just these 3 entries by name, never touches any other asset in
## the library.
##
## Every shape is a flat base-color square spanning the full [0, _PERIOD] tile, plus a few small
## accent shapes kept well inside [3, _PERIOD - 3] on both axes -- comfortably clear of TerrainWrap's
## own border margin (GamePreviewRenderer.SDF_SPREAD_CELLS + 0.5, ~1.5 cells), so the accents are
## purely cosmetic interior "texture" and never get seam-duplicated.
##
## Run as a SCENE, not `-s` -- AtlasExportCoordinator.run_export reads the `Settings` autoload
## (page_size/target_dir), which isn't loaded under `--script` (same reason
## tools/seed_creature_color_variant_demo.gd runs a real .tscn instead of `-s`, see its own
## identical note). Run via:
##   Godot_v4.7.1-stable_win64.exe --headless --path <project> res://tools/seed_terrain_demo.tscn

const _PERIOD := 16


func _ready() -> void:
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		printerr("existing store file failed to parse -- aborting, nothing written")
		get_tree().quit(1)
		return

	_seed_grass(store, "grass_a", Color("5a8f3c"), Color("3f6b28"))
	_seed_grass(store, "grass_b", Color("6a9f46"), Color("4a7a30"))
	_seed_dirt(store, "dirt_a")

	var save_err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
	if save_err != OK:
		printerr("FAILED to write store (%d) -> %s" % [save_err, SettingsKeys.DEFAULT_STORE_PATH])
		get_tree().quit(1)
		return
	print("seeded 3 terrain sample(s) -> %s" % SettingsKeys.DEFAULT_STORE_PATH)

	var coordinator := AtlasExportCoordinator.new()
	add_child(coordinator)
	coordinator.setup(TextureLibraryIO.open(SettingsKeys.DEFAULT_TEXTURE_LIBRARY_PATH))
	coordinator.export_item_logged.connect(func(m: String) -> void: print("[export] ", m))
	var ok: bool = await coordinator.run_export(store)
	print("export finished, ok=%s" % ok)
	get_tree().quit(0 if ok else 1)


## Full-tile base fill + 3 small dark accent triangles ("blades") scattered across the interior --
## `key` is both the store key and the doc's own `name`; `family` groups grass_a/grass_b under one
## game-side TerrainAssets row.
func _seed_grass(store: AssetStore, key: String, base: Color, accent: Color) -> void:
	var doc := AssetDocument.new()
	doc.name = key
	doc.render_category = AssetClassNaming.RENDER_CATEGORY_TERRAIN
	doc.tile_period = _PERIOD
	doc.terrain_family = "grass"
	var layer := doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(0, 0), Vector2i(_PERIOD, 0), Vector2i(_PERIOD, _PERIOD), Vector2i(0, _PERIOD)], layer, base)
	_add_blade(doc, layer, Vector2i(4, 5), accent)
	_add_blade(doc, layer, Vector2i(9, 11), accent)
	_add_blade(doc, layer, Vector2i(12, 6), accent)
	store.serialize(key, doc)


func _add_blade(doc: AssetDocument, layer: int, at: Vector2i, color: Color) -> void:
	TopologyOps.add_polygon_shape(doc, [at, at + Vector2i(1, 2), at + Vector2i(-1, 2)], layer, color)


## Full-tile base fill + 2 small lighter "pebble" accents. `terrain_family` is deliberately left ""
## (its own singleton family) -- see this file's own top-of-file doc comment.
func _seed_dirt(store: AssetStore, key: String) -> void:
	var doc := AssetDocument.new()
	doc.name = key
	doc.render_category = AssetClassNaming.RENDER_CATEGORY_TERRAIN
	doc.tile_period = _PERIOD
	var layer := doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, [Vector2i(0, 0), Vector2i(_PERIOD, 0), Vector2i(_PERIOD, _PERIOD), Vector2i(0, _PERIOD)], layer, Color("6b4a30"))
	var pebble := Color("8a6a48")
	TopologyOps.add_polygon_shape(doc, [Vector2i(3, 4), Vector2i(5, 4), Vector2i(5, 6), Vector2i(3, 6)], layer, pebble)
	TopologyOps.add_polygon_shape(doc, [Vector2i(10, 9), Vector2i(12, 9), Vector2i(12, 11), Vector2i(10, 11)], layer, pebble)
	store.serialize(key, doc)
