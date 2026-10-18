extends "res://tests/framework/test_case.gd"
## TopologyOps: vertex reuse, edge dedup/self-reject, close_face threshold, delete-cascade, move,
## ribbon-shape Add-Line, compound shapes (see CLAUDE.md).


func test_vertex_at_or_create_reuses() -> void:
	var doc := AssetDocument.new()
	var a := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	var b := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	assert_eq(a, b)
	assert_eq(doc.vertices.size(), 1)


func test_snap_decimal_rounds_to_nearest_tenth() -> void:
	assert_eq(TopologyOps.snap_decimal(Vector2(1.23, -0.47)), Vector2(1.2, -0.5))
	assert_eq(TopologyOps.snap_decimal(Vector2(2.0, 3.0)), Vector2(2.0, 3.0))


func test_on_decimal_grid_accepts_tenths_and_rejects_everything_finer() -> void:
	for v in [0.0, 1.0, 24.8, -0.3, 58.1, 4.3]:
		assert_true(TopologyOps.on_decimal_grid(v), str(v))
	assert_true(TopologyOps.on_decimal_grid(Vector2(24.8, 58.3).x))  # a float32-stored tenth
	for v in [24.568562, 58.369026, 0.05, 0.0001, -0.12]:
		assert_false(TopologyOps.on_decimal_grid(v), str(v))


func test_connect_dedups_and_rejects_self() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e1 := TopologyOps.connect_vertices(doc, v1, v2, 0)
	var e2 := TopologyOps.connect_vertices(doc, v2, v1, 0)
	assert_eq(e1, e2)
	assert_eq(doc.edges.size(), 1)
	assert_eq(TopologyOps.connect_vertices(doc, v1, v1, 0), -1)


func test_close_face_requires_three() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.close_face(doc, PackedInt32Array([1, 2]), 0, Color.GREEN), -1)
	assert_ne(TopologyOps.close_face(doc, PackedInt32Array([1, 2, 3]), 0, Color.GREEN), -1)


func test_add_default_shape() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_ne(fid, -1)
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)


func test_default_shape_corners_centered_and_clamped() -> void:
	# Centered square: corners are center ± half, CW from top-left.
	var c := TopologyOps.default_shape_corners(32, Vector2i(8, 8), 4)
	assert_eq(c, [Vector2i(4, 4), Vector2i(12, 4), Vector2i(12, 12), Vector2i(4, 12)] as Array[Vector2i])
	# Near a corner the square is clamped to the canvas (and the preview must match add_default_shape).
	var clamped := TopologyOps.default_shape_corners(32, Vector2i(1, 1), 4)
	assert_eq(clamped, [Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 5), Vector2i(0, 5)] as Array[Vector2i])
	# Matches what add_default_shape actually builds.
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var built := PackedVector2Array()
	for vid in doc.faces.get_face(fid).loop:
		built.append(doc.vertices.get_pos(int(vid)))
	assert_eq(built, PackedVector2Array([Vector2(4, 4), Vector2(12, 4), Vector2(12, 12), Vector2(4, 12)]))


func test_add_polygon_shape_triangle() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.TRIANGLE, 32, Vector2i(8, 8), 4)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED)
	assert_ne(fid, -1)
	assert_eq(doc.vertices.size(), 3)
	assert_eq(doc.edges.size(), 3)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.faces.get_face(fid).loop.size(), 3)


func test_add_polygon_shape_hexagon() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.HEXAGON, 32, Vector2i(16, 16), 6)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED)
	assert_ne(fid, -1)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.size(), 1)


func test_add_polygon_shape_defaults_to_straight_edges_without_edge_curves() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.SQUARE, 32, Vector2i(8, 8), 4)
	TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED)
	for eid in doc.edges.ids():
		assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


func test_make_shape_from_vertices_needs_at_least_3() -> void:
	var doc := AssetDocument.new()
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(1, 0))
	var fid := TopologyOps.make_shape_from_vertices(doc, [v0, v1], 0, Color.RED)
	assert_eq(fid, -1)
	assert_eq(doc.faces.size(), 0)


func test_make_shape_from_vertices_copies_not_reuses_originals() -> void:
	var doc := AssetDocument.new()
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(4, 0))
	var v2 := doc.vertices.add(Vector2(4, 4))
	var fid := TopologyOps.make_shape_from_vertices(doc, [v0, v1, v2], 0, Color.RED)
	assert_ne(fid, -1)
	assert_eq(doc.vertices.size(), 6)  # 3 originals + 3 fresh copies, never shared
	var f := doc.faces.get_face(fid)
	assert_eq(f.loop.size(), 3)
	for id in f.loop:
		assert_false(int(id) in [v0, v1, v2])
	assert_eq(doc.edges.size(), 3)


func test_make_shape_from_vertices_orders_loop_by_angle_not_input_order() -> void:
	var doc := AssetDocument.new()
	# A square's corners fed in a self-crossing (diagonal) order -- angle-sort must still produce
	# a clean, non-self-intersecting loop (each edge one full side/diagonal-free) regardless.
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(4, 4))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(0, 4))
	var fid := TopologyOps.make_shape_from_vertices(doc, [v0, v1, v2, v3], 0, Color.RED)
	var f := doc.faces.get_face(fid)
	var positions: Array[Vector2] = []
	for id in f.loop:
		positions.append(doc.vertices.get_pos(id))
	# Consecutive loop positions must be axis-aligned square sides (length 4), never a diagonal
	# (length ~5.66) -- proves the loop was re-ordered around the centroid, not input order.
	for i in positions.size():
		var a: Vector2 = positions[i]
		var b: Vector2 = positions[(i + 1) % positions.size()]
		assert_eq(a.distance_to(b), 4.0)


## --- Line commit op (LineTool's, see .claude/docs/LINES.md) ----------------------------------


func test_add_line_creates_a_line_with_one_vertex_per_cell() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var cells: Array[Vector2] = [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)]
	var lid := TopologyOps.add_line(doc, cells, layer, 2.0, Color.BLACK, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	assert_ne(lid, -1)
	assert_eq(doc.vertices.size(), 3)  # one per clicked point, not 2N like the old ribbon
	assert_eq(doc.edges.size(), 2)
	var l := doc.lines.get_line(lid)
	assert_eq(l.chain.size(), 3)
	assert_eq(l.layer, layer)
	assert_eq(l.outline_width, 2.0)
	assert_eq(l.outline_color, Color.BLACK)


func test_add_line_needs_at_least_two_points() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var cells: Array[Vector2] = [Vector2(0, 0)]
	assert_eq(TopologyOps.add_line(doc, cells, layer, 1.0, Color.BLACK, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT), -1)
	assert_eq(doc.lines.count(), 0)


func test_add_line_reuses_an_existing_vertex_at_the_same_cell() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var existing := doc.vertices.add(Vector2(0, 0))
	var cells: Array[Vector2] = [Vector2(0, 0), Vector2(4, 0)]
	var lid := TopologyOps.add_line(doc, cells, layer, 1.0, Color.BLACK, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	assert_eq(int(doc.lines.get_line(lid).chain[0]), existing)
	assert_eq(doc.vertices.size(), 2)  # no duplicate minted at (0,0)


func test_document_counts_separates_top_level_from_sub_layers() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	doc.layers.add("Second")
	doc.layers.add_sub_layer(layer, "Group")
	var c := TopologyOps.document_counts(doc)
	assert_eq(c["layers"], 2)
	assert_eq(c["sub_layers"], 1)


func test_document_counts_excludes_compound_parts_from_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(14, 8), 4, layer, Color.RED)
	doc.faces.get_face(part).part_of = fid
	var c := TopologyOps.document_counts(doc)
	assert_eq(c["shapes"], 1)  # a part is not its own top-level row


func test_set_shape_hidden_cascades_to_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	ShapeVisibility.set_shape_hidden(doc, fid, true)
	assert_true(doc.faces.get_face(fid).hidden)
	for eid in boundary:
		assert_true(doc.edges.get_edge(eid).hidden)
	ShapeVisibility.set_shape_hidden(doc, fid, false)
	assert_false(doc.faces.get_face(fid).hidden)
	for eid in boundary:
		assert_false(doc.edges.get_edge(eid).hidden)


func test_delete_shape_removes_face_and_its_own_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED)
	var edge_ids: Array = TopologyQueries.boundary_edge_ids(doc, f1)
	var result := TopologyDelete.delete_shape(doc, f1)
	assert_false(doc.faces.has(f1))
	for eid in edge_ids:
		assert_false(doc.edges.has(int(eid)))
	assert_eq(result["faces"], [f1])
	assert_eq((result["edges"] as Array).size(), 4)  # add_default_shape is always a 4-edge square


## Two faces sharing a full boundary edge (not just a corner vertex) -- boundary_edge_ids dedups via
## find_between, so the shared border between "in" and "Shape 2" is literally the same edge id in
## both loops. Regression test: deleting the "Shape 2" row used to also delete that shared edge
## outright, breaking "in"'s boundary (losing its outline/curve there) even though the "in" face row
## itself survived -- delete_shape must leave an edge alone if another still-existing face's
## boundary still depends on it.
func test_delete_shape_keeps_edge_still_used_by_neighboring_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(3, 0))
	var v2 := doc.vertices.add(Vector2(3, 3))
	var v3 := doc.vertices.add(Vector2(0, 3))
	var v4 := doc.vertices.add(Vector2(6, 0))
	var v5 := doc.vertices.add(Vector2(6, 3))
	var shared_eid := doc.edges.add(v1, v2, layer)
	doc.edges.add(v0, v1, layer)
	doc.edges.add(v2, v3, layer)
	doc.edges.add(v3, v0, layer)
	var face_in := doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color.RED)
	doc.edges.add(v4, v1, layer)
	doc.edges.add(v5, v4, layer)
	doc.edges.add(v2, v5, layer)
	var face_shape2 := doc.faces.add(PackedInt32Array([v1, v4, v5, v2]), layer, Color.BLUE)
	assert_has(TopologyQueries.boundary_edge_ids(doc, face_in) as Array, shared_eid)
	assert_has(TopologyQueries.boundary_edge_ids(doc, face_shape2) as Array, shared_eid)

	var result := TopologyDelete.delete_shape(doc, face_shape2)

	assert_false(doc.faces.has(face_shape2))
	assert_true(doc.faces.has(face_in))
	assert_true(doc.edges.has(shared_eid))
	assert_false((result["edges"] as Array).has(shared_eid))
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


## ShapeVisibility.edge_visible: an edge that bounds faces has no presence of its own, so it is visible
## only while at least one face it bounds is. An edge bounding no face answers for itself.
func test_edge_visible_false_when_every_face_it_bounds_is_on_a_hidden_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var hidden := doc.layers.add("Hidden")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	assert_true(ShapeVisibility.edge_visible(doc, boundary[0]))
	doc.faces.set_layer(fid, hidden)   # face moves, edges deliberately left on the visible layer
	doc.layers.set_visible(hidden, false)
	assert_false(ShapeVisibility.edge_visible(doc, boundary[0]))
	assert_false(ShapeVisibility.vertex_visible(doc, doc.edges.get_edge(boundary[0]).a))


func test_edge_visible_true_while_one_bounded_face_is_still_visible() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyQueries.boundary_edge_ids(doc, fid)
	var shared := doc.faces.add(doc.faces.get_face(fid).loop.duplicate(), base, Color.BLUE)
	doc.faces.set_hidden(shared, true)
	assert_true(ShapeVisibility.edge_visible(doc, boundary[0]))


## A hexagon flipped horizontally reflects every vertex's X about the selection's own bbox
## midline (axis2 = 0 + 10 = 10) -- same ids, same count, unlike Mirror Shape, which creates new
## ones on the replaced side. The face loop ends up the exact reverse of the original (winding
## flips along with the reflection).
func test_flip_shape_horizontal_reflects_positions_in_place() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_top := doc.vertices.add(Vector2i(5, 0))
	var v_ur := doc.vertices.add(Vector2i(10, 3))
	var v_lr := doc.vertices.add(Vector2i(10, 7))
	var v_bottom := doc.vertices.add(Vector2i(5, 10))
	var v_ll := doc.vertices.add(Vector2i(0, 7))
	var v_ul := doc.vertices.add(Vector2i(0, 3))
	var loop := PackedInt32Array([v_top, v_ur, v_lr, v_bottom, v_ll, v_ul])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var v_count := doc.vertices.size()
	var e_count := doc.edges.size()
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.HORIZONTAL)
	assert_eq(doc.vertices.size(), v_count)
	assert_eq(doc.edges.size(), e_count)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.vertices.get_pos(v_top), Vector2(5, 0))
	assert_eq(doc.vertices.get_pos(v_ur), Vector2(0, 3))
	assert_eq(doc.vertices.get_pos(v_lr), Vector2(0, 7))
	assert_eq(doc.vertices.get_pos(v_bottom), Vector2(5, 10))
	assert_eq(doc.vertices.get_pos(v_ll), Vector2(10, 7))
	assert_eq(doc.vertices.get_pos(v_ul), Vector2(10, 3))
	assert_eq(doc.faces.get_face(fid).loop, PackedInt32Array([v_ul, v_ll, v_bottom, v_lr, v_ur, v_top]))


## Same hexagon, FlipDir.VERTICAL -- axis2 = 0 + 10 = 10, reflects Y instead of X.
func test_flip_shape_vertical_reflects_y() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_top := doc.vertices.add(Vector2i(5, 0))
	var v_ur := doc.vertices.add(Vector2i(10, 3))
	var v_lr := doc.vertices.add(Vector2i(10, 7))
	var v_bottom := doc.vertices.add(Vector2i(5, 10))
	var v_ll := doc.vertices.add(Vector2i(0, 7))
	var v_ul := doc.vertices.add(Vector2i(0, 3))
	var loop := PackedInt32Array([v_top, v_ur, v_lr, v_bottom, v_ll, v_ul])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.VERTICAL)
	assert_eq(doc.vertices.get_pos(v_top), Vector2(5, 10))
	assert_eq(doc.vertices.get_pos(v_ur), Vector2(10, 7))
	assert_eq(doc.vertices.get_pos(v_lr), Vector2(10, 3))
	assert_eq(doc.vertices.get_pos(v_bottom), Vector2(5, 0))
	assert_eq(doc.vertices.get_pos(v_ll), Vector2(0, 3))
	assert_eq(doc.vertices.get_pos(v_ul), Vector2(0, 7))


## Flipping twice about the same selection restores every vertex to its exact original position
## (the vertex set's min/max on the flipped axis is unchanged by a flip, since flipping just
## permutes which id holds which coordinate) -- and the loop's winding is restored too (reversed
## twice = original order).
func test_flip_shape_twice_is_identity() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_top := doc.vertices.add(Vector2i(5, 0))
	var v_ur := doc.vertices.add(Vector2i(10, 3))
	var v_lr := doc.vertices.add(Vector2i(10, 7))
	var v_bottom := doc.vertices.add(Vector2i(5, 10))
	var v_ll := doc.vertices.add(Vector2i(0, 7))
	var v_ul := doc.vertices.add(Vector2i(0, 3))
	var loop := PackedInt32Array([v_top, v_ur, v_lr, v_bottom, v_ll, v_ul])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var orig_loop := loop.duplicate()
	var orig_positions: Dictionary[int, Vector2] = {}
	for v in loop:
		orig_positions[int(v)] = doc.vertices.get_pos(int(v))
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.HORIZONTAL)
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.HORIZONTAL)
	for v in loop:
		assert_eq(doc.vertices.get_pos(int(v)), orig_positions[int(v)])
	assert_eq(doc.faces.get_face(fid).loop, orig_loop)


## A curved edge's cp1/cp2 mirror in place (endpoint-relative offsets, no swap between them --
## unlike mirror_edge_curves' cross-edge case, a/b identities don't change here since it's the same
## edge, not a paired one).
## Regression: a face's gradient axis (p0/p1) is an ABSOLUTE world position, unlike a curved edge's
## vertex-relative cp1/cp2 -- flip_shape used to reverse the loop/mirror curves but leave a face's
## gradient handles untouched, so a duplicated+flipped gradient face kept pointing at wherever the
## ORIGINAL's axis was, detached from the now-mirrored shape.
func test_flip_shape_mirrors_face_gradient_axis() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var loop := PackedInt32Array([v1, v2, v3, v4])
	var fid := doc.faces.add(loop, layer, Color.WHITE)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	g.p0 = Vector2(2, 5)
	g.p1 = Vector2(8, 5)
	doc.faces.set_gradient(fid, g)
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.HORIZONTAL)
	# bbox x range 0..10 -> axis2 = 10, so (x, y) mirrors to (10 - x, y)
	var flipped := doc.faces.get_face(fid).gradient
	assert_eq(flipped.p0, Vector2(8, 5))
	assert_eq(flipped.p1, Vector2(2, 5))


func test_flip_shape_mirrors_curve_control_offsets() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var va := doc.vertices.add(Vector2i(0, 0))
	var vb := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(va, vb, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1.5, -2.0)
	e.extra_cp1 = [Vector2(0.5, 0.5)]
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.HORIZONTAL)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2(-1.5, -2.0))
	assert_eq(doc.edges.get_edge(eid).extra_cp1, [Vector2(-0.5, 0.5)])


## Works on a standalone raw-edge chain (no face) -- selection_target/connected_component from an
## EDGE seed floods to both vertices, faces stay empty, only positions/curve offsets touched.
func test_flip_shape_on_a_faceless_edge_chain() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var va := doc.vertices.add(Vector2i(0, 0))
	var vb := doc.vertices.add(Vector2i(10, 0))
	var vc := doc.vertices.add(Vector2i(10, 4))
	var eid1 := doc.edges.add(va, vb, layer)
	var eid2 := doc.edges.add(vb, vc, layer)
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.EDGE, eid1)
	assert_true(target["edges"].has(eid2))  # confirms the chain floods to both edges
	TransformOps.flip_shape(doc, target, TransformOps.FlipDir.HORIZONTAL)
	assert_eq(doc.vertices.get_pos(va), Vector2(10, 0))
	assert_eq(doc.vertices.get_pos(vb), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(vc), Vector2(0, 4))
	assert_eq(doc.faces.size(), 0)


func test_copy_paste_layer_of_a_component_master_is_plain_and_unlinked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var blob := ClipboardOps.copy_layer(doc, master)
	var new_id := ClipboardOps.paste_layer(doc, blob)
	assert_ne(new_id, -1)
	assert_false(ComponentOps.is_component(doc, new_id))


## --- set_edges_curve_kind / common_curve_kind (CurveKindPanel + the 0-key cycle) -----------------


## signed_area was promoted from private (_signed_area) to public for GridFilter -- the same
## promotion PolyMath.signed_area got for SvgFilter's sake. Guards the shoelace maths itself, plus
## that the promotion didn't silently change its own two in-file callers (_inset_loop's winding
## check, enclosing_loop's smallest-containing-loop area comparison).
func test_signed_area_shoelace_of_a_known_square() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	assert_true(is_equal_approx(absf(PolyMath.signed_area(square)), 16.0))


func test_signed_area_sign_flips_with_winding() -> void:
	var ccw := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var cw := PackedVector2Array([Vector2(0, 0), Vector2(0, 4), Vector2(4, 4), Vector2(4, 0)])
	assert_true(PolyMath.signed_area(ccw) * PolyMath.signed_area(cw) < 0.0)


# --- split_face / split_candidate_face --------------------------------------
# default_shape_corners' square loop is [0,1,2,3] in winding order, so indices 0/2 (and 1/3) are the
# only non-adjacent pair -- 0/1, 1/2, 2/3 and the wraparound 3/0 are all adjacent and must refuse.


func test_close_line_candidate_requires_three_points_and_no_wrap_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var two_pt := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	assert_false(TopologyOps.close_line_candidate(doc, two_pt))

	var v3 := doc.vertices.add(Vector2(4, 4))
	doc.edges.add(v2, v3, layer)
	var three_pt := doc.lines.add(PackedInt32Array([v1, v2, v3]), layer)
	assert_true(TopologyOps.close_line_candidate(doc, three_pt))
	doc.edges.add(v3, v1, layer)  # already has a wrap edge
	assert_false(TopologyOps.close_line_candidate(doc, three_pt))


func test_close_line_mints_the_wrap_edge_and_a_transparent_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(4, 4))
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), layer)
	doc.lines.set_outline(lid, 2.0, Color.RED, FaceData.OutlineJoin.ROUND, LineData.LineCap.ROUND)
	doc.lines.set_name(lid, "Roof")
	doc.lines.set_hidden(lid, true)

	var fid := TopologyOps.close_line(doc, lid)
	assert_ne(fid, -1)
	assert_null(doc.lines.get_line(lid))
	assert_ne(doc.edges.find_between(v3, v1), -1)  # the new wrap edge
	var f := doc.faces.get_face(fid)
	assert_eq(f.loop, PackedInt32Array([v1, v2, v3]))
	assert_eq(f.layer, layer)
	assert_eq(f.hidden, true)
	assert_eq(f.name, "Roof")
	assert_eq(f.fill.a, 0.0)  # transparent -- looks like the open outline it was a moment ago
	assert_true(f.has_outline())
	assert_eq(f.outline_width, 2.0)
	assert_eq(f.outline_color, Color.RED)
	assert_eq(f.outline_align, FaceData.OutlineAlign.CENTER)
	assert_eq(f.outline_join, FaceData.OutlineJoin.ROUND)


func test_open_face_candidate_refuses_an_edge_shared_by_two_faces() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var v4 := doc.vertices.add(Vector2i(0, 4))
	var v5 := doc.vertices.add(Vector2i(8, 0))
	var v6 := doc.vertices.add(Vector2i(8, 4))
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	doc.edges.add(v3, v4, layer)
	doc.edges.add(v4, v1, layer)
	var fa := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.RED)
	var shared_eid := doc.edges.find_between(v2, v3)
	doc.edges.add(v3, v6, layer)
	doc.edges.add(v6, v5, layer)
	doc.edges.add(v5, v2, layer)
	doc.faces.add(PackedInt32Array([v2, v3, v6, v5]), layer, Color.BLUE)  # shares edge v2-v3 with `fa`
	assert_false(TopologyOps.open_face_candidate(doc, fa, shared_eid))


func test_open_face_drops_the_edge_and_creates_a_line_from_the_rest() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	doc.faces.set_outline(fid, 1.5, Color.GREEN, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.BEVEL)
	doc.faces.set_name(fid, "Wall")
	var loop := doc.faces.get_face(fid).loop
	var cut_eid := doc.edges.find_between(int(loop[0]), int(loop[1]))

	var lid := TopologyOps.open_face(doc, fid, cut_eid)
	assert_ne(lid, -1)
	assert_null(doc.faces.get_face(fid))
	assert_eq(doc.edges.find_between(int(loop[0]), int(loop[1])), -1)  # the cut edge is gone
	var l := doc.lines.get_line(lid)
	assert_eq(l.chain.size(), loop.size())
	assert_eq(int(l.chain[l.chain.size() - 1]), int(loop[0]))  # chain ends right at the cut
	assert_eq(int(l.chain[0]), int(loop[1]))  # and starts right after it
	assert_eq(l.name, "Wall")
	assert_true(l.has_outline())
	assert_eq(l.outline_width, 1.5)
	assert_eq(l.outline_color, Color.GREEN)
	assert_eq(l.outline_join, FaceData.OutlineJoin.BEVEL)
	assert_eq(l.outline_cap, LineData.LineCap.BUTT)
	# Every OTHER boundary edge survives untouched -- only the cut edge itself was ever removed.
	assert_ne(doc.edges.find_between(int(loop[1]), int(loop[2])), -1)
	assert_ne(doc.edges.find_between(int(loop[2]), int(loop[3])), -1)


func test_open_face_preserves_a_curved_edges_bow() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var cut_eid := doc.edges.find_between(int(loop[0]), int(loop[1]))
	var kept_eid := doc.edges.find_between(int(loop[1]), int(loop[2]))
	var kept_edge := doc.edges.get_edge(kept_eid)
	kept_edge.curve = EdgeData.CurveKind.QUAD
	kept_edge.cp1 = Vector2(0.3, 0.1)

	TopologyOps.open_face(doc, fid, cut_eid)
	var still_there := doc.edges.find_between(int(loop[1]), int(loop[2]))
	assert_ne(still_there, -1)
	assert_eq(doc.edges.get_edge(still_there).curve, EdgeData.CurveKind.QUAD)
	assert_eq(doc.edges.get_edge(still_there).cp1, Vector2(0.3, 0.1))


func test_close_then_open_round_trips_width_and_colour() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(4, 4))
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), layer)
	doc.lines.set_outline(lid, 3.0, Color.YELLOW, FaceData.OutlineJoin.MITER, LineData.LineCap.SQUARE)

	var fid := TopologyOps.close_line(doc, lid)
	assert_ne(fid, -1)
	var f := doc.faces.get_face(fid)
	var wrap_eid := doc.edges.find_between(v3, v1)

	var reopened_lid := TopologyOps.open_face(doc, fid, wrap_eid)
	assert_ne(reopened_lid, -1)
	var l := doc.lines.get_line(reopened_lid)
	assert_eq(l.outline_width, 3.0)
	assert_eq(l.outline_color, Color.YELLOW)
	assert_eq(l.outline_join, FaceData.OutlineJoin.MITER)
	assert_eq(l.outline_cap, LineData.LineCap.BUTT)  # cap was never part of the face's own outline -- defaults BUTT again


# --- layer_faces --------------------------------------------------------------


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_delete_parts_hands_the_compound_to_the_largest_survivor() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var big := TopologyOps.add_default_shape(doc, Vector2i(60, 4), 3, s["base"], Color.RED)
	doc.faces.get_face(big).part_of = s["primary"]
	var p := doc.faces.get_face(s["primary"])
	p.name = "Belt"
	p.side = "left"
	CompoundOps.delete_parts(doc, [s["primary"]] as Array[int])
	assert_null(doc.faces.get_face(s["primary"]))
	assert_eq(doc.faces.get_face(big).part_of, -1)
	assert_eq(doc.faces.get_face(s["part"]).part_of, big)
	assert_eq(doc.faces.get_face(big).name, "Belt")
	assert_eq(doc.faces.get_face(big).side, "left")
	assert_eq(TopologyQueries.layer_shapes(doc, s["base"]).size(), 2)  # the compound and `other`
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A rect face with its own vertices and edges.
func _own_rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var loop := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		loop.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
	return doc.faces.add(loop, layer, Color.RED)


## A compound in islands becomes one shape per island: the primary's group keeps it, every other group
## gets its largest outline as primary, the name made unique, the outline flag carried.
func test_split_disconnected_compound_makes_one_shape_per_island() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _own_rect(doc, layer, 0, 0, 4, 4)
	var a2 := _own_rect(doc, layer, 4, 0, 6, 4)  # touches a
	var b := _own_rect(doc, layer, 20, 0, 22, 2)
	var b2 := _own_rect(doc, layer, 22, 0, 30, 4)  # touches b, the larger of the island
	for fid in [a2, b, b2]:
		doc.faces.get_face(fid).part_of = a
	doc.faces.get_face(a).name = "belt"
	doc.faces.get_face(a).layer_outline = true
	var got := CompoundOps.split_disconnected_compound(doc, a)
	assert_eq(got, [a, b2] as Array[int])
	assert_eq(doc.faces.get_face(a2).part_of, a)
	assert_eq(doc.faces.get_face(b2).part_of, -1)
	assert_eq(doc.faces.get_face(b).part_of, b2)
	assert_eq(doc.faces.get_face(b2).name, "belt_2")
	assert_true(doc.faces.get_face(b2).layer_outline)
	assert_eq(TopologyQueries.layer_shapes(doc, layer).size(), 2)


## The flood walks the stores' vertex indexes (O(component)); a compound's parts ride along even
## though they share no vertex, and edges/faces come back in ascending id order.
func test_connected_component_floods_a_compound_and_sorts_its_ids() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 2, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 2, layer, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, part)
	assert_eq(comp["faces"], [primary, part] as Array[int])
	assert_false((comp["faces"] as Array).has(other))
	var edges: Array[int] = comp["edges"]
	var sorted := edges.duplicate()
	sorted.sort()
	assert_eq(edges, sorted)
	assert_eq(edges.size(), 8)
	assert_eq(comp, TopologyQueries.connected_component_using(doc, SelectionModel.Kind.FACE, part,
		CompoundOps.parts_by_primary(doc)))
