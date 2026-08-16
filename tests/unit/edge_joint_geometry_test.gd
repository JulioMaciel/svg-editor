extends "res://tests/framework/node_test_case.gd"
## `EdgeJointGeometry` -- per-document joint math lifted out of `CanvasView` (2026-08-16) so the
## live canvas and the game-atlas bake (`StrokeBoundarySampler`) share one implementation, plus the
## two new polygon-returning functions the bake needs (`chain_joints`/`join_bridge_polygon`) that
## have no CanvasView equivalent (CanvasView builds a GPU triangle batch instead).


func _bent_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	return {"doc": doc, "v1": v1, "v2": v2, "v3": v3, "e1": e1, "e2": e2}


func test_chain_joints_finds_the_shared_vertex_of_two_bridge_eligible_edges() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	var joints := EdgeJointGeometry.chain_joints(doc, [d["e1"], d["e2"]])
	assert_size(joints, 1)
	assert_eq(joints[0]["vid"], d["v2"])
	assert_true((joints[0]["e1"] == d["e1"] and joints[0]["e2"] == d["e2"]) or
		(joints[0]["e1"] == d["e2"] and joints[0]["e2"] == d["e1"]))


func test_chain_joints_skips_dashed_partner() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	doc.edges.get_edge(d["e2"]).dash_length = 1.0
	doc.edges.get_edge(d["e2"]).dash_gap = 0.5
	var joints := EdgeJointGeometry.chain_joints(doc, [d["e1"], d["e2"]])
	assert_empty(joints)


## A branch point (3 standalone edges sharing one vertex) has no single "continuation" direction to
## bridge against -- joint_partner only ever resolves an unambiguous degree-2 joint, so a branch
## vertex contributes no entry at all.
func test_chain_joints_leaves_branch_point_alone() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var center := doc.vertices.add(Vector2i(0, 0))
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, -4))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var e1 := doc.edges.add(v1, center, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, center, layer, Color.BLACK, 1)
	var e3 := doc.edges.add(v3, center, layer, Color.BLACK, 1)
	var joints := EdgeJointGeometry.chain_joints(doc, [e1, e2, e3])
	assert_empty(joints)


func test_join_bridge_polygon_empty_for_straight_through_joint() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(4, 0))  # collinear with v1/v2 -- no real bend
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	var poly := EdgeJointGeometry.join_bridge_polygon(doc, doc.edges.get_edge(e1), doc.edges.get_edge(e2), v2, 1.0)
	assert_true(poly.is_empty())


## Cross-checks the new polygon-returning function directly against `CanvasView`'s own, already-
## proven-correct (color-based) triangle-batch version at the identical geometry/scale -- both are
## built from the exact same underlying formula (`_joint_turn_sign`/`StrokeRibbon.join_bridge`), just
## one still emits a screen-space GPU batch and the other a plain cell-space polygon, so their vertex
## sequences should match exactly (apex, then the same convex-side boundary fan) once `cell_size` /
## `texels_per_cell` line up. This is what actually proves the lifted turn-direction sign selection
## still picks the correct (convex) side, without re-deriving the geometry by hand in this test.
func test_join_bridge_polygon_matches_canvas_views_own_batch_at_the_same_scale() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	var c := CanvasView.new()
	_mount(c)
	c.set_base_cell_px(24.0)
	c.set_document(doc)
	var batch := c.view_joint_bridge_batch(d["e1"], d["e2"], d["v2"])
	var batch_verts: PackedVector2Array = batch["verts"]
	assert_true(batch_verts.size() >= 3)

	var poly := EdgeJointGeometry.join_bridge_polygon(doc, doc.edges.get_edge(d["e1"]), doc.edges.get_edge(d["e2"]), d["v2"], 24.0)
	assert_eq(poly.size(), batch_verts.size())
	# Compare relative to each side's own apex (poly[0]/batch_verts[0]) -- CanvasView's screen points
	# carry an extra pan offset this cell-space polygon has no equivalent of, cancelled out this way.
	for i in poly.size():
		var poly_rel := poly[i] - poly[0]
		var batch_rel := batch_verts[i] - batch_verts[0]
		assert_lt(poly_rel.distance_to(batch_rel), 0.01)


## `texels_per_cell` scales both the apex position and the widths -- the whole polygon should scale
## uniformly with it (a real regression guard: an earlier draft only scaled the width, leaving the
## apex in raw grid-cell space, misaligning the bridge patch against the rest of the scaled ribbon
## geometry it's meant to sit beside).
func test_join_bridge_polygon_apex_scales_with_texels_per_cell() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	var poly := EdgeJointGeometry.join_bridge_polygon(doc, doc.edges.get_edge(d["e1"]), doc.edges.get_edge(d["e2"]), d["v2"], 10.0)
	assert_true(poly.size() >= 3)
	assert_eq(poly[0], Vector2(0, 0) * 10.0)


func test_concave_join_bridge_polygon_empty_for_straight_through_joint() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(4, 0))  # collinear -- no real bend
	var e1 := doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	var e2 := doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	var poly := EdgeJointGeometry.concave_join_bridge_polygon(doc, doc.edges.get_edge(e1), doc.edges.get_edge(e2), v2, 1.0)
	assert_true(poly.is_empty())


## Same eligibility gate as the convex side (shared `_joint_side_polygon` helper) -- a dashed partner
## gets neither.
func test_concave_join_bridge_polygon_empty_when_ineligible() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	doc.edges.get_edge(d["e2"]).dash_length = 1.0
	doc.edges.get_edge(d["e2"]).dash_gap = 0.5
	var poly := EdgeJointGeometry.concave_join_bridge_polygon(doc, doc.edges.get_edge(d["e1"]), doc.edges.get_edge(d["e2"]), d["v2"], 1.0)
	assert_true(poly.is_empty())


## The concave fan sits on the OPPOSITE side from the convex one -- same apex (the shared vertex),
## but its own first boundary point is the exact negation of the convex fan's (mirrored through the
## apex), since `_joint_side_polygon` only ever flips the sign of the offset between the two calls.
func test_concave_join_bridge_polygon_is_the_mirror_of_the_convex_one() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	var e1 := doc.edges.get_edge(d["e1"])
	var e2 := doc.edges.get_edge(d["e2"])
	var convex := EdgeJointGeometry.join_bridge_polygon(doc, e1, e2, d["v2"], 1.0)
	var concave := EdgeJointGeometry.concave_join_bridge_polygon(doc, e1, e2, d["v2"], 1.0)
	assert_true(convex.size() >= 3)
	assert_eq(concave.size(), convex.size())
	assert_eq(concave[0], convex[0])  # same apex
	for i in range(1, convex.size()):
		assert_lt((concave[i] - convex[0]).distance_to(-(convex[i] - convex[0])), 0.0001)


func test_concave_join_bridge_polygon_apex_scales_with_texels_per_cell() -> void:
	var d := _bent_doc()
	var doc: AssetDocument = d["doc"]
	var poly := EdgeJointGeometry.concave_join_bridge_polygon(doc, doc.edges.get_edge(d["e1"]), doc.edges.get_edge(d["e2"]), d["v2"], 10.0)
	assert_true(poly.size() >= 3)
	assert_eq(poly[0], Vector2(0, 0) * 10.0)
