extends "res://tests/framework/test_case.gd"
## FocusOps: what each Focus Bench tab plans and applies (.claude/docs/FOCUS_BENCH.md). The bench previews by running
## plan + apply on a clone and commits by running the same pair live, so these tests check plan/apply parity and refusals.


func _square(doc: AssetDocument, a: Vector2, side: float, color: Color, layer: int = -1) -> int:
	var b := a + Vector2(side, side)
	var v1 := doc.vertices.add(a)
	var v2 := doc.vertices.add(Vector2(b.x, a.y))
	var v3 := doc.vertices.add(b)
	var v4 := doc.vertices.add(Vector2(a.x, b.y))
	return doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), doc.layers.order()[0] if layer == -1 else layer, color)


func _req(ops: Array[int], action: int = FocusOps.Action.NONE) -> Dictionary:
	var r := FocusOps.request()
	r["operands"] = ops
	r["action"] = action
	return r


func _clone(doc: AssetDocument) -> AssetDocument:
	var c := AssetDocument.new()
	var snap := doc.snapshot()
	snap["reference"] = {}
	c.restore(snap)
	return c


## Sum of every shape area.
func _total_area(doc: AssetDocument) -> float:
	var t := 0.0
	for r in FocusOrder.rows(doc):
		t += float(r["area"])
	return t


func test_a_non_grid_document_is_refused() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var p := FocusOps.plan(FocusOps.Tab.SIMPLIFY, doc, _req([] as Array[int]))
	assert_ne(p["refusal"], "")
	assert_ne(FocusOps.plan(FocusOps.Tab.SIMPLIFY, null, _req([] as Array[int]))["refusal"], "")


func test_no_operands_is_guidance_that_changes_nothing() -> void:
	var doc := AssetDocument.new()
	_square(doc, Vector2(0, 0), 2.0, Color.RED)
	for tab in [FocusOps.Tab.SELECT, FocusOps.Tab.SIMPLIFY, FocusOps.Tab.OUTLINE]:
		var p := FocusOps.plan(tab, doc, _req([] as Array[int]))
		assert_true(bool(p["guide"]), FocusOps.tag(tab))
		assert_false(bool(p["changed"]))


func test_move_to_an_existing_layer_changes_the_layer() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var top := doc.layers.add("Top")
	var req := _req([a] as Array[int], FocusOps.Action.MOVE)
	req["layer"] = top
	var p := FocusOps.plan(FocusOps.Tab.SELECT, doc, req)
	assert_eq(p["refusal"], "")
	assert_true(bool(p["changed"]))
	var out := FocusOps.apply(doc, p)
	assert_eq(doc.faces.get_face(a).layer, top)
	assert_eq(int(out["layer"]), top)


func test_move_to_the_layer_it_is_already_on_is_refused() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var req := _req([a] as Array[int], FocusOps.Action.MOVE)
	req["layer"] = doc.faces.get_face(a).layer
	assert_ne(FocusOps.plan(FocusOps.Tab.SELECT, doc, req)["refusal"], "")


func test_move_to_a_new_layer_and_a_new_sub_layer_mint_them() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var layers_before := doc.layers.order().size()
	var req := _req([a] as Array[int], FocusOps.Action.MOVE)
	req["layer"] = LayerTargets.NEW_LAYER
	FocusOps.apply(doc, FocusOps.plan(FocusOps.Tab.SELECT, doc, req))
	assert_eq(doc.layers.order().size(), layers_before + 1)
	var parent: int = doc.layers.order()[0]
	req["layer"] = LayerTargets.NEW_SUB_LAYER
	req["parent"] = parent
	var p := FocusOps.plan(FocusOps.Tab.SELECT, doc, req)
	assert_eq(p["refusal"], "")
	var out := FocusOps.apply(doc, p)
	assert_true(doc.layers.is_sub_layer(int(out["layer"])))
	assert_eq(doc.faces.get_face(a).layer, int(out["layer"]))


func test_a_new_sub_layer_needs_a_top_level_parent() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var req := _req([a] as Array[int], FocusOps.Action.MOVE)
	req["layer"] = LayerTargets.NEW_SUB_LAYER
	req["parent"] = 9999
	assert_ne(FocusOps.plan(FocusOps.Tab.SELECT, doc, req)["refusal"], "")


func test_remove_deletes_the_shapes_and_reports_them() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var b := _square(doc, Vector2(10, 0), 2.0, Color.RED)
	var p := FocusOps.plan(FocusOps.Tab.SELECT, doc, _req([a] as Array[int], FocusOps.Action.REMOVE))
	assert_eq(p["refusal"], "")
	var out := FocusOps.apply(doc, p)
	assert_false(doc.faces.has(a))
	assert_true(doc.faces.has(b))
	assert_eq(out["removed"], [a] as Array[int])


func test_a_refused_plan_applies_nothing() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var req := _req([a] as Array[int], FocusOps.Action.MOVE)
	req["layer"] = doc.faces.get_face(a).layer
	var p := FocusOps.plan(FocusOps.Tab.SELECT, doc, req)
	var n := doc.faces.size()
	var out := FocusOps.apply(doc, p)
	assert_eq(doc.faces.size(), n)
	assert_empty(out["removed"])


func test_plan_never_mutates_and_clone_apply_matches_live_apply() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	_square(doc, Vector2(10, 0), 2.0, Color.RED)
	var clone := _clone(doc)
	var req := _req([a] as Array[int], FocusOps.Action.REMOVE)
	var live_before := doc.faces.size()
	var p_live := FocusOps.plan(FocusOps.Tab.SELECT, doc, req)
	assert_eq(doc.faces.size(), live_before, "plan is pure")
	FocusOps.apply(clone, FocusOps.plan(FocusOps.Tab.SELECT, clone, req))
	FocusOps.apply(doc, p_live)
	assert_eq(clone.faces.size(), doc.faces.size())
	assert_eq(clone.faces.has(a), doc.faces.has(a))


func test_hull_needs_a_picked_target_and_then_plans() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var b := _square(doc, Vector2(6, 0), 2.0, Color.RED)
	var req := _req([a] as Array[int])
	var p := FocusOps.plan(FocusOps.Tab.HULL, doc, req)
	assert_true(bool(p["guide"]), "no target is guidance")
	req["target"] = b
	p = FocusOps.plan(FocusOps.Tab.HULL, doc, req)
	assert_eq(p["refusal"], "")
	assert_false(bool(p["guide"]))


func test_bridge_with_fewer_than_four_corners_is_guidance() -> void:
	var doc := AssetDocument.new()
	_square(doc, Vector2(0, 0), 2.0, Color.RED)
	var req := _req([] as Array[int])
	req["verts"] = [doc.vertices.ids()[0]] as Array[int]
	var p := FocusOps.plan(FocusOps.Tab.BRIDGE, doc, req)
	assert_true(bool(p["guide"]) or String(p["refusal"]) != "")
	assert_false(bool(p["changed"]))


## tol_px is export px: a bump 0.5 cells deep is 32 px at 64 px/cell, far over a 1 px drift -- it must survive.
func test_simplify_tolerance_is_export_px_not_cells() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 64
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p: Vector2 in [Vector2(0, 0), Vector2(2, -0.5), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		ids.append(doc.vertices.add(p))
	var a := doc.faces.add(ids, layer, Color.RED)
	var req := _req([a] as Array[int])
	req["tol_px"] = 1.0
	var p := FocusOps.plan(FocusOps.Tab.SIMPLIFY, doc, req)
	assert_false(bool(p["changed"]), "a 1 px drift (1/64 cell) keeps a 0.5-cell bump")


func test_simplify_converts_export_px_to_cells() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 4.0, Color.RED)
	var req := _req([a] as Array[int])
	req["tol_px"] = 0.05
	var p := FocusOps.plan(FocusOps.Tab.SIMPLIFY, doc, req)
	assert_eq(FocusOps.kind(FocusOps.Tab.SIMPLIFY), FocusOps.Kind.GHOST)
	assert_ne(p["refusal"], "", "a clean square has nothing to simplify")
	assert_false(bool(p["changed"]))


func test_subtract_without_a_cutter_is_guidance_and_with_one_cuts() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(2, -2), 4, layer, Color.BLUE)
	var req := _req([target] as Array[int])
	var p := FocusOps.plan(FocusOps.Tab.SUBTRACT, doc, req)
	assert_true(bool(p["guide"]) or String(p["refusal"]) != "")
	req["target"] = cutter
	p = FocusOps.plan(FocusOps.Tab.SUBTRACT, doc, req)
	assert_eq(p["refusal"], "")
	var area_before := _total_area(doc)
	FocusOps.apply(doc, p)
	assert_lt(_total_area(doc), area_before, "the target lost the overlap")


## The request's width is grid cells, stored as is: no px_per_cell division, whatever the asset's scale.
func test_outline_width_is_stored_in_cells_and_zero_removes() -> void:
	var doc := AssetDocument.new()
	doc.px_per_cell = 64
	var a := _square(doc, Vector2(0, 0), 4.0, Color.RED)
	var req := _req([a] as Array[int])
	assert_eq(req["width_cells"], 0.1, "the default request width")
	req["width_cells"] = 0.25
	req["color"] = Color.BLACK
	var p := FocusOps.plan(FocusOps.Tab.OUTLINE, doc, req)
	assert_eq(p["refusal"], "")
	assert_eq(int(p["kind"]), FocusOps.Kind.FIELDS)
	FocusOps.apply(doc, p)
	var f := doc.faces.get_face(a)
	assert_true(f.has_outline())
	assert_eq(f.outline_width, 0.25)
	req["width_cells"] = 0.0
	FocusOps.apply(doc, FocusOps.plan(FocusOps.Tab.OUTLINE, doc, req))
	assert_false(doc.faces.get_face(a).has_outline())


func test_component_masters_cannot_be_moved_or_removed() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	doc.faces.get_face(a).component_master = true
	var p := FocusOps.plan(FocusOps.Tab.SELECT, doc, _req([a] as Array[int], FocusOps.Action.REMOVE))
	assert_ne(p["refusal"], "")


func test_outline_that_changes_nothing_is_refused() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 4.0, Color.RED)
	var req := _req([a] as Array[int])
	req["width_cells"] = 0.0
	assert_ne(FocusOps.plan(FocusOps.Tab.OUTLINE, doc, req)["refusal"], "", "no outline to remove")
	req["width_cells"] = 4.0
	req["color"] = Color.BLACK
	FocusOps.apply(doc, FocusOps.plan(FocusOps.Tab.OUTLINE, doc, req))
	var again := FocusOps.plan(FocusOps.Tab.OUTLINE, doc, req)
	assert_ne(again["refusal"], "", "the same outline again")
	assert_false(bool(again["changed"]))
	req["color"] = Color.WHITE
	assert_eq(FocusOps.plan(FocusOps.Tab.OUTLINE, doc, req)["refusal"], "", "a new colour is a change")


func test_subtract_does_not_pull_the_cutter_into_the_step() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var cutter := TopologyOps.add_default_shape(doc, Vector2i(2, -2), 4, layer, Color.BLUE)
	var req := _req([target] as Array[int])
	req["target"] = cutter
	var out := FocusOps.apply(doc, FocusOps.plan(FocusOps.Tab.SUBTRACT, doc, req))
	assert_false((out["select"] as Array).has(cutter))
	assert_false((out["select"] as Array).is_empty(), "the cut shapes stay in the step")


func test_hull_takes_every_part_of_a_compound_operand() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)
	var main := TopologyOps.add_default_shape(doc, Vector2i(6, 0), 2, layer, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(8, 0), 2, layer, Color.RED)
	doc.faces.get_face(part).part_of = main
	var req := _req([main] as Array[int])
	req["target"] = target
	var p := FocusOps.plan(FocusOps.Tab.HULL, doc, req)
	assert_eq(p["refusal"], "")
	var wrapped: Array = p["raw"]["raw"]["wrapped"]
	assert_true(wrapped.has(main) and wrapped.has(part), "the part is wrapped with its primary")


func test_move_reports_only_the_shapes_that_change_layer() -> void:
	var doc := AssetDocument.new()
	var top := doc.layers.add("Top")
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED, top)
	var b := _square(doc, Vector2(6, 0), 2.0, Color.RED)
	var req := _req([a, b] as Array[int], FocusOps.Action.MOVE)
	req["layer"] = top
	assert_eq(FocusOps.plan(FocusOps.Tab.SELECT, doc, req)["info"], "moves 1 shape(s)")


func test_vertices_of_lists_every_corner_of_the_shapes() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	_square(doc, Vector2(6, 0), 2.0, Color.RED)
	var verts := FocusOps.vertices_of(doc, [a] as Array[int])
	assert_eq(verts.size(), 4)
	for v in doc.faces.get_face(a).loop:
		assert_true(verts.has(v))
