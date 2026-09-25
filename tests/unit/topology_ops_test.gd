extends "res://tests/framework/test_case.gd"
## TopologyOps: vertex reuse, edge dedup/self-reject, close_face threshold, delete-cascade, move,
## ribbon-shape Add-Line, Border shapes (see CLAUDE.md / .claude/docs/BORDER_SHAPES.md).


func test_vertex_at_or_create_reuses() -> void:
	var doc := AssetDocument.new()
	var a := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	var b := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	assert_eq(a, b)
	assert_eq(doc.vertices.size(), 1)


func test_snap_decimal_rounds_to_nearest_tenth() -> void:
	assert_eq(TopologyOps.snap_decimal(Vector2(1.23, -0.47)), Vector2(1.2, -0.5))
	assert_eq(TopologyOps.snap_decimal(Vector2(2.0, 3.0)), Vector2(2.0, 3.0))


func test_scale_target_scales_about_bbox_center_and_snaps_to_decimal_grid() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	assert_true(TopologyOps.scale_target(doc, target, 0.5))
	# bbox center (5, 0) -- v1 moves to 5 + (0-5)*0.5 = 2.5, v2 to 5 + (10-5)*0.5 = 7.5
	assert_eq(doc.vertices.get_pos(v1), Vector2(2.5, 0))
	assert_eq(doc.vertices.get_pos(v2), Vector2(7.5, 0))


func test_scale_target_scales_curve_control_offsets_and_extras() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var va := doc.vertices.add(Vector2i(0, 0))
	var vb := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(va, vb, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1.0, 2.0)
	e.cp2 = Vector2(-1.0, 2.0)
	e.extra_cp1 = [Vector2(0.5, 0.5)]
	e.extra_cp2 = [Vector2(-0.5, 0.5)]
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	TopologyOps.scale_target(doc, target, 0.5)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2(0.5, 1.0))
	assert_eq(doc.edges.get_edge(eid).cp2, Vector2(-0.5, 1.0))
	assert_eq(doc.edges.get_edge(eid).extra_cp1, [Vector2(0.25, 0.25)])
	assert_eq(doc.edges.get_edge(eid).extra_cp2, [Vector2(-0.25, 0.25)])


## A face gradient's p0/p1 are ABSOLUTE world points (see FaceGradient's header comment), so they
## scale center-relative like the vertices do -- same regression flip_shape's own gradient test
## guards, just for scale_target.
func test_scale_target_scales_face_gradient_axis_center_relative() -> void:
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.scale_target(doc, target, 0.5)
	# bbox center (5, 5) -- p0 moves to 5 + (2-5)*0.5 = 3.5, p1 to 5 + (8-5)*0.5 = 6.5
	var scaled := doc.faces.get_face(fid).gradient
	assert_eq(scaled.p0, Vector2(3.5, 5))
	assert_eq(scaled.p1, Vector2(6.5, 5))


func test_can_scale_target_false_below_two_vertices_or_nonpositive_factor() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	assert_false(TopologyOps.can_scale_target(doc, {"vertices": [v1], "edges": [], "faces": []}, 0.5))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_false(TopologyOps.can_scale_target(doc, target, 0.0))
	assert_false(TopologyOps.can_scale_target(doc, target, -1.0))
	assert_true(TopologyOps.can_scale_target(doc, target, 1.0))


## The minimum-size rule: shrinking two vertices far enough that they'd land on the SAME 0.1
## decimal-grid point is refused outright rather than silently welding them together.
func test_can_scale_target_false_when_shrink_would_collide_on_decimal_grid() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	# bbox center (0.5, 0) -- factor 0.05 puts both v1 and v2 within 0.05 of center, snapping both
	# to the same 0.1 point (0.5, 0).
	assert_false(TopologyOps.can_scale_target(doc, target, 0.05))
	# factor 0.5 keeps them a full 0.1 apart (0.0 vs 0.1) -- distinct, so legal.
	assert_true(TopologyOps.can_scale_target(doc, target, 0.5))


func test_scale_target_refuses_and_mutates_nothing_on_illegal_shrink() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_false(TopologyOps.scale_target(doc, target, 0.05))
	assert_eq(doc.vertices.get_pos(v1), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(v2), Vector2(1, 0))


func test_scale_whole_document_compensates_px_per_cell_and_tile_period() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(2, 3))
	var v2 := doc.vertices.add(Vector2i(5, 3))
	TopologyOps.connect_vertices(doc, v1, v2, 0)
	doc.tile_period = 16
	doc.px_per_cell = 16
	assert_true(TopologyOps.scale_whole_document(doc, 2.0))
	# bbox center (3.5, 3) -- v1: 3.5 + (2-3.5)*2 = 0.5, v2: 3.5 + (5-3.5)*2 = 6.5
	assert_eq(doc.vertices.get_pos(v1), Vector2(0.5, 3))
	assert_eq(doc.vertices.get_pos(v2), Vector2(6.5, 3))
	assert_eq(doc.tile_period, 32)
	assert_eq(doc.px_per_cell, 8)


func test_scale_whole_document_leaves_zero_tile_period_freeform() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))
	doc.vertices.add(Vector2i(10, 0))
	assert_eq(doc.tile_period, 0)
	TopologyOps.scale_whole_document(doc, 2.0)
	assert_eq(doc.tile_period, 0)


func test_scale_whole_document_false_when_whole_doc_target_illegal() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))  # only 1 vertex -- can_scale_target refuses (needs 2+)
	assert_false(TopologyOps.scale_whole_document(doc, 2.0))


## A Hole's vertices are freshly minted and share nothing with its parent (see CLAUDE.md "An asset
## has a kind" / HOLES.md), so connected_component never reaches them from the parent's own seed --
## with_holes is what folds them in so a scaled parent doesn't leave its cutout behind.
func test_with_holes_folds_a_faces_hole_into_the_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var parent_only := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	assert_false((parent_only["faces"] as Array).has(hole_id))
	var with_hole := TopologyOps.with_holes(doc, parent_only)
	assert_true((with_hole["faces"] as Array).has(hole_id))
	var hole_loop := doc.faces.get_face(hole_id).loop
	for v in hole_loop:
		assert_true((with_hole["vertices"] as Array).has(int(v)))


func test_scale_document_around_scales_vertices_and_curve_offsets() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(2, 3))
	var v2 := doc.vertices.add(Vector2(6, 3))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, -1.0)
	TopologyOps.scale_document_around(doc, Vector2(4, 3), 2.0)
	assert_eq(doc.vertices.get_pos(v1), Vector2(0, 3))
	assert_eq(doc.vertices.get_pos(v2), Vector2(8, 3))
	assert_eq(e.cp1, Vector2(1.0, -2.0))


func test_scale_document_around_rounds_vertices_to_nearest_whole_cell() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(9, 9))
	TopologyOps.scale_document_around(doc, Vector2.ZERO, 1.1)
	assert_eq(doc.vertices.get_pos(v1), Vector2(10, 10))  # 9.9 rounds up, not truncated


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


func test_delete_vertex_cascades() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.connect_vertices(doc, v2, v3, 0)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	TopologyOps.delete_vertex(doc, v2)
	assert_false(doc.vertices.has(v2))
	assert_eq(doc.edges.size(), 0)   # both edges used v2
	assert_eq(doc.faces.size(), 0)   # face used v2


## Regression: delete_vertex used to remove every connected edge/face outright without checking
## whether that stranded some OTHER vertex with zero remaining owners -- a junction vertex's branch
## tips went dangling instead of being pruned like delete_edge already prunes its own two endpoints.
func test_delete_vertex_prunes_orphaned_neighbors() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var t2 := doc.vertices.add(Vector2i(-1, 0))
	TopologyOps.connect_vertices(doc, j, t1, 0)
	TopologyOps.connect_vertices(doc, j, t2, 0)
	TopologyOps.delete_vertex(doc, j)
	assert_false(doc.vertices.has(j))
	assert_false(doc.vertices.has(t1))  # left with zero owners -- must not linger as an orphan
	assert_false(doc.vertices.has(t2))


func test_delete_vertex_keeps_neighbor_still_used_elsewhere() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var other := doc.vertices.add(Vector2i(2, 0))
	TopologyOps.connect_vertices(doc, j, t1, 0)
	TopologyOps.connect_vertices(doc, t1, other, 0)
	TopologyOps.delete_vertex(doc, j)
	assert_false(doc.vertices.has(j))
	assert_true(doc.vertices.has(t1))  # still used by the t1-other edge
	assert_true(doc.vertices.has(other))


## Same bug via the real user-facing entry point: dissolving a degree-3+ junction (Vertex-mode
## right-click / Delete key) falls back to delete_vertex -- its branch tips must not go dangling.
func test_dissolve_vertex_at_junction_prunes_orphaned_branch_tips() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var t2 := doc.vertices.add(Vector2i(-1, 0))
	var t3 := doc.vertices.add(Vector2i(0, 1))
	TopologyOps.connect_vertices(doc, j, t1, 0)
	TopologyOps.connect_vertices(doc, j, t2, 0)
	TopologyOps.connect_vertices(doc, j, t3, 0)
	TopologyOps.dissolve_vertex(doc, j)  # degree 3 -> falls back to delete_vertex, not the reconnect path
	assert_false(doc.vertices.has(j))
	assert_false(doc.vertices.has(t1))
	assert_false(doc.vertices.has(t2))
	assert_false(doc.vertices.has(t3))


func test_delete_edge_prunes_orphaned_endpoints() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.delete_edge(doc, eid)
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))


func test_delete_edge_keeps_endpoint_still_in_use() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(2, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.connect_vertices(doc, v2, v3, 0)
	TopologyOps.delete_edge(doc, eid)
	assert_true(doc.vertices.has(v1) == false)   # v1 only used by the deleted edge
	assert_true(doc.vertices.has(v2))            # still used by v2-v3
	assert_true(doc.vertices.has(v3))


func test_delete_edge_keeps_endpoint_still_in_face() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	TopologyOps.delete_edge(doc, eid)
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


func test_delete_edge_or_straighten_keeps_straight_edge() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.delete_edge_or_straighten(doc, eid)
	assert_true(doc.edges.has(eid))
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


func test_delete_edge_or_straighten_reverts_curved_edge_to_straight() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, 0.5)
	TopologyOps.delete_edge_or_straighten(doc, eid)
	assert_true(doc.edges.has(eid))
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2.ZERO)  # handle offset cleared, unlike right-click straighten


func test_move_vertex_keeps_edges() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e := TopologyOps.connect_vertices(doc, v1, v2, 0)
	TopologyOps.move_vertex(doc, v1, Vector2i(5, 5))
	assert_eq(doc.vertices.get_pos(v1), Vector2(5, 5))
	assert_true(doc.edges.has(e))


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


func test_add_polygon_shape_applies_optional_edge_curves() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, 32, Vector2i(16, 16), 4)
	var edge_curves := ShapeTypes.circle_edge_curves(4)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, edge_curves)
	assert_ne(fid, -1)
	var eids := TopologyOps.boundary_edge_ids(doc, fid)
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
	var eids := TopologyOps.boundary_edge_ids(doc, fid)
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
	var lid := TopologyOps.add_line(doc, cells, layer, 2.0, Color.BLACK, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	assert_ne(lid, -1)
	assert_eq(doc.vertices.size(), 3)  # one per clicked point, not 2N like the old ribbon
	assert_eq(doc.edges.size(), 2)
	var l := doc.lines.get_line(lid)
	assert_eq(l.chain.size(), 3)
	assert_eq(l.layer, layer)
	assert_eq(l.stroke_width, 2.0)
	assert_eq(l.stroke_color, Color.BLACK)


func test_add_line_needs_at_least_two_points() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var cells: Array[Vector2] = [Vector2(0, 0)]
	assert_eq(TopologyOps.add_line(doc, cells, layer, 1.0, Color.BLACK, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT), -1)
	assert_eq(doc.lines.count(), 0)


func test_add_line_reuses_an_existing_vertex_at_the_same_cell() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var existing := doc.vertices.add(Vector2(0, 0))
	var cells: Array[Vector2] = [Vector2(0, 0), Vector2(4, 0)]
	var lid := TopologyOps.add_line(doc, cells, layer, 1.0, Color.BLACK, FaceData.StrokeJoin.MITER, LineData.LineCap.BUTT)
	assert_eq(int(doc.lines.get_line(lid).chain[0]), existing)
	assert_eq(doc.vertices.size(), 2)  # no duplicate minted at (0,0)


func test_boundary_edge_ids_returns_loop_edges() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_eq(boundary.size(), 4)
	var all_edges := doc.edges.ids()
	for eid in boundary:
		assert_has(all_edges, eid)


func test_boundary_edge_ids_empty_for_unknown_face() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.boundary_edge_ids(doc, 999), [] as Array[int])


func test_face_owning_edge_returns_the_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	for eid in boundary:
		assert_eq(TopologyOps.face_owning_edge(doc, eid), fid)


func test_face_owning_edge_minus_one_for_edge_with_no_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var eid := doc.edges.add(v1, v2, layer)
	assert_eq(TopologyOps.face_owning_edge(doc, eid), -1)


func test_layer_shapes_lists_one_row_per_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var tri_corners: Array[Vector2i] = [Vector2i(20, 20), Vector2i(24, 20), Vector2i(24, 24)]
	var tri_fid := TopologyOps.add_polygon_shape(doc, tri_corners, layer, Color.BLACK)
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, other, Color.BLUE)  # noise, different layer

	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_size(shapes, 2)
	assert_eq(shapes[0]["seed_id"], fid)
	assert_size(shapes[0]["edge_ids"], 4)
	assert_eq(shapes[1]["seed_id"], tri_fid)
	assert_size(shapes[1]["edge_ids"], 3)  # a differently-shaped face -- proves layer_shapes isn't hard-coded to one vertex count


func test_layer_shapes_empty_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Empty")
	assert_eq(TopologyOps.layer_shapes(doc, layer), [] as Array[Dictionary])


func test_layer_shapes_excludes_border_faces() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_border(doc, fid)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_size(shapes, 1)  # the border isn't its own top-level row
	assert_eq(shapes[0]["seed_id"], fid)


func test_document_counts_separates_top_level_from_sub_layers() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	doc.layers.add("Second")
	doc.layers.add_sub_layer(layer, "Group")
	var c := TopologyOps.document_counts(doc)
	assert_eq(c["layers"], 2)
	assert_eq(c["sub_layers"], 1)


func test_document_counts_excludes_borders_and_holes_from_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_border(doc, fid)
	TopologyOps.add_hole(doc, fid)
	var c := TopologyOps.document_counts(doc)
	assert_eq(c["shapes"], 1)  # neither the border nor the hole is its own top-level row


func test_layer_of_edge_and_face_return_owning_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := TopologyOps.boundary_edge_ids(doc, fid)[0]
	assert_eq(TopologyOps.layer_of(doc, SelectionModel.Kind.FACE, fid), layer)
	assert_eq(TopologyOps.layer_of(doc, SelectionModel.Kind.EDGE, eid), layer)


func test_layer_of_vertex_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var vid := doc.faces.get_face(fid).loop[0]
	assert_eq(TopologyOps.layer_of(doc, SelectionModel.Kind.VERTEX, int(vid)), -1)


func test_layer_component_returns_only_that_layers_own_geometry() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, other, Color.BLUE)  # noise, different layer

	var comp := TopologyOps.layer_component(doc, layer)
	assert_eq(comp["faces"], [fid] as Array[int])
	assert_size(comp["edges"], 4)
	assert_size(comp["vertices"], 4)


func test_layer_component_sub_layer_is_scoped_to_its_own_members_only() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var sub := doc.layers.add_sub_layer(layer, "Group")
	var sub_fid := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, sub, Color.BLUE)

	assert_eq(TopologyOps.layer_component(doc, layer)["faces"], [fid] as Array[int])
	assert_eq(TopologyOps.layer_component(doc, sub)["faces"], [sub_fid] as Array[int])


## Unlike layer_component, layer_vertices folds a layer's sub-layers in (a group's vertices belong
## to its owner for edit-focus purposes) but still stops at that layer's own tree.
func test_layer_vertices_includes_sub_layers_and_excludes_other_layers() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var sub := doc.layers.add_sub_layer(layer, "Group")
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, sub, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(80, 80), 4, other, Color.GREEN)

	var verts := TopologyOps.layer_vertices(doc, layer)
	assert_size(verts, 8)  # own square + the sub-layer's, not the other layer's
	assert_has_all(verts, TopologyOps.layer_component(doc, sub)["vertices"])
	for v in TopologyOps.layer_component(doc, other)["vertices"]:
		assert_false(verts.has(int(v)))
	assert_size(TopologyOps.layer_vertices(doc, sub), 4)  # a sub-layer has no children of its own


func test_set_shape_hidden_cascades_to_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	TopologyOps.set_shape_hidden(doc, fid, true)
	assert_true(doc.faces.get_face(fid).hidden)
	for eid in boundary:
		assert_true(doc.edges.get_edge(eid).hidden)
	TopologyOps.set_shape_hidden(doc, fid, false)
	assert_false(doc.faces.get_face(fid).hidden)
	for eid in boundary:
		assert_false(doc.edges.get_edge(eid).hidden)


func test_move_shape_to_layer_cascades_to_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_true(TopologyOps.move_shape_to_layer(doc, fid, target))
	assert_eq(doc.faces.get_face(fid).layer, target)
	for eid in boundary:
		assert_eq(doc.edges.get_edge(eid).layer, target)


func test_move_shape_to_layer_noop_when_already_on_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	assert_false(TopologyOps.move_shape_to_layer(doc, fid, base))


## move_layer_to_parent is a thin wrapper over LayerStore.set_parent (see its own tests in
## layer_store_test.gd for the full refusal list) -- just checks the delegation.
func test_move_layer_to_parent_reparents_a_top_level_layer() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	assert_true(TopologyOps.move_layer_to_parent(doc, b, a))
	assert_eq(doc.layers.get_layer(b).parent_id, a)


func test_move_layer_to_parent_refuses_a_sub_layer_destination() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(a)
	var b := doc.layers.add("B")
	assert_false(TopologyOps.move_layer_to_parent(doc, b, sub))


## A "Group" is a sub-layer (see CLAUDE.md "Groups are sub-layers") -- moving one member out of it
## is just an ordinary move_shape_to_layer call, no group bookkeeping to clear anymore.
func test_move_shape_to_layer_moves_a_member_out_of_a_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, base, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, base, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, base, [fid_a, fid_b], "")
	TopologyOps.move_shape_to_layer(doc, fid_a, target)
	assert_eq(doc.faces.get_face(fid_a).layer, target)
	# the OTHER member stays on the group's own sub-layer
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)


func test_move_shape_to_layer_carries_its_border_along() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	TopologyOps.move_shape_to_layer(doc, fid, target)
	assert_eq(doc.faces.get_face(border_id).layer, target)


func test_set_shape_name() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.set_shape_name(doc, fid, "Body")
	assert_eq(doc.faces.get_face(fid).name, "Body")


func test_reorder_shape_moves_face_within_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, layer, Color.GREEN)
	var f3 := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	assert_eq(doc.faces.ids_in_layer(layer), [f1, f2, f3])
	# drag f3 to before f1 -- becomes frontmost-to-backmost order f3, f1, f2
	TopologyOps.reorder_shape(doc, layer, f3, f1, true)
	assert_eq(doc.faces.ids_in_layer(layer), [f3, f1, f2])


func test_insert_vertex_on_edge_splits_and_updates_loop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := doc.edges.ids()[0]
	var e := doc.edges.get_edge(eid)
	var a := e.a
	var b := e.b
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(20, 20))
	assert_ne(v, -1)
	assert_eq(doc.vertices.size(), 5)
	assert_eq(doc.edges.size(), 5)        # removed 1, added 2
	assert_false(doc.edges.has(eid))      # original edge gone
	assert_ne(doc.edges.find_between(a, v), -1)
	assert_ne(doc.edges.find_between(v, b), -1)
	var loop := doc.faces.get_face(fid).loop
	assert_eq(loop.size(), 5)
	var idx := -1
	for i in loop.size():
		if int(loop[i]) == v:
			idx = i
			break
	assert_ne(idx, -1)
	var prev := int(loop[(idx - 1 + loop.size()) % loop.size()])
	var nxt := int(loop[(idx + 1) % loop.size()])
	assert_true((prev == a and nxt == b) or (prev == b and nxt == a))


## insert_vertex_on_edge's position param widened from Vector2i to Vector2 for decimal-grid mode
## (see CLAUDE.md "Decimal (0.1) sub-grid") -- a fractional, 0.1-aligned split point must land
## exactly, not get rounded back to a whole cell.
func test_insert_vertex_on_edge_accepts_fractional_position() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := doc.edges.ids()[0]
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2(20.3, 20.0))
	assert_ne(v, -1)
	assert_eq(doc.vertices.get_pos(v), Vector2(20.3, 20.0))


func test_insert_vertex_on_edge_at_endpoint_returns_existing_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid := doc.edges.ids()[0]
	var e := doc.edges.get_edge(eid)
	var a := e.a
	var b := e.b
	var vcount := doc.vertices.size()
	var ecount := doc.edges.size()
	var v_a := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(doc.vertices.get_pos(a)))
	assert_eq(v_a, a)
	assert_eq(doc.vertices.size(), vcount)
	assert_eq(doc.edges.size(), ecount)
	assert_true(doc.edges.has(eid))
	var v_b := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(doc.vertices.get_pos(b)))
	assert_eq(v_b, b)
	assert_eq(doc.vertices.size(), vcount)
	assert_eq(doc.edges.size(), ecount)
	assert_true(doc.edges.has(eid))


func test_dissolve_vertex_reverses_insert() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var v := TopologyOps.insert_vertex_on_edge(doc, doc.edges.ids()[0], Vector2i(20, 20))
	assert_eq(doc.faces.get_face(fid).loop.size(), 5)
	TopologyOps.dissolve_vertex(doc, v)
	assert_false(doc.vertices.has(v))
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)


func test_insert_vertex_on_edge_curved_splits_into_two_curved_halves() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 6)  # bow peak near grid (5, 1.5)
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(5, 2))
	assert_ne(v, -1)
	var e1 := doc.edges.get_edge(doc.edges.find_between(v1, v))
	var e2 := doc.edges.get_edge(doc.edges.find_between(v, v2))
	assert_true(e1.is_curved())
	assert_true(e2.is_curved())


func test_dissolve_vertex_between_curved_edges_falls_back_to_straight() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(5, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var e0 := doc.edges.add(v0, v1, layer)
	var e1 := doc.edges.add(v1, v2, layer)
	doc.edges.get_edge(e0).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(e0).cp1 = Vector2(0, 3)
	doc.edges.get_edge(e1).curve = EdgeData.CurveKind.CUBIC
	doc.edges.get_edge(e1).cp1 = Vector2(1, -1)
	TopologyOps.dissolve_vertex(doc, v1)
	var merged := doc.edges.get_edge(doc.edges.find_between(v0, v2))
	assert_not_null(merged)
	assert_false(merged.is_curved())


func test_dissolve_falls_back_to_cascade_when_not_two_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c := doc.vertices.add(Vector2i(5, 5))
	var p1 := doc.vertices.add(Vector2i(0, 0))
	var p2 := doc.vertices.add(Vector2i(10, 0))
	var p3 := doc.vertices.add(Vector2i(5, 10))
	doc.edges.add(c, p1, layer)
	doc.edges.add(c, p2, layer)
	doc.edges.add(c, p3, layer)
	TopologyOps.dissolve_vertex(doc, c)
	assert_false(doc.vertices.has(c))
	assert_eq(doc.edges.size(), 0)   # 3 incident edges -> cascade removed all


func test_connected_component_isolates_one_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 3, layer, Color.BLUE)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, f1)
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

	var flooded := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, raw_eid)
	assert_has(flooded["faces"] as Array, f1)  # baseline: connected_component does flood here

	var face_comp := TopologyOps.shape_component(doc, f1)
	assert_has(face_comp["faces"] as Array, f1)
	assert_false((face_comp["edges"] as Array).has(raw_eid))
	assert_eq((face_comp["edges"] as Array).size(), 4)  # add_default_shape is always a 4-edge square


func test_mapped_new_seed_finds_the_duplicate_of_a_face_seed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyOps.shape_component(doc, fid)
	var blob := ClipboardOps.copy_component(doc, comp)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	assert_eq(TopologyOps.mapped_new_seed(fid, comp, new_ids), int(new_ids["faces"][0]))


func test_mapped_new_seed_returns_negative_one_when_seed_not_in_comp() -> void:
	assert_eq(TopologyOps.mapped_new_seed(999, {}, {}), -1)


func test_delete_shape_removes_face_and_its_own_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED)
	var edge_ids: Array = TopologyOps.boundary_edge_ids(doc, f1)
	var result := TopologyOps.delete_shape(doc, f1)
	assert_false(doc.faces.has(f1))
	for eid in edge_ids:
		assert_false(doc.edges.has(int(eid)))
	assert_eq(result["faces"], [f1])
	assert_eq((result["edges"] as Array).size(), 4)  # add_default_shape is always a 4-edge square


func test_delete_shape_cascades_to_its_own_border() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var result := TopologyOps.delete_shape(doc, fid)
	assert_false(doc.faces.has(fid))
	assert_false(doc.faces.has(border_id))
	assert_true((result["faces"] as Array).has(border_id))


## Two faces sharing a full boundary edge (not just a corner vertex) -- boundary_edge_ids dedups via
## find_between, so the shared border between "in" and "Shape 2" is literally the same edge id in
## both loops. Regression test: deleting the "Shape 2" row used to also delete that shared edge
## outright, breaking "in"'s boundary (losing its stroke/curve there) even though the "in" face row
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
	assert_has(TopologyOps.boundary_edge_ids(doc, face_in) as Array, shared_eid)
	assert_has(TopologyOps.boundary_edge_ids(doc, face_shape2) as Array, shared_eid)

	var result := TopologyOps.delete_shape(doc, face_shape2)

	assert_false(doc.faces.has(face_shape2))
	assert_true(doc.faces.has(face_in))
	assert_true(doc.edges.has(shared_eid))
	assert_false((result["edges"] as Array).has(shared_eid))
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


## --- Border shapes -- see CLAUDE.md / .claude/docs/BORDER_SHAPES.md ------------------------------

func test_add_border_offsets_outward_and_paints_directly_behind_parent() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	assert_ne(border_id, -1)
	var bf := doc.faces.get_face(border_id)
	assert_eq(bf.border_of, fid)
	assert_eq(bf.name, "border")
	assert_eq(bf.loop.size(), 4)
	# the default square's corners are (4,4)-(12,4)-(12,12)-(4,12) -- offset 1 unit outward puts
	# every border corner strictly past that box on at least one axis.
	for v in bf.loop:
		var p := doc.vertices.get_pos(int(v))
		assert_true(p.x <= 3.0 or p.x >= 13.0 or p.y <= 3.0 or p.y >= 13.0)
	assert_eq(doc.faces.ids_in_layer(layer), [border_id, fid])  # border renders behind (back-to-front order)


## `resync_borders` offsets by the Border's own `border_width`, and a whole-document scale scales it --
## otherwise a shrunk shape keeps a 1-cell rim that outgrows it (Fit Canvas, maga_cc, 2026-09-24).
func test_a_whole_document_scale_scales_a_borders_width_with_the_art() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var bf := doc.faces.get_face(border_id)
	assert_eq(bf.border_width, 1.0)
	assert_true(TopologyOps.scale_whole_document(doc, 0.5, Vector2.ZERO, false))
	assert_eq(bf.border_width, 0.5)
	TopologyOps.resync_borders(doc)
	# The parent is now (2,2)-(6,6); a half-cell rim puts the Border's corners at (1.5,1.5)-(6.5,6.5).
	var xs: Array[float] = []
	for v in bf.loop:
		xs.append(doc.vertices.get_pos(int(v)).x)
	assert_eq(xs.min(), 1.5)
	assert_eq(xs.max(), 6.5)


## Regression: add_border used to step the fresh (frontmost) border back exactly ONE slot, which
## landed it in FRONT of its own parent whenever the layer held any face added after that parent --
## e.g. a Shape Component instance, the case this was first reported on. It's an exact placement now.
func test_add_border_lands_behind_its_parent_even_with_a_later_sibling() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var parent := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var sibling := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, layer, Color.BLUE)
	var border_id := TopologyOps.add_border(doc, parent)
	assert_eq(doc.faces.ids_in_layer(layer), [border_id, parent, sibling])


## A Border has no independent z-order slot of its own, so anything that later lands a face between
## it and its parent (or moves the parent) must be undone on the next resync tick.
func test_resync_borders_reasserts_the_behind_parent_slot() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var parent := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, parent)
	doc.faces.bring_to_front(border_id)
	assert_eq(doc.faces.ids_in_layer(layer), [parent, border_id])
	TopologyOps.resync_borders(doc)
	assert_eq(doc.faces.ids_in_layer(layer), [border_id, parent])


## --- Hand-edited Borders (offsets survive resync, the link keeps working) -----------------------

## A dragged Border vertex sticks instead of snapping back, and still follows the parent afterwards:
## the recorded offset rides on top of the freshly derived position every pass.
func test_border_vertex_edit_is_recorded_and_survives_a_parent_move() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	TopologyOps.resync_borders(doc)  # seeds the derived reference
	var bf := doc.faces.get_face(border_id)
	var bv := int(bf.loop[0])
	var derived := doc.vertices.get_pos(bv)
	doc.vertices.set_pos(bv, derived + Vector2(3, 0))  # the hand edit
	TopologyOps.resync_borders(doc)
	assert_eq(doc.vertices.get_pos(bv), derived + Vector2(3, 0))
	assert_eq(bf.border_offsets[bv], Vector2(3, 0))
	# now move the parent: the border still tracks it, carrying the tweak along
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	TopologyOps.resync_borders(doc)
	assert_eq(doc.vertices.get_pos(bv), derived + Vector2(13, 0))
	assert_eq(bf.border_offsets[bv], Vector2(3, 0))


## The guard that keeps whole-document transforms out of the offsets: when the parent moved this
## tick, the border's own displacement is its own re-derive, not a hand edit.
func test_border_offsets_not_recorded_when_the_parent_moved_the_same_tick() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	TopologyOps.resync_borders(doc)
	var bf := doc.faces.get_face(border_id)
	# grid-scale-style bulk move: parent AND border vertices displaced together
	for v in bf.loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	TopologyOps.resync_borders(doc)
	assert_true(bf.border_offsets.is_empty())


## A hand-bent Border edge stops following its parent edge's curve; an untouched one keeps following.
func test_border_authored_edge_keeps_its_own_curve() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var bf := doc.faces.get_face(border_id)
	var pf := doc.faces.get_face(fid)
	var authored := doc.edges.get_edge(doc.edges.find_between(int(bf.loop[0]), int(bf.loop[1])))
	authored.set_control_from_world(doc.vertices.get_pos(int(bf.loop[0])), doc.vertices.get_pos(int(bf.loop[1])), 0, Vector2(0, 0))
	assert_true(authored.border_authored)
	var mine := authored.cp1
	# bow the matching PARENT edge a different way
	var parent_edge := doc.edges.get_edge(doc.edges.find_between(int(pf.loop[0]), int(pf.loop[1])))
	parent_edge.curve = EdgeData.CurveKind.QUAD
	parent_edge.cp1 = Vector2(0, 9)
	TopologyOps.resync_borders(doc)
	assert_eq(authored.cp1, mine)  # the hand-bent one held
	var untouched := doc.edges.get_edge(doc.edges.find_between(int(bf.loop[1]), int(bf.loop[2])))
	var parent_next := doc.edges.get_edge(doc.edges.find_between(int(pf.loop[1]), int(pf.loop[2])))
	parent_next.curve = EdgeData.CurveKind.QUAD
	parent_next.cp1 = Vector2(0, 5)
	TopologyOps.resync_borders(doc)
	assert_eq(untouched.cp1, Vector2(0, 5))  # the untouched one still follows


func test_reset_border_edits_drops_offsets_and_authored_curves() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	TopologyOps.resync_borders(doc)
	var bf := doc.faces.get_face(border_id)
	var bv := int(bf.loop[0])
	var derived := doc.vertices.get_pos(bv)
	doc.vertices.set_pos(bv, derived + Vector2(3, 0))
	doc.edges.get_edge(doc.edges.find_between(int(bf.loop[0]), int(bf.loop[1]))).border_authored = true
	TopologyOps.resync_borders(doc)
	assert_true(TopologyOps.border_has_edits(doc, border_id))
	TopologyOps.reset_border_edits(doc, border_id)
	assert_false(TopologyOps.border_has_edits(doc, border_id))
	TopologyOps.resync_borders(doc)
	assert_eq(doc.vertices.get_pos(bv), derived)


## The vertex COUNT stays locked even though positions/curves are now editable -- the live link is
## an index-for-index mapping onto the parent loop.
func test_border_loop_size_is_locked_against_insert_and_dissolve() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var bf := doc.faces.get_face(border_id)
	var eid := doc.edges.find_between(int(bf.loop[0]), int(bf.loop[1]))
	assert_true(TopologyOps.is_border_edge(doc, eid))
	assert_true(TopologyOps.is_border_vertex(doc, int(bf.loop[0])))
	var mid := (doc.vertices.get_pos(int(bf.loop[0])) + doc.vertices.get_pos(int(bf.loop[1]))) * 0.5
	assert_eq(TopologyOps.insert_vertex_on_edge(doc, eid, mid), -1)
	assert_eq(bf.loop.size(), 4)
	# an ordinary shape edge is of course still insertable
	var pf := doc.faces.get_face(fid)
	var pe := doc.edges.find_between(int(pf.loop[0]), int(pf.loop[1]))
	assert_false(TopologyOps.is_border_edge(doc, pe))
	assert_ne(TopologyOps.insert_vertex_on_edge(doc, pe, Vector2(8, 4)), -1)


## A Border sits fully opaque directly behind its parent, so hiding only the parent just swapped
## one flat fill for a slightly bigger one -- the shape still looked painted. Hide cascades now.
func test_set_shape_hidden_cascades_to_the_border() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	TopologyOps.set_shape_hidden(doc, fid, true)
	assert_true(doc.faces.get_face(border_id).hidden)
	for eid in TopologyOps.boundary_edge_ids(doc, border_id):
		assert_true(doc.edges.get_edge(eid).hidden)
	TopologyOps.set_shape_hidden(doc, fid, false)
	assert_false(doc.faces.get_face(border_id).hidden)


## One-way only: a Border's own row eye hides just the Border, never its parent.
func test_hiding_a_border_does_not_hide_its_parent() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	TopologyOps.set_shape_hidden(doc, border_id, true)
	assert_true(doc.faces.get_face(border_id).hidden)
	assert_false(doc.faces.get_face(fid).hidden)


func test_add_border_refuses_when_shape_already_has_one() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_ne(TopologyOps.add_border(doc, fid), -1)
	assert_eq(TopologyOps.add_border(doc, fid), -1)
	assert_eq(doc.faces.size(), 2)  # no second border created


func test_add_border_refuses_on_a_border_face_itself() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	assert_eq(TopologyOps.add_border(doc, border_id), -1)  # a border can't itself have a border


func test_has_border_and_find_border() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_false(TopologyOps.has_border(doc, fid))
	assert_eq(TopologyOps.find_border(doc, fid), -1)
	var border_id := TopologyOps.add_border(doc, fid)
	assert_true(TopologyOps.has_border(doc, fid))
	assert_eq(TopologyOps.find_border(doc, fid), border_id)


func test_is_border_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	assert_true(TopologyOps.is_border_face(doc, border_id))
	assert_false(TopologyOps.is_border_face(doc, fid))


## resync_borders re-derives every border's positions from its parent's CURRENT geometry -- the live
## link (see CLAUDE.md "Border shapes recompute live during a parent drag") -- exercised here via a
## plain direct VertexStore write, the same choke-point-less path every real mutation uses.
func test_resync_borders_follows_parent_vertex_move() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var before: Array[Vector2] = []
	for v in doc.faces.get_face(border_id).loop:
		before.append(doc.vertices.get_pos(int(v)))
	for v in doc.faces.get_face(fid).loop:
		doc.vertices.set_pos(int(v), doc.vertices.get_pos(int(v)) + Vector2(10, 0))
	TopologyOps.resync_borders(doc)
	var after: Array[Vector2] = []
	for v in doc.faces.get_face(border_id).loop:
		after.append(doc.vertices.get_pos(int(v)))
	for i in before.size():
		assert_lt(after[i].distance_to(before[i] + Vector2(10, 0)), 0.001)


## A bowed parent edge must make its Border bow too (a straight-chord offset would cut inside the
## parent's own bulge) -- see BORDER_SHAPES.md "Creation" step 5 / `_copy_border_edge_curve`.
func test_add_border_carries_parent_curve_onto_matching_border_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var f := doc.faces.get_face(fid)
	var eid := doc.edges.find_between(int(f.loop[0]), int(f.loop[1]))
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -2.0)
	var border_id := TopologyOps.add_border(doc, fid)
	var bf := doc.faces.get_face(border_id)
	var beid := doc.edges.find_between(int(bf.loop[0]), int(bf.loop[1]))
	var be := doc.edges.get_edge(beid)
	assert_eq(be.curve, EdgeData.CurveKind.QUAD)
	assert_lt(be.cp1.distance_to(Vector2(0.0, -2.0)), 0.001)


## resync_borders re-derives curve, not just position, so re-bending a parent edge after the Border
## already exists keeps following it live.
func test_resync_borders_follows_parent_curve_change() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var f := doc.faces.get_face(fid)
	var eid := doc.edges.find_between(int(f.loop[0]), int(f.loop[1]))
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1.0, 0.0)
	e.cp2 = Vector2(-1.0, 0.0)
	TopologyOps.resync_borders(doc)
	var bf := doc.faces.get_face(border_id)
	var beid := doc.edges.find_between(int(bf.loop[0]), int(bf.loop[1]))
	var be := doc.edges.get_edge(beid)
	assert_eq(be.curve, EdgeData.CurveKind.CUBIC)
	assert_lt(be.cp1.distance_to(Vector2(1.0, 0.0)), 0.001)
	assert_lt(be.cp2.distance_to(Vector2(-1.0, 0.0)), 0.001)


func test_duplicate_layer_relinks_border_of_to_the_new_parent() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_border(doc, fid)
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_faces := doc.faces.ids_in_layer(new_id)
	assert_eq(new_faces.size(), 2)
	var new_border := -1
	var new_parent := -1
	for nfid in new_faces:
		var f := doc.faces.get_face(nfid)
		if f.border_of != -1:
			new_border = nfid
		else:
			new_parent = nfid
	assert_ne(new_border, -1)
	assert_eq(doc.faces.get_face(new_border).border_of, new_parent)  # repoints at the COPY, not the original


func test_duplicate_layer_relinks_hole_of_to_the_new_parent() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 1, layer, Color(1, 1, 1, 0))
	doc.faces.get_face(hole_fid).hole_of = fid
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_faces := doc.faces.ids_in_layer(new_id)
	assert_eq(new_faces.size(), 2)
	var new_hole := -1
	var new_parent := -1
	for nfid in new_faces:
		var f := doc.faces.get_face(nfid)
		if f.hole_of != -1:
			new_hole = nfid
		else:
			new_parent = nfid
	assert_ne(new_hole, -1)
	assert_eq(doc.faces.get_face(new_hole).hole_of, new_parent)  # repoints at the COPY, not the original


## --- Holes -- see CLAUDE.md / .claude/docs/HOLES.md ------------------------------------------------

func test_add_hole_seeds_a_scaled_loop_transparent_and_linked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	assert_ne(hole_id, -1)
	var hf := doc.faces.get_face(hole_id)
	assert_eq(hf.hole_of, fid)
	assert_eq(hf.name, "")  # blank -- displays the "hole" fallback; a real name is only written on a 2nd+ collision, see NAME_UNIQUENESS.md
	assert_eq(hf.loop.size(), 4)
	assert_eq(hf.fill.a, 0.0)
	assert_lt(absf(hf.fill.r - 1.0), 0.001)  # parent RGB preserved (Color.RED)
	# the default square's corners are (4,4)-(12,4)-(12,12)-(4,12), centroid (8,8) -- HOLE_SEED_SCALE
	# (0.5) puts every hole corner strictly inside that box.
	for v in hf.loop:
		var p := doc.vertices.get_pos(int(v))
		assert_true(p.x > 4.0 and p.x < 12.0 and p.y > 4.0 and p.y < 12.0)
	# on top of the parent (opposite of a Border, which paints behind) -- faces.add's own append order
	assert_eq(doc.faces.ids_in_layer(layer), [fid, hole_id])


func test_add_hole_refuses_on_a_border_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	assert_eq(TopologyOps.add_hole(doc, border_id), -1)


func test_add_hole_refuses_on_a_hole_face_itself() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	assert_eq(TopologyOps.add_hole(doc, hole_id), -1)


## Unlike Border's one-per-shape cap, a shape can carry several holes at once.
func test_add_hole_allows_more_than_one_per_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var h1 := TopologyOps.add_hole(doc, fid)
	var h2 := TopologyOps.add_hole(doc, fid)
	assert_ne(h1, -1)
	assert_ne(h2, -1)
	assert_ne(h1, h2)
	assert_eq(TopologyOps.find_holes(doc, fid), [h1, h2])


func test_add_hole_carries_parent_curve_onto_matching_hole_edge_scaled() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var f := doc.faces.get_face(fid)
	var eid := doc.edges.find_between(int(f.loop[0]), int(f.loop[1]))
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2.0, 0.0)
	e.cp2 = Vector2(-2.0, 0.0)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var hf := doc.faces.get_face(hole_id)
	var heid := doc.edges.find_between(int(hf.loop[0]), int(hf.loop[1]))
	var he := doc.edges.get_edge(heid)
	assert_eq(he.curve, EdgeData.CurveKind.CUBIC)
	assert_lt(he.cp1.distance_to(Vector2(2.0, 0.0) * TopologyOps.HOLE_SEED_SCALE), 0.001)
	assert_lt(he.cp2.distance_to(Vector2(-2.0, 0.0) * TopologyOps.HOLE_SEED_SCALE), 0.001)


func test_find_holes_and_is_hole_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_eq(TopologyOps.find_holes(doc, fid), [])
	assert_false(TopologyOps.is_hole_face(doc, fid))
	var hole_id := TopologyOps.add_hole(doc, fid)
	assert_eq(TopologyOps.find_holes(doc, fid), [hole_id])
	assert_true(TopologyOps.is_hole_face(doc, hole_id))
	assert_false(TopologyOps.is_hole_face(doc, fid))


## `cutting_holes_by_parent` only counts a hole while its OWN fill stays fully transparent -- the
## same predicate CanvasView's bridged draw and StrokeBoundarySampler's export both key off.
func test_cutting_holes_by_parent_ignores_a_recolored_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	assert_eq(cutting[fid], [hole_id])
	doc.faces.set_fill(hole_id, Color(0, 1, 0, 0.6))  # recolored -- no longer a cutout
	cutting = TopologyOps.cutting_holes_by_parent(doc)
	assert_false(cutting.has(fid))


func test_hole_to_shape_unlinks_opaques_and_becomes_a_sibling_row() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var verts_before := doc.vertices.ids().size()
	var edges_before := doc.edges.ids().size()
	assert_true(TopologyOps.hole_to_shape(doc, hole_id))
	var hf := doc.faces.get_face(hole_id)
	assert_eq(hf.hole_of, -1)
	assert_eq(hf.fill.a, 1.0)
	assert_lt(absf(hf.fill.r - 1.0), 0.001)  # parent RGB kept
	assert_false(TopologyOps.cutting_holes_by_parent(doc).has(fid))
	assert_eq(TopologyOps.find_holes(doc, fid), [])
	assert_eq(hf.layer, layer)
	var seeds: Array[int] = []
	for s in TopologyOps.layer_shapes(doc, layer):
		seeds.append(int(s["seed_id"]))
	assert_eq(seeds, [fid, hole_id])
	assert_eq(doc.vertices.ids().size(), verts_before)
	assert_eq(doc.edges.ids().size(), edges_before)


func test_hole_to_shape_keeps_a_recolored_fill() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	doc.faces.set_fill(hole_id, Color(0, 1, 0, 0.6))
	assert_true(TopologyOps.hole_to_shape(doc, hole_id))
	assert_eq(doc.faces.get_face(hole_id).fill, Color(0, 1, 0, 0.6))


func test_hole_to_shape_clears_an_auto_hole_name_but_keeps_and_dedupes_a_custom_one() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var h1 := TopologyOps.add_hole(doc, fid)
	var h2 := TopologyOps.add_hole(doc, fid)  # stamped "hole_2" by dedupe_hole_sibling_name
	assert_eq(doc.faces.get_face(h2).name, "hole_2")
	TopologyOps.hole_to_shape(doc, h2)
	assert_eq(doc.faces.get_face(h2).name, "")
	TopologyOps.set_shape_name(doc, fid, "Wall")
	TopologyOps.set_shape_name(doc, h1, "Wall")  # legal while it is still a hole (its own sibling scope)
	TopologyOps.hole_to_shape(doc, h1)
	assert_eq(doc.faces.get_face(h1).name, "Wall_2")


func test_hole_to_shape_refuses_a_non_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_false(TopologyOps.hole_to_shape(doc, fid))
	assert_false(TopologyOps.hole_to_shape(doc, 9999))
	assert_eq(doc.faces.get_face(fid).fill, Color.RED)


func test_layer_shapes_excludes_hole_faces() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_hole(doc, fid)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_eq(shapes.size(), 1)
	assert_eq(int(shapes[0]["seed_id"]), fid)


func test_delete_shape_cascades_to_its_own_holes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var result := TopologyOps.delete_shape(doc, fid)
	assert_has(result["faces"] as Array, hole_id)
	assert_false(doc.faces.has(hole_id))


## Regression: delete_shape removed a Hole's/Border's FACE but only collected the primary's own
## boundary edges, so their freshly-minted edges and vertices stayed behind as orphans.
func test_delete_shape_leaves_no_orphans_from_its_holes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_hole(doc, fid)
	TopologyOps.add_hole(doc, fid)
	var result := TopologyOps.delete_shape(doc, fid)
	assert_eq(doc.vertices.ids().size(), 0)
	assert_eq(doc.edges.ids().size(), 0)
	assert_eq(doc.faces.ids().size(), 0)
	assert_eq((result["edges"] as Array).size(), 12)  # 4 own + 4 per hole, no id reported twice


func test_delete_shape_leaves_no_orphans_from_its_border() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_border(doc, fid)
	TopologyOps.delete_shape(doc, fid)
	assert_eq(doc.vertices.ids().size(), 0)
	assert_eq(doc.edges.ids().size(), 0)


func test_delete_shape_with_hole_keeps_neighbour_geometry() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var keep := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, layer, Color.BLUE)
	var kept_verts := doc.vertices.ids().size()
	var kept_edges := doc.edges.ids().size()
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_hole(doc, fid)
	TopologyOps.delete_shape(doc, fid)
	assert_true(doc.faces.has(keep))
	assert_eq(doc.vertices.ids().size(), kept_verts)
	assert_eq(doc.edges.ids().size(), kept_edges)


func test_set_shape_hidden_cascades_to_holes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	TopologyOps.set_shape_hidden(doc, fid, true)
	assert_true(doc.faces.get_face(hole_id).hidden)


func test_move_shape_to_layer_carries_its_holes_along() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var other_layer := doc.layers.add("Other")
	TopologyOps.move_shape_to_layer(doc, fid, other_layer)
	assert_eq(doc.faces.get_face(hole_id).layer, other_layer)


func _square_edges_only(doc: AssetDocument, layer: int, o: Vector2i, s: int) -> PackedInt32Array:
	# Four edges forming a square loop (no face), corners CW from top-left. Returns the corner vids.
	var v0 := doc.vertices.add(o)
	var v1 := doc.vertices.add(o + Vector2i(s, 0))
	var v2 := doc.vertices.add(o + Vector2i(s, s))
	var v3 := doc.vertices.add(o + Vector2i(0, s))
	doc.edges.add(v0, v1, layer)
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	doc.edges.add(v3, v0, layer)
	return PackedInt32Array([v0, v1, v2, v3])


func test_enclosing_loop_finds_square() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var corners := _square_edges_only(doc, layer, Vector2i(0, 0), 4)
	var loop := TopologyOps.enclosing_loop(doc, Vector2(2, 2))
	var sorted_loop := loop.duplicate()
	sorted_loop.sort()
	var sorted_corners := corners.duplicate()
	sorted_corners.sort()
	assert_eq(sorted_loop, sorted_corners)


func test_enclosing_loop_empty_when_outside() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	assert_empty(TopologyOps.enclosing_loop(doc, Vector2(10, 10)))


func test_enclosing_loop_picks_minimal_of_two_adjacent() -> void:
	# Two unit squares sharing the x=4 edge; a click in the left one yields the left 4-cycle only.
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(8, 0))
	var d := doc.vertices.add(Vector2i(8, 4))
	var e := doc.vertices.add(Vector2i(4, 4))
	var f := doc.vertices.add(Vector2i(0, 4))
	doc.edges.add(a, b, layer)
	doc.edges.add(b, c, layer)
	doc.edges.add(c, d, layer)
	doc.edges.add(d, e, layer)
	doc.edges.add(e, f, layer)
	doc.edges.add(f, a, layer)
	doc.edges.add(b, e, layer)  # shared middle edge
	var loop := TopologyOps.enclosing_loop(doc, Vector2(2, 2))
	assert_size(loop, 4)
	var s := loop.duplicate()
	s.sort()
	assert_eq(s, PackedInt32Array([a, b, e, f]))


func test_enclosing_loop_ignores_hidden_layer() -> void:
	# A square on a hidden layer must not be found, even if it geometrically encloses p -- matches
	# Picker.nearest_edge's own layer-visibility scoping (regression: bucket-fill used to scan every
	# edge in the document unscoped, so a click over a hidden layer's leftover shape would silently
	# fill it and add the new face onto ctx.active_layer instead).
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	doc.layers.set_visible(layer, false)
	assert_empty(TopologyOps.enclosing_loop(doc, Vector2(2, 2)))


func test_enclosing_loop_ignores_locked_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	doc.layers.set_locked(layer, true)
	assert_empty(TopologyOps.enclosing_loop(doc, Vector2(2, 2)))


func test_fill_enclosed_loop_creates_face_and_dedups() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	_square_edges_only(doc, layer, Vector2i(0, 0), 4)
	var fid := TopologyOps.fill_enclosed_loop(doc, Vector2(2, 2), layer, Color.GREEN)
	assert_ne(fid, -1)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.faces.get_face(fid).fill, Color.GREEN)
	# Filling the same loop again is a no-op (a face already covers it).
	assert_eq(TopologyOps.fill_enclosed_loop(doc, Vector2(2, 2), layer, Color.RED), -1)
	assert_eq(doc.faces.size(), 1)


func test_fill_enclosed_loop_rejects_open_region() -> void:
	# Three edges (an open "C") don't enclose the point -> no fill.
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(4, 0))
	var v2 := doc.vertices.add(Vector2i(4, 4))
	var v3 := doc.vertices.add(Vector2i(0, 4))
	doc.edges.add(v0, v1, layer)
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	# missing v3-v0 edge -> not closed
	assert_eq(TopologyOps.fill_enclosed_loop(doc, Vector2(2, 2), layer, Color.GREEN), -1)
	assert_eq(doc.faces.size(), 0)


func test_delete_layer_removes_its_entities() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	doc.edges.add(v1, v2, extra)
	doc.edges.add(v1, v2, base)
	TopologyOps.delete_layer(doc, extra)
	assert_false(doc.layers.has(extra))
	assert_eq(doc.edges.ids_in_layer(extra).size(), 0)
	assert_eq(doc.edges.ids_in_layer(base).size(), 1)


## Deleting a top-level layer cascades into its own sub-layers (and THEIR entities) too -- one level
## only, see LayerData.parent_id.
func test_delete_layer_cascades_into_sub_layers() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var parent := doc.layers.add()
	var sub := doc.layers.add_sub_layer(parent)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	doc.edges.add(v1, v2, sub)
	doc.edges.add(v1, v2, base)
	TopologyOps.delete_layer(doc, parent)
	assert_false(doc.layers.has(parent))
	assert_false(doc.layers.has(sub))
	assert_eq(doc.edges.ids_in_layer(sub).size(), 0)
	assert_eq(doc.edges.ids_in_layer(base).size(), 1)


## Deleting a sub-layer directly removes only itself -- its parent and any siblings are untouched.
func test_delete_layer_on_a_sub_layer_only_removes_itself() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.add()
	var sub := doc.layers.add_sub_layer(parent)
	TopologyOps.delete_layer(doc, sub)
	assert_true(doc.layers.has(parent))
	assert_false(doc.layers.has(sub))


## Regression: delete_layer must prune vertices left with no remaining edge/face after the whole
## layer's own edges/faces are gone -- unlike delete_edge/delete_face, the removed entities here
## don't go through those per-item ops (which already prune their own endpoints), so delete_layer
## has to do it itself. A vertex shared with a face/edge on ANOTHER still-existing layer must
## survive untouched.
func test_delete_layer_prunes_orphaned_vertices() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add()
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(1, 0))
	var v2 := doc.vertices.add(Vector2i(1, 1))
	doc.edges.add(v0, v1, extra)
	doc.edges.add(v1, v2, extra)
	# v1 also belongs to a shape kept on `base` -- must survive the delete.
	var shared := doc.vertices.add(Vector2i(5, 0))
	doc.edges.add(v0, shared, base)
	TopologyOps.delete_layer(doc, extra)
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))
	assert_true(doc.vertices.has(v0))
	assert_true(doc.vertices.has(shared))


func test_centroid_and_radius_of_square() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var cr := TopologyOps.centroid_and_radius(doc, doc.vertices.ids())
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	assert_lt(center.distance_to(Vector2(8, 8)), 0.001)
	assert_lt(absf(radius - Vector2(4, 4).length()), 0.001)


func test_centroid_and_radius_empty_input() -> void:
	var doc := AssetDocument.new()
	var cr := TopologyOps.centroid_and_radius(doc, [])
	assert_eq(cr["center"], Vector2.ZERO)
	assert_eq(cr["radius"], 0.0)


func test_commit_duplicate_scaled_uniform_scales_positions_and_carries_curve_and_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid: int = TopologyOps.boundary_edge_ids(doc, fid)[0]
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -1.0)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var factor := (radius - 1.0) / radius
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, center, radius, 1.0, TopologyOps.ScaleMode.UNIFORM)
	assert_eq(doc.vertices.size(), 8)
	assert_eq(doc.edges.size(), 8)
	assert_eq(doc.faces.size(), 2)
	var new_verts: Array = new_ids["vertices"]
	assert_size(new_verts, 4)
	for v in new_verts:
		var pos := Vector2(doc.vertices.get_pos(int(v)))
		assert_lt(absf(pos.distance_to(center) - radius * factor), 0.8)  # rounded to the integer grid
	var new_edges: Array = new_ids["edges"]
	var found_curved := false
	for eidx in new_edges:
		var ne := doc.edges.get_edge(int(eidx))
		if ne.curve == EdgeData.CurveKind.QUAD:
			found_curved = true
			assert_lt(ne.cp1.distance_to(Vector2(0.0, -1.0) * factor), 0.001)
	assert_true(found_curved)
	var new_faces: Array = new_ids["faces"]
	var new_face := doc.faces.get_face(int(new_faces[0]))
	assert_not_null(new_face.gradient)


func test_commit_duplicate_scaled_scales_stroke_width_by_the_same_factor() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_stroke(fid, 2.0, Color.BLUE, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var factor := (radius - 1.0) / radius
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, center, radius, 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	var new_face := doc.faces.get_face(int(new_faces[0]))
	assert_eq(new_face.stroke_color, Color.BLUE)
	assert_lt(absf(new_face.stroke_width - 2.0 * factor), 0.001)


## A custom-named source face carries its name onto the duplicate, bumped with an incremental
## suffix -- an unnamed source ("") leaves the duplicate unnamed too (its "Shape N" label is a
## transient per-layer row index, nothing stable to copy).
func test_commit_duplicate_scaled_names_copy_named_faces_with_incremental_suffix() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.get_face(fid).name = "Chair"
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_face(int(new_faces[0])).name, "Chair_2")


## Duplicating an already-suffixed copy bumps the existing counter instead of stacking a second one.
func test_commit_duplicate_scaled_names_bump_existing_counter_not_stack_suffixes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.get_face(fid).name = "Chair_2"
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_face(int(new_faces[0])).name, "Chair_3")


## An unnamed source stays unnamed on the duplicate.
func test_commit_duplicate_scaled_leaves_unnamed_face_unnamed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_face(int(new_faces[0])).name, "")


## Plain carry, no opposite -- shapes have no auto-swap (unlike LayerData.side).
func test_commit_duplicate_scaled_carries_side_tag_verbatim() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(fid, "left")
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_side(int(new_faces[0])), "left")


## Same plain carry-over, for the vertical and radial axes.
func test_commit_duplicate_scaled_carries_side_v_and_side_r_verbatim() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side_v(fid, "top")
	doc.faces.set_side_r(fid, "inner")
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_side_v(int(new_faces[0])), "top")
	assert_eq(doc.faces.get_side_r(int(new_faces[0])), "inner")


func test_commit_duplicate_scaled_negative_shrink_grows_bigger_than_original() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var factor := (radius - -2.0) / radius  # negative shrink -> factor > 1, grows the duplicate
	assert_gt(factor, 1.0)
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, center, radius, -2.0, TopologyOps.ScaleMode.UNIFORM)
	var new_verts: Array = new_ids["vertices"]
	for v in new_verts:
		var pos := Vector2(doc.vertices.get_pos(int(v)))
		assert_gt(pos.distance_to(center), radius)  # every new vertex is farther out than the original


func test_commit_duplicate_scaled_shares_vertices_across_multiple_faces() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(4, 0))
	var v2 := doc.vertices.add(Vector2i(4, 4))
	var v3 := doc.vertices.add(Vector2i(0, 4))
	var v4 := doc.vertices.add(Vector2i(8, 0))
	var v5 := doc.vertices.add(Vector2i(8, 4))
	doc.edges.add(v0, v1, layer)
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	doc.edges.add(v3, v0, layer)
	var fA := doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color.RED)
	doc.edges.add(v1, v4, layer)
	doc.edges.add(v4, v5, layer)
	doc.edges.add(v5, v2, layer)
	var fB := doc.faces.add(PackedInt32Array([v1, v4, v5, v2]), layer, Color.BLUE)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fA)
	var comp_faces: Array = comp["faces"]
	assert_size(comp["vertices"], 6)
	assert_size(comp["edges"], 7)
	assert_has_all(comp_faces, [fA, fB])
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	assert_size(new_ids["vertices"], 6)  # not 8 or more -- shared vertices cloned exactly once
	assert_eq(doc.vertices.size(), 12)
	assert_eq(doc.edges.size(), 14)
	assert_eq(doc.faces.size(), 4)


func test_preview_scaled_geometry_inset_shrinks_square_by_distance() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var geo := TopologyOps.preview_scaled_geometry(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.INSET)
	var faces: Array = geo["faces"]
	assert_size(faces, 1)
	var pts: PackedVector2Array = faces[0]
	assert_eq(pts.size(), 4)
	var expect: Array[Vector2] = [Vector2(5, 5), Vector2(11, 5), Vector2(11, 11), Vector2(5, 11)]
	for i in 4:
		assert_lt(pts[i].distance_to(expect[i]), 0.01)


## The face polygon preview_scaled_geometry returns must already bow along a curved boundary side —
## not just the final commit — so the live ghost matches what gets written on confirm.
func test_preview_scaled_geometry_bows_curved_face_boundary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid: int = TopologyOps.boundary_edge_ids(doc, fid)[0]
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -1.0)
	doc.curved_faces = true
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var geo := TopologyOps.preview_scaled_geometry(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var faces: Array = geo["faces"]
	assert_size(faces, 1)
	var pts: PackedVector2Array = faces[0]
	# A flat 4-corner loop would stay 4 points; the curved side must sample extra in-between points.
	assert_gt(pts.size(), 4)


## Snap (rounds every new vertex to the grid) and Free (no rounding at all -- exact fractional
## position) diverge whenever the scaled position itself isn't already an integer -- every number
## below is an exact binary fraction (halves/quarters), so there's no floating-point ambiguity in
## either the setup or the expected results.
func test_commit_duplicate_scaled_free_places_exact_fractional_positions() -> void:
	var doc := AssetDocument.new()
	var ids: Array[int] = []
	for x in [-3, 0, 2, 6]:
		ids.append(doc.vertices.add(Vector2i(x, 0)))
	var target := {"vertices": ids, "edges": [], "faces": []}
	var cr := TopologyOps.centroid_and_radius(doc, ids)
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	assert_eq(center, Vector2(1.25, 0.0))
	assert_eq(radius, 4.75)
	var shrink := -4.75  # factor = (radius - shrink) / radius = 2.0 exactly

	var snap_ids: Array = TopologyOps.commit_duplicate_scaled(doc, target, center, radius, shrink, TopologyOps.ScaleMode.UNIFORM, false)["vertices"]
	var snap_x: Array = []
	for nid in snap_ids:
		snap_x.append(doc.vertices.get_pos(int(nid)).x)
	assert_eq(snap_x, [-7.0, -1.0, 3.0, 11.0])

	var free_ids: Array = TopologyOps.commit_duplicate_scaled(doc, target, center, radius, shrink, TopologyOps.ScaleMode.UNIFORM, true)["vertices"]
	var free_x: Array = []
	for nid in free_ids:
		free_x.append(doc.vertices.get_pos(int(nid)).x)
	assert_eq(free_x, [-7.25, -1.25, 2.75, 10.75])


## The actual motivation for rounding preview points at all: what's shown while scrolling must be
## exactly what commit will produce, for both the Snap and Free variants.
func test_preview_scaled_geometry_matches_commit_snap_mode() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var geo := TopologyOps.preview_scaled_geometry(doc, comp, center, radius, 1.3, TopologyOps.ScaleMode.UNIFORM, false)
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, center, radius, 1.3, TopologyOps.ScaleMode.UNIFORM, false)
	var new_face := doc.faces.get_face(int((new_ids["faces"] as Array)[0]))
	var preview_pts: PackedVector2Array = (geo["faces"] as Array)[0]
	assert_eq(preview_pts.size(), new_face.loop.size())
	for i in preview_pts.size():
		var committed := Vector2(doc.vertices.get_pos(new_face.loop[i]))
		assert_eq(preview_pts[i], committed)


func test_preview_scaled_geometry_matches_commit_free_mode() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var geo := TopologyOps.preview_scaled_geometry(doc, comp, center, radius, 1.3, TopologyOps.ScaleMode.UNIFORM, true)
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, center, radius, 1.3, TopologyOps.ScaleMode.UNIFORM, true)
	var new_face := doc.faces.get_face(int((new_ids["faces"] as Array)[0]))
	var preview_pts: PackedVector2Array = (geo["faces"] as Array)[0]
	assert_eq(preview_pts.size(), new_face.loop.size())
	for i in preview_pts.size():
		var committed := Vector2(doc.vertices.get_pos(new_face.loop[i]))
		assert_eq(preview_pts[i], committed)


func test_duplicate_layer_places_new_layer_directly_above_source() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var new_id := TopologyOps.duplicate_layer(doc, base)
	assert_ne(new_id, -1)
	assert_eq(doc.layers.order(), [base, new_id, top])
	assert_eq(doc.layers.get_layer(new_id).name, doc.layers.get_layer(base).name + " copy")


## Duplicating a sub-layer keeps the copy a sub-layer of the SAME parent -- never promoted to
## top-level. Does not duplicate a top-level layer's own sub-layers, only its direct shapes.
func test_duplicate_layer_on_a_sub_layer_preserves_parent() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.add()
	var sub := doc.layers.add_sub_layer(parent, "Sub")
	var new_id := TopologyOps.duplicate_layer(doc, sub)
	assert_ne(new_id, -1)
	assert_eq(doc.layers.get_layer(new_id).parent_id, parent)
	assert_true(doc.layers.is_sub_layer(new_id))


func test_duplicate_layer_clones_vertices_independently() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var orig_loop := doc.faces.get_face(fid).loop
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	assert_eq(new_loop.size(), orig_loop.size())
	for i in orig_loop.size():
		assert_ne(int(orig_loop[i]), int(new_loop[i]))  # cloned vertices, not shared
	TopologyOps.move_vertex(doc, int(new_loop[0]), Vector2i(31, 31))
	assert_ne(doc.vertices.get_pos(int(new_loop[0])), doc.vertices.get_pos(int(orig_loop[0])))


func test_opposite_directional_name_swaps_left_and_right_words() -> void:
	assert_eq(TopologyOps.opposite_directional_name("left"), "right")
	assert_eq(TopologyOps.opposite_directional_name("Left"), "Right")
	assert_eq(TopologyOps.opposite_directional_name("LEFT"), "RIGHT")
	assert_eq(TopologyOps.opposite_directional_name("right arm"), "left arm")
	assert_eq(TopologyOps.opposite_directional_name("Arm Right"), "Arm Left")


func test_opposite_directional_name_swaps_isolated_l_and_r_letters() -> void:
	assert_eq(TopologyOps.opposite_directional_name("eye L"), "eye R")
	assert_eq(TopologyOps.opposite_directional_name("eye R"), "eye L")
	assert_eq(TopologyOps.opposite_directional_name("eye l"), "eye r")
	assert_eq(TopologyOps.opposite_directional_name("eye_L"), "eye_R")
	assert_eq(TopologyOps.opposite_directional_name("L_eye"), "R_eye")
	assert_eq(TopologyOps.opposite_directional_name("R"), "L")


func test_opposite_directional_name_ignores_run_together_letters() -> void:
	assert_eq(TopologyOps.opposite_directional_name("leftover"), "")
	assert_eq(TopologyOps.opposite_directional_name("Real"), "")
	assert_eq(TopologyOps.opposite_directional_name("Really"), "")
	assert_eq(TopologyOps.opposite_directional_name("eyeL"), "")
	assert_eq(TopologyOps.opposite_directional_name("torso"), "")


func test_opposite_side_h_swaps_left_and_right_and_passes_through_empty_and_center() -> void:
	assert_eq(TopologyOps.opposite_side_h("left"), "right")
	assert_eq(TopologyOps.opposite_side_h("right"), "left")
	assert_eq(TopologyOps.opposite_side_h(""), "")
	assert_eq(TopologyOps.opposite_side_h("center"), "center")


func test_opposite_side_v_swaps_top_and_bottom_and_passes_through_empty_and_center() -> void:
	assert_eq(TopologyOps.opposite_side_v("top"), "bottom")
	assert_eq(TopologyOps.opposite_side_v("bottom"), "top")
	assert_eq(TopologyOps.opposite_side_v(""), "")
	assert_eq(TopologyOps.opposite_side_v("center"), "center")


func test_opposite_side_r_swaps_inner_and_outer_and_passes_through_empty() -> void:
	assert_eq(TopologyOps.opposite_side_r("inner"), "outer")
	assert_eq(TopologyOps.opposite_side_r("outer"), "inner")
	assert_eq(TopologyOps.opposite_side_r(""), "")


## --- shape_uses_parent_name / parent_name_conflict / layer_force_children_names_conflicts ------

func test_shape_uses_parent_name_false_when_untagged_even_with_flag_on() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_use_parent_name(fid, true)
	assert_false(TopologyOps.shape_uses_parent_name(doc, doc.faces.get_face(fid)))


func test_shape_uses_parent_name_true_when_tagged_and_own_flag_set() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(fid, "left")
	doc.faces.set_use_parent_name(fid, true)
	assert_true(TopologyOps.shape_uses_parent_name(doc, doc.faces.get_face(fid)))


func test_shape_uses_parent_name_true_when_tagged_and_layer_force_only() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(fid, "left")
	doc.layers.set_force_children_names(layer, true)
	assert_true(TopologyOps.shape_uses_parent_name(doc, doc.faces.get_face(fid)))


func test_shape_uses_parent_name_false_for_border_face_even_if_tagged_and_flagged() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	doc.faces.set_side(border_id, "left")
	doc.faces.set_use_parent_name(border_id, true)
	assert_false(TopologyOps.shape_uses_parent_name(doc, doc.faces.get_face(border_id)))


func test_parent_name_conflict_finds_matching_sibling_using_the_pattern() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_use_parent_name(a, true)
	assert_eq(TopologyOps.parent_name_conflict(doc, layer, b, "left", "", ""), a)


func test_parent_name_conflict_ignores_non_matching_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_use_parent_name(a, true)
	assert_eq(TopologyOps.parent_name_conflict(doc, layer, b, "right", "", ""), -1)


func test_parent_name_conflict_untagged_candidate_never_conflicts() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_use_parent_name(a, true)
	assert_eq(TopologyOps.parent_name_conflict(doc, layer, b, "", "", ""), -1)


func test_parent_name_conflict_ignores_sibling_not_using_the_pattern() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")  # tagged but use_parent_name never set, and layer isn't forcing
	assert_eq(TopologyOps.parent_name_conflict(doc, layer, b, "left", "", ""), -1)


func test_layer_force_children_names_conflicts_false_for_untagged_children() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_false(TopologyOps.layer_force_children_names_conflicts(doc, layer))


func test_layer_force_children_names_conflicts_true_for_identical_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_side(b, "left")
	assert_true(TopologyOps.layer_force_children_names_conflicts(doc, layer))


func test_layer_force_children_names_conflicts_false_for_different_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_side(b, "right")
	assert_false(TopologyOps.layer_force_children_names_conflicts(doc, layer))


func test_duplicate_layer_clones_curve_fields() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, 2)
	e.cp2 = Vector2(3, 4)
	e.extra_cp1 = [Vector2(5, 6)]
	e.extra_cp2 = [Vector2(7, 8)]
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_eid := doc.edges.ids_in_layer(new_id)[0]
	var ne := doc.edges.get_edge(new_eid)
	assert_eq(ne.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(ne.cp1, Vector2(1, 2))
	assert_eq(ne.cp2, Vector2(3, 4))
	assert_eq(ne.extra_cp1, [Vector2(5, 6)])
	assert_eq(ne.extra_cp2, [Vector2(7, 8)])


## Regression: duplicate_layer used to drop each cloned edge/face's own custom Layers-panel
## shape-row name (falling back to the auto "Shape N" label on the copy).
func test_duplicate_layer_copies_shape_names() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	doc.edges.get_edge(eid).name = "Custom Edge"
	var fid := doc.faces.add(PackedInt32Array([
		doc.vertices.add(Vector2i(0, 4)),
		doc.vertices.add(Vector2i(4, 4)),
		doc.vertices.add(Vector2i(2, 8)),
	]), layer, Color.RED)
	doc.faces.get_face(fid).name = "Custom Shape"
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_eid := doc.edges.ids_in_layer(new_id)[0]
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	assert_eq(doc.edges.get_edge(new_eid).name, "Custom Edge")
	assert_eq(doc.faces.get_face(new_fid).name, "Custom Shape")


## Regression: a layer named with a lone directional cue gets the opposite term (not "<name> copy")
## and its whole duplicated geometry flipped horizontally in place. See CLAUDE.md "Directional
## duplicate naming". Uses the same known-good hexagon + expected-flip numbers as
## test_flip_shape_horizontal_reflects_positions_in_place.
func test_duplicate_layer_directional_name_flips_geometry_and_renames() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("eye L")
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
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	g.p0 = Vector2(2, 5)
	g.p1 = Vector2(8, 5)
	doc.faces.set_gradient(fid, g)

	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "eye R")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	assert_eq(new_loop.size(), loop.size())
	# same axis2 = 10 as the vertex/gradient assertions below -- the gradient axis must land exactly
	# where the mirrored shape now sits, not where the original's axis was
	var new_gradient := doc.faces.get_face(new_fid).gradient
	assert_not_null(new_gradient)
	assert_eq(new_gradient.p0, Vector2(8, 5))
	assert_eq(new_gradient.p1, Vector2(2, 5))
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox x range is 0..10 -> axis2 = 10, so each original (x, y) mirrors to (10 - x, y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(10 - op.x, op.y)))


func test_duplicate_layer_explicit_side_tag_flips_geometry_keeps_name() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("eye")
	doc.layers.set_side(layer, "left")
	var v_left := doc.vertices.add(Vector2i(0, 0))
	var v_right := doc.vertices.add(Vector2i(10, 0))
	var v_bottom := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_left, v_right, v_bottom])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "eye")  # name untouched -- icon carries the distinction
	assert_eq(doc.layers.get_side(new_id), "right")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox x range 0..10 -> axis2 = 10, so each original (x, y) mirrors to (10 - x, y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(10 - op.x, op.y)))


## An explicit tag takes priority over old name text -- the copy's tag/geometry swap fires even
## though the name itself has no directional word to match.
func test_duplicate_layer_explicit_side_tag_ignores_untagged_side_in_name() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Wing")
	doc.layers.set_side(layer, "right")
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "Wing")
	assert_eq(doc.layers.get_side(new_id), "left")


func test_duplicate_layer_untagged_falls_back_to_plain_copy_suffix() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Wing")
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "Wing copy")
	assert_eq(doc.layers.get_side(new_id), "")


## Top/Bottom mirrors Left/Right's behavior exactly, on the vertical axis: opposite tag + a
## vertical (not horizontal) flip.
func test_duplicate_layer_side_v_tag_flips_geometry_vertically() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("roof")
	doc.layers.set_side_v(layer, "top")
	var v_a := doc.vertices.add(Vector2i(0, 0))
	var v_b := doc.vertices.add(Vector2i(10, 0))
	var v_c := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_a, v_b, v_c])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_layer(new_id).name, "roof")
	assert_eq(doc.layers.get_side_v(new_id), "bottom")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox y range 0..10 -> axis2 = 10, so each original (x, y) mirrors to (x, 10 - y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(op.x, 10 - op.y)))


## Inner/Outer swaps the tag on duplicate but never flips -- no mirror axis makes sense for it.
func test_duplicate_layer_side_r_tag_swaps_without_flipping() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("wall")
	doc.layers.set_side_r(layer, "inner")
	var v_a := doc.vertices.add(Vector2i(0, 0))
	var v_b := doc.vertices.add(Vector2i(10, 0))
	var v_c := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_a, v_b, v_c])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_side_r(new_id), "outer")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# not flipped -- original positions carry straight over, just at new vertex ids
	for v in loop:
		assert_true(new_positions.has(doc.vertices.get_pos(int(v))))


## Center maps to itself on both axes it applies to, and never flips.
func test_duplicate_layer_center_tag_maps_to_itself_without_flipping() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("belt")
	doc.layers.set_side(layer, "center")
	doc.layers.set_side_v(layer, "center")
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_side(new_id), "center")
	assert_eq(doc.layers.get_side_v(new_id), "center")


## A layer tagged on both the horizontal AND vertical axis at once (e.g. "top-left") flips on
## BOTH axes independently, producing a diagonally-mirrored copy (e.g. "bottom-right").
func test_duplicate_layer_combined_h_and_v_tags_flip_both_axes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("corner")
	doc.layers.set_side(layer, "left")
	doc.layers.set_side_v(layer, "top")
	var v_a := doc.vertices.add(Vector2i(0, 0))
	var v_b := doc.vertices.add(Vector2i(10, 0))
	var v_c := doc.vertices.add(Vector2i(5, 10))
	var loop := PackedInt32Array([v_a, v_b, v_c])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	doc.faces.add(loop, layer, Color.RED)

	var new_id := TopologyOps.duplicate_layer(doc, layer)
	assert_eq(doc.layers.get_side(new_id), "right")
	assert_eq(doc.layers.get_side_v(new_id), "bottom")
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_loop := doc.faces.get_face(new_fid).loop
	var new_positions: Array[Vector2] = []
	for v in new_loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	# bbox 0..10 on both axes -> each original (x, y) mirrors to (10 - x, 10 - y)
	for v in loop:
		var op := doc.vertices.get_pos(int(v))
		assert_true(new_positions.has(Vector2(10 - op.x, 10 - op.y)))


func test_duplicate_layer_deep_copies_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_gradient := doc.faces.get_face(new_fid).gradient
	assert_not_null(new_gradient)
	new_gradient.stops[0].color = Color.BLUE
	assert_ne(doc.faces.get_face(fid).gradient.stops[0].color, Color.BLUE)


func test_duplicate_layer_carries_the_whole_painted_stroke() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_stroke(fid, 1.5, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.BEVEL)
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var nf := doc.faces.get_face(new_fid)
	assert_eq(nf.stroke_width, 1.5)
	assert_eq(nf.stroke_color, Color.BLUE)
	assert_eq(nf.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(nf.stroke_join, FaceData.StrokeJoin.BEVEL)


func test_duplicate_layer_missing_returns_negative_one() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.duplicate_layer(doc, 999), -1)


func test_merge_layer_down_reassigns_and_removes_source() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := doc.edges.add(v1, v2, top)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), top, Color.GREEN)
	assert_true(TopologyOps.merge_layer_down(doc, top))
	assert_false(doc.layers.has(top))
	assert_eq(doc.edges.get_edge(eid).layer, base)
	assert_eq(doc.faces.get_face(fid).layer, base)


func test_merge_layer_down_noop_on_bottom_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	assert_false(TopologyOps.merge_layer_down(doc, base))
	assert_true(doc.layers.has(base))


func test_move_selection_to_layer_reassigns_edges_and_faces_and_skips_vertices() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := doc.edges.add(v1, v2, base)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), base, Color.GREEN)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)
	sel.add(SelectionModel.Kind.FACE, fid)
	sel.add(SelectionModel.Kind.VERTEX, v1)
	TopologyOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.edges.get_edge(eid).layer, target)
	assert_eq(doc.faces.get_face(fid).layer, target)


## Real bug: Face mode selects faces only, so moving that selection to another layer stranded each
## face's own boundary edges on the source layer. Hiding the destination then left an invisible
## shape that was still clickable through those left-behind edges.
func test_move_selection_to_layer_carries_a_selected_faces_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)  # faces only, exactly as Face mode leaves it
	TopologyOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.faces.get_face(fid).layer, target)
	for eid2 in boundary:
		assert_eq(doc.edges.get_edge(eid2).layer, target)


## TopologyOps.edge_visible: an edge that bounds faces has no presence of its own, so it is visible
## only while at least one face it bounds is. An edge bounding no face answers for itself.
func test_edge_visible_false_when_every_face_it_bounds_is_on_a_hidden_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var hidden := doc.layers.add("Hidden")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_true(TopologyOps.edge_visible(doc, boundary[0]))
	doc.faces.set_layer(fid, hidden)   # face moves, edges deliberately left on the visible layer
	doc.layers.set_visible(hidden, false)
	assert_false(TopologyOps.edge_visible(doc, boundary[0]))
	assert_false(TopologyOps.vertex_visible(doc, doc.edges.get_edge(boundary[0]).a))


func test_edge_visible_true_while_one_bounded_face_is_still_visible() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var shared := doc.faces.add(doc.faces.get_face(fid).loop.duplicate(), base, Color.BLUE)
	doc.faces.set_hidden(shared, true)
	assert_true(TopologyOps.edge_visible(doc, boundary[0]))


func test_edge_visible_for_a_faceless_edge_answers_from_its_own_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	assert_true(TopologyOps.edge_visible(doc, eid))
	doc.layers.set_visible(base, false)
	assert_false(TopologyOps.edge_visible(doc, eid))


## Without line_owning_edge, a Line's chain edge (bounding no face) would fall through to the
## faceless-edge "always visible" answer above regardless of the LINE's own hidden flag -- the
## 2026-09-13 edge_visible bug, one store over. See .claude/docs/LINES.md.
func test_edge_visible_for_a_lines_chain_edge_answers_from_the_lines_own_hidden_flag() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), base)
	assert_true(TopologyOps.edge_visible(doc, eid))
	doc.lines.set_hidden(lid, true)
	assert_false(TopologyOps.edge_visible(doc, eid))


func test_edge_visible_for_a_lines_chain_edge_answers_from_the_lines_own_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	doc.lines.add(PackedInt32Array([v1, v2]), base)
	doc.layers.set_visible(base, false)
	assert_false(TopologyOps.edge_visible(doc, eid))


func test_line_owning_edge_finds_the_chain_edge_either_direction() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var e12 := doc.edges.add(v1, v2, base)
	var e32 := doc.edges.add(v3, v2, base)  # edge's own a/b reversed relative to chain walk order
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), base)
	assert_eq(TopologyOps.line_owning_edge(doc, e12), lid)
	assert_eq(TopologyOps.line_owning_edge(doc, e32), lid)


func test_line_owning_edge_returns_minus_one_for_an_unrelated_edge() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	assert_eq(TopologyOps.line_owning_edge(doc, eid), -1)


func test_line_edge_ids_walks_the_chain_without_wraparound() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var e12 := doc.edges.add(v1, v2, base)
	var e23 := doc.edges.add(v2, v3, base)
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), base)
	var ids := TopologyOps.line_edge_ids(doc, lid)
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
	var owners := TopologyOps.faces_along_edge(doc, shared)
	assert_has_all(owners, [left, right])


func test_bring_selection_to_front_carries_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(0, 1))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	var e3 := doc.edges.add(v3, v1, layer)
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var v4 := doc.vertices.add(Vector2i(9, 9))
	var v5 := doc.vertices.add(Vector2i(10, 9))
	var e_other := doc.edges.add(v4, v5, layer)  # unrelated edge, added last -- currently frontmost
	assert_eq(doc.edges.ids_in_layer(layer), [e1, e2, e3, e_other])
	TopologyOps.bring_selection_to_front(doc, [fid], [])
	assert_eq(doc.faces.ids_in_layer(layer), [fid])
	assert_eq(doc.edges.ids_in_layer(layer), [e_other, e1, e2, e3])  # the shape's own edges came along


func test_send_selection_backward_on_a_raw_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(2, 0))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	assert_eq(doc.edges.ids_in_layer(layer), [e1, e2])
	TopologyOps.send_selection_backward(doc, [], [e2])
	assert_eq(doc.edges.ids_in_layer(layer), [e2, e1])


## A degenerate 2-vertex face's boundary_edge_ids returns its one edge twice (both directed loop
## pairs match the same edge) -- and the caller may also select that same edge directly (e.g.
## Shape mode's connected_component selects both). Bringing the selection forward must step that
## edge exactly ONE position, not two or three.
func test_reorder_selection_dedupes_edge_selected_both_ways() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e_shape := doc.edges.add(v1, v2, layer)
	var v3 := doc.vertices.add(Vector2i(9, 9))
	var v4 := doc.vertices.add(Vector2i(10, 9))
	var e_mid := doc.edges.add(v3, v4, layer)
	var v5 := doc.vertices.add(Vector2i(19, 19))
	var v6 := doc.vertices.add(Vector2i(20, 19))
	var e_front := doc.edges.add(v5, v6, layer)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), layer, Color.RED)
	assert_eq(doc.edges.ids_in_layer(layer), [e_shape, e_mid, e_front])
	TopologyOps.bring_selection_forward(doc, [fid], [e_shape])
	assert_eq(doc.edges.ids_in_layer(layer), [e_mid, e_shape, e_front])


## A regular hexagon (top/bottom exactly on the bbox midline) mirrored left-to-right onto itself
## is a no-op -- vertex_at_or_create's own position dedup finds the existing right-side vertices
## instead of duplicating them. Running it twice changes nothing further.
func test_mirror_shape_left_to_right_exact_axis_is_idempotent() -> void:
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.faces.get_face(fid).loop.size(), 6)
	assert_eq(doc.vertices.get_pos(v_ur), Vector2(10, 3))
	assert_eq(doc.vertices.get_pos(v_lr), Vector2(10, 7))
	assert_size(TopologyOps.boundary_edge_ids(doc, fid), 6)
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.size(), 1)


## When the kept side's own boundary vertices AREN'T exactly on the mirror axis (here `v_top`/
## `v_bottom` sit off-center once the wrong right-side data is folded into the bbox), the splice
## must add an explicit seam edge connecting each to its own mirror image -- growing the loop from
## a hexagon to an octagon -- rather than leaving a gap. The whole right side (wrong data) is
## discarded and replaced by an exact mirror of the left.
func test_mirror_shape_left_to_right_off_axis_boundary_adds_seam_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_top := doc.vertices.add(Vector2i(4, 0))
	var v_ur := doc.vertices.add(Vector2i(9, 4))     # wrong -- not a mirror of v_ul
	var v_lr := doc.vertices.add(Vector2i(9, 6))      # wrong -- not a mirror of v_ll
	var v_bottom := doc.vertices.add(Vector2i(4, 10))
	var v_ll := doc.vertices.add(Vector2i(0, 7))
	var v_ul := doc.vertices.add(Vector2i(0, 3))
	var loop := PackedInt32Array([v_top, v_ur, v_lr, v_bottom, v_ll, v_ul])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_false(doc.vertices.has(v_ur))
	assert_false(doc.vertices.has(v_lr))
	# axis2 = 0 + 9 = 9 -- mirror of v_ul(0,3)=(9,3), v_ll(0,7)=(9,7), v_top(4,0)=(5,0), v_bottom(4,10)=(5,10).
	assert_ne(doc.vertices.find_at(Vector2(9, 3)), -1)
	assert_ne(doc.vertices.find_at(Vector2(9, 7)), -1)
	assert_ne(doc.vertices.find_at(Vector2(5, 0)), -1)
	assert_ne(doc.vertices.find_at(Vector2(5, 10)), -1)
	assert_eq(doc.faces.size(), 1)   # still ONE face -- never split into a master/slave pair
	assert_eq(doc.faces.get_face(fid).loop.size(), 8)
	assert_size(TopologyOps.boundary_edge_ids(doc, fid), 8)   # fully closed, no gap at the seam


## Regression cue for the Layers-panel edit-focus bug (editor_shell._on_mirror_shape_requested):
## the replace side's vertices are brand-new ids a caller-side focus snapshot has no way to know
## about, so `mirror_shape` must report every id the resulting shape ends up made of -- both the
## kept-side originals and the new replace-side ids -- not leave the caller to guess.
func test_mirror_shape_returns_every_resulting_vertex_id() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_top := doc.vertices.add(Vector2i(4, 0))
	var v_ur := doc.vertices.add(Vector2i(9, 4))     # replaced -- must not appear in the result
	var v_lr := doc.vertices.add(Vector2i(9, 6))     # replaced -- must not appear in the result
	var v_bottom := doc.vertices.add(Vector2i(4, 10))
	var v_ll := doc.vertices.add(Vector2i(0, 7))
	var v_ul := doc.vertices.add(Vector2i(0, 3))
	var loop := PackedInt32Array([v_top, v_ur, v_lr, v_bottom, v_ll, v_ul])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var result := TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_false(result.has(v_ur))
	assert_false(result.has(v_lr))
	assert_size(result, doc.faces.get_face(fid).loop.size())  # every current loop vertex accounted for
	for v in doc.faces.get_face(fid).loop:
		assert_true(result.has(int(v)))


## A loop whose class (keep/replace) alternates more than once around the axis (not star-shaped
## relative to it) is a degenerate case -- left completely untouched rather than mirrored
## incorrectly.
func test_mirror_shape_skips_degenerate_multi_crossing_loop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var va := doc.vertices.add(Vector2i(0, 0))
	var vb := doc.vertices.add(Vector2i(10, 3))
	var vc := doc.vertices.add(Vector2i(0, 6))
	var vd := doc.vertices.add(Vector2i(10, 9))
	var loop := PackedInt32Array([va, vb, vc, vd])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.get_face(fid).loop, loop)
	assert_eq(doc.vertices.get_pos(va), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(vb), Vector2(10, 3))


## Top-to-Bottom on a standalone quad (horizontal axis, opposite keep_low branch from the LR
## tests above): the bottom pair is wrong data, discarded and rebuilt from the top pair -- and the
## top edge's own curve offset reflects onto its mirrored (new bottom) copy.
func test_mirror_shape_top_to_bottom_replaces_bottom_and_reflects_curve() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_tl := doc.vertices.add(Vector2i(0, 0))
	var v_tr := doc.vertices.add(Vector2i(10, 0))
	var v_br := doc.vertices.add(Vector2i(11, 9))   # wrong
	var v_bl := doc.vertices.add(Vector2i(2, 13))    # wrong
	var loop := PackedInt32Array([v_tl, v_tr, v_br, v_bl])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	var top_edge := doc.edges.get_edge(doc.edges.find_between(v_tl, v_tr))
	top_edge.curve = EdgeData.CurveKind.QUAD
	top_edge.cp1 = Vector2(2, 3)
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	assert_false(doc.vertices.has(v_br))
	assert_false(doc.vertices.has(v_bl))
	# axis2 = 0 + 13 = 13 -- mirror of v_tl(0,0)=(0,13), v_tr(10,0)=(10,13).
	assert_ne(doc.vertices.find_at(Vector2(0, 13)), -1)
	assert_ne(doc.vertices.find_at(Vector2(10, 13)), -1)
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)
	assert_size(TopologyOps.boundary_edge_ids(doc, fid), 4)
	var new_bottom := doc.edges.get_edge(doc.edges.find_between(
		doc.vertices.find_at(Vector2(0, 13)), doc.vertices.find_at(Vector2(10, 13))))
	assert_eq(new_bottom.curve, EdgeData.CurveKind.QUAD)
	assert_eq(new_bottom.cp1, Vector2(2, -3))


## Standalone open-chain edges (no face) go through the same keep/replace/seam rule as a face's
## boundary, just without a loop to splice: a replace-replace edge is dropped outright, a mixed
## (seam) edge is dropped and replaced by one new edge connecting the kept endpoint to its own
## mirror image.
func test_mirror_shape_standalone_edges_seam_and_drop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 5))
	var v2 := doc.vertices.add(Vector2i(10, 5))
	var v3 := doc.vertices.add(Vector2i(15, 2))
	var e1 := doc.edges.add(v1, v2, layer)   # seam: v1 keep, v2 replace
	var e2 := doc.edges.add(v2, v3, layer)   # both replace -- dropped outright
	var target := {"vertices": [v1, v2, v3], "edges": [e1, e2], "faces": []}
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_false(doc.vertices.has(v2))
	assert_false(doc.vertices.has(v3))
	assert_true(doc.vertices.has(v1))
	# axis2 = 0 + 15 = 15 -- mirror of v1(0,5) = (15,5).
	var m1 := doc.vertices.find_at(Vector2(15, 5))
	assert_ne(m1, -1)
	assert_eq(doc.edges.size(), 1)
	assert_ne(doc.edges.find_between(v1, m1), -1)


## A hexagon flipped horizontally reflects every vertex's X about the selection's own bbox
## midline (axis2 = 0 + 10 = 10) -- same ids, same count, unlike mirror_shape which creates new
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var v_count := doc.vertices.size()
	var e_count := doc.edges.size()
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.VERTICAL)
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
	# bbox x range 0..10 -> axis2 = 10, so (x, y) mirrors to (10 - x, y)
	var flipped := doc.faces.get_face(fid).gradient
	assert_eq(flipped.p0, Vector2(8, 5))
	assert_eq(flipped.p1, Vector2(2, 5))


## gradient_faces_fully_in backs both EditTool's drag and editor_shell._nudge's WASD move -- a face
## only qualifies (and gets its gradient axis translated along with the shape) when EVERY loop vertex
## is in the moved set; a partial reshape (one vertex missing) must not qualify.
func test_gradient_faces_fully_in_requires_every_loop_vertex_and_a_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 8), 4, layer, Color.BLUE)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var loop := doc.faces.get_face(fid).loop

	var full_vset: Dictionary = {}
	for v in loop:
		full_vset[int(v)] = true
	assert_eq(TopologyOps.gradient_faces_fully_in(doc, full_vset), [fid])  # plain_fid has no gradient

	var partial_vset: Dictionary = full_vset.duplicate()
	partial_vset.erase(int(loop[0]))
	assert_empty(TopologyOps.gradient_faces_fully_in(doc, partial_vset))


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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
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
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, eid1)
	assert_true(target["edges"].has(eid2))  # confirms the chain floods to both edges
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
	assert_eq(doc.vertices.get_pos(va), Vector2(10, 0))
	assert_eq(doc.vertices.get_pos(vb), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(vc), Vector2(0, 4))
	assert_eq(doc.faces.size(), 0)


## Two standalone edges already mirrored across x=5 (L keep-side, R replace-side, same a/b
## orientation as their mirror image) -- LEFT_TO_RIGHT copies L's QUAD bend onto R, x-negated.
func test_mirror_edge_curves_left_to_right_copies_curve_same_orientation() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(10, 0))  # mirror of v1 across x=5
	var v4 := doc.vertices.add(Vector2i(6, 0))   # mirror of v2 across x=5
	var l_edge := doc.edges.add(v1, v2, layer)
	var r_edge := doc.edges.add(v3, v4, layer)  # same a/b orientation as L's mirror image
	var l := doc.edges.get_edge(l_edge)
	l.curve = EdgeData.CurveKind.QUAD
	l.cp1 = Vector2(1, 3)
	var touched := TopologyOps.mirror_edge_curves(doc, [l_edge, r_edge], TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(touched, [r_edge])
	var r := doc.edges.get_edge(r_edge)
	assert_eq(r.curve, EdgeData.CurveKind.QUAD)
	assert_eq(r.cp1, Vector2(-1, 3))
	# the source edge itself is never touched
	assert_eq(l.curve, EdgeData.CurveKind.QUAD)
	assert_eq(l.cp1, Vector2(1, 3))


## Same 2 edges as the LEFT_TO_RIGHT test above, but the curve starts on R and RIGHT_TO_LEFT is
## used -- R is keep-side/donor, L is replace-side/target (opposite of the LEFT_TO_RIGHT case).
func test_mirror_edge_curves_right_to_left_copies_curve_same_orientation() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(10, 0))  # mirror of v1 across x=5
	var v4 := doc.vertices.add(Vector2i(6, 0))   # mirror of v2 across x=5
	var l_edge := doc.edges.add(v1, v2, layer)
	var r_edge := doc.edges.add(v3, v4, layer)
	var r := doc.edges.get_edge(r_edge)
	r.curve = EdgeData.CurveKind.QUAD
	r.cp1 = Vector2(-1, 3)
	var touched := TopologyOps.mirror_edge_curves(doc, [l_edge, r_edge], TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT)
	assert_eq(touched, [l_edge])
	var l := doc.edges.get_edge(l_edge)
	assert_eq(l.curve, EdgeData.CurveKind.QUAD)
	assert_eq(l.cp1, Vector2(1, 3))
	# the source edge itself is never touched
	assert_eq(r.curve, EdgeData.CurveKind.QUAD)
	assert_eq(r.cp1, Vector2(-1, 3))


## Same setup, but the mirrored (replace-side) edge is stored with its a/b reversed relative to
## the source's mirror image -- cp1 (near a) and cp2 (near b) must swap ends, not just negate.
func test_mirror_edge_curves_swaps_cp_when_partner_reversed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(10, 0))  # mirror of v1
	var v4 := doc.vertices.add(Vector2i(6, 0))   # mirror of v2
	var l_edge := doc.edges.add(v1, v2, layer)
	var r_edge := doc.edges.add(v4, v3, layer)  # reversed: a=mirror(v2), b=mirror(v1)
	var l := doc.edges.get_edge(l_edge)
	l.curve = EdgeData.CurveKind.CUBIC
	l.cp1 = Vector2(1, 3)   # near v1/a
	l.cp2 = Vector2(2, -1)  # near v2/b
	TopologyOps.mirror_edge_curves(doc, [l_edge, r_edge], TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	var r := doc.edges.get_edge(r_edge)
	assert_eq(r.curve, EdgeData.CurveKind.CUBIC)
	# r.a is mirror(v2) -- gets l's cp2 (mirrored), not cp1
	assert_eq(r.cp1, Vector2(-2, -1))
	assert_eq(r.cp2, Vector2(-1, 3))


## Extra "force" handles (see CLAUDE.md "Multi-handle curved edges") mirror the same way the
## primary cp1/cp2 does, including the CUBIC slot-swap when the partner edge's a/b run reversed.
func test_mirror_edge_curves_mirrors_extra_handles_and_swaps_slots_when_reversed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(10, 0))  # mirror of v1
	var v4 := doc.vertices.add(Vector2i(6, 0))   # mirror of v2
	var l_edge := doc.edges.add(v1, v2, layer)
	var r_edge := doc.edges.add(v4, v3, layer)  # reversed: a=mirror(v2), b=mirror(v1)
	var l := doc.edges.get_edge(l_edge)
	l.curve = EdgeData.CurveKind.CUBIC
	l.cp1 = Vector2(1, 3)
	l.cp2 = Vector2(2, -1)
	l.extra_cp1.append(Vector2(1, 1))
	l.extra_cp2.append(Vector2(2, 2))
	TopologyOps.mirror_edge_curves(doc, [l_edge, r_edge], TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	var r := doc.edges.get_edge(r_edge)
	# r.a is mirror(v2) -- slots swap: r's extra_cp1 gets l's mirrored extra_cp2, and vice versa
	assert_eq(r.extra_cp1, [Vector2(-2, 2)])
	assert_eq(r.extra_cp2, [Vector2(-1, 1)])


## Regression: a QUAD edge's lone `cp1` is a chord-midpoint offset, not "near a" -- the CUBIC-only
## swap must not apply to it. A real polygon's opposite boundary edges are normally stored in
## reversed a/b order (the loop runs one side top-to-bottom, the other bottom-to-top), so this
## reversed case is the COMMON one in practice, not a rare one -- before the fix this silently
## zeroed the copied bow (shoved into the unused cp2), reading as "the curve got removed".
func test_mirror_edge_curves_quad_reversed_orientation_does_not_lose_the_bow() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(10, 0))  # mirror of v1
	var v4 := doc.vertices.add(Vector2i(6, 0))   # mirror of v2
	var l_edge := doc.edges.add(v1, v2, layer)
	var r_edge := doc.edges.add(v4, v3, layer)  # reversed: a=mirror(v2), b=mirror(v1)
	var l := doc.edges.get_edge(l_edge)
	l.curve = EdgeData.CurveKind.QUAD
	l.cp1 = Vector2(1, 3)
	TopologyOps.mirror_edge_curves(doc, [l_edge, r_edge], TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	var r := doc.edges.get_edge(r_edge)
	assert_eq(r.curve, EdgeData.CurveKind.QUAD)
	assert_eq(r.cp1, Vector2(-1, 3))


## A keep-side edge whose reflected position has no vertex at all (no mirrored geometry exists)
## is left completely untouched -- an unpaired edge in the selection is silently skipped.
func test_mirror_edge_curves_skips_when_no_mirror_vertex_exists() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(50, 5))  # unrelated far-away edge, sets a wide bbox --
	var v4 := doc.vertices.add(Vector2i(53, 5))  # deliberately off the x=0/x=2 vertices' mirror line
	var l_edge := doc.edges.add(v1, v2, layer)
	var far_edge := doc.edges.add(v3, v4, layer)
	var touched := TopologyOps.mirror_edge_curves(doc, [l_edge, far_edge], TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_true(touched.is_empty())
	assert_eq(doc.edges.get_edge(l_edge).curve, EdgeData.CurveKind.STRAIGHT)


## TOP_TO_BOTTOM mirrors across a horizontal axis -- the copied offset negates y, not x.
func test_mirror_edge_curves_top_to_bottom_flips_y_offset() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(0, 4))
	var v3 := doc.vertices.add(Vector2i(0, 10))  # mirror of v1 across y=5
	var v4 := doc.vertices.add(Vector2i(0, 6))   # mirror of v2 across y=5
	var t_edge := doc.edges.add(v1, v2, layer)
	var b_edge := doc.edges.add(v3, v4, layer)
	var t := doc.edges.get_edge(t_edge)
	t.curve = EdgeData.CurveKind.QUAD
	t.cp1 = Vector2(3, 1)
	TopologyOps.mirror_edge_curves(doc, [t_edge, b_edge], TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	var b := doc.edges.get_edge(b_edge)
	assert_eq(b.curve, EdgeData.CurveKind.QUAD)
	assert_eq(b.cp1, Vector2(3, -1))


## --- continue_curve_to_neighbor (Curve mode's Alt+click "continue the angle" gesture) ------------

## STRAIGHT neighbor with an equal chord length gets promoted to QUAD, its lone control point placed
## so the tangent at the shared vertex continues source's own tangent there in a straight line.
func test_continue_curve_to_neighbor_promotes_straight_neighbor_to_matching_quad() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))  # shared vertex
	var v3 := doc.vertices.add(Vector2i(12, 12))
	var src_eid := doc.edges.add(v1, v2, layer)
	var tgt_eid := doc.edges.add(v2, v3, layer)
	var src := doc.edges.get_edge(src_eid)
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0, -3)  # control at (8, 1)
	assert_true(TopologyOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
	var tgt := doc.edges.get_edge(tgt_eid)
	assert_eq(tgt.curve, EdgeData.CurveKind.QUAD)
	assert_eq(tgt.cp1, Vector2(4, -1))
	# the source edge itself is never touched
	assert_eq(src.curve, EdgeData.CurveKind.QUAD)
	assert_eq(src.cp1, Vector2(0, -3))


## A CUBIC target only has its near slot (the one anchored to the shared vertex) overwritten -- the
## far slot, anchored to the target's other endpoint, is left exactly as it was.
func test_continue_curve_to_neighbor_cubic_target_only_touches_near_slot() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))  # shared vertex
	var v3 := doc.vertices.add(Vector2i(20, 0))
	var src_eid := doc.edges.add(v1, v2, layer)
	var tgt_eid := doc.edges.add(v2, v3, layer)  # shared vertex is tgt.a
	var src := doc.edges.get_edge(src_eid)
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0, -4)  # control at (5, -4)
	var tgt := doc.edges.get_edge(tgt_eid)
	tgt.curve = EdgeData.CurveKind.CUBIC
	tgt.cp1 = Vector2(1, 1)
	tgt.cp2 = Vector2(-1, 1)
	tgt.extra_cp1.append(Vector2(2, 2))
	assert_true(TopologyOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
	assert_eq(tgt.curve, EdgeData.CurveKind.CUBIC)
	assert_eq(tgt.cp1, Vector2(5, 4))
	assert_empty(tgt.extra_cp1)  # the touched slot's own extras are cleared so cp1 alone is exact
	assert_eq(tgt.cp2, Vector2(-1, 1))  # far slot, anchored to v3, untouched


func test_continue_curve_to_neighbor_noop_when_source_is_straight() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var v3 := doc.vertices.add(Vector2i(12, 12))
	var src_eid := doc.edges.add(v1, v2, layer)
	var tgt_eid := doc.edges.add(v2, v3, layer)
	assert_false(TopologyOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
	assert_eq(doc.edges.get_edge(tgt_eid).curve, EdgeData.CurveKind.STRAIGHT)


func test_continue_curve_to_neighbor_noop_when_edges_dont_share_a_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(0, 10))
	var v4 := doc.vertices.add(Vector2i(10, 10))
	var src_eid := doc.edges.add(v1, v2, layer)
	var tgt_eid := doc.edges.add(v3, v4, layer)
	doc.edges.get_edge(src_eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(src_eid).cp1 = Vector2(0, -3)
	assert_false(TopologyOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
	assert_eq(doc.edges.get_edge(tgt_eid).curve, EdgeData.CurveKind.STRAIGHT)


## --- auto_fit_curve_from_neighbors / has_curved_neighbor (Curve mode's plain-click auto-continue) -

## Only the `a`-end neighbor is curved -> promoted to QUAD matching its tangent, same math as
## continue_curve_to_neighbor's single-neighbor case (delegated to internally).
func test_auto_fit_curve_from_neighbors_promotes_to_quad_from_a_side() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))  # shared vertex is e.a
	var v3 := doc.vertices.add(Vector2i(12, 12))
	var nbr_eid := doc.edges.add(v1, v2, layer)
	var eid := doc.edges.add(v2, v3, layer)
	var nbr := doc.edges.get_edge(nbr_eid)
	nbr.curve = EdgeData.CurveKind.QUAD
	nbr.cp1 = Vector2(0, -3)  # control at (8, 1)
	assert_true(TopologyOps.has_curved_neighbor(doc, eid))
	assert_true(TopologyOps.auto_fit_curve_from_neighbors(doc, eid))
	var e := doc.edges.get_edge(eid)
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)
	assert_eq(e.cp1, Vector2(4, -1))


## Only the `b`-end neighbor is curved -> promoted to QUAD matching its tangent.
func test_auto_fit_curve_from_neighbors_promotes_to_quad_from_b_side() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))  # shared vertex is e.b
	var v3 := doc.vertices.add(Vector2i(12, 12))
	var eid := doc.edges.add(v1, v2, layer)
	var nbr_eid := doc.edges.add(v2, v3, layer)
	var nbr := doc.edges.get_edge(nbr_eid)
	nbr.curve = EdgeData.CurveKind.QUAD
	nbr.cp1 = Vector2(4, 0)  # control at (16, 8); reflects through v2 to new control (8, 0)
	assert_true(TopologyOps.auto_fit_curve_from_neighbors(doc, eid))
	var e := doc.edges.get_edge(eid)
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)
	assert_eq(e.cp1, Vector2(0, -4))


## Both ends have a curved neighbor -> promoted to CUBIC, cp1/cp2 set independently to match each
## neighbor's own tangent at its own end (far slots untouched by either neighbor's math).
## Chord lengths are chosen as power-of-two ratios to `e`'s own chord (16 and 4, vs. e's 8) so the
## scaled control-point math lands on exact float values -- avoids flakiness from asserting exact
## Vector2 equality against a non-power-of-two division result.
func test_auto_fit_curve_from_neighbors_promotes_to_cubic_from_both_sides() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2i(-16, 0))
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(8, 0))
	var v3 := doc.vertices.add(Vector2i(12, 0))
	var nbr_a_eid := doc.edges.add(v0, v1, layer)  # chord 16, shares v1 == e.a
	var eid := doc.edges.add(v1, v2, layer)  # chord 8
	var nbr_b_eid := doc.edges.add(v2, v3, layer)  # chord 4, shares v2 == e.b
	var nbr_a := doc.edges.get_edge(nbr_a_eid)
	nbr_a.curve = EdgeData.CurveKind.QUAD
	nbr_a.cp1 = Vector2(4, 6)  # control at (-4, 6); d = v1 - control = (4, -6)
	var nbr_b := doc.edges.get_edge(nbr_b_eid)
	nbr_b.curve = EdgeData.CurveKind.QUAD
	nbr_b.cp1 = Vector2(-4, -4)  # control at (6, -4); d = v2 - control = (2, 4)
	assert_true(TopologyOps.has_curved_neighbor(doc, eid))
	assert_true(TopologyOps.auto_fit_curve_from_neighbors(doc, eid))
	var e := doc.edges.get_edge(eid)
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	# cp1 = d_a * (chord_e / chord_nbr_a) = (4,-6) * (8/16) = (2, -3)
	assert_eq(e.cp1, Vector2(2, -3))
	# cp2 = d_b * (chord_e / chord_nbr_b) = (2,4) * (8/4) = (4, 8)
	assert_eq(e.cp2, Vector2(4, 8))
	assert_empty(e.extra_cp1)
	assert_empty(e.extra_cp2)


func test_auto_fit_curve_from_neighbors_noop_when_no_curved_neighbor() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(20, 0))
	var eid := doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)  # straight neighbor, doesn't count
	assert_false(TopologyOps.has_curved_neighbor(doc, eid))
	assert_false(TopologyOps.auto_fit_curve_from_neighbors(doc, eid))
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


func test_auto_fit_curve_from_neighbors_noop_when_edge_already_curved() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var v3 := doc.vertices.add(Vector2i(12, 12))
	var nbr_eid := doc.edges.add(v1, v2, layer)
	var eid := doc.edges.add(v2, v3, layer)
	doc.edges.get_edge(nbr_eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(nbr_eid).cp1 = Vector2(0, -3)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1, 1)
	assert_false(TopologyOps.has_curved_neighbor(doc, eid))
	assert_false(TopologyOps.auto_fit_curve_from_neighbors(doc, eid))
	assert_eq(e.cp1, Vector2(1, 1))


## --- "Group" = a sub-layer (see CLAUDE.md "Groups are sub-layers") -------------------------------
## create_group creates a sub-layer of `layer_id` and reassigns every selected member (face ids, per
## layer_shapes) onto it via move_shape_to_layer -- no separate GroupData/group_id bookkeeping
## anymore, so it inherits opacity/color-tag/delete/rename/reorder/merge-down for free.

func test_create_group_creates_sublayer_and_reassigns_every_member() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, layer, [fid_a, fid_b], "My Group")
	assert_ne(sub_id, -1)
	assert_true(doc.layers.is_sub_layer(sub_id))
	assert_eq(doc.layers.get_layer(sub_id).parent_id, layer)
	assert_eq(doc.layers.get_layer(sub_id).name, "My Group")
	assert_eq(doc.faces.get_face(fid_a).layer, sub_id)
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)
	for eid in TopologyOps.boundary_edge_ids(doc, fid_a):
		assert_eq(doc.edges.get_edge(eid).layer, sub_id)


func test_create_group_refuses_fewer_than_two_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	assert_eq(TopologyOps.create_group(doc, layer, [fid], "Solo"), -1)


func test_create_group_refuses_member_on_different_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, other, Color.BLUE)
	assert_eq(TopologyOps.create_group(doc, layer, [fid_a, fid_b], "Bad"), -1)


## The one-level-of-nesting cap sub-layers already enforce (LayerStore.add_sub_layer) carries
## straight through to "Group" -- you can't group shapes that already live on a sub-layer, since
## that would need a second nesting level.
func test_create_group_refuses_when_source_layer_is_already_a_sub_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, layer, [fid_a, fid_b], "")
	var fid_c := TopologyOps.add_default_shape(doc, Vector2i(0, 20), 4, sub_id, Color.GREEN)
	var fid_d := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 4, sub_id, Color.YELLOW)
	assert_eq(TopologyOps.create_group(doc, sub_id, [fid_c, fid_d], "Nested"), -1)


func test_create_group_refuses_nonexistent_face_seed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	assert_eq(TopologyOps.create_group(doc, layer, [fid, 9999], "Bad"), -1)


func test_ungroup_moves_members_back_to_parent_and_removes_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, layer, [fid_a, fid_b], "")
	TopologyOps.ungroup(doc, sub_id)
	assert_false(doc.layers.has(sub_id))
	assert_eq(doc.faces.get_face(fid_a).layer, layer)
	assert_eq(doc.faces.get_face(fid_b).layer, layer)


func test_layer_shapes_excludes_members_moved_to_a_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)  # stays ungrouped
	var sub_id := TopologyOps.create_group(doc, layer, [fid_a, fid_b], "")

	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_size(shapes, 1)  # only the ungrouped third shape is left on the original layer
	var sub_shapes := TopologyOps.layer_shapes(doc, sub_id)
	assert_size(sub_shapes, 2)  # both grouped shapes now live on the sub-layer instead


## Reassigning a shape's layer onto an existing "Group" sub-layer's own id (e.g. dragging a shape
## row onto the sub-layer's row in the Layers panel) is just an ordinary move_shape_to_layer call --
## the generic drag-a-shape-onto-a-layer path, no separate add_to_group entry point needed anymore.
func test_move_shape_to_layer_joins_an_existing_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var fid_c := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)
	var sub_id := TopologyOps.create_group(doc, layer, [fid_a, fid_c], "")
	assert_ne(sub_id, -1)
	assert_true(TopologyOps.move_shape_to_layer(doc, fid_b, sub_id))
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)


## Duplicating a "Group" sub-layer is just duplicate_layer -- it inherits that instead of a bespoke
## scheme; the copy lands directly above the source in z-order with no offset, same as duplicating
## any layer. See CLAUDE.md "Groups are sub-layers".
func test_duplicate_layer_copies_a_group_sublayers_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var sub_id := TopologyOps.create_group(doc, layer, [fid_a, fid_b], "Pair")
	var faces_before := doc.faces.size()
	var new_sub_id := TopologyOps.duplicate_layer(doc, sub_id)
	assert_ne(new_sub_id, -1)
	assert_true(doc.layers.is_sub_layer(new_sub_id))
	assert_eq(doc.layers.get_layer(new_sub_id).parent_id, layer)
	assert_eq(doc.faces.size(), faces_before + 2)


## --- Component/Instance (.claude/docs/COMPONENTS.md) interaction with duplicate/copy -------------
## Neither duplicate_layer nor ClipboardOps.copy_layer/paste_layer were changed for Component/
## Instance -- verifying (not assuming) that a duplicate/paste of a master or instance layer comes
## out plain and unlinked, per ComponentOps.gd's own design note.

func test_duplicate_layer_of_a_component_master_is_plain_and_unlinked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var new_id := TopologyOps.duplicate_layer(doc, master)
	assert_ne(new_id, -1)
	assert_false(ComponentOps.is_component(doc, new_id))
	assert_false(ComponentOps.is_instance(doc, new_id))


func test_duplicate_layer_of_an_instance_is_plain_and_unlinked() -> void:
	var doc := AssetDocument.new()
	var master := doc.layers.add("eye")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)
	var new_id := TopologyOps.duplicate_layer(doc, inst)
	assert_ne(new_id, -1)
	assert_false(ComponentOps.is_instance(doc, new_id))
	# the original instance itself is of course untouched
	assert_true(ComponentOps.is_instance(doc, inst))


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

## Builds a doc with three edges along a chain, set to STRAIGHT / QUAD / CUBIC respectively.
## Returns {doc, ids}.
func _mixed_kind_edges() -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(20, 0))
	var v4 := doc.vertices.add(Vector2i(30, 0))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	var e3 := doc.edges.add(v3, v4, layer)
	doc.edges.get_edge(e2).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(e2).cp1 = Vector2(0, 4)
	doc.edges.get_edge(e3).curve = EdgeData.CurveKind.CUBIC
	doc.edges.get_edge(e3).cp1 = Vector2(2, 4)
	doc.edges.get_edge(e3).cp2 = Vector2(-2, 4)
	var ids: Array[int] = [e1, e2, e3]
	return {"doc": doc, "ids": ids}


func test_set_edges_curve_kind_converts_every_edge_and_counts_only_real_changes() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	# One of the three is already CUBIC, so only two actually change.
	assert_eq(TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.CUBIC), 2)
	for eid in ids:
		assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.CUBIC)


func test_set_edges_curve_kind_returns_zero_when_nothing_changes() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_eq(TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD), 0)


## Conversion, not a raw kind flip: the quad edge's bow must survive being retyped to cubic.
func test_set_edges_curve_kind_converts_control_points_rather_than_jumping() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	var e := doc.edges.get_edge(ids[1])
	var pa := Vector2(doc.vertices.get_pos(e.a))
	var pb := Vector2(doc.vertices.get_pos(e.b))
	var before := e.sample(pa, pb, 16)
	TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.CUBIC)
	var after := e.sample(pa, pb, 16)
	for i in before.size():
		assert_lt(before[i].distance_to(after[i]), 0.0001)


func test_set_edges_curve_kind_skips_dangling_ids() -> void:
	var doc := AssetDocument.new()
	var ids: Array[int] = [999]
	assert_eq(TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD), 0)


func test_common_curve_kind_returns_the_shared_kind() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_eq(TopologyOps.common_curve_kind(doc, ids), EdgeData.CurveKind.QUAD)


func test_common_curve_kind_is_minus_one_for_mixed_and_empty() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	assert_eq(TopologyOps.common_curve_kind(doc, ids), -1)
	var none: Array[int] = []
	assert_eq(TopologyOps.common_curve_kind(doc, none), -1)


func test_any_edge_of_other_kind_gates_the_undo_snapshot() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	assert_true(TopologyOps.any_edge_of_other_kind(doc, ids, EdgeData.CurveKind.QUAD))
	TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_false(TopologyOps.any_edge_of_other_kind(doc, ids, EdgeData.CurveKind.QUAD))
	var none: Array[int] = []
	assert_false(TopologyOps.any_edge_of_other_kind(doc, none, EdgeData.CurveKind.QUAD))


## --- mirror_edge_curve_slots (the Curve panel's "Mirror Ends" action) ----------------------------

func test_mirror_edge_curve_slots_only_touches_cubic_edges() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	# The fixture is STRAIGHT / QUAD / CUBIC, so only the one cubic can be mirrored.
	assert_eq(TopologyOps.mirror_edge_curve_slots(doc, ids, 0), 1)
	var cubic := doc.edges.get_edge(ids[2])
	assert_eq(cubic.cp2, Vector2(-2, 4))  # mirrored from cp1 = (2, 4) across a horizontal chord


func test_mirror_edge_curve_slots_slot1_copies_the_other_way() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	var cubic := doc.edges.get_edge(ids[2])
	cubic.cp2 = Vector2(-3, 5)
	assert_eq(TopologyOps.mirror_edge_curve_slots(doc, ids, 1), 1)
	assert_eq(cubic.cp1, Vector2(3, 5))


func test_any_edge_of_kind_gates_the_mirror_undo_snapshot() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	assert_true(TopologyOps.any_edge_of_kind(doc, ids, EdgeData.CurveKind.CUBIC))
	TopologyOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_false(TopologyOps.any_edge_of_kind(doc, ids, EdgeData.CurveKind.CUBIC))
	var none: Array[int] = []
	assert_false(TopologyOps.any_edge_of_kind(doc, none, EdgeData.CurveKind.CUBIC))


## --- Layer z-order (the Layer-mode canvas right-click menu) --------------------------------------

func test_bring_layer_to_front_and_send_to_back() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var mid := doc.layers.add()
	var top := doc.layers.add()
	assert_true(TopologyOps.bring_layer_to_front(doc, bottom))
	assert_eq(doc.layers.order(), [mid, top, bottom])
	assert_true(TopologyOps.send_layer_to_back(doc, bottom))
	assert_eq(doc.layers.order(), [bottom, mid, top])


func test_bring_layer_forward_moves_exactly_one_step() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add()
	var c := doc.layers.add()
	assert_true(TopologyOps.bring_layer_forward(doc, a))
	assert_eq(doc.layers.order(), [b, a, c])
	assert_true(TopologyOps.send_layer_backward(doc, a))
	assert_eq(doc.layers.order(), [a, b, c])


func test_layer_order_op_at_the_end_reports_no_change() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add()
	assert_false(TopologyOps.bring_layer_forward(doc, b))  # already top-most
	assert_false(TopologyOps.send_layer_backward(doc, a))  # already bottom-most
	assert_false(TopologyOps.bring_layer_to_front(doc, 999))  # unknown layer
	assert_eq(doc.layers.order(), [a, b])


## LayerStore.reorder is family-aware, so these ops inherit it: a top-level layer carries its
## sub-layer block along, and a sub-layer can never leave its own parent's block.
func test_layer_order_ops_keep_sub_layer_families_intact() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(parent, "Group")
	var other := doc.layers.add()
	assert_eq(doc.layers.order(), [parent, sub, other])
	assert_true(TopologyOps.bring_layer_to_front(doc, parent))
	assert_eq(doc.layers.order(), [other, parent, sub])  # the family moved as one unit
	assert_false(TopologyOps.bring_layer_forward(doc, sub))  # can't leave the family block
	assert_eq(doc.layers.order(), [other, parent, sub])


# --- merge_vertices ---------------------------------------------------------
# Previously untested. It is the one place that rewrites an existing edge's endpoints, so it is also
# the one place that can strand EdgeStore's endpoint-pair index behind find_between -- hence the
# set_endpoints routing, pinned here.

## Two squares sharing no topology, with one corner of each at the same spot: merging that pair
## welds them into a single vertex that both shapes' loops now reference.
func test_merge_vertices_welds_two_coincident_corners() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(8, 4), 2, layer, Color.BLUE)
	var va := int(doc.faces.get_face(a).loop[0])
	var vb := int(doc.faces.get_face(b).loop[0])
	var before := doc.vertices.size()
	TopologyOps.merge_vertices(doc, [va, vb] as Array[int])
	assert_eq(doc.vertices.size(), before - 1)
	assert_false(doc.vertices.has(vb))
	assert_true(doc.vertices.has(va))


## The regression that matters for the find_between index: every edge that had `vb` as an endpoint
## must be findable under its NEW pair afterwards, and never under the old one.
func test_merge_vertices_keeps_find_between_consistent() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(9, 4), 2, layer, Color.BLUE)
	var va := int(doc.faces.get_face(a).loop[0])
	var loop_b := doc.faces.get_face(b).loop
	var vb := int(loop_b[0])
	var vb_next := int(loop_b[1])
	assert_ne(doc.edges.find_between(vb, vb_next), -1)
	TopologyOps.merge_vertices(doc, [va, vb] as Array[int])
	assert_eq(doc.edges.find_between(vb, vb_next), -1)     # the dead endpoint is gone from the index
	assert_ne(doc.edges.find_between(va, vb_next), -1)     # ...and the survivor's pair resolves
	# Nothing left in the store may still claim a merged-away endpoint.
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(e.a, vb)
		assert_ne(e.b, vb)
		assert_eq(doc.edges.find_between(e.a, e.b) != -1, true)


## A merge that would collapse an edge to zero length (both endpoints merged into one) drops it
## rather than leaving a degenerate edge behind -- and the index drops it too.
func test_merge_vertices_drops_edges_that_collapse() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var v0 := int(loop[0])
	var v1 := int(loop[1])
	var before := doc.edges.size()
	TopologyOps.merge_vertices(doc, [v0, v1] as Array[int])
	assert_lt(doc.edges.size(), before)
	# every surviving edge still resolves through the index
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(doc.edges.find_between(e.a, e.b), -1)


# --- batched border/hole sweeps (the Layers panel's replacement for per-shape find_border/find_holes) ---

func test_borders_by_parent_matches_find_border_for_every_shape() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, base, Color.BLUE)
	var border_a := TopologyOps.add_border(doc, a)
	var by_parent := TopologyOps.borders_by_parent(doc)
	assert_eq(int(by_parent.get(a, -1)), border_a)
	assert_eq(int(by_parent.get(a, -1)), TopologyOps.find_border(doc, a))
	assert_eq(int(by_parent.get(b, -1)), TopologyOps.find_border(doc, b))  # both -1: b has none


func test_holes_by_parent_matches_find_holes_and_is_structural() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 8, base, Color.RED)
	var hole := TopologyOps.add_hole(doc, fid)
	assert_true(hole != -1)
	assert_eq(TopologyOps.holes_by_parent(doc).get(fid, []), TopologyOps.find_holes(doc, fid))
	# Recoloring a hole opaque stops it CUTTING but it is still structurally a hole -- it keeps its
	# own Layers-panel row, which is exactly why the panel uses this sweep and not the cutting one.
	doc.faces.set_fill(hole, Color.GREEN)
	assert_eq(TopologyOps.holes_by_parent(doc).get(fid, []), [hole])
	assert_false(TopologyOps.cutting_holes_by_parent(doc).has(fid))


func test_holes_by_parent_empty_for_a_document_with_none() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	assert_true(TopologyOps.holes_by_parent(doc).is_empty())
	assert_true(TopologyOps.borders_by_parent(doc).is_empty())


## signed_area was promoted from private (_signed_area) to public for GridFilter -- the same
## promotion SvgFlatten.signed_area got for SvgFilter's sake. Guards the shoelace maths itself, plus
## that the promotion didn't silently change its own two in-file callers (_inset_loop's winding
## check, enclosing_loop's smallest-containing-loop area comparison).
func test_signed_area_shoelace_of_a_known_square() -> void:
	var square := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	assert_true(is_equal_approx(absf(TopologyOps.signed_area(square)), 16.0))


func test_signed_area_sign_flips_with_winding() -> void:
	var ccw := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var cw := PackedVector2Array([Vector2(0, 0), Vector2(0, 4), Vector2(4, 4), Vector2(4, 0)])
	assert_true(TopologyOps.signed_area(ccw) * TopologyOps.signed_area(cw) < 0.0)


# --- split_face / split_candidate_face --------------------------------------
# default_shape_corners' square loop is [0,1,2,3] in winding order, so indices 0/2 (and 1/3) are the
# only non-adjacent pair -- 0/1, 1/2, 2/3 and the wraparound 3/0 are all adjacent and must refuse.

func test_split_face_cuts_a_square_into_two_triangles() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var before_vertices := doc.vertices.size()
	var nfid := TopologyOps.split_face(doc, fid, a, b)
	assert_ne(nfid, -1)
	# The new half gets its OWN coincident pair of vertices, never `a`/`b` themselves -- the two
	# halves must share no vertex/edge at all (see split_face's own doc comment).
	assert_eq(doc.vertices.size(), before_vertices + 2)
	assert_ne(doc.edges.find_between(a, b), -1)  # the kept half's own original chord
	assert_eq(doc.faces.get_face(fid).loop.size(), 3)
	assert_eq(doc.faces.get_face(nfid).loop.size(), 3)
	assert_true(doc.faces.get_face(fid).has_vertex(a))
	assert_true(doc.faces.get_face(fid).has_vertex(b))
	assert_false(doc.faces.get_face(nfid).has_vertex(a))
	assert_false(doc.faces.get_face(nfid).has_vertex(b))
	# The new half's own chord is a distinct edge at the exact same 2 positions as a/b.
	var new_positions: Array[Vector2] = []
	for v in doc.faces.get_face(nfid).loop:
		new_positions.append(doc.vertices.get_pos(int(v)))
	assert_has(new_positions, doc.vertices.get_pos(a))
	assert_has(new_positions, doc.vertices.get_pos(b))


func test_split_face_refuses_adjacent_vertices() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var before_edges := doc.edges.size()
	var before_faces := doc.faces.size()
	assert_eq(TopologyOps.split_face(doc, fid, int(loop[0]), int(loop[1])), -1)  # adjacent
	assert_eq(TopologyOps.split_face(doc, fid, int(loop[3]), int(loop[0])), -1)  # adjacent (wraparound)
	assert_eq(doc.edges.size(), before_edges)
	assert_eq(doc.faces.size(), before_faces)


func test_split_face_refuses_a_triangle() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_polygon_shape(doc,
			[Vector2i(0, 0), Vector2i(4, 0), Vector2i(2, 4)] as Array[Vector2i], layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	assert_eq(TopologyOps.split_face(doc, fid, int(loop[0]), int(loop[2])), -1)


func test_split_face_refuses_when_a_vertex_is_not_on_the_face() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, layer, Color.BLUE)
	var a := int(doc.faces.get_face(fid).loop[0])
	var stray := int(doc.faces.get_face(other).loop[0])
	assert_eq(TopologyOps.split_face(doc, fid, a, stray), -1)


func test_split_face_refuses_a_border_face() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var loop := doc.faces.get_face(border_id).loop
	assert_eq(TopologyOps.split_face(doc, border_id, int(loop[0]), int(loop[2])), -1)


func test_split_face_refuses_a_shape_component_master_and_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var master := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var master_loop := doc.faces.get_face(master).loop
	assert_eq(TopologyOps.split_face(doc, master, int(master_loop[0]), int(master_loop[2])), -1)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)
	var instance_loop := doc.faces.get_face(instance_id).loop
	assert_eq(TopologyOps.split_face(doc, instance_id, int(instance_loop[0]), int(instance_loop[2])), -1)


func test_split_face_carries_fill_gradient_pattern_and_layer_but_not_name_or_side_tags() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_name(fid, "Shield")
	doc.faces.set_side(fid, "left")
	var grad := FaceGradient.new()
	doc.faces.set_gradient(fid, grad)
	doc.faces.set_pattern(fid, 7)
	doc.faces.set_tint_target(fid, true)
	var loop := doc.faces.get_face(fid).loop
	var nfid := TopologyOps.split_face(doc, fid, int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_true(nf.gradient != null)
	assert_false(is_same(nf.gradient, doc.faces.get_face(fid).gradient))  # cloned, not shared
	assert_eq(nf.pattern_recipe, 7)
	assert_eq(nf.tint_target, true)
	assert_eq(nf.layer, layer)
	assert_eq(nf.name, "")       # not carried -- would collide under the parent-name pattern
	assert_eq(nf.side, "")       # not carried
	assert_eq(doc.faces.get_face(fid).name, "Shield")  # original half keeps its own identity untouched


func test_split_face_carries_the_whole_painted_stroke() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_stroke(fid, 1.5, Color.BLUE, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)
	var loop := doc.faces.get_face(fid).loop
	var nfid := TopologyOps.split_face(doc, fid, int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.stroke_width, 1.5)
	assert_eq(nf.stroke_color, Color.BLUE)
	assert_eq(nf.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(nf.stroke_join, FaceData.StrokeJoin.ROUND)


func test_split_face_places_new_half_directly_behind_the_original() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var nfid := TopologyOps.split_face(doc, fid, int(loop[0]), int(loop[2]))
	var order := doc.faces.ids()
	assert_eq(order[order.find(fid) - 1], nfid)


func test_split_face_on_a_hole_yields_two_holes_of_the_same_parent() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 8, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var loop := doc.faces.get_face(hole_id).loop
	var nfid := TopologyOps.split_face(doc, hole_id, int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	assert_eq(doc.faces.get_face(hole_id).hole_of, fid)
	assert_eq(doc.faces.get_face(nfid).hole_of, fid)


## Index integrity: every surviving edge resolves through find_between, and using_vertex reports
## both new faces for the chord's shared endpoints -- same discipline merge_vertices' own tests hold
## the store to (see test_merge_vertices_keeps_find_between_consistent above).
func test_split_face_keeps_store_indexes_consistent() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var nfid := TopologyOps.split_face(doc, fid, a, b)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(doc.edges.find_between(e.a, e.b), -1)
	# `a`/`b` stay owned by the kept half only -- the new half never references them.
	var using_a := doc.faces.using_vertex(a)
	assert_has(using_a, fid)
	assert_false(using_a.has(nfid))
	var using_b := doc.faces.using_vertex(b)
	assert_has(using_b, fid)
	assert_false(using_b.has(nfid))


## The whole point of Split: the two halves must come out as fully independent shapes -- no shared
## vertex/edge means Shape-mode's click-select (TopologyOps.connected_component, which floods
## through any shared vertex/edge) can never pull one half in while selecting the other.
func test_split_face_halves_do_not_flood_into_each_other() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var nfid := TopologyOps.split_face(doc, fid, a, b)
	var comp_kept: Dictionary = TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	assert_eq(comp_kept["faces"], [fid])
	var comp_new: Dictionary = TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, nfid)
	assert_eq(comp_new["faces"], [nfid])


## Regression: the new half's loop swaps in a fresh pair of vertices for its 2 cut-line corners, but
## its OTHER 2 boundary sides (to the rest of the original loop) must still resolve to real edges --
## if those were left dangling on the OLD (now kept-half-only) vertices instead of rewired
## (_rewire_split_boundary_edge), the stale edge still bridged the two halves' vertex sets together
## in the flood graph even though neither FACE loop shared a vertex, which is exactly what caused
## Shape-mode's click-select to still pull both halves in together.
func test_split_face_new_half_boundary_edges_all_resolve() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var a := int(loop[0])
	var b := int(loop[2])
	var nfid := TopologyOps.split_face(doc, fid, a, b)
	assert_eq(TopologyOps.boundary_edge_ids(doc, nfid).size(), doc.faces.get_face(nfid).loop.size())
	assert_eq(TopologyOps.boundary_edge_ids(doc, fid).size(), doc.faces.get_face(fid).loop.size())
	# And no edge anywhere still runs between a vertex of one half and a vertex of the other.
	var kept_verts: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(fid).loop:
		kept_verts[int(v)] = true
	var new_verts: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(nfid).loop:
		new_verts[int(v)] = true
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		var a_in_kept := kept_verts.has(e.a)
		var b_in_kept := kept_verts.has(e.b)
		var a_in_new := new_verts.has(e.a)
		var b_in_new := new_verts.has(e.b)
		assert_false((a_in_kept and b_in_new) or (a_in_new and b_in_kept))


## Regression for the OTHER branch of _rewire_split_boundary_edge: when a to-be-rewired boundary
## edge is also claimed by a genuinely different, unrelated face (two shapes explicitly glued
## together via a shared vertex/edge -- rare, but legal topology), that original edge must be left
## completely alone (the neighbor still needs it exactly as it was) and a fresh, separate edge
## minted for the new half instead of repointing the shared one out from under the neighbor.
func test_split_face_boundary_edge_shared_with_another_face_is_not_repointed() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var v0 := int(loop[0])
	var v2 := int(loop[2])
	var v3 := int(loop[3])
	# A second shape explicitly glued to fid along edge (v2, v3) -- shares that edge, nothing else.
	var x := doc.vertices.add(doc.vertices.get_pos(v2) + Vector2(4, 0))
	var y := doc.vertices.add(doc.vertices.get_pos(v3) + Vector2(4, 0))
	var neighbor := doc.faces.add(PackedInt32Array([v2, x, y, v3]), layer, Color.BLUE)
	TopologyOps.connect_vertices(doc, v2, x, layer)
	TopologyOps.connect_vertices(doc, x, y, layer)
	TopologyOps.connect_vertices(doc, y, v3, layer)
	var shared_eid := doc.edges.find_between(v2, v3)  # already exists from add_default_shape
	assert_ne(shared_eid, -1)
	var nfid := TopologyOps.split_face(doc, fid, v0, v2)
	assert_ne(nfid, -1)
	# The original shared edge is untouched, still connecting v2/v3, so the neighbor's own loop
	# still resolves in full.
	assert_true(doc.edges.has(shared_eid))
	var se := doc.edges.get_edge(shared_eid)
	assert_true((se.a == v2 and se.b == v3) or (se.a == v3 and se.b == v2))
	assert_eq(TopologyOps.boundary_edge_ids(doc, neighbor).size(), 4)
	# The new half got its OWN separate edge to v3, using its own fresh copy of v2.
	var v2copy := int(doc.faces.get_face(nfid).loop[0])
	assert_ne(v2copy, v2)
	var new_eid := doc.edges.find_between(v2copy, v3)
	assert_ne(new_eid, -1)
	assert_ne(new_eid, shared_eid)


## Same polyline through space, listed either way round -- which endpoint an edge calls `a` may
## legitimately flip, but the curve it draws must not move.
func _same_polyline(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	if a.size() != b.size():
		return false
	var forward := true
	var backward := true
	var n := a.size()
	for i in n:
		if a[i].distance_to(b[i]) > 0.001:
			forward = false
		if a[i].distance_to(b[n - 1 - i]) > 0.001:
			backward = false
	return forward or backward


## Regression: _rewire_split_boundary_edge's repoint branch must preserve the edge's own a/b
## ORIENTATION. A CUBIC edge anchors cp1 to endpoint `a` and cp2 to endpoint `b` (see EdgeData's
## class doc), so forcing `a` = the new vertex when the stored edge ran the other way round
## (`a` = the untouched neighbor) silently re-anchors both handles to the opposite ends and the bow
## comes out garbled. The sibling branch of that same function already handles this, via
## _copy_edge_curve's own `flip`.
func test_split_face_repointed_boundary_edge_keeps_its_curve_geometry() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	var v0 := int(loop[0])
	var v2 := int(loop[2])
	var v3 := int(loop[3])
	# The (v2, v3) side, stored BACKWARDS relative to the (old_v = v2, keep_v = v3) order the rewire
	# walks it in, and bowed with deliberately asymmetric handles so a swap is detectable.
	var eid := doc.edges.find_between(v2, v3)
	assert_ne(eid, -1)
	doc.edges.set_endpoints(eid, v3, v2)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, 1)
	e.cp2 = Vector2(0, 6)
	var before := e.sample(doc.vertices.get_pos(v3), doc.vertices.get_pos(v2), 8)

	var nfid := TopologyOps.split_face(doc, fid, v0, v2)
	assert_ne(nfid, -1)
	var v2copy := int(doc.faces.get_face(nfid).loop[0])  # the new half's stand-in for v2
	assert_eq(doc.vertices.get_pos(v2copy), doc.vertices.get_pos(v2))
	var new_eid := doc.edges.find_between(v2copy, v3)
	assert_ne(new_eid, -1)
	var ne := doc.edges.get_edge(new_eid)
	var after := ne.sample(doc.vertices.get_pos(ne.a), doc.vertices.get_pos(ne.b), 8)
	assert_true(_same_polyline(before, after), "the rewired boundary edge's curve changed shape")


func test_split_candidate_face_picks_the_topmost_of_two_stacked_valid_faces() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var bottom := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var bottom_loop := doc.faces.get_face(bottom).loop
	var a := int(bottom_loop[0])
	var b := int(bottom_loop[2])
	# A second face sharing `a`/`b` themselves (not just their positions), with 2 fresh corners of
	# its own -- doc.faces.add's own loop array, so it lands after `bottom` in paint order (ids()).
	var c := doc.vertices.add(doc.vertices.get_pos(bottom_loop[1]) + Vector2(1, -1))
	var d := doc.vertices.add(doc.vertices.get_pos(bottom_loop[3]) + Vector2(-1, 1))
	var top := doc.faces.add(PackedInt32Array([a, c, b, d]), layer, Color.BLUE)
	assert_eq(TopologyOps.split_candidate_face(doc, a, b), top)  # last in paint order wins


func test_split_candidate_face_returns_minus_one_when_no_legal_cut_exists() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var loop := doc.faces.get_face(fid).loop
	assert_eq(TopologyOps.split_candidate_face(doc, int(loop[0]), int(loop[1])), -1)  # adjacent
	assert_eq(TopologyOps.split_candidate_face(doc, -1, int(loop[0])), -1)
	assert_eq(TopologyOps.split_candidate_face(doc, int(loop[0]), int(loop[0])), -1)


# --- hull_faces / hull_candidate_faces ---------------------------------------

func test_hull_candidate_faces_excludes_border_hole_component_master_and_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, layer, Color.BLUE)
	var border_id := TopologyOps.add_border(doc, a)
	var hole_owner := TopologyOps.add_default_shape(doc, Vector2i(8, 40), 8, layer, Color.GREEN)
	var hole_id := TopologyOps.add_hole(doc, hole_owner)
	var master := TopologyOps.add_default_shape(doc, Vector2i(60, 8), 4, layer, Color.YELLOW)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)

	assert_eq(TopologyOps.hull_candidate_faces(doc, [a, b]).size(), 2)  # baseline, both legal
	assert_true(TopologyOps.hull_candidate_faces(doc, [a, border_id]).is_empty())
	assert_true(TopologyOps.hull_candidate_faces(doc, [hole_owner, hole_id]).is_empty())
	assert_true(TopologyOps.hull_candidate_faces(doc, [a, master]).is_empty())
	assert_true(TopologyOps.hull_candidate_faces(doc, [a, instance_id]).is_empty())
	assert_true(TopologyOps.hull_candidate_faces(doc, [a]).is_empty())  # only 1 legal survivor


## Unlike hull_candidate_faces, a Border/Hole is a legal Stroke target (both are ordinary faces
## whose own boundary is fine to stroke) and so is a Shape Component MASTER (its stroke propagates
## to instances) -- only a Component INSTANCE is refused, since its whole paint is overwritten from
## its master on every end_change() and a stroke set directly on it would be silently reverted.
func test_stroke_candidate_faces_refuses_only_an_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, a)
	var hole_owner := TopologyOps.add_default_shape(doc, Vector2i(8, 40), 8, layer, Color.GREEN)
	var hole_id := TopologyOps.add_hole(doc, hole_owner)
	var master := TopologyOps.add_default_shape(doc, Vector2i(60, 8), 4, layer, Color.YELLOW)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)

	assert_eq(TopologyOps.stroke_candidate_faces(doc, [a]), [a])
	assert_eq(TopologyOps.stroke_candidate_faces(doc, [border_id]), [border_id])
	assert_eq(TopologyOps.stroke_candidate_faces(doc, [hole_id]), [hole_id])
	assert_eq(TopologyOps.stroke_candidate_faces(doc, [master]), [master])
	assert_true(TopologyOps.stroke_candidate_faces(doc, [instance_id]).is_empty())
	assert_eq(TopologyOps.stroke_candidate_faces(doc, [a, instance_id]), [a])


func test_hull_faces_wraps_three_triangles_into_one_convex_face_and_deletes_the_originals() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var t1 := TopologyOps.add_polygon_shape(doc,
		[Vector2i(0, 0), Vector2i(6, 0), Vector2i(3, -8)], layer, Color.RED)
	var t2 := TopologyOps.add_polygon_shape(doc,
		[Vector2i(20, 0), Vector2i(26, 0), Vector2i(23, -8)], layer, Color.RED)
	var t3 := TopologyOps.add_polygon_shape(doc,
		[Vector2i(10, 12), Vector2i(16, 12), Vector2i(13, 20)], layer, Color.RED)
	var all_pts := PackedVector2Array()
	for fid in [t1, t2, t3]:
		for v in doc.faces.get_face(fid).loop:
			all_pts.append(Vector2(doc.vertices.get_pos(int(v))))
	var expected := Geometry2D.convex_hull(all_pts)
	if expected.size() > 1 and expected[0] == expected[expected.size() - 1]:
		expected.remove_at(expected.size() - 1)

	var nfid := TopologyOps.hull_faces(doc, [t1, t2, t3])
	assert_ne(nfid, -1)
	assert_null(doc.faces.get_face(t1))
	assert_null(doc.faces.get_face(t2))
	assert_null(doc.faces.get_face(t3))
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.loop.size(), expected.size())
	var new_positions: Array[Vector2] = []
	for v in nf.loop:
		new_positions.append(Vector2(doc.vertices.get_pos(int(v))))
	for p in expected:
		assert_true(new_positions.has(p))


func test_hull_faces_preserves_outward_bows_between_two_circles_but_bridges_stay_straight() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var half := 4
	var f1 := TopologyOps.add_polygon_shape(doc,
		ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, 0, Vector2i(0, 0), half),
		layer, Color.GREEN, ShapeTypes.circle_edge_curves(half))
	var f2 := TopologyOps.add_polygon_shape(doc,
		ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, 0, Vector2i(20, 0), half),
		layer, Color.GREEN, ShapeTypes.circle_edge_curves(half))

	var nfid := TopologyOps.hull_faces(doc, [f1, f2])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	# Both circles inner cardinal corner (facing the other circle) sits inside the straight
	# top/bottom bridge lines and is swallowed -- a hexagon, not an octagon.
	assert_eq(nf.loop.size(), 6)
	var curved := 0
	var straight := 0
	for eid in TopologyOps.boundary_edge_ids(doc, nfid):
		if doc.edges.get_edge(eid).is_curved():
			curved += 1
		else:
			straight += 1
	assert_eq(curved, 4)   # both round caps survive -- 2 surviving arcs per circle
	assert_eq(straight, 2)  # the top and bottom bridges between the two circles


func test_hull_faces_clips_an_inward_bow_to_a_straight_chord() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var loop := doc.faces.get_face(a).loop
	# The bottom-right -> bottom-left edge (loop indices 2 -> 3, default_shape_corners own square
	# winding) bowed INWARD, toward the shapes own center -- the opposite of an outward bulge.
	var bl := int(loop[2])
	var br := int(loop[3])
	var eid := doc.edges.find_between(bl, br)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -3)  # offset from the chord midpoint back toward (0, 0)
	var far := TopologyOps.add_default_shape(doc, Vector2i(30, 0), 1, layer, Color.BLUE)

	var pos_bl := doc.vertices.get_pos(bl)
	var pos_br := doc.vertices.get_pos(br)
	var nfid := TopologyOps.hull_faces(doc, [a, far])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	var new_bl := -1
	var new_br := -1
	for v in nf.loop:
		if doc.vertices.get_pos(int(v)) == pos_bl:
			new_bl = int(v)
		elif doc.vertices.get_pos(int(v)) == pos_br:
			new_br = int(v)
	assert_ne(new_bl, -1)
	assert_ne(new_br, -1)
	var new_eid := doc.edges.find_between(new_bl, new_br)
	assert_ne(new_eid, -1)
	assert_false(doc.edges.get_edge(new_eid).is_curved())  # inward bow was NOT copied


func test_hull_faces_inherits_fill_gradient_and_layer_from_the_frontmost_shape_only() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	doc.faces.set_name(back, "Back")
	doc.faces.set_side(back, "left")
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	doc.faces.set_name(front, "Front")
	doc.faces.set_side(front, "right")
	var grad := FaceGradient.new()
	doc.faces.set_gradient(front, grad)

	var nfid := TopologyOps.hull_faces(doc, [back, front])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.fill, Color.BLUE)  # front (later id, paint-order last) wins, not back
	assert_eq(nf.layer, layer)
	assert_true(nf.gradient != null)
	assert_false(is_same(nf.gradient, grad))  # cloned, not shared
	assert_eq(nf.name, "")  # never inherited from either shape
	assert_eq(nf.side, "")


func test_hull_faces_inherits_the_stroke_from_the_frontmost_shape_only() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	doc.faces.set_stroke(back, 1.0, Color.GREEN, FaceData.StrokeAlign.INSIDE, FaceData.StrokeJoin.MITER)
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	doc.faces.set_stroke(front, 2.0, Color.YELLOW, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)

	var nfid := TopologyOps.hull_faces(doc, [back, front])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.stroke_width, 2.0)  # front's, not back's
	assert_eq(nf.stroke_color, Color.YELLOW)
	assert_eq(nf.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(nf.stroke_join, FaceData.StrokeJoin.ROUND)


func test_hull_faces_places_the_new_face_where_the_frontmost_candidate_used_to_sit() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var above := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)  # not a candidate

	var nfid := TopologyOps.hull_faces(doc, [back, front])
	assert_ne(nfid, -1)
	var order := doc.faces.ids()
	assert_eq(order[order.find(above) - 1], nfid)


func test_hull_faces_deletes_a_candidates_border_and_hole_along_with_it() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var bordered := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, bordered)
	var holed := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 8, layer, Color.BLUE)
	var hole_id := TopologyOps.add_hole(doc, holed)
	var other := TopologyOps.add_default_shape(doc, Vector2i(60, 0), 4, layer, Color.GREEN)

	var nfid := TopologyOps.hull_faces(doc, [bordered, holed, other])
	assert_ne(nfid, -1)
	assert_null(doc.faces.get_face(bordered))
	assert_null(doc.faces.get_face(border_id))
	assert_null(doc.faces.get_face(holed))
	assert_null(doc.faces.get_face(hole_id))
	assert_null(doc.faces.get_face(other))


func test_hull_faces_returns_minus_one_and_mutates_nothing_when_all_points_are_collinear() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_polygon_shape(doc,
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)], layer, Color.RED)
	var b := TopologyOps.add_polygon_shape(doc,
		[Vector2i(5, 0), Vector2i(6, 0), Vector2i(7, 0)], layer, Color.RED)
	var face_count_before := doc.faces.size()
	var vertex_count_before := doc.vertices.size()

	assert_eq(TopologyOps.hull_faces(doc, [a, b]), -1)
	assert_not_null(doc.faces.get_face(a))
	assert_not_null(doc.faces.get_face(b))
	assert_eq(doc.faces.size(), face_count_before)
	assert_eq(doc.vertices.size(), vertex_count_before)


func test_hull_faces_keeps_store_indexes_consistent() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var t1 := TopologyOps.add_polygon_shape(doc,
		[Vector2i(0, 0), Vector2i(6, 0), Vector2i(3, -8)], layer, Color.RED)
	var t2 := TopologyOps.add_polygon_shape(doc,
		[Vector2i(20, 0), Vector2i(26, 0), Vector2i(23, -8)], layer, Color.RED)

	var nfid := TopologyOps.hull_faces(doc, [t1, t2])
	assert_ne(nfid, -1)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(doc.edges.find_between(e.a, e.b), -1)
	var nf := doc.faces.get_face(nfid)
	for v in nf.loop:
		assert_has(doc.faces.using_vertex(int(v)), nfid)


func test_layer_lines_lists_one_row_per_line() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var v3 := doc.vertices.add(Vector2(4, 4))
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), layer)
	var ov1 := doc.vertices.add(Vector2(40, 40))
	var ov2 := doc.vertices.add(Vector2(44, 40))
	doc.edges.add(ov1, ov2, other)
	doc.lines.add(PackedInt32Array([ov1, ov2]), other)  # noise, different layer

	var lines := TopologyOps.layer_lines(doc, layer)
	assert_size(lines, 1)
	assert_eq(lines[0]["line_id"], lid)
	assert_size(lines[0]["edge_ids"], 2)


func test_delete_line_removes_the_line_and_its_exclusive_chain_vertices() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	TopologyOps.delete_line(doc, lid)
	assert_null(doc.lines.get_line(lid))
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))


func test_delete_line_keeps_a_chain_vertex_still_used_by_a_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var shared_vid := int(doc.faces.get_face(fid).loop[0])
	var v2 := doc.vertices.add(Vector2(40, 40))
	doc.edges.add(shared_vid, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([shared_vid, v2]), layer)
	TopologyOps.delete_line(doc, lid)
	assert_null(doc.lines.get_line(lid))
	assert_true(doc.vertices.has(shared_vid))  # still owned by the face
	assert_false(doc.vertices.has(v2))  # exclusively the line's own


func test_delete_line_on_unknown_id_is_a_noop() -> void:
	var doc := AssetDocument.new()
	var before := doc.vertices.size()
	TopologyOps.delete_line(doc, 999)  # must not crash
	assert_eq(doc.vertices.size(), before)


func test_move_line_to_layer_cascades_to_chain_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	var ok := TopologyOps.move_line_to_layer(doc, lid, target)
	assert_true(ok)
	assert_eq(doc.lines.get_line(lid).layer, target)
	assert_eq(doc.edges.get_edge(eid).layer, target)


func test_move_line_to_layer_noop_when_already_on_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(0, 0))
	var v2 := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(v1, v2, layer)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), layer)
	assert_false(TopologyOps.move_line_to_layer(doc, lid, layer))


## --- Close Path / Open Path (.claude/docs/LINES.md) --------------------------------------------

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
	doc.lines.set_stroke(lid, 2.0, Color.RED, FaceData.StrokeJoin.ROUND, LineData.LineCap.ROUND)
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
	assert_true(f.has_stroke())
	assert_eq(f.stroke_width, 2.0)
	assert_eq(f.stroke_color, Color.RED)
	assert_eq(f.stroke_align, FaceData.StrokeAlign.CENTER)
	assert_eq(f.stroke_join, FaceData.StrokeJoin.ROUND)


func test_open_face_candidate_refuses_border_hole_and_shared_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 5, layer, Color.RED)
	var eid := TopologyOps.boundary_edge_ids(doc, fid)[0]
	assert_true(TopologyOps.open_face_candidate(doc, fid, eid))

	var border_id := TopologyOps.add_border(doc, fid)
	var border_eid := TopologyOps.boundary_edge_ids(doc, border_id)[0]
	assert_false(TopologyOps.open_face_candidate(doc, border_id, border_eid))

	var hole_id := TopologyOps.add_hole(doc, fid)
	var hole_eid := TopologyOps.boundary_edge_ids(doc, hole_id)[0]
	assert_false(TopologyOps.open_face_candidate(doc, hole_id, hole_eid))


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
	doc.faces.set_stroke(fid, 1.5, Color.GREEN, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.BEVEL)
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
	assert_true(l.has_stroke())
	assert_eq(l.stroke_width, 1.5)
	assert_eq(l.stroke_color, Color.GREEN)
	assert_eq(l.stroke_join, FaceData.StrokeJoin.BEVEL)
	assert_eq(l.stroke_cap, LineData.LineCap.BUTT)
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
	doc.lines.set_stroke(lid, 3.0, Color.YELLOW, FaceData.StrokeJoin.MITER, LineData.LineCap.SQUARE)

	var fid := TopologyOps.close_line(doc, lid)
	assert_ne(fid, -1)
	var f := doc.faces.get_face(fid)
	var wrap_eid := doc.edges.find_between(v3, v1)

	var reopened_lid := TopologyOps.open_face(doc, fid, wrap_eid)
	assert_ne(reopened_lid, -1)
	var l := doc.lines.get_line(reopened_lid)
	assert_eq(l.stroke_width, 3.0)
	assert_eq(l.stroke_color, Color.YELLOW)
	assert_eq(l.stroke_join, FaceData.StrokeJoin.MITER)
	assert_eq(l.stroke_cap, LineData.LineCap.BUTT)  # cap was never part of the face's own stroke -- defaults BUTT again


# --- layer_faces --------------------------------------------------------------

func test_layer_faces_folds_direct_sub_layers() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(top, "Sub")
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, top, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, sub, Color.BLUE)
	var faces := TopologyOps.layer_faces(doc, top)
	assert_true(faces.has(f1))
	assert_true(faces.has(f2))


func test_layer_faces_includes_borders_and_holes() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, top, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	var hole_id := TopologyOps.add_hole(doc, fid)
	var faces := TopologyOps.layer_faces(doc, top)
	assert_true(faces.has(border_id))
	assert_true(faces.has(hole_id))


# --- full-path name uniqueness (see .claude/docs/NAME_UNIQUENESS.md) ---------------------------

func test_unique_child_name_returns_base_when_free() -> void:
	assert_eq(TopologyOps.unique_child_name(PackedStringArray(), "Wing"), "Wing")


func test_unique_child_name_suffixes_on_collision() -> void:
	var taken := PackedStringArray(["Wing"])
	assert_eq(TopologyOps.unique_child_name(taken, "Wing"), "Wing_2")


func test_unique_child_name_fills_gap_rather_than_always_incrementing_past_highest() -> void:
	var taken := PackedStringArray(["Wing", "Wing_2", "Wing_4"])
	assert_eq(TopologyOps.unique_child_name(taken, "Wing"), "Wing_3")


func test_dedupe_layer_sibling_name_suffixes_matching_untagged_sibling() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.rename(a, "ear")
	var b := doc.layers.add("ear")
	var fixed := TopologyOps.dedupe_layer_sibling_name(doc, -1, b, doc.layers.get_layer(b).name)
	assert_eq(fixed, "ear_2")


func test_dedupe_layer_sibling_name_ignores_differently_tagged_sibling() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.rename(a, "eye")
	doc.layers.set_side(a, "left")
	var b := doc.layers.add("eye")
	doc.layers.set_side(b, "right")
	var fixed := TopologyOps.dedupe_layer_sibling_name(doc, -1, b, doc.layers.get_layer(b).name, "right")
	assert_eq(fixed, "eye")  # distinguished by badge, not text -- the intentional directional pair


func test_dedupe_layer_sibling_name_scopes_sub_layers_to_their_own_parent() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.order()[0]
	doc.layers.rename(top, "head")  # top-level layer named "head" too -- different scope entirely
	var sub := doc.layers.add_sub_layer(top, "head")
	var fixed := TopologyOps.dedupe_layer_sibling_name(doc, top, sub, doc.layers.get_layer(sub).name)
	assert_eq(fixed, "head")  # a sub-layer's siblings are the parent's OTHER children, not the parent itself


func test_dedupe_shape_sibling_name_suffixes_matching_sibling_in_same_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(5, 0), 2, layer, Color.RED)
	doc.faces.get_face(a).name = "Wing"
	var fixed := TopologyOps.dedupe_shape_sibling_name(doc, layer, b, "Wing")
	assert_eq(fixed, "Wing_2")


func test_dedupe_shape_sibling_name_skips_parent_name_pattern_sibling() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(5, 0), 2, layer, Color.RED)
	doc.faces.set_side(a, "left")
	doc.faces.set_use_parent_name(a, true)
	doc.faces.get_face(a).name = "Wing"
	var fixed := TopologyOps.dedupe_shape_sibling_name(doc, layer, b, "Wing")
	assert_eq(fixed, "Wing")


func test_dedupe_shape_sibling_name_skips_border_and_hole_faces() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, layer, Color.RED)
	var border_id := TopologyOps.add_border(doc, fid)
	doc.faces.get_face(border_id).name = "Wing"
	var other := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 2, layer, Color.RED)
	var fixed := TopologyOps.dedupe_shape_sibling_name(doc, layer, other, "Wing")
	assert_eq(fixed, "Wing")  # a Border's own name never participates


func test_dedupe_hole_sibling_name_leaves_first_hole_blank() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var hole_id := TopologyOps.add_hole(doc, fid)
	assert_eq(doc.faces.get_face(hole_id).name, "")


func test_dedupe_hole_sibling_name_suffixes_second_unnamed_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	TopologyOps.add_hole(doc, fid)
	var second := TopologyOps.add_hole(doc, fid)
	assert_eq(doc.faces.get_face(second).name, "hole_2")


func test_duplicate_layer_dedupes_repeated_plain_copy_name() -> void:
	var doc := AssetDocument.new()
	var src := doc.layers.add("Body")
	var d1 := TopologyOps.duplicate_layer(doc, src)
	var d2 := TopologyOps.duplicate_layer(doc, src)
	assert_eq(doc.layers.get_layer(d1).name, "Body copy")
	assert_eq(doc.layers.get_layer(d2).name, "Body copy_2")


## A move can land a shape next to a same-named sibling neither shape's own rename ever saw --
## covered for every place a shape's `.layer` field changes (see .claude/docs/NAME_UNIQUENESS.md's
## "_dedupe_shape_name_after_layer_change" section).

func test_move_shape_to_layer_dedupes_against_a_sibling_already_on_the_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, target, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var moving := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, base, Color.BLUE)
	doc.faces.get_face(moving).name = "Wing"
	TopologyOps.move_shape_to_layer(doc, moving, target)
	assert_eq(doc.faces.get_face(moving).name, "Wing_2")


func test_move_selection_to_layer_dedupes_against_a_sibling_already_on_the_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, target, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var moving := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, base, Color.BLUE)
	doc.faces.get_face(moving).name = "Wing"
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, moving)
	TopologyOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.faces.get_face(moving).name, "Wing_2")


func test_merge_layer_down_dedupes_moved_shapes_against_the_target_layer() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, bottom, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var moving := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, top, Color.BLUE)
	doc.faces.get_face(moving).name = "Wing"
	assert_true(TopologyOps.merge_layer_down(doc, top))
	assert_eq(doc.faces.get_face(moving).name, "Wing_2")


func test_ungroup_dedupes_members_against_the_parent_layer() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.order()[0]
	var resident := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, parent, Color.RED)
	doc.faces.get_face(resident).name = "Wing"
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, parent, Color.BLUE)
	var b := TopologyOps.add_default_shape(doc, Vector2i(14, 8), 2, parent, Color.BLUE)
	doc.faces.get_face(a).name = "Wing"
	var members: Array[int] = [a, b]
	var sub := TopologyOps.create_group(doc, parent, members, "Group")
	assert_eq(doc.faces.get_face(a).name, "Wing")  # no collision inside the fresh, empty sub-layer
	TopologyOps.ungroup(doc, sub)
	assert_eq(doc.faces.get_face(a).layer, parent)
	assert_eq(doc.faces.get_face(a).name, "Wing_2")  # back on `parent`, now collides with `resident` again


func test_move_layer_to_parent_dedupes_against_the_new_parents_children() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	doc.layers.rename(a, "Container")
	var resident_sub := doc.layers.add_sub_layer(a, "ear")
	var b := doc.layers.add("ear")
	assert_true(TopologyOps.move_layer_to_parent(doc, b, a))
	assert_eq(doc.layers.get_layer(b).name, "ear_2")
	assert_eq(doc.layers.get_layer(resident_sub).name, "ear")  # untouched -- only the moved layer is ever renamed



# --- Compound shapes (.claude/docs/COMPOUND_SHAPES.md) ---------------------------------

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
	var rows := TopologyOps.layer_shapes(s["doc"], s["base"])
	assert_eq(rows.size(), 2)
	var row: Dictionary = rows[0] if int(rows[0]["seed_id"]) == s["primary"] else rows[1]
	assert_eq(row["member_ids"], [s["primary"], s["part"]])
	assert_eq((row["edge_ids"] as Array).size(), 8)  # both outlines' boundary edges


func test_compound_lookups() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	assert_eq(TopologyOps.find_parts(doc, s["primary"]), [s["part"]])
	assert_eq(TopologyOps.compound_primary(doc, s["part"]), s["primary"])
	assert_eq(TopologyOps.compound_faces(doc, s["part"]), [s["primary"], s["part"]])
	assert_true(TopologyOps.is_compound_member(doc, s["primary"]))
	assert_false(TopologyOps.is_compound_member(doc, s["other"]))
	assert_eq(TopologyOps.document_counts(doc)["shapes"], 2)


func test_connected_component_floods_across_part_links() -> void:
	var s := _compound()
	var comp := TopologyOps.connected_component(s["doc"], SelectionModel.Kind.FACE, s["part"])
	assert_has_all(comp["faces"], [s["primary"], s["part"]])
	assert_false((comp["faces"] as Array).has(s["other"]))


func test_shape_component_of_a_primary_carries_its_parts_but_a_part_is_just_itself() -> void:
	var s := _compound()
	assert_eq(TopologyOps.shape_component(s["doc"], s["primary"])["faces"], [s["primary"], s["part"]])
	assert_eq(TopologyOps.shape_component(s["doc"], s["part"])["faces"], [s["part"]])


func test_delete_shape_on_the_primary_deletes_every_part_and_their_holes() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var hole := TopologyOps.add_hole(doc, s["part"])
	TopologyOps.delete_shape(doc, s["primary"])
	assert_null(doc.faces.get_face(s["part"]))
	assert_null(doc.faces.get_face(hole))
	assert_not_null(doc.faces.get_face(s["other"]))


func test_hiding_the_primary_hides_every_part() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	TopologyOps.set_shape_hidden(doc, s["primary"], true)
	assert_true(doc.faces.get_face(s["part"]).hidden)
	assert_false(doc.faces.get_face(s["other"]).hidden)


func test_moving_the_primary_moves_every_part_and_their_holes() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var hole := TopologyOps.add_hole(doc, s["part"])
	var target := doc.layers.add("T")
	assert_true(TopologyOps.move_shape_to_layer(doc, s["primary"], target))
	assert_eq(doc.faces.get_face(s["part"]).layer, target)
	assert_eq(doc.faces.get_face(hole).layer, target)


func test_move_selection_carries_the_whole_compound() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("T")
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, s["part"])
	TopologyOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.faces.get_face(s["primary"]).layer, target)
	assert_eq(doc.faces.get_face(s["part"]).layer, target)


func test_duplicate_layer_remaps_part_of_onto_the_copy() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var copy := TopologyOps.duplicate_layer(doc, s["base"])
	var copies := doc.faces.ids_in_layer(copy)
	var parts := TopologyOps.parts_by_primary(doc)
	var copy_primary := -1
	for fid in copies:
		if parts.has(fid):
			copy_primary = fid
	assert_ne(copy_primary, -1)
	assert_true(copies.has(int((parts[copy_primary] as Array)[0])))


func test_split_keeps_both_halves_in_the_compound() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	var loop := doc.faces.get_face(s["primary"]).loop
	var nfid := TopologyOps.split_face(doc, s["primary"], int(loop[0]), int(loop[2]))
	assert_ne(nfid, -1)
	assert_eq(doc.faces.get_face(nfid).part_of, s["primary"])


func test_hull_refuses_compound_members() -> void:
	var s := _compound()
	assert_eq(TopologyOps.hull_candidate_faces(s["doc"], [s["primary"], s["other"]] as Array[int]), [] as Array[int])


func test_reorder_shape_brings_the_parts_along() -> void:
	var s := _compound()  # z order: primary, part, other
	var doc: AssetDocument = s["doc"]
	TopologyOps.reorder_shape(doc, s["base"], s["primary"], s["other"], false)  # compound in front of other
	assert_eq(doc.faces.ids_in_layer(s["base"]), [s["other"], s["primary"], s["part"]])


func test_reordering_a_shape_behind_a_compound_passes_the_whole_block() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	TopologyOps.reorder_shape(doc, s["base"], s["other"], s["primary"], true)  # other behind the compound
	assert_eq(doc.faces.ids_in_layer(s["base"]), [s["other"], s["primary"], s["part"]])
	TopologyOps.reorder_shape(doc, s["base"], s["other"], s["primary"], false)  # ...and back in front
	assert_eq(doc.faces.ids_in_layer(s["base"]), [s["primary"], s["part"], s["other"]])


func test_reorder_shape_lands_exactly_past_a_holed_neighbour() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, layer, Color.GREEN)
	var hole := TopologyOps.add_hole(doc, b)  # sits in front of b -- a non-row face between rows
	TopologyOps.reorder_shape(doc, layer, a, b, false)
	assert_eq(doc.faces.ids_in_layer(layer), [b, hole, a])


# --- Layer Border cascades (.claude/docs/LAYER_BORDERS.md) ---------------------------

func _layer_with_border() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, base, Color.RED)
	doc.layers.get_layer(base).border_width_px = 3.0
	doc.layers.get_layer(base).border_color = Color.YELLOW
	var primary := LayerBorder.apply(doc, base, LayerBorder.plan(doc, base))
	return {"doc": doc, "base": base, "primary": primary}


func test_duplicate_layer_carries_the_border_flag_parts_and_recipe() -> void:
	var s := _layer_with_border()
	var doc: AssetDocument = s["doc"]
	var copy := TopologyOps.duplicate_layer(doc, s["base"])
	assert_eq(LayerBorder.border_faces(doc, copy).size(), 2)
	assert_eq(doc.layers.get_layer(copy).border_width_px, 3.0)
	assert_eq(doc.layers.get_layer(copy).border_color, Color.YELLOW)


func test_moving_the_border_to_another_layer_makes_it_a_plain_compound() -> void:
	var s := _layer_with_border()
	var doc: AssetDocument = s["doc"]
	var target := doc.layers.add("Target")
	assert_true(TopologyOps.move_shape_to_layer(doc, s["primary"], target))
	assert_false(doc.faces.get_face(s["primary"]).layer_border)
	assert_eq(LayerBorder.primary_of(doc, target), -1)
	assert_eq(TopologyOps.find_parts(doc, s["primary"]).size(), 1)  # still one shape, just no longer a border


func test_move_selection_clears_the_border_flag_only_on_a_real_layer_change() -> void:
	var s := _layer_with_border()
	var doc: AssetDocument = s["doc"]
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, s["primary"])
	TopologyOps.move_selection_to_layer(doc, sel, s["base"])  # already there -- still its border
	assert_true(doc.faces.get_face(s["primary"]).layer_border)
	var target := doc.layers.add("Target")
	TopologyOps.move_selection_to_layer(doc, sel, target)
	assert_false(doc.faces.get_face(s["primary"]).layer_border)


func test_merge_layer_down_clears_the_border_flag() -> void:
	var doc := AssetDocument.new()
	var below := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, top, Color.RED)
	var primary := LayerBorder.apply(doc, top, LayerBorder.plan(doc, top))
	assert_true(TopologyOps.merge_layer_down(doc, top))
	assert_false(doc.faces.get_face(primary).layer_border)
	assert_eq(LayerBorder.primary_of(doc, below), -1)


# --- pivot + whole-document completeness (Fit Canvas, .claude/docs/FIT_CANVAS.md) -----------

func test_scale_target_about_an_explicit_pivot() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(4, 4))
	var v2 := doc.vertices.add(Vector2(8, 4))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_true(TopologyOps.scale_target(doc, target, 0.5, Vector2.ZERO))
	assert_eq(doc.vertices.get_pos(v1), Vector2(2, 2))
	assert_eq(doc.vertices.get_pos(v2), Vector2(4, 2))


## A Split mints its second half with fresh vertices, so two DISTINCT vertices routinely share one
## position -- that pair keeps sharing it, which is no weld. Only two different positions landing
## on one 0.1 point is.
func test_can_scale_target_allows_vertices_that_already_share_a_position() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var twin := doc.vertices.add(Vector2(10, 0))
	assert_true(TopologyOps.can_scale_target(doc, {"vertices": [a, b, twin], "edges": [], "faces": []}, 0.5))
	var c := doc.vertices.add(Vector2(0.1, 0))
	assert_false(TopologyOps.can_scale_target(doc, {"vertices": [a, c], "edges": [], "faces": []}, 0.05, Vector2.ZERO))


## Mirror/duplicate leave float noise between logically coincident vertices (a real asset has 26.3
## next to 26.19999) -- that is still ONE position, not a weld.
func test_can_scale_target_treats_float_noise_as_the_same_position() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(26.3, 57.2))
	var noisy := doc.vertices.add(Vector2(26.3, 57.19999))
	assert_true(TopologyOps.can_scale_target(doc, {"vertices": [a, b, noisy], "edges": [], "faces": []}, 0.5))


func test_scale_target_unchecked_skips_only_the_weld_test() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_false(TopologyOps.scale_target(doc, target, 0.05))
	assert_true(TopologyOps.scale_target(doc, target, 0.05, TopologyOps.NO_PIVOT, false))
	assert_false(TopologyOps.scale_target(doc, target, 0.0, TopologyOps.NO_PIVOT, false))
	assert_false(TopologyOps.scale_target(doc, {"vertices": [], "edges": [], "faces": []}, 0.5,
		TopologyOps.NO_PIVOT, false))


func test_scale_whole_document_scales_face_and_line_stroke_widths() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var c := doc.vertices.add(Vector2(10, 10))
	doc.edges.add(a, b, layer)
	doc.edges.add(b, c, layer)
	doc.edges.add(c, a, layer)
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.RED)
	doc.faces.set_stroke(fid, 2.0, Color.BLACK, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var line_id := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.set_stroke_width(line_id, 1.0)
	assert_true(TopologyOps.scale_whole_document(doc, 0.5))
	assert_eq(doc.faces.get_face(fid).stroke_width, 1.0)
	assert_eq(doc.lines.get_line(line_id).stroke_width, 0.5)


func test_scale_whole_document_scales_instance_anchors_and_border_offsets() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var c := doc.vertices.add(Vector2(10, 10))
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.RED)
	var f := doc.faces.get_face(fid)
	f.instance_of = 99  # marks it an instance; the anchor is ABSOLUTE, so it must scale about the pivot
	f.instance_offset = Vector2(10, 20)
	f.border_offsets[a] = Vector2(4, 2)
	doc.layers.get_layer(layer).instance_of = 98
	doc.layers.get_layer(layer).instance_offset = Vector2(8, 8)
	assert_true(TopologyOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(f.instance_offset, Vector2(5, 10))
	assert_eq(f.border_offsets[a], Vector2(2, 1))
	assert_eq(doc.layers.get_layer(layer).instance_offset, Vector2(4, 4))


func test_scale_whole_document_leaves_a_non_instance_anchor_alone() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var fid := doc.faces.add(PackedInt32Array([a, b]), layer, Color.RED)
	doc.faces.get_face(fid).instance_offset = Vector2(10, 20)  # stale value on a non-instance
	assert_true(TopologyOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(doc.faces.get_face(fid).instance_offset, Vector2(10, 20))


func test_scale_whole_document_scales_the_reference_rect_about_the_pivot() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2(0, 0))
	doc.vertices.add(Vector2(10, 0))
	doc.reference.rect = Rect2(4, 4, 8, 8)
	assert_true(TopologyOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(doc.reference.rect, Rect2(2, 2, 4, 4))


func test_scale_whole_document_pivot_keeps_a_tile_period_frame_anchored_at_the_origin() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(32, 32))
	assert_true(TopologyOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(doc.tile_period, 16)
	assert_eq(doc.vertices.get_pos(a), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(b), Vector2(16, 16))


# --- split_edge_exact ---------------------------------------------------------

## A 4x4 square whose top side (v0 -> v1) is a CUBIC, plus a second face welded onto that side.
func _split_fixture(doc: AssetDocument) -> Dictionary:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	var e := doc.edges.get_edge(doc.edges.find_between(ids[0], ids[1]))
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(1, -1.5)
	e.cp2 = Vector2(-1, -1.5)
	var f := doc.faces.add(ids, layer, Color.RED)
	# The neighbour walks the shared side the other way round.
	var top := doc.vertices.add(Vector2(2, -4))
	doc.edges.add(ids[1], top, layer)
	doc.edges.add(top, ids[0], layer)
	var g := doc.faces.add(PackedInt32Array([ids[1], ids[0], top]), layer, Color.BLUE)
	return {"f": f, "g": g, "ids": ids}


func _dense(doc: AssetDocument, fid: int) -> PackedVector2Array:
	return FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid), 0.001)


## Splitting a curved side into exact sub-curves changes no geometry: both faces that walk it get the
## new vertices (either way round) and still trace the very same outline.
func test_split_edge_exact_changes_no_geometry_and_threads_every_loop() -> void:
	var doc := AssetDocument.new()
	var fx := _split_fixture(doc)
	var ids: PackedInt32Array = fx["ids"]
	var e := doc.edges.get_edge(doc.edges.find_between(ids[0], ids[1]))
	var c := e.abs_controls(doc.vertices.get_pos(e.a), doc.vertices.get_pos(e.b))
	var p0 := doc.vertices.get_pos(e.a)
	var p1 := doc.vertices.get_pos(e.b)
	var area_f := TopologyOps.signed_area(_dense(doc, fx["f"]))
	var area_g := TopologyOps.signed_area(_dense(doc, fx["g"]))
	var ts := [0.0, 0.3, 0.7, 1.0]
	var curves: Array[PackedVector2Array] = []
	var points := PackedVector2Array()
	for i in 3:
		curves.append(Bezier.cubic_segment(p0, c[0], c[1], p1, ts[i], ts[i + 1]))
	points.append(curves[0][3])
	points.append(curves[1][3])
	var mids := TopologyOps.split_edge_exact(doc, e.a, e.b, points, curves)
	assert_eq(mids.size(), 2)
	assert_eq(doc.faces.get_face(fx["f"]).loop.size(), 6)
	assert_eq(doc.faces.get_face(fx["g"]).loop.size(), 5)
	assert_eq(doc.edges.find_between(ids[0], ids[1]), -1)
	assert_lt(absf(TopologyOps.signed_area(_dense(doc, fx["f"])) - area_f), 2e-3)
	assert_lt(absf(TopologyOps.signed_area(_dense(doc, fx["g"])) - area_g), 2e-3)
	for i in 3:
		var chain := [ids[0], mids[0], mids[1], ids[1]]
		var piece := doc.edges.get_edge(doc.edges.find_between(chain[i], chain[i + 1]))
		assert_eq(piece.curve, EdgeData.CurveKind.CUBIC)
		var got := piece.abs_controls(doc.vertices.get_pos(piece.a), doc.vertices.get_pos(piece.b))
		assert_true(got[0].is_equal_approx(curves[i][1]) and got[1].is_equal_approx(curves[i][2]))


## A straight side splits into straight pieces, and a Line walking it gains the vertices too.
func test_split_edge_exact_splits_a_straight_side_and_a_line_chain() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([b, a]), layer)
	var p := Vector2(4, 0)
	var curves: Array[PackedVector2Array] = [PackedVector2Array([Vector2(0, 0), Vector2(0, 0), p, p]),
		PackedVector2Array([p, p, Vector2(10, 0), Vector2(10, 0)])]
	var mids := TopologyOps.split_edge_exact(doc, a, b, PackedVector2Array([p]), curves)
	assert_eq(mids.size(), 1)
	assert_eq(doc.vertices.get_pos(mids[0]), p)
	assert_eq(doc.lines.get_line(lid).chain, PackedInt32Array([b, mids[0], a]))
	assert_false(doc.edges.get_edge(doc.edges.find_between(a, mids[0])).is_curved())


## A Border tracks its parent index for index -- its edges are never split.
func test_split_edge_exact_refuses_a_border_edge() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var host := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var border := TopologyOps.add_border(doc, host)
	var loop := doc.faces.get_face(border).loop
	var pa := doc.vertices.get_pos(int(loop[0]))
	var pb := doc.vertices.get_pos(int(loop[1]))
	var mid := pa.lerp(pb, 0.5)
	var curves: Array[PackedVector2Array] = [PackedVector2Array([pa, pa, mid, mid]), PackedVector2Array([mid, mid, pb, pb])]
	assert_true(TopologyOps.split_edge_exact(doc, int(loop[0]), int(loop[1]), PackedVector2Array([mid]), curves).is_empty())
	assert_eq(doc.faces.get_face(border).loop.size(), 4)
