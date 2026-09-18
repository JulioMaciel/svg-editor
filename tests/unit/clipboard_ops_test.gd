extends "res://tests/framework/test_case.gd"
## ClipboardOps: copy_selection/copy_layer extraction + paste_selection/paste_layer insertion,
## same-document duplicate and cross-document clone.


func test_copy_paste_selection_same_doc_mints_fresh_ids() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var orig_loop := doc.faces.get_face(fid).loop
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)
	for eid in TopologyOps.boundary_edge_ids(doc, fid):
		sel.add(SelectionModel.Kind.EDGE, eid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	assert_eq(blob["kind"], "selection")
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)

	assert_size(new_ids["faces"], 1)
	var new_fid: int = new_ids["faces"][0]
	assert_ne(new_fid, fid)
	var new_loop := doc.faces.get_face(new_fid).loop
	assert_eq(new_loop.size(), orig_loop.size())
	for i in orig_loop.size():
		var ov := int(orig_loop[i])
		var nv := int(new_loop[i])
		assert_ne(nv, ov)  # fresh vertex ids, not shared with the original
		assert_eq(doc.vertices.get_pos(nv), doc.vertices.get_pos(ov) + Vector2(ClipboardOps.PASTE_OFFSET))


func test_paste_selection_preserves_edge_curve_fields() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, -1.0)
	e.extra_cp1 = [Vector2(2.0, 3.0)]
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var ne := doc.edges.get_edge(new_ids["edges"][0])

	assert_eq(ne.curve, EdgeData.CurveKind.QUAD)
	assert_eq(ne.cp1, Vector2(0.5, -1.0))
	assert_eq(ne.extra_cp1, [Vector2(2.0, 3.0)])


func test_paste_selection_preserves_face_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var new_gradient := doc.faces.get_face(new_ids["faces"][0]).gradient

	assert_not_null(new_gradient)
	new_gradient.stops[0].color = Color.BLUE
	assert_ne(doc.faces.get_face(fid).gradient.stops[0].color, Color.BLUE)
	# Regression: p0/p1 are absolute world positions -- must travel with the pasted vertices'
	# own PASTE_OFFSET, or the copy's axis is left stranded at the original's position, detached
	# from the new (offset) shape's own boundary.
	assert_eq(new_gradient.p0, g.p0 + Vector2(ClipboardOps.PASTE_OFFSET))
	assert_eq(new_gradient.p1, g.p1 + Vector2(ClipboardOps.PASTE_OFFSET))


func test_paste_selection_preserves_face_stroke() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_stroke(fid, 1.5, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var nf := doc.faces.get_face(new_ids["faces"][0])

	assert_eq(nf.stroke_width, 1.5)
	assert_eq(nf.stroke_color, Color.BLUE)
	assert_eq(nf.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(nf.stroke_join, FaceData.StrokeJoin.ROUND)


func test_copy_selection_skips_stale_ids() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, layer)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)
	sel.add(SelectionModel.Kind.FACE, 999)  # doesn't exist -- simulates a stale post-delete selection

	var blob := ClipboardOps.copy_selection(doc, sel)
	assert_not_empty(blob)
	assert_size(blob["edges"], 1)
	assert_size(blob["faces"], 0)


func test_copy_paste_selection_cross_document() -> void:
	var doc_a := AssetDocument.new()
	var layer_a := doc_a.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc_a, Vector2i(8, 8), 4, layer_a, Color.GREEN)
	var orig_loop := doc_a.faces.get_face(fid).loop
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)
	for eid in TopologyOps.boundary_edge_ids(doc_a, fid):
		sel.add(SelectionModel.Kind.EDGE, eid)
	var blob := ClipboardOps.copy_selection(doc_a, sel)

	var doc_b := AssetDocument.new()
	var layer_b := doc_b.layers.order()[0]
	var new_ids := ClipboardOps.paste_selection(doc_b, blob, layer_b)

	assert_size(new_ids["faces"], 1)
	assert_eq(doc_b.faces.size(), 1)
	assert_eq(doc_b.faces.get_face(new_ids["faces"][0]).fill, Color.GREEN)
	var new_loop := doc_b.faces.get_face(new_ids["faces"][0]).loop
	for i in orig_loop.size():
		assert_eq(doc_b.vertices.get_pos(int(new_loop[i])),
			doc_a.vertices.get_pos(int(orig_loop[i])) + Vector2(ClipboardOps.PASTE_OFFSET))
	# doc_a is completely untouched
	assert_eq(doc_a.faces.size(), 1)
	assert_true(doc_a.faces.has(fid))


func test_copy_paste_layer_round_trip() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	doc.layers.rename(layer, "Outline")
	doc.layers.set_opacity(layer, 0.5)
	doc.layers.set_visible(layer, false)
	doc.layers.set_color_tag(layer, Color.RED)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.BLUE)
	var orig_loop := doc.faces.get_face(fid).loop

	var blob := ClipboardOps.copy_layer(doc, layer)
	var new_id := ClipboardOps.paste_layer(doc, blob)

	assert_ne(new_id, -1)
	assert_ne(new_id, layer)
	var nl := doc.layers.get_layer(new_id)
	assert_eq(nl.name, "Outline copy")
	assert_eq(nl.opacity, 0.5)
	assert_eq(nl.visible, false)
	assert_eq(nl.color_tag, Color.RED)

	var new_faces := doc.faces.ids_in_layer(new_id)
	assert_size(new_faces, 1)
	var new_loop := doc.faces.get_face(new_faces[0]).loop
	for i in orig_loop.size():
		# layer paste applies zero offset, unlike selection paste
		assert_eq(doc.vertices.get_pos(int(new_loop[i])), doc.vertices.get_pos(int(orig_loop[i])))
	# source layer/face untouched
	assert_true(doc.layers.has(layer))
	assert_true(doc.faces.has(fid))


func test_copy_component_duplicates_whole_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var orig_loop := doc.faces.get_face(fid).loop
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)

	var blob := ClipboardOps.copy_component(doc, comp)
	assert_eq(blob["kind"], "selection")
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)

	assert_size(new_ids["faces"], 1)
	assert_size(new_ids["edges"], (comp["edges"] as Array).size())
	var new_fid: int = new_ids["faces"][0]
	assert_ne(new_fid, fid)
	var new_loop := doc.faces.get_face(new_fid).loop
	for i in orig_loop.size():
		assert_eq(doc.vertices.get_pos(int(new_loop[i])),
			doc.vertices.get_pos(int(orig_loop[i])) + Vector2(ClipboardOps.PASTE_OFFSET))
	# source untouched
	assert_true(doc.faces.has(fid))


func test_copy_component_empty_returns_empty() -> void:
	var doc := AssetDocument.new()
	assert_empty(ClipboardOps.copy_component(doc, {}))


func test_copy_layer_missing_returns_empty() -> void:
	var doc := AssetDocument.new()
	assert_empty(ClipboardOps.copy_layer(doc, 999))


func test_paste_layer_rejects_non_layer_blob() -> void:
	var doc := AssetDocument.new()
	var count_before := doc.layers.count()
	assert_eq(ClipboardOps.paste_layer(doc, {"kind": "selection"}), -1)
	assert_eq(doc.layers.count(), count_before)


## `hole_of` is remapped the same way `border_of` is (see _build_blob's own header comment): a
## LOCAL face index in the blob, re-resolved against the pasted faces on paste.
func test_paste_selection_relinks_hole_of_to_the_pasted_parent() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var comp := TopologyOps.shape_component(doc, fid)
	var hcomp := TopologyOps.shape_component(doc, hole_id)
	(comp["vertices"] as Array).append_array(hcomp["vertices"] as Array)
	(comp["edges"] as Array).append_array(hcomp["edges"] as Array)
	(comp["faces"] as Array).append(hole_id)

	var blob := ClipboardOps.copy_component(doc, comp)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)

	assert_size(new_ids["faces"], 2)
	var new_hole := -1
	var new_parent := -1
	for nfid in new_ids["faces"] as Array:
		var f := doc.faces.get_face(int(nfid))
		if f.hole_of != -1:
			new_hole = int(nfid)
		else:
			new_parent = int(nfid)
	assert_ne(new_hole, -1)
	assert_eq(doc.faces.get_face(new_hole).hole_of, new_parent)


## When the parent isn't part of the same copy, the pasted hole comes out unlinked rather than
## pointing at a stray face in the destination doc.
func test_paste_selection_drops_hole_of_when_parent_not_in_the_copy() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)

	var blob := ClipboardOps.copy_component(doc, TopologyOps.shape_component(doc, hole_id))
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)

	assert_size(new_ids["faces"], 1)
	var new_hole: int = new_ids["faces"][0]
	assert_eq(doc.faces.get_face(new_hole).hole_of, -1)


func test_copy_paste_a_selected_line_mints_a_fresh_line_with_its_own_chain() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	doc.lines.set_stroke(lid, 2.0, Color.BLUE, FaceData.StrokeJoin.ROUND, LineData.LineCap.ROUND)
	doc.lines.set_name(lid, "Fence")
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.LINE, lid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)

	assert_size(new_ids["lines"], 1)
	var new_lid: int = new_ids["lines"][0]
	assert_ne(new_lid, lid)
	var l := doc.lines.get_line(new_lid)
	assert_eq(l.chain.size(), 2)
	assert_ne(int(l.chain[0]), v1)  # fresh vertex ids
	assert_eq(doc.vertices.get_pos(int(l.chain[0])), Vector2(0, 0) + Vector2(ClipboardOps.PASTE_OFFSET))
	assert_eq(l.stroke_width, 2.0)
	assert_eq(l.stroke_color, Color.BLUE)
	assert_eq(l.stroke_join, FaceData.StrokeJoin.ROUND)
	assert_eq(l.stroke_cap, LineData.LineCap.ROUND)
	assert_eq(l.name, "Fence")


## A selected Line's chain edge rides along in the copy even though it was never independently
## EDGE-selected -- without this, a bowed chain edge would lose its curve on paste (degrading to
## FaceBoundarySampler._edge_segment's straight fallback for a missing eid).
func test_copy_paste_a_line_preserves_a_bowed_chain_edges_curve() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.LINE, lid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var new_lid: int = new_ids["lines"][0]
	var l := doc.lines.get_line(new_lid)
	var new_eid := doc.edges.find_between(int(l.chain[0]), int(l.chain[1]))
	assert_ne(new_eid, -1)
	var new_e := doc.edges.get_edge(new_eid)
	assert_eq(new_e.curve, EdgeData.CurveKind.QUAD)
	assert_eq(new_e.cp1, Vector2(0, -1))


func test_copy_selection_of_only_a_face_carries_no_lines() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)
	for eid in TopologyOps.boundary_edge_ids(doc, fid):
		sel.add(SelectionModel.Kind.EDGE, eid)
	var blob := ClipboardOps.copy_selection(doc, sel)
	assert_empty(blob.get("lines", []))


## A compound part's `part_of` rides the same blob-local remap as `hole_of`
## (.claude/docs/COMPOUND_SHAPES.md): the pasted copy is one compound again, linked to the COPY.
func test_paste_selection_relinks_part_of_to_the_pasted_primary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 8), 2, layer, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var blob := ClipboardOps.copy_component(doc, TopologyOps.shape_component(doc, primary))
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var new_faces: Array = new_ids["faces"]
	assert_size(new_faces, 2)
	assert_eq(doc.faces.get_face(int(new_faces[1])).part_of, int(new_faces[0]))


func test_paste_selection_drops_part_of_when_the_primary_is_not_in_the_copy() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 8), 2, layer, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var blob := ClipboardOps.copy_component(doc, TopologyOps.shape_component(doc, part))
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	assert_eq(doc.faces.get_face(int((new_ids["faces"] as Array)[0])).part_of, -1)
