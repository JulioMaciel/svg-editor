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


func _recipe(id: int) -> TextureRecipe:
	return TextureRecipe.new(id, "Test", Color.GREEN, 16.0)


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
	var baker := TexturedVertexColorBaker.new()
	baker.set_baker(TextureBaker.new())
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
