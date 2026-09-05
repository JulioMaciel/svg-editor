extends "res://tests/framework/node_test_case.gd"
## Coordination-logic coverage for EditorShell -- the root UI coordinator that wires
## CanvasView/LayersPanel/ToolController/tools together. Deliberately scoped to the signal-handler
## glue (toolbar mode switches, Layers panel row clicks, layer/shape mutual exclusion) rather than
## window geometry, dialog construction, atlas export, or texture workspace behavior -- see
## CLAUDE.md's per-feature docs for those. Grow incrementally rather than chasing full coverage of
## this 3500+ line file in one pass.
##
## EditorShell._store_path()/_projects_dir() read through Settings (see SettingsKeys
## .EDITOR_STORE_PATH/.EDITOR_PROJECTS_DIR) specifically so a test can point them at a path that
## doesn't exist -- AssetStoreIO.open() (documents/asset_store_io.gd) returns a fresh empty
## AssetStore for a missing file, and Autosaver never writes until something's actually dirty, so
## mounting a shell in a test never touches real disk. _ready() also unconditionally re-enables
## DebugLog off Settings (default true) -- before_test()/after_test() force it back off around
## test_runner.gd's own suite-wide DebugLog.set_enabled(false), so a mounted shell can't leak real
## _logs/ writes into the rest of the run.


func before_test() -> void:
	super.before_test()
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, "user://svgedit_tmp_test/library.svgartdb")
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, false)


func after_test() -> void:
	DebugLog.set_enabled(false)  # belt-and-suspenders: undo _ready()'s re-enable even if a test fails before reaching teardown
	super.after_test()


func _mount_shell() -> EditorShell:
	var shell: EditorShell = _mount(EditorShell.new())
	await _await_frames(3)  # settles _ready()'s post-await tail (_restore_window_state -> _schedule_startup_refit)
	return shell


func test_toolbar_switch_to_vertex_mode_clears_selection() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._selection.is_empty())
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)


func test_toolbar_switch_to_shape_mode_keeps_selection() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)


func test_layer_row_click_switches_to_layer_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._on_layer_select(layer_id)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)


func test_shape_row_click_switches_to_shape_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._on_layer_shape_select(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)


## Drives the real, mounted LayersPanel's own row-click handlers (not editor_shell's directly) so
## this exercises the full signal chain: LayersPanel's own multi-select dicts -> its
## panel_selection_changed/shape_select_requested signals -> editor_shell's handlers -> _selection
## and _tools.edit_mode(). LayersPanel's own dict-level mutual exclusion is already covered in
## isolation by layers_panel_test.gd; this confirms it still holds end-to-end through the real
## coordinator wiring.
func test_selecting_layer_deselects_shape_and_vice_versa() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._layers._on_shape_row_selected(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	shell._layers._on_layer_row_selected(layer_id)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_true(shell._layers._selected_shape_keys.is_empty())


## Regression (2026-09-05): picking a layer row left CanvasView's edit focus EMPTY, which means "no
## restriction" -- so Vertex mode went on drawing every other layer's handles too. A layer row now
## scopes focus to its own (and its sub-layers') vertices, while still NOT arming SelectionModel.
func test_selecting_layer_scopes_canvas_edit_focus_without_selecting_its_geometry() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var other := shell._doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var sub := shell._doc.layers.add_sub_layer(layer_id, "Group")
	var sub_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, sub, Color.BLUE)
	var other_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, other, Color.GREEN)
	shell._layers._on_layer_row_selected(layer_id)

	assert_true(shell._canvas.has_edit_focus())
	for v in shell._doc.faces.get_face(fid).loop:
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
	for v in shell._doc.faces.get_face(sub_fid).loop:
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
	for v in shell._doc.faces.get_face(other_fid).loop:
		assert_false(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
	assert_true(shell._selection.is_empty())  # focus only -- a layer click must not arm paint/nudge


## --- Parent-name pattern coordination (TopologyOps.shape_uses_parent_name) ----------------------

func test_shape_use_parent_name_requested_accepts_when_no_conflict() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(fid, "left")
	shell._on_shape_use_parent_name_requested(fid, true)
	assert_true(shell._doc.faces.get_use_parent_name(fid))


func test_shape_use_parent_name_requested_rejected_when_it_would_collide() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_use_parent_name(a, true)
	shell._doc.faces.set_side(b, "left")
	shell._on_shape_use_parent_name_requested(b, true)
	assert_false(shell._doc.faces.get_use_parent_name(b))


func test_force_children_names_requested_accepts_when_no_conflict() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_side(b, "right")
	shell._on_force_children_names_requested(layer_id, true)
	assert_true(shell._doc.layers.get_force_children_names(layer_id))


func test_force_children_names_requested_rejected_when_children_share_tags() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_side(b, "left")
	shell._on_force_children_names_requested(layer_id, true)
	assert_false(shell._doc.layers.get_force_children_names(layer_id))


func test_shape_side_requested_rejected_when_candidate_tags_would_collide() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_use_parent_name(a, true)
	shell._doc.faces.set_use_parent_name(b, true)
	shell._on_shape_side_requested(b, "h", "left")
	assert_eq(shell._doc.faces.get_side(b), "")


func test_shape_rename_requested_clears_use_parent_name() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(fid, "left")
	shell._doc.faces.set_use_parent_name(fid, true)
	shell._on_shape_rename_requested(fid, "Custom Name")
	assert_false(shell._doc.faces.get_use_parent_name(fid))
	assert_eq(shell._doc.faces.get_face(fid).name, "Custom Name")


## --- WASD nudge + Component Instance movement (see .claude/docs/COMPONENTS.md's "Moving an
## instance" -- same redirect EditTool's drag uses, see edit_tool_test.gd's own coverage) ----------

func test_nudge_moves_whole_shape_instance_via_offset() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(shell._doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(shell._doc, fid)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	var comp := TopologyOps.shape_component(shell._doc, inst)
	for v in comp["vertices"]:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	shell._nudge(Vector2i(1, 0))
	assert_eq(shell._doc.faces.get_face(inst).instance_offset, Vector2(7.1, 7))


func test_nudge_moves_whole_layer_instance_via_offset() -> void:
	var shell := await _mount_shell()
	var master := shell._doc.layers.add("head")
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, master, Color.RED)  # corners (6,6)-(10,10)
	ComponentOps.set_component_master(shell._doc, master, true)
	var inst := ComponentOps.add_instance(shell._doc, master)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	var comp := TopologyOps.layer_component(shell._doc, inst)
	for v in comp["vertices"]:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	shell._nudge(Vector2i(0, -1))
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
	var comp := TopologyOps.layer_component(shell._doc, inst)  # just the root's own face, not the sub
	for v in comp["vertices"]:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	shell._nudge(Vector2i(1, 1))
	assert_eq(shell._doc.layers.get_layer(inst).instance_offset, Vector2(7.1, 7.1))
