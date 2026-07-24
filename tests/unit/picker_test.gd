extends "res://tests/framework/test_case.gd"
## Picker: priority vertex > edge > face, and NONE on empty space (pan=0, zoom=1, cell=24).
## Also: gradient stop markers (nudged off the raw axis so they don't collide with the p0/p1
## handle hit-test) and gradient-axis-line hit-testing (for on-canvas "click to add a stop").


func _gradient_face(doc: AssetDocument, p0: Vector2, p1: Vector2, stops: Array = [[0.0, Color.RED], [1.0, Color.BLUE]]) -> int:
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.p0 = p0
	fg.p1 = p1
	fg.stops.clear()
	for pair in stops:
		fg.add_stop(pair[0], pair[1])
	doc.faces.set_gradient(f, fg)
	return f


func test_gradient_stop_screen_points_offset_from_raw_axis() -> void:
	var doc := AssetDocument.new()
	var f := _gradient_face(doc, Vector2(1, 1), Vector2(3, 1))
	var pts := Picker.gradient_stop_screen_points(doc, Vector2.ZERO, 1.0, 24.0, f)
	var raw_p0 := GridSnapper.world_to_screen(Vector2(1, 1), Vector2.ZERO, 1.0, 24.0)
	assert_ne(pts[0], raw_p0)
	assert_eq(pts[0].distance_to(raw_p0), Picker.GRADIENT_STOP_OFFSET_PX)


func test_nearest_gradient_stop_hits_offset_marker() -> void:
	var doc := AssetDocument.new()
	var f := _gradient_face(doc, Vector2(1, 1), Vector2(3, 1))
	var pts := Picker.gradient_stop_screen_points(doc, Vector2.ZERO, 1.0, 24.0, f)
	var hit := Picker.nearest_gradient_stop(doc, pts[0], Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["stop_idx"], 0)


func test_nearest_gradient_stop_miss_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var f := _gradient_face(doc, Vector2(1, 1), Vector2(3, 1))
	var hit := Picker.nearest_gradient_stop(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["stop_idx"], -1)


## Regression: a stop at offset 0.0 sits at the same world point as the p0 axis handle, but the
## two must stay hit-test-distinguishable (see GRADIENT_STOP_OFFSET_PX) or the axis handle would
## be permanently ungrabbable.
func test_stop_at_offset_zero_and_p0_handle_are_hit_test_distinguishable() -> void:
	var doc := AssetDocument.new()
	var f := _gradient_face(doc, Vector2(1, 1), Vector2(3, 1))
	var p0_screen := GridSnapper.world_to_screen(Vector2(1, 1), Vector2.ZERO, 1.0, 24.0)
	var handle_hit := Picker.nearest_gradient_handle(doc, p0_screen, Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(handle_hit["handle_idx"], 0)
	var stop_hit := Picker.nearest_gradient_stop(doc, p0_screen, Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(stop_hit["stop_idx"], -1)


func test_gradient_axis_hit_on_chord_returns_t() -> void:
	var doc := AssetDocument.new()
	var f := _gradient_face(doc, Vector2(0, 0), Vector2(4, 0))
	var mid_screen := GridSnapper.world_to_screen(Vector2(2, 0), Vector2.ZERO, 1.0, 24.0)
	var hit := Picker.gradient_axis_hit(doc, mid_screen, Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_true(hit["hit"])
	assert_eq(hit["t"], 0.5)


func test_gradient_axis_hit_miss_far_from_line() -> void:
	var doc := AssetDocument.new()
	var f := _gradient_face(doc, Vector2(0, 0), Vector2(4, 0))
	var hit := Picker.gradient_axis_hit(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_false(hit["hit"])


func test_picks_vertex_near_point() -> void:
	var doc := AssetDocument.new()
	var v := doc.vertices.add(Vector2i(1, 0))  # screen (24, 0)
	var hit := Picker.pick(doc, Vector2(25, 1), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)
	assert_eq(hit["id"], v)


func test_picks_edge_when_no_vertex() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))   # screen (0,0)-(96,0)
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)  # midpoint, off vertices
	assert_eq(hit["kind"], SelectionModel.Kind.EDGE)
	assert_eq(hit["id"], e)


func test_picks_face_inside() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))   # triangle screen (0,0)(96,0)(96,96)
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.GREEN)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.FACE)
	assert_eq(hit["id"], f)


func test_none_on_empty_space() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(0, 0))
	var hit := Picker.pick(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_hidden_layer_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.layers.set_visible(layer, false)
	# point inside the (now hidden) triangle but >9px from any vertex
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_locked_layer_face_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	doc.layers.set_locked(layer, true)
	var hit := Picker.pick(doc, Vector2(70, 30), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], Picker.NONE)


func test_locked_layer_edge_not_picked() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(a, b, layer, Color.WHITE, 1)
	doc.layers.set_locked(layer, true)
	var hit := Picker.pick(doc, Vector2(48, 2), Vector2.ZERO, 1.0, 24.0, 9.0)  # edge midpoint
	assert_eq(hit["kind"], Picker.NONE)


func test_picks_curved_edge_along_its_bow_not_chord() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.QUAD
	edge.cp1 = Vector2(0, 3)  # control point at grid (4,3); the curve itself peaks halfway there,
	# at grid (4,1.5) -> screen (96,36) (a quadratic bezier's midpoint is 1/4 p0 + 1/2 p1 + 1/4 p2)
	var on_chord := Picker.pick(doc, Vector2(96, 2), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(on_chord["kind"], Picker.NONE)  # the chord itself is empty now — the edge bowed away
	var on_bow := Picker.pick(doc, Vector2(96, 36), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(on_bow["kind"], SelectionModel.Kind.EDGE)
	assert_eq(on_bow["id"], e)


func test_nearest_curve_handle_straight_edge_is_chord_midpoint() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, [e])  # midpoint (4,0)
	assert_eq(hit["edge_id"], e)
	assert_eq(hit["handle_idx"], 0)


func test_nearest_curve_handle_respects_scope() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var hit := Picker.nearest_curve_handle(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, [])  # not in scope
	assert_eq(hit["edge_id"], -1)


func test_nearest_gradient_handle_hits_p0_and_p1() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.new()
	fg.p0 = Vector2(1, 1)  # screen (24,24)
	fg.p1 = Vector2(3, 1)  # screen (72,24)
	doc.faces.set_gradient(f, fg)
	var hit0 := Picker.nearest_gradient_handle(doc, Vector2(24, 24), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit0["handle_idx"], 0)
	var hit1 := Picker.nearest_gradient_handle(doc, Vector2(72, 24), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit1["handle_idx"], 1)


func test_nearest_gradient_handle_miss_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	doc.faces.set_gradient(f, FaceGradient.new())
	var hit := Picker.nearest_gradient_handle(doc, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["handle_idx"], -1)


func test_nearest_gradient_handle_no_gradient_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var hit := Picker.nearest_gradient_handle(doc, Vector2(0, 0), Vector2.ZERO, 1.0, 24.0, 9.0, f)
	assert_eq(hit["handle_idx"], -1)


func test_light_anchor_point_returns_stored_position() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(3, 5)
	assert_eq(Picker.light_anchor(doc, l), Vector2(3, 5))


## A SUN's anchor is derived (doc content-bbox center via ExportBounds), never stored -- an empty
## doc's fallback bbox is Rect2i(0,0,1,1) (ExportBounds.EMPTY_FALLBACK_CELLS), so the center is (0.5,0.5).
func test_light_anchor_sun_is_derived_from_empty_doc_bbox() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "Sun", LightData.Kind.SUN)
	assert_eq(Picker.light_anchor(doc, l), Vector2(0.5, 0.5))


func test_nearest_light_anchor_hits_nearest_light() -> void:
	var doc := AssetDocument.new()
	var near := LightData.new(0, "Near", LightData.Kind.POINT)
	near.position = Vector2(1, 1)
	var far := LightData.new(1, "Far", LightData.Kind.POINT)
	far.position = Vector2(10, 10)
	var lights: Array[LightData] = [near, far]
	var screen := GridSnapper.world_to_screen(Vector2(1, 1), Vector2.ZERO, 1.0, 24.0)
	var hit := Picker.nearest_light_anchor(doc, lights, screen, Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit, 0)


func test_nearest_light_anchor_miss_returns_minus_one() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(1, 1)
	var lights: Array[LightData] = [l]
	var hit := Picker.nearest_light_anchor(doc, lights, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit, -1)


func test_nearest_light_handle_point_hits_move_at_anchor() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(2, 2)
	var screen := GridSnapper.world_to_screen(Vector2(2, 2), Vector2.ZERO, 1.0, 24.0)
	var hit := Picker.nearest_light_handle(doc, l, screen, Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit, Picker.LightHandle.MOVE)


func test_nearest_light_handle_point_hits_outer_then_inner_ring() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(0, 0)
	l.inner_radius = 1.0
	l.outer_radius = 3.0
	var outer_screen := GridSnapper.world_to_screen(Vector2(3, 0), Vector2.ZERO, 1.0, 24.0)
	assert_eq(Picker.nearest_light_handle(doc, l, outer_screen, Vector2.ZERO, 1.0, 24.0, 9.0), Picker.LightHandle.RESIZE_OUTER)
	var inner_screen := GridSnapper.world_to_screen(Vector2(1, 0), Vector2.ZERO, 1.0, 24.0)
	assert_eq(Picker.nearest_light_handle(doc, l, inner_screen, Vector2.ZERO, 1.0, 24.0, 9.0), Picker.LightHandle.RESIZE_INNER)


func test_nearest_light_handle_point_miss_returns_none() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "L", LightData.Kind.POINT)
	l.position = Vector2(0, 0)
	l.inner_radius = 1.0
	l.outer_radius = 3.0
	var hit := Picker.nearest_light_handle(doc, l, Vector2(500, 500), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit, Picker.LightHandle.NONE)


func test_nearest_light_handle_sun_hits_rotate_at_arrow_tip() -> void:
	var doc := AssetDocument.new()
	var l := LightData.new(0, "Sun", LightData.Kind.SUN)
	l.direction = 0.0
	var anchor := Picker.light_anchor(doc, l)
	var tip := anchor + Vector2(Picker.SUN_ARROW_LEN_CELLS, 0.0)
	var tip_screen := GridSnapper.world_to_screen(tip, Vector2.ZERO, 1.0, 24.0)
	var hit := Picker.nearest_light_handle(doc, l, tip_screen, Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit, Picker.LightHandle.ROTATE)


func test_nearest_light_handle_sun_miss_at_its_own_anchor() -> void:
	# A SUN has no MOVE handle -- its anchor point itself must not hit-test as anything.
	var doc := AssetDocument.new()
	var l := LightData.new(0, "Sun", LightData.Kind.SUN)
	var anchor_screen := GridSnapper.world_to_screen(Picker.light_anchor(doc, l), Vector2.ZERO, 1.0, 24.0)
	var hit := Picker.nearest_light_handle(doc, l, anchor_screen, Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit, Picker.LightHandle.NONE)


func test_pick_skips_slave_vertex_when_mirror_on() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(6, 0))   # slave side of region [0,8] (midline=4), screen (144, 0)
	var hit := Picker.pick(doc, Vector2(144, 0), Vector2.ZERO, 1.0, 24.0, 9.0, Rect2i(0, 0, 8, 8))
	assert_eq(hit["kind"], Picker.NONE)


func test_pick_skips_slave_edge_and_face_when_mirror_on() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2i(6, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var c := doc.vertices.add(Vector2i(8, 4))
	doc.edges.add(a, b, layer, Color.WHITE, 1)
	doc.faces.add(PackedInt32Array([a, b, c]), layer, Color.GREEN)
	var region := Rect2i(0, 0, 8, 8)
	var edge_hit := Picker.pick(doc, Vector2(168, 0), Vector2.ZERO, 1.0, 24.0, 9.0, region)  # edge midpoint
	assert_eq(edge_hit["kind"], Picker.NONE)
	var face_hit := Picker.pick(doc, Vector2(180, 30), Vector2.ZERO, 1.0, 24.0, 9.0, region)  # inside triangle
	assert_eq(face_hit["kind"], Picker.NONE)


func test_on_axis_vertex_pickable_with_mirror_on() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(4, 0))  # exactly on midline=4, screen (96, 0)
	var hit := Picker.pick(doc, Vector2(96, 0), Vector2.ZERO, 1.0, 24.0, 9.0, Rect2i(0, 0, 8, 8))
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)


func test_pick_stays_pickable_outside_region_even_when_mirror_on() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(20, 0))   # outside the region entirely -- neither master nor slave
	var hit := Picker.pick(doc, Vector2(480, 0), Vector2.ZERO, 1.0, 24.0, 9.0, Rect2i(0, 0, 8, 8))
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)


func test_mirror_region_default_off_picks_slave() -> void:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(6, 0))   # would be slave-side of region [0,8], but mirror_region defaults empty
	var hit := Picker.pick(doc, Vector2(144, 0), Vector2.ZERO, 1.0, 24.0, 9.0)
	assert_eq(hit["kind"], SelectionModel.Kind.VERTEX)


func test_nearest_curve_handle_cubic_returns_both_endpoint_anchored_handles() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(8, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var edge := doc.edges.get_edge(e)
	edge.curve = EdgeData.CurveKind.CUBIC
	edge.cp1 = Vector2(1, 2)   # abs = a + cp1 = (1,2) -> screen (24,48)
	edge.cp2 = Vector2(-1, -2) # abs = b + cp2 = (7,-2) -> screen (168,-48)
	var hit0 := Picker.nearest_curve_handle(doc, Vector2(24, 48), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit0["handle_idx"], 0)
	var hit1 := Picker.nearest_curve_handle(doc, Vector2(168, -48), Vector2.ZERO, 1.0, 24.0, 9.0, [e])
	assert_eq(hit1["handle_idx"], 1)
