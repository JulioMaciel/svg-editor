extends "res://tests/framework/test_case.gd"
## LayerBorder: the generated band around a layer family's art -- content gathering, plan()'s purity
## and geometry, apply()'s mint/z-order/replace discipline, recolor. See .claude/docs/LAYER_BORDERS.md.


func _doc16() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var corners: Array[Vector2] = [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
	var ids := PackedInt32Array()
	for c in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _loop_points(doc: AssetDocument, fid: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in doc.faces.get_face(fid).loop:
		out.append(doc.vertices.get_pos(int(v)))
	return out


func _bbox_of(doc: AssetDocument, fid: int) -> Rect2:
	return RegionBool.bbox(_loop_points(doc, fid))


# --- refusal / content -----------------------------------------------------------

func test_an_empty_layer_is_refused_and_nothing_changes() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var before := doc.to_json()
	var p := LayerBorder.plan(doc, layer)
	assert_false(String(p["refusal"]).is_empty())
	assert_empty(LayerBorder.apply(doc, layer, p))
	assert_eq(doc.to_json(), before)


func test_a_hidden_shape_is_not_content() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var fid := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.get_face(fid).hidden = true
	assert_false(LayerBorder.refusal(doc, layer).is_empty())


func test_plan_is_pure() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var before := doc.to_json()
	var p := LayerBorder.plan(doc, layer)
	assert_true(String(p["refusal"]).is_empty())
	assert_eq(doc.to_json(), before)


# --- geometry --------------------------------------------------------------------

func test_one_square_gets_a_1px_band_with_the_square_as_its_hole() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	var bands := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq(bands.size(), 1)
	var band := bands[0]
	var box := _bbox_of(doc, band)
	# 1px at 16 px/cell = 0.0625 cells, snapped onto the 0.01 grid.
	assert_lt(absf(box.position.x + 0.06), 0.011)
	assert_lt(absf(box.end.x - 2.06), 0.011)
	var holes := TopologyOps.find_holes(doc, band)
	assert_eq(holes.size(), 1)
	assert_eq(_bbox_of(doc, holes[0]), Rect2(0, 0, 2, 2))
	# The art itself is untouched.
	assert_eq(_bbox_of(doc, art), Rect2(0, 0, 2, 2))


func test_band_and_hole_are_flagged_colored_and_cutting() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	doc.layers.get_layer(layer).border_color = Color.YELLOW
	var band := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var f := doc.faces.get_face(band)
	assert_true(f.layer_border)
	assert_eq(f.fill, Color.YELLOW)
	assert_eq(f.name, "border")
	var hid := TopologyOps.find_holes(doc, band)[0]
	var hf := doc.faces.get_face(hid)
	assert_false(hf.layer_border)
	assert_eq(hf.fill.a, 0.0)
	assert_true((TopologyOps.cutting_holes_by_parent(doc).get(band, []) as Array).has(hid))
	# Every stored loop is CW-positive, holes included.
	assert_gt(TopologyOps.signed_area(_loop_points(doc, band)), 0.0)
	assert_gt(TopologyOps.signed_area(_loop_points(doc, hid)), 0.0)


func test_band_and_its_holes_sit_behind_every_content_face() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var b := _rect(doc, layer, 10, 0, 12, 2)
	var bands := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq(bands.size(), 2)
	var order := doc.faces.ids_in_layer(layer)
	assert_eq(order.slice(order.size() - 2), [a, b])
	assert_eq(order[0], bands[0])
	assert_eq(order[1], TopologyOps.find_holes(doc, bands[0])[0])


func test_adjacent_squares_share_one_band_with_one_hole() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 2, 0, 4, 2)
	var bands := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq(bands.size(), 1)
	assert_eq(TopologyOps.find_holes(doc, bands[0]).size(), 1)
	assert_eq(_bbox_of(doc, TopologyOps.find_holes(doc, bands[0])[0]), Rect2(0, 0, 4, 2))


func test_two_close_squares_fuse_into_one_band_with_two_holes() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 2.1, 0, 4, 2)  # gap 0.1 < 2 * 0.0625... no: 0.1 < 0.125 -> bands fuse
	var bands := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq(bands.size(), 1)
	assert_eq(TopologyOps.find_holes(doc, bands[0]).size(), 2)


func test_a_donut_wider_than_the_band_gets_an_inner_band_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var outer := _rect(doc, layer, 0, 0, 10, 10)
	var hole := TopologyOps.add_hole(doc, outer)
	assert_ne(hole, -1)
	var bands := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq(bands.size(), 2)
	for b in bands:
		assert_eq(TopologyOps.find_holes(doc, b).size(), 1)


func test_width_follows_px_per_cell() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 8
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	doc.layers.get_layer(layer).border_width_px = 2.0
	var band := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var box := _bbox_of(doc, band)
	assert_lt(absf(box.position.x + 0.25), 0.011)  # 2px / 8 px/cell


func test_band_vertices_sit_on_the_hundredth_grid() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var band := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var off_tenth := false
	for p in _loop_points(doc, band):
		assert_lt(absf(p.x * 100.0 - roundf(p.x * 100.0)), 0.0001)
		assert_lt(absf(p.y * 100.0 - roundf(p.y * 100.0)), 0.0001)
		if absf(p.x * 10.0 - roundf(p.x * 10.0)) > 0.0001:
			off_tenth = true
	assert_true(off_tenth)  # a 1px band is NOT representable on the 0.1 grid


func test_an_outside_stroke_is_wrapped_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_stroke(art, 0.5, Color.BLACK, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	var band := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var box := _bbox_of(doc, band)
	assert_lt(box.position.x, -0.5)


func test_a_line_is_wrapped_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.get_line(lid).stroke_width = 1.0
	var p := LayerBorder.plan(doc, layer)
	assert_true(String(p["refusal"]).is_empty())
	assert_eq((p["regions"] as Array).size(), 1)


func test_a_sub_layers_art_is_wrapped_and_the_band_lives_in_the_parent() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, child, 0, 0, 2, 2)
	var bands := LayerBorder.apply(doc, parent, LayerBorder.plan(doc, parent))
	assert_eq(bands.size(), 1)
	assert_eq(doc.faces.get_face(bands[0]).layer, parent)
	assert_empty(LayerBorder.faces_of(doc, child))


func test_a_hidden_sub_layer_is_not_wrapped() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, child, 0, 0, 2, 2)
	doc.layers.get_layer(child).visible = false
	assert_false(LayerBorder.refusal(doc, parent).is_empty())


func test_a_curved_shape_gets_an_even_curved_band() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var circle := PackedVector2Array()
	for i in 64:
		var t := TAU * float(i) / 64.0
		circle.append(Vector2(5, 5) + Vector2(cos(t), sin(t)) * 3.0)
	var sp := RingRefit.snap_anchors(RingRefit.fit_ring(circle))
	var art := doc.faces.add(RingRefit.mint_loop(doc, sp, layer), layer, Color.RED)
	var band := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var f := doc.faces.get_face(band)
	assert_lt(f.loop.size(), 20)  # refit to a handful of cubics, not hundreds of samples
	var curved := false
	for eid in TopologyOps.boundary_edge_ids(doc, band):
		if doc.edges.get_edge(eid).is_curved():
			curved = true
	assert_true(curved)
	# Even thickness: every sampled point of the band's outer rim sits 1px (0.0625 cells) off the
	# art's TRUE curve, within a fraction of a pixel. Measured against a finely sampled reference --
	# the regression this pins is the band tracing coarse chords, or the fit bulging between them.
	var art_ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(art), 200)
	var lo := INF
	var hi := 0.0
	for p in FaceBoundarySampler.face_polygon(doc, f, 48):
		var d := INF
		for i in art_ring.size():
			var a := art_ring[i]
			var b := art_ring[(i + 1) % art_ring.size()]
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
		lo = minf(lo, d)
		hi = maxf(hi, d)
	assert_gt(lo, 0.05)
	assert_lt(hi, 0.075)


# --- update / recolor ------------------------------------------------------------

func test_update_replaces_the_old_band_and_discards_a_manual_edit() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var first := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var old_hole := TopologyOps.find_holes(doc, first)[0]
	var v := int(doc.faces.get_face(first).loop[0])
	doc.vertices.set_pos(v, Vector2(-5, -5))  # a hand edit
	var box_before := RegionBool.bbox(_loop_points(doc, first))
	assert_lt(box_before.position.x, -4.0)
	var again := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq(again.size(), 1)
	assert_null(doc.faces.get_face(first))
	assert_null(doc.faces.get_face(old_hole))
	assert_gt(_bbox_of(doc, again[0]).position.x, -0.1)
	assert_eq(LayerBorder.faces_of(doc, layer), again)


func test_update_excludes_the_existing_band_from_the_content() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var a := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	var box_a := _bbox_of(doc, a)
	var b := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	assert_eq(_bbox_of(doc, b), box_a)  # did not grow around its own previous band


func test_a_hidden_band_stays_hidden_after_update() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var a := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	doc.faces.get_face(a).hidden = true
	var b := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))[0]
	assert_true(doc.faces.get_face(b).hidden)


func test_a_width_override_is_recorded_into_the_recipe() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer, 4.0))
	assert_eq(doc.layers.get_layer(layer).border_width_px, 4.0)
	var band := LayerBorder.faces_of(doc, layer)[0]
	assert_lt(absf(_bbox_of(doc, band).position.x + 0.25), 0.011)


func test_recolor_sets_the_recipe_and_every_band_but_keeps_geometry() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var bands := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	var pts_before := _loop_points(doc, bands[0])
	LayerBorder.recolor(doc, layer, Color.BLUE)
	assert_eq(doc.layers.get_layer(layer).border_color, Color.BLUE)
	for b in bands:
		assert_eq(doc.faces.get_face(b).fill, Color.BLUE)
	assert_eq(_loop_points(doc, bands[0]), pts_before)
