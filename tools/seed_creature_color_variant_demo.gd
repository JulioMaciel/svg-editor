extends Node
## One-shot headless seeder + exporter: adds a small sample creature ("human_variant_demo") to the
## asset library as the reference example for Atlas Export's baked color-variant feature (see
## .claude/docs/CREATURE_COLOR_VARIANTS.md) -- a flat-fill "skin" body face marked tint_target, plus
## an untinted "hair" block, render_category "creature", color_variant_count 4 -- then runs a full
## Atlas Export so stronghold's generated assets_demo.gd actually shows it in use. Safe to re-run:
## always overwrites just this one entry by name, never touches any other asset in the library.
##
## Run as a SCENE, not `-s` -- AtlasExportCoordinator.run_export reads the `Settings` autoload
## (page_size/target_dir), which isn't loaded under `--script` (same reason tests/run_tests.ps1 runs
## a real .tscn instead of `-s`, see its own comment). Run via:
##   Godot_v4.7.1-stable_win64.exe --headless --path <project> res://tools/seed_creature_color_variant_demo.tscn

const _KEY := "human_variant_demo"


func _ready() -> void:
	var store := AssetStoreIO.open(SettingsKeys.DEFAULT_STORE_PATH)
	if store == null:
		printerr("existing store file failed to parse -- aborting, nothing written")
		get_tree().quit(1)
		return

	var doc := AssetDocument.new()
	doc.name = _KEY
	doc.render_category = AssetClassNaming.RENDER_CATEGORY_CREATURE
	doc.color_variant_count = 4

	var layer := doc.layers.order()[0]
	# Body ("skin") -- the tint target: Atlas Export bakes 4 color-variant siblings of this face.
	var body_corners: Array[Vector2i] = [Vector2i(-2, -6), Vector2i(2, -6), Vector2i(2, 2), Vector2i(-2, 2)]
	var body_fid := TopologyOps.add_polygon_shape(doc, body_corners, layer, Color("eac086"))
	doc.faces.set_name(body_fid, "skin (tint target)")
	doc.faces.set_tint_target(body_fid, true)
	# Hair -- flat fill, NOT tagged, stays identical across every variant.
	var head_corners: Array[Vector2i] = [Vector2i(-1, -9), Vector2i(1, -9), Vector2i(1, -6), Vector2i(-1, -6)]
	var head_fid := TopologyOps.add_polygon_shape(doc, head_corners, layer, Color("3f2818"))
	doc.faces.set_name(head_fid, "hair (not tinted)")

	store.serialize(_KEY, doc)
	var save_err := AssetStoreIO.save(store, SettingsKeys.DEFAULT_STORE_PATH)
	if save_err != OK:
		printerr("FAILED to write store (%d) -> %s" % [save_err, SettingsKeys.DEFAULT_STORE_PATH])
		get_tree().quit(1)
		return
	print("seeded '%s' -> %s" % [_KEY, SettingsKeys.DEFAULT_STORE_PATH])

	var coordinator := AtlasExportCoordinator.new()
	add_child(coordinator)
	coordinator.setup(TextureLibraryIO.open(SettingsKeys.DEFAULT_TEXTURE_LIBRARY_PATH))
	coordinator.export_item_logged.connect(func(m: String) -> void: print("[export] ", m))
	var ok: bool = await coordinator.run_export(store)
	print("export finished, ok=%s" % ok)
	get_tree().quit(0 if ok else 1)
