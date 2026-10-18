extends "res://tests/framework/shell_test_case.gd"
## HolesController: Make Hole / Release Hole on the grid -- gates, one undo step, refusals that push nothing and
## reach the status line, the toolbar buttons, the session-log lines.

const HolesFixture := preload("res://tests/framework/holes_fixture.gd")


## A big square with a small one inside it (on top, the way Make Hole expects), the small one selected in Shape mode.
func _nested(shell: EditorShell) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var big := HolesFixture.square(shell._doc, layer, Vector2i(0, 0), 12, Color.RED)
	var small := HolesFixture.square(shell._doc, layer, Vector2i(4, 4), 4, Color.BLUE)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.select_only(SelectionModel.Kind.FACE, small)
	await _await_frames(2)
	return {"big": big, "small": small}


func _status_text(shell: EditorShell) -> String:
	return shell._status._action_result.text


func test_make_hole_is_one_undo_step_and_selects_the_encloser() -> void:
	var shell := await _mount_shell()
	var f := await _nested(shell)
	var v0 := shell._history.version()
	shell._holes.make_hole()
	assert_eq(shell._history.version(), v0 + 1)
	assert_false(shell._doc.faces.has(f["small"]))
	assert_eq(shell._doc.faces.get_face(f["big"]).holes.size(), 1)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, f["big"]))
	shell._undo()
	assert_true(shell._doc.faces.has(f["small"]))
	assert_eq(shell._doc.faces.get_face(f["big"]).holes.size(), 0)


func test_a_refused_make_hole_pushes_no_undo_step_and_reaches_the_status_line() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var lone := HolesFixture.square(shell._doc, layer, Vector2i(0, 0), 4, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.select_only(SelectionModel.Kind.FACE, lone)
	var v0 := shell._history.version()
	var before := JSON.stringify(shell._doc.snapshot())
	shell._holes.make_hole()
	assert_eq(shell._history.version(), v0)
	assert_eq(JSON.stringify(shell._doc.snapshot()), before)
	assert_contains(_status_text(shell), "Make Hole:")
	assert_contains(_status_text(shell), "no shape beneath")


func test_release_hole_turns_every_hole_into_a_shape_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var d := HolesFixture.donut(shell._doc, layer, Vector2i(0, 0), 12, 4, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.select_only(SelectionModel.Kind.FACE, d["face"])
	var v0 := shell._history.version()
	shell._holes.release_holes()
	assert_eq(shell._history.version(), v0 + 1)
	assert_eq(shell._doc.faces.get_face(d["face"]).holes.size(), 0)
	assert_eq(shell._doc.faces.ids().size(), 2)
	shell._undo()
	assert_eq(shell._doc.faces.get_face(d["face"]).holes.size(), 1)
	assert_eq(shell._doc.faces.ids().size(), 1)


func test_release_from_a_vertex_on_the_hole_ring() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var d := HolesFixture.donut(shell._doc, layer, Vector2i(0, 0), 12, 4, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, (d["hole"] as PackedInt32Array)[0])
	shell._holes.refresh_enabled()
	assert_false(shell._toolbar._release_hole_btn.disabled)
	shell._holes.release_holes()
	assert_eq(shell._doc.faces.get_face(d["face"]).holes.size(), 0)


func test_the_buttons_follow_the_selection() -> void:
	var shell := await _mount_shell()
	var f := await _nested(shell)
	shell._holes.refresh_enabled()
	assert_false(shell._toolbar._make_hole_btn.disabled)
	assert_true(shell._toolbar._release_hole_btn.disabled)
	shell._selection.clear()
	shell._holes.refresh_enabled()
	assert_true(shell._toolbar._make_hole_btn.disabled)
	shell._selection.select_only(SelectionModel.Kind.FACE, f["small"])
	shell._toolbar._make_hole_btn.pressed.emit()
	assert_eq(shell._doc.faces.get_face(f["big"]).holes.size(), 1)
	shell._selection.select_only(SelectionModel.Kind.FACE, f["big"])
	shell._holes.refresh_enabled()
	assert_false(shell._toolbar._release_hole_btn.disabled)


func test_the_layers_panel_menu_acts_on_its_rows_in_any_edit_mode() -> void:
	var shell := await _mount_shell()
	var f := await _nested(shell)
	shell._router.on_toolbar(ToolBar.Btn.VERTEX)  # no FACE selection: the row seed is what counts
	shell._holes.make_hole_for([f["small"]] as Array[int])
	assert_eq(shell._doc.faces.get_face(f["big"]).holes.size(), 1)
	shell._holes.release_holes_for([f["big"]] as Array[int])
	assert_eq(shell._doc.faces.get_face(f["big"]).holes.size(), 0)


func test_make_and_release_log_compact_lines() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	var shell: EditorShell = s["shell"]
	var f := await _nested(shell)
	shell._holes.make_hole()
	assert_eq(LogCapture.lines("[hole]"), PackedStringArray(["[hole] make f%d -> f%d holes=1" % [f["small"], f["big"]]]))
	shell._holes.release_holes_for([f["big"]] as Array[int])
	assert_size(LogCapture.lines("[hole] release"), 1)
	shell._holes.make_hole_for([f["big"]] as Array[int])  # nothing beneath the big one
	assert_size(LogCapture.lines("[hole] make refused"), 1)
