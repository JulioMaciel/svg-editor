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


func test_trim_pages_crops_to_single_placement_padded_bounds() -> void:
	var placements: Array[AtlasPacker.Placement] = [
		AtlasPacker.Placement.new("red", 0, Rect2i(4, 4, 8, 8)),
	]
	var pages := AtlasWriter.compose_pages(placements, {"red": _solid(Color.RED)}, 1, 32, 2)
	var trimmed := AtlasWriter.trim_pages(pages, placements, 2)
	assert_size(trimmed, 1)
	# Padded bounds: (4-2, 4-2) size (8+4, 8+4) = (2,2,12,12).
	assert_eq(trimmed[0].get_size(), Vector2i(12, 12))
	# Local (0,0) is global (2,2) — inside the edge-extended gutter, so still red.
	assert_eq(trimmed[0].get_pixel(0, 0), Color.RED)


func test_trim_pages_unions_multiple_placements_on_same_page() -> void:
	var placements: Array[AtlasPacker.Placement] = [
		AtlasPacker.Placement.new("red", 0, Rect2i(0, 0, 8, 8)),
		AtlasPacker.Placement.new("blue", 0, Rect2i(8, 0, 8, 8)),
	]
	var pages := AtlasWriter.compose_pages(placements, {"red": _solid(Color.RED), "blue": _solid(Color.BLUE)}, 1, 64)
	var trimmed := AtlasWriter.trim_pages(pages, placements, 0)
	assert_size(trimmed, 1)
	assert_eq(trimmed[0].get_size(), Vector2i(16, 8))


func test_trim_pages_trims_each_page_independently() -> void:
	var placements: Array[AtlasPacker.Placement] = [
		AtlasPacker.Placement.new("a", 0, Rect2i(0, 0, 8, 8)),
		AtlasPacker.Placement.new("b", 1, Rect2i(0, 0, 24, 16)),
	]
	var pages := AtlasWriter.compose_pages(placements, {"a": _solid(Color.RED), "b": _solid(Color.GREEN, 24, 16)}, 2, 64)
	var trimmed := AtlasWriter.trim_pages(pages, placements, 0)
	assert_size(trimmed, 2)
	assert_eq(trimmed[0].get_size(), Vector2i(8, 8))
	assert_eq(trimmed[1].get_size(), Vector2i(24, 16))


func test_load_cached_region_crops_from_written_page() -> void:
	var img := _solid(Color.RED, 16, 16)
	img.set_pixel(12, 4, Color.BLUE)  # a marker pixel inside the region we'll crop
	var dir := ROOT + "/pages"
	AtlasWriter.write_pages([img], dir, "atlas")
	var page_cache: Dictionary = {}
	var result := AtlasWriter.load_cached_region(dir.path_join("atlas_0.png"), Rect2i(8, 0, 8, 8), page_cache)
	assert_true(result["ok"])
	var cropped: Image = result["image"]
	assert_eq(cropped.get_size(), Vector2i(8, 8))
	assert_eq(cropped.get_pixel(4, 4), Color.BLUE)  # (12,4) in the full image -> (4,4) in the crop


func test_load_cached_region_returns_not_ok_for_missing_file() -> void:
	var page_cache: Dictionary = {}
	var result := AtlasWriter.load_cached_region(ROOT + "/nope.png", Rect2i(0, 0, 4, 4), page_cache)
	assert_false(result["ok"])


func test_load_cached_region_returns_not_ok_for_rect_outside_bounds() -> void:
	var dir := ROOT + "/pages"
	AtlasWriter.write_pages([_solid(Color.RED, 8, 8)], dir, "atlas")
	var page_cache: Dictionary = {}
	var result := AtlasWriter.load_cached_region(dir.path_join("atlas_0.png"), Rect2i(4, 4, 8, 8), page_cache)
	assert_false(result["ok"])


func test_load_cached_region_memoizes_across_calls() -> void:
	var dir := ROOT + "/pages"
	AtlasWriter.write_pages([_solid(Color.GREEN, 8, 8)], dir, "atlas")
	var page_path := dir.path_join("atlas_0.png")
	var page_cache: Dictionary = {}
	var first := AtlasWriter.load_cached_region(page_path, Rect2i(0, 0, 4, 4), page_cache)
	assert_true(first["ok"])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(page_path))
	# Second call must still succeed -- it should be served from page_cache, never re-hit disk.
	var second := AtlasWriter.load_cached_region(page_path, Rect2i(4, 4, 4, 4), page_cache)
	assert_true(second["ok"])
	assert_eq((second["image"] as Image).get_pixel(0, 0), Color.GREEN)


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
