class_name AtlasExportCoordinator
extends Node
## Owns the Atlas Export batch pipeline (SRP, same downward-calls/upward-signals shape as
## TextureWorkspace/BorderStylesController): given a dialog's selection (file path -> selected
## canvas ids), loads each file fresh via DocumentIO — never touching the shell's active document —
## bakes every selected canvas via CanvasBaker (fully resolving procedural texture-marker fills to
## real pixels, see CLAUDE.md "Atlas Export"), packs the results with AtlasPacker, composes/writes
## atlas pages via AtlasWriter, and writes atlas_manifest.json via AtlasManifest.

const PADDING_PX := 2
const PAGE_BASE_NAME := "atlas"

var _dialog: AtlasExportDialog
var _library: TextureLibrary
var _schema: TagSchema
var _baker: CanvasBaker


func setup(dialog: AtlasExportDialog, library: TextureLibrary, schema: TagSchema) -> void:
	_dialog = dialog
	_library = library
	_schema = schema
	_baker = CanvasBaker.new()
	add_child(_baker)
	_dialog.export_requested.connect(_on_export_requested)


func open_dialog(projects_dir: String) -> void:
	var page_size := Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE)
	var target_dir := Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)
	_dialog.open(projects_dir, _schema, page_size, target_dir)


func _on_export_requested(selection: Dictionary, page_size: int, target_dir: String) -> void:
	Settings.set_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, page_size)
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, target_dir)

	var items: Array[AtlasPacker.Item] = []
	var images: Dictionary = {}  # key -> Image
	var entries: Dictionary[String, AtlasManifest.Entry] = {}
	var used_names: Dictionary = {}  # asset name -> times seen, for collision auto-suffix
	var bake_failures: Array[String] = []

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
			var img: Image = await _baker.bake(canvas, _library)
			if img == null:
				bake_failures.append(key)
				continue
			images[key] = img
			items.append(AtlasPacker.Item.new(key, img.get_width(), img.get_height()))
			entries[key] = AtlasManifest.Entry.new(asset_name, path, variant_name, canvas.tags.duplicate(), 0, Rect2i())

	var packed := AtlasPacker.pack(items, page_size, PADDING_PX)
	var page_count := 0
	var final_entries: Array[AtlasManifest.Entry] = []
	for placement in packed.placements:
		page_count = maxi(page_count, placement.page + 1)
		var entry: AtlasManifest.Entry = entries[placement.key]
		entry.page = placement.page
		entry.rect = placement.rect
		final_entries.append(entry)

	var pages := AtlasWriter.compose_pages(packed.placements, images, page_count, page_size, PADDING_PX)
	var page_files := AtlasWriter.write_pages(pages, target_dir, PAGE_BASE_NAME)
	var manifest_path := target_dir.path_join("atlas_manifest.json")
	AtlasManifest.write(final_entries, page_files, page_size, manifest_path)

	var skipped_count := packed.skipped.size() + bake_failures.size()
	DebugLog.line("[atlas] exported %d variant(s) across %d page(s) -> %s%s" % [
		final_entries.size(), page_count, target_dir,
		(" (%d skipped: too large or failed to bake)" % skipped_count) if skipped_count > 0 else ""])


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
