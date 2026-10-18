extends "res://tests/framework/test_case.gd"
## FocusSession: the Focus Bench step / focus / operand bookkeeping and the scratch clone (.claude/docs/FOCUS_BENCH.md).


func _square(doc: AssetDocument, a: Vector2, side: float, color: Color) -> int:
	var b := a + Vector2(side, side)
	var v1 := doc.vertices.add(a)
	var v2 := doc.vertices.add(Vector2(b.x, a.y))
	var v3 := doc.vertices.add(b)
	var v4 := doc.vertices.add(Vector2(a.x, b.y))
	return doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), doc.layers.order()[0], color)


## Two red squares and a blue one: {doc, r1, r2, b1}.
func _two_colours() -> Dictionary:
	var doc := AssetDocument.new()
	return {"doc": doc, "r1": _square(doc, Vector2(0, 0), 4.0, Color.RED),
		"r2": _square(doc, Vector2(10, 0), 4.0, Color.RED), "b1": _square(doc, Vector2(20, 0), 4.0, Color.BLUE)}


func _session(doc: AssetDocument, selected: Array[int] = []) -> FocusSession:
	var s := FocusSession.new()
	s.weight = 1.0
	s.build(doc, selected)
	return s


func test_build_opens_the_cluster_of_the_selection() -> void:
	var f := _two_colours()
	var s := _session(f["doc"], [f["b1"]] as Array[int])
	assert_eq(s.count(), 2)
	assert_eq(s.focus, [f["b1"]] as Array[int])


func test_operands_default_to_the_whole_focus_and_toggle() -> void:
	var f := _two_colours()
	var s := _session(f["doc"], [f["r1"]] as Array[int])
	assert_eq(s.operands_of(FocusOps.Tab.SIMPLIFY).size(), 2)
	s.toggle_operand(FocusOps.Tab.SIMPLIFY, f["r1"])
	assert_eq(s.operands_of(FocusOps.Tab.SIMPLIFY), [f["r2"]] as Array[int])
	s.set_none(FocusOps.Tab.SIMPLIFY)
	assert_empty(s.operands_of(FocusOps.Tab.SIMPLIFY))
	s.set_all(FocusOps.Tab.SIMPLIFY)
	assert_eq(s.operands_of(FocusOps.Tab.SIMPLIFY).size(), 2)


func test_step_to_clamps_and_resets_picks() -> void:
	var f := _two_colours()
	var s := _session(f["doc"])
	s.targets[FocusOps.Tab.HULL] = f["r1"]
	s.step_to(99, f["doc"])
	assert_eq(s.step, s.count() - 1)
	assert_empty(s.targets)
	s.step_to(-4, f["doc"])
	assert_eq(s.step, 0)


func test_sync_drops_vanished_shapes_and_an_undo_brings_them_back() -> void:
	var f := _two_colours()
	var doc: AssetDocument = f["doc"]
	var s := _session(doc, [f["r1"]] as Array[int])
	var snap := doc.snapshot()
	TopologyDelete.delete_shape(doc, f["r2"])
	s.sync(doc)
	assert_eq(s.focus, [f["r1"]] as Array[int])
	doc.restore(snap)
	s.sync(doc)
	assert_eq(s.focus.size(), 2)


func test_sync_adopts_minted_shapes() -> void:
	var f := _two_colours()
	var doc: AssetDocument = f["doc"]
	var s := _session(doc, [f["r1"]] as Array[int])
	var extra := _square(doc, Vector2(40, 0), 2.0, Color.RED)
	s.sync(doc, [extra] as Array[int])
	assert_true(s.focus.has(extra))


func test_toggle_focus_adds_and_removes_a_shape() -> void:
	var f := _two_colours()
	var s := _session(f["doc"], [f["r1"]] as Array[int])
	s.toggle_focus(f["b1"])
	assert_true(s.focus.has(f["b1"]))
	s.toggle_focus(f["b1"])
	assert_false(s.focus.has(f["b1"]))


func test_the_clone_is_restored_without_touching_the_live_document() -> void:
	var f := _two_colours()
	var doc: AssetDocument = f["doc"]
	var s := _session(doc)
	s.reclone(doc)
	var before := doc.faces.size()
	TopologyDelete.delete_shape(s.fresh_clone(), f["r1"])
	s.clone_dirty = true
	assert_eq(doc.faces.size(), before)
	assert_eq(s.fresh_clone().faces.size(), before, "a dirty clone is restored from the base snapshot")


func test_marks_follow_the_small_rule_and_toggle() -> void:
	var doc := AssetDocument.new()
	for i in 3:
		_square(doc, Vector2(i * 20, 0), 10.0, Color.RED)
	var speck := _square(doc, Vector2(80, 0), 1.0, Color.RED)
	var s := _session(doc)
	assert_eq(s.marks, [speck] as Array[int])
	s.toggle_mark(speck)
	assert_empty(s.marks)
	s.recompute_marks()
	assert_eq(s.marks, [speck] as Array[int])


func test_keep_faces_cover_the_focus_and_nothing_else() -> void:
	var f := _two_colours()
	var s := _session(f["doc"], [f["r1"]] as Array[int])
	var keep := s.keep_faces(f["doc"])
	assert_true(keep.has(f["r1"]) and keep.has(f["r2"]))
	assert_false(keep.has(f["b1"]))
