extends "res://tests/framework/test_case.gd"
## ClipboardOps: copy_selection/copy_layer extraction + paste_selection/paste_layer insertion,
## same-document duplicate and cross-document clone.


func test_copy_paste_selection_same_doc_mints_fresh_ids() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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


func test_paste_selection_preserves_edge_curve_and_style_fields() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, layer, Color.RED, 3)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, -1.0)
	e.extra_cp1 = [Vector2(2.0, 3.0)]
	e.dash_length = 4.0
	e.dash_gap = 2.0
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var ne := doc.edges.get_edge(new_ids["edges"][0])

	assert_eq(ne.curve, EdgeData.CurveKind.QUAD)
	assert_eq(ne.cp1, Vector2(0.5, -1.0))
	assert_eq(ne.extra_cp1, [Vector2(2.0, 3.0)])
	assert_eq(ne.dash_length, 4.0)
	assert_eq(ne.dash_gap, 2.0)
	assert_eq(ne.width, 3)
	assert_eq(ne.stroke, Color.RED)


func test_paste_selection_preserves_face_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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


## Unlike FaceGradient.p0/p1 (absolute, needs the paste offset added), EdgeGradient stores no axis
## at all -- the pasted copy just needs its own independent stops object, no offset math.
func test_paste_selection_preserves_edge_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, layer, Color.RED, 1)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)

	var blob := ClipboardOps.copy_selection(doc, sel)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	var new_gradient := doc.edges.get_edge(new_ids["edges"][0]).gradient

	assert_not_null(new_gradient)
	new_gradient.stops[0].color = Color.GREEN
	assert_ne(doc.edges.get_edge(eid).gradient.stops[0].color, Color.GREEN)  # independent clone


func test_copy_selection_skips_stale_ids() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, layer, Color.RED, 1)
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
	var fid := TopologyOps.add_default_shape(doc_a, Vector2i(8, 8), 4, layer_a, Color.GREEN, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.BLUE, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
