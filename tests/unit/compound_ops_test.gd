extends "res://tests/framework/test_case.gd"
## CompoundOps (split out of topology_ops_test.gd).


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_compound_lookups() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	assert_eq(CompoundOps.find_parts(doc, s["primary"]), [s["part"]])
	assert_eq(CompoundOps.compound_primary(doc, s["part"]), s["primary"])
	assert_eq(CompoundOps.compound_faces(doc, s["part"]), [s["primary"], s["part"]])
	assert_true(CompoundOps.is_compound_member(doc, s["primary"]))
	assert_false(CompoundOps.is_compound_member(doc, s["other"]))
	assert_eq(TopologyOps.document_counts(doc)["shapes"], 2)


func test_delete_parts_of_every_member_deletes_the_compound() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	CompoundOps.delete_parts(doc, [s["part"], s["primary"]] as Array[int])
	assert_null(doc.faces.get_face(s["primary"]))
	assert_null(doc.faces.get_face(s["part"]))
	assert_not_null(doc.faces.get_face(s["other"]))


## A rect face with its own vertices and edges.
func _own_rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var loop := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		loop.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
	return doc.faces.add(loop, layer, Color.RED)


## Pieces meeting by position (their own vertices) are ONE connected shape -- nothing to split.
func test_split_disconnected_compound_keeps_touching_pieces_together() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _own_rect(doc, layer, 0, 0, 4, 4)
	var b := _own_rect(doc, layer, 4, 0, 8, 4)
	doc.faces.get_face(b).part_of = a
	assert_eq(CompoundOps.split_disconnected_compound(doc, a), [a] as Array[int])
	assert_eq(doc.faces.get_face(b).part_of, a)


func test_promoting_a_compound_primary_moves_the_exclusion_with_it() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _own_rect(doc, layer, 0, 0, 4, 4)
	var b := _own_rect(doc, layer, 4, 0, 8, 4)
	doc.faces.get_face(b).part_of = a
	doc.faces.set_layer_outline_excluded(a, true)
	CompoundOps.promote_compound_primary(doc, a, b)
	assert_true(doc.faces.get_face(b).layer_outline_excluded)
	assert_false(doc.faces.get_face(a).layer_outline_excluded)


func test_promoting_a_compound_primary_moves_the_ring_with_the_flag() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _own_rect(doc, layer, 0, 0, 4, 4)
	var b := _own_rect(doc, layer, 4, 0, 8, 4)
	doc.faces.get_face(b).part_of = a
	doc.faces.get_face(a).layer_outline = true
	doc.faces.get_face(a).layer_outline_ring = 2
	CompoundOps.promote_compound_primary(doc, a, b)
	assert_eq(doc.faces.get_face(b).layer_outline_ring, 2)
	assert_true(doc.faces.get_face(b).layer_outline)
	assert_eq(doc.faces.get_face(a).layer_outline_ring, 0)
	assert_false(doc.faces.get_face(a).layer_outline)


func test_a_compound_split_into_islands_carries_the_ring_to_each_new_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _own_rect(doc, layer, 0, 0, 4, 4)
	var b := _own_rect(doc, layer, 20, 0, 24, 4)
	doc.faces.get_face(b).part_of = a
	doc.faces.get_face(a).layer_outline = true
	doc.faces.get_face(a).layer_outline_ring = 1
	doc.faces.set_layer_outline_excluded(a, true)
	assert_eq(CompoundOps.split_disconnected_compound(doc, a), [a, b] as Array[int])
	assert_eq(doc.faces.get_face(b).layer_outline_ring, 1)
	assert_true(doc.faces.get_face(b).layer_outline_excluded)


# --- pivot + whole-document completeness (Fit Canvas, .claude/docs/FIT_CANVAS.md) -----------
