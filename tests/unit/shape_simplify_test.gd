extends "res://tests/framework/test_case.gd"
## ShapeSimplify -- the grid kind's vertex-count reduction. Covers the plan/apply split (plan is
## pure), the in-place rewrite contract (a survivor keeps its vertex id, the face keeps its
## identity), the pinning rules that make vertex deletion safe, the self-crossing guard, and the
## eligibility/refusal predicate. The reducer itself is pinned by curve_reduce_test.gd.
## See .claude/docs/SIMPLIFY.md.


# --- helpers -------------------------------------------------------------------

## A closed many-sided polygon approximating a circle, minted straight -- the canonical
## over-anchored shape Simplify exists for. Returns the face id.
func _polygon(doc: AssetDocument, layer: int, center: Vector2, radius: float, n: int) -> int:
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(doc.vertices.add(center + Vector2(cos(a), sin(a)) * radius))
	for i in n:
		doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _circle_doc(n: int = 48) -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := _polygon(doc, layer, Vector2(0, 0), 10.0, n)
	return {"doc": doc, "layer": layer, "fid": fid}


func _ids(doc: AssetDocument) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		out.append(fid)
	return out


# --- tolerance mapping ---------------------------------------------------------

func test_strength_maps_onto_the_tolerance_span_at_both_ends() -> void:
	assert_lt(absf(ShapeSimplify.tolerance_for(0.0) - ShapeSimplify.MIN_TOL), 0.0001)
	assert_lt(absf(ShapeSimplify.tolerance_for(100.0) - ShapeSimplify.MAX_TOL), 0.0001)
	# Log-mapped, so the midpoint is the geometric mean, not the arithmetic one.
	var mid := ShapeSimplify.tolerance_for(50.0)
	assert_lt(absf(mid - sqrt(ShapeSimplify.MIN_TOL * ShapeSimplify.MAX_TOL)), 0.0001)


func test_strength_is_clamped_outside_zero_to_hundred() -> void:
	assert_eq(ShapeSimplify.tolerance_for(-50.0), ShapeSimplify.tolerance_for(0.0))
	assert_eq(ShapeSimplify.tolerance_for(500.0), ShapeSimplify.tolerance_for(100.0))


# --- plan() is pure ------------------------------------------------------------

func test_plan_never_mutates_the_document() -> void:
	var d := _circle_doc()
	var doc: AssetDocument = d["doc"]
	var before := JSON.stringify(doc.to_json())
	var p := ShapeSimplify.plan(doc, [int(d["fid"])], 60.0)
	assert_true(bool(p["changed"]))
	assert_eq(JSON.stringify(doc.to_json()), before)


func test_plan_refuses_an_empty_selection() -> void:
	var d := _circle_doc()
	var p := ShapeSimplify.plan(d["doc"], [] as Array[int], 50.0)
	assert_ne(String(p["refusal"]), "")
	assert_false(bool(p["changed"]))


# --- the reduction itself ------------------------------------------------------

func test_a_dense_polygon_loses_most_of_its_vertices() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var p := ShapeSimplify.plan(doc, [int(d["fid"])], 60.0)
	assert_true(bool(p["changed"]))
	assert_eq(int(p["before"]), 48)
	assert_lt(int(p["after"]), 9)
	assert_gt(int(p["after"]), 2)


## "after" is 0 on a plan that changed nothing (the face never enters "faces"), so compare the
## effective surviving count instead of the raw counter.
func test_higher_strength_removes_at_least_as_much() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var low := ShapeSimplify.plan(doc, [int(d["fid"])], 20.0)
	var high := ShapeSimplify.plan(doc, [int(d["fid"])], 90.0)
	assert_lt(_surviving(high, 48), _surviving(low, 48) + 1)


func _surviving(p: Dictionary, n: int) -> int:
	return int(p["after"]) if bool(p["changed"]) else n


## A face past the old 2000-anchor cap is simplified, not skipped: a faithful SVG conversion leaves a
## dense traced path for the user to reduce here (2026-09-26).
func test_a_face_over_two_thousand_anchors_is_simplified() -> void:
	var doc := AssetDocument.new()
	var fid := _polygon(doc, doc.layers.order()[0], Vector2.ZERO, 400.0, 2100)
	var p := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0, null, false)
	assert_eq(int(p["skipped_large"]), 0)
	assert_true(bool(p["changed"]))
	assert_lt(int(p["after"]), 100)


## The whole point of the feature: the deleted anchors' detail moves into the surviving edges'
## curves, so a round shape stays round rather than becoming a coarse polygon.
func test_the_result_is_curved_not_a_coarse_polygon() -> void:
	var d := _circle_doc(48)
	var p := ShapeSimplify.plan(d["doc"], [int(d["fid"])], 60.0)
	assert_gt(int(p["curved"]), 0)


func test_an_already_minimal_shape_never_enters_the_plan() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var p := ShapeSimplify.plan(doc, [fid], 90.0)
	assert_false(bool(p["changed"]))
	assert_empty(p["faces"])


func test_the_result_stays_a_simple_ring() -> void:
	var d := _circle_doc(48)
	var p := ShapeSimplify.plan(d["doc"], [int(d["fid"])], 100.0)
	for entry in (p["faces"] as Array):
		assert_true(RingRefit.is_simple_ring(entry["ring"]))


# --- apply(): the in-place contract --------------------------------------------

func test_apply_keeps_the_face_id_and_every_survivor_vertex_id() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var old_loop := doc.faces.get_face(fid).loop.duplicate()
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	var keep: PackedInt32Array = (p["faces"] as Array)[0]["keep"]
	ShapeSimplify.apply(doc, p)

	var f := doc.faces.get_face(fid)
	assert_not_null(f)  # same face id, not a minted replacement
	assert_eq(f.loop.size(), keep.size())
	for i in keep.size():
		assert_eq(int(f.loop[i]), int(old_loop[int(keep[i])]))


func test_a_survivor_vertex_never_moves() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var old_loop := doc.faces.get_face(fid).loop.duplicate()
	var was: Dictionary[int, Vector2] = {}
	for vid in old_loop:
		was[int(vid)] = doc.vertices.get_pos(int(vid))
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	ShapeSimplify.apply(doc, p)
	for vid in doc.faces.get_face(fid).loop:
		assert_eq(doc.vertices.get_pos(int(vid)), was[int(vid)])


func test_apply_preserves_name_side_tags_fill_and_layer() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var f := doc.faces.get_face(fid)
	f.name = "Helmet"
	f.side = "left"
	f.side_v = "top"
	var layer := f.layer
	var fill := f.fill
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	ShapeSimplify.apply(doc, p)
	var after := doc.faces.get_face(fid)
	assert_eq(after.name, "Helmet")
	assert_eq(after.side, "left")
	assert_eq(after.side_v, "top")
	assert_eq(after.layer, layer)
	assert_eq(after.fill, fill)


func test_apply_leaves_no_orphan_vertices_or_edges() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	var res := ShapeSimplify.apply(doc, p)
	assert_gt(int(res["dropped"]), 0)

	var loop := doc.faces.get_face(fid).loop
	# Every vertex still in the store is on the loop, and every edge joins two loop neighbours.
	assert_eq(doc.vertices.size(), loop.size())
	for vid in doc.vertices.ids():
		assert_true(loop.has(int(vid)))
	assert_eq(doc.edges.ids().size(), loop.size())


func test_every_new_side_has_exactly_one_edge() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	ShapeSimplify.apply(doc, ShapeSimplify.plan(doc, [fid], 60.0))
	var loop := doc.faces.get_face(fid).loop
	for i in loop.size():
		var j := (i + 1) % loop.size()
		assert_ne(doc.edges.find_between(int(loop[i]), int(loop[j])), -1)


## The committed geometry must be the geometry the ghost drew -- the plan/apply contract.
func test_the_committed_boundary_matches_the_planned_ring() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	var planned_area := absf(TopologyOps.signed_area((p["faces"] as Array)[0]["ring"]))
	ShapeSimplify.apply(doc, p)
	var actual := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var actual_area := absf(TopologyOps.signed_area(actual))
	assert_lt(absf(actual_area - planned_area) / planned_area, 0.02)


## Area is the cheapest proxy for "the form did not change too much", which is the whole request.
func test_the_form_survives_the_reduction() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var before := absf(TopologyOps.signed_area(
		FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))))
	ShapeSimplify.apply(doc, ShapeSimplify.plan(doc, [fid], 60.0))
	var after := absf(TopologyOps.signed_area(
		FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))))
	assert_lt(absf(after - before) / before, 0.05)


func test_apply_is_rejected_wholesale_when_a_face_changed_underneath_it() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	TopologyOps.dissolve_vertex(doc, int(doc.faces.get_face(fid).loop[0]))
	var loop_now := doc.faces.get_face(fid).loop.size()
	var res := ShapeSimplify.apply(doc, p)
	assert_empty(res["faces"])
	assert_eq(doc.faces.get_face(fid).loop.size(), loop_now)


# --- pinning -------------------------------------------------------------------

## A vertex shared with a second face must survive, or simplifying one shape would tear its welded
## neighbour open.
func test_a_vertex_shared_with_another_face_is_pinned() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var loop := doc.faces.get_face(fid).loop
	var shared := int(loop[5])
	# A second face reusing that one vertex.
	var a := doc.vertices.add(Vector2(40, 40))
	var b := doc.vertices.add(Vector2(50, 40))
	var other := PackedInt32Array([shared, a, b])
	doc.edges.add(shared, a, 0)
	doc.edges.add(a, b, 0)
	doc.edges.add(b, shared, 0)
	doc.faces.add(other, 0, Color.GREEN)

	var p := ShapeSimplify.plan(doc, [fid], 100.0)
	ShapeSimplify.apply(doc, p)
	assert_true(doc.faces.get_face(fid).loop.has(shared))
	assert_true(doc.vertices.has(shared))


func test_a_vertex_with_an_explicit_colour_is_pinned() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var tinted := int(doc.faces.get_face(fid).loop[7])
	doc.vertices.set_color(tinted, Color.CYAN)
	ShapeSimplify.apply(doc, ShapeSimplify.plan(doc, [fid], 100.0))
	assert_true(doc.faces.get_face(fid).loop.has(tinted))
	assert_true(doc.vertices.has_color(tinted))


func test_a_vertex_used_by_a_line_is_pinned() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var on_line := int(doc.faces.get_face(fid).loop[9])
	var far := doc.vertices.add(Vector2(80, 80))
	doc.edges.add(on_line, far, 0)
	doc.lines.add(PackedInt32Array([on_line, far]), 0)
	ShapeSimplify.apply(doc, ShapeSimplify.plan(doc, [fid], 100.0))
	assert_true(doc.faces.get_face(fid).loop.has(on_line))
	assert_true(doc.vertices.has(on_line))


# --- eligibility ---------------------------------------------------------------

func test_a_locked_layer_is_refused() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	doc.layers.set_locked(int(d["layer"]), true)
	assert_eq(ShapeSimplify.eligible_count(doc, [int(d["fid"])] as Array[int]), 0)


func test_a_triangle_is_already_minimal() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := _polygon(doc, layer, Vector2(0, 0), 5.0, 3)
	assert_eq(ShapeSimplify.eligible_count(doc, [fid] as Array[int]), 0)


func test_an_svg_document_is_refused() -> void:
	var doc := AssetDocument.new()
	doc.kind = "svg"
	assert_eq(ShapeSimplify.eligible_count(doc, [1] as Array[int]), 0)
	assert_ne(String(ShapeSimplify.plan(doc, [1] as Array[int], 50.0)["refusal"]), "")


# --- the ghost -----------------------------------------------------------------

func test_the_plan_carries_one_ghost_ring_per_shape_and_hides_the_original() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	assert_size(p["rings"], 1)
	assert_size(p["colors"], 1)
	assert_true((p["hidden"] as PackedInt32Array).has(fid))
	assert_eq((p["colors"] as PackedColorArray)[0], doc.faces.get_face(fid).fill)


# --- a shape that simply has no slack is NOT a refusal ---------------------------
## Regression: RETRY_FRACTIONS only ever tightens, so a tolerance that removed nothing guarantees
## every later one removes nothing either. Falling through the whole ladder used to land on the
## `refused` counter regardless, which made the panel warn "would self-cross" about a plain square.

func test_a_shape_with_nothing_to_reduce_is_not_counted_as_refused() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 8, layer, Color.BLUE)
	var p := ShapeSimplify.plan(doc, [fid], 1.0)  # far too tight to touch a big square
	assert_false(bool(p["changed"]))
	assert_eq(int(p["refused"]), 0)
	assert_eq(int(p["blocked"]), 0)


## The pinned readout counts only shapes that actually made it into the plan -- otherwise a
## selection full of untouchable shapes reported a pin count for work it never did.
func test_pinned_is_only_counted_for_a_shape_that_enters_the_plan() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 8, layer, Color.BLUE)
	assert_eq(int(ShapeSimplify.plan(doc, [fid], 1.0)["pinned"]), 0)


# --- a welded neighbour's own edge is never hijacked -----------------------------
## Face A (va - x - vb - w) and face B (va - vb - z) share BOTH va and vb, and B already owns the
## straight va..vb edge. Dropping BOTH of A's own free vertices (x and w) would make va and vb
## adjacent in A, and `apply` resolves that new side through find_between -- which hands back B's
## edge, bowing it and deforming a shape that was never selected. With only ONE free vertex on each
## side of the pinned pair, `CurveReduce`'s forbidden-pair mechanism (see .claude/docs/SIMPLIFY.md)
## correctly finds nothing it can safely remove at all -- the richer fixture below is what shows the
## actual improvement: the REST of a shape still simplifies around a protected pair.

func _welded_pair(doc: AssetDocument, layer: int) -> Dictionary:
	var va := doc.vertices.add(Vector2(0, 0))
	var vb := doc.vertices.add(Vector2(10, 0))
	var x := doc.vertices.add(Vector2(5, 0.05))  # nearly collinear -- trivially droppable
	var w := doc.vertices.add(Vector2(5, -8))
	var z := doc.vertices.add(Vector2(5, 8))
	var fa := doc.faces.add(PackedInt32Array([va, x, vb, w]), layer, Color.RED)
	var fb := doc.faces.add(PackedInt32Array([va, vb, z]), layer, Color.BLUE)
	for pair: Array in [[va, x], [x, vb], [vb, w], [w, va], [va, vb], [vb, z], [z, va]]:
		doc.edges.add(int(pair[0]), int(pair[1]), layer)
	return {"fa": fa, "fb": fb, "shared": doc.edges.find_between(va, vb)}


## Removing EITHER x or w alone already makes va and vb directly adjacent (only one free vertex sits
## on each side of the pinned pair), so this exact shape has nothing it can safely give up.
func test_a_shape_with_only_one_buffer_vertex_per_side_is_untouched() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var d := _welded_pair(doc, layer)
	var p := ShapeSimplify.plan(doc, [int(d["fa"])], 60.0)
	assert_false(bool(p["changed"]))
	assert_eq(int(p["refused"]), 0)


## Four nearly-collinear "slack" vertices sit between va and the far corner on one side, one lone
## vertex `w` on the other -- richer than `_welded_pair`, so at least one buffer vertex can be
## dropped while another still survives to keep va and vb apart.
func _welded_pair_with_slack(doc: AssetDocument, layer: int) -> Dictionary:
	var va := doc.vertices.add(Vector2(0, 0))
	var p1 := doc.vertices.add(Vector2(2, 0.05))
	var p2 := doc.vertices.add(Vector2(4, 0.08))
	var p3 := doc.vertices.add(Vector2(6, 0.08))
	var p4 := doc.vertices.add(Vector2(8, 0.05))
	var vb := doc.vertices.add(Vector2(10, 0))
	var w := doc.vertices.add(Vector2(5, -8))
	var z := doc.vertices.add(Vector2(5, 8))
	var loop_a := PackedInt32Array([va, p1, p2, p3, p4, vb, w])
	var fa := doc.faces.add(loop_a, layer, Color.RED)
	var fb := doc.faces.add(PackedInt32Array([va, vb, z]), layer, Color.BLUE)
	var pairs: Array[Array] = [[va, p1], [p1, p2], [p2, p3], [p3, p4], [p4, vb], [vb, w], [w, va],
		[va, vb], [vb, z], [z, va]]
	for pair in pairs:
		doc.edges.add(int(pair[0]), int(pair[1]), layer)
	return {"fa": fa, "fb": fb, "va": va, "vb": vb, "shared": doc.edges.find_between(va, vb)}


func _adjacent_in_loop(loop: PackedInt32Array, a: int, b: int) -> bool:
	var m := loop.size()
	for i in m:
		var x := int(loop[i])
		var y := int(loop[(i + 1) % m])
		if (x == a and y == b) or (x == b and y == a):
			return true
	return false


func test_a_reduction_still_simplifies_around_a_welded_neighbours_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var d := _welded_pair_with_slack(doc, layer)
	var p := ShapeSimplify.plan(doc, [int(d["fa"])], 90.0)
	assert_true(bool(p["changed"]))
	assert_gt(int(p["blocked"]), 0)
	var entry: Dictionary = (p["faces"] as Array[Dictionary])[0]
	var keep: PackedInt32Array = entry["keep"]
	var loop_a := doc.faces.get_face(int(d["fa"])).loop
	var va_idx := loop_a.find(int(d["va"]))
	var vb_idx := loop_a.find(int(d["vb"]))
	assert_false(_adjacent_in_loop(keep, va_idx, vb_idx))


func test_the_neighbours_shared_edge_stays_straight_through_an_apply() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var d := _welded_pair_with_slack(doc, layer)
	var shared := int(d["shared"])
	var p := ShapeSimplify.plan(doc, [int(d["fa"])], 90.0)
	assert_true(bool(p["changed"]))
	ShapeSimplify.apply(doc, p)
	var e := doc.edges.get_edge(shared)
	assert_not_null(e)
	assert_eq(e.curve, EdgeData.CurveKind.STRAIGHT)
	assert_size(doc.faces.get_face(int(d["fb"])).loop, 3)


# --- plan_tol / eligible_anchor_total (Fit Canvas drives Simplify by an absolute tolerance) ---

func test_plan_tol_agrees_with_plan_at_the_same_tolerance() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var ids := _ids(doc)
	var a := ShapeSimplify.plan(doc, ids, 60.0)
	var b := ShapeSimplify.plan_tol(doc, ids, ShapeSimplify.tolerance_for(60.0), 60.0)
	assert_eq(int(a["after"]), int(b["after"]))
	assert_eq(float(a["tolerance"]), float(b["tolerance"]))
	assert_eq(bool(a["changed"]), bool(b["changed"]))


func test_plan_tol_accepts_a_tolerance_the_strength_map_cannot_express() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var p := ShapeSimplify.plan_tol(doc, _ids(doc), ShapeSimplify.MAX_TOL * 3.0)
	assert_true(bool(p["changed"]))
	assert_eq(float(p["strength"]), -1.0)


func test_eligible_anchor_total_counts_only_simplifiable_loops() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var layer: int = d["layer"]
	_polygon(doc, layer, Vector2(40, 0), 3.0, 3)  # a triangle is already minimal
	assert_eq(ShapeSimplify.eligible_anchor_total(doc, _ids(doc)), 48)
	assert_eq(ShapeSimplify.eligible_anchor_total(null, _ids(doc)), 0)


# --- Cache: a warm plan() replays the same build() instead of re-reducing -------

func test_a_cached_plan_agrees_with_an_uncached_plan_at_several_strengths() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var cache := ShapeSimplify.Cache.new()
	for strength in [20.0, 60.0, 90.0]:
		var cold := ShapeSimplify.plan(doc, [fid], strength)
		var warm := ShapeSimplify.plan(doc, [fid], strength, cache)
		assert_eq(int(cold["after"]), int(warm["after"]))
		assert_eq(bool(cold["changed"]), bool(warm["changed"]))


func test_a_cache_hit_does_not_change_the_result_across_repeated_ticks() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var cache := ShapeSimplify.Cache.new()
	var first := ShapeSimplify.plan(doc, [fid], 60.0, cache)
	var second := ShapeSimplify.plan(doc, [fid], 60.0, cache)
	assert_eq(int(first["after"]), int(second["after"]))


func test_a_cache_rebuilds_after_the_geometry_changes() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var cache := ShapeSimplify.Cache.new()
	var before := ShapeSimplify.plan(doc, [fid], 60.0, cache)
	var vid := int(doc.faces.get_face(fid).loop[0])
	doc.vertices.set_pos(vid, doc.vertices.get_pos(vid) + Vector2(3.0, 3.0))
	var after := ShapeSimplify.plan(doc, [fid], 60.0, cache)
	# Not asserting a specific relationship (a moved vertex can go either way) -- only that the cache
	# actually re-ran rather than silently replaying stale geometry.
	assert_true(bool(after["changed"]))


# --- the ghost carries triangulated rings, ring ids, outlines and survivor dots -

func test_the_ghost_carries_indices_ring_fids_outlines_and_dots() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid], 60.0)
	assert_size(p["indices"], 1)
	assert_size(p["ring_fids"], 1)
	assert_eq(int((p["ring_fids"] as PackedInt32Array)[0]), fid)
	assert_not_empty(p["outlines"])
	var dots_smooth: PackedVector2Array = p["dots_smooth"]
	var dots_corner: PackedVector2Array = p["dots_corner"]
	assert_eq(dots_smooth.size() + dots_corner.size(), int(p["after"]))


func test_corners_counter_matches_the_ghosts_corner_dots() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var ids := PackedInt32Array()
	var corners_pos: Array[Vector2] = [Vector2(0, 0), Vector2(20, 0), Vector2(20, 20), Vector2(0, 20)]
	for c in 4:
		var a: Vector2 = corners_pos[c]
		var b: Vector2 = corners_pos[(c + 1) % 4]
		for k in 5:
			ids.append(doc.vertices.add(a.lerp(b, float(k) / 5.0)))
	for i in ids.size():
		doc.edges.add(int(ids[i]), int(ids[(i + 1) % ids.size()]), layer)
	var fid := doc.faces.add(ids, layer, Color.GREEN)
	var p := ShapeSimplify.plan(doc, [fid], 90.0)
	assert_true(bool(p["changed"]))
	assert_eq(int(p["corners"]), 4)
	assert_eq((p["dots_corner"] as PackedVector2Array).size(), 4)


# --- ghost cost: Apply/FitCanvas skip it ----------------------------------------------------------

func test_plan_without_ghost_leaves_every_ghost_array_empty() -> void:
	var d := _circle_doc(48)
	var p := ShapeSimplify.plan(d["doc"], [int(d["fid"])], 60.0, null, false)
	assert_true(bool(p["changed"]))
	assert_empty(p["rings"])
	assert_empty(p["outlines"])
	assert_empty(p["hidden"])
	assert_eq(p["faces"].size(), 1)  # the commit data itself is untouched


## Every planned entry carries the triangle list its own simple-ring check computed, so the ghost
## never ear-clips the same ring a second time.
func test_each_planned_face_carries_its_own_triangulation() -> void:
	var d := _circle_doc(48)
	var p := ShapeSimplify.plan(d["doc"], [int(d["fid"])], 60.0)
	var entry: Dictionary = (p["faces"] as Array)[0]
	assert_false((entry["indices"] as PackedInt32Array).is_empty())
	assert_eq((p["indices"] as Array)[0], entry["indices"])


# --- strength is a drift in EXPORT PIXELS: scales with px_per_cell ---------------------------------

func test_tolerance_scales_inversely_with_px_per_cell() -> void:
	var at_ref := ShapeSimplify.tolerance_for(60.0)
	assert_lt(absf(ShapeSimplify.tolerance_for(60.0, 16.0) - at_ref), 0.000001)
	assert_lt(absf(ShapeSimplify.tolerance_for(60.0, 1.0) - at_ref * 16.0), 0.0001)
	assert_lt(absf(ShapeSimplify.tolerance_for(60.0, 32.0) - at_ref * 0.5), 0.0001)


## The scale_grid_up / SvgToGrid bargain -- coordinates ×16, px_per_cell ÷16 draws and bakes the same
## art -- must simplify the same too. In plain cells a ×16 converted asset got 1/16 of the effect
## (maga5_grid at 60% dropped ~10% of its vertices, 2026-09-23).
func test_a_scaled_up_copy_simplifies_exactly_like_its_original() -> void:
	var small := AssetDocument.new()
	small.px_per_cell = 16
	var fs := _polygon(small, small.layers.order()[0], Vector2(0, 0), 10.0, 48)
	var big := AssetDocument.new()
	big.px_per_cell = 1
	var fb := _polygon(big, big.layers.order()[0], Vector2(0, 0), 160.0, 48)
	for strength in [20.0, 40.0, 60.0]:
		var ps := ShapeSimplify.plan(small, [fs], strength)
		var pb := ShapeSimplify.plan(big, [fb], strength)
		assert_eq(_surviving(pb, 48), _surviving(ps, 48))


## A cached build is only reused while it reaches the document's own 100% tolerance -- dropping
## px_per_cell raises that cap, so the next plan must rebuild rather than replay a too-short one.
func test_the_cache_rebuilds_when_px_per_cell_raises_the_tolerance_cap() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	var fid := _polygon(doc, doc.layers.order()[0], Vector2(0, 0), 160.0, 96)
	var cache := ShapeSimplify.Cache.new()
	ShapeSimplify.plan(doc, [fid], 100.0, cache)
	doc.px_per_cell = 1
	var warm := ShapeSimplify.plan(doc, [fid], 100.0, cache)
	var cold := ShapeSimplify.plan(doc, [fid], 100.0)
	assert_eq(_surviving(warm, 96), _surviving(cold, 96))


# --- flush seams between faces that share positions, not vertex ids -----------------------

func test_seam_positions_are_those_two_faces_share() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := PackedInt32Array()
	for p in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)]:
		a.append(doc.vertices.add(p))
	doc.faces.add(a, layer, Color.RED)
	var b := PackedInt32Array()
	for p in [Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)]:  # fresh ids at two of a's positions
		b.append(doc.vertices.add(p))
	doc.faces.add(b, layer, Color.RED)
	var seams := ShapeSimplify.seam_positions(doc, true)
	assert_eq(seams.size(), 2)
	assert_true(seams.has(Vector2(1, 0)))
	assert_true(seams.has(Vector2(1, 1)))


## Regression (2026-09-25 review): two pieces of an old compound meeting along a cut SHORTER than the tolerance --
## the cut's corner is cheap to drop, and dropped on one piece only the cut opened a sliver gap. Coincident seam
## vertices are pinned. (Compounds stay valid; new holes are rings, so only an old file or Split makes one.)
func test_simplify_never_drops_one_side_of_a_short_seam() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var big := _poly_face(doc, layer, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(5, 10),
		Vector2(5, 9.8), Vector2(0, 9.8)])
	var cap := _poly_face(doc, layer, [Vector2(0, 9.8), Vector2(5, 9.8), Vector2(5, 10), Vector2(0, 10)])
	doc.faces.get_face(cap).part_of = big
	var pieces: Array[int] = [big, cap]
	var before := _shared_positions(doc, big, cap)
	assert_gt(before, 0)
	ShapeSimplify.apply(doc, ShapeSimplify.plan_tol(doc, pieces, 0.5, -1.0, null, false))
	assert_eq(_shared_positions(doc, big, cap), before)


func _poly_face(doc: AssetDocument, layer: int, pts: Array[Vector2]) -> int:
	var ids := PackedInt32Array()
	for pt in pts:
		ids.append(doc.vertices.add(pt))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.BLUE)


func _shared_positions(doc: AssetDocument, a: int, b: int) -> int:
	var pa := {}
	for v in doc.faces.get_face(a).loop:
		pa[doc.vertices.get_pos(int(v))] = true
	var n := 0
	for v in doc.faces.get_face(b).loop:
		if pa.has(doc.vertices.get_pos(int(v))):
			n += 1
	return n


# --- a seam only exists between faces that are DRAWN alike ---------------------------------------

## A bare face over `points`, fresh vertex ids, no edges (a side with no edge reads straight).
func _loop_face(doc: AssetDocument, layer: int, points: Array[Vector2]) -> int:
	var ids := PackedInt32Array()
	for p in points:
		ids.append(doc.vertices.add(p))
	return doc.faces.add(ids, layer, Color.GREEN)


## Regression (2026-10-01, maga5.5 f377): a shape drawn exactly over a HIDDEN face's vertices was pinned at
## all 32 of them -- the seam census counted faces nothing draws -- so Simplify answered "no-op" at every
## strength, 100% included. A hidden face is neither drawn nor baked, so no crack can open against it.
func test_a_hidden_twin_does_not_pin_a_visible_shape() -> void:
	var doc := AssetDocument.new()
	var shown := _polygon(doc, doc.layers.order()[0], Vector2.ZERO, 10.0, 48)
	var twin := _polygon(doc, doc.layers.order()[0], Vector2.ZERO, 10.0, 48)  # fresh ids, same 48 positions
	doc.faces.get_face(twin).hidden = true
	var p := ShapeSimplify.plan(doc, [shown] as Array[int], 60.0)
	assert_true(bool(p["changed"]))
	assert_lt(int(p["after"]), 9)


func test_a_twin_on_a_hidden_layer_does_not_pin_a_visible_shape() -> void:
	var doc := AssetDocument.new()
	var shown := _polygon(doc, doc.layers.order()[0], Vector2.ZERO, 10.0, 48)
	var ref_layer := doc.layers.add("ref")
	_polygon(doc, ref_layer, Vector2.ZERO, 10.0, 48)
	doc.layers.set_visible(ref_layer, false)
	var p := ShapeSimplify.plan(doc, [shown] as Array[int], 60.0)
	assert_true(bool(p["changed"]))
	assert_lt(int(p["after"]), 9)


## The control: a DRAWN twin on the same positions is a real flush seam, so every vertex stays.
func test_a_visible_twin_still_pins_a_shape() -> void:
	var doc := AssetDocument.new()
	var shown := _polygon(doc, doc.layers.order()[0], Vector2.ZERO, 10.0, 48)
	_polygon(doc, doc.layers.order()[0], Vector2.ZERO, 10.0, 48)
	var p := ShapeSimplify.plan(doc, [shown] as Array[int], 100.0)
	assert_false(bool(p["changed"]))


## f377 in miniature: a hidden twin on every vertex frees them, but the two vertices a VISIBLE neighbour
## touches stay pinned.
func test_a_visible_neighbour_still_pins_beside_a_hidden_twin() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var shown := _polygon(doc, layer, Vector2.ZERO, 10.0, 48)
	var twin := _polygon(doc, layer, Vector2.ZERO, 10.0, 48)
	doc.faces.get_face(twin).hidden = true
	var loop := doc.faces.get_face(shown).loop
	var pa := doc.vertices.get_pos(int(loop[10]))
	var pb := doc.vertices.get_pos(int(loop[11]))
	_loop_face(doc, layer, [pa, pb, (pa + pb) * 0.7] as Array[Vector2])
	var p := ShapeSimplify.plan(doc, [shown] as Array[int], 100.0)
	assert_true(bool(p["changed"]))
	if not bool(p["changed"]):
		return
	var kept: Dictionary[Vector2, bool] = {}
	for i in (p["faces"][0]["keep"] as PackedInt32Array):
		kept[doc.vertices.get_pos(int(loop[int(i)]))] = true
	assert_true(kept.has(pa))
	assert_true(kept.has(pb))
	assert_lt(kept.size(), 12)


## Hidden shapes are simplified too (a whole-asset run covers every face), and un-hiding a compound's
## pieces later must not show a crack: hidden faces still pin EACH OTHER.
func test_hidden_twins_still_pin_each_other() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := _polygon(doc, layer, Vector2.ZERO, 10.0, 48)
	var b := _polygon(doc, layer, Vector2.ZERO, 10.0, 48)
	doc.faces.get_face(a).hidden = true
	doc.faces.get_face(b).hidden = true
	var p := ShapeSimplify.plan(doc, [a, b] as Array[int], 100.0)
	assert_false(bool(p["changed"]))


## The census is per visibility class: drawn faces share positions only with drawn faces, hidden ones only
## with hidden ones (a hidden face, or a face on a hidden layer, is "not drawn").
func test_seam_positions_are_counted_per_visibility_class() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var ref_layer := doc.layers.add("ref")
	doc.layers.set_visible(ref_layer, false)
	_loop_face(doc, layer, [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1)] as Array[Vector2])
	_loop_face(doc, layer, [Vector2(1, 0), Vector2(2, 0), Vector2(1, 1)] as Array[Vector2])  # drawn: (1,0) (1,1)
	var hidden := _loop_face(doc, layer, [Vector2(1, 0), Vector2(5, 5), Vector2(6, 5)] as Array[Vector2])
	doc.faces.get_face(hidden).hidden = true  # alone among the hidden: touches only drawn ones at (1,0)
	assert_eq(ShapeSimplify.seam_positions(doc, true).keys(), [Vector2(1, 0), Vector2(1, 1)])
	assert_true(ShapeSimplify.seam_positions(doc, false).is_empty())
	_loop_face(doc, ref_layer, [Vector2(5, 5), Vector2(9, 9), Vector2(9, 5)] as Array[Vector2])  # hidden layer
	var not_drawn := ShapeSimplify.seam_positions(doc, false)
	assert_eq(not_drawn.keys(), [Vector2(5, 5)])


# --- a holed face: every ring is reduced on its own (HOLES.md) ----------------------------------

## A closed ring of `n` points on a circle, minted straight with its edges, NOT a face. Returns the vertex ids.
func _ring(doc: AssetDocument, layer: int, center: Vector2, radius: float, n: int) -> PackedInt32Array:
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(doc.vertices.add(center + Vector2(cos(a), sin(a)) * radius))
	for i in n:
		doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	return ids


## One face: a 40-point disc of radius 10 with a 30-point hole of radius 4 at the centre.
func _holed_doc(outer_n: int = 40, hole_n: int = 30) -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var outer := _ring(doc, layer, Vector2.ZERO, 10.0, outer_n)
	var hole := _ring(doc, layer, Vector2.ZERO, 4.0, hole_n)
	var fid := doc.faces.add(outer, layer, Color.RED)
	var holes: Array[PackedInt32Array] = [hole]
	doc.faces.set_holes(fid, holes)
	return {"doc": doc, "layer": layer, "fid": fid, "outer": outer, "hole": hole}


func _slots(p: Dictionary) -> Array[int]:
	var out: Array[int] = []
	for entry: Dictionary in p["faces"]:
		out.append(int(entry["slot"]))
	return out


func test_a_holed_face_is_eligible() -> void:
	var d := _holed_doc()
	assert_eq(ShapeSimplify.eligible_count(d["doc"], [int(d["fid"])] as Array[int]), 1)
	assert_eq(ShapeSimplify.refusal(d["doc"], [int(d["fid"])] as Array[int]), "")
	assert_eq(ShapeSimplify.eligible_anchor_total(d["doc"], [int(d["fid"])] as Array[int]), 70)


## A face whose OUTER is minimal but whose hole is dense still has something to spare.
func test_a_holed_face_with_a_minimal_outer_and_a_dense_hole_is_eligible() -> void:
	var d := _holed_doc(3, 30)
	assert_eq(ShapeSimplify.eligible_count(d["doc"], [int(d["fid"])] as Array[int]), 1)


func test_both_rings_of_a_holed_face_shrink() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0)
	assert_true(bool(p["changed"]))
	assert_eq(int(p["shapes"]), 1)
	assert_eq(_slots(p), [0, 1] as Array[int])
	assert_eq(int(p["before"]), 70)
	assert_lt(int(p["after"]), 30)


func test_apply_keeps_the_face_its_hole_and_every_survivor_vertex_id() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var old_outer: PackedInt32Array = d["outer"]
	var old_hole: PackedInt32Array = d["hole"]
	var p := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0)
	ShapeSimplify.apply(doc, p)

	var f := doc.faces.get_face(fid)
	assert_not_null(f)
	assert_eq(f.holes.size(), 1)
	assert_lt(f.loop.size(), 40)
	assert_lt(f.holes[0].size(), 30)
	for vid in f.loop:
		assert_true(old_outer.has(int(vid)))
	for vid in f.holes[0]:
		assert_true(old_hole.has(int(vid)))
	# Nothing orphaned: every vertex left is on a ring, every edge joins two ring neighbours.
	assert_eq(doc.vertices.size(), f.loop.size() + f.holes[0].size())
	assert_eq(doc.edges.ids().size(), f.loop.size() + f.holes[0].size())


func test_the_simplified_hole_stays_inside_the_simplified_outer() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	ShapeSimplify.apply(doc, ShapeSimplify.plan(doc, [fid] as Array[int], 60.0))
	var f := doc.faces.get_face(fid)
	# The sides are curves: test against the sampled outer, not the straight chords between survivors.
	var outer := ShapeSimplify.ring_subpath(doc, f.loop).sample(0.25)
	for vid in f.holes[0]:
		assert_true(Geometry2D.is_point_in_polygon(doc.vertices.get_pos(int(vid)), outer))


func test_plan_of_a_holed_face_never_mutates_the_document() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var before := JSON.stringify(doc.to_json())
	ShapeSimplify.plan(doc, [int(d["fid"])] as Array[int], 100.0)
	assert_eq(JSON.stringify(doc.to_json()), before)


## apply re-checks each ring's length, so a plan built before the hole changed is rejected whole.
func test_apply_is_rejected_when_a_hole_changed_underneath_the_plan() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0)
	var hole: PackedInt32Array = doc.faces.get_face(fid).holes[0]
	doc.faces.set_ring(fid, 1, hole.slice(0, 20))
	var outer_before := doc.faces.get_face(fid).loop.duplicate()
	ShapeSimplify.apply(doc, p)
	assert_eq(doc.faces.get_face(fid).loop, outer_before)
	assert_eq(doc.faces.get_face(fid).holes[0].size(), 20)


## A hole ring lying exactly on another face's ring (fresh ids, same positions) is a seam: pinned whole.
func test_a_hole_ring_over_another_face_is_pinned() -> void:
	var d := _holed_doc(40, 12)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var plain := ShapeSimplify.plan_tol(doc, [fid] as Array[int], 0.5, -1.0, null, false)
	assert_true(1 in _slots(plain))
	# The cutter: a face over exactly the hole's 12 positions, ids of its own.
	var cutter := _ring(doc, d["layer"], Vector2.ZERO, 4.0, 12)
	doc.faces.add(cutter, d["layer"], Color.BLUE)
	var held := ShapeSimplify.plan_tol(doc, [fid] as Array[int], 0.5, -1.0, null, false)
	assert_false(1 in _slots(held))


## Regression guard for `_keep_rings_valid`: a hole hugging a bump of the outer that simplification flattens ends
## up poking out of it, so the plan must not hand back that pair of rings.
func test_a_hole_that_would_leave_the_simplified_outer_is_refused() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var pts: Array[Vector2] = [Vector2(0, 0), Vector2(5, -0.2), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]
	var outer := PackedInt32Array()
	for pt in pts:
		outer.append(doc.vertices.add(pt))
	for i in outer.size():
		doc.edges.add(outer[i], outer[(i + 1) % outer.size()], layer)
	var fid := doc.faces.add(outer, layer, Color.RED)
	# Control: the same outer alone loses the bump vertex at this tolerance.
	var control := ShapeSimplify.plan_tol(doc, [fid] as Array[int], 0.5, -1.0, null, false)
	assert_true(bool(control["changed"]))
	var hole := PackedInt32Array()
	for pt: Vector2 in [Vector2(4.5, -0.15), Vector2(5.5, -0.15), Vector2(5.5, 1.0), Vector2(4.5, 1.0)]:
		hole.append(doc.vertices.add(pt))
	for i in 4:
		doc.edges.add(hole[i], hole[(i + 1) % 4], layer)
	var holes: Array[PackedInt32Array] = [hole]
	doc.faces.set_holes(fid, holes)
	var p := ShapeSimplify.plan_tol(doc, [fid] as Array[int], 0.5, -1.0, null, false)
	assert_false(bool(p["changed"]))
	assert_eq(int(p["refused"]), 1)


func test_the_ghost_of_a_holed_face_covers_every_ring() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var p := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0)
	assert_eq((p["ring_fids"] as PackedInt32Array).size(), 1)
	assert_eq((p["outlines"] as Array).size(), 2)
	assert_eq((p["indices"] as Array).size(), 1)
	assert_gt(((p["indices"] as Array)[0] as PackedInt32Array).size(), 0)
	assert_eq((p["hidden"] as PackedInt32Array)[0], fid)


## The cache is keyed by (face, ring): a hole's reduction is replayed, never confused with the outer's.
func test_the_cache_serves_each_ring_of_a_holed_face_separately() -> void:
	var d := _holed_doc()
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var cache := ShapeSimplify.Cache.new()
	var cold := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0, cache)
	var warm := ShapeSimplify.plan(doc, [fid] as Array[int], 60.0, cache)
	assert_eq(_slots(warm), _slots(cold))
	assert_eq(int(warm["after"]), int(cold["after"]))
