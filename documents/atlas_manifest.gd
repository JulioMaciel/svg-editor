class_name AtlasManifest
extends RefCounted
## Pure JSON shape builder + thin writer for atlas_manifest.json — the game-facing manifest for
## Atlas Export, mapping every exported asset (one .svgart file each) to its baked atlas page +
## pixel region.
##
## v3: each asset now bakes to TWO parallel atlas texture sets — an SDF page and a color page
## (see AtlasExportCoordinator/PolygonSdf/FaceBoundarySampler) — sharing the exact same `page`/
## `rect`, since both are packed from one AtlasPacker.pack() call and composed via two
## AtlasWriter.compose_pages() calls fed the same placements. `shader`/`spread_cells` document the
## game-facing contract for reconstructing the crisp edge from those two pages — see
## .claude/docs/PREVIEW_CRISP_EDGES.md.
##
## v4: `page_size` is now only the packing cap (the size AtlasPacker.pack() was capped at) — each
## written page PNG is cropped to its actual occupied content (AtlasWriter.trim_pages), so a UV
## lookup must normalize by that page's own `page_dims[page]` w/h, not the nominal `page_size` (see
## .claude/docs/PREVIEW_CRISP_EDGES.md "Atlas lookup").

class Entry extends RefCounted:
	var asset_name: String
	var source_path: String
	var page: int
	var rect: Rect2i

	func _init(p_asset_name: String, p_source_path: String, p_page: int, p_rect: Rect2i) -> void:
		asset_name = p_asset_name
		source_path = p_source_path
		page = p_page
		rect = p_rect


## Builds the manifest Dictionary (no disk IO) — kept separate from `write` so the shape itself
## is directly assertable in tests without a round-trip through disk/JSON.
static func build(entries: Array[Entry], sdf_page_files: PackedStringArray, color_page_files: PackedStringArray,
		page_size: int, page_dims: Array[Vector2i], shader_filename: String, spread_cells: float) -> Dictionary:
	var assets: Dictionary = {}
	for e in entries:
		assets[e.asset_name] = {
			"source_path": e.source_path,
			"page": e.page,
			"rect": {"x": e.rect.position.x, "y": e.rect.position.y, "w": e.rect.size.x, "h": e.rect.size.y},
		}
	var sdf_pages: Array = []
	for p in sdf_page_files:
		sdf_pages.append(p)
	var color_pages: Array = []
	for p in color_page_files:
		color_pages.append(p)
	var dims: Array = []
	for d in page_dims:
		dims.append({"w": d.x, "h": d.y})
	return {
		"version": 4,
		"page_size": page_size,
		"page_dims": dims,
		"shader": shader_filename,
		"spread_cells": spread_cells,
		"sdf_pages": sdf_pages,
		"color_pages": color_pages,
		"assets": assets,
	}


static func write(entries: Array[Entry], sdf_page_files: PackedStringArray, color_page_files: PackedStringArray,
		page_size: int, page_dims: Array[Vector2i], shader_filename: String, spread_cells: float, path: String) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(build(entries, sdf_page_files, color_page_files, page_size, page_dims, shader_filename, spread_cells), "\t"))
	f.close()
	return OK
