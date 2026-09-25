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


## A thin (sub-0.1) strip strictly INSIDE the target leaves a hole exactly its size -- the cut is
## flush and exact, never snapped, so nothing of the target is left under even a hairline cutter.
func test_a_thin_cutter_leaves_a_hole_exactly_its_size() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8
	var cutter := _rect(doc, layer, [Vector2(0.0, -1.0), Vector2(0.03, -1.0), Vector2(0.03, 1.0), Vector2(0.0, 1.0)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 1)
	var hole_area := absf(TopologyOps.signed_area(entry["hole_rings"][0][0]))
	assert_lt(absf(hole_area - 0.06), 1e-4)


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


## The cutter keeps its shape: every original vertex stays put, and the only change is a vertex at
## each junction where the target's new seam ends on it -- ON its own edge, so its outline is the
## same polygon it was.
func test_the_cutter_keeps_its_shape_and_gains_only_junctions() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter_fid := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var cutter_loop_before := doc.faces.get_face(cutter_fid).loop.duplicate()
	var verts_before: Dictionary[int, Vector2] = {}
	for v in cutter_loop_before:
		verts_before[int(v)] = doc.vertices.get_pos(int(v))
	var area_before := TopologyOps.signed_area(_face_poly(doc, cutter_fid))
	var p := ShapeSubtract.plan(doc, [target, cutter_fid], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	assert_eq(int(res["split"]), 2)  # the two points where its sides cross the target's top edge
	var loop := doc.faces.get_face(cutter_fid).loop
	assert_eq(loop.size(), cutter_loop_before.size() + 2)
	for vid in verts_before:
		assert_eq(doc.vertices.get_pos(vid), verts_before[vid])
		assert_true(loop.has(vid))
	assert_lt(absf(TopologyOps.signed_area(_face_poly(doc, cutter_fid)) - area_before), 1e-5)
	for v in loop:
		if not verts_before.has(int(v)):
			var pos := doc.vertices.get_pos(int(v))
			assert_lt(absf(pos.y - (-2.0)), 1e-5)  # on the target's top edge, where the seam ends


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


## A sub-0.1 trim off the target's right edge is taken exactly -- the new edge IS the cutter's left
## side at x = 1.97, not snapped back onto the target's old edge.
func test_a_sub_grid_trim_is_exact() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)  # 4x4 = 16
	var cutter := _rect(doc, layer, [Vector2(1.97, -2.0), Vector2(2.03, -2.0), Vector2(2.03, 2.0), Vector2(1.97, 2.0)])
	var p := ShapeSubtract.plan(doc, [target, cutter], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	var area := absf(TopologyOps.signed_area(entry["outer_rings"][0]))
	assert_lt(absf(area - 3.97 * 4.0), 1e-4)


## Plain Subtract meets its cutter along the cutter's own curve and keeps every edge the cut never
## touched exactly -- the same exact path as Z, not a refit of the whole ring.
func test_plain_subtract_is_flush_and_keeps_untouched_edges_exact() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := _rect(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var loop := doc.faces.get_face(target).loop
	var left := doc.edges.get_edge(doc.edges.find_between(int(loop[3]), int(loop[0])))
	left.curve = EdgeData.CurveKind.CUBIC
	left.cp1 = Vector2(-1.3, -0.7)
	left.cp2 = Vector2(-1.1, 0.9)
	var want := left.abs_controls(doc.vertices.get_pos(left.a), doc.vertices.get_pos(left.b))
	var cutter := TopologyOps.add_polygon_shape(doc,
		ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, doc.tile_period, Vector2i(4, 2), 2),
		layer, Color.RED, ShapeTypes.circle_edge_curves(2))
	var before_union := _union_area(doc, [target, cutter] as Array[int])
	var p := ShapeSubtract.plan(doc, [target, cutter] as Array[int], ShapeSubtract.MIN_AREA)
	assert_eq(int(p["exact"]), 1)
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_true(_has_edge_with_controls(doc, news[0], Vector2(0, 0), Vector2(0, 4), want))
	_assert_no_overlap(doc, news, [cutter] as Array[int])
	var after: Array[int] = news.duplicate()
	after.append(cutter)
	assert_lt(absf(_union_area(doc, after) - before_union), 1e-3)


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
	# Both b and c are gone from a -- only the 2x2 middle between them is left, flush against both.
	var rings: Array[PackedVector2Array] = entry["outer_rings"]
	assert_eq(rings.size(), 1)
	assert_lt(absf(absf(TopologyOps.signed_area(rings[0])) - 4.0), 1e-5)
	var box := RegionBool.bbox(rings[0])
	assert_true(box.is_equal_approx(Rect2(2, 0, 2, 2)))
	assert_true(((entry["hole_rings"] as Array)[0] as Array).is_empty())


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


## A thin front shape cuts like any other: these two 0.14-wide slivers leave the bar a 0.04-wide
## waist between them, taken exactly (a real case, 2026-09-19 -- the old 0.1 snap crossed that waist,
## and the underlap that replaced it then trimmed nothing under a thin line at all).
func test_z_a_thin_front_shape_cuts_too() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var bar := _rect(doc, layer, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 4), Vector2(0, 4)])
	var top := _rect(doc, layer, [Vector2(4.93, -1), Vector2(5.07, -1), Vector2(5.07, 1.98), Vector2(4.93, 1.98)])
	var bottom := _rect(doc, layer, [Vector2(4.93, 2.02), Vector2(5.07, 2.02), Vector2(5.07, 5), Vector2(4.93, 5)])
	var picked: Array[int] = [bar, top, bottom]
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(bool(p["changed"]))
	var entry := _entry_for(p, bar)
	var area := 0.0
	for r: PackedVector2Array in (entry["outer_rings"] as Array):
		area += absf(TopologyOps.signed_area(r))
	assert_lt(absf(area - (40.0 - 2.0 * 0.14 * 1.98)), 1e-4)
	var before_union := _union_area(doc, picked)
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	_assert_no_overlap(doc, news, [top, bottom] as Array[int])
	var after: Array[int] = news.duplicate()
	after.append_array([top, bottom])
	assert_lt(absf(_union_area(doc, after) - before_union), 1e-3)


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
		# Sampled as densely as the plan's own rings: a curved side at FaceBoundarySampler's 12 steps
		# would measure its own chord sag, not the trim.
		var front: Array[Dictionary] = []
		for i in range(ordered.size() - 1, -1, -1):
			if ordered[i] == fid:
				break
			if ShapeSubtract._z_cutter(doc, ordered[i], cutting):
				var fh: Array[PackedVector2Array] = []
				for hid in (cutting.get(ordered[i], []) as Array):
					fh.append(_dense_poly(doc, int(hid)))
				front.append(RegionBool.make(_dense_poly(doc, ordered[i]), fh))
		var orig := RegionBool.make(_dense_poly(doc, fid))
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
		var hidden := 0.0
		for r in RegionBool.difference(news, RegionBool.difference(news, front)):
			hidden += RegionBool.net_area(r)
		assert_lt(lost, 1e-3, "face %d lost visible area" % fid)
		assert_lt(extra, 1e-3, "face %d grew past its own outline" % fid)
		assert_lt(hidden, 1e-3, "face %d kept area under a shape in front" % fid)


## `fid`'s outline sampled as densely as RingRefit.sample_ring samples a plan's rings.
func _dense_poly(doc: AssetDocument, fid: int) -> PackedVector2Array:
	var sides := _sides(doc, fid)
	var n := sides.size()
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var s := sides[i]
		var prev := sides[(i - 1 + n) % n]
		sp.add_anchor(s[0], prev[2] - s[0], s[1] - s[0])
	return RingRefit.sample_ring(sp)


## A trimmed shape ends EXACTLY where the shape in front begins -- no band left under it, no gap.
func test_z_trims_flush_to_the_front_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(0, 2)])
	var b := _rect(doc, layer, [Vector2(3, -1), Vector2(8, -1), Vector2(8, 3), Vector2(3, 3)])
	var p := ShapeSubtract.plan_z(doc, [a, b] as Array[int], ShapeSubtract.Z_DEFAULT_AREA)
	var entry := _entry_for(p, a)
	assert_false(entry.is_empty())
	var box := RegionBool.bbox((entry["outer_rings"] as Array)[0])
	assert_lt(absf(box.end.x - 3.0), 1e-5)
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


## A whole mixed stack -- curved and straight, nested and overlapping -- trimmed with nothing visible
## lost: the contract end to end.
func test_z_keeps_everything_visible_on_a_mixed_stack() -> void:
	var doc := _mixed_stack()
	var picked := _all_faces(doc)
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(bool(p["changed"]))
	assert_eq(int(p["kept_complex"]), 0)
	_assert_visible_kept(doc, p, picked)


## ...and after Apply no two shapes share area while together they still cover exactly what they did.
func test_z_apply_leaves_no_shared_area_and_the_same_union() -> void:
	var doc := _mixed_stack()
	var picked := _all_faces(doc)
	var before := _union_area(doc, picked)
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	ShapeSubtract.apply(doc, p)
	var now := _all_faces(doc)
	_assert_no_overlap(doc, now, now)
	assert_lt(absf(_union_area(doc, now) - before), 1e-3)


## Both sides of a seam are the SAME curve: every trimmed shape's edge running along the front shape
## has a twin among the front's own (split) edges with the same ends and the same absolute controls --
## which is what makes the canvas and the bake sample both sides identically.
func test_z_seam_edges_are_the_front_shapes_own_split_edges() -> void:
	var doc := _mixed_stack()
	var picked := _all_faces(doc)
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	ShapeSubtract.apply(doc, p)
	var twins := 0
	for fid in doc.faces.ids():
		for other in doc.faces.ids():
			if other == fid:
				continue
			twins += _twin_edges(doc, fid, other)
			_assert_twins_match(doc, fid, other)
	assert_gt(twins, 0)


func _mixed_stack() -> AssetDocument:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(6, 6), 12, layer, Color.BLUE)
	var mid := TopologyOps.add_default_shape(doc, Vector2i(9, 6), 8, layer, Color.GREEN)
	_rect(doc, layer, [Vector2(4.3, 4.3), Vector2(8.7, 4.3), Vector2(8.7, 7.9), Vector2(4.3, 7.9)])
	var loop := doc.faces.get_face(mid).loop
	var e := doc.edges.get_edge(doc.edges.find_between(int(loop[0]), int(loop[1])))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.4, -1.8)
	return doc


func _face_poly(doc: AssetDocument, fid: int) -> PackedVector2Array:
	return FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))


## A face as a region: its outline minus its own cutting holes.
func _face_region(doc: AssetDocument, fid: int) -> Dictionary:
	var holes: Array[PackedVector2Array] = []
	for hid in (TopologyOps.cutting_holes_by_parent(doc).get(fid, []) as Array):
		holes.append(_face_poly(doc, int(hid)))
	return RegionBool.make(_face_poly(doc, fid), holes)


## Area covered by `fids` together (cutting holes are voids, not shapes).
func _union_area(doc: AssetDocument, fids: Array[int]) -> float:
	var regions: Array[Dictionary] = []
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for fid in fids:
		if ShapeSubtract._is_cutting_hole(doc, fid, cutting):
			continue
		regions.append(_face_region(doc, fid))
	var area := 0.0
	for r in RegionBool.union(regions):
		area += RegionBool.net_area(r)
	return area


## No shape of `a` shares area with a different shape of `b` (cutting holes skipped).
func _assert_no_overlap(doc: AssetDocument, a: Array[int], b: Array[int]) -> void:
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	for x in a:
		if ShapeSubtract._is_cutting_hole(doc, x, cutting):
			continue
		for y in b:
			if x == y or ShapeSubtract._is_cutting_hole(doc, y, cutting):
				continue
			var inter := RegionBool.difference([_face_region(doc, x)],
				RegionBool.difference([_face_region(doc, x)], [_face_region(doc, y)]))
			var area := 0.0
			for r in inter:
				area += RegionBool.net_area(r)
			assert_lt(area, 1e-4, "faces %d and %d share area" % [x, y])


## How many of `fid`'s sides have a twin among `other`'s: same two end positions (either way round).
func _twin_edges(doc: AssetDocument, fid: int, other: int) -> int:
	var n := 0
	for s in _sides(doc, fid):
		for t in _sides(doc, other):
			if _same_ends(s, t):
				n += 1
	return n


## Every twin pair of sides between `fid` and `other` carries the same absolute curve.
func _assert_twins_match(doc: AssetDocument, fid: int, other: int) -> void:
	for s in _sides(doc, fid):
		for t in _sides(doc, other):
			if not _same_ends(s, t):
				continue
			var tt := t if s[0].distance_to(t[0]) <= 1e-5 else PackedVector2Array([t[3], t[2], t[1], t[0]])
			for i in 4:
				assert_lt(s[i].distance_to(tt[i]), 1e-4, "faces %d/%d disagree along a seam" % [fid, other])


## True when face `fid` has a side between `a` and `b` whose absolute controls are `want` (either way).
func _has_edge_with_controls(doc: AssetDocument, fid: int, a: Vector2, b: Vector2,
		want: PackedVector2Array) -> bool:
	for s in _sides(doc, fid):
		if s[0].is_equal_approx(a) and s[3].is_equal_approx(b):
			return s[1].is_equal_approx(want[0]) and s[2].is_equal_approx(want[1]) \
				or s[1].is_equal_approx(want[1]) and s[2].is_equal_approx(want[0])
		if s[0].is_equal_approx(b) and s[3].is_equal_approx(a):
			return s[2].is_equal_approx(want[0]) and s[1].is_equal_approx(want[1]) \
				or s[2].is_equal_approx(want[1]) and s[1].is_equal_approx(want[0])
	return false


func _same_ends(s: PackedVector2Array, t: PackedVector2Array) -> bool:
	return (s[0].distance_to(t[0]) <= 1e-5 and s[3].distance_to(t[3]) <= 1e-5) \
		or (s[0].distance_to(t[3]) <= 1e-5 and s[3].distance_to(t[0]) <= 1e-5)


## `fid`'s sides as absolute cubics [p0, c0, c1, p1] in walk direction (BoundaryStitch.source's own).
func _sides(doc: AssetDocument, fid: int) -> Array[PackedVector2Array]:
	var src := BoundaryStitch.source(doc, doc.faces.get_face(fid).loop, fid)
	var anchors: PackedVector2Array = src["anchors"]
	var out: Array[PackedVector2Array] = []
	for i in anchors.size():
		var p0 := anchors[i]
		var p1 := anchors[(i + 1) % anchors.size()]
		if (src["straight"] as PackedByteArray)[i] == 1:
			out.append(PackedVector2Array([p0, p0, p1, p1]))
		else:
			out.append(PackedVector2Array([p0, (src["c0"] as PackedVector2Array)[i], (src["c1"] as PackedVector2Array)[i], p1]))
	return out


func _entry_for(p: Dictionary, fid: int) -> Dictionary:
	for entry in (p["faces"] as Array):
		if int(entry["fid"]) == fid:
			return entry
	return {}
