extends "res://tests/framework/test_case.gd"
## CurveEdgeOps (split out of topology_ops_test.gd).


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
	var touched := CurveEdgeOps.mirror_edge_curves(doc, [l_edge, r_edge], TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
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
	var touched := CurveEdgeOps.mirror_edge_curves(doc, [l_edge, r_edge], TransformOps.MirrorShapeDir.RIGHT_TO_LEFT)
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
	CurveEdgeOps.mirror_edge_curves(doc, [l_edge, r_edge], TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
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
	CurveEdgeOps.mirror_edge_curves(doc, [l_edge, r_edge], TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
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
	CurveEdgeOps.mirror_edge_curves(doc, [l_edge, r_edge], TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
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
	var touched := CurveEdgeOps.mirror_edge_curves(doc, [l_edge, far_edge], TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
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
	CurveEdgeOps.mirror_edge_curves(doc, [t_edge, b_edge], TransformOps.MirrorShapeDir.TOP_TO_BOTTOM)
	var b := doc.edges.get_edge(b_edge)
	assert_eq(b.curve, EdgeData.CurveKind.QUAD)
	assert_eq(b.cp1, Vector2(3, -1))


## --- continue_curve_to_neighbor (Curve mode's "continue the angle" bend, driven by a plain click) -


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
	assert_true(CurveEdgeOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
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
	assert_true(CurveEdgeOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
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
	assert_false(CurveEdgeOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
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
	assert_false(CurveEdgeOps.continue_curve_to_neighbor(doc, src_eid, tgt_eid))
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
	assert_true(CurveEdgeOps.has_curved_neighbor(doc, eid))
	assert_true(CurveEdgeOps.auto_fit_curve_from_neighbors(doc, eid))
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
	assert_true(CurveEdgeOps.auto_fit_curve_from_neighbors(doc, eid))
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
	assert_true(CurveEdgeOps.has_curved_neighbor(doc, eid))
	assert_true(CurveEdgeOps.auto_fit_curve_from_neighbors(doc, eid))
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
	assert_false(CurveEdgeOps.has_curved_neighbor(doc, eid))
	assert_false(CurveEdgeOps.auto_fit_curve_from_neighbors(doc, eid))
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
	assert_false(CurveEdgeOps.has_curved_neighbor(doc, eid))
	assert_false(CurveEdgeOps.auto_fit_curve_from_neighbors(doc, eid))
	assert_eq(e.cp1, Vector2(1, 1))


## --- "Group" = a sub-layer (see CLAUDE.md "Groups are sub-layers") -------------------------------
## create_group creates a sub-layer of `layer_id` and reassigns every selected member (face ids, per
## layer_shapes) onto it via move_shape_to_layer -- no group bookkeeping of its own, so it
## inherits opacity/color-tag/delete/rename/reorder/merge-down for free.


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
	assert_eq(CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.CUBIC), 2)
	for eid in ids:
		assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.CUBIC)


func test_set_edges_curve_kind_returns_zero_when_nothing_changes() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_eq(CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD), 0)


## Conversion, not a raw kind flip: the quad edge's bow must survive being retyped to cubic.
func test_set_edges_curve_kind_converts_control_points_rather_than_jumping() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	var e := doc.edges.get_edge(ids[1])
	var pa := Vector2(doc.vertices.get_pos(e.a))
	var pb := Vector2(doc.vertices.get_pos(e.b))
	var before := e.sample(pa, pb, 16)
	CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.CUBIC)
	var after := e.sample(pa, pb, 16)
	for i in before.size():
		assert_lt(before[i].distance_to(after[i]), 0.0001)


func test_set_edges_curve_kind_skips_dangling_ids() -> void:
	var doc := AssetDocument.new()
	var ids: Array[int] = [999]
	assert_eq(CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD), 0)


func test_common_curve_kind_returns_the_shared_kind() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_eq(CurveEdgeOps.common_curve_kind(doc, ids), EdgeData.CurveKind.QUAD)


func test_common_curve_kind_is_minus_one_for_mixed_and_empty() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	assert_eq(CurveEdgeOps.common_curve_kind(doc, ids), -1)
	var none: Array[int] = []
	assert_eq(CurveEdgeOps.common_curve_kind(doc, none), -1)


func test_any_edge_of_other_kind_gates_the_undo_snapshot() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	assert_true(CurveEdgeOps.any_edge_of_other_kind(doc, ids, EdgeData.CurveKind.QUAD))
	CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_false(CurveEdgeOps.any_edge_of_other_kind(doc, ids, EdgeData.CurveKind.QUAD))
	var none: Array[int] = []
	assert_false(CurveEdgeOps.any_edge_of_other_kind(doc, none, EdgeData.CurveKind.QUAD))


## --- mirror_edge_curve_slots (the Curve panel's "Mirror Ends" action) ----------------------------


func test_mirror_edge_curve_slots_only_touches_cubic_edges() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	# The fixture is STRAIGHT / QUAD / CUBIC, so only the one cubic can be mirrored.
	assert_eq(CurveEdgeOps.mirror_edge_curve_slots(doc, ids, 0), 1)
	var cubic := doc.edges.get_edge(ids[2])
	assert_eq(cubic.cp2, Vector2(-2, 4))  # mirrored from cp1 = (2, 4) across a horizontal chord


func test_mirror_edge_curve_slots_slot1_copies_the_other_way() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	var cubic := doc.edges.get_edge(ids[2])
	cubic.cp2 = Vector2(-3, 5)
	assert_eq(CurveEdgeOps.mirror_edge_curve_slots(doc, ids, 1), 1)
	assert_eq(cubic.cp1, Vector2(3, 5))


func test_any_edge_of_kind_gates_the_mirror_undo_snapshot() -> void:
	var fx := _mixed_kind_edges()
	var doc: AssetDocument = fx["doc"]
	var ids: Array[int] = fx["ids"]
	assert_true(CurveEdgeOps.any_edge_of_kind(doc, ids, EdgeData.CurveKind.CUBIC))
	CurveEdgeOps.set_edges_curve_kind(doc, ids, EdgeData.CurveKind.QUAD)
	assert_false(CurveEdgeOps.any_edge_of_kind(doc, ids, EdgeData.CurveKind.CUBIC))
	var none: Array[int] = []
	assert_false(CurveEdgeOps.any_edge_of_kind(doc, none, EdgeData.CurveKind.CUBIC))


## --- Layer z-order (the Layer-mode canvas right-click menu) --------------------------------------
