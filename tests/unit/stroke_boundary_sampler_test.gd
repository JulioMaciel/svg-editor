extends "res://tests/framework/test_case.gd"
## `StrokeBoundarySampler` -- combined face-fill + stroke-ribbon geometry for the game-atlas bake.
## Per this codebase's own hard-won lesson (rendering/geometry code here has repeatedly passed
## structural unit tests while still being visibly wrong when actually rendered), several of these
## go all the way to real baked-pixel assertions (`PolygonSdf.bake_color(...).get_pixel(...)` /
## `PolygonSdf.union_signed_distance`), not just polygon counts.


func test_flat_standalone_line_produces_one_filled_ribbon_polygon() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1)
	assert_eq(built["colors"][0], doc.edges.get_edge(eid).stroke)
	var paint: Array[Callable] = built["paint"]
	assert_false(paint[0].is_valid())  # flat, no gradient override


func test_dashed_edge_produces_one_polygon_per_dash_run() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var e := doc.edges.get_edge(eid)
	e.dash_length = 2.0
	e.dash_gap = 1.0
	var expected := DashSplitter.split(PackedVector2Array([Vector2(0, 0), Vector2(10, 0)]), 2.0, 1.0).size()
	assert_gt(expected, 1)  # sanity: this really is a multi-dash case
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], expected)


func test_multi_line_edge_produces_one_polygon_per_parallel_line() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var e := doc.edges.get_edge(eid)
	e.line_count = 3
	e.line_gap = 0.5
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 3)


## Regression guard for the exact "wedge-shaped gap" bug class this codebase spent a long time
## chasing on the canvas side (DEVLOG 2026-08-15): a genuine bend between two BUTT-capped standalone
## edges (no cap fan to accidentally paper over the gap) leaves a real hole in each edge's own
## ribbon at the outer/convex corner unless the joint gets bridged. (0.3, 0.3) sits outside BOTH
## edges' own straight ribbon rectangles (edge1 spans x in [-4,0], edge2 spans y in [-4,0]) but
## inside the convex-side bridge fan's own quarter-circle sector -- a real signed-distance check,
## not just a polygon count.
func test_bent_standalone_chain_has_no_sdf_gap_at_the_convex_joint() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.WHITE, 2)
	var e2 := doc.edges.add(v2, v3, layer, Color.WHITE, 2)
	for eid in [e1, e2]:
		doc.edges.get_edge(eid).cap = StrokeRibbon.Cap.BUTT
	var built := StrokeBoundarySampler.build(doc)
	var polygons: Array[PackedVector2Array] = built["polygons"]
	assert_size(polygons, 4)  # 2 edge ribbons + 1 convex bridge + 1 concave bridge
	assert_lt(PolygonSdf.union_signed_distance(Vector2(0.3, 0.3), polygons), 0.0)


## The same joint WITHOUT eligibility (a dashed partner) gets no bridge at all -- just the two edges'
## own ribbons (one per dash run for the dashed one), matching `_joint_cap_overrides`'s own "nothing
## else is going to fill the gap, so don't flush the cap either" rule. Verified by exact polygon
## count: e1's one ribbon + e2's own dash-run count, with NO extra bridge polygon on top.
func test_dashed_partner_at_a_joint_gets_no_bridge_polygon() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(-4, 0))
	var v2 := doc.vertices.add(Vector2i(0, 0))
	var v3 := doc.vertices.add(Vector2i(0, -4))
	var e1 := doc.edges.add(v1, v2, layer, Color.WHITE, 2)
	var e2 := doc.edges.add(v2, v3, layer, Color.WHITE, 2)
	doc.edges.get_edge(e2).dash_length = 1.0
	doc.edges.get_edge(e2).dash_gap = 0.5
	var dash_segs := DashSplitter.split(PackedVector2Array([Vector2(0, 0), Vector2(0, -4)]), 1.0, 0.5).size()
	assert_gt(dash_segs, 1)  # sanity: this really is a multi-dash case
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1 + dash_segs)  # e1's one ribbon + e2's dash runs, no bridge


func test_face_gradient_bakes_correct_color_at_a_known_interior_pixel() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	var fg := FaceGradient.new()
	fg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	fg.p0 = Vector2(0, 5)
	fg.p1 = Vector2(10, 5)
	doc.faces.set_gradient(fid, fg)
	var built := StrokeBoundarySampler.build(doc)
	var img := PolygonSdf.bake_color(built["polygons"], built["colors"], 10, 10, 1.0, [], [], built["paint"])
	var near_start := img.get_pixel(0, 5)  # world (0.5,5.5) -> t=0.05, mostly red
	assert_gt(near_start.r, 0.9)
	assert_lt(near_start.b, 0.1)
	var near_end := img.get_pixel(9, 5)  # world (9.5,5.5) -> t=0.95, mostly blue
	assert_gt(near_end.b, 0.9)
	assert_lt(near_end.r, 0.1)
	var mid := img.get_pixel(4, 5)  # world (4.5,5.5) -> t=0.45, a real red/blue blend
	assert_gt(mid.r, 0.0)
	assert_gt(mid.b, 0.0)


## Same bug class as `EdgeGradientMath`'s own cross_track_t coverage, exercised end-to-end through
## the real sampler+bake pipeline: a bowed (curved) standalone edge's gradient must band ACROSS its
## width everywhere along the bend, never smear along its length.
func test_curved_bowed_edge_gradient_follows_the_bend_not_a_single_axis() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.WHITE, 2)
	var e := doc.edges.get_edge(eid)
	e.cap = StrokeRibbon.Cap.BUTT
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -3)  # bows the whole edge upward
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.WHITE), FaceGradient.Stop.new(1.0, Color.BLACK)]
	doc.edges.set_gradient(eid, eg)
	var built := StrokeBoundarySampler.build(doc)
	var paint: Array[Callable] = built["paint"]
	assert_true(paint[0].is_valid())
	# Two points at the SAME cross-track offset (0 -> exactly on the centerline) but at very
	# different positions along the bend must read the exact same (middle-stop) color.
	var base := e.sample(Vector2(0, 0), Vector2(10, 0), 12)
	var early := base[2]
	var late := base[9]
	var c_early: Color = paint[0].call(early)
	var c_late: Color = paint[0].call(late)
	var diff := absf(c_early.r - c_late.r) + absf(c_early.g - c_late.g) + absf(c_early.b - c_late.b)
	assert_lt(diff, 0.01)


func test_round_cap_gradient_stroke_matches_cap_gradient_colors_at_the_tip() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, layer, Color.WHITE, 2)
	doc.edges.get_edge(eid).cap = StrokeRibbon.Cap.ROUND
	var eg := EdgeGradient.new()
	eg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	doc.edges.set_gradient(eid, eg)
	var built := StrokeBoundarySampler.build(doc)
	var paint: Array[Callable] = built["paint"]
	var tip := Vector2(11, 0)  # past the end endpoint (10,0), along its own outward tangent (1,0)
	var got: Color = paint[0].call(tip)
	var expected := EdgeGradientMath.cap_gradient_colors(PackedVector2Array([tip]), eg, Vector2(10, 0), Vector2(1, 0), 2.0)[0]
	assert_eq(got, expected)


## Z-order: a face's own boundary stroke (drawn as part of the SAME shape, right after its fill in
## paint order) wins over that face's flat fill at any point actually on the outline.
func test_face_boundary_stroke_overlaps_and_wins_over_its_own_faces_fill_along_the_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	doc.edges.add(v1, v2, layer, Color.BLACK, 2)
	doc.edges.add(v2, v3, layer, Color.BLACK, 2)
	doc.edges.add(v3, v4, layer, Color.BLACK, 2)
	doc.edges.add(v4, v1, layer, Color.BLACK, 2)
	var built := StrokeBoundarySampler.build(doc)
	var img := PolygonSdf.bake_color(built["polygons"], built["colors"], 10, 10, 1.0)
	assert_eq(img.get_pixel(0, 5), Color.BLACK)  # right on the left boundary edge
	assert_eq(img.get_pixel(5, 5), Color.WHITE)  # deep interior, untouched by any stroke


## `hidden` now excludes a shape from the bake too (2026-08-17, flipping the old "editor-only"
## standing decision -- see CLAUDE.md "Per-shape hide"); `outline_hidden` stays a separate,
## narrower draw-only toggle (fill/shape still bakes, only the on-canvas stroke preview is
## suppressed) and is untouched by this change.
func test_hidden_edge_excluded_but_outline_hidden_edge_still_bakes() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(0, 10))
	var v4 := doc.vertices.add(Vector2i(10, 10))
	var e1 := doc.edges.add(v1, v2, layer, Color.RED, 1)
	var e2 := doc.edges.add(v3, v4, layer, Color.RED, 1)
	doc.edges.get_edge(e1).hidden = true
	doc.edges.get_edge(e2).outline_hidden = true
	var built := StrokeBoundarySampler.build(doc)
	assert_size(built["polygons"], 1)


## `offset` must translate a gradient face's own axis in lockstep with its polygon -- a real bug
## otherwise (the axis silently detached from the shape it's meant to paint).
func test_gradient_axis_and_polygon_stay_aligned_after_translation() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var v3 := doc.vertices.add(Vector2i(10, 10))
	var v4 := doc.vertices.add(Vector2i(0, 10))
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), layer, Color.WHITE)
	var fg := FaceGradient.new()
	fg.stops = [FaceGradient.Stop.new(0.0, Color.RED), FaceGradient.Stop.new(1.0, Color.BLUE)]
	fg.p0 = Vector2(0, 5)
	fg.p1 = Vector2(10, 5)
	doc.faces.set_gradient(fid, fg)
	var offset := Vector2(-3, -7)
	var built := StrokeBoundarySampler.build(doc, offset)
	var paint: Array[Callable] = built["paint"]
	# world point (0,5)+offset should read the same as the untranslated gradient sampled at (0,5).
	var got: Color = paint[0].call(Vector2(0, 5) + offset)
	var expected := fg.to_gradient().sample(fg.axis_t(Vector2(0, 5)))
	assert_eq(got, expected)
