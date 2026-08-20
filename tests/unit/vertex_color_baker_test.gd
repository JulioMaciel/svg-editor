extends "res://tests/framework/test_case.gd"
## VertexColorBaker: cache-hit when a face's content key is unchanged, rebuild when it changes,
## invalidate bookkeeping, and pixel-content correctness. See CLAUDE.md "Vertex/edge color paint"
## and .claude/docs/VERTEX_COLORS.md for the fuller history (2, 3, 4) — earlier bugs in the field
## math itself (streaking, endpoints-only glow).
##
## The definitive regression test here is `test_translating_the_whole_face_is_a_cache_hit`
## (2026-08-19 (7)): the bake/key both work in a LOCAL frame relative to `f.loop[0]`'s own current
## position, not absolute world coordinates — same architecture `GradientBaker` already uses (bake
## a position-independent pattern once, position it cheaply at draw time). Two earlier, narrower
## fixes ((5) a cheap redraw-frequency key, (6) an internally-computed zoom-stable bbox) each solved
## one reported trigger (idle redraw, zooming) without fixing this — moving a shape, the single most
## common gesture on any shape, still forced a full rebake, because the key and the baked pixels
## were both tied to absolute position. `test_cache_hit_ignores_unrelated_doc_state_changes` covers
## the (5)-era guard (a document mutation outside this face's own loop/edges is still a cache hit).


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


func test_get_texture_returns_a_texture() -> void:
	var s := _doc_with_triangle()
	var baker := VertexColorBaker.new()
	var tex := baker.get_texture(s["fid"], s["doc"], s["doc"].faces.get_face(s["fid"]))
	assert_not_null(tex)


func test_get_texture_is_a_cache_hit_when_unchanged() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	var tex2 := baker.get_texture(s["fid"], doc, f)
	assert_eq(tex1, tex2)


## The definitive fix's own regression test: dragging the whole shape (every vertex shifted by the
## same delta -- exactly what a Shape/Face-mode drag does) must NOT rebake at all, only the reported
## world-space bbox should move. This is the case that motivated the (7) rewrite.
func test_translating_the_whole_face_is_a_cache_hit() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	var bbox1 := baker.get_bbox(s["fid"], doc, f)
	var delta := Vector2(10, -3)
	for key in ["a", "b", "c"]:
		var vid: int = s[key]
		doc.vertices.set_pos(vid, doc.vertices.get_pos(vid) + delta)
	var tex2 := baker.get_texture(s["fid"], doc, f)
	var bbox2 := baker.get_bbox(s["fid"], doc, f)
	assert_eq(tex1, tex2)  # same shape, just moved -- no rebake needed
	assert_eq(bbox2.position, bbox1.position + delta)


func test_get_texture_rebuilds_when_a_vertex_color_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	doc.vertices.set_color(s["c"], Color.YELLOW)
	var tex2 := baker.get_texture(s["fid"], doc, f)
	assert_ne(tex1, tex2)


## Moving ONE vertex (not the whole shape) is a real reshape -- the triangle's own internal geometry
## changed, so this must still rebuild, unlike a rigid translation of every vertex together above.
func test_get_texture_rebuilds_on_a_genuine_reshape() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	doc.vertices.set_pos(s["b"], Vector2i(5, 0))
	var tex2 := baker.get_texture(s["fid"], doc, f)
	assert_ne(tex1, tex2)


## A document mutation that doesn't touch this face's own loop vertices/edges at all (a second,
## unrelated face's own color) must still hit the cache -- the key only ever reads THIS face's own
## loop, so it can't be perturbed by unrelated state.
func test_cache_hit_ignores_unrelated_doc_state_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var other := doc.vertices.add(Vector2i(20, 20))
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	doc.vertices.set_color(other, Color.MAGENTA)
	var tex2 := baker.get_texture(s["fid"], doc, f)
	assert_eq(tex1, tex2)


## The bbox reported must actually span the triangle's own corners -- a sanity check on the local
## bbox derivation (VertexColorBaker._bbox_of over the local-frame dense boundary corners) combined
## back with the current origin in get_bbox. Compares position/end directly rather than
## Rect2.has_point, which excludes points exactly on the rect's own far edge (half-open semantics).
func test_bbox_spans_the_faces_own_corners() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	baker.get_texture(s["fid"], doc, f)
	var bbox := baker.get_bbox(s["fid"], doc, f)
	assert_eq(bbox.position, Vector2(0, 0))
	assert_eq(bbox.end, Vector2(4, 4))


func test_invalidate_forgets_a_cached_entry() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	baker.get_texture(s["fid"], doc, f)
	baker.invalidate(s["fid"])
	assert_false(baker._cache.has(s["fid"]))


## Pixel-content correctness: near a painted corner's own position, the baked pixel should be close
## to that corner's color (some blur is expected -- one texel isn't infinitely small).
func test_baked_pixel_near_a_corner_approximates_that_corners_color() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex := baker.get_texture(s["fid"], doc, f)
	var img := tex.get_image()
	# corner (0,0) maps to uv (0,0) -> texel (0,0), the RED corner
	var c := img.get_pixel(0, 0)
	assert_gt(c.r, 0.8)
	assert_lt(c.g, 0.2)
	assert_lt(c.b, 0.2)
