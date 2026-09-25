extends "res://tests/framework/test_case.gd"
## OrphanScan: what counts as stray geometry (edges no face/Line runs along, vertices with no live
## owner), what must NOT be flagged, and `clear` as the one mutation. The fixture reproduces the
## historical delete_shape bug directly -- a Border's FACE deleted while its edges/vertices stay.


## A square shape with a Border, then ONLY the border's face deleted: 4 stray edges + 4 stray vertices.
func _doc_with_stranded_border() -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var ring := TopologyOps.add_border(doc, fid)
	var ring_verts: Array[int] = []
	for v in doc.faces.get_face(ring).loop:
		ring_verts.append(int(v))
	var ring_edges := TopologyOps.boundary_edge_ids(doc, ring)
	TopologyOps.delete_face(doc, ring)
	return {"doc": doc, "shape": fid, "layer": layer, "verts": ring_verts, "edges": ring_edges}


func test_a_clean_document_scans_empty() -> void:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_an_empty_document_scans_empty() -> void:
	assert_true(OrphanScan.is_clean(OrphanScan.scan(AssetDocument.new())))


func test_a_shape_with_an_intact_border_is_not_flagged() -> void:
	var doc := AssetDocument.new()
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	TopologyOps.add_border(doc, fid)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_a_stranded_border_ring_is_found_as_edges_and_their_vertices() -> void:
	var s := _doc_with_stranded_border()
	var found := OrphanScan.scan(s["doc"])
	assert_eq((found["edges"] as Array).size(), 4)
	assert_eq((found["vertices"] as Array).size(), 4)
	for eid in s["edges"]:
		assert_has(found["edges"] as Array, int(eid))
	for vid in s["verts"]:
		assert_has(found["vertices"] as Array, int(vid))


func test_scan_mutates_nothing() -> void:
	var s := _doc_with_stranded_border()
	var doc: AssetDocument = s["doc"]
	var verts := doc.vertices.ids().size()
	var edges := doc.edges.ids().size()
	OrphanScan.scan(doc)
	assert_eq(doc.vertices.ids().size(), verts)
	assert_eq(doc.edges.ids().size(), edges)


func test_a_lone_vertex_is_an_orphan() -> void:
	var doc := AssetDocument.new()
	var v := doc.vertices.add(Vector2(3, 3))
	var found := OrphanScan.scan(doc)
	assert_eq(found["vertices"], [v])
	assert_empty(found["edges"])


## An orphan edge dangling off a live shape corner: the edge and its FREE end are stray, but the
## corner still belongs to the shape and must survive.
func test_an_edge_off_a_live_corner_flags_only_the_edge_and_its_free_end() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var corner := int(doc.faces.get_face(fid).loop[0])
	var tip := doc.vertices.add(Vector2(40, 40))
	var stray := doc.edges.add(corner, tip, layer)
	var found := OrphanScan.scan(doc)
	assert_eq(found["edges"], [stray])
	assert_eq(found["vertices"], [tip])


func test_a_line_chain_is_not_flagged() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	var c := doc.vertices.add(Vector2(4, 4))
	doc.edges.add(a, b, layer)
	doc.edges.add(b, c, layer)
	doc.lines.add(PackedInt32Array([a, b, c]), layer)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## Matching is by endpoint PAIR: a duplicate edge on a face-boundary pair is kept, not guessed at.
func test_a_same_pair_duplicate_of_a_face_edge_is_kept() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	doc.edges.add(int(loop[0]), int(loop[1]), layer)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_an_svg_document_scans_empty() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.vertices.add(Vector2(1, 1))  # cannot happen for real, but the kind guard must not care
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_clear_removes_exactly_the_stray_geometry() -> void:
	var s := _doc_with_stranded_border()
	var doc: AssetDocument = s["doc"]
	var shape_edges := TopologyOps.boundary_edge_ids(doc, s["shape"]).size()
	var removed := OrphanScan.clear(doc)
	assert_eq((removed["edges"] as Array).size(), 4)
	assert_eq((removed["vertices"] as Array).size(), 4)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))
	assert_eq(doc.edges.ids().size(), shape_edges)  # only the shape's own 4 edges remain
	assert_eq(doc.vertices.ids().size(), 4)
	assert_true(doc.faces.has(s["shape"]))


func test_clear_on_a_clean_document_removes_nothing() -> void:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var removed := OrphanScan.clear(doc)
	assert_true(OrphanScan.is_clean(removed))
	assert_eq(doc.vertices.ids().size(), 4)
