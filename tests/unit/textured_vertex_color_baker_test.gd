extends "res://tests/framework/node_test_case.gd"
## TexturedVertexColorBaker: pure parts only, same scoping as textured_gradient_baker_test.gd -- the
## actual bake (TextureBaker.bake_now -> SubViewport render) needs real GPU rendering and isn't
## exercised under the headless dummy renderer; verified by running the EXE instead. Covered here:
## the cache-key composition (recipe/vertex-colors/edges all feed it, so any real change
## invalidates), its translation-invariance (the whole point of baking in a local frame -- see
## VertexColorBaker's own (7) fix and this class's header comment), and cache-hit/invalidate/
## no-baker-set bookkeeping (none of which fall through to an actual bake).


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


func test_get_texture_is_a_cache_hit_when_key_matches() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(2)
	var baker := TexturedVertexColorBaker.new()
	baker.set_baker(TextureBaker.new())
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var key := TexturedVertexColorBaker._key(doc, f, r, origin)
	baker._cache[s["fid"]] = {"key": key, "texture": ImageTexture.new(), "local_bbox": Rect2()}
	assert_not_null(baker.get_texture(s["fid"], doc, f, r))


func test_invalidate_forgets_cached_entry_and_pending() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := TexturedVertexColorBaker.new()
	baker._cache[s["fid"]] = {"key": "stale", "texture": ImageTexture.new(), "local_bbox": Rect2()}
	baker._pending[s["fid"]] = "stale"
	baker.invalidate(s["fid"])
	assert_false(baker._cache.has(s["fid"]))
	assert_false(baker._pending.has(s["fid"]))


func test_key_differs_by_recipe_id() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var k1 := TexturedVertexColorBaker._key(doc, f, _recipe(10), origin)
	var k2 := TexturedVertexColorBaker._key(doc, f, _recipe(11), origin)
	assert_ne(k1, k2)


func test_key_differs_when_a_vertex_color_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(12)
	var origin := doc.vertices.get_pos(int(f.loop[0]))
	var k1 := TexturedVertexColorBaker._key(doc, f, r, origin)
	doc.vertices.set_color(s["c"], Color.YELLOW)
	var k2 := TexturedVertexColorBaker._key(doc, f, r, origin)
	assert_ne(k1, k2)


## The whole point of (8): moving the shape (recomputing `origin` from the NEW f.loop[0] position,
## exactly what get_texture does every call) must produce the SAME key -- no rebake on a plain move,
## same property VertexColorBaker's own test_translating_the_whole_face_is_a_cache_hit covers.
func test_key_is_unchanged_by_translating_the_whole_face() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var r := _recipe(13)
	var origin1 := doc.vertices.get_pos(int(f.loop[0]))
	var k1 := TexturedVertexColorBaker._key(doc, f, r, origin1)
	var delta := Vector2(10, -3)
	for key in ["a", "b", "c"]:
		var vid: int = s[key]
		doc.vertices.set_pos(vid, doc.vertices.get_pos(vid) + delta)
	var origin2 := doc.vertices.get_pos(int(f.loop[0]))
	var k2 := TexturedVertexColorBaker._key(doc, f, r, origin2)
	assert_eq(k1, k2)
