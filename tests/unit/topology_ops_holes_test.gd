extends "res://tests/framework/test_case.gd"
## TopologyOps cascades over a face's hole rings (.claude/docs/HOLES.md "Cascades"): a hole is a ring on
## the face, so delete / merge / split-edge / duplicate / flip / components all have to walk it.

const Fx := preload("res://tests/framework/holes_fixture.gd")


func _doc() -> AssetDocument:
	return AssetDocument.new()


func _layer(doc: AssetDocument) -> int:
	return doc.layers.order()[0]


func test_boundary_edges_cover_both_rings() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	assert_size(TopologyOps.boundary_edge_ids(doc, int(d["face"])), 8)


func test_faces_along_edge_finds_the_face_from_a_hole_edge() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	var eid := doc.edges.find_between(hole[0], hole[1])
	assert_eq(TopologyOps.faces_along_edge(doc, eid), [int(d["face"])])


func test_shape_component_and_flood_carry_the_hole_vertices() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var comp := TopologyOps.shape_component(doc, int(d["face"]))
	assert_size(comp["vertices"], 8)
	assert_size(comp["edges"], 8)
	var flood := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, int(d["face"]))
	assert_size(flood["vertices"], 8)
	assert_size(flood["edges"], 8)


func test_delete_shape_removes_hole_edges_and_vertices() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	TopologyOps.delete_shape(doc, int(d["face"]))
	assert_eq(doc.faces.ids().size(), 0)
	assert_eq(doc.edges.ids().size(), 0)
	assert_eq(doc.vertices.size(), 0)


func test_delete_vertex_on_a_hole_drops_only_that_hole() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	TopologyOps.delete_vertex(doc, hole[0])
	var f := doc.faces.get_face(int(d["face"]))
	assert_not_null(f)
	assert_false(f.has_holes())
	assert_eq(f.loop, d["outer"])
	assert_false(doc.faces.touches_vertex(hole[0]))


func test_delete_vertex_on_the_outer_ring_removes_the_face() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var outer: PackedInt32Array = d["outer"]
	TopologyOps.delete_vertex(doc, outer[0])
	assert_false(doc.faces.has(int(d["face"])))


func test_dissolve_a_hole_corner_keeps_a_three_corner_hole() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	TopologyOps.dissolve_vertex(doc, hole[0])
	var f := doc.faces.get_face(int(d["face"]))
	assert_size(f.holes, 1)
	assert_size(f.holes[0], 3)
	assert_false(f.holes[0].has(hole[0]))
	assert_size(f.loop, 4)


func test_dissolving_a_triangular_hole_corner_drops_the_hole() -> void:
	var doc := _doc()
	var layer := _layer(doc)
	var d := Fx.donut(doc, layer, Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	TopologyOps.dissolve_vertex(doc, hole[0])
	var ring := doc.faces.get_face(int(d["face"])).holes[0]
	TopologyOps.dissolve_vertex(doc, ring[0])  # 3 -> 2 corners: not a ring any more
	assert_false(doc.faces.get_face(int(d["face"])).has_holes())


func test_merge_vertices_collapses_a_hole_below_three_corners() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	TopologyOps.merge_vertices(doc, [hole[0], hole[1]] as Array[int])
	var ring := doc.faces.get_face(int(d["face"])).holes[0]
	assert_size(ring, 3)
	TopologyOps.merge_vertices(doc, [ring[0], ring[1]] as Array[int])
	assert_false(doc.faces.get_face(int(d["face"])).has_holes())


func test_insert_vertex_on_a_hole_edge_threads_into_the_hole_ring() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	var eid := doc.edges.find_between(hole[0], hole[1])
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2(5, 3))
	var f := doc.faces.get_face(int(d["face"]))
	assert_size(f.holes[0], 5)
	assert_true(f.holes[0].has(v))
	assert_size(f.loop, 4)


func test_split_edge_exact_threads_into_a_hole_ring() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	var c1 := PackedVector2Array([Vector2(7, 3), Vector2(7, 3), Vector2(7, 5), Vector2(7, 5)])
	var c2 := PackedVector2Array([Vector2(7, 5), Vector2(7, 5), Vector2(7, 7), Vector2(7, 7)])
	var curves: Array[PackedVector2Array] = [c1, c2]
	var ids := TopologyOps.split_edge_exact(doc, hole[1], hole[2], PackedVector2Array([Vector2(7, 5)]), curves)
	assert_size(ids, 1)
	assert_size(doc.faces.get_face(int(d["face"])).holes[0], 5)


func test_flip_shape_reverses_every_ring() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var before_hole: PackedInt32Array = (d["hole"] as PackedInt32Array).duplicate()
	TopologyOps.flip_shape(doc, TopologyOps.shape_component(doc, int(d["face"])), TopologyOps.FlipDir.HORIZONTAL)
	var f := doc.faces.get_face(int(d["face"]))
	var expected := before_hole.duplicate()
	expected.reverse()
	assert_eq(f.holes[0], expected)


func test_duplicate_layer_copies_the_holes() -> void:
	var doc := _doc()
	var layer := _layer(doc)
	var d := Fx.donut(doc, layer, Vector2i(0, 0), 10, 3)
	var copy := TopologyOps.duplicate_layer(doc, layer)
	var new_faces := doc.faces.ids_in_layer(copy)
	assert_size(new_faces, 1)
	var nf := doc.faces.get_face(new_faces[0])
	assert_size(nf.holes, 1)
	for v in nf.holes[0]:
		assert_false((d["hole"] as PackedInt32Array).has(v))  # the copy owns fresh vertices


func test_ops_that_cannot_keep_holes_refuse_them() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var fid := int(d["face"])
	assert_ne(TopologyOps.holed_refusal(doc, fid), "")
	var plain := Fx.square(doc, _layer(doc), Vector2i(20, 0), 4)
	assert_eq(TopologyOps.holed_refusal(doc, plain), "")
	var outer: PackedInt32Array = d["outer"]
	assert_eq(TopologyOps.split_candidate_face(doc, outer[0], outer[2]), -1)
	var eid := doc.edges.find_between(outer[0], outer[1])
	assert_false(TopologyOps.open_face_candidate(doc, fid, eid))
	assert_false(ShapeComponentOps.can_become_shape_component(doc, fid))


func test_mirror_refuses_a_holed_face_and_simplify_does_not() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var fid := int(d["face"])
	assert_eq(ShapeSimplify.refusal(doc, [fid] as Array[int]), "")  # Simplify reduces every ring (SIMPLIFY.md)
	var target := TopologyOps.shape_component(doc, fid)
	assert_ne(ShapeMirror.refusal(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT), "")
	assert_ne(TopologyOps.holed_refusal(doc, fid), "")


func test_a_holed_face_is_never_a_compound_merge_candidate() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	assert_false(CompoundMerge._mergeable_face(doc, int(d["face"])))
