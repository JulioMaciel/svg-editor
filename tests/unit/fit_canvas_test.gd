extends "res://tests/framework/test_case.gd"
## FitCanvas -- the whole-asset power-of-two frame fit that replaced the wheel-driven Scale. Covers
## the ladder, the refusal predicate, plan() purity, that the MEASURED frame lands at or under the
## target, the simplify-then-scale pipeline, whole-document completeness (strokes, px_per_cell,
## tile_period), the stale-plan guard, the whole-cell snap's give-back rule, and Layer Border
## regeneration. See .claude/docs/FIT_CANVAS.md.


# --- helpers -------------------------------------------------------------------

## A closed n-gon approximating a circle, minted straight on the 0.1 grid -- the canonical
## over-anchored shape a fit exists for. Returns the face id.
func _polygon(doc: AssetDocument, layer: int, center: Vector2, radius: float, n: int) -> int:
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		var p := (center + Vector2(cos(a), sin(a)) * radius).snapped(Vector2(0.1, 0.1))
		ids.append(doc.vertices.add(p))
	for i in n:
		doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	return doc.faces.add(ids, layer, Color.RED)


## A 62-cell-wide asset: radius 30 -> vertices in [-30, 30], plus ExportBounds' slack = 62. Its
## ladder is 8/16/32 and it "fits 64".
func _big_doc(n: int = 96) -> Dictionary:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var fid := _polygon(doc, layer, Vector2(0, 0), 30.0, n)
	return {"doc": doc, "layer": layer, "fid": fid}


func _longest(v: Vector2i) -> int:
	return maxi(v.x, v.y)


# --- ladder / refusal ----------------------------------------------------------

func test_ladder_is_every_power_of_two_below_the_current_frame_ascending() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	# 62 or 63: the fixture's 0.1-snapped float positions can tip ExportBounds' outward rounding.
	assert_true(FitCanvas.current_longest(doc) in [62, 63])
	assert_eq(FitCanvas.ladder(doc), PackedInt32Array([8, 16, 32]))
	assert_eq(FitCanvas.fitting_frame(doc), 64)


func test_ladder_is_empty_for_an_asset_already_at_or_below_the_floor() -> void:
	var doc := AssetDocument.new()
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(a, b, doc.layers.order()[0])
	assert_true(FitCanvas.ladder(doc).is_empty())


func test_ladder_is_empty_for_null_and_svg_documents() -> void:
	assert_true(FitCanvas.ladder(null).is_empty())
	var svg := AssetDocument.new()
	svg.kind = AssetDocument.KIND_SVG
	svg.svg = SvgTree.new()
	assert_true(FitCanvas.ladder(svg).is_empty())


func test_refusal_names_each_illegal_target() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	assert_eq(FitCanvas.refusal(doc, 32), "")
	assert_ne(FitCanvas.refusal(doc, 4), "")     # under the floor
	assert_eq(FitCanvas.refusal(doc, FitCanvas.current_longest(doc) - 1), "")
	assert_ne(FitCanvas.refusal(doc, FitCanvas.current_longest(doc)), "")  # not smaller than the frame
	assert_ne(FitCanvas.refusal(doc, 128), "")
	assert_ne(FitCanvas.refusal(null, 32), "")
	assert_ne(FitCanvas.refusal(AssetDocument.new(), 32), "")  # no geometry


func test_tolerance_is_off_at_zero_and_grows_with_detail() -> void:
	assert_eq(FitCanvas.tolerance_for(32, 62, 0.0), 0.0)
	var low := FitCanvas.tolerance_for(32, 62, 10.0)
	var high := FitCanvas.tolerance_for(32, 62, 90.0)
	assert_gt(low, 0.0)
	assert_gt(high, low)


func test_a_smaller_target_tolerates_more_drift_in_current_cells() -> void:
	# The same Detail means the same number of baked texels lost, and a smaller frame's texel covers
	# more of the current asset.
	assert_gt(FitCanvas.tolerance_for(16, 62, 40.0), FitCanvas.tolerance_for(32, 62, 40.0))


# --- plan() --------------------------------------------------------------------

func test_plan_never_mutates_the_document() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var before := JSON.stringify(doc.to_json())
	var p := FitCanvas.plan(doc, 32, 40.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_true(bool(p["changed"]))
	assert_eq(JSON.stringify(doc.to_json()), before)


func test_plan_refuses_an_illegal_target_without_work() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var p := FitCanvas.plan(doc, 128, 40.0, false)
	assert_ne(String(p["refusal"]), "")
	assert_false(bool(p["changed"]))
	assert_true((p["rings"] as Array).is_empty())


func test_the_measured_frame_lands_at_or_under_the_target_and_not_far_under() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	for target in [32, 16, 8]:
		var p := FitCanvas.plan(doc, target, 0.0, false)
		assert_eq(String(p["refusal"]), "", "target %d" % target)
		var longest := _longest(p["after_frame"])
		assert_true(longest <= target, "target %d landed on %d" % [target, longest])
		# Tight: within the constant slack (2 cells) + rounding (up to 2 more) of the target.
		assert_true(longest >= target - 4, "target %d landed on %d, too far under" % [target, longest])


func test_the_reported_frame_is_what_export_bounds_measures_after_apply() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var p := FitCanvas.plan(doc, 32, 30.0, false)
	var res := FitCanvas.apply(doc, p)
	assert_true(bool(res["applied"]))
	assert_eq(ExportBounds.compute(doc), p["frame"])
	assert_eq(doc.vertices.size(), int(p["after_vertices"]))


func test_detail_off_scales_without_dropping_a_vertex() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var p := FitCanvas.plan(doc, 32, 0.0, false)
	assert_eq(int(p["dropped"]), 0)
	assert_eq(int(p["after_vertices"]), int(p["before_vertices"]))


func test_a_dense_polygon_sheds_vertices_and_keeps_its_shape() -> void:
	var d := _big_doc(96)
	var doc: AssetDocument = d["doc"]
	var p := FitCanvas.plan(doc, 32, 60.0, false)
	assert_lt(int(p["after_vertices"]), int(p["before_vertices"]))
	assert_gt(int(p["dropped"]), 0)
	assert_gt(int(p["shapes_simplified"]), 0)
	# ... and the face survives by id, in place (ShapeSimplify's contract), still a closed shape.
	FitCanvas.apply(doc, p)
	var f := doc.faces.get_face(int(d["fid"]))
	assert_not_null(f)
	assert_gt(f.loop.size(), 2)


func test_more_detail_never_keeps_more_vertices() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var low := FitCanvas.plan(doc, 32, 15.0, false)
	var high := FitCanvas.plan(doc, 32, 85.0, false)
	assert_true(int(high["after_vertices"]) <= int(low["after_vertices"]))


func test_the_ghost_is_index_parallel_and_fully_triangulated() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var p := FitCanvas.plan(doc, 32, 30.0, false)
	var rings: Array = p["rings"]
	var colors: PackedColorArray = p["colors"]
	var indices: Array = p["indices"]
	assert_gt(rings.size(), 0)
	assert_eq(colors.size(), rings.size())
	assert_eq(indices.size(), rings.size())
	for idx in indices:
		assert_false((idx as PackedInt32Array).is_empty())


## Real bug, 2026-09-24 (maga5.5_grid): a parent whose cutting holes overlap each other failed the
## ghost's own short fill chain at ANY fit size, so the preview showed the whole black outline gone
## while Apply's canvas filled it fine. The ghost now runs the canvas's chain (FillTriangulator).
func test_the_ghost_fills_a_parent_whose_holes_overlap() -> void:
	var d := _tile_doc()
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var parent := _loop_face(doc, layer, [Vector2(8, 8), Vector2(56, 8), Vector2(56, 56), Vector2(8, 56)] as Array[Vector2])
	for sq: Array[Vector2] in [
			[Vector2(16, 16), Vector2(32, 16), Vector2(32, 32), Vector2(16, 32)] as Array[Vector2],
			[Vector2(24, 24), Vector2(40, 24), Vector2(40, 40), Vector2(24, 40)] as Array[Vector2]]:
		var h := _loop_face(doc, layer, sq)
		var hf := doc.faces.get_face(int(h["fid"]))
		hf.hole_of = int(parent["fid"])
		hf.fill = Color(0, 0, 0, 0)
	doc.faces.get_face(int(parent["fid"])).fill = Color.BLACK
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	var colors: PackedColorArray = p["colors"]
	var rings: Array = p["rings"]
	var indices: Array = p["indices"]
	var black := 0.0
	for i in rings.size():
		if colors[i] != Color.BLACK:
			continue
		var w: PackedVector2Array = rings[i]
		var idx: PackedInt32Array = indices[i]
		for k in range(0, idx.size(), 3):
			black += absf((w[idx[k + 1]] - w[idx[k]]).cross(w[idx[k + 2]] - w[idx[k]])) * 0.5
	# x 0.25: a 12x12 parent minus the two 4x4 holes' union (32 - 4 overlap = 28).
	assert_lt(absf(black - (144.0 - 28.0)), 0.05)


func test_the_report_carries_before_and_after_bake_density() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var p := FitCanvas.plan(doc, 32, 30.0, false)
	# ~62 cells is over the 32-cell cap (256 texels / 62 = ~4.1/cell); a 32-cell frame is a flat 8.
	assert_lt(float(p["before_texels"]), 5.0)
	assert_gt(float(p["after_texels"]), 6.0)
	assert_eq(_longest(p["before_frame"]), FitCanvas.current_longest(doc))


# --- whole-document completeness -----------------------------------------------

func test_apply_scales_face_and_line_stroke_widths_and_compensates_px_per_cell() -> void:
	var d := _big_doc(48)
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	doc.faces.set_stroke(int(d["fid"]), 2.0, Color.BLACK, FaceData.StrokeAlign.CENTER,
		FaceData.StrokeJoin.MITER)
	var a := doc.vertices.add(Vector2(-20, -20))
	var b := doc.vertices.add(Vector2(20, -20))
	doc.edges.add(a, b, layer)
	var line_id := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.set_stroke_width(line_id, 1.0)
	doc.px_per_cell = 16
	var p := FitCanvas.plan(doc, 32, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	FitCanvas.apply(doc, p)
	var factor := float(p["factor"])
	assert_lt(factor, 1.0)
	assert_lt(absf(doc.faces.get_face(int(d["fid"])).stroke_width - 2.0 * factor), 0.0001)
	assert_lt(absf(doc.lines.get_line(line_id).stroke_width - 1.0 * factor), 0.0001)
	assert_eq(doc.px_per_cell, maxi(1, roundi(16.0 / factor)))


func test_apply_keeps_the_reference_image_and_scales_its_rect() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	doc.reference.set_from_image(Image.create(8, 8, false, Image.FORMAT_RGBA8), 64)
	var ref := doc.reference
	var size_before := ref.rect.size
	var p := FitCanvas.plan(doc, 32, 0.0, false)
	FitCanvas.apply(doc, p)
	assert_true(doc.reference == ref)  # the SAME object survives the snapshot restore
	assert_not_null(doc.reference.texture)
	assert_lt((doc.reference.rect.size - size_before * float(p["factor"])).length(), 0.001)


func test_apply_pins_the_document_name() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	doc.name = "hero"
	FitCanvas.apply(doc, FitCanvas.plan(doc, 32, 30.0, false))
	assert_eq(doc.name, "hero")


func test_a_tile_period_doc_is_re_perioded_about_the_origin() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	doc.tile_period = 64
	var ids := PackedInt32Array()
	for corner in [Vector2(0, 0), Vector2(64, 0), Vector2(64, 64), Vector2(0, 64)]:
		ids.append(doc.vertices.add(corner))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	doc.faces.add(ids, layer, Color.GREEN)
	assert_eq(FitCanvas.ladder(doc), PackedInt32Array([8, 16, 32]))
	var p := FitCanvas.plan(doc, 32, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	FitCanvas.apply(doc, p)
	assert_eq(doc.tile_period, 32)
	# About the ORIGIN, not the art's centre: the frame stays [0, 32]^2 and the art still fills it.
	assert_eq(doc.vertices.get_pos(ids[0]), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(ids[2]), Vector2(32, 32))
	assert_eq(ExportBounds.compute(doc), Rect2i(0, 0, 32, 32))


# --- stale plans ---------------------------------------------------------------

func test_apply_rejects_a_stale_plan_and_changes_nothing() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var p := FitCanvas.plan(doc, 32, 30.0, false)
	doc.vertices.set_pos(doc.vertices.ids()[0], Vector2(1, 1))  # an edit after the plan was built
	var before := JSON.stringify(doc.to_json())
	assert_false(bool(FitCanvas.apply(doc, p)["applied"]))
	assert_eq(JSON.stringify(doc.to_json()), before)


func test_apply_rejects_a_refused_plan() -> void:
	var doc: AssetDocument = _big_doc()["doc"]
	var before := JSON.stringify(doc.to_json())
	assert_false(bool(FitCanvas.apply(doc, FitCanvas.plan(doc, 4, 30.0, false))["applied"]))
	assert_eq(JSON.stringify(doc.to_json()), before)


# --- welds ---------------------------------------------------------------------

## A Split mints the second half of its cut with fresh vertices, so two DISTINCT vertices
## legitimately share one position. Keyed by position that is no weld -- before the relaxation it
## refused every fit.
func test_vertices_that_already_share_a_position_do_not_refuse_the_fit() -> void:
	var d := _big_doc(48)
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var twin := PackedInt32Array()
	for v in doc.faces.get_face(int(d["fid"])).loop:
		twin.append(doc.vertices.add(doc.vertices.get_pos(int(v))))
	for i in twin.size():
		doc.edges.add(twin[i], twin[(i + 1) % twin.size()], layer)
	doc.faces.add(twin, layer, Color.BLUE)
	var p := FitCanvas.plan(doc, 32, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_true(bool(p["changed"]))


## Sub-grid detail used to REFUSE the whole fit (a global weld test). It no longer does: detail
## smaller than the 0.1 grid is dropped and reported instead. Three loose vertices 0.02 apart cannot
## break any face, so the fit just goes through.
func test_sub_grid_detail_does_not_refuse_the_fit() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var corners := PackedInt32Array()
	for c in [Vector2(0, 0), Vector2(60, 0), Vector2(60, 60), Vector2(0, 60)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], layer)
	doc.faces.add(corners, layer, Color.RED)
	doc.vertices.add(Vector2(10, 10))
	doc.vertices.add(Vector2(10.02, 10))
	doc.vertices.add(Vector2(10.04, 10))
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_true(bool(p["changed"]))
	assert_eq(int(p["collapsed"]), 0)


## A triangle whose three corners all land on one 0.1 point falls below 3 distinct corners: it is
## dropped and COUNTED, not left behind as a degenerate face.
func test_a_shape_the_scale_collapses_is_dropped_and_counted() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var corners := PackedInt32Array()
	for c in [Vector2(0, 0), Vector2(60, 0), Vector2(60, 60), Vector2(0, 60)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], layer)
	doc.faces.add(corners, layer, Color.RED)
	var t0 := doc.vertices.add(Vector2(10.5, 10.5))
	var t1 := doc.vertices.add(Vector2(10.52, 10.5))
	var t2 := doc.vertices.add(Vector2(10.5, 10.52))
	doc.edges.add(t0, t1, layer)
	doc.edges.add(t1, t2, layer)
	doc.edges.add(t2, t0, layer)
	var tri := doc.faces.add(PackedInt32Array([t0, t1, t2]), layer, Color.BLUE)
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["collapsed"]), 1)
	FitCanvas.apply(doc, p)
	assert_false(doc.faces.has(tri))


## Two adjacent corners of ONE shape stacked on a point by the scale are merged, so the loop stays
## a clean simple polygon rather than carrying a zero-length side.
func test_corners_the_scale_stacked_on_one_point_are_merged() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var corners := PackedInt32Array()
	for c in [Vector2(0, 0), Vector2(60, 0), Vector2(60, 60), Vector2(0, 60)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], layer)
	doc.faces.add(corners, layer, Color.RED)
	var q := PackedInt32Array()
	for c in [Vector2(10.5, 10), Vector2(10.52, 10), Vector2(20, 20), Vector2(10, 20)]:
		q.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(q[i], q[(i + 1) % 4], layer)
	var quad := doc.faces.add(q, layer, Color.BLUE)
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["merged"]), 1)
	FitCanvas.apply(doc, p)
	assert_size(doc.faces.get_face(quad).loop, 3)
	assert_true(FitCanvas._face_draws(doc, doc.faces.get_face(quad)))


## A tile_period doc scales by exactly target / 64 about the origin, so a test can place a vertex
## whose exact scaled position is known. Returns {"doc", "layer"} with a 64-cell frame square.
func _tile_doc() -> Dictionary:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	doc.tile_period = 64
	var ids := PackedInt32Array()
	for corner in [Vector2(0, 0), Vector2(64, 0), Vector2(64, 64), Vector2(0, 64)]:
		ids.append(doc.vertices.add(corner))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	doc.faces.add(ids, layer, Color.GREEN)
	return {"doc": doc, "layer": layer}


func _loop_face(doc: AssetDocument, layer: int, pts: Array[Vector2]) -> Dictionary:
	var v := PackedInt32Array()
	for p in pts:
		v.append(doc.vertices.add(p))
	for i in v.size():
		doc.edges.add(v[i], v[(i + 1) % v.size()], layer)
	return {"fid": doc.faces.add(v, layer, Color.BLUE), "v": v}


## A sliver whose two tip corners the 0.1 snap stacks on one point, but which is still over a baked
## texel at the new size (here ~2 texels), is kept -- one corner moved to the next 0.1 point of its own
## cell -- rather than dropped. The sub-texel speck in the test above is still dropped: inflating it
## to the grid would make it bigger than it really is.
func test_a_sliver_over_a_texel_is_rescued_rather_than_dropped() -> void:
	var d := _tile_doc()
	var doc: AssetDocument = d["doc"]
	# x 0.25 -> (2.5, 2.5), (2.545 -> 2.5, 2.5), (2.5, 4.0): 0.034 cells^2, one texel is 1/64.
	var t := _loop_face(doc, int(d["layer"]), [Vector2(10, 10), Vector2(10.18, 10), Vector2(10, 16)] as Array[Vector2])
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["collapsed"]), 0)
	assert_eq(int(p["rescued"]), 1)
	FitCanvas.apply(doc, p)
	var f := doc.faces.get_face(int(t["fid"]))
	assert_not_null(f)
	assert_true(FitCanvas._face_draws(doc, f))
	assert_eq(doc.vertices.get_pos((t["v"] as PackedInt32Array)[1]), Vector2(2.6, 2.5))


## A notch whose tip sits just inside a slanted side at the new size ((5.46, 5.14) over y = 5 + 0.3(x - 5))
## is rounded to (5.5, 5.1) -- across it, a self-crossing the canvas cannot fill. The repair moves it to
## the nearest other corner of its own 0.1 cell that is inside again.
func test_a_corner_the_snap_lands_across_another_side_is_moved_back() -> void:
	var d := _tile_doc()
	var doc: AssetDocument = d["doc"]
	var pts: Array[Vector2] = [Vector2(20, 20), Vector2(24, 21.2), Vector2(24, 24), Vector2(21.84, 20.56), Vector2(20, 24)]
	var n := _loop_face(doc, int(d["layer"]), pts)
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["repaired"]), 1)
	assert_eq(int(p["degraded"]), 0)
	FitCanvas.apply(doc, p)
	assert_true(FitCanvas._face_draws(doc, doc.faces.get_face(int(n["fid"]))))
	assert_eq(doc.vertices.get_pos((n["v"] as PackedInt32Array)[3]), Vector2(5.5, 5.2))


## A Component MASTER's vertices may be moved by the snap repair (every id survives, unlike a merge
## or Simplify), and the resync carries the fix into the instance -- pinning masters left maga_cc's
## eyebrows self-crossing in both (2026-09-24).
func test_a_component_masters_crossing_is_repaired_and_its_instance_follows() -> void:
	var d := _tile_doc()
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var pts: Array[Vector2] = [Vector2(20, 20), Vector2(24, 21.2), Vector2(24, 24), Vector2(21.84, 20.56), Vector2(20, 24)]
	var n := _loop_face(doc, layer, pts)
	assert_true(ComponentOps.set_component_master(doc, layer, true))
	var inst := ComponentOps.add_instance(doc, layer)
	assert_ne(inst, -1)
	ComponentOps.resync_instances(doc)
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["degraded"]), 0)
	FitCanvas.apply(doc, p)
	ComponentOps.resync_instances(doc)
	assert_eq(doc.vertices.get_pos((n["v"] as PackedInt32Array)[3]), Vector2(5.5, 5.2))
	var root := doc.layers.get_layer(inst)
	var inst_fid := int(root.instance_face_map[int(n["fid"])])
	assert_true(FitCanvas._face_draws(doc, doc.faces.get_face(inst_fid)))


## The merge must never weld two shapes: a stacked corner that another face also uses is left alone.
func test_a_stacked_corner_shared_with_another_shape_is_never_merged() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var corners := PackedInt32Array()
	for c in [Vector2(0, 0), Vector2(60, 0), Vector2(60, 60), Vector2(0, 60)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], layer)
	doc.faces.add(corners, layer, Color.RED)
	var q := PackedInt32Array()
	for c in [Vector2(10.5, 10), Vector2(10.52, 10), Vector2(20, 20), Vector2(10, 20)]:
		q.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(q[i], q[(i + 1) % 4], layer)
	doc.faces.add(q, layer, Color.BLUE)
	var other := doc.vertices.add(Vector2(30, 10))
	doc.edges.add(q[1], other, layer)
	doc.edges.add(other, q[2], layer)
	doc.faces.add(PackedInt32Array([q[1], other, q[2]]), layer, Color.GREEN)  # shares q[1]
	var p := FitCanvas.plan(doc, 16, 0.0, false)
	assert_eq(int(p["merged"]), 0)


## Real bug, 2026-09-24 (maga_cc): a per-shape Border was re-derived at a fixed 1-cell offset, and the
## miter spike at a sharp corner is many cells long whatever the scale -- so the frame search, chasing
## a frame that could not shrink, crushed the art 86x. The Border's width now scales with the art: the
## fit lands near the plain factor and the rim keeps its proportion.
func test_a_per_shape_border_shrinks_with_the_art() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var v := PackedInt32Array()
	for p in [Vector2(0, 0), Vector2(14, 1), Vector2(0, 2)]:  # a sharp tip: a ~14-cell miter spike
		v.append(doc.vertices.add(p))
	for i in 3:
		doc.edges.add(v[i], v[(i + 1) % 3], layer)
	var fid := doc.faces.add(v, layer, Color.RED)
	var border := TopologyOps.add_border(doc, fid)
	TopologyOps.resync_borders(doc)
	var target := FitCanvas.ladder(doc)[0]
	var p := FitCanvas.plan(doc, target, 0.0, false)
	assert_eq(String(p["refusal"]), "")
	var nominal := float(target) / float(FitCanvas.current_longest(doc))
	assert_gt(float(p["factor"]), nominal * 0.5)
	FitCanvas.apply(doc, p)
	assert_true(absf(doc.faces.get_face(border).border_width - float(p["factor"])) < 1e-5)


# --- whole cells ---------------------------------------------------------------

func test_whole_cells_rounds_vertices_and_the_face_still_draws() -> void:
	var d := _big_doc(48)
	var doc: AssetDocument = d["doc"]
	var p := FitCanvas.plan(doc, 32, 0.0, true)
	assert_eq(String(p["refusal"]), "")
	assert_gt(int(p["snapped"]), 0)
	FitCanvas.apply(doc, p)
	assert_true(FitCanvas._face_draws(doc, doc.faces.get_face(int(d["fid"]))))
	var whole := 0
	for vid in doc.vertices.ids():
		var q := doc.vertices.get_pos(vid)
		if q == q.round():
			whole += 1
	assert_gt(whole, doc.vertices.size() / 2)


## A face that rounding would collapse keeps its 0.1 positions instead of vanishing.
func test_whole_cells_gives_back_a_face_it_would_collapse() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var corners := PackedInt32Array()
	for c in [Vector2(0, 0), Vector2(60, 0), Vector2(60, 60), Vector2(0, 60)]:
		corners.append(doc.vertices.add(c))
	for i in 4:
		doc.edges.add(corners[i], corners[(i + 1) % 4], layer)
	doc.faces.add(corners, layer, Color.RED)
	var t0 := doc.vertices.add(Vector2(10, 10))
	var t1 := doc.vertices.add(Vector2(11, 10))
	var t2 := doc.vertices.add(Vector2(10, 11))
	doc.edges.add(t0, t1, layer)
	doc.edges.add(t1, t2, layer)
	doc.edges.add(t2, t0, layer)
	var tri := doc.faces.add(PackedInt32Array([t0, t1, t2]), layer, Color.BLUE)
	var p := FitCanvas.plan(doc, 16, 0.0, true)
	assert_eq(String(p["refusal"]), "")
	assert_gt(int(p["snap_reverted"]), 0)
	FitCanvas.apply(doc, p)
	assert_true(FitCanvas._face_draws(doc, doc.faces.get_face(tri)))


# --- Layer Borders -------------------------------------------------------------

func test_a_layer_border_is_rebuilt_rather_than_scaled_or_refused() -> void:
	var d := _big_doc(48)
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var bp := LayerBorder.plan(doc, layer)
	assert_eq(String(bp["refusal"]), "")
	assert_ne(LayerBorder.apply(doc, layer, bp), -1)
	var p := FitCanvas.plan(doc, 32, 30.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["borders_rebuilt"]), 1)
	assert_eq(int(p["borders_lost"]), 0)
	FitCanvas.apply(doc, p)
	var primaries := 0
	for fid in doc.faces.ids_in_layer(layer):
		if doc.faces.get_face(fid).layer_border:
			primaries += 1
	assert_eq(primaries, 1)


func test_a_hidden_layer_border_stays_hidden() -> void:
	var d := _big_doc(48)
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	var primary := LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	doc.faces.set_hidden(primary, true)
	FitCanvas.apply(doc, FitCanvas.plan(doc, 32, 30.0, false))
	for fid in LayerBorder.border_faces(doc, layer):
		assert_true(doc.faces.get_face(fid).hidden)


# --- Component trees -------------------------------------------------------------------------

## A Component layer's vertices are addressed by id from its instances' vertex maps, so Simplify
## (which would delete them) must leave the tree alone -- the scale then carries master and instance
## together and the resync keeps the instance consistent.
func test_a_component_tree_is_scaled_but_never_simplified() -> void:
	var d := _big_doc(96)
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	assert_true(ComponentOps.set_component_master(doc, layer, true))
	var inst := ComponentOps.add_instance(doc, layer)
	assert_ne(inst, -1)
	ComponentOps.resync_instances(doc)
	var p := FitCanvas.plan(doc, 32, 80.0, false)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["shapes_simplified"]), 0)
	assert_eq(int(p["dropped"]), 0)
	assert_true(bool(p["changed"]))
	FitCanvas.apply(doc, p)
	var root := doc.layers.get_layer(inst)
	for master_vid in root.instance_vertex_map:
		assert_true(doc.vertices.has(int(master_vid)))
		assert_true(doc.vertices.has(int(root.instance_vertex_map[master_vid])))
