class_name AtlasWriter
extends RefCounted
## Composes baked per-canvas Images into atlas page Images (pure CPU blit, no RenderingServer
## dependency — headless-testable with fabricated stand-in images), then writes them to disk as
## PNGs. Two separate seams per SvgWriter's "pure builder + thin file-IO" split.

## Blits each `images[placement.key]` into its packed `placement.rect` on the correct page, then
## pads a `padding`px gutter around it so adjacent atlas regions never bleed into each other under
## linear/mipmap texture filtering. A placement whose key is in `wrap_keys` (a terrain asset --
## AtlasExportCoordinator, keyed the same way both the SDF and COLOR passes share so
## AtlasPacker.scale_placements needs no changes) gets its gutter filled by WRAPPING to its own
## opposite edge (`_wrap_extend`) instead of duplicating the nearest edge pixel (`_edge_extend`) --
## edge-extend would otherwise blend a terrain tile's outermost texel row against a copy of itself
## instead of the content that actually sits there once the tile repeats, surviving as a faint seam
## even though TerrainWrap already baked the fill itself to tile correctly. See .claude/docs/TERRAINS.md.
static func compose_pages(placements: Array[AtlasPacker.Placement], images: Dictionary,
		page_count: int, page_size: int, padding: int = 0, wrap_keys: Dictionary = {}) -> Array[Image]:
	var pages: Array[Image] = []
	for _i in page_count:
		pages.append(Image.create(page_size, page_size, false, Image.FORMAT_RGBA8))
	for placement in placements:
		var src: Image = images.get(placement.key)
		if src == null:
			continue
		var page: Image = pages[placement.page]
		page.blit_rect(src, Rect2i(Vector2i.ZERO, src.get_size()), placement.rect.position)
		if padding > 0:
			if wrap_keys.has(placement.key):
				_wrap_extend(page, placement.rect, padding)
			else:
				_edge_extend(page, placement.rect, padding)
	return pages


## Duplicates `rect`'s own edge pixels outward by `padding`, left/right first (so top/bottom's
## wider pass — which also covers the corners — reads already-extended pixels at the rect's own
## top/bottom rows).
static func _edge_extend(page: Image, rect: Rect2i, padding: int) -> void:
	var w := page.get_width()
	var h := page.get_height()
	for dy in range(rect.size.y):
		var py := rect.position.y + dy
		var left_color := page.get_pixel(rect.position.x, py)
		var right_color := page.get_pixel(rect.position.x + rect.size.x - 1, py)
		for dx in range(1, padding + 1):
			var lx := rect.position.x - dx
			if lx >= 0 and lx < w:
				page.set_pixel(lx, py, left_color)
			var rx := rect.position.x + rect.size.x - 1 + dx
			if rx >= 0 and rx < w:
				page.set_pixel(rx, py, right_color)
	var x0 := maxi(rect.position.x - padding, 0)
	var x1 := mini(rect.position.x + rect.size.x - 1 + padding, w - 1)
	for px in range(x0, x1 + 1):
		var top_color := page.get_pixel(px, rect.position.y)
		var bottom_color := page.get_pixel(px, rect.position.y + rect.size.y - 1)
		for dy in range(1, padding + 1):
			var ty := rect.position.y - dy
			if ty >= 0 and ty < h:
				page.set_pixel(px, ty, top_color)
			var by := rect.position.y + rect.size.y - 1 + dy
			if by >= 0 and by < h:
				page.set_pixel(px, by, bottom_color)


## Like `_edge_extend`, but fills the gutter by WRAPPING to the rect's own opposite edge instead of
## duplicating the nearest edge pixel -- for a terrain placement (whose content TerrainWrap already
## baked to tile with period == rect.size), this is what makes the seam under linear filtering
## sample the CONTENT that actually sits there once the tile repeats, instead of a copy of itself.
## Each gutter pixel's source is computed independently via `posmod` against the rect's own
## width/height -- unlike `_edge_extend`, the two passes below have no read-after-write ordering
## dependency on each other (every source coordinate always lands back inside the rect's own
## original, untouched interior), so a diagonal corner gutter pixel wraps correctly in BOTH axes at
## once for free. `padding` may exceed `rect.size` (a small terrain tile under the default 2px
## packing padding, scaled up) -- `posmod` wraps around as many times as needed rather than
## assuming padding <= size.
static func _wrap_extend(page: Image, rect: Rect2i, padding: int) -> void:
	var w := page.get_width()
	var h := page.get_height()
	for dy in range(rect.size.y):
		var py := rect.position.y + dy
		for dx in range(1, padding + 1):
			var lx := rect.position.x - dx
			if lx >= 0 and lx < w:
				page.set_pixel(lx, py, page.get_pixel(rect.position.x + posmod(-dx, rect.size.x), py))
			var rx := rect.position.x + rect.size.x - 1 + dx
			if rx >= 0 and rx < w:
				page.set_pixel(rx, py, page.get_pixel(rect.position.x + posmod(rect.size.x - 1 + dx, rect.size.x), py))
	var x0 := maxi(rect.position.x - padding, 0)
	var x1 := mini(rect.position.x + rect.size.x - 1 + padding, w - 1)
	for px in range(x0, x1 + 1):
		var src_px := rect.position.x + posmod(px - rect.position.x, rect.size.x)
		for dy2 in range(1, padding + 1):
			var ty := rect.position.y - dy2
			if ty >= 0 and ty < h:
				page.set_pixel(px, ty, page.get_pixel(src_px, rect.position.y + posmod(-dy2, rect.size.y)))
			var by2 := rect.position.y + rect.size.y - 1 + dy2
			if by2 >= 0 and by2 < h:
				page.set_pixel(px, by2, page.get_pixel(src_px, rect.position.y + posmod(rect.size.y - 1 + dy2, rect.size.y)))


## Crops each full page down to the union of its own placements' rects (grown by `padding` on every
## side, clamped to the page's own bounds) — so a sparsely-filled page_size-capped page gets written
## at its actual occupied size instead of always the full square (see CLAUDE.md "Atlas Export").
## `sdf_pages`/`color_pages` share the same `placements`, so calling this once per set with the same
## placements+padding always produces identically-sized pages for both — the alignment invariant
## AtlasExportCoordinator already relies on for compose_pages carries over here for free.
static func trim_pages(pages: Array[Image], placements: Array[AtlasPacker.Placement], padding: int) -> Array[Image]:
	var bounds: Array[Rect2i] = []
	var has_bounds: Array[bool] = []
	for page in pages:
		bounds.append(Rect2i())
		has_bounds.append(false)
	for placement in placements:
		var grown := Rect2i(placement.rect.position - Vector2i(padding, padding),
			placement.rect.size + Vector2i(padding * 2, padding * 2))
		var page_rect := Rect2i(Vector2i.ZERO, pages[placement.page].get_size())
		grown = grown.intersection(page_rect)
		if has_bounds[placement.page]:
			bounds[placement.page] = bounds[placement.page].merge(grown)
		else:
			bounds[placement.page] = grown
			has_bounds[placement.page] = true
	var trimmed: Array[Image] = []
	for i in pages.size():
		trimmed.append(pages[i].get_region(bounds[i]) if has_bounds[i] else pages[i])
	return trimmed


## Crops `rect` out of the page PNG at `page_path`, for AtlasExportCoordinator's whole-asset export
## cache (an asset unchanged since the last export reuses its previously-baked pixels instead of
## re-baking). `page_cache` (required, no default — same shared-across-a-batch-run idiom
## AtlasExportCoordinator._build_pattern_arrays's own `cache` param already uses) memoizes
## `page_path -> Image` (or `null` on a load failure) so N cache-hit assets sharing one old page only
## ever hit disk once per export run.
##
## Never throws — returns `{"ok": false}` for a missing/unreadable page file, or a `rect` that isn't
## fully contained in the loaded image's own bounds (a stale manifest entry pointing past a page that
## was since re-cropped smaller, say). This is the one load-bearing safety property the whole caching
## feature depends on: one corrupt/stale cached page must degrade to a fresh bake for just that one
## asset, never crash the export or silently produce a garbage region.
static func load_cached_region(page_path: String, rect: Rect2i, page_cache: Dictionary) -> Dictionary:
	if not page_cache.has(page_path):
		var img := Image.new()
		var err := img.load(page_path)
		page_cache[page_path] = img if err == OK else null
	var full: Image = page_cache[page_path]
	if full == null:
		return {"ok": false}
	if not Rect2i(Vector2i.ZERO, full.get_size()).encloses(rect):
		return {"ok": false}
	return {"ok": true, "image": full.get_region(rect)}


## Writes each page as "<target_dir>/<base_name>_<index>.png", returning just the filenames
## (not full paths) in page order — directly usable as AtlasManifest's `page_files`.
static func write_pages(pages: Array[Image], target_dir: String, base_name: String) -> PackedStringArray:
	DirAccess.make_dir_recursive_absolute(target_dir)
	var files := PackedStringArray()
	for i in pages.size():
		var filename := "%s_%d.png" % [base_name, i]
		pages[i].save_png(target_dir.path_join(filename))
		files.append(filename)
	return files
