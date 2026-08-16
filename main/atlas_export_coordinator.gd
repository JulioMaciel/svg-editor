class_name AtlasExportCoordinator
extends Node
## Owns the Atlas Export batch pipeline (SRP, same downward-calls/upward-signals shape as
## TextureWorkspace/OutlineStylesController): given every asset in the in-memory AssetStore,
## materializes each into a fresh AssetDocument — never touching the shell's own live document —
## bakes each one's combined face-fill + stroke/line geometry (StrokeBoundarySampler, which also
## carries real per-pixel gradient fills — both previously flattened/invisible, see 2026-08-16's
## DEVLOG entry) into an SDF + color control-texture pair (PolygonSdf — see
## .claude/docs/PREVIEW_CRISP_EDGES.md),
## packs the results ONCE with AtlasPacker (pure geometry — both textures in a pair are always the
## same size, so one packing pass places both), composes/writes TWO parallel atlas page sets via
## AtlasWriter (sdf pages + color pages, same placements, so they can never drift out of alignment),
## writes the shared crisp_edges_atlas.gdshader once, and writes atlas_manifest.json via
## AtlasManifest. This is the ONE export path — see CLAUDE.md "Atlas Export" for why the old flat-
## baked CanvasBaker/per-canvas SvgExporter export was retired in favor of this, and "why it now runs
## autonomously off editor_shell's debounced export trigger instead of a manual selection dialog.

const PADDING_PX := 2
const SDF_PAGE_BASE_NAME := "atlas_sdf"
const COLOR_PAGE_BASE_NAME := "atlas_color"
const SHADER_FILENAME := "crisp_edges_atlas.gdshader"

var _library: TextureLibrary
## Own TextureBaker instance for hand-painted-texture faces (see CLAUDE.md "Texturized colors" /
## "Hand-painted texture fill") — deliberately NOT the shell's live-editing TextureWorkspace.baker.
## Export runs off its own independent debounce and can fire mid-edit; sharing one
## single-SubViewport/one-bake-at-a-time queue would make live-preview and export bakes
## stutter/starve each other.
var _pattern_baker := TextureBaker.new()


func _init() -> void:
	add_child(_pattern_baker)


func setup(library: TextureLibrary) -> void:
	_library = library


## Bakes + packs + writes every asset in `store` into the atlas target dir. page_size/target_dir are
## read straight from Settings — SettingsDialog is the only place they're edited now (see CLAUDE.md
## "Atlas Export"). Called by editor_shell's debounced auto-export trigger on every doc change, or
## immediately via the FILE_EXPORT shortcut's forced flush. Returns true on success — editor_shell's
## Autosaver-driven trigger uses this to decide whether to retry.
##
## A coroutine (uses `await` — see _build_pattern_arrays) only when the batch contains at least one
## hand-painted-texture face; a project with none never actually suspends, so export timing stays
## exactly as instantaneous as before this feature existed.
func run_export(store: AssetStore) -> bool:
	var page_size := Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE)
	var target_dir := Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)

	var items: Array[AtlasPacker.Item] = []
	var sdf_images: Dictionary = {}    # asset name -> Image
	var color_images: Dictionary = {}  # asset name -> Image
	var entries: Dictionary[String, AtlasManifest.Entry] = {}
	var used_names: Dictionary = {}  # asset name -> times seen, for collision auto-suffix
	var pattern_cache: Dictionary = {}  # "<recipe id>:<tint hex>" -> Image, memoized across this whole run

	for key in store.all_keys():
		var doc: AssetDocument = store.materialize(key)
		if doc == null:
			DebugLog.line("[atlas] failed to materialize %s" % key)
			continue
		var asset_name := _unique_asset_name(doc.name, used_names)
		var bounds := ExportBounds.compute(doc)
		var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
		var bake_w: int = dims["bake_w"]
		var bake_h: int = dims["bake_h"]
		var cell_size: float = dims["cell_size"]
		# Texel density the bake actually reconstructs at -- NOT AssetDocument.px_per_cell (the
		# unrelated SVG-export pixel scale). Only used internally by StrokeBoundarySampler to keep
		# StrokeRibbon's own cap-facet-count clamp sane at this resolution; every point it returns is
		# back in plain grid-cell space regardless.
		var texels_per_cell := 1.0 / maxf(cell_size, 0.0001)
		var built := StrokeBoundarySampler.build(doc, -Vector2(bounds.position), texels_per_cell)
		var polygons: Array[PackedVector2Array] = built["polygons"]
		var colors: Array[Color] = built["colors"]
		var paint: Array[Callable] = built["paint"]
		var pattern := await _build_pattern_arrays(doc, built["pattern_recipe_ids"], colors, pattern_cache)
		var sdf_img := PolygonSdf.bake(polygons, bake_w, bake_h, GamePreviewRenderer.SDF_SPREAD_CELLS, cell_size)
		var color_dims := GamePreviewRenderer.color_bake_dims(dims)
		var color_img := PolygonSdf.bake_color(polygons, colors, color_dims["bake_w"], color_dims["bake_h"],
			color_dims["cell_size"], pattern["images"], pattern["uv_scale"], paint)
		sdf_images[asset_name] = sdf_img
		color_images[asset_name] = color_img
		items.append(AtlasPacker.Item.new(asset_name, bake_w, bake_h))
		entries[asset_name] = AtlasManifest.Entry.new(asset_name, key, 0, Rect2i())

	if items.is_empty():
		return true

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
	# The color pass reuses the exact SAME layout, scaled up by COLOR_BAKE_MULTIPLIER (position, size,
	# page canvas, and padding gutter all scaled together) rather than a second AtlasPacker.pack()
	# call — see GamePreviewRenderer.color_bake_dims. The manifest still records the SDF-scale
	# page/rect numbers below (unchanged) — UV = rect / page_dims is the identical fraction either way.
	var color_multiplier := GamePreviewRenderer.COLOR_BAKE_MULTIPLIER
	var color_placements := AtlasPacker.scale_placements(packed.placements, color_multiplier)
	var color_padding := PADDING_PX * color_multiplier
	# A TIGHT canvas sized to the actual scaled content, not the nominal page_size cap (almost never
	# actually filled) times color_multiplier — that naive size would be enormously wasteful (e.g. a
	# 4096 page at 4x -> a 16384-square canvas, ~1GB, regardless of how little is actually on it).
	var color_canvas_size := AtlasPacker.placements_extent(color_placements) + color_padding
	var color_pages := AtlasWriter.compose_pages(color_placements, color_images, page_count,
		color_canvas_size, color_padding)
	# Crop each page down to its actual occupied content before writing — page_size stays only the
	# packing cap, not the shipped pixel size (see CLAUDE.md "Atlas Export").
	sdf_pages = AtlasWriter.trim_pages(sdf_pages, packed.placements, PADDING_PX)
	color_pages = AtlasWriter.trim_pages(color_pages, color_placements, color_padding)
	var page_dims: Array[Vector2i] = []
	for page in sdf_pages:
		page_dims.append(page.get_size())
	var sdf_page_files := AtlasWriter.write_pages(sdf_pages, target_dir, SDF_PAGE_BASE_NAME)
	var color_page_files := AtlasWriter.write_pages(color_pages, target_dir, COLOR_PAGE_BASE_NAME)

	var shader_err := _write_text(target_dir.path_join(SHADER_FILENAME), GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC)
	if shader_err != OK:
		DebugLog.line("[atlas] shader write FAILED (%d)" % shader_err)

	var manifest_path := target_dir.path_join("atlas_manifest.json")
	var manifest_err := AtlasManifest.write(final_entries, sdf_page_files, color_page_files, page_size,
		page_dims, SHADER_FILENAME, GamePreviewRenderer.SDF_SPREAD_CELLS, manifest_path)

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
	DebugLog.line("[atlas] exported %d asset(s) across %d page(s) -> %s%s" % [
		final_entries.size(), page_count, target_dir,
		(" (%d skipped: too large)" % skipped_count) if skipped_count > 0 else ""])

	return shader_err == OK and manifest_err == OK and textures_err == OK


## Builds PolygonSdf.bake_color's `pattern_images`/`pattern_uv_scale` arrays for `doc`, same
## order/indices as `colors` and `pattern_ids` (== StrokeBoundarySampler.build(doc)'s own
## "pattern_recipe_ids", the resolved tint/link for any face — strokes never carry one, always -1).
## `cache` (shared across the whole run_export batch) memoizes one bake per (recipe id, tint) pair —
## the same recipe+tint combo reused across many faces/files only ever renders once. A face with no
## link, or a link that no longer resolves (recipe deleted from another session), gets a null image
## entry — PolygonSdf.bake_color falls back to the flat colors[] swatch for those, same graceful
## degrade CanvasView's own live draw already has.
func _build_pattern_arrays(doc: AssetDocument, pattern_ids: Array[int], colors: Array[Color], cache: Dictionary) -> Dictionary:
	var images: Array[Image] = []
	var uv_scale: Array[float] = []
	for i in pattern_ids.size():
		var rid: int = pattern_ids[i]
		var recipe: TextureRecipe = _library.get_recipe(rid) if rid != -1 and _library != null else null
		if recipe == null:
			images.append(null)
			uv_scale.append(0.0001)
			continue
		var tint := colors[i]
		var cache_key := "%d:%s" % [rid, tint.to_html(true)]
		if not cache.has(cache_key):
			cache[cache_key] = await _pattern_baker.bake_now(recipe, tint)
		images.append(cache[cache_key])
		uv_scale.append(recipe.tiling / float(maxi(1, doc.px_per_cell)))
	return {"images": images, "uv_scale": uv_scale}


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
