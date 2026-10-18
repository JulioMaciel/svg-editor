extends "res://tests/framework/test_case.gd"
## ScaleOps (split out of topology_ops_test.gd).


func test_scale_target_scales_about_bbox_center_and_snaps_to_decimal_grid() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	assert_true(ScaleOps.scale_target(doc, target, 0.5))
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
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.EDGE, eid)
	ScaleOps.scale_target(doc, target, 0.5)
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
	var target := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	ScaleOps.scale_target(doc, target, 0.5)
	# bbox center (5, 5) -- p0 moves to 5 + (2-5)*0.5 = 3.5, p1 to 5 + (8-5)*0.5 = 6.5
	var scaled := doc.faces.get_face(fid).gradient
	assert_eq(scaled.p0, Vector2(3.5, 5))
	assert_eq(scaled.p1, Vector2(6.5, 5))


func test_can_scale_target_false_below_two_vertices_or_nonpositive_factor() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	assert_false(ScaleOps.can_scale_target(doc, {"vertices": [v1], "edges": [], "faces": []}, 0.5))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_false(ScaleOps.can_scale_target(doc, target, 0.0))
	assert_false(ScaleOps.can_scale_target(doc, target, -1.0))
	assert_true(ScaleOps.can_scale_target(doc, target, 1.0))


## The minimum-size rule: shrinking two vertices far enough that they'd land on the SAME 0.1
## decimal-grid point is refused outright rather than silently welding them together.
func test_can_scale_target_false_when_shrink_would_collide_on_decimal_grid() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	# bbox center (0.5, 0) -- factor 0.05 puts both v1 and v2 within 0.05 of center, snapping both
	# to the same 0.1 point (0.5, 0).
	assert_false(ScaleOps.can_scale_target(doc, target, 0.05))
	# factor 0.5 keeps them a full 0.1 apart (0.0 vs 0.1) -- distinct, so legal.
	assert_true(ScaleOps.can_scale_target(doc, target, 0.5))


func test_scale_target_refuses_and_mutates_nothing_on_illegal_shrink() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_false(ScaleOps.scale_target(doc, target, 0.05))
	assert_eq(doc.vertices.get_pos(v1), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(v2), Vector2(1, 0))


func test_scale_whole_document_compensates_px_per_cell_and_tile_period() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(2, 3))
	var v2 := doc.vertices.add(Vector2i(5, 3))
	TopologyOps.connect_vertices(doc, v1, v2, 0)
	doc.tile_period = 16
	doc.px_per_cell = 16
	assert_true(ScaleOps.scale_whole_document(doc, 2.0))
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
	ScaleOps.scale_whole_document(doc, 2.0)
	assert_eq(doc.tile_period, 0)


func test_scale_whole_document_false_when_whole_doc_target_illegal() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))  # only 1 vertex -- can_scale_target refuses (needs 2+)
	assert_false(ScaleOps.scale_whole_document(doc, 2.0))


func test_scale_document_around_scales_vertices_and_curve_offsets() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(2, 3))
	var v2 := doc.vertices.add(Vector2(6, 3))
	var eid := TopologyOps.connect_vertices(doc, v1, v2, 0)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, -1.0)
	ScaleOps.scale_document_around(doc, Vector2(4, 3), 2.0)
	assert_eq(doc.vertices.get_pos(v1), Vector2(0, 3))
	assert_eq(doc.vertices.get_pos(v2), Vector2(8, 3))
	assert_eq(e.cp1, Vector2(1.0, -2.0))


func test_scale_document_around_rounds_vertices_to_nearest_whole_cell() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(9, 9))
	ScaleOps.scale_document_around(doc, Vector2.ZERO, 1.1)
	assert_eq(doc.vertices.get_pos(v1), Vector2(10, 10))  # 9.9 rounds up, not truncated


func test_centroid_and_radius_of_square() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var cr := ScaleOps.centroid_and_radius(doc, doc.vertices.ids())
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	assert_lt(center.distance_to(Vector2(8, 8)), 0.001)
	assert_lt(absf(radius - Vector2(4, 4).length()), 0.001)


func test_centroid_and_radius_empty_input() -> void:
	var doc := AssetDocument.new()
	var cr := ScaleOps.centroid_and_radius(doc, [])
	assert_eq(cr["center"], Vector2.ZERO)
	assert_eq(cr["radius"], 0.0)


func test_commit_duplicate_scaled_uniform_scales_positions_and_carries_curve_and_gradient() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var eid: int = TopologyQueries.boundary_edge_ids(doc, fid)[0]
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -1.0)
	var g := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(2, 2)))
	doc.faces.set_gradient(fid, g)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var factor := (radius - 1.0) / radius
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, center, radius, 1.0, ScaleOps.ScaleMode.UNIFORM)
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


func test_commit_duplicate_scaled_scales_outline_width_by_the_same_factor() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_outline(fid, 2.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var factor := (radius - 1.0) / radius
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, center, radius, 1.0, ScaleOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	var new_face := doc.faces.get_face(int(new_faces[0]))
	assert_eq(new_face.outline_color, Color.BLUE)
	assert_lt(absf(new_face.outline_width - 2.0 * factor), 0.001)


## A custom-named source face carries its name onto the duplicate, bumped with an incremental
## suffix -- an unnamed source ("") leaves the duplicate unnamed too (its "Shape N" label is a
## transient per-layer row index, nothing stable to copy).
func test_commit_duplicate_scaled_names_copy_named_faces_with_incremental_suffix() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.get_face(fid).name = "Chair"
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_face(int(new_faces[0])).name, "Chair_2")


## Duplicating an already-suffixed copy bumps the existing counter instead of stacking a second one.
func test_commit_duplicate_scaled_names_bump_existing_counter_not_stack_suffixes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.get_face(fid).name = "Chair_2"
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_face(int(new_faces[0])).name, "Chair_3")


## An unnamed source stays unnamed on the duplicate.
func test_commit_duplicate_scaled_leaves_unnamed_face_unnamed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_face(int(new_faces[0])).name, "")


## Plain carry, no opposite -- shapes have no auto-swap (unlike LayerData.side).
func test_commit_duplicate_scaled_carries_side_tag_verbatim() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side(fid, "left")
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_side(int(new_faces[0])), "left")


## Same plain carry-over, for the vertical and radial axes.
func test_commit_duplicate_scaled_carries_side_v_and_side_r_verbatim() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.faces.set_side_v(fid, "top")
	doc.faces.set_side_r(fid, "inner")
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
	var new_faces: Array = new_ids["faces"]
	assert_eq(doc.faces.get_side_v(int(new_faces[0])), "top")
	assert_eq(doc.faces.get_side_r(int(new_faces[0])), "inner")


func test_commit_duplicate_scaled_negative_shrink_grows_bigger_than_original() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var factor := (radius - -2.0) / radius  # negative shrink -> factor > 1, grows the duplicate
	assert_gt(factor, 1.0)
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, center, radius, -2.0, ScaleOps.ScaleMode.UNIFORM)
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
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fA)
	var comp_faces: Array = comp["faces"]
	assert_size(comp["vertices"], 6)
	assert_size(comp["edges"], 7)
	assert_has_all(comp_faces, [fA, fB])
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
	assert_size(new_ids["vertices"], 6)  # not 8 or more -- shared vertices cloned exactly once
	assert_eq(doc.vertices.size(), 12)
	assert_eq(doc.edges.size(), 14)
	assert_eq(doc.faces.size(), 4)


func test_preview_scaled_geometry_inset_shrinks_square_by_distance() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var geo := ScaleOps.preview_scaled_geometry(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.INSET)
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
	var eid: int = TopologyQueries.boundary_edge_ids(doc, fid)[0]
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -1.0)
	doc.curved_faces = true
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var geo := ScaleOps.preview_scaled_geometry(doc, comp, cr["center"], cr["radius"], 1.0, ScaleOps.ScaleMode.UNIFORM)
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
	var cr := ScaleOps.centroid_and_radius(doc, ids)
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	assert_eq(center, Vector2(1.25, 0.0))
	assert_eq(radius, 4.75)
	var shrink := -4.75  # factor = (radius - shrink) / radius = 2.0 exactly

	var snap_ids: Array = ScaleOps.commit_duplicate_scaled(doc, target, center, radius, shrink, ScaleOps.ScaleMode.UNIFORM, false)["vertices"]
	var snap_x: Array = []
	for nid in snap_ids:
		snap_x.append(doc.vertices.get_pos(int(nid)).x)
	assert_eq(snap_x, [-7.0, -1.0, 3.0, 11.0])

	var free_ids: Array = ScaleOps.commit_duplicate_scaled(doc, target, center, radius, shrink, ScaleOps.ScaleMode.UNIFORM, true)["vertices"]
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
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var geo := ScaleOps.preview_scaled_geometry(doc, comp, center, radius, 1.3, ScaleOps.ScaleMode.UNIFORM, false)
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, center, radius, 1.3, ScaleOps.ScaleMode.UNIFORM, false)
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
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var cr := ScaleOps.centroid_and_radius(doc, comp["vertices"])
	var center: Vector2 = cr["center"]
	var radius: float = cr["radius"]
	var geo := ScaleOps.preview_scaled_geometry(doc, comp, center, radius, 1.3, ScaleOps.ScaleMode.UNIFORM, true)
	var new_ids := ScaleOps.commit_duplicate_scaled(doc, comp, center, radius, 1.3, ScaleOps.ScaleMode.UNIFORM, true)
	var new_face := doc.faces.get_face(int((new_ids["faces"] as Array)[0]))
	var preview_pts: PackedVector2Array = (geo["faces"] as Array)[0]
	assert_eq(preview_pts.size(), new_face.loop.size())
	for i in preview_pts.size():
		var committed := Vector2(doc.vertices.get_pos(new_face.loop[i]))
		assert_eq(preview_pts[i], committed)


func test_scale_target_about_an_explicit_pivot() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2(4, 4))
	var v2 := doc.vertices.add(Vector2(8, 4))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_true(ScaleOps.scale_target(doc, target, 0.5, Vector2.ZERO))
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
	assert_true(ScaleOps.can_scale_target(doc, {"vertices": [a, b, twin], "edges": [], "faces": []}, 0.5))
	var c := doc.vertices.add(Vector2(0.1, 0))
	assert_false(ScaleOps.can_scale_target(doc, {"vertices": [a, c], "edges": [], "faces": []}, 0.05, Vector2.ZERO))


## Mirror/duplicate leave float noise between logically coincident vertices (a real asset has 26.3
## next to 26.19999) -- that is still ONE position, not a weld.
func test_can_scale_target_treats_float_noise_as_the_same_position() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(26.3, 57.2))
	var noisy := doc.vertices.add(Vector2(26.3, 57.19999))
	assert_true(ScaleOps.can_scale_target(doc, {"vertices": [a, b, noisy], "edges": [], "faces": []}, 0.5))


func test_scale_target_unchecked_skips_only_the_weld_test() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var target := {"vertices": [v1, v2], "edges": [], "faces": []}
	assert_false(ScaleOps.scale_target(doc, target, 0.05))
	assert_true(ScaleOps.scale_target(doc, target, 0.05, ScaleOps.NO_PIVOT, false))
	assert_false(ScaleOps.scale_target(doc, target, 0.0, ScaleOps.NO_PIVOT, false))
	assert_false(ScaleOps.scale_target(doc, {"vertices": [], "edges": [], "faces": []}, 0.5,
		ScaleOps.NO_PIVOT, false))


func test_scale_whole_document_scales_face_and_line_outline_widths() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var c := doc.vertices.add(Vector2(10, 10))
	doc.edges.add(a, b, layer)
	doc.edges.add(b, c, layer)
	doc.edges.add(c, a, layer)
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.RED)
	doc.faces.set_outline(fid, 2.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var line_id := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.set_outline_width(line_id, 1.0)
	assert_true(ScaleOps.scale_whole_document(doc, 0.5))
	assert_eq(doc.faces.get_face(fid).outline_width, 1.0)
	assert_eq(doc.lines.get_line(line_id).outline_width, 0.5)


## A layer's Layer Outline recipe is in grid cells, so it scales with the art (widths / gap / cracks / merge x factor,
## min piece x factor^2) while px_per_cell is still compensated as before: the rim keeps its export-pixel size.
func test_scale_whole_document_scales_a_layers_outline_recipe_and_compensates_px_per_cell() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var c := doc.vertices.add(Vector2(10, 10))
	doc.edges.add(a, b, layer)
	doc.edges.add(b, c, layer)
	doc.edges.add(c, a, layer)
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.RED)
	var recipe := doc.layers.get_layer(layer).outline
	recipe.rings[0].width_cells = 0.5
	recipe.rings.append(OutlineRecipe.Ring.new(0.25, Color.BLUE))
	recipe.gap_fill_cells = 0.5
	recipe.cracks_cells = 2.0
	recipe.merge_cells = 1.0
	recipe.min_piece_cells2 = 4.0
	var rim_px_before := recipe.rings[0].width_cells * float(doc.px_per_cell)
	assert_true(ScaleOps.scale_whole_document(doc, 0.5))
	assert_eq(doc.px_per_cell, 32, "px_per_cell is compensated exactly as before")
	assert_eq(recipe.rings[0].width_cells, 0.25)
	assert_eq(recipe.rings[1].width_cells, 0.125)
	assert_eq(recipe.gap_fill_cells, 0.25)
	assert_eq(recipe.cracks_cells, 1.0)
	assert_eq(recipe.merge_cells, 0.5)
	assert_eq(recipe.min_piece_cells2, 1.0)
	assert_eq(recipe.rings[0].color, OutlineRecipe.DEFAULT_COLOR)
	assert_eq(recipe.rings[0].width_cells * float(doc.px_per_cell), rim_px_before, "the rim keeps its export-pixel width")


func test_scale_whole_document_scales_instance_anchors() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var c := doc.vertices.add(Vector2(10, 10))
	var fid := doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.RED)
	var f := doc.faces.get_face(fid)
	f.instance_of = 99  # marks it an instance; the anchor is ABSOLUTE, so it must scale about the pivot
	f.instance_offset = Vector2(10, 20)
	doc.layers.get_layer(layer).instance_of = 98
	doc.layers.get_layer(layer).instance_offset = Vector2(8, 8)
	assert_true(ScaleOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(f.instance_offset, Vector2(5, 10))

	assert_eq(doc.layers.get_layer(layer).instance_offset, Vector2(4, 4))


func test_scale_whole_document_leaves_a_non_instance_anchor_alone() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(10, 0))
	var fid := doc.faces.add(PackedInt32Array([a, b]), layer, Color.RED)
	doc.faces.get_face(fid).instance_offset = Vector2(10, 20)  # stale value on a non-instance
	assert_true(ScaleOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(doc.faces.get_face(fid).instance_offset, Vector2(10, 20))


func test_scale_whole_document_scales_the_reference_rect_about_the_pivot() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2(0, 0))
	doc.vertices.add(Vector2(10, 0))
	doc.reference.rect = Rect2(4, 4, 8, 8)
	assert_true(ScaleOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(doc.reference.rect, Rect2(2, 2, 4, 4))


func test_scale_whole_document_pivot_keeps_a_tile_period_frame_anchored_at_the_origin() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(32, 32))
	assert_true(ScaleOps.scale_whole_document(doc, 0.5, Vector2.ZERO))
	assert_eq(doc.tile_period, 16)
	assert_eq(doc.vertices.get_pos(a), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(b), Vector2(16, 16))


# --- split_edge_exact ---------------------------------------------------------
