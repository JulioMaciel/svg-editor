extends "res://tests/framework/test_case.gd"
## TopologyOps: vertex reuse, edge dedup/self-reject, close_face threshold, delete-cascade, move.


func test_vertex_at_or_create_reuses() -> void:
	var doc := AssetDocument.new()
	var a := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	var b := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	assert_eq(a, b)
	assert_eq(doc.vertices.size(), 1)


func test_connect_dedups_and_rejects_self() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e1 := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	var e2 := TopologyOps.connect_vertices(doc, v2, v1, 0, Color.RED, 1)
	assert_eq(e1, e2)
	assert_eq(doc.edges.size(), 1)
	assert_eq(TopologyOps.connect_vertices(doc, v1, v1, 0, Color.RED, 1), -1)


func test_close_face_requires_three() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.close_face(doc, PackedInt32Array([1, 2]), 0, Color.GREEN), -1)
	assert_ne(TopologyOps.close_face(doc, PackedInt32Array([1, 2, 3]), 0, Color.GREEN), -1)


func test_delete_vertex_cascades() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, v2, v3, 0, Color.RED, 1)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	TopologyOps.delete_vertex(doc, v2)
	assert_false(doc.vertices.has(v2))
	assert_eq(doc.edges.size(), 0)   # both edges used v2
	assert_eq(doc.faces.size(), 0)   # face used v2


func test_move_vertex_keeps_edges() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	TopologyOps.move_vertex(doc, v1, Vector2i(5, 5))
	assert_eq(doc.vertices.get_pos(v1), Vector2i(5, 5))
	assert_true(doc.edges.has(e))


func test_delete_layer_removes_its_entities() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	doc.edges.add(v1, v2, extra, Color.RED, 1)
	doc.edges.add(v1, v2, base, Color.RED, 1)
	TopologyOps.delete_layer(doc, extra)
	assert_false(doc.layers.has(extra))
	assert_eq(doc.edges.ids_in_layer(extra).size(), 0)
	assert_eq(doc.edges.ids_in_layer(base).size(), 1)
