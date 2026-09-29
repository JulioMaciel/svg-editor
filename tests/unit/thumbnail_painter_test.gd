extends "res://tests/framework/test_case.gd"
## ThumbnailPainter: the one art draw path of the Layers panel -- fit maths, the contrast well, the
## composite bbox and luminance.


func test_fit_centres_the_art_with_its_aspect() -> void:
	var xf := ThumbnailPainter.fit(Rect2(0, 0, 10, 5), Rect2(0, 0, 100, 100))
	assert_eq(xf["scale"], 10.0)
	assert_eq(xf["offset"], Vector2(0, 25))


## A shared extent fits that many cells across the rect, whatever the art's own size (relative scale).
func test_fit_with_an_extent_uses_the_shared_scale() -> void:
	var xf := ThumbnailPainter.fit(Rect2(0, 0, 10, 10), Rect2(0, 0, 100, 100), 40.0)
	assert_eq(xf["scale"], 2.5)
	assert_eq(xf["offset"], Vector2(37.5, 37.5))  # still centred on the art


func test_an_empty_rect_has_no_scale() -> void:
	assert_eq(ThumbnailPainter.fit(Rect2(0, 0, 4, 4), Rect2(0, 0, 0, 10))["scale"], 0.0)


func test_dark_art_gets_the_light_well() -> void:
	assert_eq(ThumbnailPainter.well_color(0.05), ThemeProvider.COLOR_THUMB_WELL_LIGHT)
	assert_eq(ThumbnailPainter.well_color(0.8), ThemeProvider.COLOR_CANVAS_BG)


func test_union_bbox_and_mean_lum_over_parts() -> void:
	var art := FlatArt.new()
	art.push_fill(PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]), Color.WHITE)
	var parts: Array[Dictionary] = [
		{"art": art, "bbox": Rect2(0, 0, 2, 2), "lum": 0.0, "area": 3.0},
		{"art": art, "bbox": Rect2(5, 5, 1, 1), "lum": 1.0, "area": 1.0},
	]
	assert_eq(ThumbnailPainter.union_bbox(parts), Rect2(0, 0, 6, 6))
	assert_eq(ThumbnailPainter.mean_lum(parts), 0.25)
	var none: Array[Dictionary] = []
	assert_eq(ThumbnailPainter.mean_lum(none), 1.0)
