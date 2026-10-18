extends "res://tests/framework/test_case.gd"
## TopologyQueries (split out of topology_ops_test.gd).


func test_add_polygon_shape_applies_optional_edge_curves() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, 32, Vector2i(16, 16), 4)
	var edge_curves := ShapeTypes.circle_edge_curves(4)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, edge_curves)
	assert_ne(fid, -1)
	var eids := TopologyQueries.boundary_edge_ids(doc, fid)
	assert_size(eids, 4)
	for eid in eids:
		assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.CUBIC)


## Capsule mixes STRAIGHT and CUBIC edges from one edge_curves array -- regression guard that
## add_polygon_shape applies each entry independently rather than assuming uniform curvature.
func test_add_polygon_shape_applies_mixed_straight_and_cubic_edge_curves() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.CAPSULE, 32, Vector2i(16, 16), 4)
	var edge_curves := ShapeTypes.capsule_edge_curves(4)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, edge_curves)
	assert_ne(fid, -1)
	var eids := TopologyQueries.boundary_edge_ids(doc, fid)
	assert_size(eids, 6)
	var straight_count := 0
	var cubic_count := 0
	for eid in eids:
		var curve := doc.edges.get_edge(eid).curve
		if curve == EdgeData.CurveKind.STRAIGHT:
			straight_count += 1
		elif curve == EdgeData.CurveKind.CUBIC:
			cubic_count += 1
	assert_eq(straight_count, 2)
	assert_eq(cubic_count, 4)


func test_boundary_edge_ids_returns_loop_edges() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	assert_eq(boundary.size(), 4)
	var all_edges := doc.edges.ids()
	for eid in boundary:
		assert_has(all_edges, eid)


func test_boundary_edge_ids_empty_for_unknown_face() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyQueries.boundary_edge_ids(doc, 999), [] as Array[int])


func test_face_owning_edge_returns_the_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	for eid in boundary:
		assert_eq(TopologyQueries.face_owning_edge(doc, eid), fid)


func test_face_owning_edge_minus_one_for_edge_with_no_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var eid := doc.edges.add(v1, v2, layer)
	assert_eq(TopologyQueries.face_owning_edge(doc, eid), -1)


func test_layer_shapes_lists_one_row_per_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var tri_corners: Array[Vector2i] = [Vector2i(20, 20), Vector2i(24, 20), Vector2i(24, 24)]
	var tri_fid := TopologyOps.add_polygon_shape(doc, tri_corners, layer, Color.BLACK)
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, other, Color.BLUE)  # noise, different layer

	var shapes := TopologyQueries.layer_shapes(doc, layer)
	assert_size(shapes, 2)
	assert_eq(shapes[0]["seed_id"], fid)
	assert_size(shapes[0]["edge_ids"], 4)
	assert_eq(shapes[1]["seed_id"], tri_fid)
	assert_size(shapes[1]["edge_ids"], 3)  # a differently-shaped face -- proves layer_shapes isn't hard-coded to one vertex count


func test_layer_shapes_empty_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Empty")
	assert_eq(TopologyQueries.layer_shapes(doc, layer), [] as Array[Dictionary])


func test_layer_of_edge_and_face_return_owning_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := TopologyQueries.boundary_edge_ids(doc, fid)[0]
	assert_eq(TopologyQueries.layer_of(doc, SelectionModel.Kind.FACE, fid), layer)
	assert_eq(TopologyQueries.layer_of(doc, SelectionModel.Kind.EDGE, eid), layer)


func test_layer_of_vertex_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var vid := doc.faces.get_face(fid).loop[0]
	assert_eq(TopologyQueries.layer_of(doc, SelectionModel.Kind.VERTEX, int(vid)), -1)


func test_layer_component_returns_only_that_layers_own_geometry() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, other, Color.BLUE)  # noise, different layer

	var comp := TopologyQueries.layer_component(doc, layer)
	assert_eq(comp["faces"], [fid] as Array[int])
	assert_size(comp["edges"], 4)
	assert_size(comp["vertices"], 4)


func test_layer_component_sub_layer_is_scoped_to_its_own_members_only() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var sub := doc.layers.add_sub_layer(layer, "Group")
	var sub_fid := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, sub, Color.BLUE)

	assert_eq(TopologyQueries.layer_component(doc, layer)["faces"], [fid] as Array[int])
	assert_eq(TopologyQueries.layer_component(doc, sub)["faces"], [sub_fid] as Array[int])


## Unlike layer_component, layer_tree_component folds a layer's sub-layers in (a group belongs to its
## owner for a Layers-panel layer pick) but still stops at that layer's own tree.
func test_layer_tree_component_includes_sub_layers_and_excludes_other_layers() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var sub := doc.layers.add_sub_layer(layer, "Group")
	var sub_fid := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, sub, Color.BLUE)
	var other_fid := TopologyOps.add_default_shape(doc, Vector2i(80, 80), 4, other, Color.GREEN)

	var tree := TopologyQueries.layer_tree_component(doc, layer)
	var verts: Array = tree["vertices"]
	assert_size(verts, 8)  # own square + the sub-layer's, not the other layer's
	assert_has_all(verts, TopologyQueries.layer_component(doc, sub)["vertices"])
	for v in TopologyQueries.layer_component(doc, other)["vertices"]:
		assert_false(verts.has(int(v)))
	assert_size(tree["edges"], 8)
	assert_has_all(tree["faces"], [fid, sub_fid])
	assert_false((tree["faces"] as Array).has(other_fid))
	var sub_tree := TopologyQueries.layer_tree_component(doc, sub)
	assert_size(sub_tree["vertices"], 4)  # a sub-layer has no children of its own
	assert_eq(sub_tree["faces"], [sub_fid] as Array[int])


func test_connected_component_isolates_one_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 3, layer, Color.BLUE)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, f1)
	assert_size(comp["vertices"], 4)
	assert_size(comp["edges"], 4)
	assert_size(comp["faces"], 1)
	var faces: Array = comp["faces"]
	assert_has(faces, f1)
	assert_false(faces.has(f2))


## A raw edge drawn touching a shape's corner (a plain doc.edges.add reusing the existing vertex
## there) genuinely shares that vertex id with the face -- connected_component floods across it, but
## shape_component (the Layers-panel-row unit backing per-row Duplicate/Delete) must not: deleting/
## duplicating that other row must never sweep in the touching face too.
func test_shape_component_does_not_flood_into_touching_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED)
	var corner := int(doc.faces.get_face(f1).loop[2])  # (9, 9) corner, shared with the raw edge below
	var far := doc.vertices.add(Vector2i(12, 12))
	var raw_eid := doc.edges.add(corner, far, layer)

	var flooded := TopologyQueries.connected_component(doc, SelectionModel.Kind.EDGE, raw_eid)
	assert_has(flooded["faces"] as Array, f1)  # baseline: connected_component does flood here

	var face_comp := TopologyQueries.shape_component(doc, f1)
	assert_has(face_comp["faces"] as Array, f1)
	assert_false((face_comp["edges"] as Array).has(raw_eid))
	assert_eq((face_comp["edges"] as Array).size(), 4)  # add_default_shape is always a 4-edge square


func test_line_edge_ids_walks_the_chain_without_wraparound() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var e12 := doc.edges.add(v1, v2, base)
	var e23 := doc.edges.add(v2, v3, base)
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), base)
	var ids := TopologyQueries.line_edge_ids(doc, lid)
	assert_eq(ids.size(), 2)
	assert_has(ids, e12)
	assert_has(ids, e23)


func test_faces_along_edge_finds_both_faces_sharing_one_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(4, 0))
	var v2 := doc.vertices.add(Vector2i(4, 4))
	var v3 := doc.vertices.add(Vector2i(0, 4))
	var shared := doc.edges.add(v1, v2, layer)
	var left := doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color.RED)
	var right := doc.faces.add(PackedInt32Array([v2, v1, v0]), layer, Color.BLUE)
	var owners := TopologyQueries.faces_along_edge(doc, shared)
	assert_has_all(owners, [left, right])


func test_open_face_candidate_accepts_a_free_edge_and_refuses_a_component_master() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var eid := TopologyQueries.boundary_edge_ids(doc, fid)[0]
	assert_true(TopologyOps.open_face_candidate(doc, fid, eid))

	doc.faces.get_face(fid).component_master = true
	assert_false(TopologyOps.open_face_candidate(doc, fid, eid))


func test_layer_faces_folds_direct_sub_layers() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(top, "Sub")
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, top, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, sub, Color.BLUE)
	var faces := TopologyQueries.layer_faces(doc, top)
	assert_true(faces.has(f1))
	assert_true(faces.has(f2))



# --- full-path name uniqueness (see .claude/docs/NAME_UNIQUENESS.md) ---------------------------


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_layer_shapes_has_one_row_per_compound() -> void:
	var s := _compound()
	var rows := TopologyQueries.layer_shapes(s["doc"], s["base"])
	assert_eq(rows.size(), 2)
	var row: Dictionary = rows[0] if int(rows[0]["seed_id"]) == s["primary"] else rows[1]
	assert_eq(row["member_ids"], [s["primary"], s["part"]])
	assert_eq((row["edge_ids"] as Array).size(), 8)  # both outlines' boundary edges


func test_connected_component_floods_across_part_links() -> void:
	var s := _compound()
	var comp := TopologyQueries.connected_component(s["doc"], SelectionModel.Kind.FACE, s["part"])
	assert_has_all(comp["faces"], [s["primary"], s["part"]])
	assert_false((comp["faces"] as Array).has(s["other"]))


func test_shape_component_of_a_primary_carries_its_parts_but_a_part_is_just_itself() -> void:
	var s := _compound()
	assert_eq(TopologyQueries.shape_component(s["doc"], s["primary"])["faces"], [s["primary"], s["part"]])
	assert_eq(TopologyQueries.shape_component(s["doc"], s["part"])["faces"], [s["part"]])
