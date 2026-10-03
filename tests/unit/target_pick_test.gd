extends "res://tests/framework/test_case.gd"
## TargetPick: the pure session state behind the pick-target panels -- the target, whether the canvas is
## armed, and the selection minus the target. See .claude/docs/TARGET_PICK.md.


func _counted(p: TargetPick) -> Array[int]:
	var hits: Array[int] = []
	p.changed.connect(func() -> void: hits.append(1))
	return hits


func test_starts_with_no_target_and_unarmed() -> void:
	var p := TargetPick.new()
	assert_eq(p.target(), -1)
	assert_false(p.has_target())
	assert_false(p.is_picking())


func test_set_target_ends_the_pick_and_emits_once() -> void:
	var p := TargetPick.new()
	p.set_picking(true)
	var hits := _counted(p)
	p.set_target(7)
	assert_eq(p.target(), 7)
	assert_true(p.has_target())
	assert_false(p.is_picking(), "a pick is one-shot")
	assert_eq(hits.size(), 1)


func test_setting_the_same_target_while_unarmed_emits_nothing() -> void:
	var p := TargetPick.new()
	p.set_target(7)
	var hits := _counted(p)
	p.set_target(7)
	assert_empty(hits)


func test_re_picking_the_same_shape_still_ends_the_pick() -> void:
	var p := TargetPick.new()
	p.set_target(7)
	p.set_picking(true)
	p.set_target(7)
	assert_false(p.is_picking())
	assert_eq(p.target(), 7)


func test_set_picking_keeps_the_target_and_emits_only_on_a_change() -> void:
	var p := TargetPick.new()
	p.set_target(7)
	var hits := _counted(p)
	p.set_picking(true)
	p.set_picking(true)
	assert_eq(p.target(), 7, "arming a re-pick does not forget the current target")
	p.set_picking(false)
	assert_eq(hits.size(), 2)


func test_clear_forgets_the_target_and_disarms() -> void:
	var p := TargetPick.new()
	p.set_target(7)
	p.set_picking(true)
	var hits := _counted(p)
	p.clear()
	assert_eq(p.target(), -1)
	assert_false(p.is_picking())
	assert_eq(hits.size(), 1)
	p.clear()
	assert_eq(hits.size(), 1, "clearing an empty session is silent")


func test_sync_drops_a_target_whose_face_is_gone() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, Color.RED)
	var p := TargetPick.new()
	p.set_target(f)
	p.sync(doc)
	assert_eq(p.target(), f, "a live target stays")
	doc.faces.remove(f)
	var hits := _counted(p)
	p.sync(doc)
	assert_eq(p.target(), -1)
	assert_eq(hits.size(), 1)


func test_sync_leaves_an_armed_pick_armed() -> void:
	var doc := AssetDocument.new()
	var p := TargetPick.new()
	p.set_target(99)
	p.set_picking(true)
	p.sync(doc)
	assert_eq(p.target(), -1)
	assert_true(p.is_picking(), "losing the old target does not cancel a pick in progress")


func test_sync_with_no_document_drops_the_target() -> void:
	var p := TargetPick.new()
	p.set_target(3)
	p.sync(null)
	assert_eq(p.target(), -1)


func test_others_is_the_selection_minus_the_target_in_selection_order() -> void:
	var p := TargetPick.new()
	p.set_target(5)
	assert_eq(p.others([9, 5, 2] as Array[int]), [9, 2] as Array[int])
	assert_eq(p.others([] as Array[int]), [] as Array[int])
	assert_eq(p.others([5] as Array[int]), [] as Array[int])


func test_with_no_target_every_selected_shape_is_an_other() -> void:
	var p := TargetPick.new()
	assert_eq(p.others([4, 6] as Array[int]), [4, 6] as Array[int])
