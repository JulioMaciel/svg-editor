class_name AtlasWriter
extends RefCounted
## Composes baked per-canvas Images into atlas page Images (pure CPU blit, no RenderingServer
## dependency — headless-testable with fabricated stand-in images), then writes them to disk as
## PNGs. Two separate seams per CanvasExporter/SvgWriter's "pure builder + thin file-IO" split.

## Blits each `images[placement.key]` into its packed `placement.rect` on the correct page, then
## edge-extends a `padding`px border around it (duplicating the nearest edge pixel outward) so
## adjacent atlas regions never bleed into each other under linear/mipmap texture filtering.
static func compose_pages(placements: Array[AtlasPacker.Placement], images: Dictionary,
		page_count: int, page_size: int, padding: int = 0) -> Array[Image]:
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
