extends "res://tests/framework/test_case.gd"
## FaceHoles -- Make Hole / Release Hole on a grid document (.claude/docs/HOLES.md "Make / Release").

const Fx := preload("res://tests/framework/holes_fixture.gd")


func _doc() -> AssetDocument:
	return AssetDocument.new()


func _layer(doc: AssetDocument) -> int:
	return doc.layers.order()[0]


func _plan(doc: AssetDocument, fids: Array[int]) -> Dictionary:
	return FaceHoles.plan_make(doc, fids)


func test_the_encloser_is_the_topmost_shape_beneath_that_encloses() -> void:
	var doc := _doc()
	var bottom := Fx.square(doc, _layer(doc), Vector2i(0, 0), 20)
	var middle := Fx.square(doc, _layer(doc), Vector2i(2, 2), 12)
	var inner := Fx.square(doc, _layer(doc), Vector2i(5, 5), 4)
	var plan := _plan(doc, [inner])
	assert_eq(plan["refusal"], "")
	assert_eq(int(plan["pairs"][0]["encloser"]), middle)
	assert_ne(middle, bottom)


func test_a_shape_above_the_inner_is_never_its_encloser() -> void:
	var doc := _doc()
	var inner := Fx.square(doc, _layer(doc), Vector2i(5, 5), 4)
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 20)
	assert_ne(String(_plan(doc, [inner])["refusal"]), "")


func test_a_donut_whose_hole_holds_the_inner_is_skipped_for_the_shape_below() -> void:
	var doc := _doc()
	var bottom := Fx.square(doc, _layer(doc), Vector2i(0, 0), 30)
	Fx.donut(doc, _layer(doc), Vector2i(2, 2), 16, 4)
	var inner := Fx.square(doc, _layer(doc), Vector2i(8, 8), 4)
	var plan := _plan(doc, [inner])
	assert_eq(plan["refusal"], "")
	assert_eq(int(plan["pairs"][0]["encloser"]), bottom)


func test_overlapping_a_hole_of_the_encloser_is_refused() -> void:
	var doc := _doc()
	Fx.donut(doc, _layer(doc), Vector2i(0, 0), 20, 6)
	var inner := Fx.square(doc, _layer(doc), Vector2i(3, 8), 6)
	assert_contains(String(_plan(doc, [inner])["refusal"]), "overlaps a hole")


func test_no_enclosing_shape_is_refused() -> void:
	var doc := _doc()
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 4)
	var inner := Fx.square(doc, _layer(doc), Vector2i(2, 2), 6)
	assert_contains(String(_plan(doc, [inner])["refusal"]), "fully encloses")


func test_a_shape_flush_with_the_encloser_rim_is_refused() -> void:
	var doc := _doc()
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 10)
	var inner := Fx.square(doc, _layer(doc), Vector2i(0, 0), 4)
	assert_contains(String(_plan(doc, [inner])["refusal"]), "edge of")


func test_an_inner_sharing_a_corner_with_another_shape_is_refused() -> void:
	var doc := _doc()
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 20)
	var inner := Fx.square(doc, _layer(doc), Vector2i(5, 5), 4)
	var corner := doc.faces.get_face(inner).loop[0]
	var tri := PackedInt32Array([corner, doc.vertices.add(Vector2i(14, 5)), doc.vertices.add(Vector2i(14, 9))])
	doc.faces.add(tri, _layer(doc), Color.BLUE)
	assert_contains(String(_plan(doc, [inner])["refusal"]), "shares corners")


func test_a_holed_inner_and_a_hidden_inner_are_refused() -> void:
	var doc := _doc()
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 30)
	var holed := Fx.donut(doc, _layer(doc), Vector2i(5, 5), 12, 3)
	assert_contains(String(_plan(doc, [int(holed["face"])])["refusal"]), "has holes")
	var hidden := Fx.square(doc, _layer(doc), Vector2i(22, 22), 3)
	doc.faces.get_face(hidden).hidden = true
	assert_contains(String(_plan(doc, [hidden])["refusal"]), "hidden")


func test_two_inners_that_overlap_are_refused_together() -> void:
	var doc := _doc()
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 30)
	var a := Fx.square(doc, _layer(doc), Vector2i(5, 5), 6)
	var b := Fx.square(doc, _layer(doc), Vector2i(8, 8), 6)
	assert_contains(String(_plan(doc, [a, b])["refusal"]), "overlap")


func test_the_encloser_being_picked_too_is_refused() -> void:
	var doc := _doc()
	Fx.square(doc, _layer(doc), Vector2i(0, 0), 40)
	var big := Fx.square(doc, _layer(doc), Vector2i(2, 2), 30)
	var small := Fx.square(doc, _layer(doc), Vector2i(8, 8), 6)
	assert_contains(String(_plan(doc, [big, small])["refusal"]), "being made a hole")


func test_make_reuses_the_inners_vertices_and_edges_and_removes_the_inner() -> void:
	var doc := _doc()
	var outer := Fx.square(doc, _layer(doc), Vector2i(0, 0), 20)
	var inner := Fx.square(doc, _layer(doc), Vector2i(5, 5), 6)
	var ring := doc.faces.get_face(inner).loop.duplicate()
	var verts := doc.vertices.ids().size()
	var edges := doc.edges.ids().size()
	var plan := _plan(doc, [inner])
	var made := FaceHoles.make(doc, plan["pairs"])
	assert_eq(made, [outer])
	assert_false(doc.faces.has(inner))
	assert_eq(doc.faces.get_face(outer).holes, [ring])
	assert_eq(doc.vertices.ids().size(), verts)
	assert_eq(doc.edges.ids().size(), edges)
	assert_eq(doc.faces.using_vertex(ring[0]), [outer])


func test_make_moves_the_hole_edges_onto_the_encloser_layer() -> void:
	var doc := _doc()
	var l1 := _layer(doc)
	var l2 := doc.layers.add("Top")
	Fx.square(doc, l1, Vector2i(0, 0), 20)
	var inner := Fx.square(doc, l2, Vector2i(5, 5), 6)
	var loop := doc.faces.get_face(inner).loop.duplicate()
	var plan := _plan(doc, [inner])
	assert_eq(plan["refusal"], "")
	FaceHoles.make(doc, plan["pairs"])
	var eid := doc.edges.find_between(int(loop[0]), int(loop[1]))
	assert_eq(doc.edges.get_edge(eid).layer, l1)


func test_release_is_the_inverse_of_make() -> void:
	var doc := _doc()
	var outer := Fx.square(doc, _layer(doc), Vector2i(0, 0), 20)
	doc.faces.set_name(outer, "Wall")
	var inner := Fx.square(doc, _layer(doc), Vector2i(5, 5), 6, Color.RED)
	var ring := doc.faces.get_face(inner).loop.duplicate()
	FaceHoles.make(doc, _plan(doc, [inner])["pairs"])
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, outer)
	var touched := FaceHoles.touched_holes(doc, sel)
	assert_eq(FaceHoles.release_refusal(doc, touched), "")
	var released := FaceHoles.release(doc, touched)
	assert_size(released, 1)
	var f := doc.faces.get_face(released[0])
	assert_false(doc.faces.get_face(outer).has_holes())
	assert_eq(f.layer, doc.faces.get_face(outer).layer)
	var ids := Array(f.loop)
	ids.sort()
	var want := Array(ring)
	want.sort()
	assert_eq(ids, want)
	assert_eq(f.name, "Wall hole")
	assert_eq(f.fill, doc.faces.get_face(outer).fill)
	assert_lt(TopologyOps.paint_rank(doc, outer).y, TopologyOps.paint_rank(doc, released[0]).y)


func test_touched_holes_follows_the_vertex_or_edge_picked() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 20, 5)
	var hole: PackedInt32Array = d["hole"]
	var by_vertex := SelectionModel.new()
	by_vertex.add(SelectionModel.Kind.VERTEX, int(hole[0]))
	assert_eq(FaceHoles.touched_holes(doc, by_vertex), [{"face": int(d["face"]), "hole": 0}])
	var by_edge := SelectionModel.new()
	by_edge.add(SelectionModel.Kind.EDGE, doc.edges.find_between(int(hole[1]), int(hole[2])))
	assert_eq(FaceHoles.touched_holes(doc, by_edge), [{"face": int(d["face"]), "hole": 0}])
	var on_outer := SelectionModel.new()
	on_outer.add(SelectionModel.Kind.VERTEX, int((d["outer"] as PackedInt32Array)[0]))
	assert_empty(FaceHoles.touched_holes(doc, on_outer))


func test_release_with_nothing_touched_is_refused() -> void:
	var doc := _doc()
	assert_ne(FaceHoles.release_refusal(doc, [] as Array[Dictionary]), "")
