class_name AtlasManifest
extends RefCounted
## Pure JSON shape builder + thin writer for atlas_manifest.json — the game-facing manifest for
## Atlas Export, mapping every exported asset (one store entry, or one entry per colour variant) to
## its baked atlas page + pixel region. Also the sole persisted bookkeeping for
## AtlasExportCoordinator.run_export's whole-asset cache.
##
## Current format:
## - Every asset bakes to TWO parallel pages — an SDF page and a color page — sharing the exact same
##   `page`/`rect` (one AtlasPacker.pack() call, two AtlasWriter.compose_pages() calls fed the same
##   placements). `shader`/`spread_cells` document how the game rebuilds the crisp edge from them —
##   see .claude/docs/PREVIEW_CRISP_EDGES.md.
## - `page_size` is only the packing cap: each written page PNG is cropped to its occupied content
##   (AtlasWriter.trim_pages), so a UV lookup normalizes by `page_dims[page]`, not `page_size`.
## - `content_hash` (AssetStore.content_hash of the stored entry) keys the cache: an unchanged asset
##   skips baking and has its pixels cropped straight from the previous pages, which must still match
##   `sdf_page_md5`/`color_page_md5` (a page rewritten without its manifest would otherwise hand back
##   a region of a different layout). `exported_at` stamps the run.
## - `render_category`/`creature_facing`/`tile_period`/`terrain_family` come from the AssetDocument
##   (a cache hit reuses the previous entry's values: a content-hash match proves them unchanged) and
##   drive AssetClassWriter's codegen. `variant_index` (-1: not a colour-variant bake) marks the N
##   siblings a creature with `color_variant_count > 1` bakes under one shared `source_path` (see
##   .claude/docs/CREATURE_COLOR_VARIANTS.md).
## - `size_cells`/`origin_cells` — the export frame in grid cells (ExportBounds). Texels per cell
##   differ between assets (GamePreviewRenderer.sdf_bake_dims), so the game needs the frame to place
##   every asset at one world scale and to know where its origin sits.
##
## `run_export` trusts no cached region unless the old manifest's `version` equals VERSION, so a
## change to the format OR to the bake math itself bumps VERSION: every asset re-bakes once. The
## per-version history lives in git.
const VERSION := 13

class Entry extends RefCounted:
	var asset_name: String
	var source_path: String
	var page: int
	var rect: Rect2i
	var content_hash: int
	var render_category: String
	var creature_facing: String
	var variant_index: int
	var tile_period: int
	var terrain_family: String
	## The export frame, grid cells: its size, and where its top-left sits in the asset's own grid --
	## `rect` spans exactly this frame.
	var size_cells: Vector2i
	var origin_cells: Vector2i

	func _init(p_asset_name: String, p_source_path: String, p_page: int, p_rect: Rect2i, p_content_hash: int,
			p_render_category: String = "", p_creature_facing: String = "", p_variant_index: int = -1,
			p_tile_period: int = 0, p_terrain_family: String = "", p_size_cells: Vector2i = Vector2i.ZERO,
			p_origin_cells: Vector2i = Vector2i.ZERO) -> void:
		asset_name = p_asset_name
		source_path = p_source_path
		page = p_page
		rect = p_rect
		content_hash = p_content_hash
		render_category = p_render_category
		creature_facing = p_creature_facing
		variant_index = p_variant_index
		tile_period = p_tile_period
		terrain_family = p_terrain_family
		size_cells = p_size_cells
		origin_cells = p_origin_cells


## Builds the manifest Dictionary (no disk IO) — kept separate from `write` so the shape itself
## is directly assertable in tests without a round-trip through disk/JSON.
static func build(entries: Array[Entry], sdf_page_files: PackedStringArray, color_page_files: PackedStringArray,
		page_size: int, page_dims: Array[Vector2i], shader_filename: String, spread_cells: float, exported_at: String,
		sdf_page_md5: PackedStringArray = PackedStringArray(),
		color_page_md5: PackedStringArray = PackedStringArray()) -> Dictionary:
	var assets: Dictionary = {}
	for e in entries:
		assets[e.asset_name] = {
			"source_path": e.source_path,
			"page": e.page,
			"rect": {"x": e.rect.position.x, "y": e.rect.position.y, "w": e.rect.size.x, "h": e.rect.size.y},
			"content_hash": e.content_hash,
			"render_category": e.render_category,
			"creature_facing": e.creature_facing,
			"variant_index": e.variant_index,
			"tile_period": e.tile_period,
			"terrain_family": e.terrain_family,
			"size_cells": {"w": e.size_cells.x, "h": e.size_cells.y},
			"origin_cells": {"x": e.origin_cells.x, "y": e.origin_cells.y},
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
		"version": VERSION,
		"page_size": page_size,
		"page_dims": dims,
		"shader": shader_filename,
		"spread_cells": spread_cells,
		"exported_at": exported_at,
		"sdf_pages": sdf_pages,
		"color_pages": color_pages,
		"sdf_page_md5": Array(sdf_page_md5),
		"color_page_md5": Array(color_page_md5),
		"assets": assets,
	}


static func write(entries: Array[Entry], sdf_page_files: PackedStringArray, color_page_files: PackedStringArray,
		page_size: int, page_dims: Array[Vector2i], shader_filename: String, spread_cells: float, exported_at: String, path: String,
		sdf_page_md5: PackedStringArray = PackedStringArray(),
		color_page_md5: PackedStringArray = PackedStringArray()) -> Error:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(JSON.stringify(build(entries, sdf_page_files, color_page_files, page_size, page_dims,
		shader_filename, spread_cells, exported_at, sdf_page_md5, color_page_md5), "\t"))
	f.close()
	return OK


## Pure reverse of `build` — reconstructs the typed shape a manifest JSON Dictionary describes.
## Never throws on a malformed/older-version/unrelated dict; `"ok"` is true iff `json_dict` at least
## looks like a real manifest (`has("assets")`, a Dictionary) — every other field falls back to an
## empty/zeroed default when `"ok"` is false, so a caller can always safely read the returned shape
## without an extra branch.
static func parse(json_dict: Dictionary) -> Dictionary:
	var empty := {
		"ok": false, "version": 0, "page_size": 0, "page_dims": [] as Array[Vector2i],
		"shader": "", "spread_cells": 0.0, "exported_at": "",
		"sdf_pages": PackedStringArray(), "color_pages": PackedStringArray(),
		"sdf_page_md5": PackedStringArray(), "color_page_md5": PackedStringArray(),
		"entries": {} as Dictionary[String, Entry],
	}
	if not json_dict.has("assets") or typeof(json_dict["assets"]) != TYPE_DICTIONARY:
		return empty

	var page_dims: Array[Vector2i] = []
	for d in (json_dict.get("page_dims", []) as Array):
		var dd := d as Dictionary
		page_dims.append(Vector2i(int(dd.get("w", 0)), int(dd.get("h", 0))))

	var sdf_pages := PackedStringArray()
	for p in (json_dict.get("sdf_pages", []) as Array):
		sdf_pages.append(String(p))
	var color_pages := PackedStringArray()
	for p in (json_dict.get("color_pages", []) as Array):
		color_pages.append(String(p))
	var sdf_md5 := PackedStringArray()
	for m in (json_dict.get("sdf_page_md5", []) as Array):
		sdf_md5.append(String(m))
	var color_md5 := PackedStringArray()
	for m in (json_dict.get("color_page_md5", []) as Array):
		color_md5.append(String(m))

	var entries: Dictionary[String, Entry] = {}
	for name in (json_dict["assets"] as Dictionary):
		var a := (json_dict["assets"] as Dictionary)[name] as Dictionary
		var r := a.get("rect", {}) as Dictionary
		var rect := Rect2i(int(r.get("x", 0)), int(r.get("y", 0)), int(r.get("w", 0)), int(r.get("h", 0)))
		var sc := a.get("size_cells", {}) as Dictionary
		var oc := a.get("origin_cells", {}) as Dictionary
		entries[name as String] = Entry.new(name as String, String(a.get("source_path", "")),
			int(a.get("page", 0)), rect, int(a.get("content_hash", -1)),
			String(a.get("render_category", "")), String(a.get("creature_facing", "")),
			int(a.get("variant_index", -1)), int(a.get("tile_period", 0)), String(a.get("terrain_family", "")),
			Vector2i(int(sc.get("w", 0)), int(sc.get("h", 0))), Vector2i(int(oc.get("x", 0)), int(oc.get("y", 0))))

	return {
		"ok": true,
		"version": int(json_dict.get("version", 0)),
		"page_size": int(json_dict.get("page_size", 0)),
		"page_dims": page_dims,
		"shader": String(json_dict.get("shader", "")),
		"spread_cells": float(json_dict.get("spread_cells", 0.0)),
		"exported_at": String(json_dict.get("exported_at", "")),
		"sdf_pages": sdf_pages,
		"color_pages": color_pages,
		"sdf_page_md5": sdf_md5,
		"color_page_md5": color_md5,
		"entries": entries,
	}


## Thin disk-IO counterpart to `write` — `parse`'s shape, `"ok": false` (never a thrown error) for a
## missing/unreadable/unparseable file, exactly the graceful-degrade a first-ever export (no prior
## manifest yet) or a manually-cleared target dir needs.
static func read(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return parse({})
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return parse({})
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) != TYPE_DICTIONARY:
		return parse({})
	return parse(parsed)
