extends "res://tests/framework/shell_test_case.gd"
## TargetOpController: Grow, Hull and Bridge -- the shared target page, the canvas pick, sticky modes, Apply as one undo step, logs.


# --- Hull: wraps the target and the selected shapes in one shape painted like the target ----------

## Two shapes apart (a RED, b BLUE) on the first layer, Face mode; returns [a, b].
func _hull_pair(shell: Node) -> Array[int]:
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(30, 8), 4, layer_id, Color.BLUE)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	return [a, b]


func _open_hull(shell: Node) -> void:
	shell._target_ops.on_toggled(TargetOps.Op.HULL, true)


func test_hull_mode_active_in_face_and_shape_mode_but_not_vertex() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	assert_false(shell._op_scope.face_shape_mode())
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	assert_true(shell._op_scope.face_shape_mode())
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	assert_true(shell._op_scope.face_shape_mode())


func test_hull_button_gate_is_mode_plus_a_selected_shape() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	assert_true(shell._toolbar._hull_btn.disabled, "nothing selected")
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	assert_false(shell._toolbar._hull_btn.disabled, "the gate is coarse: the panel reports legality")
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._toolbar._hull_btn.disabled, "not in Vertex mode")


func test_hull_opens_with_no_target_and_apply_off() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	_open_hull(shell)
	assert_true(shell._target_ops.panel.visible)
	assert_true(shell._toolbar._hull_btn.button_pressed)
	assert_eq(shell._target_ops.panel.title_label().text, "Hull")
	assert_eq(shell._target_ops.panel.target_row().caption_label().text, "Paint from")
	assert_eq(shell._target_pick.target(), -1)
	assert_true(shell._target_ops.panel.apply_button().disabled)
	assert_eq(shell._target_ops.panel.note_label().text, "Pick the shape the hull takes its paint from")
	assert_true(shell._target_ops.panel.option_check().button_pressed, "replace is the default")


## The hull takes the TARGET's paint and place, whichever shape that is: a is RED and the lower id, yet
## picking b makes the hull BLUE, sitting where b sat.
func test_hull_replaces_the_shapes_with_the_targets_paint_and_undo_restores_them() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._selection.add(SelectionModel.Kind.FACE, f[1])
	_open_hull(shell)
	shell._on_canvas_face_picked(f[1])
	assert_false(shell._target_ops.panel.apply_button().disabled)
	assert_eq(shell._target_ops.panel.others_label().text, "1 shape(s)")
	var faces_before: int = shell._doc.faces.size()
	var v: int = shell._history.version()
	shell._target_ops.apply()
	assert_eq(shell._doc.faces.size(), faces_before - 1)  # 2 originals -> 1 hull face
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	var hull: Array[int] = shell._doc.faces.ids()
	assert_eq(shell._doc.faces.get_face(hull[0]).fill, Color.BLUE)
	assert_false(shell._target_ops.panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(f[0]))
	assert_true(shell._doc.faces.has(f[1]))


## The selection is the other shapes and the target takes part without being selected.
func test_hull_target_outside_the_selection_is_wrapped_too() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	_open_hull(shell)
	shell._on_canvas_face_picked(f[1])
	shell._target_ops.apply()
	assert_false(shell._doc.faces.has(f[0]) or shell._doc.faces.has(f[1]))
	assert_eq(shell._doc.faces.size(), 1)


func test_hull_selects_the_resulting_shape() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._selection.add(SelectionModel.Kind.FACE, f[1])
	_open_hull(shell)
	shell._on_canvas_face_picked(f[0])
	shell._target_ops.apply()
	var faces_after: Array[int] = shell._doc.faces.ids()
	assert_eq(faces_after.size(), 1)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, faces_after[0]))


## Hull's sticky mode: off, the originals stay under a backdrop hull; one state for the toolbar's
## right-click and the panel's checkbox, persisted, with the glyph showing it. On (the default) replaces.
func test_hull_keep_mode_keeps_the_originals_and_the_checkbox_and_right_click_stay_in_sync() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	assert_true(shell._toolbar._hull_btn.is_variant(), "replace is the default")
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._selection.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array([f[1]]))
	_open_hull(shell)
	var box: CheckBox = shell._target_ops.panel.option_check()
	assert_true(box.button_pressed)
	box.button_pressed = false  # the checkbox
	assert_false(shell._target_ops.hull_delete)
	assert_false(shell._toolbar._hull_btn.is_variant(), "the checkbox moves the glyph")
	assert_false(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, true))
	shell._on_canvas_face_picked(f[0])
	shell._target_ops.apply()
	assert_eq(shell._doc.faces.size(), 3, "both originals plus the hull")
	assert_true(shell._doc.faces.has(f[0]) and shell._doc.faces.has(f[1]))
	assert_eq(shell._doc.faces.ids_in_layer(layer_id)[0], shell._selection.of_kind(SelectionModel.Kind.FACE)[0],
		"the selected hull sits behind both")
	shell._undo()
	assert_eq(shell._doc.faces.size(), 2)
	shell._target_ops.set_hull_delete(not shell._target_ops.hull_delete)  # the button's right-click, back to the default
	assert_true(shell._target_ops.hull_delete)
	assert_true(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, false))
	assert_true(shell._toolbar._hull_btn.is_variant())


## An ineligible target (a Component master) is explained in the panel and keeps Apply off.
func test_hull_refusal_for_a_component_target_shows_in_the_panel() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._doc.faces.get_face(f[1]).component_master = true
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	_open_hull(shell)
	shell._on_canvas_face_picked(f[1])
	assert_contains(shell._target_ops.panel.note_label().text, "can't be hulled")
	assert_true(shell._target_ops.panel.apply_button().disabled)
	var v: int = shell._history.version()
	shell._target_ops.apply()
	assert_eq(shell._history.version(), v, "a refusal pushes no undo step")
	assert_true(shell._target_ops.panel.visible)


func test_opening_hull_outside_face_or_shape_mode_does_nothing() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	_open_hull(shell)
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._history.can_undo())


## Pressing another op's button while one is open is a mode switch: the panel re-configures and the
## target starts empty again.
func test_switching_from_grow_to_hull_reconfigures_the_panel_and_resets_the_target() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._target_ops.on_toggled(TargetOps.Op.GROW, true)
	shell._on_canvas_face_picked(f[1])
	assert_eq(shell._target_pick.target(), f[1])
	_open_hull(shell)
	assert_eq(shell._target_ops.panel.title_label().text, "Hull")
	assert_eq(shell._target_pick.target(), -1, "a new op opens with an empty target")
	assert_true(shell._toolbar._hull_btn.button_pressed)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_true(shell._target_ops.panel.option_check().button_pressed, "the option now shows Hull's own state")


func test_hull_logs_open_target_and_apply() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	LogCapture.start()
	_open_hull(shell)
	shell._on_canvas_face_picked(f[1])
	shell._target_ops.apply()
	var lines := LogCapture.lines("[hull]")
	assert_eq(lines.size(), 3)
	assert_eq(lines[0], "[hull] open sel=1")
	assert_eq(lines[1], "[hull] target f%d" % f[1])
	assert_true(lines[2].begins_with("[hull] 2 faces -> f") and lines[2].ends_with("mode=delete"), lines[2])


# --- Bridge: joins two shapes across the gap between 4 picked corners ------------------------------

## Two 4x4 squares 2 cells apart; returns the 4 corners facing the gap [a1, a2, b0, b3] after the
## two face ids.
func _bridge_pair(shell: Node) -> Array[int]:
	var doc: AssetDocument = shell._doc
	var layer_id: int = doc.layers.order()[0]
	var out: Array[int] = []
	var corners: Array[int] = []
	for x0: float in [0.0, 6.0]:
		var ids := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4), Vector2(x0, 4)]:
			ids.append(doc.vertices.add(p))
		for i in 4:
			TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % 4], layer_id)
		out.append(TopologyOps.close_face(doc, ids, layer_id, Color.RED))
		corners.append(ids[1] if x0 == 0.0 else ids[0])
		corners.append(ids[2] if x0 == 0.0 else ids[3])
	out.append_array(corners)
	return out


## Opens Bridge's panel the way its toolbar button does.
func _open_bridge(shell: Node) -> void:
	shell._target_ops.on_toggled(TargetOps.Op.BRIDGE, true)


## Vertex mode with the 4 gap corners of `_bridge_pair` selected.
func _select_gap_corners(shell: Node, ids: Array[int]) -> void:
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, ids[2])
	for k: int in [3, 4, 5]:
		shell._selection.add(SelectionModel.Kind.VERTEX, ids[k])


func test_bridge_gate_is_vertex_mode_plus_two_corners_on_each_of_two_shapes() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, ids[2])
	shell._selection.add(SelectionModel.Kind.VERTEX, ids[3])
	shell._selection.add(SelectionModel.Kind.VERTEX, ids[4])
	assert_true(shell._toolbar._bridge_btn.disabled, "3 corners")
	shell._selection.add(SelectionModel.Kind.VERTEX, ids[5])
	assert_false(shell._toolbar._bridge_btn.disabled)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	assert_true(shell._toolbar._bridge_btn.disabled, "Vertex mode only")


func test_bridge_opens_and_asks_for_the_shape_that_keeps() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	assert_true(shell._target_ops.panel.visible)
	assert_true(shell._toolbar._bridge_btn.button_pressed)
	assert_eq(shell._target_ops.panel.title_label().text, "Bridge")
	assert_eq(shell._target_ops.panel.target_row().caption_label().text, "Keeps")
	assert_false(shell._target_ops.panel.option_check().visible, "Bridge has no option")
	assert_eq(shell._target_pick.target(), -1)
	assert_eq(shell._target_ops.panel.note_label().text, "Pick the shape that keeps its name and paint")
	assert_eq(shell._target_ops.panel.others_label().text, "2 shape(s)")
	assert_true(shell._target_ops.panel.apply_button().disabled)


## The PICKED shape keeps -- here the later, front one -- where the old rule always kept the backmost.
func test_bridge_joins_the_shapes_and_the_picked_one_keeps_and_undo_restores_them() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	shell._on_canvas_face_picked(ids[1])
	assert_false(shell._target_ops.panel.apply_button().disabled)
	assert_eq(shell._target_ops.panel.others_label().text, "1 shape(s)")
	var faces_before: int = shell._doc.faces.size()
	var v: int = shell._history.version()
	shell._target_ops.apply()
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_eq(shell._doc.faces.size(), faces_before - 1)
	assert_true(shell._doc.faces.has(ids[1]), "the picked shape keeps its id")
	assert_false(shell._doc.faces.has(ids[0]))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, ids[1]), "the result is selected")
	assert_false(shell._target_ops.panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(ids[0]))


## A geometry refusal is on screen before any target is picked (the planner answers provisionally).
func test_bridge_geometry_refusal_shows_before_a_target_is_picked() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer_id: int = doc.layers.order()[0]
	var corners: Array[int] = []
	for x0: float in [0.0, 3.0]:  # 4 wide at x 0 and x 3: they overlap
		var vs := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4), Vector2(x0, 4)]:
			vs.append(doc.vertices.add(p))
		for i in 4:
			TopologyOps.connect_vertices(doc, vs[i], vs[(i + 1) % 4], layer_id)
		TopologyOps.close_face(doc, vs, layer_id, Color.RED)
		corners.append(vs[1] if x0 == 0.0 else vs[0])
		corners.append(vs[2] if x0 == 0.0 else vs[3])
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, corners[0])
	for k: int in [1, 2, 3]:
		shell._selection.add(SelectionModel.Kind.VERTEX, corners[k])
	_open_bridge(shell)
	assert_contains(shell._target_ops.panel.note_label().text, "overlap")
	assert_eq(shell._target_ops.panel.note_label().get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING,
		"a real refusal, not the dim guidance")
	assert_true(shell._target_ops.panel.apply_button().disabled)


func test_bridge_target_must_be_one_of_the_two_shapes() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var far := TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, layer_id, Color.GREEN)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	shell._on_canvas_face_picked(far)
	assert_contains(shell._target_ops.panel.note_label().text, "not one of the two shapes")
	assert_true(shell._target_ops.panel.apply_button().disabled)
	var v: int = shell._history.version()
	shell._target_ops.apply()
	assert_eq(shell._history.version(), v)
	assert_true(shell._target_ops.panel.visible, "a refused Apply keeps the panel")


## The vertex selection stays the corners while a shape is picked: the click never reaches the tools.
func test_bridge_picking_a_shape_keeps_the_picked_corners() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	shell._target_ops.panel.target_row().pick_button().button_pressed = true
	assert_true(shell._canvas.is_face_pick_mode())
	_canvas_click(shell, Vector2i(2, 2))  # inside the first square
	assert_eq(shell._target_pick.target(), ids[0])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.VERTEX).size(), 4)
	assert_false(shell._target_ops.panel.apply_button().disabled)


func test_opening_bridge_outside_vertex_mode_does_nothing() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	for k: int in [2, 3, 4, 5]:
		shell._selection.add(SelectionModel.Kind.VERTEX, ids[k])
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_open_bridge(shell)
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._history.can_undo())


func test_bridge_logs_open_target_and_apply() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	LogCapture.start()
	_open_bridge(shell)
	shell._on_canvas_face_picked(ids[0])
	shell._target_ops.apply()
	var lines := LogCapture.lines("[bridge]")
	assert_eq(lines.size(), 3)
	assert_eq(lines[0], "[bridge] open sel=4")
	assert_eq(lines[1], "[bridge] target f%d" % ids[0])
	assert_eq(lines[2], "[bridge] f%d+f%d -> f%d gap=8.000" % [ids[0], ids[1], ids[0]])


# --- Grow: an explicit target, picked on the canvas, grows over the selected shapes linked to it ------

## Two 4x4 squares sharing their middle side, plus a third far away; returns their face ids.
func _grow_trio(shell: Node) -> Array[int]:
	var doc: AssetDocument = shell._doc
	var layer_id: int = doc.layers.order()[0]
	var v := PackedInt32Array()
	for p in PackedVector2Array([Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(8, 4), Vector2(4, 4), Vector2(0, 4)]):
		v.append(doc.vertices.add(p))
	var out: Array[int] = []
	for ids in [PackedInt32Array([v[0], v[1], v[4], v[5]]), PackedInt32Array([v[1], v[2], v[3], v[4]])] as Array[PackedInt32Array]:
		for i in 4:
			TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % 4], layer_id)
		out.append(TopologyOps.close_face(doc, ids, layer_id, Color.RED))
	out.append(TopologyOps.add_default_shape(doc, Vector2i(30, 30), 2, layer_id, Color.BLUE))
	return out


## A plain click on the first face, then the rest added in one go (so `fids[0]` is the selection's face
## anchor -- which Grow no longer reads: the target is picked, never implied).
func _select_faces(shell: Node, fids: Array[int]) -> void:
	shell._selection.select_only(SelectionModel.Kind.FACE, fids[0])
	shell._selection.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(fids.slice(1)))


## Opens Grow's panel the way its toolbar button does.
func _open_grow(shell: Node) -> void:
	shell._target_ops.on_toggled(TargetOps.Op.GROW, true)


func test_grow_button_gate_is_mode_plus_a_selected_shape() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	assert_true(shell._toolbar._grow_btn.disabled, "nothing selected")
	_select_faces(shell, [f[0], f[2]] as Array[int])
	assert_false(shell._toolbar._grow_btn.disabled, "the gate is coarse: the panel reports legality")
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	assert_false(shell._toolbar._grow_btn.disabled, "Shape mode too")
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._toolbar._grow_btn.disabled, "not in Vertex mode")


func test_grow_opens_with_no_target_and_apply_off() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	assert_true(shell._target_ops.panel.visible)
	assert_true(shell._toolbar._grow_btn.button_pressed)
	assert_eq(shell._target_pick.target(), -1, "nothing is the main shape until it is picked")
	assert_true(shell._target_ops.panel.apply_button().disabled)
	assert_eq(shell._target_ops.panel.note_label().text, "Pick the shape that grows")
	assert_eq(shell._target_ops.panel.others_label().text, "2 shape(s)")
	assert_eq(shell._target_ops.panel.title_label().text, "Grow")


## The keeper is the PICKED shape, whatever the selection order: f0 is the selection's first pick and
## the lower id, yet picking f1 is what grows.
func test_grow_target_is_the_pick_not_the_selection_order() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	assert_eq(shell._target_ops.plan["raw"]["keep"], f[1])
	assert_false(shell._target_ops.panel.apply_button().disabled)
	shell._target_ops.apply()
	assert_eq(shell._doc.faces.get_face(f[1]).loop.size(), 6, "the picked shape grew over its neighbour")
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 4, "the other keeps its loop")


## The target takes part whether or not it is selected: only f1 is selected, f0 is picked.
func test_grow_target_need_not_be_selected() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[1])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	assert_eq(shell._target_ops.panel.others_label().text, "1 shape(s)")
	shell._target_ops.apply()
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 6)
	assert_true(shell._doc.faces.has(f[1]), "keep mode leaves the others")


func test_grow_apply_is_one_undo_step_selects_the_keeper_and_closes_the_panel() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	var before: PackedInt32Array = shell._doc.faces.get_face(f[0]).loop.duplicate()
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	var v: int = shell._history.version()
	shell._target_ops.apply()
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_eq(shell._target_pick.target(), -1)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, f[0]), "the result is selected")
	assert_empty(shell._canvas.highlights.target_faces())
	shell._undo()
	assert_eq(shell._doc.faces.get_face(f[0]).loop, before)


## A click lands on one OUTLINE of a compound: the target is the whole shape (its primary), outlined whole.
func test_grow_pick_on_a_part_targets_the_whole_compound() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._doc.faces.get_face(f[1]).part_of = f[0]
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[2])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	assert_eq(shell._target_pick.target(), f[0])
	assert_eq(shell._canvas.highlights.target_faces(), [f[0], f[1]] as Array[int])


## What Subtract leaves: flush neighbours, each on its own vertices (twins). They link by position, so
## Grow takes them -- the one PICKED keeps -- and undo restores both.
func test_grow_works_on_twin_shapes() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer_id: int = doc.layers.order()[0]
	var f: Array[int] = []
	for x0: float in [0.0, 4.0]:
		var ids := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4), Vector2(x0, 4)]:
			ids.append(doc.vertices.add(p))
		for i in 4:
			TopologyOps.connect_vertices(doc, ids[i], ids[(i + 1) % 4], layer_id)
		f.append(TopologyOps.close_face(doc, ids, layer_id, Color.RED))
	assert_empty(doc.faces.using_vertex(doc.faces.get_face(f[0]).loop[1]).filter(func(x: int) -> bool: return x == f[1]),
		"no vertex id is shared")
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	shell._target_ops.apply()
	assert_eq(shell._doc.faces.get_face(f[1]).loop.size(), 6, "the picked shape grew over its twin")
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 4, "the other keeps its loop")
	shell._undo()
	assert_eq(shell._doc.faces.get_face(f[1]).loop.size(), 4)
	assert_eq(shell._doc.edges.size(), 8)


## A refusal is shown in the panel (dim only for a missing step, red otherwise), keeps Apply off, and a
## stray Apply pushes no undo step and leaves the panel open.
func test_grow_refusal_shows_in_the_panel_and_apply_pushes_no_step() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[2]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	assert_contains(shell._target_ops.panel.note_label().text, "shares no vertex or position")
	assert_true(shell._target_ops.panel.apply_button().disabled)
	var v: int = shell._history.version()
	shell._target_ops.apply()
	assert_eq(shell._history.version(), v)
	assert_true(shell._target_ops.panel.visible, "a refused Apply keeps the panel")
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 4)


func test_grow_delete_checkbox_and_right_click_stay_in_sync_and_persist() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	var box: CheckBox = shell._target_ops.panel.option_check()
	assert_false(box.button_pressed)
	shell._target_ops.set_grow_delete(not shell._target_ops.grow_delete)  # the button's right-click
	assert_true(box.button_pressed, "the right-click moves the checkbox")
	assert_true(shell._toolbar._grow_btn.is_variant())
	assert_true(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, false))
	box.button_pressed = false  # the checkbox
	assert_false(shell._target_ops.grow_delete)
	assert_false(shell._toolbar._grow_btn.is_variant(), "the checkbox moves the glyph")
	assert_false(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, true))


func test_grow_delete_mode_deletes_the_others() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_ops.panel.option_check().button_pressed = true
	shell._on_canvas_face_picked(f[1])
	var faces_before: int = shell._doc.faces.size()
	shell._target_ops.apply()
	assert_eq(shell._doc.faces.size(), faces_before - 1)
	assert_true(shell._doc.faces.has(f[1]), "the picked shape grows")
	assert_false(shell._doc.faces.has(f[0]))
	shell._target_ops.set_grow_delete(not shell._target_ops.grow_delete)  # leave the persisted mode as the next test expects it
	assert_false(shell._target_ops.grow_delete)


func test_the_right_click_mode_can_be_armed_with_the_panel_closed() -> void:
	var shell := await _mount_shell()
	shell._target_ops.set_grow_delete(not shell._target_ops.grow_delete)
	assert_true(shell._target_ops.grow_delete)
	assert_true(shell._toolbar._grow_btn.is_variant())
	shell._target_ops.set_grow_delete(not shell._target_ops.grow_delete)
	assert_false(shell._target_ops.grow_delete)


func test_opening_grow_outside_face_or_shape_mode_does_nothing() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_false(shell._history.can_undo())


func test_the_grow_shortcut_toggles_the_panel_under_the_buttons_gate() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._target_ops.on_shortcut(TargetOps.Op.GROW)
	assert_false(shell._target_ops.panel.visible, "nothing selected: the gate holds")
	_select_faces(shell, [f[0], f[1]] as Array[int])
	shell._target_ops.on_shortcut(TargetOps.Op.GROW)
	assert_true(shell._target_ops.panel.visible)
	assert_true(shell._toolbar._grow_btn.button_pressed)
	shell._target_ops.on_shortcut(TargetOps.Op.GROW)
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)


## Picking through the canvas itself: arm, click a shape. The click picks it and disarms; the tools never
## hear it (the selection is untouched).
func test_picking_on_the_canvas_sets_the_target_and_disarms() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[1], f[2]] as Array[int])
	_open_grow(shell)
	shell._target_ops.panel.target_row().pick_button().button_pressed = true
	assert_true(shell._target_pick.is_picking())
	assert_true(shell._canvas.is_face_pick_mode())
	_canvas_click(shell, Vector2i(2, 2))  # inside f0
	assert_eq(shell._target_pick.target(), f[0])
	assert_false(shell._target_pick.is_picking())
	assert_false(shell._canvas.is_face_pick_mode())
	assert_false(shell._target_ops.panel.target_row().pick_button().button_pressed)
	assert_eq(shell._canvas.highlights.target_faces(), [f[0]] as Array[int])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 2, "the selection was not touched")
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, f[1]))


## A click that misses every shape while armed does nothing -- no deselect, no box, no drag -- and stays
## armed. Unarmed, the same click clears the selection (ToolController's empty-click rule): the control.
func test_a_missed_click_while_armed_keeps_the_selection_and_stays_armed() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	var v: int = shell._history.version()
	_canvas_click(shell, Vector2i(60, 60))
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 0, "control: unarmed, a miss deselects")
	_select_faces(shell, [f[0], f[1]] as Array[int])
	shell._target_pick.set_picking(true)
	_canvas_click(shell, Vector2i(60, 60))
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 2)
	assert_true(shell._target_pick.is_picking(), "a miss stays armed")
	assert_eq(shell._target_pick.target(), -1)
	assert_eq(shell._history.version(), v)


func test_escape_disarms_the_pick_first_then_closes_the_panel() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_pick.set_picking(true)
	shell._on_escape()
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._target_ops.panel.visible, "the first Esc only backs out of the pick")
	assert_false(shell._canvas.is_face_pick_mode())
	shell._on_escape()
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_false(shell._history.can_undo(), "nothing was ever mutated")


func test_a_right_click_while_armed_cancels_the_pick_only() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_pick.set_picking(true)
	_canvas_click(shell, Vector2i(2, 2), MOUSE_BUTTON_RIGHT)
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._target_ops.panel.visible)
	assert_eq(shell._target_pick.target(), -1)


## A tool or mode change ends an armed pick, but the panel stays open and says what is missing.
func test_a_mode_change_disarms_the_pick_and_the_panel_asks_for_face_or_shape_mode() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_pick.set_picking(true)
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._target_ops.panel.visible)
	await _await_frames(2)  # the re-plan is deferred
	assert_contains(shell._target_ops.panel.note_label().text, "Face or Shape mode")
	assert_true(shell._target_ops.panel.apply_button().disabled)


func test_the_target_is_dropped_when_its_shape_is_deleted() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	shell._ctx.begin_change()
	CompoundOps.delete_parts(shell._doc, [f[1]] as Array[int])
	shell._ctx.end_change()
	assert_eq(shell._target_pick.target(), -1)
	assert_empty(shell._canvas.highlights.target_faces())
	assert_true(shell._target_ops.panel.visible)


## The panel joins the top-left group: opening a sibling closes it, and it closes the sibling.
func test_the_grow_panel_is_mutually_exclusive_with_the_other_top_left_overlays() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	_open_plain_subtract(shell)
	assert_false(shell._target_ops.panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_true(shell._subtract.panel.visible)
	_open_grow(shell)
	assert_true(shell._target_ops.panel.visible)
	assert_false(shell._subtract.panel.visible)
	shell._close_op_pages()
	assert_false(shell._target_ops.panel.visible)


func test_grow_logs_open_target_and_apply() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	LogCapture.start(true)
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	shell._target_ops.apply()
	assert_eq(LogCapture.lines("[grow]"), PackedStringArray([
		"[grow] open sel=2",
		"[grow] target f%d" % f[0],
		"[grow] f%d <- 1 faces mode=keep seams=1" % f[0],
		"[grow] in=f%d minted=0" % f[1]]))
	_open_grow(shell)
	LogCapture.stop()
	LogCapture.start()
	shell._target_ops.cancel()
	assert_eq(LogCapture.lines("[grow]"), PackedStringArray(["[grow] cancel"]))


