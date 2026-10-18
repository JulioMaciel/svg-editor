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
	assert_size(TopologyQueries.boundary_edge_ids(doc, int(d["face"])), 8)


func test_faces_along_edge_finds_the_face_from_a_hole_edge() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	var eid := doc.edges.find_between(hole[0], hole[1])
	assert_eq(TopologyQueries.faces_along_edge(doc, eid), [int(d["face"])])


func test_shape_component_and_flood_carry_the_hole_vertices() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var comp := TopologyQueries.shape_component(doc, int(d["face"]))
	assert_size(comp["vertices"], 8)
	assert_size(comp["edges"], 8)
	var flood := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, int(d["face"]))
	assert_size(flood["vertices"], 8)
	assert_size(flood["edges"], 8)


func test_delete_shape_removes_hole_edges_and_vertices() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	TopologyDelete.delete_shape(doc, int(d["face"]))
	assert_eq(doc.faces.ids().size(), 0)
	assert_eq(doc.edges.ids().size(), 0)
	assert_eq(doc.vertices.size(), 0)


func test_delete_vertex_on_a_hole_drops_only_that_hole() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	TopologyDelete.delete_vertex(doc, hole[0])
	var f := doc.faces.get_face(int(d["face"]))
	assert_not_null(f)
	assert_false(f.has_holes())
	assert_eq(f.loop, d["outer"])
	assert_false(doc.faces.touches_vertex(hole[0]))


func test_delete_vertex_on_the_outer_ring_removes_the_face() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var outer: PackedInt32Array = d["outer"]
	TopologyDelete.delete_vertex(doc, outer[0])
	assert_false(doc.faces.has(int(d["face"])))


func test_dissolve_a_hole_corner_keeps_a_three_corner_hole() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	VertexEdgeOps.dissolve_vertex(doc, hole[0])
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
	VertexEdgeOps.dissolve_vertex(doc, hole[0])
	var ring := doc.faces.get_face(int(d["face"])).holes[0]
	VertexEdgeOps.dissolve_vertex(doc, ring[0])  # 3 -> 2 corners: not a ring any more
	assert_false(doc.faces.get_face(int(d["face"])).has_holes())


func test_merge_vertices_collapses_a_hole_below_three_corners() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	VertexEdgeOps.merge_vertices(doc, [hole[0], hole[1]] as Array[int])
	var ring := doc.faces.get_face(int(d["face"])).holes[0]
	assert_size(ring, 3)
	VertexEdgeOps.merge_vertices(doc, [ring[0], ring[1]] as Array[int])
	assert_false(doc.faces.get_face(int(d["face"])).has_holes())


func test_insert_vertex_on_a_hole_edge_threads_into_the_hole_ring() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var hole: PackedInt32Array = d["hole"]
	var eid := doc.edges.find_between(hole[0], hole[1])
	var v := VertexEdgeOps.insert_vertex_on_edge(doc, eid, Vector2(5, 3))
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
	var ids := VertexEdgeOps.split_edge_exact(doc, hole[1], hole[2], PackedVector2Array([Vector2(7, 5)]), curves)
	assert_size(ids, 1)
	assert_size(doc.faces.get_face(int(d["face"])).holes[0], 5)


func test_flip_shape_reverses_every_ring() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var before_hole: PackedInt32Array = (d["hole"] as PackedInt32Array).duplicate()
	TransformOps.flip_shape(doc, TopologyQueries.shape_component(doc, int(d["face"])), TransformOps.FlipDir.HORIZONTAL)
	var f := doc.faces.get_face(int(d["face"]))
	var expected := before_hole.duplicate()
	expected.reverse()
	assert_eq(f.holes[0], expected)


func test_duplicate_layer_copies_the_holes() -> void:
	var doc := _doc()
	var layer := _layer(doc)
	var d := Fx.donut(doc, layer, Vector2i(0, 0), 10, 3)
	var copy := LayerEditOps.duplicate_layer(doc, layer)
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
	assert_ne(CompoundOps.holed_refusal(doc, fid), "")
	var plain := Fx.square(doc, _layer(doc), Vector2i(20, 0), 4)
	assert_eq(CompoundOps.holed_refusal(doc, plain), "")
	var outer: PackedInt32Array = d["outer"]
	assert_eq(VertexEdgeOps.split_candidate_face(doc, outer[0], outer[2]), -1)
	var eid := doc.edges.find_between(outer[0], outer[1])
	assert_false(TopologyOps.open_face_candidate(doc, fid, eid))
	assert_false(ShapeComponentOps.can_become_shape_component(doc, fid))


func test_simplify_and_mirror_take_a_holed_face() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	var fid := int(d["face"])
	assert_eq(ShapeSimplify.refusal(doc, [fid] as Array[int]), "")  # Simplify reduces every ring (SIMPLIFY.md)
	var target := TopologyQueries.shape_component(doc, fid)
	assert_eq(ShapeMirror.refusal(doc, target, TransformOps.MirrorShapeDir.LEFT_TO_RIGHT), "")  # Mirror images every ring (MIRROR.md)
	assert_ne(CompoundOps.holed_refusal(doc, fid), "")


func test_a_holed_face_is_never_a_compound_merge_candidate() -> void:
	var doc := _doc()
	var d := Fx.donut(doc, _layer(doc), Vector2i(0, 0), 10, 3)
	assert_false(CompoundMerge._mergeable_face(doc, int(d["face"])))


# --- Split: each hole goes with the half it lies on; a chord through one is refused ---------------------

## A closed ring through `pts` on `layer` (vertices + edges); returns the vertex ids.
func _ring(doc: AssetDocument, layer: int, pts: Array) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for p: Vector2 in pts:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return ids


func _rect_pts(x0: float, y0: float, x1: float, y1: float) -> Array:
	return [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]


## A 20x10 shape with corners plus mid-points at x = 10, and a 4x4 hole in each end.
func _wide(doc: AssetDocument, layer: int, left: Array = _rect_pts(2, 3, 6, 7)) -> Dictionary:
	var outer := _ring(doc, layer, [Vector2(0, 0), Vector2(10, 0), Vector2(20, 0), Vector2(20, 10),
		Vector2(10, 10), Vector2(0, 10)])
	var hl := _ring(doc, layer, left)
	var hr := _ring(doc, layer, _rect_pts(14, 3, 18, 7))
	var fid := doc.faces.add(outer, layer, Color.WHITE)
	var holes: Array[PackedInt32Array] = [hl, hr]
	doc.faces.set_holes(fid, holes)
	return {"face": fid, "outer": outer, "left": hl, "right": hr}


func test_split_hands_each_hole_to_its_own_half() -> void:
	var doc := _doc()
	var w := _wide(doc, _layer(doc))
	var fid := int(w["face"])
	var outer: PackedInt32Array = w["outer"]
	assert_eq(VertexEdgeOps.split_candidate_face(doc, outer[1], outer[4]), fid)
	var nfid := VertexEdgeOps.split_face(doc, fid, outer[1], outer[4])
	assert_ne(nfid, -1)
	var kept := doc.faces.get_face(fid)  # the arc v1..v4: the right half
	var added := doc.faces.get_face(nfid)
	assert_eq(kept.holes.size(), 1)
	assert_eq(kept.holes[0], w["right"], "the hole's own vertex ids, no copy")
	assert_eq(added.holes.size(), 1)
	assert_eq(added.holes[0], w["left"])
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))
	assert_eq(doc.faces.using_vertex(int((w["left"] as PackedInt32Array)[0])), [nfid] as Array[int])


func test_split_with_every_hole_on_one_side_leaves_the_other_half_plain() -> void:
	var doc := _doc()
	var layer := _layer(doc)
	var outer := _ring(doc, layer, [Vector2(0, 0), Vector2(10, 0), Vector2(20, 0), Vector2(20, 10),
		Vector2(10, 10), Vector2(0, 10)])
	var hole := _ring(doc, layer, _rect_pts(2, 3, 6, 7))
	var fid := doc.faces.add(outer, layer, Color.WHITE)
	var holes: Array[PackedInt32Array] = [hole]
	doc.faces.set_holes(fid, holes)
	var nfid := VertexEdgeOps.split_face(doc, fid, outer[1], outer[4])
	assert_false(doc.faces.get_face(fid).has_holes())
	assert_eq(doc.faces.get_face(nfid).holes.size(), 1)


func test_a_chord_through_or_along_a_hole_is_no_cut() -> void:
	var doc := _doc()
	var layer := _layer(doc)
	var w := _wide(doc, layer, _rect_pts(8, 3, 12, 7))  # the left hole now straddles x = 10
	var outer: PackedInt32Array = w["outer"]
	assert_eq(VertexEdgeOps.split_candidate_face(doc, outer[1], outer[4]), -1)
	var before := doc.faces.size()
	assert_eq(VertexEdgeOps.split_face(doc, int(w["face"]), outer[1], outer[4]), -1)
	assert_eq(doc.faces.size(), before, "nothing mutated")
	var doc2 := _doc()
	var w2 := _wide(doc2, _layer(doc2), _rect_pts(6, 3, 10, 7))  # its right side lies ON the chord
	var o2: PackedInt32Array = w2["outer"]
	assert_eq(VertexEdgeOps.split_candidate_face(doc2, o2[1], o2[4]), -1)


func test_a_curved_hole_side_that_bulges_across_the_chord_is_no_cut() -> void:
	var doc := _doc()
	var w := _wide(doc, _layer(doc), _rect_pts(2, 3, 5, 7))  # the hole ends 5 cells short of the chord
	var outer: PackedInt32Array = w["outer"]
	var hole: PackedInt32Array = w["left"]
	assert_eq(VertexEdgeOps.split_candidate_face(doc, outer[1], outer[4]), int(w["face"]))
	var e := doc.edges.get_edge(doc.edges.find_between(hole[1], hole[2]))
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(8, 0)
	e.cp2 = Vector2(8, 0)
	assert_eq(VertexEdgeOps.split_candidate_face(doc, outer[1], outer[4]), -1)
