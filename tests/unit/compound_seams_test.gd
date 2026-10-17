extends "res://tests/framework/test_case.gd"
## CompoundSeams: the cut lines two parts of one compound share, which hover / selection outlines skip.


## Two squares side by side meeting along x = 2; the second is a part of the first. Returns
## [doc, primary face id, part face id, the shared edge id].
func _compound() -> Array:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a1 := doc.vertices.add(Vector2i(0, 0))
	var a2 := doc.vertices.add(Vector2i(2, 0))
	var a3 := doc.vertices.add(Vector2i(2, 2))
	var a4 := doc.vertices.add(Vector2i(0, 2))
	var b1 := doc.vertices.add(Vector2i(2, 0))
	var b2 := doc.vertices.add(Vector2i(4, 0))
	var b3 := doc.vertices.add(Vector2i(4, 2))
	var b4 := doc.vertices.add(Vector2i(2, 2))
	var fa := doc.faces.add(PackedInt32Array([a1, a2, a3, a4]), layer, Color.RED)
	var fb := doc.faces.add(PackedInt32Array([b1, b2, b3, b4]), layer, Color.RED)
	doc.faces.get_face(fb).part_of = fa
	var eid := doc.edges.add(a2, a3, layer)
	doc.edges.add(b4, b1, layer)
	return [doc, fa, fb, eid]


func test_two_parts_of_one_compound_share_a_seam_on_each_side() -> void:
	var c := _compound()
	var by_face := CompoundSeams.sides(c[0], [c[1], c[2]] as Array[int])
	assert_true(by_face.has(c[1]))
	assert_true(by_face.has(c[2]))


func test_a_lone_part_has_no_seam() -> void:
	var c := _compound()
	assert_empty(CompoundSeams.sides(c[0], [c[2]] as Array[int]))
	assert_empty(CompoundSeams.edges(c[0], [c[2]] as Array[int]))


func test_faces_that_are_not_compound_parts_have_no_seam() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var f := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	assert_empty(CompoundSeams.edges(doc, [f] as Array[int]))


func test_a_curved_side_is_never_a_seam() -> void:
	var c := _compound()
	var e: EdgeData = c[0].edges.get_edge(c[3])
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 1)
	var doc: AssetDocument = c[0]
	var loop := doc.faces.get_face(c[1]).loop
	assert_eq(CompoundSeams.straight_side_edge(doc, loop, 1), -1)
