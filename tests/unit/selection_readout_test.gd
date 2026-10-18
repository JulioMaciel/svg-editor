extends "res://tests/framework/test_case.gd"
## SelectionReadout: kind counts + bounding box of the selection.


func _doc_with_square() -> Array:
	var doc := AssetDocument.new()
	var ids: PackedInt32Array = []
	for p in [Vector2(1, 1), Vector2(5.2, 1), Vector2(5.2, 4), Vector2(1, 4)]:
		ids.append(doc.vertices.add(p))
	return [doc, ids]


func test_empty_selection_reads_zero() -> void:
	assert_eq(SelectionReadout.text(SelectionModel.new(), AssetDocument.new()), "0")


func test_vertices_report_count_and_box() -> void:
	var made: Array = _doc_with_square()
	var doc: AssetDocument = made[0]
	var ids: PackedInt32Array = made[1]
	var sel := SelectionModel.new()
	sel.select_many(SelectionModel.Kind.VERTEX, ids)
	assert_eq(SelectionReadout.text(sel, doc), "4 vtx · 4.2×3.0")


func test_single_vertex_has_no_box() -> void:
	var made: Array = _doc_with_square()
	var doc: AssetDocument = made[0]
	var ids: PackedInt32Array = made[1]
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.VERTEX, ids[0])
	assert_eq(SelectionReadout.text(sel, doc), "1 vtx")


func test_null_doc_gives_counts_only() -> void:
	var sel := SelectionModel.new()
	sel.select_only(SelectionModel.Kind.FACE, 7)
	assert_eq(SelectionReadout.text(sel, null), "1 shape")
