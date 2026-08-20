extends "res://tests/framework/node_test_case.gd"
## TexturedVertexColorBaker: pure parts only, same scoping as textured_gradient_baker_test.gd -- the
## actual bake (TextureBaker.get_texture -> SubViewport render) needs real GPU rendering and isn't
## exercised under the headless dummy renderer; verified by running the EXE instead. Covered here:
## the cache-key composition (recipe/pattern identity/vertex-colors/edges all feed it, so any real
## change invalidates), its translation-invariance (the whole point of baking in a local frame --
## see VertexColorBaker's own (7) fix and this class's header comment), and the no-baker-set /
## invalidate bookkeeping.
##
## 2026-08-19 (9): switched from `TextureBaker.bake_now` (a one-shot primitive whose own doc
## comment scopes it to non-redraw-loop callers -- calling it from a redraw-triggered async `_bake`
## bypassed TextureBaker's own queue, and the composite never reliably resolved: this is why the
## texture stayed invisible in the editor canvas after v1 shipped) to `TextureBaker.get_texture`
## (the real queued/cached entry point). The class is synchronous now -- no more `_pending`/`baked`
## signal, `get_texture` gained a `pattern_tex` identity component in its key (see
## TexturedGradientBaker._key's own comment for why that's sufficient to also detect a graph edit).
##
## 2026-08-20 (10): `pat_uv` was missing a `* doc.px_per_cell` factor before dividing by
## `recipe.tiling` (which is defined in real pixels, not grid cells) -- see this class's own header
## comment for the full bug and test_get_texture_scales_pattern_uv_by_px_per_cell below for the
## regression coverage.


func _recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color.GREEN, 16.0)


## Mirrors the ACTUAL reported asset's face shape as closely as matters: a 10-vertex loop, 5
## painted vertices, one linked recipe id, no gradient -- verified directly against
## projects/library.svgartdb's own face "76" (fill ff50eaff, loop of 10, pattern_recipe 6, vertex
## colors 28ff23ff/ff1414ff on 5 of its 10 loop vertices, no "gradient" key).
func _decagon_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var ids: Array[int] = []
	for i in 10:
		var angle := TAU * float(i) / 10.0
		ids.append(doc.vertices.add(Vector2(cos(angle) * 5.0, sin(angle) * 5.0)))
	var fid := doc.faces.add(PackedInt32Array(ids), layer, Color("ff50eaff"))
	doc.vertices.set_color(ids[3], Color("28ff23ff"))
	doc.vertices.set_color(ids[5], Color("ff1414ff"))
	doc.vertices.set_color(ids[6], Color("ff1414ff"))
	doc.vertices.set_color(ids[7], Color("ff1414ff"))
	doc.vertices.set_color(ids[8], Color("ff1414ff"))
	return {"doc": doc, "fid": fid, "ids": ids}


## End-to-end regression for the reported "texture still not visible" bug. Every test above this
## one only ever checks key/cache BOOKKEEPING -- none of them actually populate TextureBaker's own
## cache, so get_texture always short-circuits to null before reaching any of the real compositing
## code. This one simulates TextureBaker having already baked its neutral/white pattern (a solid,
## easily-checked color standing in for the real GPU shader output -- this still can't exercise the
## actual shader render itself, same carve-out every other *_baker_test.gd in this suite already
## documents) and asserts get_texture returns a REAL, non-null, actually-composited texture once
## that pattern is available -- proving the full chain (TextureBaker.get_texture -> local-frame
## boundary sampling -> per-pixel multiply -> ImageTexture) runs without error end to end.
func test_get_texture_composites_once_the_underlying_pattern_is_available() -> void:
	var s := _decagon_doc()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(6)
	var tb := TextureBaker.new()
	_mount(tb)
	var pattern_img := Image.create(4, 4, false, Image.FORMAT_RGBA8)
	pattern_img.fill(Color(0.0, 1.0, 0.0, 1.0))  # solid green stand-in for the real shader pattern
	var pattern_tex := ImageTexture.create_from_image(pattern_img)
	tb._cache[TextureBaker._key(r.id, Color.WHITE)] = {"hash": TextureBaker._graph_hash(r), "texture": pattern_tex}
	var baker := TexturedVertexColorBaker.new()
	baker.set_baker(tb)
	var tex := baker.get_texture(s["fid"], doc, f, r)
	assert_not_null(tex)
	var bbox := baker.get_bbox(s["fid"], doc, f)
	assert_gt(bbox.size.x, 0.0)
	assert_gt(bbox.size.y, 0.0)
	var img: Image = tex.get_image()
	var center := img.get_pixel(img.get_width() / 2, img.get_height() / 2)
	assert_gt(center.a, 0.9)  # a real composite, not a blank/transparent image


func _doc_with_triangle() -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.WHITE)
	doc.vertices.set_color(a, Color.RED)
	doc.vertices.set_color(b, Color.GREEN)
	doc.vertices.set_color(c, Color.BLUE)
	return {"doc": doc, "fid": fid, "a": a, "b": b, "c": c}


## Regression for (10): `pat_uv` must scale by `doc.px_per_cell` before dividing by `tiling`, or the
## pattern repeats `px_per_cell` times less often than it should (reported: the linked texture showed
## as one huge smoothed-out blob in the editor instead of the exported game asset's compact, correctly
## -scaled pattern). Every corner is pinned to the same flat white so only the pattern's own UV
## frequency drives the transition count, not the vertex-color tint. A 2x2 black/white checkerboard
## pattern tiled at tiling=1.0/px_per_cell=4.0 across this triangle's 4x4-cell bbox should repeat
## many times across a scanline -- far more black/white transitions than the pre-fix math (missing
## the px_per_cell factor entirely) could ever produce over the same range.
func test_get_texture_scales_pattern_uv_by_px_per_cell() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	doc.px_per_cell = 4
	var f := doc.faces.get_face(s["fid"])
	doc.vertices.set_color(s["a"], Color.WHITE)
	doc.vertices.set_color(s["b"], Color.WHITE)
	doc.vertices.set_color(s["c"], Color.WHITE)
	var r := _recipe(21)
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
	var baker := TexturedVertexColorBaker.new()
	baker.set_baker(tb)
	var tex := baker.get_texture(s["fid"], doc, f, r)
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
	assert_gt(transitions, 16)


func test_get_texture_returns_null_when_no_baker_set() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := TexturedVertexColorBaker.new()
	assert_null(baker.get_texture(s["fid"], doc, f, _recipe(1)))


## get_texture always asks TextureBaker.get_texture(recipe, WHITE) for the underlying pattern FIRST
## -- under the headless dummy renderer no real bake ever completes, so a baker with a real
## TextureBaker set still returns null (there's nothing wrong here, no real GPU render happened).
## Verifiable end-to-end only by running the EXE.
func test_get_texture_returns_null_while_pattern_not_yet_baked() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var tb := TextureBaker.new()
	_mount(tb)  # a cache miss here queues a real TextureBaker bake -- needs _ready() to have built _viewport/_rect, or it errors once that queued coroutine resumes
	var baker := TexturedVertexColorBaker.new()
	baker.set_baker(tb)
	assert_null(baker.get_texture(s["fid"], doc, f, _recipe(2)))


func test_invalidate_forgets_a_cached_entry() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(3)
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var pattern_tex := ImageTexture.new()
	var baker := TexturedVertexColorBaker.new()
	baker._cache[s["fid"]] = {"key": TexturedVertexColorBaker._key(doc, f, r, pattern_tex, origin), "texture": ImageTexture.new(), "local_bbox": Rect2()}
	baker.invalidate(s["fid"])
	assert_false(baker._cache.has(s["fid"]))


func test_key_differs_by_recipe_id() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var pattern_tex := ImageTexture.new()
	var k1 := TexturedVertexColorBaker._key(doc, f, _recipe(10), pattern_tex, origin)
	var k2 := TexturedVertexColorBaker._key(doc, f, _recipe(11), pattern_tex, origin)
	assert_ne(k1, k2)


func test_key_differs_by_pattern_identity() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(14)
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var tex1 := ImageTexture.new()
	var tex2 := ImageTexture.new()
	assert_ne(TexturedVertexColorBaker._key(doc, f, r, tex1, origin), TexturedVertexColorBaker._key(doc, f, r, tex2, origin))


func test_key_differs_when_a_vertex_color_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(12)
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var pattern_tex := ImageTexture.new()
	var k1 := TexturedVertexColorBaker._key(doc, f, r, pattern_tex, origin)
	doc.vertices.set_color(s["c"], Color.YELLOW)
	var k2 := TexturedVertexColorBaker._key(doc, f, r, pattern_tex, origin)
	assert_ne(k1, k2)


## The whole point of (8): moving the shape (recomputing `origin` from the NEW f.loop[0] position,
## exactly what get_texture does every call) must produce the SAME key -- no rebake on a plain move,
## same property VertexColorBaker's own test covers for the non-textured case.
func test_key_is_unchanged_by_translating_the_whole_face() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(13)
	var pattern_tex := ImageTexture.new()
	var origin1 := doc.vertices.get_pos(int(f.loop[0]))
	var k1 := TexturedVertexColorBaker._key(doc, f, r, pattern_tex, origin1)
	var delta := Vector2(10, -3)
	for key in ["a", "b", "c"]:
		var vid: int = s[key]
		doc.vertices.set_pos(vid, doc.vertices.get_pos(vid) + delta)
	var origin2 := doc.vertices.get_pos(int(f.loop[0]))
	var k2 := TexturedVertexColorBaker._key(doc, f, r, pattern_tex, origin2)
	assert_eq(k1, k2)
