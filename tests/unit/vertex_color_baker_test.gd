extends "res://tests/framework/test_case.gd"
## VertexColorBaker: cache-hit when a face's cheap content key is unchanged, rebuild when it
## changes, invalidate bookkeeping, and pixel-content correctness. Regression coverage for the
## streaking bug fixed 2026-08-19 (2) -- see CLAUDE.md "Vertex/edge color paint" and
## .claude/docs/VERTEX_COLORS.md: the prior GPU-triangle-array implementation streaked on concave/
## curved shapes, so this bakes to an Image instead (same fix RADIAL gradient/TexturedGradientBaker
## already needed for the same "non-linear color function" reason).
##
## The cache key is deliberately cheap (2026-08-19 (5)) -- built from `f.loop`'s own vertex
## positions/colors + each boundary edge's raw curve fields, NOT the dense curve-sampled point array
## `VertexColorField.boundary_corners_and_colors` produces. `test_cache_hit_ignores_unrelated_doc_
## state_changes` is that regression guard: a document mutation that doesn't touch this face's own
## loop/edges at all must still be a cache hit.
##
## The bbox is computed INTERNALLY from world-space geometry now (2026-08-19 (6)), not passed in by
## the caller -- `get_texture` no longer takes a `world_bbox` param at all, and `get_bbox` reads back
## whatever it computed. This is what fixed the "still broken on zooming" report: a bbox derived from
## the caller's own on-screen points (zoom-dependent sampling density) used to shift on every zoom
## tick and force a continuous rebake. Since the signature no longer accepts an external bbox, that
## whole class of bug is now structurally impossible, not just avoided by convention.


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


func test_get_texture_rebuilds_when_a_vertex_color_changes() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	doc.vertices.set_color(s["c"], Color.YELLOW)
	var tex2 := baker.get_texture(s["fid"], doc, f)
	assert_ne(tex1, tex2)


func test_get_texture_rebuilds_when_a_vertex_moves() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	var tex1 := baker.get_texture(s["fid"], doc, f)
	doc.vertices.set_pos(s["b"], Vector2i(5, 0))
	var tex2 := baker.get_texture(s["fid"], doc, f)
	assert_ne(tex1, tex2)


## The perf regression guard: a document mutation that doesn't touch this face's own loop
## vertices/edges at all (a second, unrelated face's own color) must still hit the cache -- the
## cheap key only ever reads THIS face's own loop, so it can't be perturbed by unrelated state.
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


## The zoom regression guard: get_texture has no way to accept a caller-supplied bbox at all, so
## repeated calls against unchanged geometry must be cache hits AND report the same bbox every time
## -- nothing about "how this happens to be viewed right now" can perturb either.
func test_repeated_calls_report_the_same_bbox() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	baker.get_texture(s["fid"], doc, f)
	var bbox1 := baker.get_bbox(s["fid"])
	baker.get_texture(s["fid"], doc, f)
	var bbox2 := baker.get_bbox(s["fid"])
	assert_eq(bbox1, bbox2)


## The bbox reported must actually span the triangle's own corners -- a sanity check on the
## internal world-space bbox derivation (VertexColorBaker._bbox_of over the dense boundary corners).
## Compares position/end directly rather than Rect2.has_point, which excludes points exactly on the
## rect's own far edge (half-open semantics) -- (4,4) is exactly that far corner here.
func test_bbox_spans_the_faces_own_corners() -> void:
	var s := _doc_with_triangle()
	var doc: AssetDocument = s["doc"]
	var f := doc.faces.get_face(s["fid"])
	var baker := VertexColorBaker.new()
	baker.get_texture(s["fid"], doc, f)
	var bbox := baker.get_bbox(s["fid"])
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
