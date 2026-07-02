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


func test_picks_curved_edge_along_its_bow_not_chord() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.QUAD
	edge.cp1 = Vector2(0, 3)  # control point at grid (4,3); the curve itself peaks halfway there,
	# at grid (4,1.5) -> screen (96,36) (a quadratic bezier's midpoint is 1/4 p0 + 1/2 p1 + 1/4 p2)
	var on_chord := Picker.pick(doc, Vector2(96, 2), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(on_chord["kind"], Picker.NONE)  # the chord itself is empty now — the edge bowed away
	var on_bow := Picker.pick(doc, Vector2(96, 36), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(on_bow["kind"], SelectionModel.Kind.EDGE)
	assert_eq(on_bow["id"], e)


func test_nearest_curve_handle_straight_edge_is_chord_midpoint() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, [e])  # midpoint (4,0)
	assert_eq(hit["edge_id"], e)
	assert_eq(hit["handle_idx"], 0)


func test_nearest_curve_handle_respects_scope() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, [])  # not in scope
	assert_eq(hit["edge_id"], -1)


func test_nearest_gradient_handle_hits_p0_and_p1() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.p0 = Vector2(1, 1)  # screen (24,24)
	fg.p1 = Vector2(3, 1)  # screen (72,24)
	doc.faces.set_gradient(f, fg)
	var hit0 := Picker.nearest_gradient_handle(doc, Vector2(24, 24), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit0["handle_idx"], 0)
	var hit1 := Picker.nearest_gradient_handle(doc, Vector2(72, 24), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit1["handle_idx"], 1)


func test_nearest_gradient_handle_miss_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	doc.faces.set_gradient(f, FaceGradient.new())
	var hit := Picker.nearest_gradient_handle(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["handle_idx"], -1)


func test_nearest_gradient_handle_no_gradient_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var hit := Picker.nearest_gradient_handle(doc, Vector2(0, 0), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["handle_idx"], -1)


func test_nearest_curve_handle_cubic_returns_both_endpoint_anchored_handles() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.CUBIC
	edge.cp1 = Vector2(1, 2)   # abs = a + cp1 = (1,2) -> screen (24,48)
	edge.cp2 = Vector2(-1, -2) # abs = b + cp2 = (7,-2) -> screen (168,-48)
	var hit0 := Picker.nearest_curve_handle(doc, Vector2(24, 48), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit0["handle_idx"], 0)
	var hit1 := Picker.nearest_curve_handle(doc, Vector2(168, -48), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit1["handle_idx"], 1)
