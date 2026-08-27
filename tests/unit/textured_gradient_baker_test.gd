extends "res://tests/framework/node_test_case.gd"
## TexturedGradientBaker: pure parts only, same scoping as texture_baker_test.gd -- the actual bake
## (TextureBaker.get_texture -> SubViewport render) needs real GPU rendering and isn't exercised
## under the headless dummy renderer; verified by running the EXE instead. Covered here: the
## cache-key composition (recipe/pattern identity/gradient/bbox/polygon all feed it, so any change
## invalidates) and the cache-hit / invalidate / no-baker-set bookkeeping (none of which fall
## through to an actual bake).
##
## 2026-08-19 (9): switched from `TextureBaker.bake_now` (a one-shot primitive its own doc comment
## scopes to non-redraw-loop callers -- calling it here bypassed TextureBaker's own queue and the
## composite could silently never resolve) to `TextureBaker.get_texture` (the real queued/cached
## entry point). The class is synchronous now -- no more `_pending`/`baked` signal of its own,
## CanvasView already redraws off `TextureBaker.baked` directly. `_key` gained a `pattern_tex` param
## (its identity stands in for "recipe + tint + current graph content").
##
## 2026-08-20 (10): `get_texture`/`_key` gained a `px_per_cell` param -- `pat_uv` must convert
## `world_bbox`'s grid-cell units to real pixels before dividing by `recipe.tiling` (which is
## defined in pixels), same conversion `CanvasView._face_uvs` already does. See this class's own
## header comment for the full bug.
##
## `get_texture`/`_key` also gained a `polygon` param alongside INNER_BORDER's addition to
## FaceGradient -- axis_t's INNER_BORDER branch needs the actual boundary, not just fg/world_bbox,
## so a reshape that doesn't move the bbox extremes must still bust the cache. Existing LINEAR/
## RADIAL callers pass an arbitrary (possibly empty) polygon here since it's unused for those kinds.


func _recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color.GREEN, 16.0)


func _gradient() -> FaceGradient:
	return FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))


## A LINEAR gradient whose every stop is the same flat color -- `to_gradient().sample(t)` is
## constant regardless of `t`, isolating the pattern's own UV frequency from the tint sweep for
## test_get_texture_scales_pattern_uv_by_px_per_cell below.
func _flat_white_gradient() -> FaceGradient:
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.LINEAR
	fg.p0 = Vector2.ZERO
	fg.p1 = Vector2(1, 0)
	fg.add_stop(0.0, Color.WHITE)
	fg.add_stop(1.0, Color.WHITE)
	return fg


func test_get_texture_returns_null_when_no_baker_set() -> void:
	var b := TexturedGradientBaker.new()
	assert_null(b.get_texture(1, _recipe(1), _gradient(), Rect2(Vector2.ZERO, Vector2(4, 4)), PackedVector2Array(), 16.0))


## Regression for (10): `pat_uv` must scale by `px_per_cell` before dividing by `tiling`, or the
## pattern repeats `px_per_cell` times less often than it should (reported: a linked texture showed
## as one huge smoothed-out blob in the editor instead of the exported game asset's compact, correctly
## -scaled pattern). A 2x2 black/white checkerboard pattern tiled across a 2-world-cell-wide bbox at
## tiling=1.0/px_per_cell=4.0 should repeat 8 times across the bbox width -- far more black/white
## transitions along a scanline than the pre-fix math (missing the px_per_cell factor entirely) could
## ever produce over the same 2-cell range (at most ~4). Tint is pinned flat white so only the
## pattern's own frequency drives the transition count.
func test_get_texture_scales_pattern_uv_by_px_per_cell() -> void:
	var r := _recipe(20)
	r.tiling = 1.0
	var tb := TextureBaker.new()
	_mount(tb)
	var pattern_img := Image.create(2, 2, false, Image.FORMAT_RGBA8)
	pattern_img.set_pixel(0, 0, Color.BLACK)
	pattern_img.set_pixel(1, 0, Color.WHITE)
	pattern_img.set_pixel(0, 1, Color.WHITE)
	pattern_img.set_pixel(1, 1, Color.BLACK)
	var pattern_tex := ImageTexture.create_from_image(pattern_img)
	tb._cache[TextureBaker._key(r.id, Color.WHITE)] = {"hash": TextureBaker._graph_hash(r), "texture": pattern_tex}
	var b := TexturedGradientBaker.new()
	b.set_baker(tb)
	var bbox := Rect2(Vector2.ZERO, Vector2(2, 2))
	var tex := b.get_texture(1, r, _flat_white_gradient(), bbox, PackedVector2Array(), 4.0)
	assert_not_null(tex)
	var img: Image = tex.get_image()
	var y := img.get_height() / 2
	var transitions := 0
	var prev := img.get_pixel(0, y)
	for x in range(1, img.get_width()):
		var c := img.get_pixel(x, y)
		if (c.r > 0.5) != (prev.r > 0.5):
			transitions += 1
		prev = c
	assert_gt(transitions, 8)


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
	var key := TexturedGradientBaker._key(r, pattern_tex, fg, bbox, PackedVector2Array(), 16.0)
	b._cache[9] = {"key": key, "texture": ImageTexture.new()}
	assert_null(b.get_texture(9, r, fg, bbox, PackedVector2Array(), 16.0))


func test_invalidate_forgets_cached_entry() -> void:
	var b := TexturedGradientBaker.new()
	var r := _recipe(3)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	b._cache[5] = {"key": TexturedGradientBaker._key(r, pattern_tex, fg, bbox, PackedVector2Array(), 16.0), "texture": ImageTexture.new()}
	b.invalidate(5)
	assert_false(b._cache.has(5))


func test_key_differs_by_recipe_id() -> void:
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	assert_ne(TexturedGradientBaker._key(_recipe(10), pattern_tex, fg, bbox, PackedVector2Array(), 16.0), TexturedGradientBaker._key(_recipe(11), pattern_tex, fg, bbox, PackedVector2Array(), 16.0))


func test_key_differs_by_pattern_identity() -> void:
	var r := _recipe(14)
	var fg := _gradient()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var tex1 := ImageTexture.new()
	var tex2 := ImageTexture.new()
	assert_ne(TexturedGradientBaker._key(r, tex1, fg, bbox, PackedVector2Array(), 16.0), TexturedGradientBaker._key(r, tex2, fg, bbox, PackedVector2Array(), 16.0))


func test_key_differs_by_gradient_content() -> void:
	var r := _recipe(12)
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var pattern_tex := ImageTexture.new()
	var fg1 := _gradient()
	var fg2 := _gradient()
	fg2.stops[0].color = Color.RED
	assert_ne(TexturedGradientBaker._key(r, pattern_tex, fg1, bbox, PackedVector2Array(), 16.0), TexturedGradientBaker._key(r, pattern_tex, fg2, bbox, PackedVector2Array(), 16.0))


func test_key_differs_by_world_bbox() -> void:
	var r := _recipe(13)
	var fg := _gradient()
	var pattern_tex := ImageTexture.new()
	var bbox1 := Rect2(Vector2.ZERO, Vector2(4, 4))
	var bbox2 := Rect2(Vector2.ZERO, Vector2(8, 8))
	assert_ne(TexturedGradientBaker._key(r, pattern_tex, fg, bbox1, PackedVector2Array(), 16.0), TexturedGradientBaker._key(r, pattern_tex, fg, bbox2, PackedVector2Array(), 16.0))


func test_key_differs_by_px_per_cell() -> void:
	var r := _recipe(15)
	var fg := _gradient()
	var pattern_tex := ImageTexture.new()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	assert_ne(TexturedGradientBaker._key(r, pattern_tex, fg, bbox, PackedVector2Array(), 16.0), TexturedGradientBaker._key(r, pattern_tex, fg, bbox, PackedVector2Array(), 32.0))


## For INNER_BORDER, axis_t depends on the actual polygon shape (not just fg/world_bbox), so the key
## must fold in the polygon too -- otherwise a face reshaped without moving its bbox extremes (e.g.
## dragging one vertex inward) would silently reuse a stale composite.
func test_key_differs_by_polygon_content() -> void:
	var r := _recipe(16)
	var fg := _gradient()
	var pattern_tex := ImageTexture.new()
	var bbox := Rect2(Vector2.ZERO, Vector2(4, 4))
	var poly1 := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var poly2 := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(2, 2), Vector2(0, 4)])
	assert_ne(TexturedGradientBaker._key(r, pattern_tex, fg, bbox, poly1, 16.0), TexturedGradientBaker._key(r, pattern_tex, fg, bbox, poly2, 16.0))
