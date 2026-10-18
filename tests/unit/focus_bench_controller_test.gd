extends "res://tests/framework/shell_test_case.gd"
## FocusBenchController + FocusBench through a mounted shell (.claude/docs/FOCUS_BENCH.md): open / finish chrome, the document
## switch, Accept as one undo step (a refusal as none), the keys, the picks and the `[focus]` session-log lines.


## Three red shapes and one blue, on the open document: {r1, r2, r3, b1}.
func _shapes(shell: EditorShell) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var out := {
		"r1": TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.RED),
		"r2": TopologyOps.add_default_shape(shell._doc, Vector2i(6, 0), 2, layer, Color.RED),
		"r3": TopologyOps.add_default_shape(shell._doc, Vector2i(12, 0), 2, layer, Color.RED),
		"b1": TopologyOps.add_default_shape(shell._doc, Vector2i(18, 0), 2, layer, Color.BLUE)}
	shell._refresh_op_gates()
	return out


func _key(code: Key, ctrl: bool = false) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	k.ctrl_pressed = ctrl
	return k


func test_open_covers_the_canvas_and_hides_the_toolbar_and_finish_restores_it() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	assert_true(shell._toolbar.visible)
	shell._focus.open()
	assert_true(shell._focus.is_open())
	assert_false(shell._toolbar.visible)
	assert_true(shell._focus.bench.visible)
	shell._focus.finish()
	assert_false(shell._focus.is_open())
	assert_true(shell._toolbar.visible)
	assert_false(shell._focus.bench.visible)


func test_an_empty_asset_refuses_to_open() -> void:
	var shell := await _mount_shell()
	shell._focus.open()
	assert_false(shell._focus.is_open())
	assert_ne(FocusBenchController.refusal(shell._doc), "")


func test_an_svg_asset_refuses_to_open() -> void:
	var shell := await _svg_shell()
	shell._focus.open()
	assert_false(shell._focus.is_open())


func test_switching_the_document_closes_the_bench() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	shell._refresh_for_document()
	assert_false(shell._focus.is_open())
	assert_true(shell._toolbar.visible)


func test_the_first_step_holds_the_selected_shape() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._selection.select_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([f["b1"]]), PackedInt32Array())
	shell._focus.open()
	assert_true(shell._focus.session.focus.has(f["b1"]))
	shell._focus.finish()


func test_next_and_previous_walk_the_clusters_and_clamp() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	shell._focus._on_weight_changed(1.0)
	var n: int = shell._focus.session.count()
	assert_gt(n, 1)
	var start: int = shell._focus.session.step
	shell._focus.go_step(1 if start < n - 1 else -1)
	assert_ne(shell._focus.session.step, start)
	for i in n + 2:
		shell._focus.go_step(1)
	assert_eq(shell._focus.session.step, n - 1)
	shell._focus.finish()


func test_accept_remove_is_exactly_one_undo_step_and_undo_brings_the_shapes_back() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	var count: int = shell._doc.faces.size()
	shell._history.clear()
	shell._focus.session.marks = [f["r1"]] as Array[int]
	shell._focus.accept(FocusOps.Tab.SELECT, FocusOps.Action.REMOVE)
	assert_true(shell._history.can_undo())
	assert_false(shell._doc.faces.has(f["r1"]))
	assert_lt(shell._doc.faces.size(), count)
	shell._undo()
	assert_eq(shell._doc.faces.size(), count)
	assert_false(shell._history.can_undo(), "exactly one step")
	assert_true(shell._doc.faces.has(f["r1"]))
	shell._focus.finish()


func test_a_refused_accept_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	shell._history.clear()
	shell._focus.accept(FocusOps.Tab.HULL, FocusOps.Action.NONE)  # no target picked
	assert_false(shell._history.can_undo())
	shell._focus.accept(FocusOps.Tab.SIMPLIFY, FocusOps.Action.NONE)  # squares: nothing to simplify
	assert_false(shell._history.can_undo())
	shell._focus.finish()


func test_accept_outline_writes_the_outline_on_the_live_faces() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	var focus: Array[int] = shell._focus.session.focus.duplicate()
	assert_gt(focus.size(), 0)
	shell._history.clear()
	shell._focus.accept(FocusOps.Tab.OUTLINE, FocusOps.Action.NONE)
	for id in focus:
		assert_true(shell._doc.faces.get_face(id).has_outline())
	assert_true(shell._history.can_undo())
	shell._history.clear()
	shell._focus.accept(FocusOps.Tab.OUTLINE, FocusOps.Action.NONE)  # the same outline again: nothing to do
	assert_false(shell._history.can_undo(), "a no-op outline records no undo step")
	assert_gt(f.size(), 0)
	shell._focus.finish()


func test_escape_disarms_a_pick_first_then_finishes() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	shell._focus.bench.select_tab(FocusOps.Tab.HULL)
	shell._focus._set_picking(true)
	assert_true(shell._focus.is_picking())
	shell._focus.handle_key(_key(KEY_ESCAPE))
	assert_false(shell._focus.is_picking())
	assert_true(shell._focus.is_open())
	shell._focus.handle_key(_key(KEY_ESCAPE))
	assert_false(shell._focus.is_open())


func test_a_face_pick_toggles_an_operand_and_a_pick_sets_the_target() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	shell._focus.bench.select_tab(FocusOps.Tab.SIMPLIFY)
	var id: int = shell._focus.session.focus[0]
	var before: int = shell._focus.session.operands_of(FocusOps.Tab.SIMPLIFY).size()
	shell._focus._on_face_picked(id)
	assert_eq(shell._focus.session.operands_of(FocusOps.Tab.SIMPLIFY).size(), before - 1)
	shell._focus.bench.select_tab(FocusOps.Tab.HULL)
	shell._focus._set_picking(true)
	shell._focus._on_face_picked(id)
	assert_eq(int(shell._focus.session.targets.get(FocusOps.Tab.HULL, -1)), id)
	assert_false(shell._focus.is_picking(), "a pick disarms once it lands")
	shell._focus.finish()


func test_opening_trace_closes_the_bench() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	shell._on_trace_opening()
	assert_false(shell._focus.is_open())


func test_the_toolbar_button_follows_the_gate() -> void:
	var shell := await _mount_shell()
	shell._refresh_op_gates()
	assert_true(shell._toolbar.focus_bench_button().disabled)
	_shapes(shell)
	assert_false(shell._toolbar.focus_bench_button().disabled)


func test_the_session_log_has_one_line_per_action() -> void:
	LogCapture.start()
	var shell := await _mount_shell()
	DebugLog.set_enabled(true)
	var f := _shapes(shell)
	shell._focus.open()
	shell._focus.session.marks = [f["r1"]] as Array[int]
	shell._focus.accept(FocusOps.Tab.SELECT, FocusOps.Action.REMOVE)
	shell._focus.finish()
	var lines := LogCapture.lines("[focus]")
	assert_gt(lines.size(), 2)
	assert_true(lines[0].begins_with("[focus] open"))
	assert_true(lines[lines.size() - 1].begins_with("[focus] finish"))


func test_a_document_of_only_layer_outline_shapes_refuses_to_open() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	for id: int in f.values():
		shell._doc.faces.get_face(id).layer_outline = true
	assert_ne(FocusBenchController.refusal(shell._doc), "")


func test_undo_and_redo_while_open_resync_the_step() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	shell._history.clear()
	shell._focus.session.marks = [f["r1"]] as Array[int]
	shell._focus.accept(FocusOps.Tab.SELECT, FocusOps.Action.REMOVE)
	shell._focus.flush()
	assert_false(shell._focus.session.focus.has(f["r1"]))
	shell._undo()
	shell._focus.flush()
	assert_true(shell._doc.faces.has(f["r1"]))
	assert_true(shell._focus.session.focus.has(f["r1"]), "an undo brings the shape back into the step")
	shell._redo()
	shell._focus.flush()
	assert_false(shell._doc.faces.has(f["r1"]))
	shell._focus.finish()


func test_move_to_a_new_layer_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	var layers: int = shell._doc.layers.order().size()
	var tab := shell._focus.bench.tabs[FocusOps.Tab.SELECT] as FocusSelectTab
	tab.dest_button().select(0)  # "New layer" heads the destination list
	shell._history.clear()
	shell._focus.accept(FocusOps.Tab.SELECT, FocusOps.Action.MOVE)
	assert_eq(shell._doc.layers.order().size(), layers + 1)
	assert_ne(shell._doc.faces.get_face(f["r1"]).layer, shell._doc.layers.order()[0])
	shell._undo()
	assert_eq(shell._doc.layers.order().size(), layers)
	assert_false(shell._history.can_undo(), "exactly one step")
	shell._focus.finish()


func test_bridge_corners_are_limited_to_the_step_and_to_four() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	shell._focus._on_weight_changed(1.0)
	var inside: int = shell._focus.session.focus[0]
	var outside := -1
	for id: int in f.values():
		if not shell._focus.session.focus.has(id):
			outside = id
	assert_ne(outside, -1)
	var corner_in: int = shell._doc.faces.get_face(inside).loop[0]
	var corner_out: int = shell._doc.faces.get_face(outside).loop[0]
	shell._focus.toggle_corner(corner_out)
	assert_empty(shell._focus.session.verts, "a vertex of another step is refused")
	shell._focus.toggle_corner(corner_in)
	assert_eq(shell._focus.session.verts, [corner_in] as Array[int])
	shell._focus.toggle_corner(corner_in)
	assert_empty(shell._focus.session.verts, "a picked corner is dropped by a second pick")
	shell._focus.finish()


func test_simplify_previews_a_ghost_and_accept_removes_the_anchor() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var corners: Array[Vector2i] = [Vector2i(0, 0), Vector2i(5, 0), Vector2i(10, 0), Vector2i(10, 10), Vector2i(0, 10)]
	var id := TopologyOps.add_polygon_shape(shell._doc, corners, layer, Color.RED)
	shell._refresh_op_gates()
	shell._focus.open()
	shell._focus.bench.select_tab(FocusOps.Tab.SIMPLIFY)
	(shell._focus.bench.tabs[FocusOps.Tab.SIMPLIFY] as FocusSimplifyTab).set_tol_px(1.0)
	shell._focus._replan()
	assert_true(bool(shell._focus.last_plan().get("changed", false)), "the collinear anchor is removable")
	assert_true(shell._focus.bench.after.ghosts.is_armed())
	assert_eq(shell._doc.faces.get_face(id).loop.size(), 5, "the preview never touches the live document")
	shell._history.clear()
	shell._focus.accept(FocusOps.Tab.SIMPLIFY, FocusOps.Action.NONE)
	assert_eq(shell._doc.faces.get_face(id).loop.size(), 4)
	shell._undo()
	assert_eq(shell._doc.faces.get_face(id).loop.size(), 5)
	assert_false(shell._history.can_undo(), "exactly one step")
	shell._focus.finish()


func test_move_destination_starts_on_the_steps_current_layer() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	var tab := shell._focus.bench.tabs[FocusOps.Tab.SELECT] as FocusSelectTab
	var cur: int = shell._doc.faces.get_face(f["r1"]).layer
	assert_eq(int(tab.destination()["layer"]), cur, "the dropdown shows where the shapes already are")
	var second: int = shell._doc.layers.add("Other")
	shell._doc.faces.get_face(f["r2"]).layer = second
	shell._focus._resync()
	assert_true(String(tab.dest_button().get_item_text(tab.dest_button().selected)).begins_with("Mixed"), "two layers read as mixed")
	shell._focus.finish()


func test_leaving_before_clears_its_hover() -> void:
	var shell := await _mount_shell()
	var f := _shapes(shell)
	shell._focus.open()
	var before: CanvasView = shell._focus.bench.before
	var seen: Array[int] = []
	before.hover_changed.connect(func(kind: int, _id: int) -> void: seen.append(kind))
	before.highlights.set_hover(SelectionModel.Kind.FACE, f["r1"])
	before.mouse_exited.emit()
	assert_eq(seen.back(), Picker.NONE, "the hover highlight is dropped when the cursor leaves")
	shell._focus.finish()


func test_ctrl_cursor_rule() -> void:
	var focus: Array[int] = [3]
	assert_eq(FocusCursor.kind_for(true, 3, focus, false, false), FocusCursor.Kind.REMOVE, "in the step: red minus")
	assert_eq(FocusCursor.kind_for(true, 4, focus, false, false), FocusCursor.Kind.ADD, "outside the step: green plus")
	assert_eq(FocusCursor.kind_for(false, 4, focus, false, false), FocusCursor.Kind.NONE, "no Ctrl")
	assert_eq(FocusCursor.kind_for(true, -1, focus, false, false), FocusCursor.Kind.NONE, "nothing hovered")
	assert_eq(FocusCursor.kind_for(true, 4, focus, true, false), FocusCursor.Kind.NONE, "a pick is armed")
	assert_eq(FocusCursor.kind_for(true, 4, focus, false, true), FocusCursor.Kind.NONE, "Bridge picks vertices")
	assert_eq(FocusCursor.texture(FocusCursor.Kind.ADD).get_size(), Vector2(FocusCursor.SIZE, FocusCursor.SIZE))


func test_every_tab_is_tall_enough_to_need_no_scrollbar() -> void:
	var shell := await _mount_shell()
	_shapes(shell)
	shell._focus.open()
	for t in FocusOps.TABS:
		var tab := shell._focus.bench.tabs[t] as FocusTab
		shell._focus.bench.select_tab(t)
		await shell.get_tree().process_frame
		await shell.get_tree().process_frame
		assert_true(tab.body_height() >= tab.content_height() - 0.5, "%s: body %.0f vs content %.0f" % [FocusOps.tag(t), tab.body_height(), tab.content_height()])
	shell._focus.finish()
