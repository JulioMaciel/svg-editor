extends SceneTree
## One-shot headless real-export runner for the game-art set built via tools/build_game_assets.gd
## (now removed, its job done — see DEVLOG 2026-07-18 (18)) plus the assets tools/
## split_multicanvas_leftovers.gd split off. Produces real `atlas_sdf_*.png`/`atlas_color_*.png`/
## `crisp_edges_atlas.gdshader`/`atlas_manifest.json` under the default Atlas Export target dir, so
## the `stronghold` MultiMesh2D reference scene has real content to render.
##
## Mirrors AtlasExportCoordinator._on_export_requested's own bake/pack/compose/write steps directly
## rather than calling that method — it touches the `Settings` autoload, unavailable in this bare
## `--script` SceneTree context. Run once via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/export_game_assets.gd

const FILENAMES := ["terrain.svgart", "terrain_dirt.svgart", "grass.svgart", "tree.svgart", "rock.svgart", "rock_large.svgart"]


func _initialize() -> void:
	var page_size := SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE
	var target_dir := SettingsKeys.DEFAULT_ATLAS_TARGET_DIR
	var padding := AtlasExportCoordinator.PADDING_PX

	var items: Array[AtlasPacker.Item] = []
	var sdf_images: Dictionary = {}
	var color_images: Dictionary = {}
	var entries: Dictionary[String, AtlasManifest.Entry] = {}

	for filename in FILENAMES:
		var path := SettingsKeys.DEFAULT_PROJECTS_DIR.path_join(filename)
		var doc: AssetDocument = DocumentIO.open(path)
		if doc == null:
			print("skipped (failed to open) %s" % path)
			continue
		var bounds := ExportBounds.compute(doc)
		var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
		var bake_w: int = dims["bake_w"]
		var bake_h: int = dims["bake_h"]
		var cell_size: float = dims["cell_size"]
		var texels_per_cell := 1.0 / maxf(cell_size, 0.0001)
		var built := StrokeBoundarySampler.build(doc, -Vector2(bounds.position), texels_per_cell)
		var polygons: Array[PackedVector2Array] = built["polygons"]
		var colors: Array[Color] = built["colors"]
		var paint: Array[Callable] = built["paint"]
		var sdf_render_dims := GamePreviewRenderer.hi_res_sdf_dims(dims)
		var sdf_img := PolygonSdf.bake(polygons, sdf_render_dims["bake_w"], sdf_render_dims["bake_h"],
			GamePreviewRenderer.SDF_SPREAD_CELLS, sdf_render_dims["cell_size"])
		var color_dims := GamePreviewRenderer.color_bake_dims(dims)
		var color_img := PolygonSdf.bake_color(polygons, colors, color_dims["bake_w"], color_dims["bake_h"],
			color_dims["cell_size"], [], [], paint)
		sdf_images[doc.name] = sdf_img
		color_images[doc.name] = color_img
		items.append(AtlasPacker.Item.new(doc.name, bake_w, bake_h))
		entries[doc.name] = AtlasManifest.Entry.new(doc.name, path, 0, Rect2i(), hash(JSON.stringify(doc.to_json())))
		print("baked %s: %dx%d (tile_period=%d)" % [doc.name, bake_w, bake_h, doc.tile_period])

	var packed := AtlasPacker.pack(items, page_size, padding)
	var page_count := 0
	var final_entries: Array[AtlasManifest.Entry] = []
	for placement in packed.placements:
		page_count = maxi(page_count, placement.page + 1)
		var entry: AtlasManifest.Entry = entries[placement.key]
		entry.page = placement.page
		entry.rect = placement.rect
		final_entries.append(entry)
	if not packed.skipped.is_empty():
		print("skipped (too large for page size): %s" % [packed.skipped])

	var sdf_render_multiplier := GamePreviewRenderer.SDF_RENDER_MULTIPLIER
	var sdf_render_placements := AtlasPacker.scale_placements(packed.placements, sdf_render_multiplier)
	var sdf_render_padding := padding * sdf_render_multiplier
	var sdf_render_canvas_size := AtlasPacker.placements_extent(sdf_render_placements) + sdf_render_padding
	var sdf_pages := AtlasWriter.compose_pages(sdf_render_placements, sdf_images, page_count,
		sdf_render_canvas_size, sdf_render_padding)
	var color_multiplier := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var color_placements := AtlasPacker.scale_placements(packed.placements, color_multiplier)
	var color_padding := padding * color_multiplier
	var color_canvas_size := AtlasPacker.placements_extent(color_placements) + color_padding
	var color_pages := AtlasWriter.compose_pages(color_placements, color_images, page_count,
		color_canvas_size, color_padding)
	sdf_pages = AtlasWriter.trim_pages(sdf_pages, sdf_render_placements, sdf_render_padding)
	color_pages = AtlasWriter.trim_pages(color_pages, color_placements, color_padding)
	var page_dims: Array[Vector2i] = []
	for page in sdf_pages:
		page_dims.append(page.get_size() / sdf_render_multiplier)
	var sdf_page_files := AtlasWriter.write_pages(sdf_pages, target_dir, AtlasExportCoordinator.SDF_PAGE_BASE_NAME)
	var color_page_files := AtlasWriter.write_pages(color_pages, target_dir, AtlasExportCoordinator.COLOR_PAGE_BASE_NAME)

	var shader_path := target_dir.path_join(AtlasExportCoordinator.SHADER_FILENAME)
	var f := FileAccess.open(shader_path, FileAccess.WRITE)
	f.store_string(GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC)
	f.close()

	var manifest_path := target_dir.path_join("atlas_manifest.json")
	AtlasManifest.write(final_entries, sdf_page_files, color_page_files, page_size, page_dims,
		AtlasExportCoordinator.SHADER_FILENAME, GamePreviewRenderer.SDF_SPREAD_CELLS,
		Time.get_datetime_string_from_system(), manifest_path)

	print("exported %d asset(s) across %d page(s) -> %s" % [final_entries.size(), page_count, target_dir])
	quit()
