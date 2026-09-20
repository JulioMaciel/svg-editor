extends "res://tests/framework/test_case.gd"
## ShapeSimplify -- the grid kind's vertex-count reduction. Covers the plan/apply split (plan is
## pure), the in-place rewrite contract (a survivor keeps its vertex id, the face keeps its
## identity), the pinning rules that make vertex deletion safe, the self-crossing guard, and the
## eligibility/refusal predicate. The reducer itself is pinned by anchor_reduce_test.gd.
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

func test_a_border_face_is_refused() -> void:
	var d := _circle_doc(48)
	var doc: AssetDocument = d["doc"]
	var fid := int(d["fid"])
	var bid := TopologyOps.add_border(doc, fid)
	assert_ne(bid, -1)
	assert_eq(ShapeSimplify.eligible_count(doc, [bid] as Array[int]), 0)
	var p := ShapeSimplify.plan(doc, [bid] as Array[int], 90.0)
	assert_ne(String(p["refusal"]), "")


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
