extends "res://tests/framework/test_case.gd"
## Picker: priority vertex > edge > face, and NONE on empty space (pan=0, zoom=1, cell=24).


func test_picks_vertex_near_point() -> void:
	var doc := AssetDocument.new()
	var v := doc.vertices.add(Vector2i(1, 0))  # screen (24, 0)
	var hit := Picker.pick(doc, Vector2(25, 1), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], v)


func test_picks_edge_when_no_vertex() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))   # screen (0,0)-(96,0)
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)  # midpoint, off vertices
	assert_eq(hit["kind"], SelectionModel.Kind.EDGE)
	assert_eq(hit["id"], e)


func test_picks_face_inside() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))   # triangle screen (0,0)(96,0)(96,96)
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.GREEN)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.FACE)
	assert_eq(hit["id"], f)


func test_none_on_empty_space() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))
	var hit := Picker.pick(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_hidden_layer_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.layers.set_visible(layer, false)
	# point inside the (now hidden) triangle but >9px from any vertex
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_locked_layer_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.layers.set_locked(layer, true)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_locked_layer_edge_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(a, b, layer, Color.WHITE, 1)
	doc.layers.set_locked(layer, true)
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)  # edge midpoint
	assert_eq(hit["kind"], Picker.NONE)
