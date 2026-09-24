extends "res://tests/framework/test_case.gd"
## ShapeSubtract: the selection-driven cutter/target split, refusal, plan()'s purity/threshold/
## classification/refit rules, and apply()'s mint/delete discipline. See .claude/docs/SUBTRACT.md.
##
## "Front-most" is TRUE paint order -- layer order first, then z-slot within a layer -- so every
## fixture here builds its CUTTER last, on the top-most layer it uses. That is what makes it the
## cutter rather than a target.


# --- the cutter/target split ------------------------------------------------------

func test_the_front_most_selected_shape_is_the_cutter() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var front := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, [back, front])
	assert_eq(int(c["cutter"]), front)
	assert_eq(c["targets"], [back])
	# ...and the pick follows the Z-ORDER, not the order the ids were passed in.
	doc.faces.place_behind(front, back)
	var c2 := ShapeSubtract.candidates(doc, [back, front])
	assert_eq(int(c2["cutter"]), back)
	assert_eq(c2["targets"], [front])


func test_one_cutter_cuts_every_other_selected_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var t1 := TopologyOps.add_default_shape(doc, Vector2i(-2, 0), 2, layer, Color.BLUE)
	var t2 := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 2, layer, Color.GREEN)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [t1, t2, cutter], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_eq(int(p["cutter"]), cutter)
	assert_eq((p["faces"] as Array).size(), 2)


func test_a_border_hole_or_instance_is_never_a_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var host := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var border := TopologyOps.add_border(doc, host)
	var hole := TopologyOps.add_hole(doc, host)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, [border, hole, host, cutter])
	assert_eq(int(c["cutter"]), cutter)
	assert_eq(c["targets"], [host])


func test_a_locked_layer_shape_is_never_a_target() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var c_layer := doc.layers.add("C")  # top -- so the cutter is genuinely front-most
	var locked_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, a, Color.BLUE)
	doc.layers.set_locked(a, true)
	var free_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.GREEN)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, c_layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, [locked_fid, free_fid, cutter])
	assert_eq(int(c["cutter"]), cutter)
	assert_eq(c["targets"], [free_fid])


# --- refusal -----------------------------------------------------------------

func test_refusal_needs_a_grid_asset() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_eq(ShapeSubtract.refusal(doc, []), "Subtract needs a grid asset")


func test_refusal_fewer_than_two_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	assert_eq(ShapeSubtract.refusal(doc, []), "Select 2+ shapes -- the front one cuts the rest")
	assert_eq(ShapeSubtract.refusal(doc, [fid]), "Select 2+ shapes -- the front one cuts the rest")


func test_refusal_when_every_pick_is_a_cutting_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var h1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var h2 := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, layer, Color.BLUE)
	var hole1 := TopologyOps.add_hole(doc, h1)
	var hole2 := TopologyOps.add_hole(doc, h2)
	assert_eq(ShapeSubtract.refusal(doc, [hole1, hole2]), "The front shape can't cut (it's a hole)")


func test_refusal_when_nothing_is_left_to_cut() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var locked_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, a, Color.BLUE)
	doc.layers.set_locked(a, true)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, b, Color.RED)
	assert_eq(ShapeSubtract.refusal(doc, [locked_fid, cutter]),
		"Nothing left to cut -- the other shapes are locked or can't be replaced")


func test_eligible_count_is_the_cheap_gate() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	assert_eq(ShapeSubtract.eligible_count(doc, [f1, f2]), 2)
	assert_eq(ShapeSubtract.eligible_count(doc, [f1, 9999]), 1)


# --- plan() purity / no-op guard ----------------------------------------------

func test_plan_never_mutates_the_document() -> void:
	var doc := _cut_doc()
	var before := doc.to_json()
	ShapeSubtract.plan(doc, _all_faces(doc), 0.1)
	assert_eq(doc.to_json(), before)


func test_untouched_face_is_absent_from_the_plan() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 2, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_false(p["changed"])
	assert_true((p["faces"] as Array).is_empty())


func test_bbox_overlap_without_geometry_overlap_is_still_a_no_op() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(10, 10), 1, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)
	assert_false(ShapeSubtract.plan(doc, [target, cutter], 0.1)["changed"])


# --- overlap shapes ------------------------------------------------------------

func test_overlapping_cut_shrinks_the_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	# Target: 4x4 square (area 16) centered at (0,0) -> corners (-2,-2)..(2,2).
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	# Cutter: 4x4 rect covering the target's top half -- corners (-2,-4)..(2,0), overlap area 8.
	var cutter := _rect(doc, layer, [Vector2(-2, -4), Vector2(2, -4), Vector2(2, 0), Vector2(-2, 0)])
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_true(p["changed"])
	assert_eq((p["faces"] as Array).size(), 1)
	var entry: Dictionary = p["faces"][0]
	assert_eq(entry["fid"], target_fid)
	assert_eq((entry["outers"] as Array).size(), 1)
	var area := absf(TopologyOps.signed_area(entry["outer_rings"][0]))
	assert_true(area > 7.0 and area < 9.0)  # ~8.0 (16 - 8), snap/dedupe tolerated


func test_bar_through_the_middle_yields_two_outers() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8
	var cutter := _rect(doc, layer, [Vector2(-6, -1), Vector2(6, -1), Vector2(6, 1), Vector2(-6, 1)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	assert_eq((p["faces"][0]["outers"] as Array).size(), 2)


func test_enclosed_cutter_becomes_a_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, layer, Color.BLUE)  # 6x6
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)  # 2x2 inside
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	assert_true(p["refusal"].is_empty())
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 1)

	var res := ShapeSubtract.apply(doc, p)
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
	var doc := _cut_doc()
	var p := ShapeSubtract.plan(doc, _all_faces(doc), 0.1)
	var res := ShapeSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		var pts := PackedVector2Array()
		for v in f.loop:
			pts.append(doc.vertices.get_pos(int(v)))
		assert_true(TopologyOps.signed_area(pts) > 0.0)


# --- threshold -----------------------------------------------------------------

func test_threshold_drops_a_small_region() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	# Target: 4x4 square (0,0). Cutter nearly covers it, leaving only a 4x0.1 sliver (area 0.4).
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := _rect(doc, layer, [Vector2(-2, -2), Vector2(2, -2), Vector2(2, 1.9), Vector2(-2, 1.9)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 1.0)
	assert_true(int(p["discarded"]) >= 1 or int(p["vanished"]) >= 1)


func test_threshold_uses_net_area_not_gross_area() -> void:
	# A large hollow annulus (outer 10x10 minus inner 8x8, net area 36) whose net area is under a
	# floor set above 36 -- must be dropped even though the OUTER ring's gross area (100) is huge.
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var outer_id := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 5, layer, Color.BLUE)
	var hole_verts := PackedInt32Array()
	for c in [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)]:
		hole_verts.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(hole_verts[i], hole_verts[(i + 1) % 4], layer)
	var hole_id := doc.faces.add(hole_verts, layer, Color(0, 0, 0, 0))  # 8x8, net area 36
	doc.faces.get_face(hole_id).hole_of = outer_id
	# Cutter nibbles a tiny 1x1 corner off the outer ring only (net area barely changes: ~35).
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(5, 5), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [outer_id, cutter], 40.0)
	assert_true(int(p["vanished"]) >= 1)


func test_threshold_applies_after_snapping() -> void:
	# A thin (sub-0.1) vertical strip strictly INSIDE the target -- both its x edges round to the
	# same 0.1 grid line, so after snap_decimal the resulting hole ring collapses to under 3 points
	# and is DROPPED, rather than surviving as a tiny (but still-real, pre-snap) hole. Proves
	# threshold/degeneracy checks run on SNAPPED coordinates, not the raw Clipper output.
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8
	var cutter := _rect(doc, layer, [Vector2(0.0, -1.0), Vector2(0.03, -1.0), Vector2(0.03, 1.0), Vector2(0.0, 1.0)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_true((entry["holes"][0] as Array).is_empty())
	var area := absf(TopologyOps.signed_area(entry["outer_rings"][0]))
	assert_true(area > 63.0)  # the sliver's real area (~0.06) is negligible; snap collapses it to 0


func test_hole_rings_ignore_the_slider() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 5, layer, Color.BLUE)  # 10x10
	# A small (roughly 0.2 cell^2) cutter, strictly inside -- with the slider maxed at 1.0, the
	# resulting HOLE should still survive since holes are exempt from the slider.
	var cutter := _rect(doc, layer, [Vector2(-0.2, -0.2), Vector2(0.2, -0.2), Vector2(0.2, 0.3), Vector2(-0.2, 0.3)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 1.0)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 1)


func test_every_region_below_threshold_deletes_the_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.BLUE)  # 2x2
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)  # covers it
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	assert_eq(int(p["vanished"]), 1)
	var res := ShapeSubtract.apply(doc, p)
	assert_eq(res["vanished"], 1)
	assert_true((res["faces"] as Array).is_empty())
	assert_null(doc.faces.get_face(target_fid))
	# No orphan vertices/edges left behind.
	for v in doc.vertices.ids():
		assert_true(doc.edges.touches_vertex(v))


# --- curves --------------------------------------------------------------------

func test_a_curved_target_keeps_its_curves_and_stays_cheap() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_polygon_shape(doc,
		ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, doc.tile_period, Vector2i(0, 0), 4),
		layer, Color.BLUE, ShapeTypes.circle_edge_curves(4))
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(-4, -4), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	assert_true(p["changed"])
	assert_eq(int(p["refit"]), 1)
	assert_eq(int(p["flattened"]), 0)
	var res := ShapeSubtract.apply(doc, p)
	var curved := 0
	var total := 0
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		total += f.loop.size()
		var n := f.loop.size()
		for i in n:
			var eid := doc.edges.find_between(int(f.loop[i]), int(f.loop[(i + 1) % n]))
			if eid != -1 and doc.edges.get_edge(eid).is_curved():
				curved += 1
	assert_true(curved > 0)
	# The whole point: a 12-samples-per-edge flatten would be ~48 vertices for a 4-sided circle.
	assert_lt(total, 20)
	assert_null(doc.faces.get_face(target_fid))


func test_a_straight_cut_result_carries_no_curves() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := _rect(doc, layer, [Vector2(-2, -4), Vector2(2, -4), Vector2(2, 0), Vector2(-2, 0)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_eq(int(p["refit"]), 0)
	var res := ShapeSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		var n := f.loop.size()
		assert_eq(n, 4)  # a rectangle stays a rectangle -- no fitted extra anchors
		for i in n:
			var eid := doc.edges.find_between(int(f.loop[i]), int(f.loop[(i + 1) % n]))
			if eid != -1:
				assert_false(doc.edges.get_edge(eid).is_curved())


func test_a_bowed_cutter_cuts_along_its_own_bulge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8 = 64
	var cutter := TopologyOps.add_polygon_shape(doc,
		ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, doc.tile_period, Vector2i(0, -4), 3),
		layer, Color.RED, ShapeTypes.circle_edge_curves(3))
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	var area := absf(TopologyOps.signed_area(p["faces"][0]["outer_rings"][0]))
	# A circle of radius 3 centered on the target's top edge removes ~half its area (~14.1), which a
	# STRAIGHT-edged reading of the same 6-gon would under-remove by several cells.
	assert_true(area > 47.0 and area < 52.0)


# --- cutter side effects ----------------------------------------------------------

func test_a_donut_cutter_does_not_cut_through_its_own_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 5, layer, Color.BLUE)  # 10x10
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, layer, Color.RED)   # 6x6
	TopologyOps.add_hole(doc, cutter)  # the cutter is a donut now
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	# The ring left standing INSIDE the donut is an island, so the result is an outer with a hole
	# (the donut's own band) plus that island -- either way, more area survives than the donut's
	# full 6x6 footprint would have left.
	var kept := 0.0
	for ring in (entry["outer_rings"] as Array[PackedVector2Array]):
		kept += absf(TopologyOps.signed_area(ring))
	assert_true(kept > 100.0 - 36.0 + 0.5)


func test_cutter_is_untouched() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter_fid := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var cutter_loop_before := doc.faces.get_face(cutter_fid).loop.duplicate()
	var verts_before: Dictionary[int, Vector2] = {}
	for v in cutter_loop_before:
		verts_before[int(v)] = doc.vertices.get_pos(int(v))
	var p := ShapeSubtract.plan(doc, [target, cutter_fid], 0.1)
	ShapeSubtract.apply(doc, p)
	assert_eq(doc.faces.get_face(cutter_fid).loop, cutter_loop_before)
	for vid in verts_before:
		assert_eq(doc.vertices.get_pos(vid), verts_before[vid])


# --- paint / attribute inheritance -------------------------------------------

func test_apply_inherits_fill_gradient_stroke_pattern_hidden_layer_and_zslot() -> void:
	var doc := AssetDocument.new()
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	doc.faces.set_stroke(target_fid, 0.5, Color.GREEN, FaceData.StrokeAlign.OUTSIDE, FaceData.StrokeJoin.ROUND)
	var g := FaceGradient.new()
	doc.faces.set_gradient(target_fid, g)
	var src_f := doc.faces.get_face(target_fid)
	src_f.pattern_recipe = 7
	src_f.tint_target = true
	src_f.hidden = false
	# Same layer as the target, minted after it: front-most, so it is the cutter.
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, b, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	var res := ShapeSubtract.apply(doc, p)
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
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var src_f := doc.faces.get_face(target_fid)
	src_f.name = "Arm"
	src_f.side = "left"
	src_f.use_parent_name = true
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	var nf := doc.faces.get_face(res["faces"][0])
	assert_eq(nf.name, "")
	assert_eq(nf.side, "")
	assert_false(nf.use_parent_name)


func test_apply_mints_only_fresh_vertices() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var original_verts: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(target_fid).loop:
		original_verts[int(v)] = true
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		for v in f.loop:
			assert_false(original_verts.has(int(v)))


func test_target_border_and_holes_ride_along_on_delete() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, layer, Color.BLUE)
	var border_id := TopologyOps.add_border(doc, target_fid)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -3), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	ShapeSubtract.apply(doc, p)
	assert_null(doc.faces.get_face(target_fid))
	assert_null(doc.faces.get_face(border_id))


func test_existing_cutting_hole_is_preserved_as_a_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8
	TopologyOps.add_hole(doc, target_fid)  # a real cutting hole in the middle
	# Cutter clips a corner of the target, away from the hole.
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	var total_holes := 0
	for h in (entry["holes"] as Array):
		total_holes += (h as Array).size()
	assert_true(total_holes >= 1)
	var res := ShapeSubtract.apply(doc, p)
	assert_true((res["holes"] as Array).size() >= 1)


func test_recolored_hole_is_not_folded_into_the_cut_set() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var hole_id := TopologyOps.add_hole(doc, target_fid)
	doc.faces.set_fill(hole_id, Color.GREEN)  # recolored -- no longer "cutting"
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, [target_fid, cutter], 0.1)
	# A non-cutting hole is not itself a target candidate (hole_of != -1 excludes it) and its polygon
	# is NOT folded into the cut set the way an actual cutting hole is -- the plan's only entry is the
	# target itself, and the result carries no re-minted hole for it. `delete_shape` still takes the
	# recolored hole with its parent when the parent is replaced -- the same unconditional cascade any
	# Border/Hole deletion in this app already has.
	assert_eq((p["faces"] as Array).size(), 1)
	assert_eq(int(p["faces"][0]["fid"]), target_fid)
	var res := ShapeSubtract.apply(doc, p)
	assert_eq((res["holes"] as Array).size(), 0)
	assert_null(doc.faces.get_face(hole_id))


func test_apply_rejects_a_stale_plan() -> void:
	var doc := _cut_doc()
	var p := ShapeSubtract.plan(doc, _all_faces(doc), 0.1)
	assert_true(p["changed"])
	var target_fid: int = p["faces"][0]["fid"]
	TopologyOps.delete_shape(doc, target_fid)  # invalidate the plan
	var before := doc.to_json()
	var res := ShapeSubtract.apply(doc, p)
	assert_true((res["faces"] as Array).is_empty())
	assert_eq(doc.to_json(), before)


func test_targets_may_span_several_layers() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var t1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, a, Color.BLUE)
	var t2 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.GREEN)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, b, Color.RED)
	var p := ShapeSubtract.plan(doc, [t1, t2, cutter], 0.1)
	assert_eq((p["faces"] as Array).size(), 2)
	var res := ShapeSubtract.apply(doc, p)
	var layers: Array[int] = []
	for fid in (res["faces"] as Array):
		layers.append(doc.faces.get_face(fid).layer)
	assert_true(layers.has(a) and layers.has(b))  # each region stays on its own source layer


func test_sub_grid_trim_snaps_back_to_the_original_boundary() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)  # 4x4 = 16
	# A cutter trimming a sub-0.1-wide strip off the target's right edge -- both of the new corner
	# x-coordinates round back to the target's own original edge, so the outer comes back with the
	# SAME area, just freshly minted (a real cut happened, so it's still `changed`).
	var cutter := _rect(doc, layer, [Vector2(1.97, -2.0), Vector2(2.03, -2.0), Vector2(2.03, 2.0), Vector2(1.97, 2.0)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	var area := absf(TopologyOps.signed_area(entry["outer_rings"][0]))
	assert_true(absf(area - 16.0) < 0.0001)


# --- helpers -------------------------------------------------------------------

## One 4x4 target with a 2x2 cutter overlapping its top edge -- the cutter minted LAST, so it is
## front-most and therefore the cutter.
func _cut_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	return doc


func _all_faces(doc: AssetDocument) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		out.append(fid)
	return out


func _rect(doc: AssetDocument, layer: int, corners: Array) -> int:
	var ids := PackedInt32Array()
	for c: Vector2 in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


# --- Subtract Z: every shape trimmed by the ones in FRONT of it -----------------
# The rendering must come out unchanged -- only already-hidden overdraw is removed. See
# .claude/docs/SUBTRACT.md "Subtract Z".

## Three overlapping squares, back to front A/B/C: A loses B and C, B loses C, C is cut by nothing
## and so never enters the plan at all.
func test_z_cuts_each_shape_by_everything_in_front_of_it() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var b := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 4, layer, Color.GREEN)
	var c := TopologyOps.add_default_shape(doc, Vector2i(4, 0), 4, layer, Color.RED)
	var p := ShapeSubtract.plan_z(doc, [a, b, c], 0.1)
	assert_true(String(p["refusal"]).is_empty())
	assert_true(bool(p["changed"]))
	assert_eq(int(p["cutter"]), -1)  # no single cutter in Z mode
	var touched: Array[int] = []
	for entry in (p["faces"] as Array):
		touched.append(int(entry["fid"]))
	assert_true(touched.has(a))
	assert_true(touched.has(b))
	assert_false(touched.has(c))  # front-most: nothing cuts it


## A loses what BOTH front squares cover, not just the nearest one -- the cuts accumulate front to
## back. Each front square cuts SHRUNK by the underlap (0.25 cells here), so A keeps its own whole
## outline and gets one hole hidden under each of them.
func test_z_accumulates_every_shape_in_front_not_just_the_nearest() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(0, 2)])
	var b := _rect(doc, layer, [Vector2(0, 0), Vector2(2, 0), Vector2(2, 2), Vector2(0, 2)])
	var c := _rect(doc, layer, [Vector2(4, 0), Vector2(6, 0), Vector2(6, 2), Vector2(4, 2)])
	var p := ShapeSubtract.plan_z(doc, [a, b, c], ShapeSubtract.Z_DEFAULT_AREA)
	var entry := _entry_for(p, a)
	assert_false(entry.is_empty())
	var rings: Array[PackedVector2Array] = entry["outer_rings"]
	assert_eq(rings.size(), 1)
	assert_true(absf(absf(TopologyOps.signed_area(rings[0])) - 12.0) < 0.001)  # its own 6x2 outline
	var holes: Array = (entry["hole_rings"] as Array)[0]
	assert_eq(holes.size(), 2)
	for h: PackedVector2Array in holes:
		var box := RegionBool.bbox(h)
		var under_b := Rect2(0.2, 0.2, 1.6, 1.6).grow(0.01).encloses(box)
		var under_c := Rect2(4.2, 0.2, 1.6, 1.6).grow(0.01).encloses(box)
		assert_true(under_b or under_c)


## Paint order decides, not creation order: re-stacking with place_behind swaps who trims whom.
func test_z_follows_paint_order_not_creation_order() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var b := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 4, layer, Color.GREEN)
	var p := ShapeSubtract.plan_z(doc, [a, b], 0.1)
	assert_eq((p["faces"] as Array).size(), 1)
	assert_eq(int((p["faces"] as Array)[0]["fid"]), a)  # b was created last, so it paints in front
	doc.faces.place_behind(b, a)  # now b is BEHIND a
	var p2 := ShapeSubtract.plan_z(doc, [a, b], 0.1)
	assert_eq((p2["faces"] as Array).size(), 1)
	assert_eq(int((p2["faces"] as Array)[0]["fid"]), b)


## A hidden shape draws nothing, so trimming to it would delete visible art -- it never cuts. The
## deliberate difference from the one-cutter plan(), where any shape may cut.
func test_z_a_hidden_shape_never_cuts() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var front := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 4, layer, Color.GREEN)
	doc.faces.get_face(front).hidden = true
	var p := ShapeSubtract.plan_z(doc, [back, front], 0.1)
	assert_false(bool(p["changed"]))
	assert_true(String(p["refusal"]).is_empty())  # a legal selection -- the hidden one just can't cut
	doc.faces.get_face(front).hidden = false
	assert_true(bool(ShapeSubtract.plan_z(doc, [back, front], 0.1)["changed"]))


## The "nothing can cut" refusal is for a selection where NO pick could ever cut -- every one of
## them hidden or see-through. The panel shows it verbatim, so it is pinned.
func test_z_refusal_when_nothing_in_the_selection_can_cut() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var b := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 4, layer, Color.GREEN)
	doc.faces.get_face(a).hidden = true
	doc.faces.get_face(b).hidden = true
	assert_eq(ShapeSubtract.refusal_z(doc, [a, b]),
		"Nothing can cut -- the shapes in front are hidden or see-through")


## Same reasoning for a see-through shape: what is behind it still shows, so it may not cut.
func test_z_a_translucent_shape_never_cuts() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var front := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 4, layer, Color(1, 0, 0, 0.5))
	var p := ShapeSubtract.plan_z(doc, [back, front], 0.1)
	assert_false(bool(p["changed"]))
	# ...and it DOES cut once it turns opaque.
	doc.faces.set_fill(front, Color.RED)
	assert_true(bool(ShapeSubtract.plan_z(doc, [back, front], 0.1)["changed"]))


## A layer-level opacity below 1 makes every face on it see-through -- CanvasView reads the same
## value when it draws, so Z mode has to respect it too.
func test_z_a_face_on_a_translucent_layer_never_cuts() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var top := doc.layers.add("Top")
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, bottom, Color.BLUE)
	var front := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 4, top, Color.RED)
	doc.layers.set_opacity(top, 0.4)
	assert_false(bool(ShapeSubtract.plan_z(doc, [back, front], 0.1)["changed"]))
	doc.layers.set_opacity(top, 1.0)
	assert_true(bool(ShapeSubtract.plan_z(doc, [back, front], 0.1)["changed"]))


## Shapes that do not overlap render exactly as they are -- nothing to trim, and no Clipper run.
func test_z_non_overlapping_selection_changes_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.BLUE)
	var b := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 1, layer, Color.GREEN)
	var p := ShapeSubtract.plan_z(doc, [a, b], 0.1)
	assert_false(bool(p["changed"]))
	assert_true(String(p["refusal"]).is_empty())  # a legal selection, just nothing to do


## A front shape with a cutting hole lets the back shape show through it -- so the hole's area
## survives on the trimmed shape rather than being cut away with the rest.
func test_z_a_front_donut_leaves_what_shows_through_its_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 6, layer, Color.BLUE)
	var front := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	TopologyOps.add_hole(doc, front)  # transparent by construction -- a real cutting hole
	var p := ShapeSubtract.plan_z(doc, [back, front], 0.1)
	var entry := _entry_for(p, back)
	assert_false(entry.is_empty())
	# The ring under the donut's own middle survives, so the result is more than one region.
	assert_true((entry["outer_rings"] as Array).size() >= 2)


## Real bug regression (2026-09-19): a target with its OWN pre-existing cutting hole (`add_hole`
## seeds it as a proportional scaled-down copy of the parent -- the exact "target and hole share a
## shape" shape RegionBool's keyhole bridge can leave a coincident edge behind), cut by ONE front
## shape overlapping only part of the annulus, used to collapse to a near-zero sliver instead of
## keeping the majority of its own area -- see region_bool_test.gd's own regression tests for the
## root cause (SvgFlatten._ring_interior_probe).
func test_z_a_targets_own_hole_survives_a_partial_cut_without_collapsing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 6, layer, Color.BLUE)
	TopologyOps.add_hole(doc, target)  # HOLE_SEED_SCALE = 0.5 -- a proportional half-size hole
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(8, 0), 6, layer, Color.RED)
	var pre_cut_net := TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(target)))
	for hid in (TopologyOps.cutting_holes_by_parent(doc).get(target, []) as Array):
		pre_cut_net -= absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(int(hid)))))

	var p := ShapeSubtract.plan_z(doc, [target, cutter], 0.0)
	var entry := _entry_for(p, target)
	assert_false(entry.is_empty())
	var outers: Array = entry["outer_rings"]
	var holes: Array = entry["hole_rings"]
	var got := 0.0
	for i in outers.size():
		got += absf(TopologyOps.signed_area(outers[i]))
		for h in (holes[i] as Array):
			got -= absf(TopologyOps.signed_area(h))
	# A cutter overlapping one corner of a 12x12 square removes a modest slice -- the surviving area
	# must still be the clear majority of the annulus, nowhere near the ~0.05 a misclassified hole
	# collapses to.
	assert_gt(got, absf(pre_cut_net) * 0.5)


## Every front shape cuts shrunk by the underlap, so one thinner than twice it cuts nothing. These two
## slivers once trimmed the bar to a 0.04-wide waist the 0.1 snap then crossed (a real bug,
## 2026-09-19); now what is under a thin line stays, which is the safe way round.
func test_z_a_front_shape_thinner_than_twice_the_underlap_trims_nothing() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var bar := _rect(doc, layer, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 4), Vector2(0, 4)])
	var top := _rect(doc, layer, [Vector2(4.93, -1), Vector2(5.07, -1), Vector2(5.07, 1.98), Vector2(4.93, 1.98)])
	var bottom := _rect(doc, layer, [Vector2(4.93, 2.02), Vector2(5.07, 2.02), Vector2(5.07, 5), Vector2(4.93, 5)])
	# 0.14 cells wide: shrunk by 0.25 on each side, nothing is left to cut with -- whatever is under a
	# thin line stays, the safe way round (and the sub-grid neck this used to make can no longer form).
	var p := ShapeSubtract.plan_z(doc, [bar, top, bottom], ShapeSubtract.Z_DEFAULT_AREA)
	assert_false(bool(p["changed"]))


func test_z_plan_never_mutates_the_document() -> void:
	var doc := _cut_doc()
	var before := JSON.stringify(doc.to_json())
	ShapeSubtract.plan_z(doc, _all_faces(doc), 0.1)
	assert_eq(JSON.stringify(doc.to_json()), before)


## apply() is shared verbatim with the one-cutter plan: each trimmed shape keeps its OWN fill and
## layer (there is no single donor in Z mode), and the untouched front shape is left alone.
func test_z_apply_keeps_each_shapes_own_paint_and_drops_the_originals() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var b := TopologyOps.add_default_shape(doc, Vector2i(3, 0), 4, layer, Color.RED)
	var p := ShapeSubtract.plan_z(doc, [a, b], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	assert_eq((res["removed"] as Array), [a])
	assert_false(doc.faces.has(a))
	assert_true(doc.faces.has(b))  # the front shape is never touched
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(int(fid))
		assert_eq(f.fill, Color.BLUE)  # its own fill, not the front shape's
		assert_eq(f.layer, layer)


## Refusal strings -- the panel shows them verbatim, so they are pinned.
func test_z_refusal_needs_two_shapes_and_a_grid_asset() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	assert_eq(ShapeSubtract.refusal_z(doc, [a]), "Select 2+ shapes -- each one cuts the ones behind it")
	var svg := AssetDocument.new()
	svg.make_svg()
	assert_eq(ShapeSubtract.refusal_z(svg, []), "Subtract needs a grid asset")


## The render contract, measured: every trimmed shape's new regions still cover everything of it that
## showed (the shape minus the opaque shapes in front, UNshrunk) and add nothing outside it.
func _assert_visible_kept(doc: AssetDocument, p: Dictionary, picked: Array[int]) -> void:
	var c := ShapeSubtract.candidates_z(doc, picked)
	var ordered: Array[int] = c["ordered"]
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for entry in (p["faces"] as Array):
		var fid: int = entry["fid"]
		var front: Array[Dictionary] = []
		for i in range(ordered.size() - 1, -1, -1):
			if ordered[i] == fid:
				break
			if ShapeSubtract._z_cutter(doc, ordered[i], cutting):
				front.append(ShapeSubtract.cutter_region(doc, ordered[i], cutting))
		var orig := RegionBool.make(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid)))
		var news: Array[Dictionary] = []
		var outer_rings: Array = entry["outer_rings"]
		var hole_rings: Array = entry["hole_rings"]
		for i in outer_rings.size():
			var hs: Array[PackedVector2Array] = []
			for h: PackedVector2Array in (hole_rings[i] as Array):
				hs.append(h)
			news.append(RegionBool.make(outer_rings[i], hs))
		var lost := 0.0
		for r in RegionBool.difference(RegionBool.difference([orig], front), news):
			lost += RegionBool.net_area(r)
		var extra := 0.0
		for r in RegionBool.difference(news, [orig]):
			extra += RegionBool.net_area(r)
		assert_lt(lost, 0.02, "face %d lost visible area" % fid)
		assert_lt(extra, 0.05, "face %d grew past its own outline" % fid)


## A trimmed shape keeps a band the underlap wide (0.25 cells here) UNDER the shape in front -- it
## no longer merely abuts it, which is what cracked a hairline along every seam of the bake.
func test_z_keeps_a_band_under_the_front_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(0, 2)])
	var b := _rect(doc, layer, [Vector2(3, -1), Vector2(8, -1), Vector2(8, 3), Vector2(3, 3)])
	var p := ShapeSubtract.plan_z(doc, [a, b] as Array[int], ShapeSubtract.Z_DEFAULT_AREA)
	var entry := _entry_for(p, a)
	assert_false(entry.is_empty())
	var box := RegionBool.bbox((entry["outer_rings"] as Array)[0])
	assert_gt(box.end.x, 3.15)  # reaches under b ...
	assert_lt(box.end.x, 3.45)  # ... by the underlap, not all the way
	_assert_visible_kept(doc, p, [a, b] as Array[int])


## Untouched edges come back EXACTLY: same corners, same curve -- only the new cut is approximated
## (hidden under the front shape). Refitting the whole ring used to move every visible edge.
func test_z_keeps_the_trimmed_shapes_own_curved_outline_exactly() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var loop := doc.faces.get_face(a).loop
	var left := doc.edges.get_edge(doc.edges.find_between(int(loop[3]), int(loop[0])))
	left.curve = EdgeData.CurveKind.CUBIC
	left.cp1 = Vector2(-1.3, -0.7)
	left.cp2 = Vector2(-1.1, 0.9)
	var want := left.abs_controls(doc.vertices.get_pos(left.a), doc.vertices.get_pos(left.b))
	var front := _rect(doc, layer, [Vector2(2.5, -1), Vector2(6, -1), Vector2(6, 5), Vector2(2.5, 5)])
	var p := ShapeSubtract.plan_z(doc, [a, front] as Array[int], ShapeSubtract.Z_DEFAULT_AREA)
	assert_eq(int(p["exact"]), 1)
	_assert_visible_kept(doc, p, [a, front] as Array[int])
	var res := ShapeSubtract.apply(doc, p)
	assert_eq((res["faces"] as Array).size(), 1)
	var nf := doc.faces.get_face(int((res["faces"] as Array)[0]))
	var found := false
	for i in nf.loop.size():
		var va := int(nf.loop[i])
		var vb := int(nf.loop[(i + 1) % nf.loop.size()])
		var ends: Array[Vector2] = [doc.vertices.get_pos(va), doc.vertices.get_pos(vb)]
		if not (ends.has(Vector2(0, 0)) and ends.has(Vector2(0, 4))):
			continue
		var e := doc.edges.get_edge(doc.edges.find_between(va, vb))
		assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
		var got := e.abs_controls(doc.vertices.get_pos(e.a), doc.vertices.get_pos(e.b))
		var same := got[0].is_equal_approx(want[0]) and got[1].is_equal_approx(want[1])
		var swapped := got[0].is_equal_approx(want[1]) and got[1].is_equal_approx(want[0])
		assert_true(same or swapped)
		found = true
	assert_true(found)


## Replacing a shape takes its Border along (delete_shape), which is exactly how human lost the black
## outline around its ears -- so a bordered shape cuts, but is never trimmed.
func test_z_leaves_a_bordered_shape_untrimmed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(0, 2)])
	assert_ne(TopologyOps.add_border(doc, a), -1)
	var b := _rect(doc, layer, [Vector2(3, -1), Vector2(8, -1), Vector2(8, 3), Vector2(3, 3)])
	var p := ShapeSubtract.plan_z(doc, [a, b] as Array[int], ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(_entry_for(p, a).is_empty())
	assert_eq(int(p["kept_border"]), 1)


## A Stroke along a trimmed shape would also stroke the new cut edge, a seam the art never had.
func test_z_leaves_a_stroked_shape_untrimmed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(0, 2)])
	doc.faces.set_stroke(a, 0.5, Color.BLACK, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)
	var b := _rect(doc, layer, [Vector2(3, -1), Vector2(8, -1), Vector2(8, 3), Vector2(3, 3)])
	var p := ShapeSubtract.plan_z(doc, [a, b] as Array[int], ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(_entry_for(p, a).is_empty())
	assert_eq(int(p["kept_stroke"]), 1)


## Every region Z keeps is visible by construction, so its default drops only specks.
func test_z_default_area_is_the_slider_floor() -> void:
	assert_eq(ShapeSubtract.Z_DEFAULT_AREA, ShapeSubtract.MIN_AREA)
	assert_lt(ShapeSubtract.Z_DEFAULT_AREA, ShapeSubtract.DEFAULT_AREA)


## Shrinking a cutter grows its holes -- and grown holes that overlap must be UNIONED before they are
## cut away. Cut one by one (RegionBool.grow) the overlap reads as filled under the nonzero rule, and
## the "shrunk" cutter gained area that trimmed visible art.
func test_underlapped_unions_the_grown_holes() -> void:
	var outer := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	var h1 := PackedVector2Array([Vector2(2, 2), Vector2(5, 2), Vector2(5, 5), Vector2(2, 5)])
	var h2 := PackedVector2Array([Vector2(4, 4), Vector2(7, 4), Vector2(7, 7), Vector2(4, 7)])
	var holes: Array[PackedVector2Array] = [h1, h2]
	var shrunk := ShapeSubtract.underlapped(RegionBool.make(outer, holes), 0.5)
	var area := 0.0
	for r in shrunk:
		area += RegionBool.net_area(r)
	# 9x9 minus the union of two 4x4 squares overlapping by 2x2.
	assert_lt(absf(area - (81.0 - 28.0)), 0.01)


## A whole mixed stack -- curved and straight, nested and overlapping -- trimmed with nothing visible
## lost: the contract end to end.
func test_z_keeps_everything_visible_on_a_mixed_stack() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(6, 6), 12, layer, Color.BLUE)
	var mid := TopologyOps.add_default_shape(doc, Vector2i(9, 6), 8, layer, Color.GREEN)
	var front := _rect(doc, layer, [Vector2(4.3, 4.3), Vector2(8.7, 4.3), Vector2(8.7, 7.9), Vector2(4.3, 7.9)])
	var loop := doc.faces.get_face(mid).loop
	var e := doc.edges.get_edge(doc.edges.find_between(int(loop[0]), int(loop[1])))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.4, -1.8)
	var picked: Array[int] = [back, mid, front]
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(bool(p["changed"]))
	assert_eq(int(p["kept_complex"]), 0)
	_assert_visible_kept(doc, p, picked)


func _entry_for(p: Dictionary, fid: int) -> Dictionary:
	for entry in (p["faces"] as Array):
		if int(entry["fid"]) == fid:
			return entry
	return {}
