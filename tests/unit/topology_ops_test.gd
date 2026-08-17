extends "res://tests/framework/test_case.gd"
## TopologyOps: vertex reuse, edge dedup/self-reject, close_face threshold, delete-cascade, move.


func test_vertex_at_or_create_reuses() -> void:
	var doc := AssetDocument.new()
	var a := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	var b := TopologyOps.vertex_at_or_create(doc, Vector2i(2, 2))
	assert_eq(a, b)
	assert_eq(doc.vertices.size(), 1)


func test_is_off_grid() -> void:
	assert_false(TopologyOps.is_off_grid(Vector2(4, 5)))
	assert_false(TopologyOps.is_off_grid(Vector2(-3, 0)))
	assert_true(TopologyOps.is_off_grid(Vector2(4.5, 5)))
	assert_true(TopologyOps.is_off_grid(Vector2(4, 5.01)))


func test_vertex_and_edge_is_off_grid() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var eid := TopologyOps.connect_vertices(doc, a, b, 0, Color.RED, 1)
	assert_true(TopologyOps.vertex_is_off_grid(doc, a))
	assert_false(TopologyOps.vertex_is_off_grid(doc, b))
	assert_true(TopologyOps.edge_is_off_grid(doc, eid))   # locked if EITHER endpoint is off-grid
	assert_false(TopologyOps.edge_is_off_grid(doc, -1))   # missing edge -- not locked, just absent


func test_scale_grid_up_doubles_geometry_and_halves_px_per_cell() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(2, 3))
	var v2 := doc.vertices.add(Vector2i(5, 3))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, -1.0)
	doc.tile_period = 16
	doc.px_per_cell = 16
	TopologyOps.scale_grid_up(doc)
	assert_eq(doc.vertices.get_pos(v1), Vector2(4, 6))
	assert_eq(doc.vertices.get_pos(v2), Vector2(10, 6))
	assert_eq(e.cp1, Vector2(1.0, -2.0))
	assert_eq(doc.tile_period, 32)
	assert_eq(doc.px_per_cell, 8)


func test_scale_grid_up_leaves_zero_tile_period_freeform() -> void:
	var doc := AssetDocument.new()
	assert_eq(doc.tile_period, 0)
	TopologyOps.scale_grid_up(doc)
	assert_eq(doc.tile_period, 0)


func test_scale_grid_down_halves_geometry_and_doubles_px_per_cell() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(4, 6))
	var v2 := doc.vertices.add(Vector2i(10, 6))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1.0, -2.0)
	doc.tile_period = 32
	doc.px_per_cell = 8
	TopologyOps.scale_grid_down(doc)
	assert_eq(doc.vertices.get_pos(v1), Vector2(2, 3))
	assert_eq(doc.vertices.get_pos(v2), Vector2(5, 3))
	assert_eq(e.cp1, Vector2(0.5, -1.0))
	assert_eq(doc.tile_period, 16)
	assert_eq(doc.px_per_cell, 16)


func test_can_scale_grid_down_true_on_even_geometry() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(4, 6))
	doc.tile_period = 32
	assert_true(TopologyOps.can_scale_grid_down(doc))


func test_can_scale_grid_down_false_on_odd_vertex() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(3, 6))
	assert_false(TopologyOps.can_scale_grid_down(doc))


func test_can_scale_grid_down_false_on_odd_tile_period() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(4, 6))
	doc.tile_period = 15
	assert_false(TopologyOps.can_scale_grid_down(doc))


func test_scale_document_around_scales_vertices_and_curve_offsets() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(2, 3))
	var v2 := doc.vertices.add(Vector2(6, 3))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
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
	var e1 := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	var e2 := TopologyOps.connect_vertices(doc, v2, v1, 0, Color.RED, 1)
	assert_eq(e1, e2)
	assert_eq(doc.edges.size(), 1)
	assert_eq(TopologyOps.connect_vertices(doc, v1, v1, 0, Color.RED, 1), -1)


func test_connect_vertices_links_outline_extras() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var e := doc.edges.get_edge(eid)
	assert_eq(e.dash_length, 4.0)
	assert_eq(e.dash_gap, 2.0)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.join, StrokeRibbon.Join.MITER)
	assert_eq(e.line_count, 2)
	assert_eq(e.line_gap, 3.0)


func test_close_face_requires_three() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.close_face(doc, PackedInt32Array([1, 2]), 0, Color.GREEN), -1)
	assert_ne(TopologyOps.close_face(doc, PackedInt32Array([1, 2, 3]), 0, Color.GREEN), -1)


func test_delete_vertex_cascades() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, v2, v3, 0, Color.RED, 1)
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
	TopologyOps.connect_vertices(doc, j, t1, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, j, t2, 0, Color.RED, 1)
	TopologyOps.delete_vertex(doc, j)
	assert_false(doc.vertices.has(j))
	assert_false(doc.vertices.has(t1))  # left with zero owners -- must not linger as an orphan
	assert_false(doc.vertices.has(t2))


func test_delete_vertex_keeps_neighbor_still_used_elsewhere() -> void:
	var doc := AssetDocument.new()
	var j := doc.vertices.add(Vector2i(0, 0))
	var t1 := doc.vertices.add(Vector2i(1, 0))
	var other := doc.vertices.add(Vector2i(2, 0))
	TopologyOps.connect_vertices(doc, j, t1, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, t1, other, 0, Color.RED, 1)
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
	TopologyOps.connect_vertices(doc, j, t1, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, j, t2, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, j, t3, 0, Color.RED, 1)
	TopologyOps.dissolve_vertex(doc, j)  # degree 3 -> falls back to delete_vertex, not the reconnect path
	assert_false(doc.vertices.has(j))
	assert_false(doc.vertices.has(t1))
	assert_false(doc.vertices.has(t2))
	assert_false(doc.vertices.has(t3))


func test_delete_edge_prunes_orphaned_endpoints() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	TopologyOps.delete_edge(doc, eid)
	assert_false(doc.vertices.has(v1))
	assert_false(doc.vertices.has(v2))


func test_delete_edge_keeps_endpoint_still_in_use() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(2, 0))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	TopologyOps.connect_vertices(doc, v2, v3, 0, Color.RED, 1)
	TopologyOps.delete_edge(doc, eid)
	assert_true(doc.vertices.has(v1) == false)   # v1 only used by the deleted edge
	assert_true(doc.vertices.has(v2))            # still used by v2-v3
	assert_true(doc.vertices.has(v3))


func test_delete_edge_keeps_endpoint_still_in_face() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(1, 1))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	doc.faces.add(PackedInt32Array([v1, v2, v3]), 0, Color.GREEN)
	TopologyOps.delete_edge(doc, eid)
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


func test_add_open_polyline_creates_chain_no_face() -> void:
	var doc := AssetDocument.new()
	var ids := TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1)], 0, Color.RED, 2)
	assert_eq(ids.size(), 3)
	assert_eq(doc.vertices.size(), 3)
	assert_eq(doc.edges.size(), 2)
	assert_eq(doc.faces.size(), 0)


func test_add_open_polyline_reuses_existing_vertex() -> void:
	var doc := AssetDocument.new()
	var v0 := doc.vertices.add(Vector2i(0, 0))
	var ids := TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(1, 0)], 0, Color.RED, 2)
	assert_eq(ids[0], v0)
	assert_eq(doc.vertices.size(), 2)


func test_add_open_polyline_links_outline_extras() -> void:
	var doc := AssetDocument.new()
	var ids := TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(1, 0)], 0, Color.GREEN, 5,
		0.0, 0.0, 1, 4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var e := doc.edges.get_edge(doc.edges.find_between(ids[0], ids[1]))
	assert_eq(e.dash_length, 4.0)
	assert_eq(e.dash_gap, 2.0)
	assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
	assert_eq(e.join, StrokeRibbon.Join.MITER)
	assert_eq(e.line_count, 2)
	assert_eq(e.line_gap, 3.0)


func test_add_open_polyline_single_cell_makes_no_edges() -> void:
	var doc := AssetDocument.new()
	var ids := TopologyOps.add_open_polyline(doc, [Vector2i(0, 0)], 0, Color.RED, 2)
	assert_eq(ids.size(), 1)
	assert_eq(doc.edges.size(), 0)


func test_move_vertex_keeps_edges() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e := TopologyOps.connect_vertices(doc, v1, v2, 0, Color.RED, 1)
	TopologyOps.move_vertex(doc, v1, Vector2i(5, 5))
	assert_eq(doc.vertices.get_pos(v1), Vector2(5, 5))
	assert_true(doc.edges.has(e))


func test_add_default_shape() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var built := PackedVector2Array()
	for vid in doc.faces.get_face(fid).loop:
		built.append(doc.vertices.get_pos(int(vid)))
	assert_eq(built, PackedVector2Array([Vector2(4, 4), Vector2(12, 4), Vector2(12, 12), Vector2(4, 12)]))


func test_add_polygon_shape_triangle() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.TRIANGLE, 32, Vector2i(8, 8), 4)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, Color.BLACK, 2)
	assert_ne(fid, -1)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.size(), 1)


func test_add_polygon_shape_defaults_to_straight_edges_without_edge_curves() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.SQUARE, 32, Vector2i(8, 8), 4)
	TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, Color.BLACK, 2)
	for eid in doc.edges.ids():
		assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


func test_add_polygon_shape_applies_optional_edge_curves() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, 32, Vector2i(16, 16), 4)
	var edge_curves := ShapeTypes.circle_edge_curves(4)
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, Color.BLACK, 2, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, edge_curves)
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
	var fid := TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, Color.BLACK, 2, 0.0, 0.0, 1,
		0.0, 0.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND, 1, 0.0, edge_curves)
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


func test_add_polygon_shape_links_outline_extras_to_every_edge() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.TRIANGLE, 32, Vector2i(8, 8), 4)
	TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, Color.BLACK, 2, 0.0, 0.0, 1,
		4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_eq(e.dash_length, 4.0)
		assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
		assert_eq(e.line_count, 2)


func test_make_shape_from_vertices_needs_at_least_3() -> void:
	var doc := AssetDocument.new()
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(1, 0))
	var fid := TopologyOps.make_shape_from_vertices(doc, [v0, v1], 0, Color.RED, Color.BLACK, 2)
	assert_eq(fid, -1)
	assert_eq(doc.faces.size(), 0)


func test_make_shape_from_vertices_copies_not_reuses_originals() -> void:
	var doc := AssetDocument.new()
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(4, 0))
	var v2 := doc.vertices.add(Vector2(4, 4))
	var fid := TopologyOps.make_shape_from_vertices(doc, [v0, v1, v2], 0, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.make_shape_from_vertices(doc, [v0, v1, v2, v3], 0, Color.RED, Color.BLACK, 2)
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


func test_boundary_edge_ids_returns_loop_edges() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_eq(boundary.size(), 4)
	var all_edges := doc.edges.ids()
	for eid in boundary:
		assert_has(all_edges, eid)


func test_boundary_edge_ids_empty_for_unknown_face() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.boundary_edge_ids(doc, 999), [] as Array[int])


func test_layer_shapes_lists_face_then_standalone_chain() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(24, 20), Vector2i(24, 24)], layer, Color.GREEN, 1)
	TopologyOps.add_default_shape(doc, Vector2i(40, 40), 4, other, Color.BLUE, Color.BLACK, 2)  # noise, different layer

	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_size(shapes, 2)
	assert_eq(shapes[0]["kind"], SelectionModel.Kind.FACE)
	assert_eq(shapes[0]["seed_id"], fid)
	assert_size(shapes[0]["edge_ids"], 4)
	assert_eq(shapes[1]["kind"], SelectionModel.Kind.EDGE)
	assert_size(shapes[1]["edge_ids"], 2)  # 3-vertex polyline = one 2-edge chain, not two rows


func test_layer_shapes_empty_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.add("Empty")
	assert_eq(TopologyOps.layer_shapes(doc, layer), [] as Array[Dictionary])


func test_layer_shapes_keeps_disjoint_standalone_chains_separate() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.GREEN, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.GREEN, 1)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_size(shapes, 2)
	assert_eq(shapes[0]["kind"], SelectionModel.Kind.EDGE)
	assert_eq(shapes[1]["kind"], SelectionModel.Kind.EDGE)


func test_set_shape_hidden_face_cascades_to_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	TopologyOps.set_shape_hidden(doc, SelectionModel.Kind.FACE, fid, true)
	assert_true(doc.faces.get_face(fid).hidden)
	for eid in boundary:
		assert_true(doc.edges.get_edge(eid).hidden)
	TopologyOps.set_shape_hidden(doc, SelectionModel.Kind.FACE, fid, false)
	assert_false(doc.faces.get_face(fid).hidden)
	for eid in boundary:
		assert_false(doc.edges.get_edge(eid).hidden)


func test_set_shape_hidden_edge_chain_hides_every_segment() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)], layer, Color.GREEN, 1)
	var shape := TopologyOps.layer_shapes(doc, layer)[0]
	TopologyOps.set_shape_hidden(doc, shape["kind"], shape["seed_id"], true)
	for eid in shape["edge_ids"]:
		assert_true(doc.edges.get_edge(eid).hidden)


func test_move_shape_to_layer_face_cascades_to_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_true(TopologyOps.move_shape_to_layer(doc, SelectionModel.Kind.FACE, fid, target))
	assert_eq(doc.faces.get_face(fid).layer, target)
	for eid in boundary:
		assert_eq(doc.edges.get_edge(eid).layer, target)


func test_move_shape_to_layer_edge_chain_moves_every_segment() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)], base, Color.GREEN, 1)
	var shape := TopologyOps.layer_shapes(doc, base)[0]
	assert_true(TopologyOps.move_shape_to_layer(doc, shape["kind"], shape["seed_id"], target))
	for eid in shape["edge_ids"]:
		assert_eq(doc.edges.get_edge(eid).layer, target)


func test_move_shape_to_layer_noop_when_already_on_target() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, base, Color.RED, Color.BLACK, 2)
	assert_false(TopologyOps.move_shape_to_layer(doc, SelectionModel.Kind.FACE, fid, base))


## A "Group" is a sub-layer (see CLAUDE.md "Groups are sub-layers") -- moving one member out of it
## is just an ordinary move_shape_to_layer call, no group bookkeeping to clear anymore.
func test_move_shape_to_layer_moves_a_member_out_of_a_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var target := doc.layers.add("Target")
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], base, Color.GREEN, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], base, Color.GREEN, 1)
	var shapes := TopologyOps.layer_shapes(doc, base)
	var seeds: Array[Dictionary] = [
		{"kind": shapes[0]["kind"], "seed_id": shapes[0]["seed_id"]},
		{"kind": shapes[1]["kind"], "seed_id": shapes[1]["seed_id"]},
	]
	var sub_id := TopologyOps.create_group(doc, base, seeds, "")
	var moved_seed_id: int = shapes[0]["seed_id"]
	TopologyOps.move_shape_to_layer(doc, shapes[0]["kind"], moved_seed_id, target)
	assert_eq(doc.edges.get_edge(moved_seed_id).layer, target)
	# the OTHER member stays on the group's own sub-layer
	var other_seed_id: int = shapes[1]["seed_id"]
	assert_eq(doc.edges.get_edge(other_seed_id).layer, sub_id)


func test_set_shape_outline_hidden_face_cascades_to_boundary_edges_only() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	TopologyOps.set_shape_outline_hidden(doc, SelectionModel.Kind.FACE, fid, true)
	assert_false(doc.faces.get_face(fid).hidden)  # fill stays visible
	for eid in boundary:
		assert_true(doc.edges.get_edge(eid).outline_hidden)
		assert_false(doc.edges.get_edge(eid).hidden)  # edge itself stays pickable/undrawn only via the new flag
	TopologyOps.set_shape_outline_hidden(doc, SelectionModel.Kind.FACE, fid, false)
	for eid in boundary:
		assert_false(doc.edges.get_edge(eid).outline_hidden)


func test_set_shape_outline_hidden_edge_chain_hides_every_segment() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)], layer, Color.GREEN, 1)
	var shape := TopologyOps.layer_shapes(doc, layer)[0]
	TopologyOps.set_shape_outline_hidden(doc, shape["kind"], shape["seed_id"], true)
	for eid in shape["edge_ids"]:
		assert_true(doc.edges.get_edge(eid).outline_hidden)


func test_shape_outline_info_reports_resolved_stroke() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLUE, 3)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var info := TopologyOps.shape_outline_info(doc, boundary)
	assert_true(info["has_outline"])
	assert_false(info["hidden"])
	assert_eq(info["color"], Color.BLUE)
	assert_eq(info["width"], 3)
	doc.edges.set_outline_hidden(boundary[0], true)
	assert_true(TopologyOps.shape_outline_info(doc, boundary)["hidden"])


func test_shape_outline_info_reports_no_outline_when_transparent() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 1)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_false(TopologyOps.shape_outline_info(doc, boundary)["has_outline"])


## Bug fix regression: EdgeStore.set_gradient resyncs `e.stroke` to the gradient's own first stop
## color -- a transparent first stop must not read as "no outline" (dropping the Layers panel's
## outline swatch/eye button) when the edge has a real, visible gradient. The swatch's own preview
## color must also fall back to the gradient's most-opaque stop, not the (possibly fully
## transparent) first one -- else the button reappears but its line sample stays invisible.
func test_shape_outline_info_reports_outline_for_gradient_with_transparent_first_stop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 1)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color(0.0, 0.0, 0.0, 0.0)), FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(boundary[0], eg)
	var info := TopologyOps.shape_outline_info(doc, boundary)
	assert_true(info["has_outline"])
	assert_eq(info["color"], Color.BLACK)


func test_shape_outline_info_empty_edge_ids_reports_no_outline() -> void:
	var doc := AssetDocument.new()
	assert_false(TopologyOps.shape_outline_info(doc, [])["has_outline"])


func test_layer_lines_share_style_true_when_all_lines_match() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.RED, 2.0)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.RED, 2.0)
	assert_true(TopologyOps.layer_lines_share_style(doc, layer))


func test_layer_lines_share_style_false_when_a_line_differs() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.RED, 2.0)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.BLUE, 2.0)
	assert_false(TopologyOps.layer_lines_share_style(doc, layer))


func test_layer_lines_share_style_false_for_empty_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	assert_false(TopologyOps.layer_lines_share_style(doc, layer))


func test_layer_outline_info_resolves_shared_style() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.GREEN, 3.0)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.GREEN, 3.0)
	var info := TopologyOps.layer_outline_info(doc, layer)
	assert_true(info["has_outline"])
	assert_eq(info["color"], Color.GREEN)
	assert_eq(info["width"], 3.0)


func test_layer_outline_info_blank_when_lines_differ() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.GREEN, 3.0)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.GREEN, 5.0)
	assert_false(TopologyOps.layer_outline_info(doc, layer)["has_outline"])


func test_face_owning_boundary_edge_returns_the_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	for eid in boundary:
		assert_eq(TopologyOps.face_owning_boundary_edge(doc, eid), fid)


func test_face_owning_boundary_edge_is_minus_one_for_standalone_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	assert_eq(TopologyOps.face_owning_boundary_edge(doc, doc.edges.ids()[0]), -1)


func test_shape_outline_edge_ids_resolves_boundary_for_face_and_chain_for_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_eq(TopologyOps.shape_outline_edge_ids(doc, SelectionModel.Kind.FACE, fid), boundary)
	var chain := TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], layer, Color.BLACK, 1)
	var eid := doc.edges.find_between(chain[0], chain[1])
	assert_eq(TopologyOps.shape_outline_edge_ids(doc, SelectionModel.Kind.EDGE, eid), [eid] as Array[int])


func test_apply_outline_style_copies_fields_onto_every_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var style := OutlineStyle.new(1, "Fence", Color.BLUE, 0.4, 0.0, 0.0, 1, 4.0, 2.0,
		StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	TopologyOps.apply_outline_style(doc, boundary, style)
	for eid in boundary:
		var e := doc.edges.get_edge(eid)
		assert_eq(e.stroke, Color.BLUE)
		assert_eq(e.width, 0.4)
		assert_eq(e.dash_length, 4.0)
		assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
		assert_eq(e.line_count, 2)


func test_clear_outline_resets_every_edge_to_no_outline() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLUE, 0.4)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	for eid in boundary:
		doc.edges.get_edge(eid).dash_length = 4.0
	TopologyOps.clear_outline(doc, boundary)
	for eid in boundary:
		var e := doc.edges.get_edge(eid)
		assert_eq(e.stroke, Color.TRANSPARENT)
		assert_eq(e.width, 0.0)
		assert_eq(e.dash_length, 0.0)
		assert_eq(e.cap, StrokeRibbon.Cap.ROUND)


func test_apply_outline_style_with_gradient_stops_writes_per_edge_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var style := OutlineStyle.new(1, "Fence", Color.BLUE, 0.4)
	style.gradient_stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	TopologyOps.apply_outline_style(doc, boundary, style)
	for eid in boundary:
		var e := doc.edges.get_edge(eid)
		assert_not_null(e.gradient)
		assert_eq(e.gradient.stops.size(), 2)
	# each edge gets its own independent EdgeGradient object, not a shared reference
	assert_ne(doc.edges.get_edge(boundary[0]).gradient, doc.edges.get_edge(boundary[1]).gradient)


func test_apply_outline_style_gradient_tip_fade_only_applies_when_cap_is_butt() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var style := OutlineStyle.new(1, "Fence", Color.BLUE, 0.4, 0.0, 0.0, 1, 0.0, 0.0, StrokeRibbon.Cap.ROUND)
	style.gradient_stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	style.gradient_tip_fade = true
	TopologyOps.apply_outline_style(doc, boundary, style)
	assert_false(doc.edges.get_edge(boundary[0]).gradient.tip_fade)  # cap isn't Butt -- gated off
	style.cap = StrokeRibbon.Cap.BUTT
	TopologyOps.apply_outline_style(doc, boundary, style)
	assert_true(doc.edges.get_edge(boundary[0]).gradient.tip_fade)


func test_apply_outline_style_flat_style_clears_existing_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(boundary[0], eg)
	var style := OutlineStyle.new(1, "Fence", Color.BLUE, 0.4)  # no gradient_stops -> flat
	TopologyOps.apply_outline_style(doc, boundary, style)
	assert_null(doc.edges.get_edge(boundary[0]).gradient)
	assert_eq(doc.edges.get_edge(boundary[0]).stroke, Color.BLUE)


func test_clear_outline_clears_existing_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLUE, 0.4)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(boundary[0], eg)
	TopologyOps.clear_outline(doc, boundary)
	assert_null(doc.edges.get_edge(boundary[0]).gradient)


func test_outline_style_from_edges_snapshots_first_edge_resolved_fields() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLUE, 0.4)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var e := doc.edges.get_edge(boundary[0])
	e.dash_length = 4.0
	e.dash_gap = 2.0
	e.cap = StrokeRibbon.Cap.SQUARE
	var style := TopologyOps.outline_style_from_edges(doc, boundary)
	assert_not_null(style)
	assert_eq(style.color, Color.BLUE)
	assert_eq(style.width, 0.4)
	assert_eq(style.dash_length, 4.0)
	assert_eq(style.cap, StrokeRibbon.Cap.SQUARE)
	assert_empty(style.gradient_stops)


func test_outline_style_from_edges_captures_gradient_stops() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(boundary[0], eg)
	var style := TopologyOps.outline_style_from_edges(doc, boundary)
	assert_eq(style.gradient_stops.size(), 2)
	# it's a clone, not the live edge's own stop objects
	assert_false(style.gradient_stops[0] == doc.edges.get_edge(boundary[0]).gradient.stops[0])


func test_outline_style_from_edges_captures_gradient_tip_fade() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	eg.tip_fade = true
	doc.edges.set_gradient(boundary[0], eg)
	var style := TopologyOps.outline_style_from_edges(doc, boundary)
	assert_true(style.gradient_tip_fade)


func test_outline_style_from_edges_empty_edge_ids_returns_null() -> void:
	var doc := AssetDocument.new()
	assert_null(TopologyOps.outline_style_from_edges(doc, []))


func test_outline_style_from_edges_round_trips_through_apply_outline_style() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var src_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLUE, 0.4)
	var dst_fid := TopologyOps.add_default_shape(doc, Vector2i(16, 8), 4, layer, Color.RED, Color.TRANSPARENT, 0.0)
	var src_boundary := TopologyOps.boundary_edge_ids(doc, src_fid)
	var dst_boundary := TopologyOps.boundary_edge_ids(doc, dst_fid)
	var style := TopologyOps.outline_style_from_edges(doc, src_boundary)
	TopologyOps.apply_outline_style(doc, dst_boundary, style)
	for eid in dst_boundary:
		var e := doc.edges.get_edge(eid)
		assert_eq(e.stroke, Color.BLUE)
		assert_eq(e.width, 0.4)


func test_set_shape_name_face_and_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	TopologyOps.set_shape_name(doc, SelectionModel.Kind.FACE, fid, "Body")
	assert_eq(doc.faces.get_face(fid).name, "Body")
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.GREEN, 1)
	var eshape := TopologyOps.layer_shapes(doc, layer)[1]
	TopologyOps.set_shape_name(doc, SelectionModel.Kind.EDGE, eshape["seed_id"], "Antenna")
	assert_eq(doc.edges.get_edge(eshape["seed_id"]).name, "Antenna")


func test_reorder_shape_moves_face_within_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, layer, Color.GREEN, Color.BLACK, 2)
	var f3 := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE, Color.BLACK, 2)
	assert_eq(doc.faces.ids_in_layer(layer), [f1, f2, f3])
	# drag f3 to before f1 -- becomes frontmost-to-backmost order f3, f1, f2
	TopologyOps.reorder_shape(doc, layer, SelectionModel.Kind.FACE, f3, SelectionModel.Kind.FACE, f1, true)
	assert_eq(doc.faces.ids_in_layer(layer), [f3, f1, f2])


func test_reorder_shape_ignores_cross_kind_drop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], layer, Color.GREEN, 1)
	var eshape := TopologyOps.layer_shapes(doc, layer)[1]
	var faces_before := doc.faces.ids_in_layer(layer)
	var edges_before := doc.edges.ids_in_layer(layer)
	TopologyOps.reorder_shape(doc, layer, SelectionModel.Kind.FACE, fid, SelectionModel.Kind.EDGE, eshape["seed_id"], true)
	assert_eq(doc.faces.ids_in_layer(layer), faces_before)
	assert_eq(doc.edges.ids_in_layer(layer), edges_before)


func test_insert_vertex_on_edge_splits_and_updates_loop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var eid := doc.edges.ids()[0]
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2(20.3, 20.0))
	assert_ne(v, -1)
	assert_eq(doc.vertices.get_pos(v), Vector2(20.3, 20.0))


func test_insert_vertex_on_edge_at_endpoint_returns_existing_vertex() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var v := TopologyOps.insert_vertex_on_edge(doc, doc.edges.ids()[0], Vector2i(20, 20))
	assert_eq(doc.faces.get_face(fid).loop.size(), 5)
	TopologyOps.dissolve_vertex(doc, v)
	assert_false(doc.vertices.has(v))
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)


func test_insert_vertex_on_edge_inherits_outline_extras() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, TopologyOps.default_shape_corners(32, Vector2i(8, 8), 4),
		layer, Color.RED, Color.BLACK, 2, 0.0, 0.0, 1, 4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var eid := doc.edges.ids()[0]
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(20, 20))
	for nid in doc.edges.using_vertex(v):
		var e := doc.edges.get_edge(nid)
		assert_eq(e.dash_length, 4.0)
		assert_eq(e.dash_gap, 2.0)
		assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
		assert_eq(e.join, StrokeRibbon.Join.MITER)
		assert_eq(e.line_count, 2)
		assert_eq(e.line_gap, 3.0)


func test_dissolve_vertex_inherits_outline_extras() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, TopologyOps.default_shape_corners(32, Vector2i(8, 8), 4),
		layer, Color.RED, Color.BLACK, 2, 0.0, 0.0, 1, 4.0, 2.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.MITER, 2, 3.0)
	var v := TopologyOps.insert_vertex_on_edge(doc, doc.edges.ids()[0], Vector2i(20, 20))
	TopologyOps.dissolve_vertex(doc, v)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_eq(e.dash_length, 4.0)
		assert_eq(e.cap, StrokeRibbon.Cap.SQUARE)
		assert_eq(e.line_count, 2)


func test_insert_vertex_on_edge_carries_gradient_to_both_halves() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, TopologyOps.default_shape_corners(32, Vector2i(8, 8), 4),
		layer, Color.RED, Color.BLACK, 2)
	var eid := doc.edges.ids()[0]
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(20, 20))
	for nid in doc.edges.using_vertex(v):
		var e := doc.edges.get_edge(nid)
		assert_not_null(e.gradient)
		assert_eq(e.gradient.stops.size(), 2)
	# own object per half, not a shared reference
	var halves := doc.edges.using_vertex(v)
	assert_ne(doc.edges.get_edge(halves[0]).gradient, doc.edges.get_edge(halves[1]).gradient)


func test_dissolve_vertex_carries_gradient_to_merged_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_polygon_shape(doc, TopologyOps.default_shape_corners(32, Vector2i(8, 8), 4),
		layer, Color.RED, Color.BLACK, 2)
	var eid := doc.edges.ids()[0]
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var v := TopologyOps.insert_vertex_on_edge(doc, eid, Vector2i(20, 20))
	TopologyOps.dissolve_vertex(doc, v)
	var found := false
	for id2 in doc.edges.ids():
		var e := doc.edges.get_edge(id2)
		if e.gradient != null:
			found = true
			assert_eq(e.gradient.stops.size(), 2)
	assert_true(found)


func test_insert_vertex_on_edge_curved_splits_into_two_curved_halves() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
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
	var e0 := doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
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
	doc.edges.add(c, p1, layer, Color.BLACK, 1)
	doc.edges.add(c, p2, layer, Color.BLACK, 1)
	doc.edges.add(c, p3, layer, Color.BLACK, 1)
	TopologyOps.dissolve_vertex(doc, c)
	assert_false(doc.vertices.has(c))
	assert_eq(doc.edges.size(), 0)   # 3 incident edges -> cascade removed all


func test_connected_component_isolates_one_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED, Color.BLACK, 1)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 3, layer, Color.BLUE, Color.BLACK, 1)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, f1)
	assert_size(comp["vertices"], 4)
	assert_size(comp["edges"], 4)
	assert_size(comp["faces"], 1)
	var faces: Array = comp["faces"]
	assert_has(faces, f1)
	assert_false(faces.has(f2))


## A standalone line drawn touching a shape's corner (add_open_polyline reuses the existing vertex
## there via vertex_at_or_create) genuinely shares that vertex id with the face -- connected_component
## floods across it, but shape_component (the Layers-panel-row unit backing per-row Duplicate/Delete)
## must not: deleting/duplicating the line row must never sweep in the touching face too.
func test_shape_component_does_not_flood_into_touching_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED, Color.BLACK, 1)
	var corner := doc.faces.get_face(f1).loop[2]  # (9, 9) corner, shared with the line below
	var line_ids := TopologyOps.add_open_polyline(doc, [Vector2i(9, 9), Vector2i(12, 12)], layer, Color.BLACK, 1)
	assert_eq(int(line_ids[0]), int(corner))  # confirms the line really did reuse the face's vertex
	var line_eid := doc.edges.find_between(line_ids[0], line_ids[1])

	var flooded := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, line_eid)
	assert_has(flooded["faces"] as Array, f1)  # baseline: connected_component does flood here

	var comp := TopologyOps.shape_component(doc, SelectionModel.Kind.EDGE, line_eid)
	assert_eq((comp["faces"] as Array).size(), 0)
	assert_eq(comp["edges"], [line_eid])

	var face_comp := TopologyOps.shape_component(doc, SelectionModel.Kind.FACE, f1)
	assert_has(face_comp["faces"] as Array, f1)
	assert_false((face_comp["edges"] as Array).has(line_eid))
	assert_eq((face_comp["edges"] as Array).size(), 4)


func test_mapped_new_seed_finds_the_duplicate_of_a_face_seed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var comp := TopologyOps.shape_component(doc, SelectionModel.Kind.FACE, fid)
	var blob := ClipboardOps.copy_component(doc, comp)
	var new_ids := ClipboardOps.paste_selection(doc, blob, layer)
	assert_eq(TopologyOps.mapped_new_seed(SelectionModel.Kind.FACE, fid, comp, new_ids), int(new_ids["faces"][0]))


func test_mapped_new_seed_returns_negative_one_when_seed_not_in_comp() -> void:
	assert_eq(TopologyOps.mapped_new_seed(SelectionModel.Kind.FACE, 999, {}, {}), -1)


func test_delete_shape_removes_face_and_its_own_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 3, layer, Color.RED, Color.BLACK, 1)
	var edge_ids: Array = TopologyOps.boundary_edge_ids(doc, f1)
	var result := TopologyOps.delete_shape(doc, SelectionModel.Kind.FACE, f1)
	assert_false(doc.faces.has(f1))
	for eid in edge_ids:
		assert_false(doc.edges.has(int(eid)))
	assert_eq(result["faces"], [f1])
	assert_eq((result["edges"] as Array).size(), 4)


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
	var shared_eid := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.add(v3, v0, layer, Color.BLACK, 1)
	var face_in := doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color.RED)
	doc.edges.add(v4, v1, layer, Color.BLACK, 1)
	doc.edges.add(v5, v4, layer, Color.BLACK, 1)
	doc.edges.add(v2, v5, layer, Color.BLACK, 1)
	var face_shape2 := doc.faces.add(PackedInt32Array([v1, v4, v5, v2]), layer, Color.BLUE)
	assert_has(TopologyOps.boundary_edge_ids(doc, face_in) as Array, shared_eid)
	assert_has(TopologyOps.boundary_edge_ids(doc, face_shape2) as Array, shared_eid)

	var result := TopologyOps.delete_shape(doc, SelectionModel.Kind.FACE, face_shape2)

	assert_false(doc.faces.has(face_shape2))
	assert_true(doc.faces.has(face_in))
	assert_true(doc.edges.has(shared_eid))
	assert_false((result["edges"] as Array).has(shared_eid))
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))


func _square_edges_only(doc: AssetDocument, layer: int, o: Vector2i, s: int) -> PackedInt32Array:
	# Four edges forming a square loop (no face), corners CW from top-left. Returns the corner vids.
	var v0 := doc.vertices.add(o)
	var v1 := doc.vertices.add(o + Vector2i(s, 0))
	var v2 := doc.vertices.add(o + Vector2i(s, s))
	var v3 := doc.vertices.add(o + Vector2i(0, s))
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.add(v3, v0, layer, Color.BLACK, 1)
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
	doc.edges.add(a, b, layer, Color.BLACK, 1)
	doc.edges.add(b, c, layer, Color.BLACK, 1)
	doc.edges.add(c, d, layer, Color.BLACK, 1)
	doc.edges.add(d, e, layer, Color.BLACK, 1)
	doc.edges.add(e, f, layer, Color.BLACK, 1)
	doc.edges.add(f, a, layer, Color.BLACK, 1)
	doc.edges.add(b, e, layer, Color.BLACK, 1)  # shared middle edge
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
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	# missing v3-v0 edge -> not closed
	assert_eq(TopologyOps.fill_enclosed_loop(doc, Vector2(2, 2), layer, Color.GREEN), -1)
	assert_eq(doc.faces.size(), 0)


func test_delete_layer_removes_its_entities() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var extra := doc.layers.add()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	doc.edges.add(v1, v2, extra, Color.RED, 1)
	doc.edges.add(v1, v2, base, Color.RED, 1)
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
	doc.edges.add(v1, v2, sub, Color.RED, 1)
	doc.edges.add(v1, v2, base, Color.RED, 1)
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


func test_centroid_and_radius_of_square() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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


func test_commit_duplicate_scaled_carries_edge_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var eid: int = TopologyOps.boundary_edge_ids(doc, fid)[0]
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := TopologyOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := TopologyOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, TopologyOps.ScaleMode.UNIFORM)
	var new_edges: Array = new_ids["edges"]
	var found := false
	for eidx in new_edges:
		var ne := doc.edges.get_edge(int(eidx))
		if ne.gradient != null:
			found = true
			assert_eq(ne.gradient.stops.size(), 2)
	assert_true(found)


func test_commit_duplicate_scaled_negative_shrink_grows_bigger_than_original() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.add(v3, v0, layer, Color.BLACK, 1)
	var fA := doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color.RED)
	doc.edges.add(v1, v4, layer, Color.BLACK, 1)
	doc.edges.add(v4, v5, layer, Color.BLACK, 1)
	doc.edges.add(v5, v2, layer, Color.BLACK, 1)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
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


func test_duplicate_layer_clones_curve_fields() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.BLACK, 0.1)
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
## shape-row name (falling back to the auto "Shape N"/"Line N" label on the copy).
func test_duplicate_layer_copies_shape_names() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.BLACK, 0.1)
	doc.edges.get_edge(eid).name = "Custom Line"
	var fid := doc.faces.add(PackedInt32Array([
		doc.vertices.add(Vector2i(0, 4)),
		doc.vertices.add(Vector2i(4, 4)),
		doc.vertices.add(Vector2i(2, 8)),
	]), layer, Color.RED)
	doc.faces.get_face(fid).name = "Custom Shape"
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_eid := doc.edges.ids_in_layer(new_id)[0]
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	assert_eq(doc.edges.get_edge(new_eid).name, "Custom Line")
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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


func test_duplicate_layer_deep_copies_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_fid := doc.faces.ids_in_layer(new_id)[0]
	var new_gradient := doc.faces.get_face(new_fid).gradient
	assert_not_null(new_gradient)
	new_gradient.stops[0].color = Color.BLUE
	assert_ne(doc.faces.get_face(fid).gradient.stops[0].color, Color.BLUE)


func test_duplicate_layer_deep_copies_edge_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	var eid := doc.edges.ids()[0]
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var new_id := TopologyOps.duplicate_layer(doc, layer)
	var new_eid := doc.edges.ids_in_layer(new_id)[0]
	var new_gradient := doc.edges.get_edge(new_eid).gradient
	assert_not_null(new_gradient)
	new_gradient.stops[0].color = Color.GREEN
	assert_ne(doc.edges.get_edge(eid).gradient.stops[0].color, Color.GREEN)  # independent clone


func test_duplicate_layer_missing_returns_negative_one() -> void:
	var doc := AssetDocument.new()
	assert_eq(TopologyOps.duplicate_layer(doc, 999), -1)


func test_merge_layer_down_reassigns_and_removes_source() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var eid := doc.edges.add(v1, v2, top, Color.RED, 1)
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
	var eid := doc.edges.add(v1, v2, base, Color.RED, 1)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), base, Color.GREEN)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.EDGE, eid)
	sel.add(SelectionModel.Kind.FACE, fid)
	sel.add(SelectionModel.Kind.VERTEX, v1)
	TopologyOps.move_selection_to_layer(doc, sel, target)
	assert_eq(doc.edges.get_edge(eid).layer, target)
	assert_eq(doc.faces.get_face(fid).layer, target)


func test_bring_selection_to_front_carries_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(0, 1))
	var e1 := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.RED, 1)
	var e3 := doc.edges.add(v3, v1, layer, Color.RED, 1)
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var v4 := doc.vertices.add(Vector2i(9, 9))
	var v5 := doc.vertices.add(Vector2i(10, 9))
	var e_other := doc.edges.add(v4, v5, layer, Color.BLUE, 1)  # unrelated edge, added last -- currently frontmost
	assert_eq(doc.edges.ids_in_layer(layer), [e1, e2, e3, e_other])
	TopologyOps.bring_selection_to_front(doc, [fid], [])
	assert_eq(doc.faces.ids_in_layer(layer), [fid])
	assert_eq(doc.edges.ids_in_layer(layer), [e_other, e1, e2, e3])  # the shape's own edges came along


func test_send_selection_backward_on_standalone_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(2, 0))
	var e1 := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.RED, 1)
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
	var e_shape := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var v3 := doc.vertices.add(Vector2i(9, 9))
	var v4 := doc.vertices.add(Vector2i(10, 9))
	var e_mid := doc.edges.add(v3, v4, layer, Color.BLUE, 1)
	var v5 := doc.vertices.add(Vector2i(19, 19))
	var v6 := doc.vertices.add(Vector2i(20, 19))
	var e_front := doc.edges.add(v5, v6, layer, Color.GREEN, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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


func test_mirror_shape_carries_edge_gradient_onto_mirrored_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v_tl := doc.vertices.add(Vector2i(0, 0))
	var v_tr := doc.vertices.add(Vector2i(10, 0))
	var v_br := doc.vertices.add(Vector2i(11, 9))
	var v_bl := doc.vertices.add(Vector2i(2, 13))
	var loop := PackedInt32Array([v_tl, v_tr, v_br, v_bl])
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
	var top_edge := doc.edges.get_edge(doc.edges.find_between(v_tl, v_tr))
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	top_edge.gradient = eg
	var fid := doc.faces.add(loop, layer, Color.RED)
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, fid)
	TopologyOps.mirror_shape(doc, target, TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	var new_bottom := doc.edges.get_edge(doc.edges.find_between(
		doc.vertices.find_at(Vector2(0, 13)), doc.vertices.find_at(Vector2(10, 13))))
	assert_not_null(new_bottom.gradient)
	assert_eq(new_bottom.gradient.stops.size(), 2)


## Standalone open-chain edges (no face, e.g. a Line-tool polyline) go through the same
## keep/replace/seam rule as a face's boundary, just without a loop to splice: a replace-replace
## edge is dropped outright, a mixed (seam) edge is dropped and replaced by one new edge
## connecting the kept endpoint to its own mirror image.
func test_mirror_shape_standalone_edges_seam_and_drop() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 5))
	var v2 := doc.vertices.add(Vector2i(10, 5))
	var v3 := doc.vertices.add(Vector2i(15, 2))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)   # seam: v1 keep, v2 replace
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)   # both replace -- dropped outright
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer, Color.BLACK, 1)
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
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var plain_fid := TopologyOps.add_default_shape(doc, Vector2i(20, 8), 4, layer, Color.BLUE, Color.BLACK, 2)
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
	var eid := doc.edges.add(va, vb, layer, Color.BLACK, 1)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1.5, -2.0)
	e.extra_cp1 = [Vector2(0.5, 0.5)]
	var target := TopologyOps.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	TopologyOps.flip_shape(doc, target, TopologyOps.FlipDir.HORIZONTAL)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2(-1.5, -2.0))
	assert_eq(doc.edges.get_edge(eid).extra_cp1, [Vector2(-0.5, 0.5)])


## Works on a standalone Line-tool chain (no face) -- selection_target/connected_component from an
## EDGE seed floods to both vertices, faces stay empty, only positions/curve offsets touched.
func test_flip_shape_on_standalone_line() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var va := doc.vertices.add(Vector2i(0, 0))
	var vb := doc.vertices.add(Vector2i(10, 0))
	var vc := doc.vertices.add(Vector2i(10, 4))
	var eid1 := doc.edges.add(va, vb, layer, Color.BLACK, 1)
	var eid2 := doc.edges.add(vb, vc, layer, Color.BLACK, 1)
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
	var l_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var r_edge := doc.edges.add(v3, v4, layer, Color.BLACK, 1)  # same a/b orientation as L's mirror image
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
	var l_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var r_edge := doc.edges.add(v3, v4, layer, Color.BLACK, 1)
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
	var l_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var r_edge := doc.edges.add(v4, v3, layer, Color.BLACK, 1)  # reversed: a=mirror(v2), b=mirror(v1)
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
	var l_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var r_edge := doc.edges.add(v4, v3, layer, Color.BLACK, 1)  # reversed: a=mirror(v2), b=mirror(v1)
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
	var l_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var r_edge := doc.edges.add(v4, v3, layer, Color.BLACK, 1)  # reversed: a=mirror(v2), b=mirror(v1)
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
	var l_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var far_edge := doc.edges.add(v3, v4, layer, Color.BLACK, 1)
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
	var t_edge := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var b_edge := doc.edges.add(v3, v4, layer, Color.BLACK, 1)
	var t := doc.edges.get_edge(t_edge)
	t.curve = EdgeData.CurveKind.QUAD
	t.cp1 = Vector2(3, 1)
	TopologyOps.mirror_edge_curves(doc, [t_edge, b_edge], TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	var b := doc.edges.get_edge(b_edge)
	assert_eq(b.curve, EdgeData.CurveKind.QUAD)
	assert_eq(b.cp1, Vector2(3, -1))


func test_is_standalone_edge_true_for_line_false_for_face_boundary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], layer, Color.BLACK, 1)
	var line_eid: int = TopologyOps.layer_shapes(doc, layer)[1]["seed_id"]
	for eid in boundary:
		assert_false(TopologyOps.is_standalone_edge(doc, eid))
	assert_true(TopologyOps.is_standalone_edge(doc, line_eid))
	assert_false(TopologyOps.is_standalone_edge(doc, -1))


func test_standalone_chain_containing_finds_whole_chain_from_any_segment() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0), Vector2i(2, 2)], layer, Color.BLACK, 1)
	var full_chain: Array[int] = TopologyOps.layer_shapes(doc, layer)[0]["edge_ids"]
	assert_size(full_chain, 2)
	var from_second := TopologyOps.standalone_chain_containing(doc, full_chain[1])
	assert_eq(from_second.size(), 2)
	assert_true(from_second.has(full_chain[0]))
	assert_true(from_second.has(full_chain[1]))


func test_standalone_chain_containing_empty_for_face_boundary_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	assert_eq(TopologyOps.standalone_chain_containing(doc, boundary[0]), [] as Array[int])


## --- "Group" = a sub-layer (see CLAUDE.md "Groups are sub-layers") -------------------------------
## create_group creates a sub-layer of `layer_id` and reassigns every selected member onto it via
## move_shape_to_layer -- no separate GroupData/group_id bookkeeping anymore, so it inherits
## opacity/color-tag/delete/rename/reorder/merge-down for free.

func test_create_group_creates_sublayer_and_reassigns_every_member_chain() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10), Vector2i(12, 12)], layer, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var sub_id := TopologyOps.create_group(doc, layer, member_seeds, "My Group")
	assert_ne(sub_id, -1)
	assert_true(doc.layers.is_sub_layer(sub_id))
	assert_eq(doc.layers.get_layer(sub_id).parent_id, layer)
	assert_eq(doc.layers.get_layer(sub_id).name, "My Group")
	for shape in shapes:
		for eid in shape["edge_ids"]:
			assert_eq(doc.edges.get_edge(eid).layer, sub_id)


func test_create_group_refuses_fewer_than_two_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	var seed_id: int = TopologyOps.layer_shapes(doc, layer)[0]["seed_id"]
	var member_seeds: Array[Dictionary] = [{"kind": SelectionModel.Kind.EDGE, "seed_id": seed_id}]
	assert_eq(TopologyOps.create_group(doc, layer, member_seeds, "Solo"), -1)


func test_create_group_refuses_non_standalone_member() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var boundary := TopologyOps.boundary_edge_ids(doc, fid)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], layer, Color.BLACK, 1)
	var line_eid: int = TopologyOps.layer_shapes(doc, layer)[1]["seed_id"]
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": boundary[0]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": line_eid},
	]
	assert_eq(TopologyOps.create_group(doc, layer, member_seeds, "Bad"), -1)


func test_create_group_refuses_member_on_different_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], other, Color.BLACK, 1)
	var seed_a: int = TopologyOps.layer_shapes(doc, layer)[0]["seed_id"]
	var seed_b: int = TopologyOps.layer_shapes(doc, other)[0]["seed_id"]
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": seed_a},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": seed_b},
	]
	assert_eq(TopologyOps.create_group(doc, layer, member_seeds, "Bad"), -1)


## The one-level-of-nesting cap sub-layers already enforce (LayerStore.add_sub_layer) carries
## straight through to "Group" -- you can't group shapes that already live on a sub-layer, since
## that would need a second nesting level.
func test_create_group_refuses_when_source_layer_is_already_a_sub_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	var sub_id := TopologyOps.create_group(doc, layer, [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	], "")
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], sub_id, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], sub_id, Color.BLACK, 1)
	var sub_shapes := TopologyOps.layer_shapes(doc, sub_id)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": sub_shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": sub_shapes[1]["seed_id"]},
	]
	assert_eq(TopologyOps.create_group(doc, sub_id, member_seeds, "Nested"), -1)


func test_ungroup_moves_chain_members_back_to_parent_and_removes_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes[1]["seed_id"]},
	]
	var sub_id := TopologyOps.create_group(doc, layer, member_seeds, "")
	TopologyOps.ungroup(doc, sub_id)
	assert_false(doc.layers.has(sub_id))
	for shape in shapes:
		for eid in shape["edge_ids"]:
			assert_eq(doc.edges.get_edge(eid).layer, layer)


## Grouping a face moves its boundary edges' layer along with it (move_shape_to_layer's usual
## shape_component-based move) -- unlike the old GroupData scheme, where a grouped face's boundary
## edges were deliberately left unstamped.
func test_create_group_accepts_mixed_face_and_edge_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	TopologyOps.add_open_polyline(doc, [Vector2i(20, 20), Vector2i(22, 20)], layer, Color.BLACK, 1)
	var line_eid: int = TopologyOps.layer_shapes(doc, layer)[1]["seed_id"]
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": line_eid},
	]
	var sub_id := TopologyOps.create_group(doc, layer, member_seeds, "Mixed")
	assert_ne(sub_id, -1)
	assert_eq(doc.faces.get_face(fid).layer, sub_id)
	assert_eq(doc.edges.get_edge(line_eid).layer, sub_id)
	for eid in TopologyOps.boundary_edge_ids(doc, fid):
		assert_eq(doc.edges.get_edge(eid).layer, sub_id)


func test_create_group_accepts_two_face_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE, Color.BLACK, 2)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_a},
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_b},
	]
	var sub_id := TopologyOps.create_group(doc, layer, member_seeds, "Faces")
	assert_ne(sub_id, -1)
	assert_eq(doc.faces.get_face(fid_a).layer, sub_id)
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)


func test_create_group_refuses_nonexistent_face_seed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid},
		{"kind": SelectionModel.Kind.FACE, "seed_id": 9999},
	]
	assert_eq(TopologyOps.create_group(doc, layer, member_seeds, "Bad"), -1)


func test_create_group_refuses_face_on_different_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var other := doc.layers.add("Other")
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, other, Color.BLUE, Color.BLACK, 2)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_a},
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_b},
	]
	assert_eq(TopologyOps.create_group(doc, layer, member_seeds, "Bad"), -1)


func test_ungroup_moves_face_members_back_to_parent_and_removes_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE, Color.BLACK, 2)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_a},
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_b},
	]
	var sub_id := TopologyOps.create_group(doc, layer, member_seeds, "")
	TopologyOps.ungroup(doc, sub_id)
	assert_false(doc.layers.has(sub_id))
	assert_eq(doc.faces.get_face(fid_a).layer, layer)
	assert_eq(doc.faces.get_face(fid_b).layer, layer)


## --- "Merge Lines" (Layers panel multi-select, ≥2 EDGE-kind rows) --------------------------------
## merge_lines welds disconnected lines into one chain, joining the nearest free-endpoint pair at a
## time (merge_vertices, averaged position), until every selected line is stitched into one.

func test_merge_lines_welds_two_disconnected_lines_at_the_average_of_their_nearest_ends() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(4, 0), Vector2i(6, 0)], layer, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	var seed_ids: Array[int] = [shapes[0]["seed_id"], shapes[1]["seed_id"]]
	var result_eid := TopologyOps.merge_lines(doc, seed_ids)
	assert_ne(result_eid, -1)
	var chain := TopologyOps.standalone_chain_containing(doc, result_eid)
	assert_size(chain, 2)  # the two original edges, now sharing one welded vertex
	var positions: Array[Vector2] = []
	for eid in chain:
		var e := doc.edges.get_edge(eid)
		positions.append(doc.vertices.get_pos(e.a))
		positions.append(doc.vertices.get_pos(e.b))
	assert_true(positions.has(Vector2(0, 0)))  # untouched far end of line A
	assert_true(positions.has(Vector2(6, 0)))  # untouched far end of line B
	assert_true(positions.has(Vector2(3, 0)))  # (2,0) and (4,0) welded to their average


func test_merge_lines_chains_three_lines_together_by_nearest_neighbor() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(3, 0), Vector2i(5, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 0), Vector2i(12, 0)], layer, Color.BLACK, 1)
	var shapes := TopologyOps.layer_shapes(doc, layer)
	var seed_ids: Array[int] = [shapes[0]["seed_id"], shapes[1]["seed_id"], shapes[2]["seed_id"]]
	var result_eid := TopologyOps.merge_lines(doc, seed_ids)
	assert_ne(result_eid, -1)
	var chain := TopologyOps.standalone_chain_containing(doc, result_eid)
	assert_size(chain, 3)
	var positions: Array[Vector2] = []
	for eid in chain:
		var e := doc.edges.get_edge(eid)
		positions.append(doc.vertices.get_pos(e.a))
		positions.append(doc.vertices.get_pos(e.b))
	assert_true(positions.has(Vector2(0, 0)))
	assert_true(positions.has(Vector2(12, 0)))
	assert_true(positions.has(Vector2(2.5, 0)))  # (2,0)+(3,0) welded first (nearest pair)
	assert_true(positions.has(Vector2(7.5, 0)))  # (5,0)+(10,0) welded second


func test_merge_lines_refuses_fewer_than_two_lines() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	var seed_id: int = TopologyOps.layer_shapes(doc, layer)[0]["seed_id"]
	assert_eq(TopologyOps.merge_lines(doc, [seed_id]), -1)


## A closed loop has no free endpoints (every vertex degree 2) -- left untouched, nothing
## unambiguous to weld. With only one other (open) line selected, fewer than 2 mergeable chains
## remain, so the whole call is a no-op.
func test_merge_lines_skips_a_closed_loop_and_no_ops_when_nothing_else_is_mergeable() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(2, 0))
	var v2 := doc.vertices.add(Vector2(1, 2))
	var loop_eid := doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v2, v0, layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.BLACK, 1)
	var line_eid: int = TopologyOps.layer_shapes(doc, layer)[1]["seed_id"]
	assert_eq(TopologyOps.merge_lines(doc, [loop_eid, line_eid]), -1)
	assert_eq(doc.edges.ids_in_layer(layer).size(), 4)  # nothing removed


## "Convert to Lines" discards the face outright and reborns its 4 boundary edges as fully
## independent lines (confirmed design: corners split, not one shared-vertex closed polyline) --
## 8 fresh vertices, not 4 shared ones, and the original face/edges/vertices are gone.
func test_convert_shape_to_lines_splits_boundary_into_independent_lines_on_new_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	var orig_edge_ids: Array = TopologyOps.boundary_edge_ids(doc, fid)
	var orig_vertex_ids: Array = doc.faces.get_face(fid).loop
	var sub_id := TopologyOps.convert_shape_to_lines(doc, fid)
	assert_ne(sub_id, -1)
	assert_false(doc.faces.has(fid))
	assert_true(doc.layers.is_sub_layer(sub_id))
	assert_eq(doc.layers.get_layer(sub_id).parent_id, layer)
	for eid in orig_edge_ids:
		assert_false(doc.edges.has(int(eid)))
	for vid in orig_vertex_ids:
		assert_false(doc.vertices.has(int(vid)))
	var new_edge_ids := doc.edges.ids_in_layer(sub_id)
	assert_eq(new_edge_ids.size(), 4)
	var seen_vertices: Dictionary = {}
	for eid in new_edge_ids:
		var e := doc.edges.get_edge(eid)
		assert_false(seen_vertices.has(e.a))
		seen_vertices[e.a] = true
		assert_false(seen_vertices.has(e.b))
		seen_vertices[e.b] = true
	assert_eq(seen_vertices.size(), 8)


func test_convert_shape_to_lines_refuses_when_layer_is_already_a_sub_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var sub_id := doc.layers.add_sub_layer(layer, "Sub")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, sub_id, Color.RED, Color.BLACK, 2)
	assert_eq(TopologyOps.convert_shape_to_lines(doc, fid), -1)
	assert_true(doc.faces.has(fid))


## Same shared-boundary-edge scenario test_delete_shape_keeps_edge_still_used_by_neighboring_face
## guards -- converting "Shape 2" (which shares one full boundary edge with still-existing "in")
## must leave that shared original edge/vertices completely untouched on their original layer, while
## still producing an independent cloned line for that segment on the new sub-layer.
func test_convert_shape_to_lines_keeps_edge_still_used_by_neighboring_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v0 := doc.vertices.add(Vector2(0, 0))
	var v1 := doc.vertices.add(Vector2(3, 0))
	var v2 := doc.vertices.add(Vector2(3, 3))
	var v3 := doc.vertices.add(Vector2(0, 3))
	var v4 := doc.vertices.add(Vector2(6, 0))
	var v5 := doc.vertices.add(Vector2(6, 3))
	var shared_eid := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.add(v3, v0, layer, Color.BLACK, 1)
	var face_in := doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, Color.RED)
	doc.edges.add(v4, v1, layer, Color.BLACK, 1)
	doc.edges.add(v5, v4, layer, Color.BLACK, 1)
	doc.edges.add(v2, v5, layer, Color.BLACK, 1)
	var face_shape2 := doc.faces.add(PackedInt32Array([v1, v4, v5, v2]), layer, Color.BLUE)

	var sub_id := TopologyOps.convert_shape_to_lines(doc, face_shape2)

	assert_ne(sub_id, -1)
	assert_false(doc.faces.has(face_shape2))
	assert_true(doc.faces.has(face_in))
	assert_true(doc.edges.has(shared_eid))
	assert_eq(doc.edges.get_edge(shared_eid).layer, layer)
	assert_true(doc.vertices.has(v1))
	assert_true(doc.vertices.has(v2))
	assert_eq(doc.edges.ids_in_layer(sub_id).size(), 4)


func test_convert_shape_to_lines_copies_style_and_curve_fields_onto_each_new_line() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.GREEN, 3.0)
	var src_eid: int = TopologyOps.boundary_edge_ids(doc, fid)[0]
	var src := doc.edges.get_edge(src_eid)
	src.curve = EdgeData.CurveKind.QUAD
	src.cp1 = Vector2(0.3, 0.1)
	var sub_id := TopologyOps.convert_shape_to_lines(doc, fid)
	var found_curved := false
	for eid in doc.edges.ids_in_layer(sub_id):
		var e := doc.edges.get_edge(eid)
		assert_eq(e.stroke, Color.GREEN)
		assert_eq(e.width, 3.0)
		if e.curve == EdgeData.CurveKind.QUAD:
			found_curved = true
			assert_eq(e.cp1, Vector2(0.3, 0.1))
	assert_true(found_curved)


func test_convert_shape_to_lines_carries_edge_gradient_onto_new_lines() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.GREEN, 3.0)
	var src_eid: int = TopologyOps.boundary_edge_ids(doc, fid)[0]
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(src_eid, eg)
	var sub_id := TopologyOps.convert_shape_to_lines(doc, fid)
	var found := false
	for eid in doc.edges.ids_in_layer(sub_id):
		var e := doc.edges.get_edge(eid)
		if e.gradient != null:
			found = true
			assert_eq(e.gradient.stops.size(), 2)
	assert_true(found)


## A "Group" sub-layer's shapes stop showing up in the ORIGINAL layer's layer_shapes list entirely
## once grouped -- they now belong to the new sub-layer's own list instead (same recursive rendering
## path any sub-layer's shapes use, no special GROUP-entry nesting needed anymore).
func test_layer_shapes_excludes_members_moved_to_a_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_open_polyline(doc, [Vector2i(0, 0), Vector2i(2, 0)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(10, 10), Vector2i(12, 10)], layer, Color.BLACK, 1)
	TopologyOps.add_open_polyline(doc, [Vector2i(30, 30), Vector2i(32, 30)], layer, Color.BLACK, 1)  # stays ungrouped
	var shapes_before := TopologyOps.layer_shapes(doc, layer)
	var member_seeds: Array[Dictionary] = [
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes_before[0]["seed_id"]},
		{"kind": SelectionModel.Kind.EDGE, "seed_id": shapes_before[1]["seed_id"]},
	]
	var sub_id := TopologyOps.create_group(doc, layer, member_seeds, "")

	var shapes := TopologyOps.layer_shapes(doc, layer)
	assert_size(shapes, 1)  # only the ungrouped third line is left on the original layer
	assert_eq(shapes[0]["kind"], SelectionModel.Kind.EDGE)
	var sub_shapes := TopologyOps.layer_shapes(doc, sub_id)
	assert_size(sub_shapes, 2)  # both grouped lines now live on the sub-layer instead


## Reassigning a shape's layer onto an existing "Group" sub-layer's own id (e.g. dragging a shape
## row onto the sub-layer's row in the Layers panel) is just an ordinary move_shape_to_layer call --
## the generic drag-a-shape-onto-a-layer path, no separate add_to_group entry point needed anymore.
func test_move_shape_to_layer_joins_an_existing_group_sublayer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE, Color.BLACK, 2)
	var fid_c := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN, Color.BLACK, 2)
	var sub_id := TopologyOps.create_group(doc, layer, [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_a},
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_c},
	], "")
	assert_ne(sub_id, -1)
	assert_true(TopologyOps.move_shape_to_layer(doc, SelectionModel.Kind.FACE, fid_b, sub_id))
	assert_eq(doc.faces.get_face(fid_b).layer, sub_id)


## Duplicating a "Group" sub-layer is just duplicate_layer -- it inherits that instead of the old
## GroupData scheme's own (1,1)-offset copy; the copy lands directly above the source in z-order
## with no offset, same as duplicating any layer. See CLAUDE.md "Groups are sub-layers" for why this
## is an accepted behavior change, not a bug.
func test_duplicate_layer_copies_a_group_sublayers_members() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED, Color.BLACK, 2)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE, Color.BLACK, 2)
	var sub_id := TopologyOps.create_group(doc, layer, [
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_a},
		{"kind": SelectionModel.Kind.FACE, "seed_id": fid_b},
	], "Pair")
	var faces_before := doc.faces.size()
	var new_sub_id := TopologyOps.duplicate_layer(doc, sub_id)
	assert_ne(new_sub_id, -1)
	assert_true(doc.layers.is_sub_layer(new_sub_id))
	assert_eq(doc.layers.get_layer(new_sub_id).parent_id, layer)
	assert_eq(doc.faces.size(), faces_before + 2)
	assert_eq(doc.faces.ids_in_layer(new_sub_id).size(), 2)

