extends SceneTree
## One-shot headless real-export runner for the refined game-art set (tools/build_game_assets.gd)
## plus the original sample chair — produces real `atlas_sdf_*.png`/`atlas_color_*.png`/
## `crisp_edges_atlas.gdshader`/`atlas_manifest.json` under the default Atlas Export target dir, one
## SHARED atlas across every listed file (not one per file), so the `stronghold` MultiMesh2D
## reference scene has a richer, real content set to render.
##
## Generalizes tools/export_sample_atlas.gd to a fixed file list, packed/composed together in one
## pass. Fixed list, not a scan of the whole projects/ dir — that directory also has a few
## unrelated/possibly-incomplete draft files not meant for this export. Mirrors
## AtlasExportCoordinator._on_export_requested's own bake/pack/compose/write steps directly rather
## than calling that method — it touches the `Settings` autoload, unavailable in this bare
## `--script` SceneTree context. Run once via:
##   Godot_v4.7.1-stable_win64.exe --headless --script res://tools/export_game_assets.gd

const FILENAMES := ["terrain.svgart", "grass.svgart", "tree.svgart", "rock.svgart", "sample_variant_demo.svgart"]


func _initialize() -> void:
	var page_size := SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE
	var target_dir := SettingsKeys.DEFAULT_ATLAS_TARGET_DIR
	var padding := AtlasExportCoordinator.PADDING_PX

	var items: Array[AtlasPacker.Item] = []
	var sdf_images: Dictionary = {}
	var color_images: Dictionary = {}
	var entries: Dictionary[String, AtlasManifest.Entry] = {}

	for filename in FILENAMES:
		var svgart_path := SettingsKeys.DEFAULT_PROJECTS_DIR.path_join(filename)
		var doc: AssetDocument = DocumentIO.open(svgart_path)
		if doc == null:
			print("skipped (failed to open) %s" % svgart_path)
			continue
		for canvas in doc.canvases:
			var variant_name := CanvasExporter.export_name(doc, canvas)
			var key := "%s/%s" % [doc.name, variant_name]
			var wrapped := AssetDocument.wrap_canvas(canvas)
			var polygons := FaceBoundarySampler.polygons(wrapped)
			var colors := FaceBoundarySampler.fill_colors(wrapped)
			var dims := GamePreviewRenderer.sdf_bake_dims(wrapped.canvas_cells)
			var bake_cells: int = dims["bake_cells"]
			var cell_size: float = dims["cell_size"]
			var sdf_img := PolygonSdf.bake(polygons, bake_cells, bake_cells, GamePreviewRenderer.SDF_SPREAD_CELLS, cell_size)
			var color_img := PolygonSdf.bake_color(polygons, colors, bake_cells, bake_cells, cell_size)
			sdf_images[key] = sdf_img
			color_images[key] = color_img
			items.append(AtlasPacker.Item.new(key, bake_cells, bake_cells))
			var effective_tags: Dictionary = doc.tags.duplicate()
			effective_tags.merge(canvas.tags, true)
			entries[key] = AtlasManifest.Entry.new(doc.name, svgart_path, variant_name, effective_tags, 0, Rect2i())
			print("baked %s: %dx%d (canvas_cells=%d)" % [key, bake_cells, bake_cells, wrapped.canvas_cells])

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

	var sdf_pages := AtlasWriter.compose_pages(packed.placements, sdf_images, page_count, page_size, padding)
	var color_pages := AtlasWriter.compose_pages(packed.placements, color_images, page_count, page_size, padding)
	var sdf_page_files := AtlasWriter.write_pages(sdf_pages, target_dir, AtlasExportCoordinator.SDF_PAGE_BASE_NAME)
	var color_page_files := AtlasWriter.write_pages(color_pages, target_dir, AtlasExportCoordinator.COLOR_PAGE_BASE_NAME)

	var shader_path := target_dir.path_join(AtlasExportCoordinator.SHADER_FILENAME)
	var f := FileAccess.open(shader_path, FileAccess.WRITE)
	f.store_string(GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC)
	f.close()

	var manifest_path := target_dir.path_join("atlas_manifest.json")
	AtlasManifest.write(final_entries, sdf_page_files, color_page_files, page_size,
		AtlasExportCoordinator.SHADER_FILENAME, GamePreviewRenderer.SDF_SPREAD_CELLS, manifest_path)

	print("exported %d variant(s) across %d page(s) -> %s" % [final_entries.size(), page_count, target_dir])
	quit()
