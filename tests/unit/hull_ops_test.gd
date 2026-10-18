extends "res://tests/framework/test_case.gd"
## HullOps (split out of topology_ops_test.gd).


func test_hull_candidate_faces_excludes_component_master_and_instance() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(30, 8), 4, layer, Color.BLUE)
	var master := TopologyOps.add_default_shape(doc, Vector2i(60, 8), 4, layer, Color.YELLOW)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)

	assert_eq(HullOps.hull_candidate_faces(doc, [a, b]).size(), 2)  # baseline, both legal
	assert_true(HullOps.hull_candidate_faces(doc, [a, master]).is_empty())
	assert_true(HullOps.hull_candidate_faces(doc, [a, instance_id]).is_empty())
	assert_true(HullOps.hull_candidate_faces(doc, [a]).is_empty())  # only 1 legal survivor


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

	var nfid := HullOps.hull_faces(doc, t1, [t2, t3])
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

	var nfid := HullOps.hull_faces(doc, f1, [f2])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	# Both circles inner cardinal corner (facing the other circle) sits inside the straight
	# top/bottom bridge lines and is swallowed -- a hexagon, not an octagon.
	assert_eq(nf.loop.size(), 6)
	var curved := 0
	var straight := 0
	for eid in TopologyQueries.boundary_edge_ids(doc, nfid):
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
	var nfid := HullOps.hull_faces(doc, a, [far])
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


func test_hull_faces_takes_fill_gradient_and_layer_from_the_target_only() -> void:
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

	var nfid := HullOps.hull_faces(doc, front, [back])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.fill, Color.BLUE)  # the target's paint, not the other shape's
	assert_eq(nf.layer, layer)
	assert_true(nf.gradient != null)
	assert_false(is_same(nf.gradient, grad))  # cloned, not shared
	assert_eq(nf.name, "")  # never inherited from either shape
	assert_eq(nf.side, "")


## The target decides, not the id order or the paint order: the same two shapes hull to RED when the
## BACK, lower-id shape is the target (the old delete mode always took the last candidate in id order).
func test_hull_faces_takes_the_paint_of_whichever_shape_is_the_target() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var nfid := HullOps.hull_faces(doc, back, [front])
	assert_eq(doc.faces.get_face(nfid).fill, Color.RED)


func test_hull_faces_takes_the_outline_from_the_target_only() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	doc.faces.set_outline(back, 1.0, Color.GREEN, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	doc.faces.set_outline(front, 2.0, Color.YELLOW, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)

	var nfid := HullOps.hull_faces(doc, front, [back])
	assert_ne(nfid, -1)
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.outline_width, 2.0)  # the target's, not the other's
	assert_eq(nf.outline_color, Color.YELLOW)
	assert_eq(nf.outline_align, FaceData.OutlineAlign.OUTSIDE)
	assert_eq(nf.outline_join, FaceData.OutlineJoin.ROUND)


## Delete mode: the hull takes the TARGET's place in the paint order -- directly behind whatever sat
## above it -- whichever of the wrapped shapes that is.
func test_hull_faces_places_the_new_face_where_the_target_used_to_sit() -> void:
	for target_is_back: bool in [false, true]:
		var doc := AssetDocument.new()
		var layer: int = doc.layers.order()[0]
		var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
		var mid := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)  # not wrapped
		var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
		var nfid := -1
		var expected: Array[int] = []
		if target_is_back:
			nfid = HullOps.hull_faces(doc, back, [front])
			expected = [nfid, mid]
		else:
			nfid = HullOps.hull_faces(doc, front, [back])
			expected = [mid, nfid]
		assert_ne(nfid, -1)
		assert_eq(doc.faces.ids_in_layer(layer), expected, "target is back: %s" % target_is_back)


## Keep mode (Hull's sticky mode off): the originals all stay, untouched, and the hull is a backdrop --
## directly behind the BACKMOST shape, in the TARGET's paint -- so only the gaps between them fill.
func test_hull_faces_keep_mode_leaves_the_originals_over_a_backdrop() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var below := TopologyOps.add_default_shape(doc, Vector2i(60, 0), 4, layer, Color.GREEN)  # not a candidate
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var back_loop := doc.faces.get_face(back).loop.duplicate()
	var nfid := HullOps.hull_faces(doc, front, [back], false)
	assert_ne(nfid, -1)
	assert_true(doc.faces.has(back) and doc.faces.has(front), "the originals stay")
	assert_eq(doc.faces.get_face(back).loop, back_loop, "untouched")
	assert_eq(doc.faces.ids_in_layer(layer), [below, nfid, back, front] as Array[int], "directly behind the backmost shape")
	assert_eq(doc.faces.get_face(nfid).fill, Color.BLUE, "the target's paint, even though it is the front one")
	for v in doc.faces.get_face(nfid).loop:
		assert_eq(doc.faces.using_vertex(v), [nfid] as Array[int], "fresh vertices, shared with nothing")
	var other := TopologyOps.add_default_shape(doc, Vector2i(0, 20), 4, layer, Color.GREEN)
	var again := HullOps.hull_faces(doc, back, [other], false)
	assert_eq(doc.faces.get_face(again).fill, Color.RED, "the same slot rule, the paint of whichever is the target")


## Keep mode across layers: the backdrop joins the BACK layer (true paint order), not the target's, so it
## still paints under every original.
func test_hull_faces_keep_mode_takes_the_back_layer() -> void:
	var doc := AssetDocument.new()
	var bottom: int = doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, top, Color.BLUE)
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, bottom, Color.RED)
	var nfid := HullOps.hull_faces(doc, front, [back], false)
	assert_eq(doc.faces.get_face(nfid).layer, bottom)
	assert_eq(doc.faces.ids_in_layer(bottom), [nfid, back] as Array[int])
	assert_eq(doc.faces.get_face(nfid).fill, Color.BLUE)


## Delete mode across layers: the hull takes the TARGET's layer.
func test_hull_faces_delete_mode_takes_the_targets_layer() -> void:
	var doc := AssetDocument.new()
	var bottom: int = doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var front := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, top, Color.BLUE)
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, bottom, Color.RED)
	assert_eq(doc.faces.get_face(HullOps.hull_faces(doc, back, [front])).layer, bottom)


## The target is wrapped like the others, and listing it among them changes nothing.
func test_hull_faces_wraps_the_target_too_and_ignores_it_among_the_others() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var nfid := HullOps.hull_faces(doc, a, [a, b])
	assert_ne(nfid, -1)
	assert_false(doc.faces.has(a) or doc.faces.has(b), "both wrapped shapes are replaced")
	assert_eq(doc.faces.ids_in_layer(layer), [nfid] as Array[int])


func test_hull_faces_skips_an_ineligible_other() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var master := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var nfid := HullOps.hull_faces(doc, a, [master, b], false)
	assert_ne(nfid, -1)
	assert_true(doc.faces.has(master), "the master was never a candidate, so it is untouched")


func test_hull_refusal_says_why() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	var master := TopologyOps.add_default_shape(doc, Vector2i(40, 0), 4, layer, Color.GREEN)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	assert_eq(HullOps.hull_refusal(doc, a, [b]), "")
	assert_contains(HullOps.hull_refusal(doc, 999, [b]), "no longer exists")
	assert_contains(HullOps.hull_refusal(doc, master, [a]), "can't be hulled", "an ineligible TARGET")
	assert_contains(HullOps.hull_refusal(doc, a, [master]), "nothing else to wrap", "only ineligible others")
	assert_contains(HullOps.hull_refusal(doc, a, [] as Array[int]), "nothing else to wrap")
	var c := TopologyOps.add_polygon_shape(doc, [Vector2i(0, 40), Vector2i(1, 40), Vector2i(2, 40)], layer, Color.RED)
	var d := TopologyOps.add_polygon_shape(doc, [Vector2i(5, 40), Vector2i(6, 40), Vector2i(7, 40)], layer, Color.RED)
	assert_contains(HullOps.hull_refusal(doc, c, [d]), "in a line", "reported before anything is minted")
	assert_eq(HullOps.hull_refusal(null, a, [b]), "grid assets only")


func test_hull_faces_returns_minus_one_and_mutates_nothing_when_all_points_are_collinear() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var a := TopologyOps.add_polygon_shape(doc,
		[Vector2i(0, 0), Vector2i(1, 0), Vector2i(2, 0)], layer, Color.RED)
	var b := TopologyOps.add_polygon_shape(doc,
		[Vector2i(5, 0), Vector2i(6, 0), Vector2i(7, 0)], layer, Color.RED)
	var face_count_before := doc.faces.size()
	var vertex_count_before := doc.vertices.size()

	assert_eq(HullOps.hull_faces(doc, a, [b]), -1)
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

	var nfid := HullOps.hull_faces(doc, t1, [t2])
	assert_ne(nfid, -1)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(doc.edges.find_between(e.a, e.b), -1)
	var nf := doc.faces.get_face(nfid)
	for v in nf.loop:
		assert_has(doc.faces.using_vertex(int(v)), nfid)


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_hull_takes_one_outline_of_a_compound_and_keeps_its_siblings() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	doc.faces.get_face(s["primary"]).name = "Belt"
	var picks: Array[int] = [s["primary"], s["other"]]
	assert_eq(HullOps.hull_candidate_faces(doc, picks), picks)
	var nfid := HullOps.hull_faces(doc, picks[0], [picks[1]] as Array[int])
	assert_ne(nfid, -1)
	assert_null(doc.faces.get_face(s["primary"]))
	assert_null(doc.faces.get_face(s["other"]))
	var part := doc.faces.get_face(s["part"])
	assert_not_null(part, "the unselected outline stays")
	assert_eq(part.part_of, -1)
	assert_eq(part.name, "Belt", "the row's identity moves to the survivor")
