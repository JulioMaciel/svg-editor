extends "res://tests/framework/node_test_case.gd"
## TexturedGradientBaker: pure parts only, same scoping as texture_baker_test.gd -- the actual bake
## (TextureBaker.get_texture -> SubViewport render) needs real GPU rendering and isn't exercised
## under the headless dummy renderer; verified by running the EXE instead. Covered here: the
## cache-key composition (recipe/pattern identity/gradient/bbox all feed it, so any change
## invalidates) and the cache-hit / invalidate / no-baker-set bookkeeping (none of which fall
## through to an actual bake).
##
## 2026-08-19 (9): switched from `TextureBaker.bake_now` (a one-shot primitive its own doc comment
## scopes to non-redraw-loop callers -- calling it here bypassed TextureBaker's own queue and the
## composite could silently never resolve) to `TextureBaker.get_texture` (the real queued/cached
## entry point). The class is synchronous now -- no more `_pending`/`baked` signal of its own,
## CanvasView already redraws off `TextureBaker.baked` directly. `_key` gained a `pattern_tex` param
## (its identity stands in for "recipe + tint + current graph content").


func _recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color.GREEN, 16.0)


func _gradient() -> FaceGradient:
	return FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))


func test_get_texture_returns_null_when_no_baker_set() -> void:
	var b := TexturedGradientBaker.new()
	assert_null(b.get_texture(1, _recipe(1), _gradient(), Rect2(Vector2.ZERO, Vector2(4, 4))))


## get_texture always asks TextureBaker.get_texture(recipe, WHITE) for the underlying pattern
## FIRST, before ever consulting its own cache -- under the headless dummy renderer no real bake
## ever completes, so this returns null even with a pre-populated cache entry sitting right there
## (the actual cache-HIT path needs a real GPU-baked pattern texture, only verifiable by running the
## EXE). This test documents that ordering rather than a false "it works" from stale headless
## assumptions. See test_invalidate_forgets_cached_entry for this class's own dictionary bookkeeping.
func test_get_texture_returns_null_while_pattern_not_yet_baked_even_with_cache_populated() -> void:
	var b := TexturedGradientBaker.new()
	var tb := TextureBaker.new()
	_mount(tb)  # a cache miss here queues a real TextureBaker bake -- needs _ready() to have built _viewport/_rect, or it errors once that queued coroutine resumes
	b.set_baker(tb)
	var r := _recipe(2)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	var key := TexturedGradientBaker._key(r, pattern_tex, fg, bbox)
	b._cache[9] = {"key": key, "texture": ImageTexture.new()}
	assert_null(b.get_texture(9, r, fg, bbox))


func test_invalidate_forgets_cached_entry() -> void:
	var b := TexturedGradientBaker.new()
	var r := _recipe(3)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	b._cache[5] = {"key": TexturedGradientBaker._key(r, pattern_tex, fg, bbox), "texture": ImageTexture.new()}
	b.invalidate(5)
	assert_false(b._cache.has(5))


func test_key_differs_by_recipe_id() -> void:
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	assert_ne(TexturedGradientBaker._key(_recipe(10), pattern_tex, fg, bbox), TexturedGradientBaker._key(_recipe(11), pattern_tex, fg, bbox))


func test_key_differs_by_pattern_identity() -> void:
	var r := _recipe(14)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var tex1 := ImageTexture.new()
	var tex2 := ImageTexture.new()
	assert_ne(TexturedGradientBaker._key(r, tex1, fg, bbox), TexturedGradientBaker._key(r, tex2, fg, bbox))


func test_key_differs_by_gradient_content() -> void:
	var r := _recipe(12)
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	var fg1 := _gradient()
	var fg2 := _gradient()
	fg2.stops[0].color = Color.RED
	assert_ne(TexturedGradientBaker._key(r, pattern_tex, fg1, bbox), TexturedGradientBaker._key(r, pattern_tex, fg2, bbox))


func test_key_differs_by_world_bbox() -> void:
	var r := _recipe(13)
	var fg := _gradient()
	var pattern_tex := ImageTexture.new()
	var bbox1 := Rect2(Vector2.ZERO, Vector2(4, 4))
	var bbox2 := Rect2(Vector2.ZERO, Vector2(8, 8))
	assert_ne(TexturedGradientBaker._key(r, pattern_tex, fg, bbox1), TexturedGradientBaker._key(r, pattern_tex, fg, bbox2))
