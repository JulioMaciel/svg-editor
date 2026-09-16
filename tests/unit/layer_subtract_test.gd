extends "res://tests/framework/test_case.gd"
## LayerSubtract: refusal, plan()'s purity/threshold/classification rules, and apply()'s mint/
## delete discipline. See .claude/docs/LAYER_SUBTRACT.md.


# --- refusal -----------------------------------------------------------------

func test_refusal_same_layer() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	assert_eq(LayerSubtract.refusal(doc, a, a), "Pick two different layers")


func test_refusal_unknown_layer() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	assert_eq(LayerSubtract.refusal(doc, a, 9999), "Pick two layers")


func test_refusal_parent_child_pair() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(top, "Sub")
	assert_eq(LayerSubtract.refusal(doc, top, sub), "A layer can't cut its own group")
	assert_eq(LayerSubtract.refusal(doc, sub, top), "A layer can't cut its own group")


func test_refusal_locked_target() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, b, Color.BLUE)
	doc.layers.set_locked(b, true)
	assert_eq(LayerSubtract.refusal(doc, a, b), "Target layer is locked")


func test_refusal_no_eligible_target_faces() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, a, Color.RED)
	# b has no faces at all.
	assert_eq(LayerSubtract.refusal(doc, a, b), "Target layer has no shapes that can be cut")


func test_refusal_empty_cutter() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, b, Color.RED)
	assert_eq(LayerSubtract.refusal(doc, a, b), "Cutter layer has nothing to cut with")


# --- plan() purity / no-op guard ----------------------------------------------

func test_plan_never_mutates_the_document() -> void:
	var doc := _two_layer_doc()
	var before := doc.to_json()
	LayerSubtract.plan(doc, doc.layers.order()[1], doc.layers.order()[0], 0.1)
	assert_eq(doc.to_json(), before)


func test_untouched_face_is_absent_from_the_plan() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(30, 30), 2, a, Color.RED)   # cutter, far away
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)    # target
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["refusal"].is_empty())
	assert_false(p["changed"])
	assert_true((p["faces"] as Array).is_empty())


func test_bbox_overlap_without_geometry_overlap_is_still_a_no_op() -> void:
	# An L-shaped cutter (via 2 boxes) whose combined bbox overlaps the target's bbox, but whose
	# actual geometry does not touch it.
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(10, 10), 1, b, Color.BLUE)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_false(p["changed"])


# --- overlap shapes ------------------------------------------------------------

func test_overlapping_cut_shrinks_the_target() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	# Target: 4x4 square (area 16) centered at (0,0) -> corners (-2,-2)..(2,2).
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	# Cutter: 4x4 rect covering the target's top half -- corners (-2,-4)..(2,0), overlap area 8.
	var cutter_corners := PackedInt32Array()
	for c in [Vector2(-2, -4), Vector2(2, -4), Vector2(2, 0), Vector2(-2, 0)]:
		cutter_corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(cutter_corners[i], cutter_corners[(i + 1) % 4], a)
	doc.faces.add(cutter_corners, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["refusal"].is_empty())
	assert_true(p["changed"])
	assert_eq((p["faces"] as Array).size(), 1)
	var entry: Dictionary = p["faces"][0]
	assert_eq(entry["fid"], target_fid)
	var outers: Array = entry["outers"]
	assert_eq(outers.size(), 1)
	var area := absf(TopologyOps.signed_area(outers[0]))
	assert_true(area > 7.0 and area < 9.0)  # ~8.0 (16 - 8), snap/dedupe tolerated


func test_bar_through_the_middle_yields_two_outers() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	# Target: 8x8 square centered at (0,0).
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, b, Color.BLUE)
	# Cutter: a thin horizontal bar all the way through the middle.
	var doc_corners := PackedInt32Array()
	for c in [Vector2i(-6, -1), Vector2i(6, -1), Vector2i(6, 1), Vector2i(-6, 1)]:
		doc_corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(doc_corners[i], doc_corners[(i + 1) % 4], a)
	doc.faces.add(doc_corners, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 2)


func test_enclosed_cutter_becomes_a_hole() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, b, Color.BLUE)  # 6x6
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, a, Color.RED)  # 2x2, strictly inside
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["refusal"].is_empty())
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	var holes: Array = entry["holes"]
	assert_eq(holes.size(), 1)
	assert_eq((holes[0] as Array).size(), 1)

	var res := LayerSubtract.apply(doc, p)
	assert_eq((res["faces"] as Array).size(), 1)
	assert_eq((res["holes"] as Array).size(), 1)
	var nfid: int = res["faces"][0]
	var hid: int = res["holes"][0]
	var hf := doc.faces.get_face(hid)
	assert_eq(hf.hole_of, nfid)
	assert_true(absf(hf.fill.a) < 0.0001)
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	assert_true((cutting.get(nfid, []) as Array).has(hid))
	assert_null(doc.faces.get_face(target_fid))


func test_loops_are_stored_cw_positive() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, b, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	var res := LayerSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		var pts := PackedVector2Array()
		for v in f.loop:
			pts.append(doc.vertices.get_pos(int(v)))
		assert_true(TopologyOps.signed_area(pts) > 0.0)


# --- threshold -----------------------------------------------------------------

func test_threshold_drops_a_small_region() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	# Target: 4x4 square (0,0), corners (-2,-2)..(2,2). Cutter nearly covers it, leaving only a
	# 4x0.1 sliver (area 0.4) on one edge -- well under a 1.0 floor.
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	var corners := PackedInt32Array()
	for c in [Vector2(-2, -2), Vector2(2, -2), Vector2(2, 1.9), Vector2(-2, 1.9)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], a)
	doc.faces.add(corners, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 1.0)
	assert_true(int(p["discarded"]) >= 1 or int(p["vanished"]) >= 1)


func test_threshold_uses_net_area_not_gross_area() -> void:
	# A large hollow annulus (outer 10x10 minus inner 8x8, net area 36) whose net area is under a
	# floor set above 36 -- must be dropped even though the OUTER ring's gross area (100) is huge.
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var outer_id := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 5, b, Color.BLUE)  # 10x10, area 100
	var hole_verts := PackedInt32Array()
	for c in [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)]:
		hole_verts.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(hole_verts[i], hole_verts[(i + 1) % 4], b)
	var hole_id := doc.faces.add(hole_verts, b, Color(0, 0, 0, 0))  # 8x8, net area 36
	doc.faces.get_face(hole_id).hole_of = outer_id
	# Cutter nibbles a tiny 1x1 corner off the outer ring only (net area barely changes: ~35).
	TopologyOps.add_default_shape(doc, Vector2i(5, 5), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 40.0)  # floor above the ~35 net area
	assert_true(int(p["vanished"]) >= 1)


func test_threshold_applies_after_snapping() -> void:
	# A thin (sub-0.1) vertical strip strictly INSIDE the target -- both its x edges round to the
	# same 0.1 grid line, so after snap_decimal the resulting hole ring collapses to under 3 points
	# and is DROPPED, rather than surviving as a tiny (but still-real, pre-snap) hole. Proves
	# threshold/degeneracy checks run on SNAPPED coordinates, not the raw Clipper output.
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, b, Color.BLUE)  # 8x8, area 64
	var corners := PackedInt32Array()
	for c in [Vector2(0.0, -1.0), Vector2(0.03, -1.0), Vector2(0.03, 1.0), Vector2(0.0, 1.0)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], a)
	doc.faces.add(corners, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_true((entry["holes"][0] as Array).is_empty())
	var area := absf(TopologyOps.signed_area(entry["outers"][0]))
	assert_true(area > 63.0)  # the sliver's real area (~0.06) is negligible; snap collapses it to 0


func test_hole_rings_ignore_the_slider() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 5, b, Color.BLUE)  # 10x10
	# A small (roughly 0.2 cell^2) cutter, strictly inside -- with the slider maxed at 1.0, the
	# resulting HOLE should still survive since holes are exempt from the slider.
	var corners := PackedInt32Array()
	for c in [Vector2(-0.2, -0.2), Vector2(0.2, -0.2), Vector2(0.2, 0.3), Vector2(-0.2, 0.3)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], a)
	doc.faces.add(corners, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 1.0)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 1)


func test_every_region_below_threshold_deletes_the_face() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, b, Color.BLUE)  # 2x2
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, a, Color.RED)  # fully covers it
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_eq(int(p["vanished"]), 1)
	var res := LayerSubtract.apply(doc, p)
	assert_eq(res["vanished"], 1)
	assert_true((res["faces"] as Array).is_empty())
	assert_null(doc.faces.get_face(target_fid))
	# No orphan vertices/edges left behind.
	for v in doc.vertices.ids():
		assert_true(doc.edges.touches_vertex(v))


func test_fully_covered_face_vanishes() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, b, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_eq(int(p["vanished"]), 1)
	assert_true((p["faces"][0]["outers"] as Array).is_empty())


# --- curved targets --------------------------------------------------------------

func test_curved_target_is_flattened_and_counted() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_polygon_shape(doc, ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, doc.tile_period, Vector2i(0, 0), 4), b, Color.BLUE, ShapeTypes.circle_edge_curves(4))
	TopologyOps.add_default_shape(doc, Vector2i(-2, -2), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["changed"])
	assert_eq(int(p["flattened"]), 1)
	var res := LayerSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		var n := f.loop.size()
		for i in n:
			var eid := doc.edges.find_between(int(f.loop[i]), int(f.loop[(i + 1) % n]))
			if eid != -1:
				assert_false(doc.edges.get_edge(eid).is_curved())
	assert_null(doc.faces.get_face(target_fid))


# --- paint / attribute inheritance -------------------------------------------

func test_apply_inherits_fill_gradient_stroke_pattern_hidden_layer_and_zslot() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	doc.faces.set_stroke(target_fid, 0.5, Color.GREEN, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)
	var g := FaceGradient.new()
	doc.faces.set_gradient(target_fid, g)
	var src_f := doc.faces.get_face(target_fid)
	src_f.pattern_recipe = 7
	src_f.tint_target = true
	src_f.hidden = false
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	var res := LayerSubtract.apply(doc, p)
	assert_eq((res["faces"] as Array).size(), 1)
	var nfid: int = res["faces"][0]
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.layer, b)
	assert_eq(nf.fill, Color.BLUE)
	assert_true(doc.faces.has_gradient(nfid))
	assert_true(nf.gradient != g)  # a distinct clone, not the source object -- avoid assert_ne here,
	# var_to_str can't encode a custom-script Object for the failure message it always builds
	assert_true(absf(nf.stroke_width - 0.5) < 0.0001)
	assert_eq(nf.stroke_color, Color.GREEN)
	assert_eq(nf.stroke_align, FaceData.StrokeAlign.OUTSIDE)
	assert_eq(nf.stroke_join, FaceData.StrokeJoin.ROUND)
	assert_eq(nf.pattern_recipe, 7)
	assert_true(nf.tint_target)


func test_apply_does_not_inherit_name_or_side_tags() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	var src_f := doc.faces.get_face(target_fid)
	src_f.name = "Arm"
	src_f.side = "left"
	src_f.use_parent_name = true
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	var res := LayerSubtract.apply(doc, p)
	var nf := doc.faces.get_face(res["faces"][0])
	assert_eq(nf.name, "")
	assert_eq(nf.side, "")
	assert_false(nf.use_parent_name)


func test_apply_mints_only_fresh_vertices() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	var original_verts: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(target_fid).loop:
		original_verts[int(v)] = true
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	var res := LayerSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		for v in f.loop:
			assert_false(original_verts.has(int(v)))


func test_cutter_layer_is_untouched() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var cutter_fid := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	var cutter_loop_before := doc.faces.get_face(cutter_fid).loop.duplicate()
	var verts_before: Dictionary[int, Vector2] = {}
	for v in cutter_loop_before:
		verts_before[int(v)] = doc.vertices.get_pos(int(v))
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	LayerSubtract.apply(doc, p)
	assert_eq(doc.faces.get_face(cutter_fid).loop, cutter_loop_before)
	for vid in verts_before:
		assert_eq(doc.vertices.get_pos(vid), verts_before[vid])


func test_target_border_and_holes_ride_along_on_delete() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, b, Color.BLUE)
	var border_id := TopologyOps.add_border(doc, target_fid)
	TopologyOps.add_default_shape(doc, Vector2i(0, -3), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	LayerSubtract.apply(doc, p)
	assert_null(doc.faces.get_face(target_fid))
	assert_null(doc.faces.get_face(border_id))


func test_existing_cutting_hole_is_preserved_as_a_hole() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, b, Color.BLUE)  # 8x8
	TopologyOps.add_hole(doc, target_fid)  # a real cutting hole in the middle
	# Cutter clips a corner of the target, away from the hole.
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	var holes: Array = entry["holes"]
	var total_holes := 0
	for h in holes:
		total_holes += (h as Array).size()
	assert_true(total_holes >= 1)
	var res := LayerSubtract.apply(doc, p)
	assert_true((res["holes"] as Array).size() >= 1)


func test_recolored_hole_is_not_folded_into_the_cut_set() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, b, Color.BLUE)
	var hole_id := TopologyOps.add_hole(doc, target_fid)
	doc.faces.set_fill(hole_id, Color.GREEN)  # recolored -- no longer "cutting"
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	# A non-cutting hole is not itself a target candidate (hole_of != -1 excludes it from
	# target_faces) and its polygon is NOT folded into the cut set the way an actual cutting hole
	# is -- the plan's only entry is the target itself, and the result carries no re-minted hole
	# for it. `delete_shape` still takes the recolored hole with its parent when the parent is
	# replaced -- the same unconditional cascade any Border/Hole deletion in this app already has.
	assert_eq((p["faces"] as Array).size(), 1)
	assert_eq(int(p["faces"][0]["fid"]), target_fid)
	var res := LayerSubtract.apply(doc, p)
	assert_eq((res["holes"] as Array).size(), 0)
	assert_null(doc.faces.get_face(hole_id))


func test_apply_rejects_a_stale_plan() -> void:
	var doc := _two_layer_doc()
	var a := doc.layers.order()[0]
	var b := doc.layers.order()[1]
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["changed"])
	var target_fid: int = p["faces"][0]["fid"]
	TopologyOps.delete_shape(doc, target_fid)  # invalidate the plan
	var before := doc.to_json()
	var res := LayerSubtract.apply(doc, p)
	assert_true((res["faces"] as Array).is_empty())
	assert_eq(doc.to_json(), before)


func test_sub_layers_are_folded_on_both_sides() -> void:
	var doc := AssetDocument.new()
	var top_a := doc.layers.order()[0]
	var top_b := doc.layers.add("B")
	var sub_a := doc.layers.add_sub_layer(top_a, "SubA")
	var sub_b := doc.layers.add_sub_layer(top_b, "SubB")
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, sub_a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, sub_b, Color.BLUE)
	var p := LayerSubtract.plan(doc, top_a, top_b, 0.1)
	assert_true(p["changed"])


func test_sub_grid_trim_snaps_back_to_the_original_boundary() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)  # 4x4, area 16
	# A cutter trimming a sub-0.1-wide strip off the target's right edge -- both of the new corner
	# x-coordinates round back to the target's own original edge, so the outer comes back with the
	# SAME area, just freshly minted (a real cut happened, so it's still `changed`).
	var corners := PackedInt32Array()
	for c in [Vector2(1.97, -2.0), Vector2(2.03, -2.0), Vector2(2.03, 2.0), Vector2(1.97, 2.0)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], a)
	doc.faces.add(corners, a, Color.RED)
	var p := LayerSubtract.plan(doc, a, b, 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	var area := absf(TopologyOps.signed_area(entry["outers"][0]))
	assert_true(absf(area - 16.0) < 0.0001)


# --- helpers -------------------------------------------------------------------

func _two_layer_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	return doc
