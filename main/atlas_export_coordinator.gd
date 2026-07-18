class_name AtlasExportCoordinator
extends Node
## Owns the Atlas Export batch pipeline (SRP, same downward-calls/upward-signals shape as
## TextureWorkspace/BorderStylesController): given a dialog's selection (file path -> selected
## canvas ids), loads each file fresh via DocumentIO — never touching the shell's active document —
## bakes every selected canvas's face geometry into an SDF + color control-texture pair
## (FaceBoundarySampler/PolygonSdf, the same analytic technique the Preview dock's Crisp toggle
## uses — see .claude/docs/PREVIEW_CRISP_EDGES.md), packs the results ONCE with AtlasPacker (pure
## geometry — both textures in a pair are always the same size, so one packing pass places both),
## composes/writes TWO parallel atlas page sets via AtlasWriter (sdf pages + color pages, same
## placements, so they can never drift out of alignment), writes the shared
## crisp_edges_atlas.gdshader once, and writes atlas_manifest.json via AtlasManifest. This is now
## the ONE export path — see CLAUDE.md "Preview dock Crisp edges" for why the old flat-baked
## CanvasBaker/per-canvas SvgExporter export was retired in favor of this.

const PADDING_PX := 2
const SDF_PAGE_BASE_NAME := "atlas_sdf"
const COLOR_PAGE_BASE_NAME := "atlas_color"
const SHADER_FILENAME := "crisp_edges_atlas.gdshader"

var _dialog: AtlasExportDialog
var _library: TextureLibrary
var _schema: TagSchema


func setup(dialog: AtlasExportDialog, library: TextureLibrary, schema: TagSchema) -> void:
	_dialog = dialog
	_library = library
	_schema = schema
	_dialog.export_requested.connect(_on_export_requested)


func open_dialog(projects_dir: String) -> void:
	var page_size := Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE)
	var target_dir := Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)
	_dialog.open(projects_dir, _schema, page_size, target_dir)


func _on_export_requested(selection: Dictionary, page_size: int, target_dir: String) -> void:
	Settings.set_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, page_size)
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, target_dir)

	var items: Array[AtlasPacker.Item] = []
	var sdf_images: Dictionary = {}    # key -> Image
	var color_images: Dictionary = {}  # key -> Image
	var entries: Dictionary[String, AtlasManifest.Entry] = {}
	var used_names: Dictionary = {}  # asset name -> times seen, for collision auto-suffix

	for path in selection:
		var doc: AssetDocument = DocumentIO.open(path)
		if doc == null:
			DebugLog.line("[atlas] failed to open %s" % path)
			continue
		var asset_name := _unique_asset_name(doc.name, used_names)
		var canvas_ids: PackedInt32Array = selection[path]
		for canvas_id in canvas_ids:
			var canvas := doc.get_canvas(canvas_id)
			if canvas == null:
				continue
			var variant_name := CanvasExporter.export_name(doc, canvas)
			var key := "%s/%s" % [asset_name, variant_name]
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
			# File-level doc.tags are the default every canvas inherits unless it sets its own value
			# for the same key (canvas wins on a shared key) — same merge CanvasExporter.export_all
			# used to do for variants.json, now the only place that inheritance survives since this
			# is the sole export path.
			var effective_tags: Dictionary = doc.tags.duplicate()
			effective_tags.merge(canvas.tags, true)
			entries[key] = AtlasManifest.Entry.new(asset_name, path, variant_name, effective_tags, 0, Rect2i())

	var packed := AtlasPacker.pack(items, page_size, PADDING_PX)
	var page_count := 0
	var final_entries: Array[AtlasManifest.Entry] = []
	for placement in packed.placements:
		page_count = maxi(page_count, placement.page + 1)
		var entry: AtlasManifest.Entry = entries[placement.key]
		entry.page = placement.page
		entry.rect = placement.rect
		final_entries.append(entry)

	var sdf_pages := AtlasWriter.compose_pages(packed.placements, sdf_images, page_count, page_size, PADDING_PX)
	var color_pages := AtlasWriter.compose_pages(packed.placements, color_images, page_count, page_size, PADDING_PX)
	var sdf_page_files := AtlasWriter.write_pages(sdf_pages, target_dir, SDF_PAGE_BASE_NAME)
	var color_page_files := AtlasWriter.write_pages(color_pages, target_dir, COLOR_PAGE_BASE_NAME)

	var shader_err := _write_text(target_dir.path_join(SHADER_FILENAME), GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC)
	if shader_err != OK:
		DebugLog.line("[atlas] shader write FAILED (%d)" % shader_err)

	var manifest_path := target_dir.path_join("atlas_manifest.json")
	AtlasManifest.write(final_entries, sdf_page_files, color_page_files, page_size,
		SHADER_FILENAME, GamePreviewRenderer.SDF_SPREAD_CELLS, manifest_path)

	# Re-exports the marker-color shader + registry alongside the atlas — cheap, idempotent, so the
	# game always has the current texture contract too. This is now the ONE export action, so it
	# folds in what editor_shell._export_textures() used to do on its own trigger (see
	# .claude/docs/PREVIEW_CRISP_EDGES.md).
	var textures_dir := target_dir.path_join("textures")
	var textures_err := TextureExport.write(_library, textures_dir)
	if textures_err == OK:
		DebugLog.line("[atlas] textures -> %s" % textures_dir)
	else:
		DebugLog.line("[atlas] textures FAILED (%d) %s" % [textures_err, textures_dir])

	var skipped_count := packed.skipped.size()
	DebugLog.line("[atlas] exported %d variant(s) across %d page(s) -> %s%s" % [
		final_entries.size(), page_count, target_dir,
		(" (%d skipped: too large)" % skipped_count) if skipped_count > 0 else ""])


## Auto-suffixes on asset-name collision (two different source files resolving to the same name)
## so the batch export keeps going rather than one asset silently overwriting the other.
func _unique_asset_name(name: String, used_names: Dictionary) -> String:
	var base := name if not name.is_empty() else "untitled"
	if not used_names.has(base):
		used_names[base] = 1
		return base
	var n: int = used_names[base] + 1
	used_names[base] = n
	var suffixed := "%s_%d" % [base, n]
	DebugLog.line("[atlas] asset name collision: '%s' -> '%s'" % [base, suffixed])
	return suffixed


static func _write_text(path: String, text: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(text)
	f.close()
	return OK
