extends "res://tests/framework/test_case.gd"
## InnerBorderGradientBaker: cache hit/miss/invalidate bookkeeping (same shape as
## textured_gradient_baker_test.gd) plus a direct pixel-content check -- unlike TexturedGradientBaker,
## this bake is plain synchronous CPU Image.create/set_pixel with no SubViewport/GPU dependency, so
## the actual rasterized content is testable headlessly too.


func _gradient() -> FaceGradient:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.p0 = Vector2(2, 2)
	fg.p1 = Vector2(3, 2)  # width = 1
	fg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	return fg


func _square() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])


func test_get_texture_bakes_edge_color_at_boundary_and_base_color_deep_interior() -> void:
	var b := InnerBorderGradientBaker.new()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var tex := b.get_texture(1, _gradient(), bbox, _square(), 16.0)
	assert_not_null(tex)
	var img: Image = tex.get_image()
	var size := img.get_width()
	var near_edge := img.get_pixel(0, size / 2)  # world x~0 -> on the boundary -> red
	assert_gt(near_edge.r, 0.9)
	assert_lt(near_edge.b, 0.1)
	var deep_interior := img.get_pixel(size / 2, size / 2)  # world (2,2) -> 2 deep, past width=1 -> blue
	assert_gt(deep_interior.b, 0.9)
	assert_lt(deep_interior.r, 0.1)


func test_invalidate_forgets_cached_entry() -> void:
	var b := InnerBorderGradientBaker.new()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	b._cache[7] = {"key": InnerBorderGradientBaker._key(_gradient(), bbox, _square(), 16.0), "texture": ImageTexture.new()}
	b.invalidate(7)
	assert_false(b._cache.has(7))


func test_key_differs_by_gradient_content() -> void:
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var fg1 := _gradient()
	var fg2 := _gradient()
	fg2.p1 = Vector2(3.5, 2)  # different width
	assert_ne(InnerBorderGradientBaker._key(fg1, bbox, _square(), 16.0), InnerBorderGradientBaker._key(fg2, bbox, _square(), 16.0))


func test_key_differs_by_world_bbox() -> void:
	var fg := _gradient()
	var bbox1 := Rect2(Vector2.ZERO, Vector2(4, 4))
	var bbox2 := Rect2(Vector2.ZERO, Vector2(8, 8))
	assert_ne(InnerBorderGradientBaker._key(fg, bbox1, _square(), 16.0), InnerBorderGradientBaker._key(fg, bbox2, _square(), 16.0))


## The key case unique to this baker: a reshape that doesn't move the bbox extremes (e.g. dragging
## one vertex inward) still changes distance-to-boundary everywhere, so it must bust the cache even
## though `world_bbox` is identical.
func test_key_differs_by_polygon_content_even_with_same_bbox() -> void:
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var poly1 := _square()
	var poly2 := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(2, 2), Vector2(0, 4)])
	assert_ne(InnerBorderGradientBaker._key(fg, bbox, poly1, 16.0), InnerBorderGradientBaker._key(fg, bbox, poly2, 16.0))


func test_key_differs_by_px_per_cell() -> void:
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	assert_ne(InnerBorderGradientBaker._key(fg, bbox, _square(), 16.0), InnerBorderGradientBaker._key(fg, bbox, _square(), 32.0))
