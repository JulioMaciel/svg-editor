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
##
## `format` is the pages' own (L8 for the single-channel SDF set, PolygonSdf.SDF_FORMAT); a source in
## any other format is converted on a copy first, since `blit_rect` needs the two to match.
static func compose_pages(placements: Array[AtlasPacker.Placement], images: Dictionary,
		page_count: int, page_size: int, padding: int = 0, wrap_keys: Dictionary = {},
		format: Image.Format = Image.FORMAT_RGBA8) -> Array[Image]:
	var pages: Array[Image] = []
	for _i in page_count:
		pages.append(Image.create(page_size, page_size, false, format))
	for placement in placements:
		var src: Image = images.get(placement.key)
		if src == null:
			continue
		if src.get_format() != format:
			src = src.duplicate()
			src.convert(format)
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
##
## `expected_md5` (optional): the page's MD5 as the manifest recorded it -- a page whose file no longer
## hashes to it was rewritten since (a failed export that wrote pages but not its manifest, a hand
## edit), so its layout is not the one `rect` describes and it loads as missing.
static func load_cached_region(page_path: String, rect: Rect2i, page_cache: Dictionary,
		expected_md5: String = "") -> Dictionary:
	if not page_cache.has(page_path):
		var img: Image = null
		if FileAccess.file_exists(page_path) and (expected_md5.is_empty() or FileAccess.get_md5(page_path) == expected_md5):
			img = Image.new()
			if img.load(page_path) != OK:
				img = null
		page_cache[page_path] = img
	var full: Image = page_cache[page_path]
	if full == null:
		return {"ok": false}
	if not Rect2i(Vector2i.ZERO, full.get_size()).encloses(rect):
		return {"ok": false}
	return {"ok": true, "image": full.get_region(rect)}


## Writes each page as "<target_dir>/<base_name>_<index>.png". Returns `{"files", "md5", "error"}`:
## the filenames (not full paths) in page order — directly usable as AtlasManifest's `page_files` —
## each written file's MD5 (AtlasManifest's `*_page_md5`, what a later cache hit verifies a page
## against), and the first save error, OK when every page wrote.
static func write_pages(pages: Array[Image], target_dir: String, base_name: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(target_dir)
	var files := PackedStringArray()
	var md5 := PackedStringArray()
	var error := OK
	for i in pages.size():
		var filename := "%s_%d.png" % [base_name, i]
		var path := target_dir.path_join(filename)
		var err := pages[i].save_png(path)
		if err != OK and error == OK:
			error = err
		files.append(filename)
		md5.append(FileAccess.get_md5(path) if err == OK else "")
	return {"files": files, "md5": md5, "error": error}


## Deletes "<base_name>_<n>.png" (and its Godot `.import` sidecar) for every n >= `keep`, so a page an
## earlier, larger export wrote does not linger in the game project after the page count drops.
## Only ever touches files matching this exact pattern.
static func remove_stale_pages(target_dir: String, base_name: String, keep: int) -> void:
	var n := keep
	while FileAccess.file_exists(target_dir.path_join("%s_%d.png" % [base_name, n])):
		var path := target_dir.path_join("%s_%d.png" % [base_name, n])
		DirAccess.remove_absolute(path)
		if FileAccess.file_exists(path + ".import"):
			DirAccess.remove_absolute(path + ".import")
		n += 1


## Godot import settings every atlas page needs in the game project. The colour page is stored
## premultiplied (PolygonSdf.bake_color), and Godot's default `fix_alpha_border` rewrites the RGB of
## near-transparent texels from their opaque neighbours -- which the shader's un-premultiply then
## divides by a tiny alpha into a very bright fringe. Lossless, and never VRAM-compressed because a
## 3D use was detected: an SDF is precise data, not a picture. Mipmapped, for the shader's
## `filter_linear_mipmap` (see GamePreviewRenderer's shader doc).
const PAGE_IMPORT_PARAMS := {
	"compress/mode": "0",
	"detect_3d/compress_to": "0",
	"mipmaps/generate": "true",
	"process/fix_alpha_border": "false",
}


## Makes `png_path`'s `.import` sidecar carry every key of `params` under `[params]`: an existing file
## keeps everything else (its uid, remap, other params) and only these lines change; a missing one is
## created minimal, which Godot completes on its next import. Godot reimports when a `.import`
## changes, so the settings take effect on the game project's next scan.
static func ensure_import_params(png_path: String, params: Dictionary) -> Error:
	var import_path := png_path + ".import"
	var text := ""
	if FileAccess.file_exists(import_path):
		text = FileAccess.get_file_as_string(import_path)
	else:
		text = "[remap]\n\nimporter=\"texture\"\ntype=\"CompressedTexture2D\"\n\n[params]\n"
	var patched := patch_import_params(text, params)
	if patched == text:
		return OK
	var f := FileAccess.open(import_path, FileAccess.WRITE)
	if f == null:
		return FileAccess.get_open_error()
	f.store_string(patched)
	f.close()
	return OK


## `ensure_import_params`' pure half: `text` (a `.import` file) with every key of `params` set in its
## `[params]` section -- replaced in place where present, appended at the section's end where not
## (a `[params]` section is added when there is none).
static func patch_import_params(text: String, params: Dictionary) -> String:
	var lines := text.split("\n")
	var out := PackedStringArray()
	var in_params := false
	var seen: Dictionary = {}
	var had_section := false
	for line in lines:
		var stripped := line.strip_edges()
		if stripped.begins_with("[") and stripped.ends_with("]"):
			if in_params:
				_append_missing(out, params, seen)
			in_params = stripped == "[params]"
			had_section = had_section or in_params
			out.append(line)
			continue
		if in_params:
			var eq := stripped.find("=")
			var key := stripped.substr(0, eq) if eq > 0 else ""
			if params.has(key):
				out.append("%s=%s" % [key, params[key]])
				seen[key] = true
				continue
		out.append(line)
	if in_params:
		_append_missing(out, params, seen)
	elif not had_section:
		out.append("[params]")
		out.append("")
		_append_missing(out, params, seen)
	return "\n".join(out)


static func _append_missing(out: PackedStringArray, params: Dictionary, seen: Dictionary) -> void:
	# Keep a section's trailing blank line after the appended keys.
	var trailing := 0
	while out.size() > 0 and out[out.size() - 1].strip_edges().is_empty():
		out.remove_at(out.size() - 1)
		trailing += 1
	for key: String in params:
		if not seen.has(key):
			out.append("%s=%s" % [key, params[key]])
			seen[key] = true
	for _i in trailing:
		out.append("")
