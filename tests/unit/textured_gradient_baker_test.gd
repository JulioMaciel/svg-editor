extends "res://tests/framework/node_test_case.gd"
## TexturedGradientBaker: pure parts only, same scoping as texture_baker_test.gd -- the actual bake
## (TextureBaker.bake_now -> SubViewport render) needs real GPU rendering and isn't exercised under
## the headless dummy renderer; verified by running the EXE instead. Covered here: the cache-key
## composition (recipe/gradient/bbox all feed it, so any change invalidates), and the cache-hit /
## invalidate / no-baker-set bookkeeping (none of which fall through to an actual bake).


func _recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color.GREEN, 16.0)


func _gradient() -> FaceGradient:
	return FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))


func test_get_texture_returns_null_when_no_baker_set() -> void:
	var b := TexturedGradientBaker.new()
	assert_null(b.get_texture(1, _recipe(1), _gradient(), Rect2(Vector2.ZERO, Vector2(4, 4))))


func test_get_texture_is_a_cache_hit_when_key_matches() -> void:
	var b := TexturedGradientBaker.new()
	b.set_baker(TextureBaker.new())
	var r := _recipe(2)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var key := TexturedGradientBaker._key(r, fg, bbox)
	b._cache[9] = {"key": key, "texture": ImageTexture.new()}
	assert_not_null(b.get_texture(9, r, fg, bbox))


func test_invalidate_forgets_cached_entry() -> void:
	var b := TexturedGradientBaker.new()
	var r := _recipe(3)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	b._cache[5] = {"key": TexturedGradientBaker._key(r, fg, bbox), "texture": ImageTexture.new()}
	b._pending[5] = "stale"
	b.invalidate(5)
	assert_false(b._cache.has(5))
	assert_false(b._pending.has(5))


func test_key_differs_by_recipe_id() -> void:
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	assert_ne(TexturedGradientBaker._key(_recipe(10), fg, bbox), TexturedGradientBaker._key(_recipe(11), fg, bbox))


func test_key_differs_by_gradient_content() -> void:
	var r := _recipe(12)
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var fg1 := _gradient()
	var fg2 := _gradient()
	fg2.stops[0].color = Color.RED
	assert_ne(TexturedGradientBaker._key(r, fg1, bbox), TexturedGradientBaker._key(r, fg2, bbox))


func test_key_differs_by_world_bbox() -> void:
	var r := _recipe(13)
	var fg := _gradient()
	var bbox1 := Rect2(Vector2.ZERO, Vector2(4, 4))
	var bbox2 := Rect2(Vector2.ZERO, Vector2(8, 8))
	assert_ne(TexturedGradientBaker._key(r, fg, bbox1), TexturedGradientBaker._key(r, fg, bbox2))
