extends "res://tests/framework/test_case.gd"
## ViewCurveSampler: the pure ring / hole / Line / edge polylines the canvas draws a boundary with.


func _triangle(curved: bool) -> Array:
	var doc := AssetDocument.new()
	doc.curved_faces = curved
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.RED)
	return [doc, doc.faces.get_face(f), v1, v2, v3]


func _bow(doc: AssetDocument, a: int, b: int) -> EdgeData:
	var e := doc.edges.get_edge(doc.edges.add(a, b, doc.layers.order()[0]))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	return e


func test_straight_document_gives_the_corners() -> void:
	var t := _triangle(false)
	var pts := ViewCurveSampler.ring_points(t[0], t[1].loop, 0.0)
	assert_eq(pts, PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 2)]))


func test_curved_document_without_curved_edges_keeps_the_corners() -> void:
	var t := _triangle(true)
	var pts := ViewCurveSampler.ring_points(t[0], t[1].loop, 64.0)
	assert_eq(pts, PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 2)]))


func test_a_bowed_side_is_sampled_and_the_ring_stays_open() -> void:
	var t := _triangle(true)
	_bow(t[0], t[2], t[3])
	var pts := ViewCurveSampler.ring_points(t[0], t[1].loop, 64.0)
	assert_gt(pts.size(), 3)
	assert_eq(pts[0], Vector2(0, 0))
	assert_eq(pts[pts.size() - 1], Vector2(2, 2))  # no closing duplicate of loop[0]


func test_a_side_stored_against_the_loop_is_walked_in_loop_order() -> void:
	var t := _triangle(true)
	var doc: AssetDocument = t[0]
	var f := doc.faces.add(PackedInt32Array([t[3], t[2], t[4]]), doc.layers.order()[0], Color.RED)
	_bow(doc, t[2], t[3])
	var pts := ViewCurveSampler.ring_points(doc, doc.faces.get_face(f).loop, 64.0)
	assert_eq(pts[0], Vector2(2, 0))


func test_holes_follow_the_holes_order() -> void:
	var t := _triangle(false)
	var doc: AssetDocument = t[0]
	var f: FaceData = t[1]
	assert_empty(ViewCurveSampler.hole_points(doc, f, 0.0))
	f.holes = [PackedInt32Array([t[2], t[3], t[4]])]
	assert_size(ViewCurveSampler.hole_points(doc, f, 0.0), 1)


func test_line_points_walk_the_open_chain_without_wraparound() -> void:
	var t := _triangle(true)
	var doc: AssetDocument = t[0]
	var l := LineData.new()
	l.chain = PackedInt32Array([t[2], t[3], t[4]])
	var pts := ViewCurveSampler.line_points(doc, l, 64.0)
	assert_eq(pts, PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 2)]))


func test_steps_follow_the_curve_flatness_and_clamp() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(2, 0))
	var e := _bow(doc, a, b)
	var pa := Vector2(0, 0)
	var pb := Vector2(2, 0)
	assert_eq(ViewCurveSampler.steps(e, pa, pb, 0.001), ViewCurveSampler.STEPS_MIN)
	assert_eq(ViewCurveSampler.steps(e, pa, pb, 1.0e9), ViewCurveSampler.STEPS_MAX)
	assert_gt(ViewCurveSampler.steps(e, pa, pb, 256.0), ViewCurveSampler.steps(e, pa, pb, 16.0) - 1)
