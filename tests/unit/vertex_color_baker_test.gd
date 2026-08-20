extends "res://tests/framework/test_case.gd"
## VertexColorBaker: cache-hit when a face's cheap content key is unchanged, rebuild when it
## changes, invalidate bookkeeping, and pixel-content correctness. Regression coverage for the
## streaking bug fixed 2026-08-19 (2) -- see CLAUDE.md "Vertex/edge color paint" and
## .claude/docs/VERTEX_COLORS.md: the prior GPU-triangle-array implementation streaked on concave/
## curved shapes, so this bakes to an Image instead (same fix RADIAL gradient/TexturedGradientBaker
## already needed for the same "non-linear color function" reason).
##
## The cache key is deliberately cheap (2026-08-19 (5) perf fix) -- built from `f.loop`'s own
## vertex positions/colors + each boundary edge's raw curve fields, NOT the dense curve-sampled
## point array `VertexColorField.boundary_corners_and_colors` produces. `test_cache_hit_does_not_
## rebuild_when_unrelated_doc_state_changes` is the actual regression guard: a document mutation
## that doesn't touch this face's own loop/edges at all must still be a cache hit.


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


func _bbox() -> Rect2:
	return Rect2(Vector2(0, 0), Vector2(4, 4))


func test_get_texture_returns_a_texture() -> void:
	var s := _doc_with_triangle()
	var baker := VertexColorBaker.new()
	var tex := baker.get_texture(s["fid"], s["doc"], s["doc"].faces.get_face(s["fid"]), _bbox())
	assert_not_null(tex)


func test_get_texture_is_a_cache_hit_when_unchanged() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f, _bbox())
	var tex2 := baker.get_texture(s["fid"], doc, f, _bbox())
	assert_eq(tex1, tex2)


func test_get_texture_rebuilds_when_a_vertex_color_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f, _bbox())
	doc.vertices.set_color(s["c"], Color.YELLOW)
	var tex2 := baker.get_texture(s["fid"], doc, f, _bbox())
	assert_ne(tex1, tex2)


func test_get_texture_rebuilds_when_a_vertex_moves() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f, _bbox())
	doc.vertices.set_pos(s["b"], Vector2i(5, 0))
	var tex2 := baker.get_texture(s["fid"], doc, f, _bbox())
	assert_ne(tex1, tex2)


## The actual perf regression guard: a document mutation that doesn't touch this face's own loop
## vertices/edges at all (a second, unrelated face's own color) must still hit the cache -- the
## cheap key only ever reads THIS face's own loop, so it can't be perturbed by unrelated state.
func test_cache_hit_ignores_unrelated_doc_state_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var other := doc.vertices.add(Vector2i(20, 20))
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f, _bbox())
	doc.vertices.set_color(other, Color.MAGENTA)
	var tex2 := baker.get_texture(s["fid"], doc, f, _bbox())
	assert_eq(tex1, tex2)


func test_invalidate_forgets_a_cached_entry() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	baker.get_texture(s["fid"], doc, f, _bbox())
	baker.invalidate(s["fid"])
	assert_false(baker._cache.has(s["fid"]))


## Pixel-content correctness: near a painted corner's own position, the baked pixel should be close
## to that corner's color (some blur is expected -- one texel isn't infinitely small).
func test_baked_pixel_near_a_corner_approximates_that_corners_color() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex := baker.get_texture(s["fid"], doc, f, _bbox())
	var img := tex.get_image()
	# corner (0,0) maps to uv (0,0) -> texel (0,0), the RED corner
	var c := img.get_pixel(0, 0)
	assert_gt(c.r, 0.8)
	assert_lt(c.g, 0.2)
	assert_lt(c.b, 0.2)
