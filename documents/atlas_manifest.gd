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
##
## v5: each asset gains a `content_hash` (int, `AssetStore.content_hash`'s own `hash(JSON.stringify
## (...))` fingerprint of its stored entry) and the manifest gains a top-level `exported_at`
## timestamp — this manifest is now also the sole persisted bookkeeping for AtlasExportCoordinator
## .run_export's whole-asset caching (an unchanged-since-last-export asset skips baking entirely and
## has its pixels cropped straight from the previously-written pages instead), read back via the new
## `parse`/`read`. A pre-v5 manifest has no `content_hash` key on any asset — `parse` defaults that to
## `-1` (the same "no hash recorded" sentinel TextureBaker/GradientBaker's own caches already use),
## so every asset just naturally misses cache once right after the format upgrade, no migration code
## needed.
##
## v6: each asset gains `render_category`/`creature_family`/`creature_facing` — sourced from the
## matching `AssetDocument` fields at export-prep time (a fresh bake reads the materialized doc
## directly; a whole-asset cache hit reuses the previous manifest entry's own values verbatim, since
## a content-hash match already proves the doc — and thus these fields, now part of the hashed JSON —
## is unchanged). Replaces AssetClassNaming's old AssetStore virtual-path folder-convention parsing
## outright (see CLAUDE.md's Standing decision and `.claude/docs/GAME_ASSET_CLASSES.md`). A pre-v6
## asset entry has none of the 3 keys — `parse` defaults all three to `""`, same graceful-degrade the
## v5 `content_hash` bump already established.
##
## v7: `creature_family` removed again — a creature's grouping family is now derived straight from
## its own `asset_name` at codegen time (`AssetClassNaming.creature_family_from_name`), not stored
## separately. A pre-v7 asset entry's now-dead `creature_family` key is simply never read again.
##
## v8: gained `variant_index` (-1: not a color-variant bake) — a creature asset with
## `AssetDocument.color_variant_count > 1` and at least one `tint_target` face now bakes N sibling
## entries sharing one `source_path` (one per color variant, see AtlasExportCoordinator's per-key
## bake loop and .claude/docs/CREATURE_COLOR_VARIANTS.md), instead of the previous strict 1
## source_path : 1 entry assumption. Grouping siblings back together needs no new field beyond this
## one — filter entries by shared `source_path` at read time. A pre-v8 entry has no `variant_index`
## key, `parse` defaults it to `-1`, same graceful-degrade every prior version bump here used.
##
## v9: gained `tile_period` (int, default 0) / `terrain_family` (String, default "") -- sourced from
## the matching AssetDocument fields (see v6's own doc-comment paragraph for the general "fresh bake
## reads the doc, cache hit reuses the previous entry verbatim" pattern), read by AssetClassWriter's
## TerrainAssets codegen (AssetClassNaming.terrain_family_of) -- only meaningful when
## render_category == AssetClassNaming.RENDER_CATEGORY_TERRAIN. A pre-v9 entry has neither key --
## `parse` defaults tile_period to 0 and terrain_family to "", same graceful-degrade every prior
## version bump here used.

## v10: no format change at all -- the version bump exists to INVALIDATE the whole-asset export
## cache. `run_export`'s cache hit is keyed on an asset's `content_hash`, which fingerprints the
## stored document, not the bake that produced its pixels: a change to the baking math itself
## (2026-09-07's internal-seam antialiasing, `PolygonSdf.bake_color`'s `edge_samples`/`upscale`)
## would otherwise leave every unchanged asset shipping its stale pre-fix pixels forever. So
## `run_export` now requires the old manifest's `version` to equal `VERSION` before trusting any
## cached region, and any future bake-math change bumps this same constant instead of inventing its
## own invalidation flag.
##
## v11: no format change -- `PolygonSdf.bake` stopped cracking along seams between shapes that abut
## edge to edge (`PolygonSdf.seam_masks`, 2026-09-25: Subtract's flush trims, a Split's halves).
##
## v12 (2026-09-26): each asset gains `size_cells` ({"w","h"}) and `origin_cells` ({"x","y"}) -- its
## export frame in grid cells (ExportBounds). A rect's texels per cell differ between assets (8 up to
## a 32-cell frame, fewer past it: GamePreviewRenderer.sdf_bake_dims), so the game could not otherwise
## place two assets at one world scale, nor know where an asset's own origin sits. The manifest gains
## `sdf_page_md5`/`color_page_md5` (each written page's MD5), which a cache hit must match before it
## crops pixels out of a page: a page rewritten without its manifest (a failed write, a hand edit)
## otherwise handed back a region of a DIFFERENT layout. Also a bake change -- see-through fills
## composite over what lies beneath, layer opacity bakes, thin detail survives the flat fast path,
## curves sample at the bake's own density.
const VERSION := 12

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
	## The export frame, grid cells (v12): its size, and where its top-left sits in the asset's own
	## grid -- `rect` spans exactly this frame. ZERO size = unknown (a pre-v12 entry).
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
## without an extra branch. A pre-v5 asset entry (no `"content_hash"` key) reconstructs with
## `content_hash == -1` — see this file's own v5 doc-comment paragraph for why that's deliberate.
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
