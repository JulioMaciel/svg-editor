extends "res://tests/framework/test_case.gd"
## GradientBaker: cache-hit when a face's gradient content is unchanged, rebuild when it changes,
## invalidate bookkeeping. GradientTexture2D builds its Image via a deferred call (no GPU render
## needed, unlike TextureBaker's SubViewport bake), so the pixel content itself isn't asserted
## here — only the cache/hash bookkeeping, same carve-out as TextureBaker's own tests.


func _gradient() -> FaceGradient:
	return FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))


func test_get_texture_returns_a_texture() -> void:
	var baker := GradientBaker.new()
	var tex := baker.get_texture(1, _gradient())
	assert_not_null(tex)


func test_get_texture_is_a_cache_hit_when_unchanged() -> void:
	var baker := GradientBaker.new()
	var fg := _gradient()
	var tex1 := baker.get_texture(1, fg)
	var tex2 := baker.get_texture(1, fg)
	assert_eq(tex1, tex2)


func test_get_texture_rebuilds_when_stops_change() -> void:
	var baker := GradientBaker.new()
	var fg := _gradient()
	var tex1 := baker.get_texture(1, fg)
	fg.add_stop(0.5, Color.RED)
	var tex2 := baker.get_texture(1, fg)
	assert_ne(tex1, tex2)


func test_invalidate_forgets_a_cached_entry() -> void:
	var baker := GradientBaker.new()
	var fg := _gradient()
	baker.get_texture(1, fg)
	baker.invalidate(1)
	assert_false(baker._cache.has(1))


func test_get_preview_texture_returns_a_texture() -> void:
	var baker := GradientBaker.new()
	var tex := baker.get_preview_texture(_gradient(), FaceGradient.Kind.LINEAR)
	assert_not_null(tex)


func test_get_preview_texture_is_a_cache_hit_when_unchanged() -> void:
	var baker := GradientBaker.new()
	var fg := _gradient()
	var tex1 := baker.get_preview_texture(fg, FaceGradient.Kind.LINEAR)
	var tex2 := baker.get_preview_texture(fg, FaceGradient.Kind.LINEAR)
	assert_eq(tex1, tex2)


func test_get_preview_texture_rebuilds_when_stops_change() -> void:
	var baker := GradientBaker.new()
	var fg := _gradient()
	var tex1 := baker.get_preview_texture(fg, FaceGradient.Kind.LINEAR)
	fg.add_stop(0.5, Color.RED)
	var tex2 := baker.get_preview_texture(fg, FaceGradient.Kind.LINEAR)
	assert_ne(tex1, tex2)


func test_get_preview_texture_caches_linear_and_radial_independently() -> void:
	var baker := GradientBaker.new()
	var fg := _gradient()
	var linear_tex := baker.get_preview_texture(fg, FaceGradient.Kind.LINEAR)
	var radial_tex := baker.get_preview_texture(fg, FaceGradient.Kind.RADIAL)
	assert_ne(linear_tex, radial_tex)
	assert_eq(linear_tex.fill, GradientTexture2D.FILL_LINEAR)
	assert_eq(radial_tex.fill, GradientTexture2D.FILL_RADIAL)
