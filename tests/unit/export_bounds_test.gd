extends "res://tests/framework/test_case.gd"
## ExportBounds: tile_period>0 short-circuits to the exact declared period (byte-identical to the
## old fixed-canvas behavior); a freeform (tile_period==0) doc computes its export region from real
## geometry — vertex hull + curved-edge sample overshoot, padded by a flat slack margin (edges have
## no stroke width of their own anymore, see CLAUDE.md / .claude/docs/BORDER_SHAPES.md), rounded
## outward to whole cells. Visible geometry is scoped to actual FACE boundaries now (every edge is
## always part of some face's loop by construction) -- fixtures build real shapes, not bare edges.


func test_tile_period_short_circuits_ignoring_geometry() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 16
	doc.vertices.add(Vector2i(100, 100))  # far outside [0,16] -- must be ignored entirely
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(0, 0, 16, 16))


func test_empty_freeform_doc_falls_back_to_minimal_region() -> void:
	var doc := AssetDocument.new()
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(0, 0, ExportBounds.EMPTY_FALLBACK_CELLS, ExportBounds.EMPTY_FALLBACK_CELLS))


## A bare vertex/edge with no owning face contributes nothing visible to the export -- its vertices
## are excluded from the bounds just like hidden-layer geometry is, so a doc with only a faceless edge
## falls back to the same minimal empty region.
func test_faceless_edge_excluded_from_bounds() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(-5, -3))
	var v2 := doc.vertices.add(Vector2i(-1, -3))
	doc.edges.add(v1, v2, doc.layers.order()[0])
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(0, 0, ExportBounds.EMPTY_FALLBACK_CELLS, ExportBounds.EMPTY_FALLBACK_CELLS))


## Flat SLACK_CELLS(1) margin on every side of a shape's straight vertex hull.
func test_bbox_position_reflects_content_left_of_origin() -> void:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(-3, -3), 2, doc.layers.order()[0], Color.RED)
	var bounds := ExportBounds.compute(doc)
	# square corners (-5,-5)-(-1,-1), padded by flat SLACK_CELLS=1 on every side
	assert_eq(bounds, Rect2i(-6, -6, 6, 6))


## A curved boundary edge's sampled bow pushes the bbox past what the straight vertex hull alone
## would give — compared directly against the same face left straight.
func test_bbox_widened_by_curved_edge_bow() -> void:
	var straight_doc := AssetDocument.new()
	var sv1 := straight_doc.vertices.add(Vector2i(0, 0))
	var sv2 := straight_doc.vertices.add(Vector2i(4, 0))
	var sv3 := straight_doc.vertices.add(Vector2i(4, 1))
	var sv4 := straight_doc.vertices.add(Vector2i(0, 1))
	var slayer := straight_doc.layers.order()[0]
	straight_doc.edges.add(sv1, sv2, slayer)
	straight_doc.edges.add(sv2, sv3, slayer)
	straight_doc.edges.add(sv3, sv4, slayer)
	straight_doc.edges.add(sv4, sv1, slayer)
	straight_doc.faces.add(PackedInt32Array([sv1, sv2, sv3, sv4]), slayer, Color.RED)
	var straight_bounds := ExportBounds.compute(straight_doc)

	var curved_doc := AssetDocument.new()
	var v1 := curved_doc.vertices.add(Vector2i(0, 0))
	var v2 := curved_doc.vertices.add(Vector2i(4, 0))
	var v3 := curved_doc.vertices.add(Vector2i(4, 1))
	var v4 := curved_doc.vertices.add(Vector2i(0, 1))
	var clayer := curved_doc.layers.order()[0]
	var eid := curved_doc.edges.add(v1, v2, clayer)
	curved_doc.edges.add(v2, v3, clayer)
	curved_doc.edges.add(v3, v4, clayer)
	curved_doc.edges.add(v4, v1, clayer)
	curved_doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), clayer, Color.RED)
	var e := curved_doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -4)  # bows the v1-v2 chord midpoint (2,0) toward (2,-4) -- peak curve y = -2
	var curved_bounds := ExportBounds.compute(curved_doc)
	assert_lt(curved_bounds.position.y, straight_bounds.position.y)
	assert_gt(curved_bounds.size.y, straight_bounds.size.y)


## Padding is always the flat SLACK_CELLS margin now (edges have no stroke width to scale it by).
func test_padding_is_flat_slack_cells() -> void:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, doc.layers.order()[0], Color.RED)
	var bounds := ExportBounds.compute(doc)
	# square corners (0,0)-(10,10), padded by flat SLACK_CELLS=1 on every side
	assert_eq(bounds, Rect2i(-1, -1, 12, 12))


func test_hidden_layer_geometry_excluded_from_bounds() -> void:
	var doc := AssetDocument.new()
	var visible_layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(1, 0), 1, visible_layer, Color.RED)

	var hidden_layer := doc.layers.add()
	doc.layers.set_visible(hidden_layer, false)
	TopologyOps.add_default_shape(doc, Vector2i(150, 150), 50, hidden_layer, Color.RED)

	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(-1, -2, 4, 4))


## A sub-layer's own `visible` flag stays true -- it's hidden purely by its PARENT being hidden
## (LayerStore.is_visible's cascading walk through parent_id). Confirms the fix reads through that
## same cascade, not just a direct per-layer flag.
func test_hidden_sublayer_geometry_excluded_from_bounds() -> void:
	var doc := AssetDocument.new()
	var visible_layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(1, 0), 1, visible_layer, Color.RED)

	var parent_layer := doc.layers.add()
	var sub_layer := doc.layers.add_sub_layer(parent_layer)
	doc.layers.set_visible(parent_layer, false)
	TopologyOps.add_default_shape(doc, Vector2i(150, 150), 50, sub_layer, Color.RED)

	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(-1, -2, 4, 4))


## Regression guard, flipped 2026-08-17: per-shape FaceData.hidden now excludes a shape from
## export/bake too (see CLAUDE.md "Per-shape hide"), so its geometry must not inflate the export
## region either -- a doc whose only geometry is one hidden shape falls back to the same minimal
## empty-doc region a truly-empty doc gets.
func test_per_shape_hidden_face_excluded_from_bounds() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(50, 50), 2, layer, Color.RED)
	TopologyOps.set_shape_hidden(doc, fid, true)
	var bounds := ExportBounds.compute(doc)
	assert_eq(bounds, Rect2i(0, 0, ExportBounds.EMPTY_FALLBACK_CELLS, ExportBounds.EMPTY_FALLBACK_CELLS))


## A Border face (TopologyOps.add_border) is real, visible export geometry offset outward from its
## parent -- it must extend the bounds like any other face, not get excluded the way it's excluded
## from the Layers-panel's own top-level shape list (TopologyOps.layer_shapes).
func test_border_face_extends_bounds() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 2, layer, Color.RED)
	var without_border := ExportBounds.compute(doc)
	TopologyOps.add_border(doc, fid)
	var with_border := ExportBounds.compute(doc)
	assert_gt(with_border.size.x, without_border.size.x)
	assert_gt(with_border.size.y, without_border.size.y)


func test_outside_stroke_grows_bounds_by_its_width_on_every_side() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var without_stroke := ExportBounds.compute(doc)
	doc.faces.set_stroke(fid, 3.0, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	var with_stroke := ExportBounds.compute(doc)
	assert_gt(with_stroke.position.x, without_stroke.position.x - 4)  # sanity: still finite/sane
	assert_eq(with_stroke.position.x, without_stroke.position.x - 3)
	assert_eq(with_stroke.position.y, without_stroke.position.y - 3)
	assert_eq(with_stroke.size.x, without_stroke.size.x + 6)
	assert_eq(with_stroke.size.y, without_stroke.size.y + 6)


func test_inside_stroke_does_not_grow_bounds() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var without_stroke := ExportBounds.compute(doc)
	doc.faces.set_stroke(fid, 3.0, Color.BLUE, FaceData.StrokeAlign.INSIDE, FaceData.StrokeJoin.MITER)
	var with_stroke := ExportBounds.compute(doc)
	assert_eq(with_stroke, without_stroke)


func test_translate_shifts_every_polygon_point() -> void:
	var polygons: Array[PackedVector2Array] = [
		PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 2)]),
		PackedVector2Array([Vector2(5, 5), Vector2(6, 5)]),
	]
	var shifted := ExportBounds.translate(polygons, Vector2(-1, -2))
	assert_eq(shifted[0], PackedVector2Array([Vector2(-1, -2), Vector2(1, -2), Vector2(1, 0)]))
	assert_eq(shifted[1], PackedVector2Array([Vector2(4, 3), Vector2(5, 3)]))


## --- SVG asset kind -----------------------------------------------------------------------------
## An SVG document has no vertices/edges to hull; its region comes from the same flattened geometry
## the bake uses. See .claude/docs/SVG_ASSETS.md.

func _svg_doc_with_square(a: Vector2, b: Vector2) -> AssetDocument:
	var doc := AssetDocument.new()
	doc.make_svg()
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(a)
	sp.add_anchor(Vector2(b.x, a.y))
	sp.add_anchor(b)
	sp.add_anchor(Vector2(a.x, b.y))
	doc.svg.get_node(id).subpaths = [sp]
	return doc


func test_svg_bounds_wrap_the_geometry_with_the_usual_slack() -> void:
	var doc := _svg_doc_with_square(Vector2(2, 2), Vector2(6, 6))
	assert_eq(ExportBounds.compute(doc), Rect2i(1, 1, 6, 6))


func test_svg_bounds_round_outward_to_whole_cells() -> void:
	var doc := _svg_doc_with_square(Vector2(2.4, 2.4), Vector2(5.6, 5.6))
	var r := ExportBounds.compute(doc)
	assert_eq(r.position, Vector2i(1, 1))
	assert_eq(r.end, Vector2i(7, 7))


## float32 noise past a whole cell is not art. maga56_grid's padded extent 0.0814 .. 86.0 summed to
## 86.000002 and rounded up to an 87-cell frame, where the very same extent reached through other
## vertices summed to 85.9999996 -- 86 cells (2026-09-27). Both must frame the same.
func test_float_noise_past_a_whole_cell_does_not_grow_the_frame() -> void:
	var noisy := Rect2(Vector2(0.0, 1.0814), Vector2.ZERO).expand(Vector2(47.6076, 85.0)).grow(1.0)
	assert_gt(noisy.position.y + noisy.size.y, 86.0, "fixture: no float32 noise left to round away")
	var clean := Rect2(Vector2(0.0, 1.081451), Vector2.ZERO).expand(Vector2(47.6076, 85.0)).grow(1.0)
	assert_eq(ExportBounds._rounded_out(noisy), Rect2i(-1, 0, 50, 86))
	assert_eq(ExportBounds._rounded_out(clean), Rect2i(-1, 0, 50, 86))


## ...but a real overshoot, however small, still rounds outward.
func test_a_real_overshoot_past_a_whole_cell_still_rounds_out() -> void:
	assert_eq(ExportBounds._rounded_out(Rect2(0.0, 0.0, 2.0, 2.001)), Rect2i(0, 0, 2, 3))
	assert_eq(ExportBounds._rounded_out(Rect2(-0.001, 0.0, 2.0, 2.0)), Rect2i(-1, 0, 3, 2))


func test_an_empty_svg_document_falls_back_to_the_minimum_region() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_eq(ExportBounds.compute(doc), Rect2i(0, 0, 1, 1))


func test_a_tile_period_still_wins_for_an_svg_document() -> void:
	var doc := _svg_doc_with_square(Vector2(2, 2), Vector2(6, 6))
	doc.tile_period = 8
	assert_eq(ExportBounds.compute(doc), Rect2i(0, 0, 8, 8))


func test_svg_bounds_include_a_wide_stroke() -> void:
	var doc := _svg_doc_with_square(Vector2(4, 4), Vector2(8, 8))
	var n := doc.svg.get_node(doc.svg.roots()[0])
	n.stroke_none = false
	n.stroke_width = 4.0
	# Half the stroke reaches 2 cells outside the path, plus the flat slack margin.
	assert_lt(ExportBounds.compute(doc).position.x, 2)


func test_a_line_grows_the_export_region_by_its_stroke_reach() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	var without_stroke := ExportBounds.compute(doc)
	doc.lines.set_stroke(lid, 6.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var with_stroke := ExportBounds.compute(doc)
	assert_gt(with_stroke.size.x, without_stroke.size.x)
	assert_gt(with_stroke.size.y, without_stroke.size.y)


func test_hiding_a_line_shrinks_the_region_back() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 6.0, Color.BLUE, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	var visible := ExportBounds.compute(doc)
	doc.lines.set_hidden(lid, true)
	var hidden := ExportBounds.compute(doc)
	assert_lt(hidden.size.x, visible.size.x)


func test_a_lines_own_vertices_are_hulled_via_its_chain_edges() -> void:
	# A Line's chain edges bound no face -- without _visible_edge_ids also walking doc.lines, its
	# vertices would be treated as belonging to an invisible owner and excluded entirely (the
	# opposite bug from test_hiding_a_line_shrinks_the_region_back: a VISIBLE line disappearing).
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(20, 20))
	var v2 := doc.vertices.add(Vector2i(24, 20))
	doc.edges.add(v1, v2, layer)
	doc.lines.add(PackedInt32Array([v1, v2]), layer)
	var bounds := ExportBounds.compute(doc)
	assert_true(bounds.has_point(Vector2i(20, 20)))
	assert_true(bounds.has_point(Vector2i(23, 20)))


## A sharp corner's MITER spike reaches past the uniform stroke pad; the frame must hold the band the
## bake will actually draw, spike and all (it used to rely on the one-cell slack and clip a wide one).
func test_frame_holds_a_sharp_corners_miter_spike() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_polygon_shape(doc, [Vector2i(0, 0), Vector2i(10, 7), Vector2i(0, 14)], layer, Color.RED)
	doc.faces.set_stroke(fid, 4.0, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	var frame := Rect2(ExportBounds.compute(doc))
	var ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var band := FaceStroke.resolve(ring, 4.0, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	var far_x := 0.0
	for poly: PackedVector2Array in band["outers"]:
		for p in poly:
			far_x = maxf(far_x, p.x)
	assert_gt(far_x, 10.0 + 4.0 + ExportBounds.SLACK_CELLS, "precondition: the spike passes pad + slack")
	assert_true(frame.end.x >= far_x, "frame ends at %f, band reaches %f" % [frame.end.x, far_x])
	doc.faces.set_stroke(fid, 4.0, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)
	assert_lt(float(ExportBounds.compute(doc).end.x), frame.end.x, "a ROUND join has no spike to hold")
