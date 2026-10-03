extends "res://tests/framework/test_case.gd"
## LayerBorder: one silhouette shape per separate piece of a layer's art (a gap-split piece a compound of
## touching parts) -- content gathering, plan()'s purity and geometry, apply()'s mint, z-order and
## replace discipline, recolor. See
## .claude/docs/LAYER_BORDERS.md and .claude/docs/COMPOUND_SHAPES.md.


func _doc16() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	# The geometry expectations below are written for a 1px rim, not LayerData's 5px default.
	for id in doc.layers.order():
		doc.layers.get_layer(id).border.rings[0].width_px = 1.0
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


func _add(doc: AssetDocument, layer: int, width_px: float = -1.0) -> int:
	return LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer, width_px))


# --- refusal / content -----------------------------------------------------------

func test_an_empty_layer_is_refused_and_nothing_changes() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var before := doc.to_json()
	var p := LayerBorder.plan(doc, layer)
	assert_false(String(p["refusal"]).is_empty())
	assert_eq(LayerBorder.apply(doc, layer, p), -1)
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


# --- one shape -------------------------------------------------------------------

func test_one_square_gets_a_silhouette_grown_1px_with_no_hole() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	var primary := _add(doc, layer)
	assert_ne(primary, -1)
	var box := _bbox_of(doc, primary)
	# 1px at 16 px/cell = 0.0625 cells, snapped onto the 0.01 grid.
	assert_lt(absf(box.position.x + 0.06), 0.011)
	assert_lt(absf(box.end.x - 2.06), 0.011)
	assert_eq(LayerBorder.border_faces(doc, layer), [primary])  # one outline -- the art paints over it
	assert_eq(_bbox_of(doc, art), Rect2(0, 0, 2, 2))  # the art itself is untouched


func test_the_primary_is_flagged_named_colored_and_sits_behind_the_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.layers.get_layer(layer).border.rings[0].color = Color.YELLOW
	var primary := _add(doc, layer)
	var f := doc.faces.get_face(primary)
	assert_true(f.layer_border)
	assert_eq(f.part_of, -1)
	assert_eq(f.fill, Color.YELLOW)
	assert_eq(f.name, "border")
	assert_eq(doc.faces.ids_in_layer(layer), [primary, art])
	assert_gt(TopologyOps.signed_area(_loop_points(doc, primary)), 0.0)  # CW-positive like every loop


## A grid shape is one connected piece: separate pieces of art get one border SHAPE each -- all
## flagged, none a part of another, named border, border_2, ... (the whole-layer compound of disjoint
## outlines this replaced broke that rule, 2026-09-26).
func test_separate_pieces_each_get_their_own_border_shape() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var arts: Array[int] = []
	for i in 5:
		arts.append(_rect(doc, layer, i * 4.0, 0, i * 4.0 + 2.0, 2))
	var first := _add(doc, layer)
	var primaries := LayerBorder.primaries_of(doc, layer)
	assert_eq(primaries.size(), 5)
	assert_has(primaries, first)
	var names: Array[String] = []
	for fid in primaries:
		var f := doc.faces.get_face(fid)
		assert_true(f.layer_border)
		assert_eq(f.part_of, -1)
		names.append(f.name)
	names.sort()
	assert_eq(names, ["border", "border_2", "border_3", "border_4", "border_5"] as Array[String])
	assert_eq(LayerBorder.border_faces(doc, layer).size(), 5)
	# One Layers-panel row per border shape, next to the 5 art rows.
	assert_eq(TopologyOps.layer_shapes(doc, layer).size(), 10)
	# Every outline sits behind every art face.
	var order := doc.faces.ids_in_layer(layer)
	assert_eq(order.slice(order.size() - 5), arts)
	# Update replaces them all.
	_add(doc, layer)
	assert_eq(LayerBorder.primaries_of(doc, layer).size(), 5)
	assert_eq(LayerBorder.border_faces(doc, layer).size(), 5)


func test_pieces_closer_than_twice_the_width_fuse_into_one_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 2.1, 0, 4, 2)  # gap 0.1 < 2 * 0.0625 -- the rims merge
	var primary := _add(doc, layer)
	assert_eq(LayerBorder.border_faces(doc, layer), [primary])


## Four 1-cell bars framing a `gap`-wide square gap in the middle.
func _bars_around_gap(doc: AssetDocument, layer: int, gap: float) -> void:
	var s := 2.0 + gap
	_rect(doc, layer, 0, 0, s, 1)
	_rect(doc, layer, 0, 1 + gap, s, s)
	_rect(doc, layer, 0, 1, 1, 1 + gap)
	_rect(doc, layer, 1 + gap, 1, s, 1 + gap)


## Whether any face of `layer`'s border shape covers point `p` -- an open gap covers nothing.
func _border_covers(doc: AssetDocument, layer: int, p: Vector2) -> bool:
	for fid in LayerBorder.border_faces(doc, layer):
		if Geometry2D.is_point_in_polygon(p, _loop_points(doc, fid)):
			return true
	return false


## A 10x10 donut with a 5x5 middle, as the grid model spells one: hole-free pieces joined into a
## compound shape (RegionBool.split_holes), like a converted or ported asset.
func _donut(doc: AssetDocument, layer: int) -> int:
	var region := RegionBool.make(RegionBool.positive(_rect_ring(0, 0, 10, 10)),
		[_rect_ring(2.5, 2.5, 7.5, 7.5)] as Array[PackedVector2Array])
	var primary := -1
	for piece: PackedVector2Array in (RegionBool.split_holes(region)["pieces"] as Array):
		var ids := PackedInt32Array()
		for p in RegionBool.positive(piece):
			ids.append(doc.vertices.add(p))
		for i in ids.size():
			doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
		var fid := doc.faces.add(ids, layer, Color.RED)
		if primary == -1:
			primary = fid
		else:
			doc.faces.get_face(fid).part_of = primary
	return primary


func _rect_ring(x0: float, y0: float, x1: float, y1: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)])


## Summed area of every face of `layer`'s border shape.
func _border_area(doc: AssetDocument, layer: int) -> float:
	var a := 0.0
	for fid in LayerBorder.border_faces(doc, layer):
		a += absf(TopologyOps.signed_area(_loop_points(doc, fid)))
	return a


func test_an_enclosed_gap_wider_than_twice_the_width_splits_the_border_around_it() -> void:
	# Four bars around a 2x2 gap (a belt ring): the silhouette keeps the gap open -- as hole-free
	# pieces of the ONE border shape, since the grid model has no holes.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 4, 1)
	_rect(doc, layer, 3, 0, 4, 4)
	_rect(doc, layer, 0, 3, 4, 4)
	_rect(doc, layer, 0, 0, 1, 4)
	var primary := _add(doc, layer)
	var members := LayerBorder.border_faces(doc, layer)
	assert_gt(members.size(), 1)
	assert_eq(members[0], primary)
	for i in range(1, members.size()):
		assert_eq(doc.faces.get_face(members[i]).part_of, primary)
	assert_false(_border_covers(doc, layer, Vector2(2, 2)), "the gap stays open")
	assert_true(_border_covers(doc, layer, Vector2(1.03, 2)), "the rim just inside the gap is border")
	# The ~4.125² silhouette minus the gap shrunk by the 1px rim on every side (~1.875²), give or take
	# the 0.01 snap.
	assert_lt(absf(_border_area(doc, layer) - (4.125 * 4.125 - 1.875 * 1.875)), 0.1)
	assert_eq(TopologyOps.layer_shapes(doc, layer).filter(
		func(r: Dictionary) -> bool: return int(r["seed_id"]) == primary).size(), 1)


func test_a_gap_narrower_than_the_border_width_is_filled_in() -> void:
	# A 0.16-cell gap minus a 1px (0.0625) rim on each side leaves a ~0.035-cell gap -- thinner than
	# the rim itself, so the border fills it.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.16)
	var primary := _add(doc, layer)
	assert_eq(LayerBorder.border_faces(doc, layer), [primary])
	assert_true(_border_covers(doc, layer, Vector2(1.08, 1.08)))


func test_a_gap_wider_than_the_border_width_stays_open() -> void:
	# 0.3 - 2 * 0.0625 = 0.175 cells, wider than the 0.0625 rim -- a real gap, kept.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.3)
	_add(doc, layer)
	assert_false(_border_covers(doc, layer, Vector2(1.15, 1.15)))


func test_the_gap_floor_follows_the_width() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.6)
	# 1px (0.0625 cells): a 0.6 - 0.125 = 0.475-cell gap, far wider than the rim -- kept open.
	_add(doc, layer, 1.0)
	assert_false(_border_covers(doc, layer, Vector2(1.3, 1.3)))
	# 4px (0.25 cells): 0.6 - 0.5 = 0.1 cells left, narrower than the 0.25 rim -- filled in.
	_add(doc, layer, 4.0)
	assert_true(_border_covers(doc, layer, Vector2(1.3, 1.3)))


func test_a_notch_narrower_than_twice_the_width_fills_in() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2.1, 1)
	_rect(doc, layer, 2.2, 0, 4, 1)
	_rect(doc, layer, 0, 1, 4, 2)  # a 0.1-wide notch between the top two bars
	var primary := _add(doc, layer)
	assert_eq(LayerBorder.border_faces(doc, layer), [primary])
	assert_true(_border_covers(doc, layer, Vector2(2.15, 0.5)))


func test_a_donut_wider_than_the_width_keeps_its_middle_open() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add(doc, layer)
	assert_false(_border_covers(doc, layer, Vector2(5, 5)))
	assert_true(_border_covers(doc, layer, Vector2(-0.03, 5)))  # the outer rim
	assert_true(_border_covers(doc, layer, Vector2(2.53, 5)))  # the inner rim


## Regression: a border's parts are fresh geometry shared with nothing, so replacing or deleting the
## border must take their edges and vertices with it -- they used to strand as orphan vertices.
func test_update_and_delete_leave_no_orphans_from_the_border_parts() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	var art_vertices := doc.vertices.ids().size()
	var art_edges := doc.edges.ids().size()
	_add(doc, layer)
	assert_gt(LayerBorder.border_faces(doc, layer).size(), 1)
	var with_border := doc.vertices.ids().size()
	assert_gt(with_border, art_vertices)
	_add(doc, layer)  # Update: must not accumulate
	assert_eq(doc.vertices.ids().size(), with_border)
	for fid in LayerBorder.border_faces(doc, layer):
		if doc.faces.get_face(fid) != null and doc.faces.get_face(fid).layer_border:
			TopologyOps.delete_shape(doc, fid)
	assert_eq(doc.vertices.ids().size(), art_vertices)
	assert_eq(doc.edges.ids().size(), art_edges)


func test_width_follows_px_per_cell() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 8
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	doc.layers.get_layer(layer).border.rings[0].width_px = 2.0
	var box := _bbox_of(doc, _add(doc, layer))
	assert_lt(absf(box.position.x + 0.25), 0.011)  # 2px / 8 px/cell


func test_vertices_sit_on_the_hundredth_grid() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var off_tenth := false
	for p in _loop_points(doc, _add(doc, layer)):
		assert_lt(absf(p.x * 100.0 - roundf(p.x * 100.0)), 0.0001)
		assert_lt(absf(p.y * 100.0 - roundf(p.y * 100.0)), 0.0001)
		if absf(p.x * 10.0 - roundf(p.x * 10.0)) > 0.0001:
			off_tenth = true
	assert_true(off_tenth)  # a 1px rim is NOT representable on the 0.1 grid


func test_an_outside_stroke_is_wrapped_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_stroke(art, 0.5, Color.BLACK, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.MITER)
	assert_lt(_bbox_of(doc, _add(doc, layer)).position.x, -0.5)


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


func test_a_sub_layers_art_is_wrapped_and_the_border_lives_in_the_parent() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, child, 0, 0, 2, 2)
	var primary := _add(doc, parent)
	assert_eq(doc.faces.get_face(primary).layer, parent)
	assert_eq(LayerBorder.primary_of(doc, child), -1)


func test_a_hidden_sub_layer_is_not_wrapped() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, child, 0, 0, 2, 2)
	doc.layers.get_layer(child).visible = false
	assert_false(LayerBorder.refusal(doc, parent).is_empty())


func test_a_curved_shape_gets_an_even_curved_rim() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var circle := PackedVector2Array()
	for i in 64:
		var t := TAU * float(i) / 64.0
		circle.append(Vector2(5, 5) + Vector2(cos(t), sin(t)) * 3.0)
	var sp := RingRefit.snap_anchors(RingRefit.fit_ring(circle))
	var art := doc.faces.add(RingRefit.mint_loop(doc, sp, layer), layer, Color.RED)
	var primary := _add(doc, layer)
	var f := doc.faces.get_face(primary)
	assert_lt(f.loop.size(), 20)  # refit to a handful of cubics, not hundreds of samples
	var curved := false
	for eid in TopologyOps.boundary_edge_ids(doc, primary):
		if doc.edges.get_edge(eid).is_curved():
			curved = true
	assert_true(curved)
	# Even rim: every sampled point of the silhouette sits 1px (0.0625 cells) off the art's TRUE
	# curve, within a fraction of a pixel -- measured against a finely sampled reference.
	var art_ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(art), 0.0005)
	var lo := INF
	var hi := 0.0
	for p in FaceBoundarySampler.face_polygon(doc, f, 0.001):
		var d := INF
		for i in art_ring.size():
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, art_ring[i], art_ring[(i + 1) % art_ring.size()])))
		lo = minf(lo, d)
		hi = maxf(hi, d)
	assert_gt(lo, 0.05)
	assert_lt(hi, 0.075)


# --- update / recolor ------------------------------------------------------------

func test_update_replaces_the_whole_compound_and_discards_a_manual_edit() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var first := _add(doc, layer)
	var old_members := LayerBorder.border_faces(doc, layer)
	assert_eq(old_members.size(), 2)
	doc.vertices.set_pos(int(doc.faces.get_face(first).loop[0]), Vector2(-5, -5))  # a hand edit
	var again := _add(doc, layer)
	for old in old_members:
		assert_null(doc.faces.get_face(old))
	assert_gt(_bbox_of(doc, again).position.x, -0.1)
	assert_eq(LayerBorder.border_faces(doc, layer).size(), 2)


func test_update_excludes_the_existing_border_from_the_content() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var box_a := _bbox_of(doc, _add(doc, layer))
	assert_eq(_bbox_of(doc, _add(doc, layer)), box_a)  # did not grow around its own previous border


func test_update_replaces_every_leftover_flagged_face() -> void:
	# Every flagged face on the layer is an old border shape and goes on Update -- here stray ones
	# around no art at all -- leaving exactly the new border of the one piece of art.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	for i in 3:
		var stray := _rect(doc, layer, 20.0 + i * 3.0, 0, 21.0 + i * 3.0, 1)
		doc.faces.get_face(stray).layer_border = true
	var primary := _add(doc, layer)
	var flagged := doc.faces.ids_in_layer(layer).filter(func(fid: int) -> bool: return doc.faces.get_face(fid).layer_border)
	assert_eq(flagged, [primary])


func test_a_hidden_border_stays_hidden_after_update() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	TopologyOps.set_shape_hidden(doc, _add(doc, layer), true)
	_add(doc, layer)
	for fid in LayerBorder.border_faces(doc, layer):
		assert_true(doc.faces.get_face(fid).hidden)


func test_a_width_override_is_recorded_into_the_recipe() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var primary := _add(doc, layer, 4.0)
	assert_eq(doc.layers.get_layer(layer).border.rings[0].width_px, 4.0)
	assert_lt(absf(_bbox_of(doc, primary).position.x + 0.25), 0.011)


func test_recolor_sets_the_recipe_and_every_outline_but_keeps_geometry() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var primary := _add(doc, layer)
	var pts_before := _loop_points(doc, primary)
	LayerBorder.recolor(doc, layer, Color.BLUE)
	assert_eq(doc.layers.get_layer(layer).border.rings[0].color, Color.BLUE)
	for fid in LayerBorder.border_faces(doc, layer):
		assert_eq(doc.faces.get_face(fid).fill, Color.BLUE)
	assert_eq(_loop_points(doc, primary), pts_before)


## Real bug, 2026-09-20 (`maga_cc/hood`'s border): a silhouette hole with sub-0.1-cell features refit
## into cubics that loop, or lost simplicity to the 0.01 snap -- invisible at RingRefit's coarse sample
## but a bridged fill the canvas then failed to triangulate at most zooms (border drew transparent).
## A jagged near-circle at this radius/jitter did exactly that for 6 of 40 seeds before `_refit`
## judged the MINTED ring at a fine sample; every one must now come back simple.
func test_refit_of_a_jagged_ring_is_always_simple_as_minted() -> void:
	var tol := 0.014
	var step := 0.14
	for seed_value in 40:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var ring := PackedVector2Array()
		for i in 90:
			var a := TAU * float(i) / 90.0
			ring.append(Vector2(5, 5) + Vector2(cos(a), sin(a)) * (0.5 + rng.randf_range(-0.02, 0.02)))
		var sp := LayerBorder._refit(ring, tol, step)
		assert_true(LayerBorder._is_simple(sp, tol), "seed %d minted a self-crossing loop" % seed_value)


## `_minted_ring` follows `mint_loop`, not `SvgSubpath.sample`: a side within `straight_eps` of its
## chord mints straight, so its tiny handles must not bow the checked ring.
func test_minted_ring_treats_a_near_straight_side_as_straight() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0.4, 0.004))
	sp.add_anchor(Vector2(1, 0), Vector2(-0.4, 0.004), Vector2.ZERO)
	sp.add_anchor(Vector2(1, 1))
	sp.add_anchor(Vector2(0, 1))
	assert_eq(LayerBorder._minted_ring(sp, 0.014), PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
	assert_gt(LayerBorder._minted_ring(sp, 0.001).size(), 4)  # a tighter eps keeps the bow


## Regression (2026-09-25 review): the rim and each gap are refit ONCE and then cut exactly, so the
## border's pieces meet flush instead of bulging across their cuts.
func test_a_border_split_around_a_gap_meets_flush() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add(doc, layer)
	var members := LayerBorder.border_faces(doc, layer)
	assert_gt(members.size(), 1)
	var overlap := 0.0
	for i in members.size():
		for j in range(i + 1, members.size()):
			for p in Geometry2D.intersect_polygons(_loop_points(doc, members[i]), _loop_points(doc, members[j])):
				overlap += absf(TopologyOps.signed_area(p))
	assert_lt(overlap, 1e-5)
