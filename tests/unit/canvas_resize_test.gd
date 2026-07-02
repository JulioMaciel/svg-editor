extends "res://tests/framework/test_case.gd"
## CanvasResize: neighbors() adjacency/fallback, apply() rescales vertices/curve offsets/gradient
## axis/reference rect and updates canvas_cells.


func test_neighbors_middle_size_has_both() -> void:
	assert_eq(CanvasResize.neighbors(32), [16, 64])


func test_neighbors_smallest_size_has_only_bigger() -> void:
	assert_eq(CanvasResize.neighbors(16), [32])


func test_neighbors_largest_size_has_only_smaller() -> void:
	assert_eq(CanvasResize.neighbors(256), [128])


func test_neighbors_non_canonical_falls_back_to_all() -> void:
	assert_eq(CanvasResize.neighbors(40), [16, 32, 64, 128, 256])


func test_apply_scales_up_doubles_vertex_position() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	var vid := doc.vertices.add(Vector2i(3, 4))
	CanvasResize.apply(doc, 64)
	assert_eq(doc.vertices.get_pos(vid), Vector2i(6, 8))
	assert_eq(doc.canvas_cells, 64)


func test_apply_scales_down_rounds_odd_vertex_position() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	var vid := doc.vertices.add(Vector2i(3, 3))
	CanvasResize.apply(doc, 16)
	assert_eq(doc.vertices.get_pos(vid), Vector2i(2, 2))  # 1.5 -> rounds to 2


func test_apply_scales_edge_curve_offsets() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(0.25, -0.5)
	e.cp2 = Vector2(0.125, 0.0)
	CanvasResize.apply(doc, 64)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2(0.5, -1.0))
	assert_eq(doc.edges.get_edge(eid).cp2, Vector2(0.25, 0.0))


func test_apply_scales_face_gradient_axis() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	var fid := doc.faces.add(PackedInt32Array(), 0, Color.WHITE)
	var g := FaceGradient.new()
	g.p0 = Vector2(1.0, 2.0)
	g.p1 = Vector2(3.0, 4.0)
	doc.faces.set_gradient(fid, g)
	CanvasResize.apply(doc, 16)
	var got := doc.faces.get_face(fid).gradient
	assert_eq(got.p0, Vector2(0.5, 1.0))
	assert_eq(got.p1, Vector2(1.5, 2.0))


func test_apply_scales_reference_rect() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	doc.reference.rect = Rect2(Vector2(1.0, 2.0), Vector2(3.0, 4.0))
	CanvasResize.apply(doc, 64)
	assert_eq(doc.reference.rect.position, Vector2(2.0, 4.0))
	assert_eq(doc.reference.rect.size, Vector2(6.0, 8.0))


func test_apply_same_size_is_noop() -> void:
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	var vid := doc.vertices.add(Vector2i(5, 5))
	CanvasResize.apply(doc, 32)
	assert_eq(doc.vertices.get_pos(vid), Vector2i(5, 5))
	assert_eq(doc.canvas_cells, 32)
