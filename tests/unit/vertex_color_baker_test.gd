extends "res://tests/framework/test_case.gd"
## VertexColorBaker: cache-hit when a face's corners/colors/bbox are unchanged, rebuild when any of
## them change, invalidate bookkeeping, and pixel-content correctness. Regression coverage for the
## streaking bug fixed 2026-08-19 (2) -- see CLAUDE.md "Vertex/edge color paint" and
## .claude/docs/VERTEX_COLORS.md: the prior GPU-triangle-array implementation streaked on concave/
## curved shapes, so this bakes to an Image instead (same fix RADIAL gradient/TexturedGradientBaker
## already needed for the same "non-linear color function" reason). Unlike GradientBaker's own test
## file, `ImageTexture.create_from_image` is synchronous -- no deferred-build carve-out needed, so
## pixel content is asserted directly here.


func _triangle() -> PackedVector2Array:
	return PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)])


func _bbox() -> Rect2:
	return Rect2(Vector2(0, 0), Vector2(4, 4))


func test_get_texture_returns_a_texture() -> void:
	var baker := VertexColorBaker.new()
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var tex := baker.get_texture(1, _triangle(), colors, _bbox())
	assert_not_null(tex)


func test_get_texture_is_a_cache_hit_when_unchanged() -> void:
	var baker := VertexColorBaker.new()
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var tex1 := baker.get_texture(1, _triangle(), colors, _bbox())
	var tex2 := baker.get_texture(1, _triangle(), colors, _bbox())
	assert_eq(tex1, tex2)


func test_get_texture_rebuilds_when_colors_change() -> void:
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(1, _triangle(), PackedColorArray([Color.RED, Color.GREEN, Color.BLUE]), _bbox())
	var tex2 := baker.get_texture(1, _triangle(), PackedColorArray([Color.RED, Color.GREEN, Color.YELLOW]), _bbox())
	assert_ne(tex1, tex2)


func test_get_texture_rebuilds_when_corners_move() -> void:
	var baker := VertexColorBaker.new()
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var tex1 := baker.get_texture(1, _triangle(), colors, _bbox())
	var moved := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 5)])
	var tex2 := baker.get_texture(1, moved, colors, _bbox())
	assert_ne(tex1, tex2)


func test_invalidate_forgets_a_cached_entry() -> void:
	var baker := VertexColorBaker.new()
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	baker.get_texture(1, _triangle(), colors, _bbox())
	baker.invalidate(1)
	assert_false(baker._cache.has(1))


## Pixel-content correctness: near a painted corner's own position, the baked pixel should be close
## to that corner's color (some blur is expected -- one texel isn't infinitely small).
func test_baked_pixel_near_a_corner_approximates_that_corners_color() -> void:
	var baker := VertexColorBaker.new()
	var colors := PackedColorArray([Color.RED, Color.GREEN, Color.BLUE])
	var tex := baker.get_texture(1, _triangle(), colors, _bbox())
	var img := tex.get_image()
	# corner (0,0) maps to uv (0,0) -> texel (0,0), the RED corner
	var c := img.get_pixel(0, 0)
	assert_gt(c.r, 0.8)
	assert_lt(c.g, 0.2)
	assert_lt(c.b, 0.2)
