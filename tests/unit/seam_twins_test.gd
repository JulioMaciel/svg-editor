extends "res://tests/framework/test_case.gd"
## SeamTwins: a compound's pieces meet by POSITION, each with its own vertices -- a vertex's twin is
## the other piece's vertex at the same spot, and only within one compound.


## Square [x0, x0+side] x [0, side], its own vertices and edges. Returns the face id.
func _square(doc: AssetDocument, x0: float, side: float) -> int:
	var layer: int = doc.layers.order()[0]
	var loop := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + side, 0), Vector2(x0 + side, side), Vector2(x0, side)]:
		loop.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
	return doc.faces.add(loop, layer, Color.RED)


func _vertex_at(doc: AssetDocument, fid: int, p: Vector2) -> int:
	for v in doc.faces.get_face(fid).loop:
		if doc.vertices.get_pos(int(v)) == p:
			return int(v)
	return -1


func test_a_cut_vertex_twins_with_the_neighbouring_pieces_copy() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, 0.0, 4.0)
	var b := _square(doc, 4.0, 4.0)
	doc.faces.get_face(b).part_of = a
	var va := _vertex_at(doc, a, Vector2(4, 4))
	var vb := _vertex_at(doc, b, Vector2(4, 4))
	assert_eq(SeamTwins.of(doc, [va] as Array[int]), [vb] as Array[int])
	assert_eq(SeamTwins.of(doc, [vb] as Array[int]), [va] as Array[int])
	assert_empty(SeamTwins.of(doc, [va, vb] as Array[int]), "a twin already in the set is not repeated")
	assert_empty(SeamTwins.of(doc, [_vertex_at(doc, a, Vector2(0, 0))] as Array[int]))


func test_two_separate_shapes_meeting_by_position_are_not_twins() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, 0.0, 4.0)
	_square(doc, 4.0, 4.0)  # a Split's other half: its own shape
	assert_empty(SeamTwins.of(doc, [_vertex_at(doc, a, Vector2(4, 4))] as Array[int]))


## Two sides over the same two positions walked opposite ways are one curve when each one's absolute
## controls match the other's swapped -- the seam test CompoundMerge and ShapeGrow share.
func test_twin_sides_are_one_curve_when_their_controls_agree_the_other_way_round() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, 0.0, 4.0)
	var b := _square(doc, 4.0, 4.0)
	var a1 := _vertex_at(doc, a, Vector2(4, 0))
	var a2 := _vertex_at(doc, a, Vector2(4, 4))
	var b0 := _vertex_at(doc, b, Vector2(4, 0))
	var b3 := _vertex_at(doc, b, Vector2(4, 4))
	assert_true(SeamTwins.same_curve_reversed(doc, a1, a2, b3, b0), "two straight twins")
	var ea := doc.edges.get_edge(doc.edges.find_between(a1, a2))  # stored a1 -> a2
	ea.curve = EdgeData.CurveKind.CUBIC
	ea.cp1 = Vector2(1, 1)
	ea.cp2 = Vector2(1, -1)
	assert_false(SeamTwins.same_curve_reversed(doc, a1, a2, b3, b0), "one bowed, one straight")
	var eb := doc.edges.get_edge(doc.edges.find_between(b3, b0))  # stored b3 -> b0, the other way round
	eb.curve = EdgeData.CurveKind.CUBIC
	eb.cp1 = Vector2(1, -1)
	eb.cp2 = Vector2(1, 1)
	assert_true(SeamTwins.same_curve_reversed(doc, a1, a2, b3, b0), "the same cubic, walked backwards")
	assert_true(SeamTwins.same_curve_reversed(doc, b3, b0, a1, a2), "symmetric")
	eb.cp2 = Vector2(1.5, 1)
	assert_false(SeamTwins.same_curve_reversed(doc, a1, a2, b3, b0), "a handle moved")


func test_edge_twin_is_the_neighbours_side_along_the_cut() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, 0.0, 4.0)
	var b := _square(doc, 4.0, 4.0)
	doc.faces.get_face(b).part_of = a
	var cut_a := doc.edges.find_between(_vertex_at(doc, a, Vector2(4, 0)), _vertex_at(doc, a, Vector2(4, 4)))
	var cut_b := doc.edges.find_between(_vertex_at(doc, b, Vector2(4, 0)), _vertex_at(doc, b, Vector2(4, 4)))
	assert_eq(SeamTwins.edge_twin(doc, cut_a), cut_b)
	assert_eq(SeamTwins.edge_twin(doc, cut_b), cut_a)
	var rim := doc.edges.find_between(_vertex_at(doc, a, Vector2(0, 0)), _vertex_at(doc, a, Vector2(4, 0)))
	assert_eq(SeamTwins.edge_twin(doc, rim), -1)
