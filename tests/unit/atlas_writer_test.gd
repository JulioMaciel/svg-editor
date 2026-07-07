extends "res://tests/framework/temp_dir_test_case.gd"
## AtlasWriter: composes baked Images into atlas pages (pure blit), writes pages to disk as PNGs.


func _solid(color: Color, w: int = 8, h: int = 8) -> Image:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return img


func test_compose_pages_places_images_at_their_rects() -> void:
	var placements: Array[AtlasPacker.Placement] = [
		AtlasPacker.Placement.new("red", 0, Rect2i(0, 0, 8, 8)),
		AtlasPacker.Placement.new("blue", 0, Rect2i(8, 0, 8, 8)),
	]
	var images: Dictionary = {"red": _solid(Color.RED), "blue": _solid(Color.BLUE)}
	var pages := AtlasWriter.compose_pages(placements, images, 1, 32)
	assert_size(pages, 1)
	assert_eq(pages[0].get_pixel(4, 4), Color.RED)
	assert_eq(pages[0].get_pixel(12, 4), Color.BLUE)


func test_compose_pages_routes_to_correct_page_index() -> void:
	var placements: Array[AtlasPacker.Placement] = [
		AtlasPacker.Placement.new("a", 0, Rect2i(0, 0, 8, 8)),
		AtlasPacker.Placement.new("b", 1, Rect2i(0, 0, 8, 8)),
	]
	var images: Dictionary = {"a": _solid(Color.RED), "b": _solid(Color.GREEN)}
	var pages := AtlasWriter.compose_pages(placements, images, 2, 32)
	assert_size(pages, 2)
	assert_eq(pages[0].get_pixel(4, 4), Color.RED)
	assert_eq(pages[1].get_pixel(4, 4), Color.GREEN)


func test_edge_extend_duplicates_border_pixels_into_padding() -> void:
	var placements: Array[AtlasPacker.Placement] = [
		AtlasPacker.Placement.new("red", 0, Rect2i(4, 4, 8, 8)),
	]
	var images: Dictionary = {"red": _solid(Color.RED)}
	var pages := AtlasWriter.compose_pages(placements, images, 1, 32, 2)
	# Left/right/top/bottom padding strips should carry the edge color outward.
	assert_eq(pages[0].get_pixel(3, 8), Color.RED)
	assert_eq(pages[0].get_pixel(2, 8), Color.RED)
	assert_eq(pages[0].get_pixel(12, 8), Color.RED)
	assert_eq(pages[0].get_pixel(8, 3), Color.RED)
	assert_eq(pages[0].get_pixel(8, 12), Color.RED)
	# A corner of the padding zone should also pick up the edge color, not stay transparent.
	assert_eq(pages[0].get_pixel(3, 3), Color.RED)
	# Far outside the padding zone stays untouched (default-created transparent black).
	assert_eq(pages[0].get_pixel(0, 0), Color(0, 0, 0, 0))


func test_write_pages_round_trips_to_disk() -> void:
	var img := _solid(Color.GREEN, 16, 16)
	var pages: Array[Image] = [img]
	var dir := ROOT + "/pages"
	var files := AtlasWriter.write_pages(pages, dir, "atlas")
	assert_eq(files, PackedStringArray(["atlas_0.png"]))
	var path := dir.path_join("atlas_0.png")
	assert_true(FileAccess.file_exists(path))
	var loaded := Image.new()
	assert_eq(loaded.load(path), OK)
	assert_eq(loaded.get_size(), Vector2i(16, 16))
	assert_eq(loaded.get_pixel(0, 0), Color.GREEN)
