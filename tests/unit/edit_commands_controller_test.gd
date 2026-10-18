extends "res://tests/framework/shell_test_case.gd"
## EditCommandsController (.claude/docs/UNDO.md): arrow-key nudge (a run of taps = one undo step), and the in-process clipboard.




## --- WASD nudge + Component Instance movement (see .claude/docs/COMPONENTS.md's "Moving an
## instance" -- same redirect EditTool's drag uses, see edit_tool_test.gd's own coverage) ----------

## Nudging a vertex on a compound's cut line nudges its twin on the other piece too (SeamTwins).
func test_nudge_carries_a_cut_vertexs_twin() -> void:
	var shell := await _mount_shell()
	var doc := shell._doc
	var layer: int = doc.layers.order()[0]
	var corners: Array[int] = []
	var fids: Array[int] = []
	for x0: float in [0.0, 4.0]:
		var loop := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4), Vector2(x0, 4)]:
			loop.append(doc.vertices.add(p))
		for i in 4:
			doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
		fids.append(doc.faces.add(loop, layer, Color.RED))
		corners.append(loop[2] if x0 == 0.0 else loop[3])  # both at (4, 4)
	doc.faces.get_face(fids[1]).part_of = fids[0]
	shell._selection.select_only(SelectionModel.Kind.VERTEX, corners[0])
	shell._commands.nudge(Vector2i(1, 0))
	assert_eq(doc.vertices.get_pos(corners[0]), Vector2(4.1, 4))
	assert_eq(doc.vertices.get_pos(corners[1]), Vector2(4.1, 4))


func test_nudge_moves_whole_shape_instance_via_offset() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(shell._doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(shell._doc, fid)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	var comp := TopologyQueries.shape_component(shell._doc, inst)
	for v in comp["vertices"]:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	shell._commands.nudge(Vector2i(1, 0))
	assert_eq(shell._doc.faces.get_face(inst).instance_offset, Vector2(7.1, 7))


func test_nudge_moves_whole_layer_instance_via_offset() -> void:
	var shell := await _mount_shell()
	var master := shell._doc.layers.add("head")
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, master, Color.RED)  # corners (6,6)-(10,10)
	ComponentOps.set_component_master(shell._doc, master, true)
	var inst := ComponentOps.add_instance(shell._doc, master)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	var comp := TopologyQueries.layer_component(shell._doc, inst)
	for v in comp["vertices"]:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	shell._commands.nudge(Vector2i(0, -1))
	assert_eq(shell._doc.layers.get_layer(inst).instance_offset, Vector2(7, 6.9))


## Nudging only PART of a multi-face layer-instance's tree (its root's own face, not the whole
## tree) still redirects that face's own vertices into instance_offset -- instances_intersecting_
## vertex_set matches on any overlap, not just an exact whole-instance selection.
func test_nudge_of_partial_layer_instance_selection_moves_via_offset() -> void:
	var shell := await _mount_shell()
	var master := shell._doc.layers.add("head")
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, master, Color.RED)
	var sub := shell._doc.layers.add_sub_layer(master, "eye")
	TopologyOps.add_default_shape(shell._doc, Vector2i(20, 8), 1, sub, Color.BLUE)
	ComponentOps.set_component_master(shell._doc, master, true)
	var inst := ComponentOps.add_instance(shell._doc, master)  # default anchor (7,7)
	var comp := TopologyQueries.layer_component(shell._doc, inst)  # just the root's own face, not the sub
	for v in comp["vertices"]:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	shell._commands.nudge(Vector2i(1, 1))
	assert_eq(shell._doc.layers.get_layer(inst).instance_offset, Vector2(7.1, 7.1))


func test_a_run_of_nudges_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var vid := int(shell._doc.faces.get_face(fid).loop[0])
	var start := shell._doc.vertices.get_pos(vid)
	shell._selection.add(SelectionModel.Kind.VERTEX, vid)
	for i in 5:
		shell._commands.nudge(Vector2i(1, 0))
	assert_ne(shell._doc.vertices.get_pos(vid), start)
	shell._undo()
	assert_eq(shell._doc.vertices.get_pos(vid), start)
	assert_false(shell._history.can_undo())


func test_a_nudge_run_logs_once_and_each_step_at_verbose() -> void:
	var s: Dictionary = await _toolbar_shell(true, true)
	var shell: EditorShell = s["shell"]
	shell._commands.nudge(Vector2i(1, 0))
	shell._commands.nudge(Vector2i(1, 0))
	var lines := LogCapture.lines("[nudge]")
	assert_eq(lines.count("[nudge] v=4"), 1)
	assert_eq(lines.count("[nudge] d=0.1,0"), 2)


## A nudge of a lone vertex lands ON the 0.1 grid (MoveLanding), repairing an off-grid one.
func test_nudging_a_lone_off_grid_vertex_lands_it_on_the_grid() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	var shell: EditorShell = s["shell"]
	var v := int(shell._doc.faces.get_face(int(s["fid"])).loop[0])
	shell._doc.vertices.set_pos(v, Vector2(24.568562, 58.369026))
	shell._selection.select_only(SelectionModel.Kind.VERTEX, v)
	shell._commands.nudge(Vector2i(1, 0))
	var p := shell._doc.vertices.get_pos(v)
	assert_true(TopologyOps.on_decimal_grid(p.x), str(p))
	assert_true(TopologyOps.on_decimal_grid(p.y), str(p))
	assert_true(absf(p.x - 24.7) < 0.0001, str(p))


## A multi-vertex nudge stays rigid: the off-grid corner keeps its own offset.
func test_nudging_a_face_keeps_an_off_grid_corner_rigid() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var v := int(shell._doc.faces.get_face(int(s["fid"])).loop[0])
	var start := shell._doc.vertices.get_pos(v) + Vector2(0.05, 0)
	shell._doc.vertices.set_pos(v, start)
	shell._commands.nudge(Vector2i(1, 0))
	assert_true(shell._doc.vertices.get_pos(v).distance_to(start + Vector2(0.1, 0)) < 0.0001)


func test_delete_selected_removes_the_face_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	var v := shell._history.version()
	shell._commands.delete_selected()
	assert_null(shell._doc.faces.get_face(fid))
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_not_null(shell._doc.faces.get_face(fid))


func test_delete_selected_with_nothing_selected_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var v := shell._history.version()
	shell._commands.delete_selected()
	assert_eq(shell._history.version(), v)


func test_apply_order_op_without_a_face_or_edge_selected_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var v := shell._history.version()
	shell._commands.apply_order_op(ZOrderOps.bring_selection_to_front)
	assert_eq(shell._history.version(), v)


func test_copy_then_paste_adds_a_copy_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._commands.copy_selection()
	var faces_before: int = shell._doc.faces.size()
	var v := shell._history.version()
	shell._commands.paste()
	assert_eq(shell._doc.faces.size(), faces_before + 1)
	assert_eq(shell._history.version(), v + 1)


func test_duplicate_adds_a_copy_without_touching_the_clipboard() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	var faces_before: int = shell._doc.faces.size()
	shell._commands.duplicate_selection()
	assert_eq(shell._doc.faces.size(), faces_before + 1)
	assert_true(shell._commands._clipboard.is_empty())


func test_paste_with_an_empty_clipboard_hands_over_to_the_reference_image_paste() -> void:
	var shell := await _mount_shell()
	var asked: Array[bool] = []
	shell._commands.image_paste_requested.connect(func() -> void: asked.append(true))
	shell._commands.paste()
	assert_eq(asked.size(), 1)


## Regression (2026-10-13): Delete on a face-only selection left the face's edges + vertices as stray geometry.
func test_delete_selected_on_a_face_only_selection_leaves_no_stray_geometry() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._commands.delete_selected()
	assert_true(OrphanScan.is_clean(OrphanScan.scan(shell._doc)))
	assert_true(shell._doc.edges.ids().is_empty())


## --- outcome messages (status line) -----------------------------------------------------------------

func test_delete_copy_duplicate_with_nothing_selected_refuse_loudly() -> void:
	var shell := await _mount_shell()
	var refused: Array[String] = []
	shell._commands.status_refusal.connect(func(text: String) -> void: refused.append(text))
	shell._selection.clear()
	shell._commands.delete_selected()
	shell._commands.copy_selection()
	shell._commands.duplicate_selection()
	assert_eq(refused.size(), 3)
	assert_true(refused[0].begins_with("Delete"))
	assert_true(refused[1].begins_with("Copy"))
	assert_true(refused[2].begins_with("Duplicate"))


func test_copy_paste_duplicate_report_what_they_did() -> void:
	var shell := await _mount_shell()
	var said: Array[String] = []
	shell._commands.status_message.connect(func(text: String) -> void: said.append(text))
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._commands.copy_selection()
	shell._commands.paste()
	shell._commands.duplicate_selection()
	assert_eq(said, ["Copied 1 shape", "Pasted 1 shape", "Duplicated 1 shape"])


func test_delete_reports_a_count() -> void:
	var shell := await _mount_shell()
	var said: Array[String] = []
	shell._commands.status_message.connect(func(text: String) -> void: said.append(text))
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._commands.delete_selected()
	assert_eq(said, ["Deleted 1 item"])


func test_undo_and_redo_name_the_step_on_the_status_line() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._commands.delete_selected()
	shell._undo()
	assert_eq(shell._status._action_result.text, "Undid: Delete")
	shell._redo()
	assert_eq(shell._status._action_result.text, "Redid: Delete")


func test_undo_with_nothing_to_undo_says_so() -> void:
	var shell := await _mount_shell()
	while shell._history.can_undo():
		shell._undo()
	shell._undo()
	assert_eq(shell._status._action_result.text, "Nothing to undo")


func test_select_all_selects_the_current_modes_unit() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)
	TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, layer_id, Color.BLUE)
	shell._tools.set_edit_mode(EditTool.Mode.SHAPE)
	shell._selection.clear()
	shell._commands.select_all()
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 2)


func test_select_all_without_an_edit_mode_refuses() -> void:
	var shell := await _mount_shell()
	shell._tools.deactivate_all()
	var refused: Array[String] = []
	shell._commands.status_refusal.connect(func(text: String) -> void: refused.append(text))
	shell._commands.select_all()
	assert_eq(refused.size(), 1)


func test_selection_bounds_covers_every_touched_vertex() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)  # corners (6,6)-(10,10)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	assert_eq(shell._commands.selection_bounds(), Rect2(6, 6, 4, 4))
	shell._selection.clear()
	assert_eq(shell._commands.selection_bounds(), Rect2())


func test_enter_presses_the_open_pages_apply_and_esc_closes_filter_pages() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)
	assert_false(shell._context_dock.apply_open_page(), "no page open: Enter falls through to the tool gesture")
	shell._grid_filter.open()
	assert_true(shell._grid_filter.panel.visible)
	shell._on_escape()
	assert_false(shell._grid_filter.panel.visible, "Esc closes the Grid Filter page")
