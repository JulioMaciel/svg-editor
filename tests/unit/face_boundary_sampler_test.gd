extends "res://tests/framework/test_case.gd"
## FaceBoundarySampler: pure AssetDocument -> polygon-points extraction, no Node/GPU needed.


func _doc_with_square(edges := false) -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var v4 := doc.vertices.add(Vector2i(0, 4))
	doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	if edges:
		doc.edges.add(v1, v2, layer)
		doc.edges.add(v2, v3, layer)
		doc.edges.add(v3, v4, layer)
		doc.edges.add(v4, v1, layer)
	return {"doc": doc, "layer": layer, "v": [v1, v2, v3, v4]}


func test_polygons_empty_when_no_faces() -> void:
	var doc := AssetDocument.new()
	assert_size(FaceBoundarySampler.polygons(doc), 0)


func test_pattern_recipe_ids_empty_when_no_faces() -> void:
	var doc := AssetDocument.new()
	assert_size(FaceBoundarySampler.pattern_recipe_ids(doc), 0)


func test_pattern_recipe_ids_defaults_to_unlinked() -> void:
	var setup := _doc_with_square()
	var doc: AssetDocument = setup["doc"]
	assert_eq(FaceBoundarySampler.pattern_recipe_ids(doc), [-1])


func test_pattern_recipe_ids_same_order_as_polygons() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(2, 0))
	var v3 := doc.vertices.add(Vector2i(2, 2))
	var v4 := doc.vertices.add(Vector2i(10, 0))
	var v5 := doc.vertices.add(Vector2i(12, 0))
	var v6 := doc.vertices.add(Vector2i(12, 2))
	var fa := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	doc.faces.add(PackedInt32Array([v4, v5, v6]), layer, Color.BLUE)
	doc.faces.set_pattern(fa, 5)
	assert_eq(FaceBoundarySampler.pattern_recipe_ids(doc), [5, -1])


func test_polygons_skips_hidden_layer() -> void:
	var setup := _doc_with_square()
	var doc: AssetDocument = setup["doc"]
	doc.layers.set_visible(int(setup["layer"]), false)
	assert_size(FaceBoundarySampler.polygons(doc), 0)


## Regression: `_visible_faces` used to check `layer.visible` directly instead of the cascading
## `doc.layers.is_visible(layer_id)` every other reader (CanvasView/Picker) already uses
## -- a face on a visible sub-layer whose PARENT is hidden still baked. Own-layer visible + parent
## hidden must still skip.
func test_polygons_skips_face_whose_parent_layer_is_hidden_even_if_own_layer_visible() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(parent)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), sub, Color.WHITE)
	assert_size(FaceBoundarySampler.polygons(doc), 1)  # sanity: visible before hiding the parent
	doc.layers.set_visible(parent, false)  # sub-layer's own flag stays true -- only the parent hides
	assert_size(FaceBoundarySampler.polygons(doc), 0)


func test_square_face_with_no_edges_falls_back_to_straight_segments() -> void:
	var setup := _doc_with_square()
	var doc: AssetDocument = setup["doc"]
	var polys := FaceBoundarySampler.polygons(doc)
	assert_size(polys, 1)
	assert_eq(polys[0], PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]))


func test_square_face_with_straight_edges_matches_vertex_positions() -> void:
	var setup := _doc_with_square(true)
	var doc: AssetDocument = setup["doc"]
	var polys := FaceBoundarySampler.polygons(doc)
	assert_size(polys, 1)
	assert_eq(polys[0], PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]))


func test_no_duplicate_closing_point() -> void:
	var setup := _doc_with_square()
	var doc: AssetDocument = setup["doc"]
	var poly: PackedVector2Array = FaceBoundarySampler.polygons(doc)[0]
	assert_eq(poly.size(), 4)


func test_curved_edge_bulges_the_polygon() -> void:
	var setup := _doc_with_square(true)
	var doc: AssetDocument = setup["doc"]
	var v: Array = setup["v"]
	var layer: int = setup["layer"]
	var eid := doc.edges.find_between(v[0], v[1])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)  # bows the (0,0)-(4,0) side outward (upward)
	var poly: PackedVector2Array = FaceBoundarySampler.polygons(doc)[0]
	# More than the 4 corner points now — the bowed side contributed intermediate samples.
	assert_gt(poly.size(), 4)
	# t=0.5 on a QUAD with control (2,-1): De Casteljau gives (2,-0.5), not the raw control point
	# itself (that's only ON the curve for a degenerate straight control) — should appear among the
	# samples (CURVE_STEPS=12 divides evenly, so t=0.5 lands exactly on a sample).
	var found_bulge := false
	for p in poly:
		if p.distance_to(Vector2(2, -0.5)) < 0.01:
			found_bulge = true
	assert_true(found_bulge)


## A bare loop (a planned merge's ring) samples exactly as the face holding it would.
func test_loop_polygon_matches_face_polygon_for_the_same_loop() -> void:
	var setup := _doc_with_square(true)
	var doc: AssetDocument = setup["doc"]
	var v: Array = setup["v"]
	var e := doc.edges.get_edge(doc.edges.find_between(v[0], v[1]))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(FaceBoundarySampler.loop_polygon(doc, f.loop), FaceBoundarySampler.face_polygon(doc, f))


## A planned ring's side with no edge yet samples through the side it will be a copy of (`via`), not as a
## straight chord.
func test_loop_polygon_samples_a_missing_side_through_its_source() -> void:
	var setup := _doc_with_square(true)
	var doc: AssetDocument = setup["doc"]
	var v: Array = setup["v"]
	var e := doc.edges.get_edge(doc.edges.find_between(v[0], v[1]))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)
	var w0 := doc.vertices.add(doc.vertices.get_pos(v[0]))  # twins of the bowed side's two ends
	var w1 := doc.vertices.add(doc.vertices.get_pos(v[1]))
	var loop := PackedInt32Array([w0, w1, v[2], v[3]])
	var straight := FaceBoundarySampler.loop_polygon(doc, loop)
	var via: Dictionary[Vector2i, Vector2i] = {Vector2i(w0, w1): Vector2i(v[0], v[1])}
	var bowed := FaceBoundarySampler.loop_polygon(doc, loop, 0.0, via)
	assert_eq(straight.size(), 4, "no edge between the twins: a straight chord")
	assert_gt(bowed.size(), 4)
	var found_bulge := false
	for p in bowed:
		if p.distance_to(Vector2(2, -0.5)) < 0.01:
			found_bulge = true
	assert_true(found_bulge)


func test_curved_edge_walked_backwards_still_bulges_correctly() -> void:
	# Same as above, but the curved edge is created b->a while the face loop walks a->b in the
	# OTHER direction (loop order v4,v3,v2,v1) — exercises the "va != e.a, reverse the sample"
	# branch instead of the canonical-direction one.
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var v4 := doc.vertices.add(Vector2i(0, 4))
	doc.faces.add(PackedInt32Array([v4, v3, v2, v1]), layer, Color.WHITE)
	var eid := doc.edges.add(v1, v2, layer)  # edge's own a=v1, b=v2
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)
	var poly: PackedVector2Array = FaceBoundarySampler.polygons(doc)[0]
	var found_bulge := false
	for p in poly:
		if p.distance_to(Vector2(2, -0.5)) < 0.01:
			found_bulge = true
	assert_true(found_bulge)


func test_line_polyline_no_edges_falls_back_to_straight_segments() -> void:
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var l := LineData.new(PackedInt32Array([v1, v2, v3]), 0)
	var pts := FaceBoundarySampler.line_polyline(doc, l)
	assert_eq(pts, PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4)]))


func test_line_polyline_keeps_the_final_point_unlike_face_polygon() -> void:
	# face_polygon drops the closing duplicate since a closed polygon is implicitly closed; an open
	# chain's last point is real geometry the caller (FaceOutline.resolve_open) needs.
	var doc := AssetDocument.new()
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var layer := doc.layers.order()[0]
	doc.edges.add(v1, v2, layer)
	var l := LineData.new(PackedInt32Array([v1, v2]), layer)
	var pts := FaceBoundarySampler.line_polyline(doc, l)
	assert_eq(pts[pts.size() - 1], Vector2(4, 0))


func test_line_polyline_samples_a_bowed_chain_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -1)  # bows the chord midpoint (2,0) toward (2,-1) -- peak curve y = -0.5
	var l := LineData.new(PackedInt32Array([v1, v2]), layer)
	var pts := FaceBoundarySampler.line_polyline(doc, l)
	assert_gt(pts.size(), 2)
	var found_bulge := false
	for p in pts:
		if p.distance_to(Vector2(2, -0.5)) < 0.01:
			found_bulge = true
	assert_true(found_bulge)


## `face_sides` is `face_polygon` before the sides are joined: side i runs loop[i] -> loop[i + 1] and
## each side's first point is the previous side's last -- a curved side included.
func test_face_sides_join_back_into_face_polygon() -> void:
	var d := _doc_with_square(true)
	var doc: AssetDocument = d["doc"]
	var v: Array = d["v"]
	var e := doc.edges.get_edge(doc.edges.find_between(int(v[1]), int(v[2])))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(1, 0)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	var sides := FaceBoundarySampler.face_sides(doc, f)
	assert_size(sides, 4)
	assert_gt(sides[1].size(), 2)  # the curved side is sampled
	for i in 4:
		assert_eq(sides[i][sides[i].size() - 1], sides[(i + 1) % 4][0])
	assert_eq(sides[1], FaceBoundarySampler.side(doc, int(v[1]), int(v[2])))
	var joined := PackedVector2Array()
	for i in 4:
		joined.append_array(sides[i] if i == 0 else sides[i].slice(1))
	joined.resize(joined.size() - 1)  # the closing point
	assert_eq(joined, FaceBoundarySampler.face_polygon(doc, f))


func test_hole_polygons_samples_each_hole_ring() -> void:
	var doc := AssetDocument.new()
	var d := preload("res://tests/framework/holes_fixture.gd").donut(doc, doc.layers.order()[0], Vector2i(0, 0), 10, 3)
	var holes := FaceBoundarySampler.hole_polygons(doc, doc.faces.get_face(int(d["face"])))
	assert_size(holes, 1)
	assert_eq(absf(TopologyOps.signed_area(holes[0])), 16.0)
	assert_empty(FaceBoundarySampler.hole_polygons(doc, FaceData.new(PackedInt32Array([0, 1, 2]), 0, Color.RED)))
