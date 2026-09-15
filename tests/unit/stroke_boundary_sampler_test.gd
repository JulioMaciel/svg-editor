extends "res://tests/framework/test_case.gd"
## `StrokeBoundarySampler` -- face-fill geometry for the game-atlas bake. Edges have no stroke of
## their own to bake anymore (see CLAUDE.md / .claude/docs/BORDER_SHAPES.md); this collapsed to a
## thin wrapper over `FaceBoundarySampler`, so most of what's worth testing here is the
## dict-shape/gradient/offset/hidden plumbing `build()` adds on top, plus that a Border face (an
## ordinary FaceData with `border_of` set) bakes automatically like any other face.


func test_empty_doc_produces_no_polygons() -> void:
	var doc := AssetDocument.new()
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 0)
	assert_size(built["colors"], 0)
	assert_size(built["paint"], 0)
	assert_size(built["pattern_recipe_ids"], 0)
	assert_size(built["tint_target"], 0)


func test_flat_face_produces_one_polygon_with_no_paint_override() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1)
	assert_eq(built["colors"][0], Color.RED)
	assert_eq(built["pattern_recipe_ids"][0], -1)
	var paint: Array[Callable] = built["paint"]
	assert_false(paint[0].is_valid())
	assert_eq(built["polygons"][0], FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid)))


func test_border_face_bakes_automatically_as_its_own_polygon() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	TopologyOps.add_border(doc, fid)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 2)  # the shape's own fill + its border's


## The stroke bakes as its OWN index-parallel entry, appended right after its parent face's own
## entry, with the stroke's own color/paint/pattern/tint_target -- and (the `any_holes` trap, see
## FaceStroke's own doc comment) `holes` must stay index-parallel with `polygons`, non-empty here,
## since a CENTER band is an annulus.
func test_stroked_face_emits_a_second_entry_right_after_its_own() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_stroke(fid, 1.0, Color.BLUE, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 2)
	assert_eq(built["colors"][0], Color.RED)
	assert_eq(built["colors"][1], Color.BLUE)
	var paint: Array[Callable] = built["paint"]
	assert_false(paint[1].is_valid())
	assert_eq(built["pattern_recipe_ids"][1], -1)
	var tint_target: Array[bool] = built["tint_target"]
	assert_false(tint_target[1])
	assert_size(built["holes"], built["polygons"].size(), "holes must stay index-parallel with polygons")
	assert_not_empty(built["holes"][1], "a CENTER band is an annulus -- its inner ring must survive as a hole")


func test_strokeless_face_bakes_unchanged() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1)
	assert_eq(built["holes"], [])


func test_a_cutting_holes_own_stroke_bakes_while_its_polygon_still_does_not() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var hid := TopologyOps.add_hole(doc, fid)
	doc.faces.set_stroke(hid, 0.5, Color.GREEN, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var built := StrokeBoundarySampler.build(doc)
	# parent fill + the hole's own stroke band -- the hole itself never bakes as a polygon.
	assert_size(built["polygons"], 2)
	assert_eq(built["colors"][0], Color.RED)
	assert_eq(built["colors"][1], Color.GREEN)


func test_hidden_face_excluded() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var visible_fid := TopologyOps.add_default_shape(doc, Vector2i(2, 2), 1, layer, Color.RED)
	var hidden_fid := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 1, layer, Color.BLUE)
	TopologyOps.set_shape_hidden(doc, hidden_fid, true)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1)
	assert_eq(built["colors"][0], Color.RED)


func test_hidden_layer_excluded() -> void:
	var doc := AssetDocument.new()
	var visible_layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(2, 2), 1, visible_layer, Color.RED)
	var hidden_layer := doc.layers.add()
	doc.layers.set_visible(hidden_layer, false)
	TopologyOps.add_default_shape(doc, Vector2i(20, 20), 1, hidden_layer, Color.BLUE)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1)
	assert_eq(built["colors"][0], Color.RED)


func test_face_gradient_bakes_correct_color_at_a_known_interior_pixel() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	var fg := FaceGradient.new()
	fg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	fg.p0 = Vector2(0, 5)
	fg.p1 = Vector2(10, 5)
	doc.faces.set_gradient(fid, fg)
	var built := StrokeBoundarySampler.build(doc)
	var img := PolygonSdf.bake_color(built["polygons"], built["colors"], 10, 10, 1.0, [], [], built["paint"])
	var near_start := img.get_pixel(0, 5)  # world (0.5,5.5) -> t=0.05, mostly red
	assert_gt(near_start.r, 0.9)
	assert_lt(near_start.b, 0.1)
	var near_end := img.get_pixel(9, 5)  # world (9.5,5.5) -> t=0.95, mostly blue
	assert_gt(near_end.b, 0.9)
	assert_lt(near_end.r, 0.1)
	var mid := img.get_pixel(4, 5)  # world (4.5,5.5) -> t=0.45, a real red/blue blend
	assert_gt(mid.r, 0.0)
	assert_gt(mid.b, 0.0)


## `offset` must translate a gradient face's own axis in lockstep with its polygon -- a real bug
## otherwise (the axis silently detached from the shape it's meant to paint).
func test_gradient_axis_and_polygon_stay_aligned_after_translation() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	var fg := FaceGradient.new()
	fg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	fg.p0 = Vector2(0, 5)
	fg.p1 = Vector2(10, 5)
	doc.faces.set_gradient(fid, fg)
	var offset := Vector2(-3, -7)
	var built := StrokeBoundarySampler.build(doc, offset)
	var paint: Array[Callable] = built["paint"]
	# world point (0,5)+offset should read the same as the untranslated gradient sampled at (0,5).
	var got: Color = paint[0].call(Vector2(0, 5) + offset)
	var expected := fg.to_gradient().sample(fg.axis_t(Vector2(0, 5)))
	assert_eq(got, expected)


## INNER_BORDER's paint callable must sample using the polygon in the SAME (offset-applied) frame
## as the axis geometry -- unlike LINEAR/RADIAL, its axis_t needs the actual boundary, not just p0/p1.
func test_inner_border_gradient_paint_matches_axis_t_with_polygon() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	var fg := FaceGradient.new()
	fg.kind = FaceGradient.Kind.INNER_BORDER
	fg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	fg.p0 = Vector2(5, 5)
	fg.p1 = Vector2(6, 5)  # width = 1
	doc.faces.set_gradient(fid, fg)
	var offset := Vector2(-3, -7)
	var built := StrokeBoundarySampler.build(doc, offset)
	var paint: Array[Callable] = built["paint"]
	var poly: PackedVector2Array = built["polygons"][0]
	var world := Vector2(0.5, 5) + offset  # 0.5 deep from the x=0 edge, width=1 -> a partial blend
	var got: Color = paint[0].call(world)
	var expected := fg.to_gradient().sample(fg.axis_t(world, poly))
	assert_eq(got, expected)
	assert_ne(expected, fg.to_gradient().sample(0.0))  # sanity: not trivially edge-color everywhere


func test_pattern_recipe_reported_when_no_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_pattern(fid, 3)
	var built := StrokeBoundarySampler.build(doc)
	assert_eq(built["pattern_recipe_ids"][0], 3)


## Texture is independent of gradient now (2026-08-18, see CLAUDE.md "Hand-painted texture fill") --
## both `pattern_recipe_ids` AND `paint` are populated for the same face, which is exactly what
## PolygonSdf.bake_color's new composite branch looks for.
## A face with an explicit color on every corner gets a valid `paint` callable that samples each
## corner exactly at that corner's own position -- true regardless of which diagonal
## Geometry2D.triangulate_polygon picks for the quad, since an exact corner point always resolves
## to barycentric weight 1 for that corner in whichever triangle contains it (see
## VertexColorField._sample). See CLAUDE.md "Vertex/edge color paint".
func test_vertex_color_face_samples_each_painted_corner_exactly() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	doc.vertices.set_color(v1, Color.RED)
	doc.vertices.set_color(v2, Color.GREEN)
	doc.vertices.set_color(v3, Color.BLUE)
	doc.vertices.set_color(v4, Color.YELLOW)
	var built := StrokeBoundarySampler.build(doc)
	var paint: Array[Callable] = built["paint"]
	assert_true(paint[0].is_valid())
	assert_eq(paint[0].call(Vector2(0, 0)), Color.RED)
	assert_eq(paint[0].call(Vector2(10, 0)), Color.GREEN)
	assert_eq(paint[0].call(Vector2(10, 10)), Color.BLUE)
	assert_eq(paint[0].call(Vector2(0, 10)), Color.YELLOW)


## Only some corners painted -- the rest fall back to the face's own flat fill (not left transparent
## or defaulted to white), so a partially-painted face still looks sane.
func test_partial_vertex_color_falls_back_to_face_fill_at_unpainted_corner() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.MAGENTA)
	doc.vertices.set_color(v1, Color.RED)  # only v1 painted -- v2/v3 stay unpainted
	var built := StrokeBoundarySampler.build(doc)
	var paint: Array[Callable] = built["paint"]
	assert_true(paint[0].is_valid())
	assert_eq(paint[0].call(Vector2(0, 0)), Color.RED)
	assert_eq(paint[0].call(Vector2(4, 0)), Color.MAGENTA)
	assert_eq(paint[0].call(Vector2(4, 4)), Color.MAGENTA)


## Atlas Export's color-variant tint (see .claude/docs/CREATURE_COLOR_VARIANTS.md) only ever
## overrides the flat-fill fallback -- `tint_target` reflects FaceData.tint_target verbatim for a
## plain flat-fill face.
func test_tint_target_reflects_face_data_for_flat_fill() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_tint_target(fid, true)
	var built := StrokeBoundarySampler.build(doc)
	var tint_target: Array[bool] = built["tint_target"]
	assert_eq(tint_target[0], true)


func test_tint_target_defaults_false() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var built := StrokeBoundarySampler.build(doc)
	var tint_target: Array[bool] = built["tint_target"]
	assert_eq(tint_target[0], false)


## A tagged face whose flat-fill fallback is bypassed by something else (gradient, pattern, or a
## per-vertex color override) downgrades to false -- the tint would silently never apply otherwise,
## since PolygonSdf.bake_color only falls through to `colors[idx]` when nothing else claims the pixel.
func test_tint_target_downgrades_when_gradient_active() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_tint_target(fid, true)
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	var built := StrokeBoundarySampler.build(doc)
	var tint_target: Array[bool] = built["tint_target"]
	assert_eq(tint_target[0], false)


func test_tint_target_downgrades_when_pattern_linked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_tint_target(fid, true)
	doc.faces.set_pattern(fid, 3)
	var built := StrokeBoundarySampler.build(doc)
	var tint_target: Array[bool] = built["tint_target"]
	assert_eq(tint_target[0], false)


func test_tint_target_downgrades_when_vertex_color_overridden() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	doc.faces.set_tint_target(fid, true)
	doc.vertices.set_color(v1, Color.BLUE)
	var built := StrokeBoundarySampler.build(doc)
	var tint_target: Array[bool] = built["tint_target"]
	assert_eq(tint_target[0], false)


func test_pattern_recipe_reported_alongside_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_gradient(fid, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2))))
	doc.faces.set_pattern(fid, 3)
	var built := StrokeBoundarySampler.build(doc)
	assert_eq(built["pattern_recipe_ids"][0], 3)
	var paint: Array[Callable] = built["paint"]
	assert_true(paint[0].is_valid())


## --- SVG asset kind -----------------------------------------------------------------------------
## build() is one of only TWO places the export pipeline asks the model for geometry (the other is
## ExportBounds.compute), so an SVG document is routed to SvgFlatten right here and nothing
## downstream needs a per-kind branch. See .claude/docs/SVG_ASSETS.md.

func _svg_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.make_svg()
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(4, 0))
	sp.add_anchor(Vector2(4, 4))
	sp.add_anchor(Vector2(0, 4))
	var n := doc.svg.get_node(id)
	n.subpaths = [sp]
	n.fill = Color("112233")
	return doc


func test_an_svg_document_is_delegated_to_svg_flatten() -> void:
	var built := StrokeBoundarySampler.build(_svg_doc())
	assert_size(built["polygons"], 1)
	assert_eq(built["colors"][0], Color("112233"))


func test_the_svg_branch_returns_the_same_keys_as_the_grid_branch() -> void:
	var grid := StrokeBoundarySampler.build(AssetDocument.new())
	var svg := StrokeBoundarySampler.build(_svg_doc())
	for key in grid.keys():
		assert_has(svg.keys(), key)


func test_the_offset_argument_applies_to_an_svg_document_too() -> void:
	var built := StrokeBoundarySampler.build(_svg_doc(), Vector2(10, 0))
	assert_eq((built["polygons"][0] as PackedVector2Array)[0], Vector2(10, 0))


func test_a_hole_free_grid_document_reports_no_holes() -> void:
	# The key is always present so both kinds return one shape. A hole-free grid document collapses
	# back to `[]` rather than an array of N empty arrays, so its dict stays byte-identical to before
	# TopologyOps.add_hole existed.
	assert_empty(StrokeBoundarySampler.build(AssetDocument.new())["holes"])


## The actual functional gain: a cutting Hole's own polygon is pulled out of `polygons` entirely and
## returned as its parent's `holes[i]` entry instead -- see .claude/docs/HOLES.md.
func test_a_cutting_hole_is_pulled_into_its_parents_holes_entry() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var built := StrokeBoundarySampler.build(doc)
	# only the parent's polygon remains -- the hole's own polygon never appears
	assert_size(built["polygons"], 1)
	assert_eq(built["polygons"][0], FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid)))
	var holes: Array = built["holes"]
	assert_size(holes, 1)
	var parent_holes: Array = holes[0]
	assert_size(parent_holes, 1)
	assert_eq(parent_holes[0], FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(hole_id)))


## A recolored hole is no longer "cutting" (see TopologyOps.cutting_holes_by_parent) -- it reverts to
## baking as an ordinary polygon of its own, with no holes entry, same as before it was ever a hole.
func test_a_recolored_hole_bakes_as_its_own_polygon_again() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	doc.faces.set_fill(hole_id, Color(0, 1, 0, 0.6))
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 2)
	assert_empty(built["holes"])


func test_a_line_emits_its_band_after_every_face_entry() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 2)  # the face's own fill, then the line's band
	assert_eq(built["colors"][0], Color.RED)
	assert_eq(built["colors"][1], Color.BLUE)
	var paint: Array[Callable] = built["paint"]
	assert_false(paint[1].is_valid())
	assert_eq(built["pattern_recipe_ids"][1], -1)


func test_a_hidden_line_emits_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	doc.lines.set_hidden(lid, true)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 0)


func test_a_line_on_a_hidden_layer_emits_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add()
	doc.layers.set_visible(layer, false)
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 0)


func test_a_strokeless_line_emits_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	doc.lines.add(PackedInt32Array([v1, v2]), layer)  # default stroke_width=1.0 -- clear it
	var lid := doc.lines.ids()[0]
	doc.lines.clear_stroke(lid)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 0)


## A self-crossing chain can legitimately resolve to a band with a hole -- the caller's own
## `any_holes` flag must be set from a LINE's hole too, or build()'s return line collapses every
## band's hole away and an unrelated cutting-Hole's own entry would be discarded alongside it (the
## same trap `_append_stroke` documents for faces). Rather than gamble on which exact chain geometry
## makes offset_polyline itself return a hole-bearing band, this pins the propagation logic directly:
## an unrelated cutting Hole already sets any_holes -- a strokeless-of-holes Line pass appended AFTER
## it must never silently reset that flag back to false (the exact bug an `any_holes = _append_line
## (...)` overwrite, instead of the correct `if _append_line(...): any_holes = true`, would cause).
func test_a_line_with_no_hole_of_its_own_does_not_erase_an_earlier_faces_hole_flag() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_hole(doc, fid)
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 1.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var built := StrokeBoundarySampler.build(doc)
	assert_not_empty(built["holes"], "the face's cutting-hole entry must survive the line pass appended after it")
