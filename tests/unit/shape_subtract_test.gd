extends "res://tests/framework/test_case.gd"
const Fx := preload("res://tests/framework/holes_fixture.gd")
## ShapeSubtract: the picked-cutter/target split, refusal, plan()'s purity/threshold/
## classification/refit rules, and apply()'s mint/delete discipline. See .claude/docs/SUBTRACT.md.
##
## The CUTTER is the shape the user picked (TARGET_PICK.md), passed explicitly: it need not be selected and
## need not be in front. Fixtures that mean "the cutter sits on top, as the old front-most rule had it"
## still build it last, which keeps the visual result the same as before.


# --- the cutter/target split ------------------------------------------------------

## The picked shape cuts, whatever the paint order: back is picked first, then front, over the same two
## shapes -- each time the other is the target.
func test_the_picked_shape_is_the_cutter_whatever_the_paint_order() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var front := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, front, [back, front])
	assert_eq(int(c["cutter"]), front)
	assert_eq(c["targets"], [back])
	var c2 := ShapeSubtract.candidates(doc, back, [back, front])
	assert_eq(int(c2["cutter"]), back, "the BACK shape is the cutter when it is picked")
	assert_eq(c2["targets"], [front])
	# Reordering the paint changes nothing: the pick decides.
	doc.faces.place_behind(front, back)
	assert_eq(int(ShapeSubtract.candidates(doc, front, [back, front])["cutter"]), front)


## A cutter behind a target cuts it all the same -- the hole shows the cutter through it, which is what
## picking a cutter that is not in front asks for.
func test_a_cutter_behind_a_target_still_cuts_it() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)  # in FRONT of the cutter
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_true(p["changed"])
	assert_eq(int(p["cutter"]), cutter)
	assert_eq(p["targets"], [target])
	var res := ShapeSubtract.apply(doc, p)
	assert_true(doc.faces.has(cutter), "the cutter is left standing")
	assert_null(doc.faces.get_face(target))
	assert_false((res["faces"] as Array).is_empty())


## The selection is the shapes to cut: the cutter takes part without being selected.
func test_the_picked_cutter_need_not_be_selected() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, cutter, [target])
	assert_eq(int(c["cutter"]), cutter)
	assert_eq(c["cutters"], [cutter])
	assert_eq(c["targets"], [target])
	assert_true(ShapeSubtract.plan(doc, cutter, [target], 0.1)["changed"])


func test_one_cutter_cuts_every_selected_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var t1 := TopologyOps.add_default_shape(doc, Vector2i(-2, 0), 2, layer, Color.BLUE)
	var t2 := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 2, layer, Color.GREEN)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, cutter, [t1, t2], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_eq(int(p["cutter"]), cutter)
	assert_eq((p["faces"] as Array).size(), 2)


## Targets come back in true paint order, not the order they were listed.
func test_targets_are_in_paint_order() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var t1 := TopologyOps.add_default_shape(doc, Vector2i(-6, 0), 1, layer, Color.BLUE)
	var t2 := TopologyOps.add_default_shape(doc, Vector2i(6, 0), 1, layer, Color.GREEN)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)
	assert_eq(ShapeSubtract.candidates(doc, cutter, [t2, t1])["targets"], [t1, t2])


func test_a_shape_instance_is_never_a_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var host := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var master := TopologyOps.add_default_shape(doc, Vector2i(30, 0), 2, layer, Color.GREEN)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 1, layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, cutter, [instance_id, host, cutter])
	assert_eq(int(c["cutter"]), cutter)
	assert_eq(c["targets"], [host])


## ...but an instance may be the cutter: it is read-only, so nothing can desync.
func test_a_shape_instance_may_be_the_cutter() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var master := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	ShapeComponentOps.set_shape_component_master(doc, master, true)
	var instance_id := ShapeComponentOps.add_shape_instance(doc, master)
	var other := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 2, layer, Color.GREEN)
	var c := ShapeSubtract.candidates(doc, instance_id, [other])
	assert_eq(int(c["cutter"]), instance_id)
	assert_eq(c["targets"], [other])


func test_a_locked_layer_shape_is_never_a_target() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var c_layer := doc.layers.add("C")
	var locked_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, a, Color.BLUE)
	doc.layers.set_locked(a, true)
	var free_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.GREEN)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, c_layer, Color.RED)
	var c := ShapeSubtract.candidates(doc, cutter, [locked_fid, free_fid, cutter])
	assert_eq(int(c["cutter"]), cutter)
	assert_eq(c["targets"], [free_fid])


func test_no_cutter_is_an_empty_split() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var c := ShapeSubtract.candidates(doc, -1, [a])
	assert_eq(int(c["cutter"]), -1)
	assert_empty(c["targets"])
	assert_eq(int(ShapeSubtract.candidates(doc, 999, [a])["cutter"]), -1, "a cutter that is gone")


# --- refusal -----------------------------------------------------------------

func test_refusal_needs_a_grid_asset() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_eq(ShapeSubtract.refusal(doc, -1, []), "Subtract needs a grid asset")


## The two missing steps are guidance, not errors: no cutter picked yet, and nothing selected to cut.
func test_refusal_asks_for_the_missing_steps() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 2, layer, Color.RED)
	assert_eq(ShapeSubtract.refusal(doc, -1, [fid]), ShapeSubtract.GUIDE_PICK)
	assert_eq(ShapeSubtract.refusal(doc, cutter, []), ShapeSubtract.GUIDE_SELECT)
	assert_eq(ShapeSubtract.refusal(doc, cutter, [cutter]), ShapeSubtract.GUIDE_SELECT, "only the cutter itself")
	var p := ShapeSubtract.plan(doc, -1, [fid], 0.1)
	assert_true(p["guide"])
	assert_false(p["changed"])
	assert_true(ShapeSubtract.plan(doc, cutter, [] as Array[int], 0.1)["guide"])


func test_refusal_when_nothing_is_left_to_cut() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var locked_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, a, Color.BLUE)
	doc.layers.set_locked(a, true)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, b, Color.RED)
	assert_eq(ShapeSubtract.refusal(doc, cutter, [locked_fid]),
		"Nothing left to cut -- the other shapes are locked or can't be replaced")
	assert_false(ShapeSubtract.plan(doc, cutter, [locked_fid], 0.1)["guide"], "a real reason, not a missing step")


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
	ShapeSubtract.plan(doc, _front(doc), _all_faces(doc), 0.1)
	assert_eq(doc.to_json(), before)


func test_untouched_face_is_absent_from_the_plan() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 2, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_false(p["changed"])
	assert_true((p["faces"] as Array).is_empty())


func test_bbox_overlap_without_geometry_overlap_is_still_a_no_op() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(10, 10), 1, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)
	assert_false(ShapeSubtract.plan(doc, cutter, [target], 0.1)["changed"])


# --- overlap shapes ------------------------------------------------------------

func test_overlapping_cut_shrinks_the_target() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	# Target: 4x4 square (area 16) centered at (0,0) -> corners (-2,-2)..(2,2).
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	# Cutter: 4x4 rect covering the target's top half -- corners (-2,-4)..(2,0), overlap area 8.
	var cutter := _rect(doc, layer, [Vector2(-2, -4), Vector2(2, -4), Vector2(2, 0), Vector2(-2, 0)])
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["changed"])
	assert_eq((p["faces"][0]["outers"] as Array).size(), 2)


func test_loops_are_stored_cw_positive() -> void:
	var doc := _cut_doc()
	var p := ShapeSubtract.plan(doc, _front(doc), _all_faces(doc), 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target], 1.0)
	assert_true(int(p["discarded"]) >= 1 or int(p["vanished"]) >= 1)


## A cutter fully inside the target cuts a real HOLE (HOLES.md): ONE face whose hole ring is the cutter's own
## outline, rebuilt exactly -- no cut lines, no pieces, no compound.
func test_enclosed_cutter_cuts_a_real_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, layer, Color.BLUE)  # 6x6
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)  # 2x2 inside
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_eq(int(p["exact"]), 1)
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 1)
	assert_eq(int(p["holes"]), 1)

	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(news.size(), 1)
	var nf := doc.faces.get_face(news[0])
	assert_eq(nf.holes.size(), 1)
	assert_eq(nf.part_of, -1)
	assert_eq(nf.fill, Color.BLUE)
	assert_null(doc.faces.get_face(target_fid))
	var hole := FaceBoundarySampler.hole_polygons(doc, nf)[0]
	assert_lt(absf(absf(TopologyOps.signed_area(hole)) - 4.0), 1e-6, "the hole is the cutter's own 2x2")
	assert_lt(absf(_union_area(doc, news) - 32.0), 1e-3)  # 36 minus the 2x2 cut
	_assert_no_overlap(doc, news, [cutter] as Array[int])
	assert_eq(TopologyOps.layer_shapes(doc, layer).size(), 2)  # the holed shape and the cutter
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## Both sides of the cut are the same curve: the hole's sides and the cutter's own sides share their positions
## exactly, so the bake cannot crack along the rim.
func test_a_hole_cut_by_a_cutter_matches_the_cutters_sides() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 3, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)
	var res := ShapeSubtract.apply(doc, ShapeSubtract.plan(doc, cutter, [target], 0.1))
	var nf: int = (res["faces"] as Array)[0]
	assert_eq(_twin_edges(doc, nf, cutter), 4)
	_assert_twins_match(doc, nf, cutter)


## A cutter overlapping the target's own HOLE opens it to the outside: one ring, no hole left.
func test_a_cut_across_a_targets_hole_opens_it() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target: int = Fx.donut(doc, layer, Vector2i(0, 0), 8, 3, Color.BLUE)["face"]  # 8x8, 2x2 hole at (3,3)
	var cutter := _rect(doc, layer, [Vector2(-1, 3.5), Vector2(4, 3.5), Vector2(4, 4.5), Vector2(-1, 4.5)])
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["refusal"].is_empty())
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 0, "the channel joined the hole to the outside")
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(news.size(), 1)
	assert_false(doc.faces.get_face(news[0]).has_holes())
	assert_lt(absf(_union_area(doc, news) - (64.0 - 4.0 - 3.0)), 1e-3)  # minus the hole and the 3x1 channel in the ring
	_assert_no_overlap(doc, news, [cutter] as Array[int])


## A cutter inside the SOLID part of a holed target leaves the target's own hole untouched and cuts a second.
func test_a_cutter_in_a_holed_targets_ring_adds_a_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target: int = Fx.donut(doc, layer, Vector2i(0, 0), 8, 3, Color.BLUE)["face"]
	var cutter := _rect(doc, layer, [Vector2(0.5, 0.5), Vector2(2.0, 0.5), Vector2(2.0, 2.0), Vector2(0.5, 2.0)])
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["holes"][0] as Array).size(), 2)
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(doc.faces.get_face(news[0]).holes.size(), 2)
	assert_lt(absf(_union_area(doc, news) - (64.0 - 4.0 - 2.25)), 1e-3)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A HOLED cutter cuts only its solid part: the target keeps what shows through the cutter's hole as an island.
func test_a_holed_cutter_leaves_an_island_in_its_hole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := _rect(doc, layer, [Vector2(-3, -3), Vector2(9, -3), Vector2(9, 9), Vector2(-3, 9)])  # 12x12
	var cutter: int = Fx.donut(doc, layer, Vector2i(0, 0), 6, 2, Color.RED)["face"]  # 6x6, 2x2 hole at (2,2)
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["refusal"].is_empty())
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 2, "the plate and the island under the cutter's hole")
	assert_eq(int(p["holes"]), 1, "the plate's hole is the cutter's outer outline")
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(news.size(), 2)
	assert_lt(absf(_union_area(doc, news) - (144.0 - 36.0 + 4.0)), 1e-3)
	_assert_no_overlap(doc, news, [cutter] as Array[int])


## A COMPOUND member keeps its compound: the part cut by an enclosed cutter is minted holed, still a part.
func test_a_compound_members_holed_piece_stays_in_its_compound() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c2 := _touching_compound(doc, layer)
	var cutter := _rect(doc, layer, [Vector2(5, 1), Vector2(7, 1), Vector2(7, 3), Vector2(5, 3)])  # inside the part
	var p := ShapeSubtract.plan(doc, cutter, [c2[1]], 0.1)
	assert_eq(int(p["holes"]), 1)
	var res := ShapeSubtract.apply(doc, p)
	var nf := doc.faces.get_face(int((res["faces"] as Array)[0]))
	assert_eq(nf.holes.size(), 1)
	assert_ne(nf.part_of, -1, "the piece stays a part of the compound")
	assert_eq(TopologyOps.layer_shapes(doc, layer).size(), 2)  # the compound and the cutter


## A compound takes part as ONE shape (.claude/docs/COMPOUND_SHAPES.md). As a target each outline is
## cut on its own, and the pieces stay in the compound -- here the untouched part is the larger
## survivor, so it takes over as primary, keeping the row's name, and absorbs the trimmed piece.
## Two pieces of one compound meeting along x = 4 by POSITION (each with its own vertices, as a split
## holed region is minted): [primary, part], the primary named "Belt".
func _touching_compound(doc: AssetDocument, layer: int) -> Array[int]:
	var primary := _rect(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var part := _rect(doc, layer, [Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4)])
	doc.faces.get_face(part).part_of = primary
	doc.faces.get_face(primary).name = "Belt"
	return [primary, part]


func test_a_compound_is_trimmed_and_stays_one_shape() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c2 := _touching_compound(doc, layer)
	var primary := c2[0]
	var part := c2[1]
	# Notches the primary's left side only -- the two pieces still touch along x = 4.
	var cutter := _rect(doc, layer, [Vector2(-1, 1), Vector2(1, 1), Vector2(1, 3), Vector2(-1, 3)])
	var c := ShapeSubtract.candidates(doc, cutter, [primary, part, cutter])
	assert_eq(c["targets"], [primary, part])
	var p := ShapeSubtract.plan(doc, cutter, [primary, part], 0.1)
	assert_true(p["refusal"].is_empty())
	assert_eq((p["faces"] as Array).size(), 1, "only the outline the cutter touches is replaced")
	var res := ShapeSubtract.apply(doc, p)
	assert_null(doc.faces.get_face(primary))
	var survivor := doc.faces.get_face(part)
	assert_eq(survivor.part_of, -1)
	assert_eq(survivor.name, "Belt")
	# The trimmed piece still meets the part along the x = 4 seam alone -- their union is hole-free, so
	# it merges into the part (CompoundMerge), which as the larger survivor had taken over as primary.
	assert_eq(int(res["merged"]), 1)
	assert_empty(res["faces"] as Array)
	assert_eq(TopologyOps.layer_shapes(doc, layer).size(), 2)  # the shape and the cutter
	assert_lt(absf(_union_area(doc, [part] as Array[int]) - 30.0), 1e-3)  # 32 minus the 2x1 notch
	_assert_no_overlap(doc, [part] as Array[int], [cutter] as Array[int])


## A shape is one connected piece: a cut straight through the seam of a compound leaves its pieces in two
## islands, and each becomes its own shape -- "Belt" and "Belt_2".
func test_a_cut_that_leaves_a_compound_in_islands_splits_it_into_shapes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c2 := _touching_compound(doc, layer)
	var cutter := _rect(doc, layer, [Vector2(3, -1), Vector2(5, -1), Vector2(5, 5), Vector2(3, 5)])
	var p := ShapeSubtract.plan(doc, cutter, [c2[0], c2[1]], 0.1)
	assert_true(p["refusal"].is_empty())
	ShapeSubtract.apply(doc, p)
	var names: Array[String] = []
	for s in TopologyOps.layer_shapes(doc, layer):
		var seed := int(s["seed_id"])
		if seed == cutter:
			continue
		assert_eq((s["member_ids"] as Array).size(), 1, "no island is a part of another")
		names.append(doc.faces.get_face(seed).name)
	names.sort()
	assert_eq(names, ["Belt", "Belt_2"] as Array[String])


## A 10x10 frame around a 4x4 hole, split at x = 5 into two pieces of one compound meeting along two
## seams (an old compound, as a holed region used to be split): [left, right], left the primary.
func _frame_compound(doc: AssetDocument, layer: int) -> Array[int]:
	var left := _rect(doc, layer, [Vector2(0, 0), Vector2(5, 0), Vector2(5, 3), Vector2(3, 3),
		Vector2(3, 7), Vector2(5, 7), Vector2(5, 10), Vector2(0, 10)])
	var right := _rect(doc, layer, [Vector2(5, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10),
		Vector2(5, 7), Vector2(7, 7), Vector2(7, 3), Vector2(5, 3)])
	doc.faces.get_face(left).fill = Color.BLUE
	doc.faces.get_face(right).fill = Color.BLUE
	doc.faces.get_face(right).part_of = left
	return [left, right]


## Subtract Z trims each piece of a compound on its own. A cut through the frame's top band opens the
## hole to the outside, so the one seam left (x = 5, y 7..10) protects nothing: the two trimmed pieces
## are merged back into ONE face (CompoundMerge) -- same area, flush against the cutter.
func test_a_trim_that_opens_the_hole_merges_the_seam_away() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var frame := _frame_compound(doc, layer)
	var cutter := _rect(doc, layer, [Vector2(4, -1), Vector2(6, -1), Vector2(6, 7), Vector2(4, 7)])
	var p := ShapeSubtract.plan_z(doc, [frame[0], frame[1], cutter], ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(p["refusal"].is_empty())
	var res := ShapeSubtract.apply(doc, p)
	assert_eq(int(res["merged"]), 1)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(news.size(), 1, "only the surviving face is reported")
	assert_eq(doc.faces.get_face(news[0]).part_of, -1)
	assert_true(TopologyOps.find_parts(doc, news[0]).is_empty())
	assert_lt(absf(_union_area(doc, news) - 78.0), 1e-3)  # 84 minus the 2x3 channel
	_assert_no_overlap(doc, news, [cutter] as Array[int])
	assert_eq(TopologyOps.layer_shapes(doc, layer).size(), 2)  # the frame and the cutter
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A trim that leaves the hole closed keeps both seams, and so both pieces.
func test_a_trim_that_keeps_the_hole_keeps_the_seams() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var frame := _frame_compound(doc, layer)
	var cutter := _rect(doc, layer, [Vector2(-1, 4), Vector2(1, 4), Vector2(1, 6), Vector2(-1, 6)])
	var p := ShapeSubtract.plan_z(doc, [frame[0], frame[1], cutter], ShapeSubtract.Z_DEFAULT_AREA)
	var res := ShapeSubtract.apply(doc, p)
	assert_eq(int(res["merged"]), 0)
	var members := TopologyOps.compound_faces(doc, frame[1])
	assert_eq(members.size(), 2)


## As the cutter, EVERY outline of the picked compound cuts, selected or not -- none of them is a target.
func test_a_compound_cutter_cuts_with_every_outline() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8
	var primary := TopologyOps.add_default_shape(doc, Vector2i(-2, 0), 1, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(2, 0), 1, layer, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var c := ShapeSubtract.candidates(doc, part, [target])  # neither outline is even selected
	assert_eq(int(c["cutter"]), part)
	assert_eq(c["cutters"], [part, primary], "the picked outline first, then front-most first")
	assert_eq(c["targets"], [target])
	assert_eq(ShapeSubtract.candidates(doc, primary, [target])["cutters"], [primary, part])
	assert_eq(ShapeSubtract.candidates(doc, part, [target, primary, part])["targets"], [target],
		"selecting the cutting compound's outlines never makes them targets")
	var p := ShapeSubtract.plan(doc, part, [target], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_lt(absf(_union_area(doc, news) - 56.0), 1e-3)  # 64 minus both 2x2 outlines
	_assert_no_overlap(doc, news, [primary, part] as Array[int])
	assert_eq(doc.faces.get_face(part).part_of, primary, "the cutting compound is untouched")


## The other half of a seam must split where the trimmed half does, or the two no longer share their
## seam segments exactly and the bake cracks there. Here only one of a Split's two halves is picked:
## the other is pulled in as a passive source (`_add_seam_twins`) and gains the same junction vertices.
func test_an_unpicked_seam_twin_splits_at_the_same_junctions() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)  # 4x4
	var loop := doc.faces.get_face(a).loop
	var b := TopologyOps.split_face(doc, a, int(loop[0]), int(loop[2]))  # diagonal seam
	assert_ne(b, -1)
	var p0 := doc.vertices.get_pos(int(loop[0]))
	var p2 := doc.vertices.get_pos(int(loop[2]))
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.RED)  # across the seam
	var p := ShapeSubtract.plan(doc, cutter, [a], 0.001)
	assert_true(p["refusal"].is_empty())
	var b_split := false
	for s: Dictionary in (p["splits"] as Array):
		b_split = b_split or int(s["fid"]) == b
	assert_true(b_split, "the unpicked twin is split too")
	var res := ShapeSubtract.apply(doc, p)
	var on_a := _on_chord(doc, res["faces"] as Array, p0, p2)
	var on_b := _on_chord(doc, [b], p0, p2)
	assert_eq(on_a.size(), 2)
	assert_eq(on_b.size(), on_a.size())
	for i in on_a.size():
		assert_lt(on_a[i].distance_to(on_b[i]), 1e-6)


## Every loop vertex of `fids` strictly inside the chord p0 -> p2, sorted along it.
func _on_chord(doc: AssetDocument, fids: Array, p0: Vector2, p2: Vector2) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for fid in fids:
		for v in doc.faces.get_face(int(fid)).loop:
			var q := doc.vertices.get_pos(int(v))
			if q.distance_to(p0) < 1e-4 or q.distance_to(p2) < 1e-4:
				continue
			if Geometry2D.get_closest_point_to_segment(q, p0, p2).distance_to(q) < 1e-5:
				out.append(q)
	out.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.distance_to(p0) < y.distance_to(p0))
	return out


## A thin (sub-0.1) strip strictly INSIDE the target leaves a slot exactly its size -- the cut is
## flush and exact, never snapped, so nothing of the target is left under even a hairline cutter.
func test_a_thin_cutter_leaves_a_slot_exactly_its_size() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)  # 8x8
	var cutter := _rect(doc, layer, [Vector2(0.0, -1.0), Vector2(0.03, -1.0), Vector2(0.03, 1.0), Vector2(0.0, 1.0)])
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["changed"])
	var entry: Dictionary = p["faces"][0]
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq((entry["holes"][0] as Array).size(), 1, "the slot is a hole ring")
	var area := absf(TopologyOps.signed_area(entry["outer_rings"][0])) \
		- absf(TopologyOps.signed_area(entry["hole_rings"][0][0]))
	assert_lt(absf(area - (64.0 - 0.06)), 1e-4)


func test_every_region_below_threshold_deletes_the_face() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 1, layer, Color.BLUE)  # 2x2
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)  # covers it
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
	assert_true(p["changed"])
	var area := absf(TopologyOps.signed_area(p["faces"][0]["outer_rings"][0]))
	# A circle of radius 3 centered on the target's top edge removes ~half its area (~14.1), which a
	# STRAIGHT-edged reading of the same 6-gon would under-remove by several cells.
	assert_true(area > 47.0 and area < 52.0)


# --- cutter side effects ----------------------------------------------------------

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
	var p := ShapeSubtract.plan(doc, cutter_fid, [target], 0.1)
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

func test_apply_inherits_fill_gradient_outline_pattern_hidden_layer_and_zslot() -> void:
	var doc := AssetDocument.new()
	var b := doc.layers.add("B")
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, b, Color.BLUE)
	doc.faces.set_outline(target_fid, 0.5, Color.GREEN, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.ROUND)
	var g := FaceGradient.new()
	doc.faces.set_gradient(target_fid, g)
	var src_f := doc.faces.get_face(target_fid)
	src_f.pattern_recipe = 7
	src_f.tint_target = true
	src_f.layer_outline_excluded = true
	src_f.hidden = false
	# Same layer as the target, minted after it: front-most, so it is the cutter.
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, b, Color.RED)
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	assert_eq((res["faces"] as Array).size(), 1)
	var nfid: int = res["faces"][0]
	var nf := doc.faces.get_face(nfid)
	assert_eq(nf.layer, b)
	assert_eq(nf.fill, Color.BLUE)
	assert_true(doc.faces.get_face(nfid).gradient != null)
	assert_true(nf.gradient != g)  # a distinct clone, not the source object -- avoid assert_ne here,
	# var_to_str can't encode a custom-script Object for the failure message it always builds
	assert_true(absf(nf.outline_width - 0.5) < 0.0001)
	assert_eq(nf.outline_color, Color.GREEN)
	assert_eq(nf.outline_align, FaceData.OutlineAlign.OUTSIDE)
	assert_eq(nf.outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(nf.pattern_recipe, 7)
	assert_true(nf.tint_target)
	assert_true(nf.layer_outline_excluded)


func test_apply_does_not_inherit_name_or_side_tags() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var src_f := doc.faces.get_face(target_fid)
	src_f.name = "Arm"
	src_f.side = "left"
	src_f.use_parent_name = true
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(0, -2), 1, layer, Color.RED)
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target_fid], 0.1)
	var res := ShapeSubtract.apply(doc, p)
	for fid in (res["faces"] as Array):
		var f := doc.faces.get_face(fid)
		for v in f.loop:
			assert_false(original_verts.has(int(v)))


func test_apply_rejects_a_stale_plan() -> void:
	var doc := _cut_doc()
	var p := ShapeSubtract.plan(doc, _front(doc), _all_faces(doc), 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [t1, t2], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target], 0.1)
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
	var p := ShapeSubtract.plan(doc, cutter, [target] as Array[int], ShapeSubtract.MIN_AREA)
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


## The face created last -- the front-most of a fixture built back to front, i.e. the cutter the old
## front-most rule would have picked.
func _front(doc: AssetDocument) -> int:
	var ids: Array[int] = doc.faces.ids()
	return ids[ids.size() - 1]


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


## Total length of every run.
func _runs_length(runs: Array[PackedVector2Array]) -> float:
	var total := 0.0
	for run in runs:
		for i in range(1, run.size()):
			total += run[i - 1].distance_to(run[i])
	return total


## True when `p` lies on the boundary of axis-aligned `r`.
func _on_rect_edge(p: Vector2, r: Rect2) -> bool:
	var e := 1e-4
	var inside := r.grow(e).has_point(p)
	var on_side := absf(p.x - r.position.x) < e or absf(p.x - r.end.x) < e \
		or absf(p.y - r.position.y) < e or absf(p.y - r.end.y) < e
	return inside and on_side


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
## back, flush: A keeps only the 2x2 middle between them.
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
	assert_eq((entry["holes"][0] as Array).size(), 0)  # one plain region


## `cut_runs` are only the edges the trim CREATES: a notch cut into a square's side is one open run
## along the front shape's three sides inside it -- none of the square's own kept sides.
func test_z_cut_runs_are_only_the_new_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := _rect(doc, layer, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)])
	var front := _rect(doc, layer, [Vector2(3, 1), Vector2(6, 1), Vector2(6, 3), Vector2(3, 3)])
	var entry := _entry_for(ShapeSubtract.plan_z(doc, [back, front], ShapeSubtract.Z_DEFAULT_AREA), back)
	assert_false(entry.is_empty())
	var runs: Array[PackedVector2Array] = entry["cut_runs"]
	assert_eq(runs.size(), 1)
	assert_ne(runs[0][0], runs[0][runs[0].size() - 1])  # open
	for p in runs[0]:
		assert_true(_on_rect_edge(p, Rect2(3, 1, 3, 2)), "run point %s is not on the front shape" % p)
	assert_lt(absf(_runs_length(runs) - 4.0), 1e-4)  # 1 + 2 + 1


## A front shape a back one fully encloses is a hole in it (HOLES.md): the runs trace the front shape's outline
## alone, all the way round -- one closed run.
func test_z_cut_runs_of_an_enclosed_front_shape_trace_its_outline_all_round() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 6), Vector2(0, 6)])
	var front := _rect(doc, layer, [Vector2(2, 2), Vector2(4, 2), Vector2(4, 4), Vector2(2, 4)])
	var entry := _entry_for(ShapeSubtract.plan_z(doc, [back, front], ShapeSubtract.Z_DEFAULT_AREA), back)
	assert_eq((entry["holes"][0] as Array).size(), 1)
	var runs: Array[PackedVector2Array] = entry["cut_runs"]
	assert_eq(runs.size(), 1)
	for p in runs[0]:
		assert_true(_on_rect_edge(p, Rect2(2, 2, 2, 2)), "run point %s is not on the front shape" % p)
	assert_lt(absf(_runs_length(runs) - 8.0), 1e-4)


## A compound piece's seam with its sibling is its own kept side: the runs are the notch alone, never
## the x = 4 line the two pieces meet along.
func test_z_cut_runs_skip_a_compound_seam() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c2 := _touching_compound(doc, layer)
	var front := _rect(doc, layer, [Vector2(-1, 1), Vector2(1, 1), Vector2(1, 3), Vector2(-1, 3)])
	var p := ShapeSubtract.plan_z(doc, [c2[0], c2[1], front], ShapeSubtract.Z_DEFAULT_AREA)
	var entry := _entry_for(p, c2[0])
	var runs: Array[PackedVector2Array] = entry["cut_runs"]
	for run in runs:
		for q in run:
			assert_true(_on_rect_edge(q, Rect2(-1, 1, 2, 2)), "run point %s is not on the front shape" % q)
	assert_lt(absf(_runs_length(runs) - 4.0), 1e-4)


## The seam a trimmed piece shares with a sibling IN FRONT of it is still its own side, even when the
## trace follows the sibling's copy of it (the sibling is an earlier job's source, so it wins the
## tie): maga56_grid's face kept a blue line down its x = 24.2 cut after the first fix (2026-09-27).
## Two front squares straddle the seam top and bottom, so the trace reaches the seam's middle stretch
## from a cutter either way round and must pick between the two copies of it; each piece's runs are
## the four notch sides alone.
func test_z_cut_runs_skip_a_seam_the_trace_follows_on_the_siblings_side() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var c2 := _touching_compound(doc, layer)
	var top := _rect(doc, layer, [Vector2(3, -1), Vector2(5, -1), Vector2(5, 1), Vector2(3, 1)])
	var bottom := _rect(doc, layer, [Vector2(3, 3), Vector2(5, 3), Vector2(5, 5), Vector2(3, 5)])
	var p := ShapeSubtract.plan_z(doc, [c2[0], c2[1], top, bottom], ShapeSubtract.Z_DEFAULT_AREA)
	for fid: int in c2:
		var entry := _entry_for(p, fid)
		assert_false(entry.is_empty())
		var runs: Array[PackedVector2Array] = entry["cut_runs"]
		for run in runs:
			for q in run:
				assert_true(_on_rect_edge(q, Rect2(3, -1, 2, 2)) or _on_rect_edge(q, Rect2(3, 3, 2, 2)),
					"run point %s is not on a front shape" % q)
		assert_lt(absf(_runs_length(runs) - 4.0), 1e-4)


## A closed face through `sides`, each [start, c0, c1] (absolute controls) or [start] for a straight
## side, every edge walked a -> b in loop order.
func _curved_face(doc: AssetDocument, layer: int, sides: Array) -> int:
	var ids := PackedInt32Array()
	for s: Array in sides:
		ids.append(doc.vertices.add(s[0]))
	for i in ids.size():
		var eid := doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
		var s: Array = sides[i]
		if s.size() == 3:
			var e := doc.edges.get_edge(eid)
			e.curve = EdgeData.CurveKind.CUBIC
			e.cp1 = (s[1] as Vector2) - (s[0] as Vector2)
			e.cp2 = (s[2] as Vector2) - (sides[(i + 1) % ids.size()][0] as Vector2)
	return doc.faces.add(ids, layer, Color.RED)


## Near-tangent curves cross again a hair from the junction Clipper saw on the sampled rings; the
## exact rebuild looped round that sliver, came back not simple, and Z kept the shape whole. The
## hand-over now moves to the last true crossing (`Stitcher.untangle`). maga56_grid's F139 and the
## sides of its black line art F191 that cut it, verbatim, the line art closed off to the east
## (2026-09-27).
func test_z_untangles_a_near_tangent_hand_over_instead_of_keeping_the_shape_whole() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := _curved_face(doc, layer, [
		[Vector2(39.9, 40.0), Vector2(39.875, 39.86443), Vector2(39.36875, 40.0125)],
		[Vector2(39.4, 40.0), Vector2(39.36875, 40.0125), Vector2(39.75, 39.516)],
		[Vector2(39.8, 39.2), Vector2(39.75, 39.04375), Vector2(39.775, 39.0)],
		[Vector2(39.9, 39.0), Vector2(40.04884, 39.0), Vector2(40.19831, 40.125)],
		[Vector2(40.0, 40.1), Vector2(39.91875, 40.125), Vector2(39.875, 40.08125)]])
	var front := _curved_face(doc, layer, [
		[Vector2(41.4, 41.5), Vector2(41.15, 41.23125), Vector2(40.88125, 41.0375)],
		[Vector2(40.5, 40.8), Vector2(39.875, 40.51875), Vector2(39.9, 40.55625)],
		[Vector2(39.9, 39.8), Vector2(39.78911, 38.88811), Vector2(39.52037, 38.47705)],
		[Vector2(38.9, 38.1)], [Vector2(42.5, 38.1)], [Vector2(42.5, 41.5)]])
	var p := ShapeSubtract.plan_z(doc, [back, front], ShapeSubtract.Z_DEFAULT_AREA)
	assert_eq(int(p["kept_complex"]), 0)
	var entry := _entry_for(p, back)
	assert_false(entry.is_empty())
	for ring: PackedVector2Array in (entry["outer_rings"] as Array):
		assert_true(RingRefit.is_simple_ring(ring))
	ShapeSubtract.apply(doc, p)
	var left: Array[int] = []
	for fid in doc.faces.ids():
		if fid != front:
			left.append(fid)
	_assert_no_overlap(doc, left, [front] as Array[int])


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


## A front shape the back one fully encloses: the back shape gets a hole where it sits (HOLES.md) -- the render
## unchanged, nothing shared under the front shape.
func test_z_an_enclosed_front_shape_cuts_a_hole_in_the_back_one() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 6, layer, Color.BLUE)  # 12x12
	var front := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)  # 4x4 inside
	var picked: Array[int] = [back, front]
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(bool(p["changed"]))
	assert_eq(int(p["exact"]), 1)
	var entry := _entry_for(p, back)
	assert_eq((entry["outers"] as Array).size(), 1)
	assert_eq(int(p["holes"]), 1)
	_assert_visible_kept(doc, p, picked)
	var before_union := _union_area(doc, picked)
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(doc.faces.get_face(news[0]).holes.size(), 1)
	_assert_no_overlap(doc, news, [front] as Array[int])
	var after: Array[int] = news.duplicate()
	after.append(front)
	assert_lt(absf(_union_area(doc, after) - before_union), 1e-3)


## A HOLED opaque front shape hides nothing through its hole: Z leaves that part of the back shape alone.
func test_z_a_holed_front_shape_trims_only_its_solid_part() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var back := _rect(doc, layer, [Vector2(-3, -3), Vector2(9, -3), Vector2(9, 9), Vector2(-3, 9)])
	var front: int = Fx.donut(doc, layer, Vector2i(0, 0), 6, 2, Color.RED)["face"]
	var picked: Array[int] = [back, front]
	var p := ShapeSubtract.plan_z(doc, picked, ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(bool(p["changed"]))
	_assert_visible_kept(doc, p, picked)
	var res := ShapeSubtract.apply(doc, p)
	var news: Array[int] = []
	for fid in (res["faces"] as Array):
		news.append(int(fid))
	assert_eq(news.size(), 2, "the plate and the island under the front shape's hole")
	_assert_no_overlap(doc, news, [front] as Array[int])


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
	for entry in (p["faces"] as Array):
		var fid: int = entry["fid"]
		# Everything -- the original, the shapes in front and the plan's own subpaths -- sampled at ONE fine
		# density (`_fine_ring`): a curved side at FaceBoundarySampler's 12 steps would measure its own
		# chord sag, and so would a front curve a seam split into sub-curves the plan samples on their own
		# (a split-around-a-hole cut line lands on the curve), not the trim.
		var front: Array[Dictionary] = []
		for i in range(ordered.size() - 1, -1, -1):
			if ordered[i] == fid:
				break
			if ShapeSubtract._z_cutter(doc, ordered[i]):
				front.append(_dense_region(doc, ordered[i]))
		var orig := _dense_region(doc, fid)
		var news: Array[Dictionary] = []
		var outers: Array = entry["outers"]
		for i in outers.size():
			var holes: Array[PackedVector2Array] = []
			for h: SvgSubpath in (entry["holes"][i] as Array):
				holes.append(_fine_ring(h))
			news.append(RegionBool.make(_fine_ring(outers[i]), holes))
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


## Uniform steps per curved side every `_assert_visible_kept` ring is flattened at. Not SvgSubpath
## .sample: it caps the steps per curve, so a WHOLE front curve came out coarser than the sub-curves a
## seam split it into, and the two disagreed by ~0.002 cells² of pure chord sag.
const _FINE_STEPS := 256


## `fid` as a region at ONE fine density: its outer and every hole ring flattened by `_fine_ring`.
func _dense_region(doc: AssetDocument, fid: int) -> Dictionary:
	var rings: Array[PackedInt32Array] = doc.faces.get_face(fid).rings()
	var holes: Array[PackedVector2Array] = []
	for k in range(1, rings.size()):
		holes.append(_dense_ring(doc, rings[k], fid))
	return RegionBool.make(_dense_ring(doc, rings[0], fid), holes)


## `ring` flattened by `_fine_ring`.
func _dense_ring(doc: AssetDocument, ring: PackedInt32Array, fid: int) -> PackedVector2Array:
	var sides := _ring_sides(doc, ring, fid)
	var n := sides.size()
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var s := sides[i]
		var prev := sides[(i - 1 + n) % n]
		sp.add_anchor(s[0], prev[2] - s[0], s[1] - s[0])
	return _fine_ring(sp)


## `sp` flattened with `_FINE_STEPS` uniform steps per curved segment (a straight one is its chord).
func _fine_ring(sp: SvgSubpath) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := sp.anchors.size()
	for i in n:
		var j := (i + 1) % n
		var p0 := sp.anchors[i]
		var p1 := sp.anchors[j]
		var c0 := p0 + sp.out_handles[i]
		var c1 := p1 + sp.in_handles[j]
		out.append(p0)
		if c0 == p0 and c1 == p1:
			continue
		for k in range(1, _FINE_STEPS):
			out.append(Bezier.cubic_point(p0, c0, c1, p1, float(k) / float(_FINE_STEPS)))
	return out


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


## An Outline along a trimmed shape would also outline the new cut edge, a seam the art never had.
func test_z_leaves_an_outlined_shape_untrimmed() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, [Vector2(0, 0), Vector2(6, 0), Vector2(6, 2), Vector2(0, 2)])
	doc.faces.set_outline(a, 0.5, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var b := _rect(doc, layer, [Vector2(3, -1), Vector2(8, -1), Vector2(8, 3), Vector2(3, 3)])
	var p := ShapeSubtract.plan_z(doc, [a, b] as Array[int], ShapeSubtract.Z_DEFAULT_AREA)
	assert_true(_entry_for(p, a).is_empty())
	assert_eq(int(p["kept_outline"]), 1)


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


## A face as a region: its outline and its hole rings.
func _face_region(doc: AssetDocument, fid: int) -> Dictionary:
	return RegionBool.make(_face_poly(doc, fid), FaceBoundarySampler.hole_polygons(doc, doc.faces.get_face(fid)))


## Area covered by `fids` together.
func _union_area(doc: AssetDocument, fids: Array[int]) -> float:
	var regions: Array[Dictionary] = []
	for fid in fids:
		regions.append(_face_region(doc, fid))
	var area := 0.0
	for r in RegionBool.union(regions):
		area += RegionBool.net_area(r)
	return area


## No shape of `a` shares area with a different shape of `b`.
func _assert_no_overlap(doc: AssetDocument, a: Array[int], b: Array[int]) -> void:
	for x in a:
		for y in b:
			if x == y:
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


## Every side of every ring of `fid` (outer first, then each hole), as `_ring_sides` lists them.
func _sides(doc: AssetDocument, fid: int) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for ring: PackedInt32Array in doc.faces.get_face(fid).rings():
		out.append_array(_ring_sides(doc, ring, fid))
	return out


## `ring`'s sides as absolute cubics [p0, c0, c1, p1] in walk direction (BoundaryStitch.source's own).
func _ring_sides(doc: AssetDocument, ring: PackedInt32Array, fid: int) -> Array[PackedVector2Array]:
	var src := BoundaryStitch.source(doc, ring, fid)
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
