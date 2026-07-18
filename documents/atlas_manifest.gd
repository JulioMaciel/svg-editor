class_name AtlasManifest
extends RefCounted
## Pure JSON shape builder + thin writer for atlas_manifest.json — the game-facing manifest for
## Atlas Export, mapping every exported asset's variants to their baked atlas page + pixel region.
## Mirrors VariantManifest's {"version":1,"variants":{...}} shape, nested one level deeper since
## this spans multiple source .svgart files rather than one document's own canvases.
##
## v2: each variant now bakes to TWO parallel atlas texture sets — an SDF page and a color page
## (see AtlasExportCoordinator/PolygonSdf/FaceBoundarySampler) — sharing the exact same `page`/
## `rect` per variant, since both are packed from one AtlasPacker.pack() call and composed via two
## AtlasWriter.compose_pages() calls fed the same placements. `shader`/`spread_cells` document the
## game-facing contract for reconstructing the crisp edge from those two pages — see
## .claude/docs/PREVIEW_CRISP_EDGES.md.

class Entry extends RefCounted:
	var asset_name: String
	var source_path: String
	var variant_name: String
	var tags: Dictionary
	var page: int
	var rect: Rect2i

	func _init(p_asset_name: String, p_source_path: String, p_variant_name: String,
			p_tags: Dictionary, p_page: int, p_rect: Rect2i) -> void:
		asset_name = p_asset_name
		source_path = p_source_path
		variant_name = p_variant_name
		tags = p_tags
		page = p_page
		rect = p_rect


## Builds the manifest Dictionary (no disk IO) — kept separate from `write` so the shape itself
## is directly assertable in tests without a round-trip through disk/JSON.
static func build(entries: Array[Entry], sdf_page_files: PackedStringArray, color_page_files: PackedStringArray,
		page_size: int, shader_filename: String, spread_cells: float) -> Dictionary:
	var assets: Dictionary = {}
	for e in entries:
		if not assets.has(e.asset_name):
			assets[e.asset_name] = {"source_path": e.source_path, "variants": {}}
		var variants: Dictionary = assets[e.asset_name]["variants"]
		variants[e.variant_name] = {
			"tags": e.tags.duplicate(),
			"page": e.page,
			"rect": {"x": e.rect.position.x, "y": e.rect.position.y, "w": e.rect.size.x, "h": e.rect.size.y},
		}
	var sdf_pages: Array = []
	for p in sdf_page_files:
		sdf_pages.append(p)
	var color_pages: Array = []
	for p in color_page_files:
		color_pages.append(p)
	return {
		"version": 2,
		"page_size": page_size,
		"shader": shader_filename,
		"spread_cells": spread_cells,
		"sdf_pages": sdf_pages,
		"color_pages": color_pages,
		"assets": assets,
	}


static func write(entries: Array[Entry], sdf_page_files: PackedStringArray, color_page_files: PackedStringArray,
		page_size: int, shader_filename: String, spread_cells: float, path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(build(entries, sdf_page_files, color_page_files, page_size, shader_filename, spread_cells), "\t"))
	f.close()
	return OK
