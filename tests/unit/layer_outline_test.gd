extends "res://tests/framework/test_case.gd"
## LayerOutline: one silhouette shape per separate piece of a layer's art (a gap-split piece a compound of
## touching parts) -- content gathering, plan()'s purity and geometry, apply()'s mint, z-order and
## replace discipline, recolor. See
## .claude/docs/LAYER_OUTLINES.md and .claude/docs/COMPOUND_SHAPES.md.


func _doc16() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	# The geometry expectations below are written for a 1px rim (1/16 cell), not the recipe's 0.3-cell default.
	for id in doc.layers.order():
		doc.layers.get_layer(id).outline.rings[0].width_cells = 1.0 / 16.0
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


## Regenerates the outline from the layer's recipe, ring 0 at `width_cells` when given.
func _add(doc: AssetDocument, layer: int, width_cells: float = -1.0) -> int:
	var r := doc.layers.get_layer(layer).outline.duplicate()
	if width_cells > 0.0:
		r.rings[0].width_cells = width_cells
	return LayerOutline.apply(doc, layer, LayerOutline.plan(doc, layer, r))


## Regenerates the outline from a draft recipe (the layer's own, `tweak` applied).
func _add_with(doc: AssetDocument, layer: int, tweak: Callable) -> int:
	var r := doc.layers.get_layer(layer).outline.duplicate()
	tweak.call(r)
	return LayerOutline.apply(doc, layer, LayerOutline.plan(doc, layer, r))


# --- refusal / content -----------------------------------------------------------

func test_an_empty_layer_is_refused_and_nothing_changes() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var before := doc.to_json()
	var p := LayerOutline.plan(doc, layer)
	assert_false(String(p["refusal"]).is_empty())
	assert_eq(LayerOutline.apply(doc, layer, p), -1)
	assert_eq(doc.to_json(), before)


## The refusal reaches the status line and the panel with no row to point at, so it names the layer.
func test_a_refusal_names_the_layer() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	doc.layers.get_layer(layer).name = "Layer 6"
	assert_eq(LayerOutline.refusal(doc, layer), "Nothing to outline in 'Layer 6'")
	_rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_layer_outline_excluded(doc.faces.ids_in_layer(layer)[0], true)
	assert_eq(LayerOutline.refusal(doc, layer), "Every shape in 'Layer 6' is excluded from its outline")


func test_a_hidden_shape_is_not_content() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var fid := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.get_face(fid).hidden = true
	assert_false(LayerOutline.refusal(doc, layer).is_empty())


func test_plan_is_pure() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var before := doc.to_json()
	var p := LayerOutline.plan(doc, layer)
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
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary])  # one outline -- the art paints over it
	assert_eq(_bbox_of(doc, art), Rect2(0, 0, 2, 2))  # the art itself is untouched


func test_the_primary_is_flagged_named_colored_and_sits_behind_the_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.layers.get_layer(layer).outline.rings[0].color = Color.YELLOW
	var primary := _add(doc, layer)
	var f := doc.faces.get_face(primary)
	assert_true(f.layer_outline)
	assert_eq(f.part_of, -1)
	assert_eq(f.fill, Color.YELLOW)
	assert_eq(f.name, "outline")
	assert_eq(doc.faces.ids_in_layer(layer), [primary, art])
	assert_gt(PolyMath.signed_area(_loop_points(doc, primary)), 0.0)  # CW-positive like every loop


## A grid shape is one connected piece: separate pieces of art get one outline SHAPE each -- all
## flagged, none a part of another, named outline, outline_2, ... (the whole-layer compound of disjoint
## outlines this replaced broke that rule, 2026-09-26).
func test_separate_pieces_each_get_their_own_outline_shape() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var arts: Array[int] = []
	for i in 5:
		arts.append(_rect(doc, layer, i * 4.0, 0, i * 4.0 + 2.0, 2))
	var first := _add(doc, layer)
	var primaries := LayerOutline.primaries_of(doc, layer)
	assert_eq(primaries.size(), 5)
	assert_has(primaries, first)
	var names: Array[String] = []
	for fid in primaries:
		var f := doc.faces.get_face(fid)
		assert_true(f.layer_outline)
		assert_eq(f.part_of, -1)
		names.append(f.name)
	names.sort()
	assert_eq(names, ["outline", "outline_2", "outline_3", "outline_4", "outline_5"] as Array[String])
	assert_eq(LayerOutline.outline_faces(doc, layer).size(), 5)
	# One Layers-panel row per outline shape, next to the 5 art rows.
	assert_eq(TopologyQueries.layer_shapes(doc, layer).size(), 10)
	# Every outline sits behind every art face.
	var order := doc.faces.ids_in_layer(layer)
	assert_eq(order.slice(order.size() - 5), arts)
	# Update replaces them all.
	_add(doc, layer)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 5)
	assert_eq(LayerOutline.outline_faces(doc, layer).size(), 5)


func test_pieces_closer_than_twice_the_width_fuse_into_one_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 2.1, 0, 4, 2)  # gap 0.1 < 2 * 0.0625 -- the rims merge
	var primary := _add(doc, layer)
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary])


## Four 1-cell bars framing a `gap`-wide square gap in the middle.
func _bars_around_gap(doc: AssetDocument, layer: int, gap: float) -> void:
	var s := 2.0 + gap
	_rect(doc, layer, 0, 0, s, 1)
	_rect(doc, layer, 0, 1 + gap, s, s)
	_rect(doc, layer, 0, 1, 1, 1 + gap)
	_rect(doc, layer, 1 + gap, 1, s, 1 + gap)


## Whether any face of `layer`'s outline shape covers point `p` -- an open gap (a hole ring) covers nothing.
func _outline_covers(doc: AssetDocument, layer: int, p: Vector2) -> bool:
	for fid in LayerOutline.outline_faces(doc, layer):
		if not Geometry2D.is_point_in_polygon(p, _loop_points(doc, fid)):
			continue
		var in_hole := false
		for hole in FaceBoundarySampler.hole_polygons(doc, doc.faces.get_face(fid)):
			if Geometry2D.is_point_in_polygon(p, hole):
				in_hole = true
		if not in_hole:
			return true
	return false


## A 10x10 donut with a 5x5 middle, as an OLD file spells one: two hole-free pieces cut along x = 5 and joined
## into a compound shape (`part_of`) -- compounds stay valid, a layer's art may still hold them.
func _donut(doc: AssetDocument, layer: int) -> int:
	var left := PackedVector2Array([Vector2(0, 0), Vector2(5, 0), Vector2(5, 2.5), Vector2(2.5, 2.5),
		Vector2(2.5, 7.5), Vector2(5, 7.5), Vector2(5, 10), Vector2(0, 10)])
	var right := PackedVector2Array([Vector2(5, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10),
		Vector2(5, 7.5), Vector2(7.5, 7.5), Vector2(7.5, 2.5), Vector2(5, 2.5)])
	var primary := -1
	for piece: PackedVector2Array in [left, right]:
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


## Summed net area (outer minus holes) of every face of `layer`'s outline shape.
func _outline_area(doc: AssetDocument, layer: int) -> float:
	var a := 0.0
	for fid in LayerOutline.outline_faces(doc, layer):
		a += absf(PolyMath.signed_area(_loop_points(doc, fid)))
		for hole in FaceBoundarySampler.hole_polygons(doc, doc.faces.get_face(fid)):
			a -= absf(PolyMath.signed_area(hole))
	return a


func test_an_enclosed_gap_wider_than_twice_the_width_is_a_hole_of_the_outline() -> void:
	# Four bars around a 2x2 gap (a belt ring): the silhouette keeps the gap open -- as a hole ring of
	# the ONE outline face (HOLES.md), not pieces of a compound.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 4, 1)
	_rect(doc, layer, 3, 0, 4, 4)
	_rect(doc, layer, 0, 3, 4, 4)
	_rect(doc, layer, 0, 0, 1, 4)
	var primary := _add(doc, layer)
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary])
	assert_eq(doc.faces.get_face(primary).holes.size(), 1)
	assert_eq(doc.faces.get_face(primary).part_of, -1)
	assert_false(_outline_covers(doc, layer, Vector2(2, 2)), "the gap stays open")
	assert_true(_outline_covers(doc, layer, Vector2(1.03, 2)), "the rim just inside the gap is outline")
	# The ~4.125² silhouette minus the gap shrunk by the 1px rim on every side (~1.875²), give or take
	# the 0.01 snap.
	assert_lt(absf(_outline_area(doc, layer) - (4.125 * 4.125 - 1.875 * 1.875)), 0.1)
	assert_eq(TopologyQueries.layer_shapes(doc, layer).filter(
		func(r: Dictionary) -> bool: return int(r["seed_id"]) == primary).size(), 1)


func test_a_gap_narrower_than_the_outline_width_is_filled_in() -> void:
	# A 0.16-cell gap minus a 1px (0.0625) rim on each side leaves a ~0.035-cell gap -- thinner than
	# the rim itself, so the outline fills it.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.16)
	var primary := _add(doc, layer)
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary])
	assert_true(_outline_covers(doc, layer, Vector2(1.08, 1.08)))


func test_a_gap_wider_than_the_outline_width_stays_open() -> void:
	# 0.3 - 2 * 0.0625 = 0.175 cells, wider than the 0.0625 rim -- a real gap, kept.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.3)
	_add(doc, layer)
	assert_false(_outline_covers(doc, layer, Vector2(1.15, 1.15)))


func test_the_gap_floor_follows_the_width() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.6)
	# 0.0625 cells: a 0.6 - 0.125 = 0.475-cell gap, far wider than the rim -- kept open.
	_add(doc, layer, 1.0 / 16.0)
	assert_false(_outline_covers(doc, layer, Vector2(1.3, 1.3)))
	# 0.25 cells: 0.6 - 0.5 = 0.1 cells left, narrower than the 0.25 rim -- filled in.
	_add(doc, layer, 4.0 / 16.0)
	assert_true(_outline_covers(doc, layer, Vector2(1.3, 1.3)))


func test_a_notch_narrower_than_twice_the_width_fills_in() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2.1, 1)
	_rect(doc, layer, 2.2, 0, 4, 1)
	_rect(doc, layer, 0, 1, 4, 2)  # a 0.1-wide notch between the top two bars
	var primary := _add(doc, layer)
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary])
	assert_true(_outline_covers(doc, layer, Vector2(2.15, 0.5)))


func test_a_donut_wider_than_the_width_keeps_its_middle_open() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add(doc, layer)
	assert_false(_outline_covers(doc, layer, Vector2(5, 5)))
	assert_true(_outline_covers(doc, layer, Vector2(-0.03, 5)))  # the outer rim
	assert_true(_outline_covers(doc, layer, Vector2(2.53, 5)))  # the inner rim


## Regression: an outline's rings (outer and hole) are fresh geometry shared with nothing, so replacing or deleting
## the outline must take their edges and vertices with it -- they used to strand as orphan vertices.
func test_update_and_delete_leave_no_orphans_from_the_outline_holes() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	var art_vertices := doc.vertices.ids().size()
	var art_edges := doc.edges.ids().size()
	_add(doc, layer)
	assert_eq(LayerOutline.outline_faces(doc, layer).size(), 1)
	var with_outline := doc.vertices.ids().size()
	assert_gt(with_outline, art_vertices)
	_add(doc, layer)  # Update: must not accumulate
	assert_eq(doc.vertices.ids().size(), with_outline)
	for fid in LayerOutline.outline_faces(doc, layer):
		if doc.faces.get_face(fid) != null and doc.faces.get_face(fid).layer_outline:
			TopologyDelete.delete_shape(doc, fid)
	assert_eq(doc.vertices.ids().size(), art_vertices)
	assert_eq(doc.edges.ids().size(), art_edges)


## The recipe's distances are grid cells: the rim is as wide as the recipe says whatever the asset's px_per_cell is.
func test_width_is_the_recipes_cells_whatever_px_per_cell_is() -> void:
	var points: Array[PackedVector2Array] = []
	for ppc: int in [8, 64]:
		var doc := AssetDocument.new()
		doc.px_per_cell = ppc
		var layer := doc.layers.order()[0]
		_rect(doc, layer, 0, 0, 2, 2)
		doc.layers.get_layer(layer).outline.rings[0].width_cells = 0.25
		var primary := _add(doc, layer)
		assert_lt(absf(_bbox_of(doc, primary).position.x + 0.25), 0.011)
		points.append(_loop_points(doc, primary))
	assert_eq(points[0], points[1])  # identical geometry for two different px_per_cell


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


func test_an_outside_outline_is_wrapped_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_outline(art, 0.5, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	assert_lt(_bbox_of(doc, _add(doc, layer)).position.x, -0.5)


func test_a_line_is_wrapped_too() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.get_line(lid).outline_width = 1.0
	var p := LayerOutline.plan(doc, layer)
	assert_true(String(p["refusal"]).is_empty())
	assert_eq((p["regions"] as Array).size(), 1)


func test_a_sub_layers_art_is_wrapped_and_the_outline_lives_in_the_parent() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, child, 0, 0, 2, 2)
	var primary := _add(doc, parent)
	assert_eq(doc.faces.get_face(primary).layer, parent)
	assert_eq(LayerOutline.primary_of(doc, child), -1)


func test_a_hidden_sub_layer_is_not_wrapped() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, child, 0, 0, 2, 2)
	doc.layers.get_layer(child).visible = false
	assert_false(LayerOutline.refusal(doc, parent).is_empty())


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
	for eid in TopologyQueries.boundary_edge_ids(doc, primary):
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
	var old_members := LayerOutline.outline_faces(doc, layer)
	assert_eq(old_members.size(), 2)
	doc.vertices.set_pos(int(doc.faces.get_face(first).loop[0]), Vector2(-5, -5))  # a hand edit
	var again := _add(doc, layer)
	for old in old_members:
		assert_null(doc.faces.get_face(old))
	assert_gt(_bbox_of(doc, again).position.x, -0.1)
	assert_eq(LayerOutline.outline_faces(doc, layer).size(), 2)


func test_update_excludes_the_existing_outline_from_the_content() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var box_a := _bbox_of(doc, _add(doc, layer))
	assert_eq(_bbox_of(doc, _add(doc, layer)), box_a)  # did not grow around its own previous outline


func test_update_replaces_every_leftover_flagged_face() -> void:
	# Every flagged face on the layer is an old outline shape and goes on Update -- here stray ones
	# around no art at all -- leaving exactly the new outline of the one piece of art.
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	for i in 3:
		var stray := _rect(doc, layer, 20.0 + i * 3.0, 0, 21.0 + i * 3.0, 1)
		doc.faces.get_face(stray).layer_outline = true
	var primary := _add(doc, layer)
	var flagged := doc.faces.ids_in_layer(layer).filter(func(fid: int) -> bool: return doc.faces.get_face(fid).layer_outline)
	assert_eq(flagged, [primary])


func test_a_hidden_outline_stays_hidden_after_update() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	ShapeVisibility.set_shape_hidden(doc, _add(doc, layer), true)
	_add(doc, layer)
	for fid in LayerOutline.outline_faces(doc, layer):
		assert_true(doc.faces.get_face(fid).hidden)


func test_a_width_override_is_recorded_into_the_recipe() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var primary := _add(doc, layer, 4.0 / 16.0)
	assert_eq(doc.layers.get_layer(layer).outline.rings[0].width_cells, 4.0 / 16.0)
	assert_lt(absf(_bbox_of(doc, primary).position.x + 0.25), 0.011)


func test_recolor_sets_the_recipe_and_every_outline_but_keeps_geometry() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var primary := _add(doc, layer)
	var pts_before := _loop_points(doc, primary)
	LayerOutline.recolor_ring(doc, layer, 0, Color.BLUE)
	assert_eq(doc.layers.get_layer(layer).outline.rings[0].color, Color.BLUE)
	for fid in LayerOutline.outline_faces(doc, layer):
		assert_eq(doc.faces.get_face(fid).fill, Color.BLUE)
	assert_eq(_loop_points(doc, primary), pts_before)


## Real bug, 2026-09-20 (`maga_cc/hood`'s outline): a silhouette hole with sub-0.1-cell features refit
## into cubics that loop, or lost simplicity to the 0.01 snap -- invisible at RingRefit's coarse sample
## but a bridged fill the canvas then failed to triangulate at most zooms (outline drew transparent).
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
		var sp := LayerOutline._refit(ring, tol, step)
		assert_true(LayerOutline._is_simple(sp, tol), "seed %d minted a self-crossing loop" % seed_value)


## `_minted_ring` follows `mint_loop`, not `SvgSubpath.sample`: a side within `straight_eps` of its
## chord mints straight, so its tiny handles must not bow the checked ring.
func test_minted_ring_treats_a_near_straight_side_as_straight() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0.4, 0.004))
	sp.add_anchor(Vector2(1, 0), Vector2(-0.4, 0.004), Vector2.ZERO)
	sp.add_anchor(Vector2(1, 1))
	sp.add_anchor(Vector2(0, 1))
	assert_eq(LayerOutline._minted_ring(sp, 0.014), PackedVector2Array([Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]))
	assert_gt(LayerOutline._minted_ring(sp, 0.001).size(), 4)  # a tighter eps keeps the bow


## An outline around a gap is ONE face: the gap is its hole ring, minted exactly (refit once at the region's tolerance)
## inside the outer ring, never crossing it.
func test_an_outline_around_a_gap_keeps_its_hole_inside_the_outer_ring() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add(doc, layer)
	var members := LayerOutline.outline_faces(doc, layer)
	assert_eq(members.size(), 1)
	var f := doc.faces.get_face(members[0])
	assert_eq(f.holes.size(), 1)
	var outer := _loop_points(doc, members[0])
	var hole := FaceBoundarySampler.hole_polygons(doc, f)[0]
	assert_eq(Geometry2D.clip_polygons(hole, outer).size(), 0, "no part of the hole lies outside the outer ring")
	assert_gt(absf(PolyMath.signed_area(outer)), absf(PolyMath.signed_area(hole)))


# --- recipe parameters (.claude/docs/LAYER_OUTLINES.md "Recipe") -------------------

func _has_curved_edge(doc: AssetDocument, primary: int) -> bool:
	for eid in TopologyQueries.boundary_edge_ids(doc, primary):
		if doc.edges.get_edge(eid).is_curved():
			return true
	return false


func test_the_default_recipe_plans_exactly_like_the_layers_own() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_rect(doc, layer, 12, 0, 14, 2)
	var own := LayerOutline.plan(doc, layer)
	var explicit := LayerOutline.plan(doc, layer, doc.layers.get_layer(layer).outline.duplicate())
	var a: Array = own["regions"]
	var b: Array = explicit["regions"]
	assert_eq(a.size(), b.size())
	for i in a.size():
		assert_eq(a[i]["ring"], 0)
		assert_eq(RingRefit.sample_ring(a[i]["outer"]), RingRefit.sample_ring(b[i]["outer"]))


func test_plan_never_touches_the_draft_or_the_layer_and_clamps_what_it_runs() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var draft := OutlineRecipe.new()
	draft.rings[0].width_cells = 500.0
	draft.smoothness = 9.0
	var before := doc.to_json()
	var p := LayerOutline.plan(doc, layer, draft)
	assert_eq(doc.to_json(), before)
	assert_eq(draft.rings[0].width_cells, 500.0)
	var used: OutlineRecipe = p["recipe"]
	assert_eq(used.rings[0].width_cells, OutlineRecipe.MAX_WIDTH_CELLS)
	assert_eq(used.smoothness, 1.0)


func test_apply_records_the_plans_recipe_on_the_layer() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var draft := OutlineRecipe.new()
	draft.rings[0].width_cells = 2.0 / 16.0
	draft.join = FaceData.OutlineJoin.MITER
	draft.merge_cells = 3.0 / 16.0
	draft.rings.append(OutlineRecipe.Ring.new(1.0 / 16.0, Color.BLUE))
	LayerOutline.apply(doc, layer, LayerOutline.plan(doc, layer, draft))
	assert_true(doc.layers.get_layer(layer).outline.equals(draft))


# Corner style ------------------------------------------------------------------

func test_a_miter_rim_keeps_the_corner_a_round_one_rounds_off() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var miter := _add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.rings[0].width_cells = 4.0 / 16.0  # 0.25 cells
		r.join = FaceData.OutlineJoin.MITER)
	assert_eq(doc.faces.get_face(miter).loop.size(), 4)
	assert_false(_has_curved_edge(doc, miter))
	assert_true(Geometry2D.is_point_in_polygon(Vector2(-0.22, -0.22), _loop_points(doc, miter)))
	var round_primary := _add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.rings[0].width_cells = 4.0 / 16.0
		r.join = FaceData.OutlineJoin.ROUND)  # apply() recorded the miter on the layer: say round again
	assert_true(_has_curved_edge(doc, round_primary))
	var round_pts := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(round_primary), 0.001)
	assert_false(Geometry2D.is_point_in_polygon(Vector2(-0.22, -0.22), round_pts))
	# A real arc, not the chamfer Geometry2D's coarse round join leaves on a rim this thin (that cut
	# runs through x + y = -0.25, which (-0.15, -0.15) is outside of).
	assert_true(Geometry2D.is_point_in_polygon(Vector2(-0.15, -0.15), round_pts))


func test_a_bevel_rim_cuts_the_corner_flat() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var bevel := _add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.rings[0].width_cells = 4.0 / 16.0
		r.join = FaceData.OutlineJoin.BEVEL)
	assert_eq(doc.faces.get_face(bevel).loop.size(), 8)  # each corner replaced by a flat cut
	assert_false(_has_curved_edge(doc, bevel))
	var pts := _loop_points(doc, bevel)
	assert_true(Geometry2D.is_point_in_polygon(Vector2(-0.13, -0.13), pts))
	assert_false(Geometry2D.is_point_in_polygon(Vector2(-0.22, -0.22), pts))


# Gap filling -------------------------------------------------------------------

func test_keep_all_keeps_a_gap_the_auto_rule_fills() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.16)
	_add(doc, layer)
	assert_true(_outline_covers(doc, layer, Vector2(1.08, 1.08)))  # auto: narrower than the rim, filled
	_add_with(doc, layer, func(r: OutlineRecipe) -> void: r.gap_fill = OutlineRecipe.GapFill.KEEP)
	assert_false(_outline_covers(doc, layer, Vector2(1.08, 1.08)))


func test_fill_all_makes_the_silhouette_solid() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add(doc, layer)
	assert_false(_outline_covers(doc, layer, Vector2(5, 5)))
	assert_eq(doc.faces.get_face(LayerOutline.outline_faces(doc, layer)[0]).holes.size(), 1)
	var primary := _add_with(doc, layer, func(r: OutlineRecipe) -> void: r.gap_fill = OutlineRecipe.GapFill.FILL_ALL)
	assert_true(_outline_covers(doc, layer, Vector2(5, 5)))
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary] as Array[int])
	assert_false(doc.faces.get_face(primary).has_holes(), "no gap, no hole")


func test_fill_all_absorbs_an_island_inside_the_filled_gap() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_rect(doc, layer, 4.5, 4.5, 5.5, 5.5)  # an island in the donut's middle
	_add(doc, layer)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)  # the donut and the island
	_add_with(doc, layer, func(r: OutlineRecipe) -> void: r.gap_fill = OutlineRecipe.GapFill.FILL_ALL)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 1)  # one solid shape, not a shape under a shape


func test_up_to_fills_gaps_below_its_size_and_keeps_larger_ones() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.6)  # 0.475 cells of gap left after a 1px rim
	_add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.gap_fill = OutlineRecipe.GapFill.UP_TO
		r.gap_fill_cells = 10.0 / 16.0)  # 0.625 cells
	assert_true(_outline_covers(doc, layer, Vector2(1.3, 1.3)))
	_add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.gap_fill = OutlineRecipe.GapFill.UP_TO
		r.gap_fill_cells = 3.0 / 16.0)  # 0.1875 cells
	assert_false(_outline_covers(doc, layer, Vector2(1.3, 1.3)))


# Cracks ------------------------------------------------------------------------

## A slab with a V cut into its top, so the grown rim keeps a sharp V where the notch sides cross.
func _notched_slab(doc: AssetDocument, layer: int) -> int:
	var ring := RegionBool.positive(PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(6, 4), Vector2(3.8, 4),
		Vector2(3, 1), Vector2(2.2, 4), Vector2(0, 4)]))
	var ids := PackedInt32Array()
	for p in ring:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _ring_area(p: Dictionary, ring: int) -> float:
	var sum := 0.0
	for r: Dictionary in (p["regions"] as Array):
		if int(r["ring"]) == ring:
			sum += float(r["area"])
	return sum


func _cracks_recipe(doc: AssetDocument, layer: int, mode: int, cells: float = 15.0 / 16.0) -> OutlineRecipe:
	var r := doc.layers.get_layer(layer).outline.duplicate()
	r.rings[0].width_cells = 8.0 / 16.0  # 0.5 cells
	r.cracks = mode
	r.cracks_cells = cells
	return r


func test_cracks_off_plans_exactly_what_the_default_recipe_does() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_notched_slab(doc, layer)
	var base := _cracks_recipe(doc, layer, OutlineRecipe.Cracks.OFF)
	var a := LayerOutline.plan(doc, layer, base)
	var b := LayerOutline.plan(doc, layer, base.duplicate())
	assert_eq(a["cracks"], 0)
	assert_eq(_ring_area(a, 0), _ring_area(b, 0))


func test_auto_bridges_the_v_the_notch_leaves_in_the_rim() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_notched_slab(doc, layer)
	var off := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.OFF))
	var auto := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.AUTO))
	assert_eq(String(auto["refusal"]), "")
	assert_gt(int(auto["cracks"]), 0)
	assert_gt(_ring_area(auto, 0), _ring_area(off, 0))
	assert_eq((auto["regions"] as Array).size(), (off["regions"] as Array).size())  # still one shape


func test_up_to_below_the_openings_leaves_the_crack() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_notched_slab(doc, layer)
	var off := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.OFF))
	var tiny := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.UP_TO, 1.0 / 16.0))
	assert_eq(tiny["cracks"], 0)
	assert_eq(_ring_area(tiny, 0), _ring_area(off, 0))
	var wide := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.UP_TO, 40.0 / 16.0))
	assert_gt(int(wide["cracks"]), 0)


func test_a_plain_rectangle_has_no_crack_to_seal() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 4, 3)
	var off := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.OFF))
	var auto := LayerOutline.plan(doc, layer, _cracks_recipe(doc, layer, OutlineRecipe.Cracks.AUTO))
	assert_eq(auto["cracks"], 0)
	assert_eq(_ring_area(auto, 0), _ring_area(off, 0))


func test_a_second_ring_wraps_the_sealed_first_ring() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_notched_slab(doc, layer)
	var two := func(mode: int) -> Dictionary:
		var r := _cracks_recipe(doc, layer, mode)
		r.rings.append(OutlineRecipe.Ring.new(4.0 / 16.0, Color.WHITE))
		return LayerOutline.plan(doc, layer, r)
	var off: Dictionary = two.call(OutlineRecipe.Cracks.OFF)
	var auto: Dictionary = two.call(OutlineRecipe.Cracks.AUTO)
	assert_gt(_ring_area(auto, 0), _ring_area(off, 0))
	assert_gt(_ring_area(auto, 1), _ring_area(off, 1))


func test_apply_mints_the_sealed_outline_and_records_the_setting() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_notched_slab(doc, layer)
	var r := _cracks_recipe(doc, layer, OutlineRecipe.Cracks.AUTO)
	assert_ne(LayerOutline.apply(doc, layer, LayerOutline.plan(doc, layer, r)), -1)
	assert_eq(doc.layers.get_layer(layer).outline.cracks, OutlineRecipe.Cracks.AUTO)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 1)


# Merge distance / minimum piece ------------------------------------------------

func test_a_merge_distance_fuses_pieces_and_bridges_the_gap() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 2.5, 0, 4.5, 2)  # half a cell apart
	_add(doc, layer)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)
	assert_false(_outline_covers(doc, layer, Vector2(2.25, 1.0)))
	_add_with(doc, layer, func(r: OutlineRecipe) -> void: r.merge_cells = 12.0 / 16.0)  # 0.75 cells >= the gap
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 1)
	assert_true(_outline_covers(doc, layer, Vector2(2.25, 1.0)))


func test_a_merge_distance_smaller_than_the_gap_leaves_the_pieces_apart() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 2.5, 0, 4.5, 2)
	_add_with(doc, layer, func(r: OutlineRecipe) -> void: r.merge_cells = 4.0 / 16.0)  # 0.25 cells < 0.5
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)


func test_a_piece_below_the_minimum_size_gets_no_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 4, 4)  # 16 cells^2
	_rect(doc, layer, 10, 0, 10.5, 0.5)  # 0.25 cells^2
	_add(doc, layer)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)
	_add_with(doc, layer, func(r: OutlineRecipe) -> void: r.min_piece_cells2 = 100.0 / 256.0)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 1)


func test_a_minimum_piece_size_that_drops_everything_is_refused() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)  # 4 cells^2
	var r := OutlineRecipe.new()
	r.min_piece_cells2 = 2000.0 / 256.0
	var before := doc.to_json()
	var p := LayerOutline.plan(doc, layer, r)
	assert_false(String(p["refusal"]).is_empty())
	assert_true((p["regions"] as Array).is_empty())
	assert_eq(LayerOutline.apply(doc, layer, p), -1)
	assert_eq(doc.to_json(), before)


# Sources -----------------------------------------------------------------------

func test_without_sub_layers_their_art_is_not_wrapped() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, parent, 0, 0, 2, 2)
	_rect(doc, child, 10, 0, 12, 2)
	_add(doc, parent)
	assert_eq(LayerOutline.primaries_of(doc, parent).size(), 2)
	_add_with(doc, parent, func(r: OutlineRecipe) -> void: r.include_sublayers = false)
	assert_eq(LayerOutline.primaries_of(doc, parent).size(), 1)


func test_without_outlines_the_outline_hugs_the_fill() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_outline(art, 0.5, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	assert_lt(_bbox_of(doc, _add(doc, layer)).position.x, -0.5)
	var hugging := _add_with(doc, layer, func(r: OutlineRecipe) -> void: r.include_outlines = false)
	assert_lt(absf(_bbox_of(doc, hugging).position.x + 0.0625), 0.011)


func test_without_lines_a_lone_line_is_nothing_to_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(a, b, layer)
	doc.lines.get_line(doc.lines.add(PackedInt32Array([a, b]), layer)).outline_width = 1.0
	assert_eq(LayerOutline.refusal(doc, layer), "")
	var r := OutlineRecipe.new()
	r.include_lines = false
	assert_false(LayerOutline.refusal(doc, layer, r).is_empty())
	assert_false(String(LayerOutline.plan(doc, layer, r)["refusal"]).is_empty())


# Exclusion ---------------------------------------------------------------------

func test_an_excluded_shape_gets_no_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var skipped := _rect(doc, layer, 10, 0, 12, 2)
	_add(doc, layer)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)
	doc.faces.set_layer_outline_excluded(skipped, true)
	var primary := _add(doc, layer)  # Update picks the exclusion up
	assert_eq(LayerOutline.primaries_of(doc, layer), [primary] as Array[int])
	assert_lt(_bbox_of(doc, primary).end.x, 3.0)


func test_a_layer_of_nothing_but_excluded_shapes_is_refused_with_its_own_reason() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	doc.faces.set_layer_outline_excluded(_rect(doc, layer, 0, 0, 2, 2), true)
	var why := LayerOutline.refusal(doc, layer)
	assert_false(why.is_empty())
	assert_true(why.contains("excluded"))
	var before := doc.to_json()
	assert_eq(LayerOutline.apply(doc, layer, LayerOutline.plan(doc, layer)), -1)
	assert_eq(doc.to_json(), before)


# Smoothness --------------------------------------------------------------------

func test_the_default_smoothness_is_the_original_fit_tolerance() -> void:
	for w: float in [0.0625, 0.25, 0.5, 2.0]:
		assert_eq(LayerOutline.fit_tol(w, OutlineRecipe.DEFAULT_SMOOTHNESS),
			clampf(w * 0.1, 0.001, RingRefit.DEFAULT_TOL))


func test_smoothness_loosens_the_fit_tolerance_monotonically() -> void:
	var w := 0.25
	assert_lt(LayerOutline.fit_tol(w, 0.0), LayerOutline.fit_tol(w, 0.5))
	assert_lt(LayerOutline.fit_tol(w, 0.5), LayerOutline.fit_tol(w, 1.0))


func test_a_smoother_rim_needs_no_more_anchors_than_an_exact_one() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var bumpy := PackedVector2Array()
	for i in 90:
		var t := TAU * float(i) / 90.0
		bumpy.append(Vector2(5, 5) + Vector2(cos(t), sin(t)) * (3.0 + 0.05 * sin(t * 7.0)))
	doc.faces.add(RingRefit.mint_loop(doc, RingRefit.straight_subpath(bumpy), layer), layer, Color.RED)
	var exact := _add_with(doc, layer, func(r: OutlineRecipe) -> void: r.smoothness = 0.0)
	var exact_anchors := doc.faces.get_face(exact).loop.size()
	var smooth := _add_with(doc, layer, func(r: OutlineRecipe) -> void: r.smoothness = 1.0)
	assert_lt(doc.faces.get_face(smooth).loop.size(), exact_anchors)


# Rings -------------------------------------------------------------------------

func _two_rings(r: OutlineRecipe) -> void:
	r.rings[0].width_cells = 1.0 / 16.0
	r.rings[0].color = Color.RED
	r.rings.append(OutlineRecipe.Ring.new(2.0 / 16.0, Color.BLUE))


func test_a_second_ring_wraps_the_first_and_paints_behind_it() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	var inner := _add_with(doc, layer, _two_rings)
	var ring0 := LayerOutline.primaries_of(doc, layer, 0)
	var ring1 := LayerOutline.primaries_of(doc, layer, 1)
	assert_eq(ring0, [inner] as Array[int])
	assert_eq(ring1.size(), 1)
	# Cumulative: ring 0 is 1px (0.0625 cells) out, ring 1 another 2px, 3px (0.1875) in all.
	assert_lt(absf(_bbox_of(doc, ring0[0]).position.x + 0.0625), 0.011)
	assert_lt(absf(_bbox_of(doc, ring1[0]).position.x + 0.1875), 0.011)
	assert_eq(doc.faces.ids_in_layer(layer), [ring1[0], ring0[0], art])  # back to front
	assert_eq(doc.faces.get_face(ring0[0]).fill, Color.RED)
	assert_eq(doc.faces.get_face(ring1[0]).fill, Color.BLUE)
	assert_eq(doc.faces.get_face(ring0[0]).name, "outline")
	assert_eq(doc.faces.get_face(ring1[0]).name, "outline_ring_2")
	assert_eq(doc.faces.get_face(ring1[0]).layer_outline_ring, 1)
	assert_eq(doc.faces.get_face(ring0[0]).layer_outline_ring, 0)


func test_every_piece_of_every_ring_is_its_own_shape() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	_add_with(doc, layer, _two_rings)
	assert_eq(LayerOutline.primaries_of(doc, layer, 0).size(), 2)
	assert_eq(LayerOutline.primaries_of(doc, layer, 1).size(), 2)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 4)
	var names: Array[String] = []
	for fid in LayerOutline.primaries_of(doc, layer):
		names.append(doc.faces.get_face(fid).name)
	names.sort()
	assert_eq(names, ["outline", "outline_2", "outline_ring_2", "outline_ring_2_2"] as Array[String])


func test_a_ring_around_a_gap_is_one_holed_shape() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add_with(doc, layer, _two_rings)
	for ring in 2:
		var faces := LayerOutline.outline_faces(doc, layer, ring)
		assert_eq(faces.size(), 1)  # each ring is ONE shape, the donut's middle a hole of it
		assert_eq(doc.faces.get_face(faces[0]).holes.size(), 1)
		assert_eq(LayerOutline.ring_of(doc, doc.faces.get_face(faces[0])), ring)
	assert_eq(LayerOutline.ring_of(doc, null), 0)


func test_updating_replaces_every_ring_and_a_hidden_ring_stays_hidden() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_add_with(doc, layer, _two_rings)
	for fid in LayerOutline.outline_faces(doc, layer, 1):
		doc.faces.set_hidden(fid, true)
	var old := LayerOutline.outline_faces(doc, layer)
	_add(doc, layer)  # Update from the layer's own (two-ring) recipe
	for fid in old:
		assert_null(doc.faces.get_face(fid))
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)
	for fid in LayerOutline.outline_faces(doc, layer, 1):
		assert_true(doc.faces.get_face(fid).hidden)
	for fid in LayerOutline.outline_faces(doc, layer, 0):
		assert_false(doc.faces.get_face(fid).hidden)


func test_a_ring_that_is_new_comes_up_visible() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	ShapeVisibility.set_shape_hidden(doc, _add(doc, layer), true)  # one ring, hidden
	_add_with(doc, layer, _two_rings)
	for fid in LayerOutline.outline_faces(doc, layer, 0):
		assert_true(doc.faces.get_face(fid).hidden)
	for fid in LayerOutline.outline_faces(doc, layer, 1):
		assert_false(doc.faces.get_face(fid).hidden)


func test_recolor_ring_touches_only_that_ring_and_the_recipe_entry() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_add_with(doc, layer, _two_rings)
	var ring1 := LayerOutline.primaries_of(doc, layer, 1)[0]
	var pts_before := _loop_points(doc, ring1)
	LayerOutline.recolor_ring(doc, layer, 1, Color.GREEN)
	assert_eq(doc.layers.get_layer(layer).outline.rings[1].color, Color.GREEN)
	assert_eq(doc.layers.get_layer(layer).outline.rings[0].color, Color.RED)
	for fid in LayerOutline.outline_faces(doc, layer, 1):
		assert_eq(doc.faces.get_face(fid).fill, Color.GREEN)
	for fid in LayerOutline.outline_faces(doc, layer, 0):
		assert_eq(doc.faces.get_face(fid).fill, Color.RED)
	assert_eq(_loop_points(doc, ring1), pts_before)
	LayerOutline.recolor_ring(doc, layer, 7, Color.WHITE)  # no such ring: nothing happens
	assert_eq(doc.layers.get_layer(layer).outline.rings.size(), 2)


func test_remove_deletes_every_ring_keeps_the_recipe_and_leaves_no_orphans() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	var art_vertices := doc.vertices.ids().size()
	var art_edges := doc.edges.ids().size()
	_add_with(doc, layer, _two_rings)
	assert_eq(LayerOutline.remove(doc, layer), 2)
	assert_false(LayerOutline.has_outline(doc, layer))
	assert_eq(LayerOutline.remove(doc, layer), 0)
	assert_eq(doc.layers.get_layer(layer).outline.rings.size(), 2)
	assert_eq(doc.vertices.ids().size(), art_vertices)
	assert_eq(doc.edges.ids().size(), art_edges)


func test_release_makes_every_ring_plain_shapes_keeping_pixels_order_and_recipe() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add_with(doc, layer, _two_rings)
	var shapes := LayerOutline.primaries_of(doc, layer)
	var faces := LayerOutline.outline_faces(doc, layer)
	var order_before := doc.faces.ids_in_layer(layer)
	var pts_before: Dictionary[int, PackedVector2Array] = {}
	for fid in faces:
		pts_before[fid] = _loop_points(doc, fid)
	assert_eq(LayerOutline.release(doc, layer), shapes)
	assert_false(LayerOutline.has_outline(doc, layer))
	assert_eq(LayerOutline.release(doc, layer).size(), 0)  # nothing left to release
	for fid in faces:
		var f := doc.faces.get_face(fid)
		assert_false(LayerOutline.is_outline_member(doc, f))
		assert_eq(f.layer_outline_ring, 0)
		assert_eq(_loop_points(doc, fid), pts_before[fid])
	assert_eq(doc.faces.ids_in_layer(layer), order_before)
	assert_eq(doc.layers.get_layer(layer).outline.rings.size(), 2)  # the recipe stays, like remove
	assert_eq(LayerOutline.remove(doc, layer), 0)  # and a later Remove / Update leaves the released shapes alone
	assert_eq(doc.faces.ids_in_layer(layer), order_before)


func test_the_second_ring_follows_the_corner_style() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.rings[0].width_cells = 4.0 / 16.0
		r.rings.append(OutlineRecipe.Ring.new(4.0 / 16.0, Color.BLUE))
		r.join = FaceData.OutlineJoin.MITER)
	var outer := LayerOutline.primaries_of(doc, layer, 1)[0]
	assert_eq(doc.faces.get_face(outer).loop.size(), 4)  # still sharp, half a cell out
	assert_true(Geometry2D.is_point_in_polygon(Vector2(-0.47, -0.47), _loop_points(doc, outer)))


# --- golden output (Outline merge safety net) -----------------------------------------
# md5 of the WHOLE document `apply` leaves behind, pinned from the code before the generator was split
# for the Outline merge (.claude/docs/LAYER_OUTLINES.md; re-pinned for the names of the Layer Border -> Layer Outline rename, the JSON
# proven identical once the old key and shape names are mapped back). Any behaviour change in plan / apply / the
# refit shows up here. The format `version` stamp is left out so a FORMAT_VERSION bump does not move it.
# All three re-pinned (2026-10-13) when the recipe's distances became grid cells: the stored layer recipe is in the hashed
# JSON (new keys, 1px = 0.0625 cells), but the GEOMETRY (the document with `layers` erased) was proven bit-identical to the
# pixel-unit code's before re-pinning.

func _golden(doc: AssetDocument) -> String:
	var d := doc.to_json()
	d.erase("version")
	return JSON.stringify(d).md5_text()


func test_golden_a_single_rect() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_add(doc, layer)
	assert_eq(_golden(doc), "b583b7e5529a39aabe99327d18baea7d")


func test_golden_two_rings_round_a_gap_in_a_donut() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_donut(doc, layer)
	_add_with(doc, layer, _two_rings)
	# Re-pinned (2026-10-10): a kept gap is now a hole ring of ONE face per ring (HOLES.md) -- it was two hole-free
	# pieces of a compound. Only this golden moved; the ones without a gap did not.
	assert_eq(_golden(doc), "51a15cd3196aa502ad431ee6945e6bcc")


func test_golden_a_sub_layer_family_with_an_outline_and_a_line() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent, "kid")
	var art := _rect(doc, parent, 0, 0, 2, 2)
	doc.faces.set_outline(art, 0.5, Color.BLACK, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	_rect(doc, child, 3, 0, 5, 2)
	var a := doc.vertices.add(Vector2(0, 4))
	var b := doc.vertices.add(Vector2(5, 4))
	doc.edges.add(a, b, parent)
	var lid := doc.lines.add(PackedInt32Array([a, b]), parent)
	doc.lines.get_line(lid).outline_width = 1.0
	_add_with(doc, parent, func(r: OutlineRecipe) -> void: r.rings[0].width_cells = 3.0 / 16.0)
	# Re-pinned when a ROUND outline's corners became true arcs (FaceOutline._detail, 2026-10-06): the art's outline
	# band is Layer Outline content, so its silhouette moved; the two goldens without an outline did not.
	assert_eq(_golden(doc), "48f0c42ea69b6f5e6bba70336968fb56")


# --- Band mode -------------------------------------------------------------------

func _band(r: OutlineRecipe) -> void:
	r.band = true


func test_a_band_ring_is_a_face_whose_hole_is_the_art_less_a_hair() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var primary := _add_with(doc, layer, _band)
	assert_eq(LayerOutline.outline_faces(doc, layer), [primary])
	var f := doc.faces.get_face(primary)
	assert_eq(f.holes.size(), 1)
	assert_lt(absf(_bbox_of(doc, primary).position.x + 0.06), 0.011)  # the rim is as wide as the solid one
	var hole := RegionBool.bbox(FaceBoundarySampler.hole_polygons(doc, f)[0])
	# the inner edge lies half a rim (1px, capped at half the 1px ring) UNDER the art's side: 0.03
	assert_lt(absf(hole.position.x - 0.03), 0.02)
	assert_lt(absf(hole.end.x - 1.97), 0.02)
	assert_false(_outline_covers(doc, layer, Vector2(1, 1)), "the art's inside is open")
	assert_true(_outline_covers(doc, layer, Vector2(0.01, 1)), "the band reaches under the art's edge")
	assert_true(_outline_covers(doc, layer, Vector2(-0.04, 1)))


func test_a_band_plan_reports_no_fallback_for_plain_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var r := doc.layers.get_layer(layer).outline.duplicate()
	r.band = true
	var p := LayerOutline.plan(doc, layer, r)
	assert_eq(int(p["band_fallbacks"]), 0)
	assert_eq((p["regions"] as Array).size(), 1)


func test_a_band_around_a_belt_gap_is_a_rim_and_a_gap_rim() -> void:
	# Four bars around a 2x2 gap: the outer rim (hole = the art) and the rim round the gap (hole = the open gap).
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 4, 1)
	_rect(doc, layer, 3, 0, 4, 4)
	_rect(doc, layer, 0, 3, 4, 4)
	_rect(doc, layer, 0, 0, 1, 4)
	_add_with(doc, layer, _band)
	assert_eq(LayerOutline.primaries_of(doc, layer).size(), 2)
	assert_false(_outline_covers(doc, layer, Vector2(2, 2)), "the gap stays open")
	assert_false(_outline_covers(doc, layer, Vector2(0.5, 2)), "the art's inside is open")
	assert_true(_outline_covers(doc, layer, Vector2(1.03, 2)), "the rim just inside the gap")


func test_a_band_keeps_a_gap_the_rule_filled_as_solid_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_bars_around_gap(doc, layer, 0.16)
	_add_with(doc, layer, _band)
	assert_true(_outline_covers(doc, layer, Vector2(1.08, 1.08)))


func test_a_second_band_ring_wraps_the_first_rings_silhouette() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_add_with(doc, layer, func(r: OutlineRecipe) -> void:
		r.band = true
		r.rings.append(OutlineRecipe.Ring.new(2.0 / 16.0, Color.BLUE)))
	var rim := LayerOutline.primaries_of(doc, layer, 1)
	assert_eq(rim.size(), 1)
	var f := doc.faces.get_face(rim[0])
	assert_eq(f.holes.size(), 1)
	var hole := RegionBool.bbox(FaceBoundarySampler.hole_polygons(doc, f)[0])
	assert_gt(hole.position.x, -0.0625, "ring 1's inner edge lies inside ring 0's rim")
	assert_lt(hole.position.x, 0.02)  # ring 1 is 2px: it reaches half of itself under ring 0, i.e. to the art's edge


func test_a_band_whose_rings_cross_mints_solid() -> void:
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var stray := PackedVector2Array([Vector2(8, 8), Vector2(9, 8), Vector2(9, 9), Vector2(8, 9)])
	var bad: Array[Dictionary] = [RegionBool.make(outer, [stray] as Array[PackedVector2Array])]
	assert_true(LayerOutline._refit_regions(bad, 0.01, 1.0, true).is_empty())
	assert_eq(LayerOutline._refit_regions(bad, 0.01, 1.0, false).size(), 1)
