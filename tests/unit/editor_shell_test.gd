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


## The cutter `_open_plain_subtract` picks once the panel is open -- set by `_two_subtract_doc`, -1 = none.
var _cutter_to_pick := -1


func before_test() -> void:
	super.before_test()
	_cutter_to_pick = -1
	_rmtree("user://svgedit_tmp_test")  # a couple of Open-SVG tests below write real fixture files/store entries here
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, "user://svgedit_tmp_test/library.svgartdb")
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, false)


func after_test() -> void:
	DebugLog.set_enabled(false)  # belt-and-suspenders: undo _ready()'s re-enable even if a test fails before reaching teardown
	LogCapture.stop()  # restores the live log dir -- the verbose-trail and toolbar-log tests redirect it
	super.after_test()


func _mount_shell() -> EditorShell:
	var shell: EditorShell = _mount(EditorShell.new())
	await _await_frames(3)  # settles _ready()'s post-await tail (_restore_window_state -> _schedule_startup_refit)
	return shell


## Switching into Vertex mode with a single whole shape selected (a Face/Shape-mode click, e.g.)
## must NOT lose that shape -- it goes through LayersPanel.select_shape (same as _on_shape_created),
## which keeps the row highlighted (_selected_shape_keys) and scopes CanvasView's edit focus down to
## just that shape's own vertices, rather than discarding it and showing every shape's handles. Real
## bug: the plain _selection.clear() this replaced dropped the Layers panel highlight entirely.
func test_toolbar_switch_to_vertex_mode_scopes_focus_to_selected_shape() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid]))
	var loop := shell._doc.faces.get_face(fid).loop
	for v in loop:
		assert_true(shell._canvas._edit_focus_vertices.has(int(v)))


## Vertex mode never starts with vertices already selected. Real bug: switching Shape -> Vertex with
## a shape selected mirrored the whole shape (every vertex) into the selection via select_shape, so a
## press on one handle dragged the whole shape.
func test_toolbar_switch_from_shape_to_vertex_mode_selects_no_vertex() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	var comp := TopologyOps.shape_component(shell._doc, fid)
	shell._selection.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["faces"]), PackedInt32Array())
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)
	assert_empty(shell._selection.of_kind(SelectionModel.Kind.VERTEX))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))  # the Paint panel still targets it


## A freshly dropped shape hands off to Vertex mode selected and focused, but with no vertex
## selected -- same rule as the toolbar switch above.
func test_new_shape_lands_in_vertex_mode_with_no_vertex_selected() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._on_toolbar(ToolBar.Btn.ADD_SQUARE)
	shell._tools.add_tool().on_pressed(Vector2i(8, 8), false)
	var fid: int = shell._doc.faces.ids()[0]
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid]))
	assert_empty(shell._selection.of_kind(SelectionModel.Kind.VERTEX))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))


## No shape selected (or a selection ambiguous across more than one connected shape) has nothing to
## scope onto -- falls back to the old plain clear rather than guessing.
func test_toolbar_switch_to_vertex_mode_clears_selection_with_nothing_to_scope() -> void:
	var shell := await _mount_shell()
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


## A Layers-panel row click keeps the live Edit mode (user rule, 2026-09-29) -- see LAYERS_PANEL.md
## "Edit focus ≠ selection".
func test_layer_row_click_keeps_the_live_edit_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._on_layer_select(layer_id)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)


func test_shape_row_click_keeps_the_live_edit_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.EDGE)
	shell._on_layer_shape_select(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.EDGE)


## With no Edit mode live (another tool active, or editing toggled off) a row click still switches
## to the mode matching the row, as before.
func test_layer_row_click_falls_back_to_layer_mode_with_another_tool_active() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._tools.set_active(ToolController.Id.ADD)
	shell._on_layer_select(layer_id)
	assert_eq(shell._tools.active_id(), ToolController.Id.EDIT)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)


func test_shape_row_click_falls_back_to_shape_mode_with_editing_off() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._tools.deactivate_all()
	shell._layers._on_shape_row_selected(layer_id, fid)
	assert_eq(shell._tools.active_id(), ToolController.Id.EDIT)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))  # the whole row, Shape's pick


## End-to-end through the real panel row handler: Vertex mode stays, and the row's own vertices --
## only them -- become the selection, with the edit focus scoped onto the shape.
func test_shape_row_click_in_vertex_mode_selects_only_its_vertices() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._layers._on_shape_row_selected(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)
	for v in shell._doc.faces.get_face(fid).loop:
		assert_true(shell._selection.has(SelectionModel.Kind.VERTEX, int(v)))
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
	assert_true(shell._selection.of_kind(SelectionModel.Kind.FACE).is_empty())
	assert_true(shell._selection.of_kind(SelectionModel.Kind.EDGE).is_empty())


## Layer mode: a shape row picks the whole layer it lives on, like a Layer-mode canvas click.
func test_shape_row_click_in_layer_mode_selects_its_whole_layer() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var other := shell._doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var fid2 := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, layer_id, Color.RED)
	var other_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, other, Color.GREEN)
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_shape_row_selected(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid2))
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, other_fid))


## Drives the real, mounted LayersPanel's own row-click handlers (not editor_shell's directly) so
## this exercises the full signal chain: LayersPanel's own multi-select dicts -> its
## panel_selection_changed/shape_select_requested signals -> editor_shell's handlers -> _selection
## and _tools.edit_mode(). LayersPanel's own dict-level mutual exclusion is already covered in
## isolation by layers_panel_test.gd; this confirms it still holds end-to-end through the real
## coordinator wiring.
func test_selecting_layer_deselects_shape_and_vice_versa() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var other := shell._doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.SHAPE)
	shell._layers._on_shape_row_selected(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	shell._layers._on_layer_row_selected(other)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_true(shell._layers._selected_shape_keys.is_empty())


## Two squares on `layer` meeting at ONE shared vertex (the corner at (4,4)): `[left_face, right_face]`.
func _corner_pair(doc: AssetDocument, layer: int) -> Array[int]:
	var shared := doc.vertices.add(Vector2(4, 4))
	var left := PackedInt32Array([doc.vertices.add(Vector2(0, 0)), doc.vertices.add(Vector2(4, 0)), shared,
		doc.vertices.add(Vector2(0, 4))])
	var right := PackedInt32Array([shared, doc.vertices.add(Vector2(8, 4)), doc.vertices.add(Vector2(8, 8)),
		doc.vertices.add(Vector2(4, 8))])
	var out: Array[int] = []
	for loop in [left, right]:
		for i in loop.size():
			TopologyOps.connect_vertices(doc, loop[i], loop[(i + 1) % loop.size()], layer)
		out.append(doc.faces.add(loop, layer, Color.BROWN))
	return out


## Seed ids of the shape rows the Layers panel draws highlighted, ascending.
func _lit_seeds(shell: EditorShell) -> Array[int]:
	var out: Array[int] = []
	for child in shell._layers._items():
		var item := child as ShapeItem
		if item != null and item.is_row_active():
			out.append(item.seed_id)
	out.sort()
	return out


## Regression (2026-10-02): a click on Shape 1's Layers-panel row selected only Shape 1 (the session log read
## `[sel] f374`), yet the dock also highlighted Shapes 4 and 5, which touched it at one corner each. The row click
## selects every vertex of the shape, and a shared vertex used to "own" the neighbour's row -- in Shape mode and in
## Vertex mode alike.
func test_row_click_highlights_only_that_row_not_a_shape_sharing_a_corner() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var pair := _corner_pair(shell._doc, layer_id)
	shell._refresh_layers()
	for mode: int in [EditTool.Mode.SHAPE, EditTool.Mode.VERTEX]:
		shell._tools.set_edit_mode(mode)
		shell._layers._on_shape_row_selected(layer_id, pair[0])
		await _await_frames(3)
		assert_eq(_lit_seeds(shell), [pair[0]], "mode %d" % mode)
	shell._tools.set_edit_mode(EditTool.Mode.SHAPE)
	shell._layers._on_shape_row_selected(layer_id, pair[0])
	await _await_frames(3)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [pair[0]], "the selection held only that shape")


## The vertices of face `fid` that face `other` does not use -- what only `fid` owns of a `_corner_pair`.
func _private_vertices(doc: AssetDocument, fid: int, other: int) -> Array[int]:
	var out: Array[int] = []
	var theirs := doc.faces.get_face(other).loop
	for v in doc.faces.get_face(fid).loop:
		if not theirs.has(v):
			out.append(int(v))
	return out


## Regression (2026-10-02): a shape row's edit focus flooded through shared vertices, so picking Shape 1 in the
## Layers panel left Shapes 4 and 5 -- each touching it at one corner -- with every handle, hover and click in
## Vertex mode. Only the picked shape's own handles draw and answer.
func test_row_click_in_vertex_mode_scopes_handles_to_that_shape_not_a_shape_sharing_a_corner() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var pair := _corner_pair(shell._doc, layer_id)
	shell._refresh_layers()
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._layers._on_shape_row_selected(layer_id, pair[0])
	for v in shell._doc.faces.get_face(pair[0]).loop:
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
	for v in _private_vertices(shell._doc, pair[1], pair[0]):
		assert_false(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, v), "the neighbour's own corner")
	assert_false(shell._canvas.is_in_edit_scope(SelectionModel.Kind.FACE, pair[1]))


## Edge and Curve mode draw their edges as the wireframe: a Layers-panel pick leaves only the picked shape's
## ring, and releasing the pick (empty canvas, `clear_selection`) brings every shape's back.
func test_row_click_in_edge_and_curve_mode_wireframes_only_that_shape() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var pair := _corner_pair(shell._doc, layer_id)
	TopologyOps.add_default_shape(shell._doc, Vector2i(14, 3), 2, layer_id, Color.RED)
	shell._refresh_layers()
	for mode: int in [EditTool.Mode.EDGE, EditTool.Mode.CURVE]:
		shell._tools.set_edit_mode(mode)
		await _await_frames(3)
		assert_eq(shell._canvas.view_wire_path_count(), 3, "nothing picked: every shape, mode %d" % mode)
		shell._layers._on_shape_row_selected(layer_id, pair[0])
		await _await_frames(3)
		assert_eq(shell._canvas.view_wire_path_count(), 1, "only the picked shape, mode %d" % mode)
		shell._layers.clear_selection()
		await _await_frames(3)
		assert_eq(shell._canvas.view_wire_path_count(), 3, "pick released, mode %d" % mode)


## A Shape-mode click on a shape linked to another floods both into the selection, the clicked one the anchor.
## Switching to Vertex mode hands THAT shape -- not the lowest-id shape of the cluster -- to the Layers panel,
## so its handles are the ones that draw.
func test_toolbar_switch_to_vertex_mode_focuses_the_clicked_shape_of_a_linked_cluster() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var pair := _corner_pair(shell._doc, layer_id)
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	var comp := TopologyOps.connected_component(shell._doc, SelectionModel.Kind.FACE, pair[1])
	shell._selection.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["faces"]), PackedInt32Array(), pair[1])
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, pair[1]]), "the clicked shape's row")
	for v in shell._doc.faces.get_face(pair[1]).loop:
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
	for v in _private_vertices(shell._doc, pair[0], pair[1]):
		assert_false(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, v), "the cluster's other shape")


## Regression (2026-09-05): picking a layer row left CanvasView's edit focus EMPTY, which means "no
## restriction" -- so Vertex mode went on drawing every other layer's handles too. A layer row
## scopes focus to its own (and its sub-layers') vertices; in Vertex mode those same vertices -- and
## no other layer's -- become the selection.
func test_layer_row_click_in_vertex_mode_scopes_focus_and_selects_its_vertices() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var other := shell._doc.layers.add("Other")
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var sub := shell._doc.layers.add_sub_layer(layer_id, "Group")
	var sub_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, sub, Color.BLUE)
	var other_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, other, Color.GREEN)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._layers._on_layer_row_selected(layer_id)

	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)
	assert_true(shell._canvas.has_edit_focus())
	for v in shell._doc.faces.get_face(fid).loop:
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
		assert_true(shell._selection.has(SelectionModel.Kind.VERTEX, int(v)))
	for v in shell._doc.faces.get_face(sub_fid).loop:
		assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
		assert_true(shell._selection.has(SelectionModel.Kind.VERTEX, int(v)))
	for v in shell._doc.faces.get_face(other_fid).loop:
		assert_false(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, int(v)))
		assert_false(shell._selection.has(SelectionModel.Kind.VERTEX, int(v)))
	assert_true(shell._selection.of_kind(SelectionModel.Kind.FACE).is_empty())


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


## Full-path name uniqueness (see .claude/docs/NAME_UNIQUENESS.md): renaming a shape to a name
## already used by a sibling in the same layer auto-suffixes instead of colliding.
func test_shape_rename_requested_dedupes_against_sibling_in_same_layer() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(9, 4), 2, layer_id, Color.RED)
	shell._doc.faces.get_face(a).name = "Wing"
	shell._on_shape_rename_requested(b, "Wing")
	assert_eq(shell._doc.faces.get_face(b).name, "Wing_2")


## A shape currently using the parent-name pattern is excluded from the comparison -- its
## uniqueness is already governed by the (side, side_v, side_r) tag tuple, and siblings under that
## pattern are meant to share the same displayed text (see CLAUDE.md "Parent-name pattern").
func test_shape_rename_requested_skips_dedupe_against_parent_name_pattern_sibling() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(9, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_use_parent_name(a, true)
	shell._doc.faces.get_face(a).name = "Wing"  # leftover text, not displayed while the flag is on
	shell._on_shape_rename_requested(b, "Wing")
	assert_eq(shell._doc.faces.get_face(b).name, "Wing")


## Same rule for a layer rename: colliding with a sibling that shares the SAME (side, side_v,
## side_r) tuple (most commonly both untagged) auto-suffixes.
func test_layer_rename_dedupes_against_untagged_sibling() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("Other")
	shell._on_layer_rename(a, "Body")
	shell._on_layer_rename(b, "Body")
	assert_eq(shell._doc.layers.get_layer(b).name, "Body_2")


## A tagged pair (e.g. "eye" left / "eye" right) is the INTENTIONAL directional-duplicate pattern --
## identical text distinguished by the row's own side badge, not a collision. See CLAUDE.md
## "Directional duplicate naming".
func test_layer_rename_does_not_dedupe_against_differently_tagged_sibling() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("Other")
	shell._doc.layers.set_side(a, "left")
	shell._doc.layers.set_side(b, "right")
	shell._on_layer_rename(a, "eye")
	shell._on_layer_rename(b, "eye")
	assert_eq(shell._doc.layers.get_layer(b).name, "eye")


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
	shell._nudge(Vector2i(1, 0))
	assert_eq(doc.vertices.get_pos(corners[0]), Vector2(4.1, 4))
	assert_eq(doc.vertices.get_pos(corners[1]), Vector2(4.1, 4))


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


## --- Layer mode: Flip + the canvas right-click layer z-order menu --------------------------------

## Flip Shape and Mirror Shape both cover Layer mode: flip_shape reflects whatever it's handed, and
## ShapeMirror pairs a layer's separate shapes across the axis instead of splicing one bbox half onto
## every one of them.
func test_flip_and_mirror_are_enabled_in_layer_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_toolbar(ToolBar.Btn.LAYER)
	assert_true(shell._flip_shape_mode_active())
	assert_true(shell._mirror_shape_mode_active())


## A shape whose right side is wrong: apexes on x = 5, left corners at x = 0, right ones at x = 9.
func _lopsided_hexagon(doc: AssetDocument) -> int:
	var layer: int = doc.layers.order()[0]
	var pts: Array[Vector2] = [Vector2(5, 0), Vector2(9, 3), Vector2(9, 7), Vector2(5, 10), Vector2(0, 7), Vector2(0, 3)]
	var loop := PackedInt32Array()
	for p in pts:
		loop.append(doc.vertices.add(p))
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	return doc.faces.add(loop, layer, Color.RED)


## Hovering a direction in the Mirror Shape popup arms the in-place ghost with the axis dashed
## through it; leaving the button clears it and leaves the document untouched.
func test_mirror_hover_previews_and_leaving_clears() -> void:
	var shell := await _mount_shell()
	var fid := _lopsided_hexagon(shell._doc)
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var before := JSON.stringify(shell._doc.snapshot())
	shell._on_mirror_shape_hovered(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_true(shell._canvas.has_shape_ghost())
	var axis := shell._canvas.ghost_axis()
	assert_eq(axis[0].x, 5.0)
	assert_eq(axis[1].x, 5.0)
	assert_true(shell._canvas.selection_outline_hidden())
	shell._on_mirror_shape_hovered(-1)
	assert_false(shell._canvas.has_shape_ghost())
	assert_false(shell._canvas.selection_outline_hidden())
	assert_eq(JSON.stringify(shell._doc.snapshot()), before)


## Committing is exactly one undo step, and undoing it restores the wrong side.
func test_mirror_commit_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _lopsided_hexagon(shell._doc)
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var v0 := shell._history.version()
	shell._on_mirror_shape_requested(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(shell._history.version(), v0 + 1)
	var pts: Array[Vector2] = []
	for v in shell._doc.faces.get_face(fid).loop:
		pts.append(shell._doc.vertices.get_pos(int(v)))
	assert_true(pts.has(Vector2(10, 3)))
	assert_true(shell._selection.of_kind(SelectionModel.Kind.FACE).has(fid))
	shell._undo()
	pts.clear()
	for v in shell._doc.faces.get_face(fid).loop:
		pts.append(shell._doc.vertices.get_pos(int(v)))
	assert_true(pts.has(Vector2(9, 3)))


## A selection with nothing to mirror pushes no undo step (the refusal is checked first).
func test_mirror_refusal_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var fid := _lopsided_hexagon(shell._doc)
	shell._doc.layers.set_locked(layer, true)
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var v0 := shell._history.version()
	shell._on_mirror_shape_requested(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	assert_eq(shell._history.version(), v0)


func test_flip_in_layer_mode_flips_every_shape_on_the_layer() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)   # x 4..12
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(24, 8), 4, layer_id, Color.BLUE)  # x 20..28
	var comp := TopologyOps.layer_component(shell._doc, layer_id)
	for f in comp["faces"]:
		shell._selection.add(SelectionModel.Kind.FACE, int(f))
	for e in comp["edges"]:
		shell._selection.add(SelectionModel.Kind.EDGE, int(e))
	shell._on_toolbar(ToolBar.Btn.LAYER)
	shell._on_flip_shape_requested(TopologyOps.FlipDir.HORIZONTAL)
	# Both shapes reflect about the LAYER's combined bbox (x 4..28, axis2 = 32), so they swap sides.
	assert_eq(_face_bbox_x(shell._doc, a), Vector2(20, 28))
	assert_eq(_face_bbox_x(shell._doc, b), Vector2(4, 12))


func _face_bbox_x(doc: AssetDocument, fid: int) -> Vector2:
	var lo := INF
	var hi := -INF
	for v in doc.faces.get_face(fid).loop:
		var x := doc.vertices.get_pos(int(v)).x
		lo = minf(lo, x)
		hi = maxf(hi, x)
	return Vector2(lo, hi)


## The Layer-mode right-click menu reorders the whole LAYER (the Face/Shape menu's within-layer
## face ordering does nothing when every face on the layer is selected).
func test_layer_arrange_menu_action_reorders_the_selected_layer() -> void:
	var shell := await _mount_shell()
	var bottom: int = shell._doc.layers.order()[0]
	var top := shell._doc.layers.add()
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, bottom, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	assert_eq(shell._selected_layer_ids(), [bottom])
	shell._on_layer_arrange_menu_action(0)  # Bring Layer to Front
	assert_eq(shell._doc.layers.order(), [top, bottom])
	shell._on_layer_arrange_menu_action(3)  # Send Layer to Back
	assert_eq(shell._doc.layers.order(), [bottom, top])


## A layer already at that end mutates nothing, so it must not push an undo step either (same
## "a no-op costs no undo step" rule EditTool's lazy change-open follows).
func test_layer_arrange_menu_action_at_the_end_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var bottom: int = shell._doc.layers.order()[0]
	shell._doc.layers.add()
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, bottom, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._history.clear()
	shell._on_layer_arrange_menu_action(3)  # already at the back
	assert_false(shell._history.can_undo())
	shell._on_layer_arrange_menu_action(0)  # a real move
	assert_true(shell._history.can_undo())


## Undoing a Layer-mode z-order move restores the document: the step must carry a full history
## entry ({"doc","ui"}), not a bare snapshot (which loaded as an empty document on undo).
func test_layer_arrange_menu_action_undo_restores_the_document() -> void:
	var shell := await _mount_shell()
	var bottom: int = shell._doc.layers.order()[0]
	var top := shell._doc.layers.add()
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, bottom, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._history.clear()
	shell._on_layer_arrange_menu_action(0)  # Bring Layer to Front
	assert_eq(shell._doc.layers.order(), [top, bottom])
	shell._undo()
	assert_eq(shell._doc.layers.order(), [bottom, top])
	assert_not_null(shell._doc.faces.get_face(fid))


## Two curved edges lying on top of the selected one (coincident by position, not by vertex id).
## Returns {"target", "first", "second"} edge ids, the last two id-sorted the way
## CurveMatch.sources() hands them back.
func _seed_coincident_curves(shell: EditorShell) -> Dictionary:
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	var a1 := doc.vertices.add(Vector2i(0, 0))
	var b1 := doc.vertices.add(Vector2i(10, 0))
	var target := doc.edges.add(a1, b1, layer)
	var a2 := doc.vertices.add(Vector2i(0, 0))
	var b2 := doc.vertices.add(Vector2i(10, 0))
	var first := doc.edges.add(a2, b2, layer)
	var fe := doc.edges.get_edge(first)
	fe.curve = EdgeData.CurveKind.QUAD
	fe.cp1 = Vector2(0, 3)
	var a3 := doc.vertices.add(Vector2i(0, 0))
	var b3 := doc.vertices.add(Vector2i(10, 0))
	var second := doc.edges.add(a3, b3, layer)
	var se := doc.edges.get_edge(second)
	se.curve = EdgeData.CurveKind.QUAD
	se.cp1 = Vector2(0, -2)
	return {"target": target, "first": first, "second": second}


## Each click applies the next coincident curve and wraps -- the "[N]" rotation CurveKindPanel's
## label advertises.
func test_curve_match_rotates_through_every_coincident_curve() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	shell._selection.add(SelectionModel.Kind.EDGE, ids["target"])
	var target: EdgeData = shell._doc.edges.get_edge(ids["target"])
	shell._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, 3))
	shell._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, -2))
	shell._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, 3))


## The rotation counts against ONE edge: selecting a different edge restarts it at the first
## candidate rather than resuming mid-cycle.
func test_curve_match_rotation_restarts_on_a_new_selection() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	shell._curve_kind_panel.visible = true  # the reset lives in _sync_curve_kind_panel, which no-ops on a hidden panel exactly as it does outside Curve mode
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["target"])
	shell._on_curve_match_requested()  # applied candidate 1, index now on candidate 2
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["first"])
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["target"])
	shell._on_curve_match_requested()
	assert_eq(shell._doc.edges.get_edge(ids["target"]).cp1, Vector2(0, 3))


## Regression (the bug that made Match unreachable in practice): picking a shape in Shape mode
## selects EVERY edge of it, and Curve mode's click-to-select is a no-op on an already-selected edge
## -- so a one-edge-only rule left the button permanently greyed out. A multi-edge selection matches
## every edge that has a coincident curve, in one undo step.
func test_curve_match_runs_across_a_multi_edge_selection() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	# a second target, with its own (single) coincident partner
	var t2 := doc.edges.add(doc.vertices.add(Vector2i(0, 20)), doc.vertices.add(Vector2i(10, 20)), layer)
	var p2 := doc.edges.get_edge(doc.edges.add(doc.vertices.add(Vector2i(0, 20)), doc.vertices.add(Vector2i(10, 20)), layer))
	p2.curve = EdgeData.CurveKind.QUAD
	p2.cp1 = Vector2(0, 5)
	# ...and an edge with no partner at all, which must simply sit the click out
	var lonely := doc.edges.add(doc.vertices.add(Vector2i(0, 40)), doc.vertices.add(Vector2i(10, 40)), layer)
	shell._selection.add(SelectionModel.Kind.EDGE, ids["target"])
	shell._selection.add(SelectionModel.Kind.EDGE, t2)
	shell._selection.add(SelectionModel.Kind.EDGE, lonely)
	assert_eq(shell._curve_match_count(), 2)  # the busiest edge's candidate count
	shell._history.clear()
	shell._on_curve_match_requested()
	assert_eq(doc.edges.get_edge(ids["target"]).cp1, Vector2(0, 3))
	assert_eq(doc.edges.get_edge(t2).cp1, Vector2(0, 5))
	assert_eq(doc.edges.get_edge(lonely).curve, EdgeData.CurveKind.STRAIGHT)
	assert_true(shell._history.can_undo())


## With nothing selected (or nothing coincident selected) there is still nothing to match.
func test_curve_match_stays_dark_without_a_coincident_selection() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	var lonely := doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer)
	assert_eq(shell._curve_match_count(), 0)
	shell._selection.add(SelectionModel.Kind.EDGE, lonely)
	assert_eq(shell._curve_match_count(), 0)


## Re-applying a curve the edge already carries must not push an undo step (begin_change snapshots
## unconditionally), but the rotation still advances so the click isn't a dead end.
func test_curve_match_no_op_pushes_no_undo_step_but_still_rotates() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	var target: EdgeData = shell._doc.edges.get_edge(ids["target"])
	target.curve = EdgeData.CurveKind.QUAD
	target.cp1 = Vector2(0, 3)  # already exactly candidate 1
	shell._selection.add(SelectionModel.Kind.EDGE, ids["target"])
	shell._history.clear()
	shell._on_curve_match_requested()
	assert_false(shell._history.can_undo())
	shell._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, -2))
	assert_true(shell._history.can_undo())


## --- Curve panel Copy / Paste (CurveClipboard) ---------------------------------------------------

## Copy lifts the one selected edge's bow; Paste stamps it on the next selection, in one undo step.
func test_curve_copy_then_paste_transfers_the_bow() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	var src := doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer)
	var dst := doc.edges.add(doc.vertices.add(Vector2i(0, 6)), doc.vertices.add(Vector2i(10, 6)), layer)
	var s := doc.edges.get_edge(src)
	s.curve = EdgeData.CurveKind.QUAD
	s.cp1 = Vector2(0, -3)
	shell._selection.select_only(SelectionModel.Kind.EDGE, src)
	shell._on_curve_copy_requested()
	shell._selection.select_only(SelectionModel.Kind.EDGE, dst)
	shell._history.clear()
	shell._on_curve_paste_requested()
	assert_true(doc.edges.get_edge(dst).cp1.is_equal_approx(Vector2(0, -3)))
	assert_true(shell._history.can_undo())


## Nothing copied yet, or a paste that would change nothing -- neither may push an undo step
## (begin_change snapshots unconditionally).
func test_curve_paste_without_a_buffer_or_change_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	var eid := doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer)
	shell._selection.select_only(SelectionModel.Kind.EDGE, eid)
	shell._history.clear()
	shell._on_curve_paste_requested()  # empty buffer
	assert_false(shell._history.can_undo())
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)
	shell._on_curve_copy_requested()
	shell._on_curve_paste_requested()  # onto itself -- identical, so nothing changes
	assert_false(shell._history.can_undo())


## Copy needs exactly one edge to lift a curve from; Paste only needs the buffer plus any edge
## selection. The panel's greyed-out state follows both.
func test_curve_clipboard_button_state_follows_selection_and_buffer() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	var e1 := doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer)
	var e2 := doc.edges.add(doc.vertices.add(Vector2i(0, 6)), doc.vertices.add(Vector2i(10, 6)), layer)
	shell._curve_kind_panel.visible = true  # _sync_curve_kind_panel no-ops on a hidden panel, as outside Curve mode
	shell._selection.select_only(SelectionModel.Kind.EDGE, e1)
	assert_false(shell._curve_kind_panel.copy_button().disabled)
	assert_true(shell._curve_kind_panel.paste_button().disabled)  # nothing copied yet
	shell._on_curve_copy_requested()
	assert_false(shell._curve_kind_panel.paste_button().disabled)
	shell._selection.add(SelectionModel.Kind.EDGE, e2)
	assert_true(shell._curve_kind_panel.copy_button().disabled)  # 2 edges -- no single bow to lift
	assert_false(shell._curve_kind_panel.paste_button().disabled)
	shell._selection.clear()
	assert_true(shell._curve_kind_panel.paste_button().disabled)


## Regression: the whole Match Vertices path through the real Curve-mode UI -- toolbar switch (which
## is what makes the panel visible, and so what makes _sync_curve_kind_panel do anything), then a
## selection, then the button's actual enabled state.
func test_match_button_enables_in_curve_mode_for_a_coincident_curve() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	shell._on_toolbar(ToolBar.Btn.CURVE)
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["target"])
	assert_true(shell._curve_kind_panel.visible)
	assert_eq(shell._curve_match_count(), 2)
	assert_false(shell._curve_kind_panel.match_button().disabled)


## A shape dropped from the toolbar comes up already selected AND edit-focused: AddShapeTool's
## shape_added carries the new face + layer, the shell selects that row in the Layers panel, and the
## panel's own panel_selection_changed resolves it into CanvasView's edit focus + the real selection.
func test_added_shape_is_selected_and_focused() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._on_toolbar(ToolBar.Btn.ADD_SQUARE)
	shell._tools.add_tool().on_pressed(Vector2i(8, 8), false)
	await _await_frames(2)  # LayersPanel._deferred_refresh / _deferred_refresh_layers
	var fid: int = shell._doc.faces.ids()[0]
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid]))
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)  # unchanged hand-off to Vertex mode
	for v in shell._doc.faces.get_face(fid).loop:
		assert_true(shell._canvas._edit_focus_vertices.has(int(v)))


## Dropping a second shape re-selects only the new one -- the panel's multi-select is replaced, not
## extended, so edit focus follows the shape the user just made rather than accumulating.
func test_added_shape_replaces_previous_selection() -> void:
	var shell := await _mount_shell()
	shell._on_toolbar(ToolBar.Btn.ADD_SQUARE)
	shell._tools.add_tool().on_pressed(Vector2i(8, 8), false)
	shell._tools.add_tool().on_pressed(Vector2i(40, 40), false)
	await _await_frames(2)
	var ids: Array[int] = shell._doc.faces.ids()
	assert_eq(ids.size(), 2)
	assert_eq(shell._layers._selected_shape_keys.size(), 1)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, ids[1]))
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, ids[0]))


# --- Split: cuts a shape into two along a straight chord between 2 selected vertices ------------

func test_split_mode_active_only_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_false(shell._split_mode_active())
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._split_mode_active())


func test_split_enabled_for_two_non_adjacent_vertices_but_not_an_adjacent_pair() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	assert_eq(shell._split_target(), fid)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[1]))
	assert_eq(shell._split_target(), -1)


func test_on_split_requested_cuts_the_shape_and_undo_restores_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	var faces_before := shell._doc.faces.size()
	shell._on_split_requested()
	assert_eq(shell._doc.faces.size(), faces_before + 1)
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(fid))


## Both resulting halves come up selected (as FACEs) -- the split shouldn't leave the user looking
## at an empty selection, and since the halves now share no vertex, selecting one can never drag the
## other in along with it (see split_face's own independence guarantee).
func test_on_split_requested_selects_both_resulting_shapes() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	shell._on_split_requested()
	var faces_after: Array[int] = shell._doc.faces.ids()
	assert_eq(faces_after.size(), 2)
	for f in faces_after:
		assert_true(shell._selection.has(SelectionModel.Kind.FACE, f))


func test_on_split_requested_does_nothing_outside_vertex_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var loop := shell._doc.faces.get_face(fid).loop
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[0]))
	shell._selection.add(SelectionModel.Kind.VERTEX, int(loop[2]))
	shell._on_toolbar(ToolBar.Btn.FACE)
	var faces_before := shell._doc.faces.size()
	shell._on_split_requested()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_false(shell._history.can_undo())


# --- Hull: wraps the target and the selected shapes in one shape painted like the target ----------

## Two shapes apart (a RED, b BLUE) on the first layer, Face mode; returns [a, b].
func _hull_pair(shell: Node) -> Array[int]:
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(30, 8), 4, layer_id, Color.BLUE)
	shell._on_toolbar(ToolBar.Btn.FACE)
	return [a, b]


func _open_hull(shell: Node) -> void:
	shell._on_target_op_toggled(TargetOps.Op.HULL, true)


func test_hull_mode_active_in_face_and_shape_mode_but_not_vertex() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_false(shell._hull_mode_active())
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_true(shell._hull_mode_active())
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	assert_true(shell._hull_mode_active())


func test_hull_button_gate_is_mode_plus_a_selected_shape() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	assert_true(shell._toolbar._hull_btn.disabled, "nothing selected")
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	assert_false(shell._toolbar._hull_btn.disabled, "the gate is coarse: the panel reports legality")
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._toolbar._hull_btn.disabled, "not in Vertex mode")


func test_hull_opens_with_no_target_and_apply_off() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	_open_hull(shell)
	assert_true(shell._target_panel.visible)
	assert_true(shell._toolbar._hull_btn.button_pressed)
	assert_eq(shell._target_panel.title_label().text, "Hull")
	assert_eq(shell._target_panel.target_row().caption_label().text, "Paint from")
	assert_eq(shell._target_pick.target(), -1)
	assert_true(shell._target_panel.apply_button().disabled)
	assert_eq(shell._target_panel.note_label().text, "Pick the shape the hull takes its paint from")
	assert_true(shell._target_panel.option_check().button_pressed, "replace is the default")


## The hull takes the TARGET's paint and place, whichever shape that is: a is RED and the lower id, yet
## picking b makes the hull BLUE, sitting where b sat.
func test_hull_replaces_the_shapes_with_the_targets_paint_and_undo_restores_them() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._selection.add(SelectionModel.Kind.FACE, f[1])
	_open_hull(shell)
	shell._on_canvas_face_picked(f[1])
	assert_false(shell._target_panel.apply_button().disabled)
	assert_eq(shell._target_panel.others_label().text, "1 shape(s)")
	var faces_before: int = shell._doc.faces.size()
	var v: int = shell._history.version()
	shell._on_target_apply_requested()
	assert_eq(shell._doc.faces.size(), faces_before - 1)  # 2 originals -> 1 hull face
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	var hull: Array[int] = shell._doc.faces.ids()
	assert_eq(shell._doc.faces.get_face(hull[0]).fill, Color.BLUE)
	assert_false(shell._target_panel.visible)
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
	shell._on_target_apply_requested()
	assert_false(shell._doc.faces.has(f[0]) or shell._doc.faces.has(f[1]))
	assert_eq(shell._doc.faces.size(), 1)


func test_hull_selects_the_resulting_shape() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._selection.add(SelectionModel.Kind.FACE, f[1])
	_open_hull(shell)
	shell._on_canvas_face_picked(f[0])
	shell._on_target_apply_requested()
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
	var box: CheckBox = shell._target_panel.option_check()
	assert_true(box.button_pressed)
	box.button_pressed = false  # the checkbox
	assert_false(shell._hull_delete)
	assert_false(shell._toolbar._hull_btn.is_variant(), "the checkbox moves the glyph")
	assert_false(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, true))
	shell._on_canvas_face_picked(f[0])
	shell._on_target_apply_requested()
	assert_eq(shell._doc.faces.size(), 3, "both originals plus the hull")
	assert_true(shell._doc.faces.has(f[0]) and shell._doc.faces.has(f[1]))
	assert_eq(shell._doc.faces.ids_in_layer(layer_id)[0], shell._selection.of_kind(SelectionModel.Kind.FACE)[0],
		"the selected hull sits behind both")
	shell._undo()
	assert_eq(shell._doc.faces.size(), 2)
	shell._on_hull_mode_toggled()  # the button's right-click, back to the default
	assert_true(shell._hull_delete)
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
	assert_contains(shell._target_panel.note_label().text, "can't be hulled")
	assert_true(shell._target_panel.apply_button().disabled)
	var v: int = shell._history.version()
	shell._on_target_apply_requested()
	assert_eq(shell._history.version(), v, "a refusal pushes no undo step")
	assert_true(shell._target_panel.visible)


func test_opening_hull_outside_face_or_shape_mode_does_nothing() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	_open_hull(shell)
	assert_false(shell._target_panel.visible)
	assert_false(shell._history.can_undo())


## Pressing another op's button while one is open is a mode switch: the panel re-configures and the
## target starts empty again.
func test_switching_from_grow_to_hull_reconfigures_the_panel_and_resets_the_target() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	shell._on_target_op_toggled(TargetOps.Op.GROW, true)
	shell._on_canvas_face_picked(f[1])
	assert_eq(shell._target_pick.target(), f[1])
	_open_hull(shell)
	assert_eq(shell._target_panel.title_label().text, "Hull")
	assert_eq(shell._target_pick.target(), -1, "a new op opens with an empty target")
	assert_true(shell._toolbar._hull_btn.button_pressed)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_true(shell._target_panel.option_check().button_pressed, "the option now shows Hull's own state")


func test_hull_logs_open_target_and_apply() -> void:
	var shell := await _mount_shell()
	var f := _hull_pair(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[0])
	LogCapture.start()
	_open_hull(shell)
	shell._on_canvas_face_picked(f[1])
	shell._on_target_apply_requested()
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
	shell._on_target_op_toggled(TargetOps.Op.BRIDGE, true)


## Vertex mode with the 4 gap corners of `_bridge_pair` selected.
func _select_gap_corners(shell: Node, ids: Array[int]) -> void:
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, ids[2])
	for k: int in [3, 4, 5]:
		shell._selection.add(SelectionModel.Kind.VERTEX, ids[k])


func test_bridge_gate_is_vertex_mode_plus_two_corners_on_each_of_two_shapes() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, ids[2])
	shell._selection.add(SelectionModel.Kind.VERTEX, ids[3])
	shell._selection.add(SelectionModel.Kind.VERTEX, ids[4])
	assert_true(shell._toolbar._bridge_btn.disabled, "3 corners")
	shell._selection.add(SelectionModel.Kind.VERTEX, ids[5])
	assert_false(shell._toolbar._bridge_btn.disabled)
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_true(shell._toolbar._bridge_btn.disabled, "Vertex mode only")


func test_bridge_opens_and_asks_for_the_shape_that_keeps() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	assert_true(shell._target_panel.visible)
	assert_true(shell._toolbar._bridge_btn.button_pressed)
	assert_eq(shell._target_panel.title_label().text, "Bridge")
	assert_eq(shell._target_panel.target_row().caption_label().text, "Keeps")
	assert_false(shell._target_panel.option_check().visible, "Bridge has no option")
	assert_eq(shell._target_pick.target(), -1)
	assert_eq(shell._target_panel.note_label().text, "Pick the shape that keeps its name and paint")
	assert_eq(shell._target_panel.others_label().text, "2 shape(s)")
	assert_true(shell._target_panel.apply_button().disabled)


## The PICKED shape keeps -- here the later, front one -- where the old rule always kept the backmost.
func test_bridge_joins_the_shapes_and_the_picked_one_keeps_and_undo_restores_them() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	shell._on_canvas_face_picked(ids[1])
	assert_false(shell._target_panel.apply_button().disabled)
	assert_eq(shell._target_panel.others_label().text, "1 shape(s)")
	var faces_before: int = shell._doc.faces.size()
	var v: int = shell._history.version()
	shell._on_target_apply_requested()
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_eq(shell._doc.faces.size(), faces_before - 1)
	assert_true(shell._doc.faces.has(ids[1]), "the picked shape keeps its id")
	assert_false(shell._doc.faces.has(ids[0]))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, ids[1]), "the result is selected")
	assert_false(shell._target_panel.visible)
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
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._selection.select_only(SelectionModel.Kind.VERTEX, corners[0])
	for k: int in [1, 2, 3]:
		shell._selection.add(SelectionModel.Kind.VERTEX, corners[k])
	_open_bridge(shell)
	assert_contains(shell._target_panel.note_label().text, "overlap")
	assert_eq(shell._target_panel.note_label().get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING,
		"a real refusal, not the dim guidance")
	assert_true(shell._target_panel.apply_button().disabled)


func test_bridge_target_must_be_one_of_the_two_shapes() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var far := TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, layer_id, Color.GREEN)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	shell._on_canvas_face_picked(far)
	assert_contains(shell._target_panel.note_label().text, "not one of the two shapes")
	assert_true(shell._target_panel.apply_button().disabled)
	var v: int = shell._history.version()
	shell._on_target_apply_requested()
	assert_eq(shell._history.version(), v)
	assert_true(shell._target_panel.visible, "a refused Apply keeps the panel")


## The vertex selection stays the corners while a shape is picked: the click never reaches the tools.
func test_bridge_picking_a_shape_keeps_the_picked_corners() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	_open_bridge(shell)
	shell._target_panel.target_row().pick_button().button_pressed = true
	assert_true(shell._canvas.is_face_pick_mode())
	_canvas_click(shell, Vector2i(2, 2))  # inside the first square
	assert_eq(shell._target_pick.target(), ids[0])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.VERTEX).size(), 4)
	assert_false(shell._target_panel.apply_button().disabled)


func test_opening_bridge_outside_vertex_mode_does_nothing() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	for k: int in [2, 3, 4, 5]:
		shell._selection.add(SelectionModel.Kind.VERTEX, ids[k])
	shell._on_toolbar(ToolBar.Btn.FACE)
	_open_bridge(shell)
	assert_false(shell._target_panel.visible)
	assert_false(shell._history.can_undo())


func test_bridge_logs_open_target_and_apply() -> void:
	var shell := await _mount_shell()
	var ids := _bridge_pair(shell)
	_select_gap_corners(shell, ids)
	LogCapture.start()
	_open_bridge(shell)
	shell._on_canvas_face_picked(ids[0])
	shell._on_target_apply_requested()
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
	shell._on_target_op_toggled(TargetOps.Op.GROW, true)


## A real left click (press + release) on the canvas at `cell`, through the canvas's own input handler.
func _canvas_click(shell: Node, cell: Vector2i, button: int = MOUSE_BUTTON_LEFT) -> void:
	var at: Vector2 = shell._canvas.view_cell_to_screen(cell)
	for pressed: bool in [true, false]:
		var mb := InputEventMouseButton.new()
		mb.button_index = button
		mb.pressed = pressed
		mb.position = at
		shell._canvas._handle_button(mb)


func test_grow_button_gate_is_mode_plus_a_selected_shape() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_true(shell._toolbar._grow_btn.disabled, "nothing selected")
	_select_faces(shell, [f[0], f[2]] as Array[int])
	assert_false(shell._toolbar._grow_btn.disabled, "the gate is coarse: the panel reports legality")
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	assert_false(shell._toolbar._grow_btn.disabled, "Shape mode too")
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._toolbar._grow_btn.disabled, "not in Vertex mode")


func test_grow_opens_with_no_target_and_apply_off() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	assert_true(shell._target_panel.visible)
	assert_true(shell._toolbar._grow_btn.button_pressed)
	assert_eq(shell._target_pick.target(), -1, "nothing is the main shape until it is picked")
	assert_true(shell._target_panel.apply_button().disabled)
	assert_eq(shell._target_panel.note_label().text, "Pick the shape that grows")
	assert_eq(shell._target_panel.others_label().text, "2 shape(s)")
	assert_eq(shell._target_panel.title_label().text, "Grow")


## The keeper is the PICKED shape, whatever the selection order: f0 is the selection's first pick and
## the lower id, yet picking f1 is what grows.
func test_grow_target_is_the_pick_not_the_selection_order() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	assert_eq(shell._target_plan["raw"]["keep"], f[1])
	assert_false(shell._target_panel.apply_button().disabled)
	shell._on_target_apply_requested()
	assert_eq(shell._doc.faces.get_face(f[1]).loop.size(), 6, "the picked shape grew over its neighbour")
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 4, "the other keeps its loop")


## The target takes part whether or not it is selected: only f1 is selected, f0 is picked.
func test_grow_target_need_not_be_selected() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, f[1])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	assert_eq(shell._target_panel.others_label().text, "1 shape(s)")
	shell._on_target_apply_requested()
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 6)
	assert_true(shell._doc.faces.has(f[1]), "keep mode leaves the others")


func test_grow_apply_is_one_undo_step_selects_the_keeper_and_closes_the_panel() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	var before: PackedInt32Array = shell._doc.faces.get_face(f[0]).loop.duplicate()
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	var v: int = shell._history.version()
	shell._on_target_apply_requested()
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_false(shell._target_panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_eq(shell._target_pick.target(), -1)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, f[0]), "the result is selected")
	assert_empty(shell._canvas.target_faces())
	shell._undo()
	assert_eq(shell._doc.faces.get_face(f[0]).loop, before)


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
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	shell._on_target_apply_requested()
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
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[2]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	assert_contains(shell._target_panel.note_label().text, "shares no vertex or position")
	assert_true(shell._target_panel.apply_button().disabled)
	var v: int = shell._history.version()
	shell._on_target_apply_requested()
	assert_eq(shell._history.version(), v)
	assert_true(shell._target_panel.visible, "a refused Apply keeps the panel")
	assert_eq(shell._doc.faces.get_face(f[0]).loop.size(), 4)


func test_grow_delete_checkbox_and_right_click_stay_in_sync_and_persist() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	var box: CheckBox = shell._target_panel.option_check()
	assert_false(box.button_pressed)
	shell._on_grow_mode_toggled()  # the button's right-click
	assert_true(box.button_pressed, "the right-click moves the checkbox")
	assert_true(shell._toolbar._grow_btn.is_variant())
	assert_true(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, false))
	box.button_pressed = false  # the checkbox
	assert_false(shell._grow_delete)
	assert_false(shell._toolbar._grow_btn.is_variant(), "the checkbox moves the glyph")
	assert_false(Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, true))


func test_grow_delete_mode_deletes_the_others() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_panel.option_check().button_pressed = true
	shell._on_canvas_face_picked(f[1])
	var faces_before: int = shell._doc.faces.size()
	shell._on_target_apply_requested()
	assert_eq(shell._doc.faces.size(), faces_before - 1)
	assert_true(shell._doc.faces.has(f[1]), "the picked shape grows")
	assert_false(shell._doc.faces.has(f[0]))
	shell._on_grow_mode_toggled()  # leave the persisted mode as the next test expects it
	assert_false(shell._grow_delete)


func test_the_right_click_mode_can_be_armed_with_the_panel_closed() -> void:
	var shell := await _mount_shell()
	shell._on_grow_mode_toggled()
	assert_true(shell._grow_delete)
	assert_true(shell._toolbar._grow_btn.is_variant())
	shell._on_grow_mode_toggled()
	assert_false(shell._grow_delete)


func test_opening_grow_outside_face_or_shape_mode_does_nothing() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	assert_false(shell._target_panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_false(shell._history.can_undo())


func test_the_grow_shortcut_toggles_the_panel_under_the_buttons_gate() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._on_target_op_shortcut(TargetOps.Op.GROW)
	assert_false(shell._target_panel.visible, "nothing selected: the gate holds")
	_select_faces(shell, [f[0], f[1]] as Array[int])
	shell._on_target_op_shortcut(TargetOps.Op.GROW)
	assert_true(shell._target_panel.visible)
	assert_true(shell._toolbar._grow_btn.button_pressed)
	shell._on_target_op_shortcut(TargetOps.Op.GROW)
	assert_false(shell._target_panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)


## Picking through the canvas itself: arm, click a shape. The click picks it and disarms; the tools never
## hear it (the selection is untouched).
func test_picking_on_the_canvas_sets_the_target_and_disarms() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[1], f[2]] as Array[int])
	_open_grow(shell)
	shell._target_panel.target_row().pick_button().button_pressed = true
	assert_true(shell._target_pick.is_picking())
	assert_true(shell._canvas.is_face_pick_mode())
	_canvas_click(shell, Vector2i(2, 2))  # inside f0
	assert_eq(shell._target_pick.target(), f[0])
	assert_false(shell._target_pick.is_picking())
	assert_false(shell._canvas.is_face_pick_mode())
	assert_false(shell._target_panel.target_row().pick_button().button_pressed)
	assert_eq(shell._canvas.target_faces(), [f[0]] as Array[int])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 2, "the selection was not touched")
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, f[1]))


## A click that misses every shape while armed does nothing -- no deselect, no box, no drag -- and stays
## armed. Unarmed, the same click clears the selection (ToolController's empty-click rule): the control.
func test_a_missed_click_while_armed_keeps_the_selection_and_stays_armed() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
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
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_pick.set_picking(true)
	shell._on_escape()
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._target_panel.visible, "the first Esc only backs out of the pick")
	assert_false(shell._canvas.is_face_pick_mode())
	shell._on_escape()
	assert_false(shell._target_panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_false(shell._history.can_undo(), "nothing was ever mutated")


func test_a_right_click_while_armed_cancels_the_pick_only() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_pick.set_picking(true)
	_canvas_click(shell, Vector2i(2, 2), MOUSE_BUTTON_RIGHT)
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._target_panel.visible)
	assert_eq(shell._target_pick.target(), -1)


## A tool or mode change ends an armed pick, but the panel stays open and says what is missing.
func test_a_mode_change_disarms_the_pick_and_the_panel_asks_for_face_or_shape_mode() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._target_pick.set_picking(true)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._target_panel.visible)
	await _await_frames(2)  # the re-plan is deferred
	assert_contains(shell._target_panel.note_label().text, "Face or Shape mode")
	assert_true(shell._target_panel.apply_button().disabled)


func test_the_target_is_dropped_when_its_shape_is_deleted() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	shell._on_canvas_face_picked(f[1])
	shell._ctx.begin_change()
	TopologyOps.delete_parts(shell._doc, [f[1]] as Array[int])
	shell._ctx.end_change()
	assert_eq(shell._target_pick.target(), -1)
	assert_empty(shell._canvas.target_faces())
	assert_true(shell._target_panel.visible)


## The panel joins the top-left group: opening a sibling closes it, and it closes the sibling.
func test_the_grow_panel_is_mutually_exclusive_with_the_other_top_left_overlays() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	_open_grow(shell)
	_open_plain_subtract(shell)
	assert_false(shell._target_panel.visible)
	assert_false(shell._toolbar._grow_btn.button_pressed)
	assert_true(shell._subtract_panel.visible)
	_open_grow(shell)
	assert_true(shell._target_panel.visible)
	assert_false(shell._subtract_panel.visible)
	shell._close_op_pages()
	assert_false(shell._target_panel.visible)


func test_grow_logs_open_target_and_apply() -> void:
	var shell := await _mount_shell()
	var f := _grow_trio(shell)
	shell._on_toolbar(ToolBar.Btn.FACE)
	_select_faces(shell, [f[0], f[1]] as Array[int])
	LogCapture.start(true)
	_open_grow(shell)
	shell._on_canvas_face_picked(f[0])
	shell._on_target_apply_requested()
	assert_eq(LogCapture.lines("[grow]"), PackedStringArray([
		"[grow] open sel=2",
		"[grow] target f%d" % f[0],
		"[grow] f%d <- 1 faces mode=keep seams=1" % f[0],
		"[grow] in=f%d minted=0" % f[1]]))
	_open_grow(shell)
	LogCapture.stop()
	LogCapture.start()
	shell._on_target_cancelled()
	assert_eq(LogCapture.lines("[grow]"), PackedStringArray(["[grow] cancel"]))


# --- Fit Canvas: the whole-asset successor of the removed wheel-driven Scale --------------------
# See .claude/docs/FIT_CANVAS.md.

## A 96-gon of radius 30: a ~62-cell frame, so the ladder is 8/16/32 and Detail has vertices to shed.
func _fit_doc(shell: EditorShell, n: int = 96) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(shell._doc.vertices.add((Vector2(cos(a), sin(a)) * 30.0).snapped(Vector2(0.1, 0.1))))
	for i in n:
		shell._doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	var fid := shell._doc.faces.add(ids, layer, Color.BLUE)
	return {"layer": layer, "fid": fid, "ids": ids}


func test_the_wheel_driven_scale_handlers_are_gone() -> void:
	var shell := await _mount_shell()
	assert_false(shell.has_method(&"_on_scale_step_requested"))
	assert_false(shell.has_method(&"_on_scale_toggled"))
	assert_false(shell.has_method(&"_open_scale_weight_popup"))


## Unlike its four top-left siblings the Fit button has no selection or mode gate: a fit resizes the
## whole asset, so only the asset itself decides.
func test_fit_button_is_enabled_by_the_document_alone() -> void:
	var shell := await _mount_shell()
	shell._refresh_fit_enabled()
	assert_true(shell._toolbar._fit_btn.disabled)  # an empty document offers nothing
	_fit_doc(shell)
	assert_true(shell._selection.is_empty())
	shell._refresh_fit_enabled()
	assert_false(shell._toolbar._fit_btn.disabled)


func test_fit_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	var v := shell._history.version()
	var before := shell._doc.to_json()
	shell._open_fit()
	assert_true(shell._fit_plan["changed"])
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)
	assert_true(shell._canvas.has_shape_ghost())
	assert_true(shell._canvas._ghost_exclusive)


func test_fit_panel_offers_the_assets_own_ladder_largest_first_selected() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._open_fit()
	assert_eq(shell._fit_panel.target_cells(), 32)
	assert_eq(shell._fit_panel.target_text(), "32 cells")
	assert_eq(int(shell._fit_panel.target_slider().max_value), 2)  # 8, 16, 32


func test_fit_replans_when_the_target_moves() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._open_fit()
	shell._fit_panel.target_slider().set_value_no_signal(0.0)
	shell._on_fit_params_changed()
	assert_eq(int(shell._fit_plan["target"]), 8)
	assert_true(int(shell._fit_plan["after_frame"].x) <= 8)


func test_fit_apply_is_one_undo_step_and_ctrl_z_restores_the_asset() -> void:
	var shell := await _mount_shell()
	var setup := _fit_doc(shell)
	var frame_before := ExportBounds.compute(shell._doc)
	var verts_before := shell._doc.vertices.size()
	shell._open_fit()
	var v := shell._history.version()
	shell._on_fit_apply_requested()
	assert_eq(shell._history.version(), v + 1)  # exactly one entry
	assert_false(shell._fit_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	assert_true(maxi(ExportBounds.compute(shell._doc).size.x, ExportBounds.compute(shell._doc).size.y) <= 32)
	assert_lt(shell._doc.vertices.size(), verts_before)
	assert_true(shell._doc.faces.has(setup["fid"]))  # rewritten in place, not replaced
	shell._undo()
	assert_eq(ExportBounds.compute(shell._doc), frame_before)
	assert_eq(shell._doc.vertices.size(), verts_before)


func test_fit_apply_with_nothing_to_fit_pushes_no_undo_entry() -> void:
	var shell := await _mount_shell()
	var a := shell._doc.vertices.add(Vector2(0, 0))
	var b := shell._doc.vertices.add(Vector2(4, 0))
	shell._doc.edges.add(a, b, shell._doc.layers.order()[0])
	var v := shell._history.version()
	shell._on_fit_apply_requested()  # the ladder is empty: the panel's target is 0
	assert_eq(shell._history.version(), v)


## The restored snapshot can drop vertices the user had selected (Simplify's), so Apply filters the
## selection through the undo path's own dead-id filter rather than leaving it pointing at nothing.
func test_fit_apply_drops_selected_ids_the_fit_removed() -> void:
	var shell := await _mount_shell()
	var setup := _fit_doc(shell)
	for vid in (setup["ids"] as PackedInt32Array):
		shell._selection.add(SelectionModel.Kind.VERTEX, int(vid))
	shell._open_fit()
	shell._on_fit_apply_requested()
	for vid in shell._selection.of_kind(SelectionModel.Kind.VERTEX):
		assert_true(shell._doc.vertices.has(vid))


func test_fit_cancel_disarms_without_mutating() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	var before := shell._doc.to_json()
	shell._open_fit()
	shell._on_fit_cancelled()
	assert_false(shell._fit_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	assert_eq(shell._doc.to_json(), before)


func test_escape_cancels_an_open_fit_panel() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._open_fit()
	shell._on_escape()
	assert_false(shell._fit_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


## The dock's page lane holds mutually-exclusive pages: every opener closes the others through `_close_op_pages`, the
## Outline (on either face) included.
func test_opening_fit_closes_the_other_pages_and_each_closes_it() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._open_grid_filter()
	shell._open_fit()
	assert_false(shell._grid_filter_panel.visible)
	assert_true(shell._fit_panel.visible)
	_enter_outline(shell)
	assert_false(shell._fit_panel.visible, "opening the Outline closes Fit")
	assert_true(shell._outline_panel.visible)
	shell._open_fit()
	assert_false(shell._outline_panel.visible, "opening Fit closes the Outline")
	assert_false(shell._in_outline_mode())
	shell._open_simplify()
	assert_false(shell._fit_panel.visible)
	shell._open_fit()
	assert_false(shell._simplify_panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._fit_panel.visible)


## The ghost channel is shared, so opening Fit over Simplify must leave Fit's own ghost armed.
func test_opening_fit_over_simplify_keeps_its_own_ghost_armed() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, shell._doc.faces.ids()[0])
	shell._open_simplify()
	shell._open_fit()
	assert_false(shell._simplify_panel.visible)
	assert_true(shell._canvas.has_shape_ghost())
	assert_true(shell._canvas._ghost_exclusive)


func test_a_document_kind_switch_closes_the_fit_panel() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._open_fit()
	shell._doc.kind = "svg"
	shell._apply_document_kind()
	assert_false(shell._fit_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


# --- Undo/redo: every persisted document mutation is an undo step ------------
# See .claude/docs/UNDO.md. Before this, the Layers panel's metadata handlers mutated + persisted
# without pushing, so a later Ctrl+Z restored a snapshot predating the edit and silently reverted it
# (and Ctrl+Y threw it away, since only History.push forks the redo stack).

func _shape_in(shell: EditorShell) -> int:
	var layer_id: int = shell._doc.layers.order()[0]
	return TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)


## The face under the canvas cursor lights its shape's row in the Layers panel -- a compound part by
## its primary, the unit the row shows -- and anything else unlights it.
func test_canvas_hover_lights_the_shapes_layers_row() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var part := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 4), 2, shell._doc.layers.order()[0], Color.RED)
	shell._doc.faces.get_face(part).part_of = fid
	shell._canvas.set_hover(SelectionModel.Kind.FACE, part)
	assert_eq(shell._layers._canvas_hover, {"kind": "shape", "id": fid})
	shell._canvas.set_hover(SelectionModel.Kind.VERTEX, int(shell._doc.faces.get_face(fid).loop[0]))
	assert_eq(shell._layers._canvas_hover, {"kind": "", "id": -1})


## The reported bug, end to end: a geometry edit, then a layer visibility toggle, then undo. The
## toggle must undo BY ITSELF and leave the geometry alone.
func test_undo_after_a_layer_visibility_toggle_reverts_only_the_toggle() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := _shape_in(shell)
	var faces_after_add := shell._doc.faces.size()
	shell._on_layer_visibility(layer_id, false)
	assert_false(shell._doc.layers.get_layer(layer_id).visible)
	shell._undo()
	assert_true(shell._doc.layers.get_layer(layer_id).visible)   # the toggle came back
	assert_eq(shell._doc.faces.size(), faces_after_add)          # ...and took nothing else with it
	assert_true(shell._doc.faces.has(fid))
	shell._redo()
	assert_false(shell._doc.layers.get_layer(layer_id).visible)


## The redo half: an unpushed edit used to survive into a redo and then be silently wiped by it.
## Now the metadata edit forks history like any other, so there is nothing left to redo.
func test_a_metadata_edit_forks_the_redo_stack() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._ctx.begin_change()
	shell._doc.layers.rename(layer_id, "edited")
	shell._ctx.end_change()
	shell._undo()
	assert_true(shell._history.can_redo())
	shell._on_layer_lock(layer_id, true)
	assert_false(shell._history.can_redo())
	assert_true(shell._doc.layers.get_layer(layer_id).locked)


func test_layer_lock_rename_and_side_tag_are_each_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var orig_name: String = shell._doc.layers.get_layer(layer_id).name
	shell._on_layer_lock(layer_id, true)
	shell._on_layer_rename(layer_id, "Arm")
	shell._on_layer_side_requested(layer_id, "h", "left")
	assert_eq(shell._doc.layers.get_side(layer_id), "left")
	shell._undo()
	assert_eq(shell._doc.layers.get_side(layer_id), "")
	shell._undo()
	assert_eq(shell._doc.layers.get_layer(layer_id).name, orig_name)
	shell._undo()
	assert_false(shell._doc.layers.get_layer(layer_id).locked)


func test_repeating_a_layer_metadata_value_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._on_layer_visibility(layer_id, false)
	var v := shell._history.version()
	shell._on_layer_visibility(layer_id, false)          # same value again
	shell._on_layer_rename(layer_id, shell._doc.layers.get_layer(layer_id).name)
	shell._on_layer_side_requested(layer_id, "h", "")
	assert_eq(shell._history.version(), v)               # a no-op costs no undo step


## The Layers panel's multi-select eye toggle (_on_layer_eye_toggled) routes here when 2+ layers are
## selected -- must land as ONE undo step for the whole batch, not one per layer.
func test_layer_visibility_batch_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var v := shell._history.version()
	shell._on_layer_visibility_batch([a, b], false)
	assert_false(shell._doc.layers.get_layer(a).visible)
	assert_false(shell._doc.layers.get_layer(b).visible)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_true(shell._doc.layers.get_layer(a).visible)
	assert_true(shell._doc.layers.get_layer(b).visible)


func test_layer_visibility_batch_all_already_matching_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var v := shell._history.version()
	shell._on_layer_visibility_batch([a, b], true)  # both already visible
	assert_eq(shell._history.version(), v)


## The Layers panel's multi-select eye toggle (_on_shape_eye_toggled) routes here when 2+ shapes are
## selected -- must land as ONE undo step for the whole batch, not one per shape.
func test_shape_visibility_batch_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._on_shape_visibility_batch_set([fid_a, fid_b], false)
	assert_true(shell._doc.faces.get_face(fid_a).hidden)
	assert_true(shell._doc.faces.get_face(fid_b).hidden)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.faces.get_face(fid_a).hidden)
	assert_false(shell._doc.faces.get_face(fid_b).hidden)


func test_shape_visibility_batch_all_already_matching_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._on_shape_visibility_batch_set([fid_a, fid_b], true)  # both already visible
	assert_eq(shell._history.version(), v)


## --- Ctrl+click on a Layers-panel eye: solo (VisibilitySolo) ---------------------------------------

func test_visibility_solo_keeps_the_shape_and_hides_the_rest_as_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var b := _far_shape_in(shell)
	var v := shell._history.version()
	shell._on_visibility_solo([], [a], [])
	assert_false(shell._doc.faces.get_face(a).hidden)
	assert_true(shell._doc.faces.get_face(b).hidden)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.faces.get_face(b).hidden)
	shell._redo()
	assert_true(shell._doc.faces.get_face(b).hidden)


func test_visibility_solo_on_a_layer_hides_the_other_layers_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var c := shell._doc.layers.add("C")
	var v := shell._history.version()
	shell._on_visibility_solo([a], [], [])
	assert_true(shell._doc.layers.get_layer(a).visible)
	assert_false(shell._doc.layers.get_layer(b).visible)
	assert_false(shell._doc.layers.get_layer(c).visible)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_true(shell._doc.layers.get_layer(b).visible)
	assert_true(shell._doc.layers.get_layer(c).visible)


func test_visibility_solo_keeps_a_whole_multi_selection() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var b := _far_shape_in(shell)
	var c := TopologyOps.add_default_shape(shell._doc, Vector2i(36, 4), 2, shell._doc.layers.order()[0], Color.BLUE)
	shell._on_visibility_solo([], [a, b], [])
	assert_false(shell._doc.faces.get_face(a).hidden)
	assert_false(shell._doc.faces.get_face(b).hidden)
	assert_true(shell._doc.faces.get_face(c).hidden)


func test_visibility_solo_keeps_a_line_and_hides_the_shape_beside_it() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	shell._on_visibility_solo([], [], [lid])
	assert_false(shell._doc.lines.get_line(lid).hidden)
	assert_true(shell._doc.faces.get_face(a).hidden)


## Already the only thing showing: nothing changes, so no undo step (and no dirty autosave).
func test_visibility_solo_that_changes_nothing_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var v := shell._history.version()
	shell._on_visibility_solo([], [a], [])
	assert_eq(shell._history.version(), v)
	assert_false(shell._doc.faces.get_face(a).hidden)


func test_visibility_solo_naming_nothing_alive_hides_nothing() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var v := shell._history.version()
	shell._on_visibility_solo([], [9999], [])
	assert_false(shell._doc.faces.get_face(a).hidden)
	assert_eq(shell._history.version(), v)


## The panel's own signal is what the shell listens to, and every row's eye catches up afterwards.
func test_the_layers_panels_solo_signal_reaches_the_shell_and_the_rows_follow() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	shell._refresh_layers()
	var kept_layers: Array[int] = [a]
	var none: Array[int] = []
	shell._layers.visibility_solo_requested.emit(kept_layers, none, none)
	assert_false(shell._doc.layers.get_layer(b).visible)
	var rows := {}
	for child in shell._layers._list.get_children():
		var row := child as LayersPanel._Row
		if row != null:
			rows[row.layer_id] = row._visible_on
	assert_eq(rows, {a: true, b: false})


func test_visibility_solo_logs_one_hide_line() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var b := _far_shape_in(shell)
	LogCapture.start(true)
	shell._on_visibility_solo([], [a], [])
	assert_eq(LogCapture.lines("[hide] solo"),
		PackedStringArray(["[hide] solo keep=1 hid layers=0 shapes=1 lines=0 shown=0"]))
	assert_eq(LogCapture.lines("[hide] keep="), PackedStringArray(["[hide] keep=f%d hid=f%d shown=-" % [a, b]]))


## --- Canvas middle-click: hide (Alt: eyedrop) ------------------------------------------------------

## A second shape clear of `_shape_in`'s (which sits around cell 4,4), so a click can tell them apart.
func _far_shape_in(shell: EditorShell) -> int:
	var layer_id: int = shell._doc.layers.order()[0]
	return TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, layer_id, Color.GREEN)


func _middle_click(shell: EditorShell, cell: Vector2i, alt: bool = false) -> void:
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(cell))
	shell._on_canvas_middle_clicked(Vector2.ZERO, alt)


func test_middle_click_hides_the_shape_under_the_cursor_as_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var other := _far_shape_in(shell)
	var v := shell._history.version()
	_middle_click(shell, Vector2i(4, 4))
	assert_true(shell._doc.faces.get_face(fid).hidden)
	assert_false(shell._doc.faces.get_face(other).hidden)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.faces.get_face(fid).hidden)


## The clicked shape AND everything else selected -- the pointer twin of eye-toggling a multi-select.
func test_middle_click_hides_the_rest_of_the_selection_too() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var other := _far_shape_in(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, other)
	var v := shell._history.version()
	_middle_click(shell, Vector2i(4, 4))
	assert_true(shell._doc.faces.get_face(fid).hidden)
	assert_true(shell._doc.faces.get_face(other).hidden)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.faces.get_face(fid).hidden)
	assert_false(shell._doc.faces.get_face(other).hidden)


func test_middle_click_on_empty_canvas_hides_nothing_and_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var v := shell._history.version()
	_middle_click(shell, Vector2i(60, 60))
	assert_false(shell._doc.faces.get_face(fid).hidden)
	assert_eq(shell._history.version(), v)


func test_middle_click_hides_a_line() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var v := shell._history.version()
	_middle_click(shell, Vector2i(2, 0))
	assert_true(shell._doc.lines.get_line(lid).hidden)
	assert_eq(shell._history.version(), v + 1)


## Curve mode keeps its own plain middle-click: an edge retypes its curve kind instead of hiding.
func test_middle_click_on_an_edge_in_curve_mode_still_cycles_the_curve_kind() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._on_toolbar(ToolBar.Btn.CURVE)
	_middle_click(shell, Vector2i(4, 2))  # the shape's top edge
	assert_false(shell._doc.faces.get_face(fid).hidden)
	var curved := 0
	for eid in shell._doc.edges.ids():
		if shell._doc.edges.get_edge(eid).is_curved():
			curved += 1
	assert_eq(curved, 1)


## Alt+middle-click is the old gesture: select + eyedrop, nothing hidden, no undo step.
func test_alt_middle_click_eyedrops_the_face_instead_of_hiding() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var other := _far_shape_in(shell)
	var v := shell._history.version()
	_middle_click(shell, Vector2i(20, 4), true)
	assert_false(shell._doc.faces.get_face(fid).hidden)
	assert_false(shell._doc.faces.get_face(other).hidden)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, other))
	assert_eq(shell._ctx.color, Color.GREEN)
	assert_eq(shell._history.version(), v)


## Right-clicking the eye of a multi-selected row: the popup seeds from the clicked row, every slider
## tick dims ALL targets, and still never touches history.
func test_shape_preview_alpha_applies_to_every_target() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._on_shape_preview_alpha_requested([fid_a, fid_b], Vector2(10, 10))
	shell._on_preview_alpha_changed(0.4)
	shell._preview_alpha_popup.hide()
	assert_eq(shell._canvas.get_face_preview_alpha(fid_a), 0.4)
	assert_eq(shell._canvas.get_face_preview_alpha(fid_b), 0.4)
	assert_eq(shell._history.version(), v)


func test_layer_preview_alpha_applies_to_every_target() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	shell._on_layer_preview_alpha_requested([b, a], Vector2(10, 10))
	shell._on_preview_alpha_changed(0.6)
	shell._preview_alpha_popup.hide()
	assert_eq(shell._canvas.get_layer_preview_alpha(a), 0.6)
	assert_eq(shell._canvas.get_layer_preview_alpha(b), 0.6)


## --- Layers-panel multi-select menu actions: each batch is ONE undo step -----------------------

func test_shapes_delete_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._on_shapes_delete([fid_a, fid_b])
	assert_false(shell._doc.faces.has(fid_a))
	assert_false(shell._doc.faces.has(fid_b))
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_true(shell._doc.faces.has(fid_a))
	assert_true(shell._doc.faces.has(fid_b))


func test_shapes_duplicate_is_one_undo_step_and_selects_every_copy() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var before := shell._doc.faces.ids().size()
	var v := shell._history.version()
	shell._on_shapes_duplicate([fid_a, fid_b])
	assert_eq(shell._doc.faces.ids().size(), before + 2)
	assert_eq(shell._history.version(), v + 1)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 2)


func test_shapes_tint_target_skips_matching_and_pushes_once() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	shell._doc.faces.set_tint_target(fid_b, true)
	var v := shell._history.version()
	shell._on_shapes_tint_target([fid_a, fid_b], true)
	assert_true(shell._doc.faces.get_face(fid_a).tint_target)
	assert_eq(shell._history.version(), v + 1)
	shell._on_shapes_tint_target([fid_a, fid_b], true)  # both already marked
	assert_eq(shell._history.version(), v + 1)


func test_shapes_paste_painting_paints_every_target_in_one_step() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	shell._painting_clipboard = {"fill": Color.GREEN, "gradient": null, "pattern_recipe": -1}
	var v := shell._history.version()
	shell._on_shapes_paste_painting([fid_a, fid_b])
	assert_eq(shell._doc.faces.get_face(fid_a).fill, Color.GREEN)
	assert_eq(shell._doc.faces.get_face(fid_b).fill, Color.GREEN)
	assert_eq(shell._history.version(), v + 1)


func test_layers_delete_is_one_undo_step_and_keeps_a_layer() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var c := shell._doc.layers.add("C")
	var v := shell._history.version()
	shell._on_layers_delete([a, b, c])  # would leave no layer -- refused, nothing pushed
	assert_eq(shell._doc.layers.count(), 3)
	assert_eq(shell._history.version(), v)
	shell._on_layers_delete([b, c])
	assert_eq(shell._doc.layers.count(), 1)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_eq(shell._doc.layers.count(), 3)


func test_layers_opacity_popup_session_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	shell._doc.layers.set_opacity(b, 0.5)
	var v := shell._history.version()
	shell._on_layers_opacity_requested([a, b], Vector2.ZERO)
	shell._on_layer_opacity_previewed(0.3)
	shell._on_layer_opacity_previewed(0.4)
	shell._on_layer_opacity_committed(0.4)
	shell._opacity_popup.hide()
	assert_eq(shell._doc.layers.get_opacity(a), 0.4)
	assert_eq(shell._doc.layers.get_opacity(b), 0.4)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_eq(shell._doc.layers.get_opacity(a), 1.0)
	assert_eq(shell._doc.layers.get_opacity(b), 0.5)  # each layer back to its OWN value


func test_layers_opacity_cancel_restores_each_layer() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	shell._doc.layers.set_opacity(b, 0.5)
	shell._on_layers_opacity_requested([a, b], Vector2.ZERO)
	shell._on_layer_opacity_previewed(0.2)
	shell._on_layer_opacity_cancelled()
	shell._opacity_popup.hide()
	assert_eq(shell._doc.layers.get_opacity(a), 1.0)
	assert_eq(shell._doc.layers.get_opacity(b), 0.5)


func test_layers_color_tag_commit_tags_every_layer_once() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var v := shell._history.version()
	shell._on_layers_color_tag_requested([a, b], Vector2.ZERO)
	shell._on_recolor_commit(Color.ORANGE)
	shell._color_popup.hide()
	assert_eq(shell._doc.layers.get_color_tag(a), Color.ORANGE)
	assert_eq(shell._doc.layers.get_color_tag(b), Color.ORANGE)
	assert_eq(shell._history.version(), v + 1)
	shell._on_layers_color_tag_cleared([a, b])
	assert_false(shell._doc.layers.has_color_tag(a))
	assert_false(shell._doc.layers.has_color_tag(b))
	assert_eq(shell._history.version(), v + 2)


func test_layers_move_to_parent_pushes_only_when_something_moved() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var parent := shell._doc.layers.add("Parent")
	var v := shell._history.version()
	shell._on_layers_move_to_parent([a, b], parent)
	assert_eq(shell._doc.layers.get_layer(a).parent_id, parent)
	assert_eq(shell._doc.layers.get_layer(b).parent_id, parent)
	assert_eq(shell._history.version(), v + 1)
	shell._on_layers_move_to_parent([a, b], parent)  # already there -- refused, no dead step
	assert_eq(shell._history.version(), v + 1)


## "To Root" (-1): the batch's nested layers un-nest in ONE undo step; a top-level layer in it is skipped,
## and a repeat finds nothing to un-nest and pushes nothing.
func test_layers_move_to_root_un_nests_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var sub := shell._doc.layers.add_sub_layer(a, "sub")
	var other := shell._doc.layers.add("Other")
	var v := shell._history.version()
	shell._on_layers_move_to_parent([sub, other], -1)
	assert_eq(shell._doc.layers.get_layer(sub).parent_id, -1)
	assert_eq(shell._history.version(), v + 1)
	shell._on_layers_move_to_parent([sub, other], -1)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_eq(shell._doc.layers.get_layer(sub).parent_id, a)


## The lone move is the batch of one: it pushes a step only when something moved (it used to push one
## before checking), and logs like the batch does.
func test_layer_move_to_parent_pushes_and_logs_only_when_something_moved() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var v := shell._history.version()
	LogCapture.start()
	shell._on_layer_move_to_parent(b, a)
	assert_eq(shell._doc.layers.get_layer(b).parent_id, a)
	assert_eq(shell._history.version(), v + 1)
	shell._on_layer_move_to_parent(b, a)  # already there
	shell._on_layer_move_to_parent(a, a)  # onto itself
	assert_eq(shell._history.version(), v + 1)
	shell._on_layer_move_to_parent(b, -1)
	assert_eq(shell._doc.layers.get_layer(b).parent_id, -1)
	assert_eq(LogCapture.lines("[layers] moved"), PackedStringArray([
		"[layers] moved 1 layer(s) into L%d" % a, "[layers] moved 1 layer(s) to root"]))


func test_lines_delete_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var lines: Array[int] = []
	for x in [0, 8]:
		var v1 := shell._doc.vertices.add(Vector2(x, 0))
		var v2 := shell._doc.vertices.add(Vector2(x + 4, 0))
		shell._doc.edges.add(v1, v2, layer_id)
		lines.append(shell._doc.lines.add(PackedInt32Array([v1, v2]), layer_id))
	var v := shell._history.version()
	shell._on_lines_delete(lines)
	assert_null(shell._doc.lines.get_line(lines[0]))
	assert_null(shell._doc.lines.get_line(lines[1]))
	assert_eq(shell._history.version(), v + 1)


## Renaming a shape silently clears use_parent_name; one undo must restore both.
func test_shape_rename_undo_restores_use_parent_name() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._doc.faces.set_side(fid, "left")
	shell._on_shape_use_parent_name_requested(fid, true)
	assert_true(shell._doc.faces.get_use_parent_name(fid))
	shell._on_shape_rename_requested(fid, "Hand")
	assert_false(shell._doc.faces.get_use_parent_name(fid))
	shell._undo()
	assert_true(shell._doc.faces.get_use_parent_name(fid))


func test_shape_tint_target_and_side_tag_are_undoable() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._on_shape_tint_target_requested(fid, true)
	shell._on_shape_side_requested(fid, "v", "top")
	assert_eq(shell._doc.faces.get_side_v(fid), "top")
	shell._undo()
	assert_eq(shell._doc.faces.get_side_v(fid), "")
	shell._undo()
	assert_false(shell._doc.faces.get_face(fid).tint_target)


## A side tag refused by the parent-name conflict guard mutates nothing, so it must push nothing --
## otherwise the rejection would leave a dead undo step that swallows a later Ctrl+Z.
func test_a_rejected_shape_side_tag_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(12, 4), 2, layer_id, Color.BLUE)
	shell._doc.faces.set_side(a, "left")
	shell._on_shape_use_parent_name_requested(a, true)
	shell._on_shape_use_parent_name_requested(b, true)
	var v := shell._history.version()
	shell._on_shape_side_requested(b, "h", "left")       # would compose the same auto-name as a
	assert_eq(shell._doc.faces.get_side(b), "")
	assert_eq(shell._history.version(), v)


func test_document_settings_are_undoable() -> void:
	var shell := await _mount_shell()
	var orig := shell._doc.curved_faces
	shell._on_curved_faces_changed(not orig)
	assert_eq(shell._doc.curved_faces, not orig)
	shell._undo()
	assert_eq(shell._doc.curved_faces, orig)


## The undo stack belongs to the OPEN document -- editing another asset's render category must not
## push its JSON here, or Ctrl+Z would stamp that asset over what is on screen.
func test_render_category_on_another_asset_pushes_nothing() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("other", AssetDocument.new())
	var v := shell._history.version()
	shell._apply_render_category("other", "prop", "")
	assert_eq(shell._history.version(), v)
	shell._apply_render_category(shell._current_key, "prop", "")
	assert_ne(shell._history.version(), v)
	shell._undo()
	assert_eq(shell._doc.render_category, "")


func test_undo_does_not_revert_the_asset_name() -> void:
	var shell := await _mount_shell()
	shell._ctx.begin_change()
	_shape_in(shell)
	shell._ctx.end_change()
	shell._doc.name = "renamed-by-the-store"
	shell._undo()
	assert_eq(shell._doc.name, "renamed-by-the-store")


# --- Undo/redo: live sessions and restored UI state --------------------------

## RecolorSession's commit used to fire AFTER the restore (via the selection change undo causes),
## rewinding + pushing + re-applying pre-undo fills onto the just-restored document.
func test_undo_cancels_a_live_recolor_preview_without_pushing() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._ctx.begin_change()
	shell._doc.faces.set_fill(fid, Color.BLUE)
	shell._ctx.end_change()
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._flat_recolor_session.begin([fid] as Array[int])
	shell._flat_recolor_session.preview(Color.GREEN)
	var depth := shell._history.version()
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).fill, Color.RED)   # the snapshot's fill, not the preview's
	# exactly one stack movement (the undo itself) -- no bogus commit entry rode in behind it
	assert_eq(shell._history.version(), depth + 1)


func test_undo_while_the_opacity_popup_is_open_does_not_commit_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._ctx.begin_change()
	_shape_in(shell)
	shell._ctx.end_change()
	shell._on_layer_opacity_requested(layer_id, Vector2.ZERO)
	shell._on_layer_opacity_previewed(0.25)
	shell._undo()
	assert_empty(shell._editing_opacity_layer_ids)
	assert_eq(shell._doc.layers.get_opacity(layer_id), 1.0)     # the preview was rolled back
	assert_false(shell._history.can_undo())                     # ...and committed nothing


func test_layer_opacity_drag_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._on_layer_opacity_requested(layer_id, Vector2.ZERO)
	shell._on_layer_opacity_previewed(0.8)
	shell._on_layer_opacity_previewed(0.6)
	shell._on_layer_opacity_previewed(0.4)
	shell._on_layer_opacity_committed(0.4)
	assert_eq(shell._doc.layers.get_opacity(layer_id), 0.4)
	shell._undo()
	assert_eq(shell._doc.layers.get_opacity(layer_id), 1.0)
	assert_false(shell._history.can_undo())


func test_layer_opacity_cancel_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._on_layer_opacity_requested(layer_id, Vector2.ZERO)
	shell._on_layer_opacity_previewed(0.3)
	shell._on_layer_opacity_cancelled()
	assert_eq(shell._doc.layers.get_opacity(layer_id), 1.0)
	assert_false(shell._history.can_undo())


func test_undo_of_a_delete_restores_the_selection_and_edit_focus() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var comp := TopologyOps.connected_component(shell._doc, SelectionModel.Kind.FACE, fid)
	var focus: Array[int] = []
	for v in comp["vertices"]:
		focus.append(int(v))
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._canvas.set_edit_focus(focus)
	shell._delete_selected()
	assert_false(shell._doc.faces.has(fid))
	shell._undo()
	assert_true(shell._doc.faces.has(fid))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_eq(shell._canvas.edit_focus_ids().size(), focus.size())


## Redoing a delete leaves the captured ids pointing at nothing -- they must be filtered out, not
## written into the selection or the edit focus.
func test_redo_drops_ids_the_restored_document_no_longer_has() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._delete_selected()
	shell._undo()
	shell._redo()
	assert_false(shell._doc.faces.has(fid))
	assert_false(shell._selection.has(SelectionModel.Kind.FACE, fid))
	for vid in shell._canvas.edit_focus_ids():
		assert_true(shell._doc.vertices.has(vid))


func test_undo_restores_the_active_layer_and_falls_back_when_it_is_gone() -> void:
	var shell := await _mount_shell()
	var first: int = shell._doc.layers.order()[0]
	shell._on_layer_add()
	var added := shell._active_layer
	assert_ne(added, first)
	shell._undo()                                   # undoes the add -- `added` no longer exists
	assert_false(shell._doc.layers.has(added))
	assert_eq(shell._active_layer, first)


# --- Nudge coalescing -------------------------------------------------------

func _arrow(code: Key) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


## Arrows over the Layers panel walk its selection (LayersPanel.try_navigate) instead of nudging; with
## the mouse elsewhere they stay the canvas nudge.
func test_arrows_over_the_layers_panel_navigate_instead_of_nudging() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var vid := int(shell._doc.faces.get_face(fid).loop[0])
	shell._selection.add(SelectionModel.Kind.VERTEX, vid)
	shell._layers._mouse_over = false
	shell._unhandled_key_input(_arrow(KEY_RIGHT))
	assert_true(shell._layers._nav_cursor.is_empty())  # the panel stayed out of it
	var before := shell._doc.vertices.get_pos(vid)
	shell._layers._mouse_over = true
	shell._unhandled_key_input(_arrow(KEY_RIGHT))
	assert_false(shell._layers._nav_cursor.is_empty())
	assert_eq(shell._doc.vertices.get_pos(vid), before)  # ...and nothing was nudged


func test_a_run_of_nudges_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var vid := int(shell._doc.faces.get_face(fid).loop[0])
	var start := shell._doc.vertices.get_pos(vid)
	shell._selection.add(SelectionModel.Kind.VERTEX, vid)
	for i in 5:
		shell._nudge(Vector2i(1, 0))
	assert_ne(shell._doc.vertices.get_pos(vid), start)
	shell._undo()
	assert_eq(shell._doc.vertices.get_pos(vid), start)
	assert_false(shell._history.can_undo())


## Anything else touching history between two taps breaks the run, so the second nudge can't be
## folded into an undo step that no longer describes the state it started from.
func test_an_edit_between_nudges_starts_a_new_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var vid := int(shell._doc.faces.get_face(fid).loop[0])
	shell._selection.add(SelectionModel.Kind.VERTEX, vid)
	shell._nudge(Vector2i(1, 0))
	var mid := shell._doc.vertices.get_pos(vid)
	shell._on_layer_rename(shell._doc.layers.order()[0], "Between")
	shell._nudge(Vector2i(1, 0))
	shell._undo()
	assert_eq(shell._doc.vertices.get_pos(vid), mid)  # only the second nudge came back


# --- Gradient panel target --------------------------------------------------

func _gradient_shape_in(shell: EditorShell, kind: int) -> int:
	var fid := _shape_in(shell)
	var f := shell._doc.faces.get_face(fid)
	f.gradient = FaceGradient.make_default(kind, [] as Array[FaceGradient.Stop], Rect2(4, 4, 2, 2))
	return fid


## The reported bug: clicking a gradient-tinted shape on canvas arms a move (ctx.selecting_for_move),
## which deliberately suppresses the auto-switch to the Gradient tool -- and the panel used to be
## seeded ONLY by that tool, so "Use Gradient" came up checked over an empty stop list. Reported
## against an INNER_EDGE face; the seeding path is kind-agnostic.
func test_selecting_a_gradient_face_mid_move_still_seeds_the_gradient_panel() -> void:
	var shell := await _mount_shell()
	var fid := _gradient_shape_in(shell, FaceGradient.Kind.INNER_EDGE)
	shell._ctx.selecting_for_move = true
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	assert_eq(shell._gradient_panel_face_id, fid)
	assert_eq(shell._gradient_panel._stops.size(), 2)
	assert_eq(shell._gradient_panel._kind_option.get_selected_id(), FaceGradient.Kind.INNER_EDGE)


## GradientHandleTool locks its target on activate() and never re-evaluates it on hover, so with the
## tool already active, selecting a DIFFERENT gradient face left the panel showing the first one's
## stops -- selection has to re-point it.
func test_selecting_another_gradient_face_repoints_the_panel() -> void:
	var shell := await _mount_shell()
	var first := _gradient_shape_in(shell, FaceGradient.Kind.LINEAR)
	var second := _gradient_shape_in(shell, FaceGradient.Kind.RADIAL)
	shell._selection.add(SelectionModel.Kind.FACE, first)
	assert_eq(shell._gradient_panel_face_id, first)
	shell._selection.clear()
	shell._selection.add(SelectionModel.Kind.FACE, second)
	assert_eq(shell._gradient_panel_face_id, second)
	assert_eq(shell._gradient_panel._kind_option.get_selected_id(), FaceGradient.Kind.RADIAL)


## --- SVG asset kind ------------------------------------------------------------------------------
## The shell's per-kind branch and the SVG node dock's handlers. See .claude/docs/SVG_ASSETS.md.

func _svg_shell() -> EditorShell:
	var shell: EditorShell = await _mount_shell()
	shell._doc.make_svg()
	shell._refresh_for_document()
	return shell


func _add_path(shell: EditorShell, name: String, parent: int = -1) -> int:
	var id := shell._doc.svg.add(SvgNode.Kind.PATH, parent)
	shell._doc.svg.get_node(id).name = name
	return id


## A closed square PATH with real fill geometry, for the SVG Colors shell tests -- _add_path's
## bare geometry-less nodes are enough for group/ungroup but never touch or paint anything.
func _add_square(shell: EditorShell, a: Vector2, b: Vector2, color: Color) -> int:
	var id := shell._doc.svg.add(SvgNode.Kind.PATH)
	var n := shell._doc.svg.get_node(id)
	n.fill = color
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	n.subpaths = [sp]
	return id


func test_an_svg_document_swaps_the_layers_dock_for_the_node_dock() -> void:
	var shell := await _svg_shell()
	assert_false(shell._grid_layers_section.visible)
	assert_true(shell._svg_layers_section.visible)


func test_a_grid_document_keeps_the_layers_dock() -> void:
	var shell := await _mount_shell()
	assert_true(shell._grid_layers_section.visible)
	assert_false(shell._svg_layers_section.visible)


func test_an_svg_document_shows_the_svg_actions_section() -> void:
	var shell := await _svg_shell()
	assert_true(shell._svg_actions_section.visible)


func test_a_grid_document_hides_the_svg_actions_section() -> void:
	var shell := await _mount_shell()
	assert_false(shell._svg_actions_section.visible)


## --- Assets panel delete / boot document ----------------------------------------------------------

## Real bug: deleting the open "untitled" minted a fresh blank under the key it had just freed, so the
## row never went away. The open asset's neighbour opens instead.
func test_deleting_the_open_asset_opens_its_neighbour() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	var first := shell._current_key
	shell._on_fs_delete(first)
	assert_false(shell._store.has(first))
	assert_eq(shell._current_key, "zeta")
	assert_eq(shell._store.size(), 1)


func test_deleting_the_only_asset_starts_a_blank_one() -> void:
	var shell := await _mount_shell()
	shell._on_fs_delete(shell._current_key)
	assert_eq(shell._store.size(), 1)
	assert_true(shell._store.has(shell._current_key))


func test_deleting_another_asset_keeps_the_open_one() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	var open_key := shell._current_key
	shell._on_fs_delete("zeta")
	assert_false(shell._store.has("zeta"))
	assert_eq(shell._current_key, open_key)


## --- Recycle Bin (.claude/docs/RECYCLE_BIN.md) ---------------------------------------------------

func _drawn_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.vertices.add(Vector2i(2, 2))
	return doc


## The open asset's latest edits (still inside the autosave debounce) go to the bin with it.
func test_deleting_the_open_drawn_asset_bins_it_with_its_unsaved_edits() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	var key := shell._current_key
	var layer: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer, Color.RED)
	shell._on_fs_delete(key)
	assert_false(shell._store.has(key))
	assert_eq(shell._current_key, "zeta")
	assert_eq(shell._store.bin.size(), 1)
	var e := shell._store.bin.entry(shell._store.bin.ids()[0])
	assert_eq(e["key"], key)
	var binned := AssetDocument.new()
	binned.from_json(e["doc"])
	assert_eq(binned.faces.size(), 1)


func test_deleting_a_blank_asset_skips_the_bin() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", AssetDocument.new())
	shell._on_fs_delete("zeta")
	assert_false(shell._store.has("zeta"))
	assert_eq(shell._store.bin.size(), 0)


## Persisted with the store, so the bin survives a restart.
func test_the_bin_is_saved_with_the_store() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._on_fs_delete("zeta")
	var reloaded := AssetStoreIO.open(shell._store_path())
	assert_not_null(reloaded)
	assert_eq(reloaded.bin.size(), 1)
	assert_false(reloaded.has("zeta"))


func test_restore_puts_the_asset_back_without_switching_the_open_one() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	var open_key := shell._current_key
	shell._on_fs_delete("zeta")
	var id: int = shell._store.bin.ids()[0]
	shell._on_bin_restore([id] as Array[int], false)
	assert_true(shell._store.has("zeta"))
	assert_eq(shell._store.bin.size(), 0)
	assert_eq(shell._current_key, open_key)
	assert_eq(AssetStoreIO.open(shell._store_path()).bin.size(), 0)


func test_purge_drops_the_entry_for_good() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._on_fs_delete("zeta")
	shell._on_bin_purge(shell._store.bin.ids())
	assert_eq(shell._store.bin.size(), 0)
	assert_false(shell._store.has("zeta"))
	assert_eq(AssetStoreIO.open(shell._store_path()).bin.size(), 0)


func test_the_open_bin_popup_follows_a_restore() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._on_fs_delete("zeta")
	shell._on_recycle_bin_requested(Rect2(0.0, 0.0, 28.0, 28.0))
	assert_true(shell._recycle_bin_popup.visible)
	assert_eq(shell._recycle_bin_popup.bin_rows().size(), 1)
	shell._on_bin_restore(shell._store.bin.ids(), false)
	assert_eq(shell._recycle_bin_popup.bin_rows().size(), 0)
	shell._recycle_bin_popup.hide()


func test_delete_restore_and_purge_log_their_lines() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._store.serialize("blank", AssetDocument.new())
	LogCapture.start()
	shell._on_fs_delete("zeta")
	shell._on_fs_delete("blank")
	var id: int = shell._store.bin.ids()[0]
	shell._on_recycle_bin_requested(Rect2(0.0, 0.0, 28.0, 28.0))
	shell._on_bin_restore([id] as Array[int], false)
	shell._on_fs_delete("zeta")
	var id2: int = shell._store.bin.ids()[0]
	shell._on_bin_purge([id2] as Array[int])
	shell._recycle_bin_popup.hide()
	assert_eq(LogCapture.lines("[fs] deleted"), PackedStringArray([
		"[fs] deleted zeta bin=#%d dropped=0" % id,
		"[fs] deleted blank bin=- dropped=1",
		"[fs] deleted zeta bin=#%d dropped=0" % id2,
	]))
	assert_eq(LogCapture.lines("[bin]"), PackedStringArray([
		"[bin] open n=1",
		"[bin] restored #%d zeta -> zeta" % id,
		"[bin] purged #%d zeta" % id2,
	]))


func test_restore_and_open_switches_to_the_restored_asset() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._on_fs_delete("zeta")
	shell._on_recycle_bin_requested(Rect2(0.0, 0.0, 28.0, 28.0))
	shell._on_bin_restore(shell._store.bin.ids(), true)
	assert_eq(shell._current_key, "zeta")
	assert_false(shell._recycle_bin_popup.visible)


func test_a_folder_delete_restores_as_one_group() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("props/a", _drawn_doc())
	shell._store.serialize("props/b", _drawn_doc())
	shell._on_fs_delete("props")
	assert_size(shell._store.bin.list_grouped(), 1)
	LogCapture.start()
	shell._on_bin_restore(shell._store.bin.ids(), false)
	assert_true(shell._store.has("props/a"))
	assert_true(shell._store.has("props/b"))
	assert_eq(LogCapture.lines("[bin]"), PackedStringArray(["[bin] restored n=2 renamed=0"]))
	assert_eq(shell._status._action_result.text, "Restored 2 assets")


func test_empty_bin_purges_everything_and_saves() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("a", _drawn_doc())
	shell._store.serialize("b", _drawn_doc())
	shell._on_fs_delete("a")
	shell._on_fs_delete("b")
	LogCapture.start()
	shell._on_bin_empty()
	assert_eq(shell._store.bin.size(), 0)
	assert_eq(AssetStoreIO.open(shell._store_path()).bin.size(), 0)
	assert_eq(LogCapture.lines("[bin]"), PackedStringArray(["[bin] emptied n=2"]))
	assert_eq(shell._status._action_result.text, "Emptied the Recycle Bin (2 assets deleted forever)")
	assert_eq(shell._filesystem._bin_glyph.count, 0)


## A delete says where the asset went, badges the bin button and pulses it.
func test_a_delete_reports_to_the_status_bar_and_pulses_the_bin() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._on_fs_delete("zeta")
	assert_eq(shell._status._action_result.text, "Moved zeta to the Recycle Bin")
	assert_eq(shell._filesystem._bin_glyph.count, 1)
	assert_gt(shell._filesystem._bin_glyph.pulse, 0.0)
	shell._store.serialize("blank", AssetDocument.new())
	shell._on_fs_delete("blank")
	assert_eq(shell._status._action_result.text, "Deleted blank (empty, not kept)")


func test_a_restore_under_a_taken_name_says_so() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("zeta", _drawn_doc())
	shell._on_fs_delete("zeta")
	shell._store.serialize("zeta", AssetDocument.new())
	shell._on_bin_restore(shell._store.bin.ids(), false)
	assert_true(shell._store.has("zeta_restored"))
	assert_eq(shell._status._action_result.text, "Restored zeta as zeta_restored (name was taken)")


## Real bug: boot minted (and saved) a blank "untitled-N" before reopening the last asset, one stray
## entry per launch.
func test_boot_reopens_the_last_asset_without_minting_a_blank() -> void:
	var store := AssetStore.new()
	var doc := AssetDocument.new()
	doc.name = "keep"
	store.serialize("keep", doc)
	DirAccess.make_dir_recursive_absolute("user://svgedit_tmp_test")
	AssetStoreIO.save(store, "user://svgedit_tmp_test/library.svgartdb")
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "keep")
	var shell := await _mount_shell()
	assert_eq(shell._current_key, "keep")
	assert_eq(shell._store.all_keys(), ["keep"] as Array[String])


func test_boot_opens_a_neighbour_when_the_last_asset_is_gone() -> void:
	var store := AssetStore.new()
	store.serialize("other", AssetDocument.new())
	DirAccess.make_dir_recursive_absolute("user://svgedit_tmp_test")
	AssetStoreIO.save(store, "user://svgedit_tmp_test/library.svgartdb")
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "gone")
	var shell := await _mount_shell()
	assert_eq(shell._current_key, "other")
	assert_eq(shell._store.size(), 1)


## --- Open SVG (file bar, opens a real .svg file off disk) -----------------------------------------
## _on_open_svg_path is the file_selected handler behind the "Open SVG" button; these call it
## directly the same way the arrange-menu tests call _on_arrange_menu_action for an unclickable
## PopupMenu -- a FileDialog can't be driven headlessly either.

const _DRAWABLE_SVG := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 32 32"><rect width="32" height="32"/></svg>'
const _EMPTY_SVG := '<svg xmlns="http://www.w3.org/2000/svg"></svg>'


func _write_fixture_svg(name: String, contents: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://svgedit_tmp_test")
	var path := "user://svgedit_tmp_test/%s" % name
	_write(path, contents)
	return path


func test_opening_an_svg_file_mints_an_asset_named_after_the_file() -> void:
	var shell := await _mount_shell()
	var path := _write_fixture_svg("vic.svg", _DRAWABLE_SVG)
	shell._on_open_svg_path(path)
	assert_true(shell._doc.is_svg())
	assert_eq(shell._doc.name, "vic")
	assert_true(shell._store.has("vic_svg"), "the key carries the hidden suffix, the name does not")
	assert_gt(shell._doc.svg.size(), 0)


func test_opening_the_same_svg_twice_mints_a_second_key() -> void:
	var shell := await _mount_shell()
	var path := _write_fixture_svg("vic.svg", _DRAWABLE_SVG)
	shell._on_open_svg_path(path)
	shell._on_open_svg_path(path)
	assert_true(shell._store.has("vic_svg"))
	assert_true(shell._store.has("vic-2_svg"), "the number goes before the hidden suffix")
	assert_eq(shell._current_key, "vic-2_svg")
	assert_eq(shell._doc.name, "vic-2")


func test_opening_an_svg_from_a_grid_document_leaves_it_in_the_store() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var grid_key := shell._current_key
	shell._mark_dirty()
	shell._save()  # flush the grid doc to the store now, so opening the SVG can't be seen to erase it
	var path := _write_fixture_svg("vic.svg", _DRAWABLE_SVG)
	shell._on_open_svg_path(path)
	assert_true(shell._doc.is_svg())
	assert_eq(shell._current_key, "vic_svg")
	assert_true(shell._store.has(grid_key))


func test_opening_a_file_with_nothing_drawable_changes_nothing() -> void:
	var shell := await _mount_shell()
	var before_key := shell._current_key
	var path := _write_fixture_svg("empty.svg", _EMPTY_SVG)
	shell._on_open_svg_path(path)
	assert_eq(shell._current_key, before_key)
	assert_false(shell._doc.is_svg())
	assert_false(shell._store.has("empty_svg"))


func test_opening_a_missing_path_changes_nothing() -> void:
	var shell := await _mount_shell()
	var before_key := shell._current_key
	shell._on_open_svg_path("user://svgedit_tmp_test/does_not_exist.svg")
	assert_eq(shell._current_key, before_key)
	assert_false(shell._doc.is_svg())


## --- "New" kind chooser ---------------------------------------------------------------------------
## _new() (ribbon button, Assets-column footer, Ctrl+N) opens a PopupMenu rather than creating a
## document directly -- can't click a PopupMenu headlessly, so these call the chosen-kind handler
## the menu's id_pressed would, same as the arrange-menu tests do for _on_arrange_menu_action.

func test_new_alone_creates_no_document() -> void:
	var shell := await _mount_shell()
	var key_before := shell._current_key
	shell._new()
	assert_eq(shell._current_key, key_before)


func test_choosing_grid_kind_makes_a_grid_document() -> void:
	var shell := await _mount_shell()
	shell._on_new_kind_chosen(EditorShell.NewKind.GRID)
	assert_false(shell._doc.is_svg())
	assert_not_empty(shell._doc.layers.order())


func test_choosing_svg_kind_makes_an_svg_document() -> void:
	var shell := await _mount_shell()
	shell._on_new_kind_chosen(EditorShell.NewKind.SVG)
	assert_true(shell._doc.is_svg())


## A new SVG asset is stored under the hidden suffix but named plainly, so it shares "untitled" with a
## new grid asset instead of being called "untitled_svg".
func test_a_new_svg_asset_has_the_hidden_suffix_in_its_key_and_not_in_its_name() -> void:
	var shell := await _mount_shell()
	shell._on_new_kind_chosen(EditorShell.NewKind.SVG)
	assert_eq(shell._current_key, "untitled_svg")
	assert_eq(shell._doc.name, "untitled")


func test_a_second_new_svg_asset_numbers_before_the_hidden_suffix() -> void:
	var shell := await _mount_shell()
	shell._on_new_kind_chosen(EditorShell.NewKind.SVG)
	shell._on_new_kind_chosen(EditorShell.NewKind.SVG)
	assert_eq(shell._current_key, "untitled-2_svg")
	assert_eq(shell._doc.name, "untitled-2")


## Regression: a New asset only reached the store on its first edit's autosave, so the Assets panel
## showed no row for it until then.
func test_new_grid_asset_is_in_the_store_at_once() -> void:
	var shell := await _mount_shell()
	shell._on_new_kind_chosen(EditorShell.NewKind.GRID)
	assert_true(shell._store.has(shell._current_key))
	assert_eq(shell._store.render_category_of(shell._current_key), "")


func test_new_svg_asset_is_in_the_store_at_once() -> void:
	var shell := await _mount_shell()
	shell._on_new_kind_chosen(EditorShell.NewKind.SVG)
	assert_true(shell._store.has(shell._current_key))


func test_new_asset_row_is_revealed_active_even_in_a_collapsed_section() -> void:
	var shell := await _mount_shell()
	shell._filesystem._category_expanded[""] = false
	shell._on_new_kind_chosen(EditorShell.NewKind.GRID)
	await _await_frames(1)
	var row := shell._filesystem._row_for(shell._current_key)
	assert_not_null(row)
	assert_true(row._is_active)
	assert_true(shell._filesystem._category_expanded[""])


func test_the_toolbar_swaps_columns_with_the_document_kind() -> void:
	var shell := await _svg_shell()
	assert_false(shell._toolbar._grid_group.visible)
	assert_true(shell._toolbar._svg_group.visible)
	shell._doc = AssetDocument.new()
	shell._ctx.doc = shell._doc
	shell._refresh_for_document()
	assert_true(shell._toolbar._grid_group.visible)
	assert_false(shell._toolbar._svg_group.visible)


func test_an_svg_document_arms_its_own_select_tool() -> void:
	var shell := await _svg_shell()
	assert_eq(shell._tools.active_id(), ToolController.Id.SVG_SELECT)


func test_toggling_visibility_flips_the_node_and_is_undoable() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._on_svg_visibility_toggled(id)
	assert_false(shell._doc.svg.get_node(id).visible)
	shell._undo()
	assert_true(shell._doc.svg.get_node(id).visible)


func test_renaming_a_node_is_undoable_and_a_no_op_rename_pushes_nothing() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._on_svg_renamed(id, "b")
	assert_eq(shell._doc.svg.get_node(id).name, "b")
	shell._on_svg_renamed(id, "b")  # same name: must not push a dead undo step
	shell._undo()
	assert_eq(shell._doc.svg.get_node(id).name, "a")


func test_deleting_a_node_removes_it_and_is_undoable() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._on_svg_delete_requested(id)
	assert_false(shell._doc.svg.has(id))
	shell._undo()
	assert_true(shell._doc.svg.has(id))


func test_raise_and_lower_move_a_node_among_its_siblings() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))
	shell._on_svg_raise_requested(a)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([b, a]))
	shell._on_svg_lower_requested(a)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))


func test_raising_the_topmost_node_is_a_no_op() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._on_svg_raise_requested(b)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))


func test_grouping_wraps_the_selection_and_keeps_its_stacking() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._on_svg_group_requested(PackedInt32Array([a, b]))
	assert_size(shell._doc.svg.roots(), 1)
	var gid := shell._doc.svg.roots()[0]
	assert_true(shell._doc.svg.get_node(gid).is_group())
	assert_eq(shell._doc.svg.children_of(gid), PackedInt32Array([a, b]))


func test_grouping_needs_at_least_two_nodes() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	shell._on_svg_group_requested(PackedInt32Array([a]))
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a]))


func test_grouping_a_selection_spanning_two_parents_is_refused() -> void:
	# There is no single correct place to put the result, and silently picking one moves artwork.
	var shell := await _svg_shell()
	var g := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var inside := _add_path(shell, "inside", g)
	var outside := _add_path(shell, "outside")
	var before := shell._doc.svg.size()
	shell._on_svg_group_requested(PackedInt32Array([inside, outside]))
	assert_eq(shell._doc.svg.size(), before, "nothing should have been created")


func test_ungrouping_dissolves_a_group_and_keeps_its_children() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._on_svg_group_requested(PackedInt32Array([a, b]))
	var gid := shell._doc.svg.roots()[0]
	shell._on_svg_ungroup_requested(gid)
	assert_false(shell._doc.svg.has(gid))
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))


## Regression: a transformed/semi-transparent group used to drop both on ungroup, silently moving
## or fading its children instead of leaving the picture unchanged.
func test_ungrouping_preserves_the_groups_transform_and_opacity() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	shell._on_svg_group_requested(PackedInt32Array([a, _add_path(shell, "b")]))
	var gid := shell._doc.svg.roots()[0]
	var group := shell._doc.svg.get_node(gid)
	group.transform = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(5, -3))
	group.opacity = 0.4
	var child := shell._doc.svg.get_node(a)
	var expected_world := shell._doc.svg.world_transform(a)
	var expected_opacity := group.opacity * child.opacity
	shell._on_svg_ungroup_requested(gid)
	assert_true(shell._doc.svg.world_transform(a).is_equal_approx(expected_world))
	assert_true(is_equal_approx(child.opacity, expected_opacity))


## --- Ungroup All: flatten a group, keeping the clicked group itself ---------------------------

func test_ungroup_all_flattens_every_nested_group_into_the_clicked_one() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var a := _add_path(shell, "a", outer)
	var inner := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var b := _add_path(shell, "b", inner)
	var deep := shell._doc.svg.add(SvgNode.Kind.GROUP, inner)
	var c := _add_path(shell, "c", deep)
	shell._on_svg_ungroup_all_requested(outer)
	assert_true(shell._doc.svg.has(outer), "the clicked group itself survives")
	assert_false(shell._doc.svg.has(inner))
	assert_false(shell._doc.svg.has(deep))
	# Paint order is the depth-first walk, so the flattened children read a, b, c.
	assert_eq(shell._doc.svg.children_of(outer), PackedInt32Array([a, b, c]))


func test_ungroup_all_preserves_each_nested_paths_world_transform_and_opacity() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var inner := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var p := _add_path(shell, "p", inner)
	# The clicked group's own transform must NOT be composed in -- it stays the parent.
	shell._doc.svg.get_node(outer).transform = Transform2D(0.0, Vector2(3, 1))
	shell._doc.svg.get_node(inner).transform = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(5, -3))
	shell._doc.svg.get_node(inner).opacity = 0.5
	var node := shell._doc.svg.get_node(p)
	var expected_world := shell._doc.svg.world_transform(p)
	var expected_opacity := 0.5 * node.opacity
	shell._on_svg_ungroup_all_requested(outer)
	assert_true(shell._doc.svg.world_transform(p).is_equal_approx(expected_world))
	assert_true(is_equal_approx(node.opacity, expected_opacity))


## A clipped or hidden inner group cannot be dissolved without changing the picture (the clip lives
## in that group's own space; dissolving a hidden one would make its children appear), so it moves
## up whole instead.
func test_ungroup_all_moves_a_clipped_or_hidden_inner_group_up_whole() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var wrapper := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var hidden := shell._doc.svg.add(SvgNode.Kind.GROUP, wrapper)
	shell._doc.svg.get_node(hidden).visible = false
	var hidden_kid := _add_path(shell, "hidden_kid", hidden)
	var clipped := shell._doc.svg.add(SvgNode.Kind.GROUP, wrapper)
	var sp := SvgSubpath.new()
	sp.closed = true
	for at in [Vector2.ZERO, Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		sp.add_anchor(at)
	var clip: Array[SvgSubpath] = [sp]
	shell._doc.svg.get_node(clipped).clip_subpaths = clip
	var clipped_kid := _add_path(shell, "clipped_kid", clipped)
	shell._on_svg_ungroup_all_requested(outer)
	assert_false(shell._doc.svg.has(wrapper), "the plain wrapper still dissolves")
	assert_eq(shell._doc.svg.children_of(outer), PackedInt32Array([hidden, clipped]))
	assert_eq(shell._doc.svg.children_of(hidden), PackedInt32Array([hidden_kid]))
	assert_eq(shell._doc.svg.children_of(clipped), PackedInt32Array([clipped_kid]))


func test_ungroup_all_on_a_group_with_no_nested_group_pushes_no_undo_step() -> void:
	var shell := await _svg_shell()
	var g := shell._doc.svg.add(SvgNode.Kind.GROUP)
	_add_path(shell, "a", g)
	shell._history.clear()
	shell._on_svg_ungroup_all_requested(g)
	assert_false(shell._history.can_undo())


func test_ungroup_all_is_a_single_undo_step() -> void:
	var shell := await _svg_shell()
	var outer := shell._doc.svg.add(SvgNode.Kind.GROUP)
	var inner := shell._doc.svg.add(SvgNode.Kind.GROUP, outer)
	var a := _add_path(shell, "a", inner)
	shell._history.clear()
	shell._on_svg_ungroup_all_requested(outer)
	shell._undo()
	assert_true(shell._doc.svg.has(inner))
	assert_eq(shell._doc.svg.get_node(a).parent_id, inner)


func test_ungroup_all_on_a_path_does_nothing() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	shell._on_svg_ungroup_all_requested(a)
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a]))


func test_grouping_is_a_single_undo_step() -> void:
	var shell := await _svg_shell()
	var a := _add_path(shell, "a")
	var b := _add_path(shell, "b")
	shell._on_svg_group_requested(PackedInt32Array([a, b]))
	shell._undo()
	assert_eq(shell._doc.svg.roots(), PackedInt32Array([a, b]))
	assert_eq(shell._doc.svg.get_node(a).parent_id, -1)


func test_the_node_selection_drops_ids_the_tree_no_longer_has() -> void:
	var shell := await _svg_shell()
	var id := _add_path(shell, "a")
	shell._svg_selection.select_only(id)
	shell._on_svg_delete_requested(id)
	assert_false(shell._svg_selection.has(id))


## --- SVG Filter -------------------------------------------------------------------------------------
## The scope contract: empty selection scopes to every node, a non-empty one pins to exactly that
## selection. The panel's own reset criteria then re-selects the whole pinned scope -- see
## .claude/docs/SVG_ASSETS.md "Filter".

func test_opening_the_filter_with_no_selection_scopes_to_every_node() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var b := _add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._on_svg_filter_toggled(true, Rect2())
	assert_eq(shell._svg_filter_scope_ids.size(), 0)  # empty scope == "everything", SvgFilter.stats' convention
	assert_eq(shell._svg_filter_rows.size(), 2)
	assert_true(shell._svg_selection.has(a))
	assert_true(shell._svg_selection.has(b))
	assert_true(shell._svg_filter_panel.visible)


func test_opening_the_filter_with_a_selection_pins_to_exactly_that_selection() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)  # NOT selected -- must be excluded
	shell._svg_selection.select_only(a)
	shell._on_svg_filter_toggled(true, Rect2())
	assert_eq(shell._svg_filter_scope_ids, PackedInt32Array([a]))
	assert_eq(shell._svg_filter_rows.size(), 1)
	assert_eq(shell._svg_selection.ids(), PackedInt32Array([a]))


func test_criteria_changed_narrows_the_selection_to_matches() -> void:
	var shell := await _svg_shell()
	var red := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._on_svg_filter_toggled(true, Rect2())
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._apply_svg_filter_criteria(c)
	assert_eq(shell._svg_selection.ids(), PackedInt32Array([red]))


func test_closing_the_filter_clears_isolate_dimming() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var blue := _add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._on_svg_filter_toggled(true, Rect2())
	shell._on_svg_filter_isolate_toggled(true)
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._apply_svg_filter_criteria(c)
	assert_true(shell._canvas._svg_filter_dim.has(blue))  # blue didn't match RED -- dimmed
	shell._on_svg_filter_toggled(false, Rect2())
	assert_true(shell._canvas._svg_filter_dim.is_empty())
	assert_false(shell._svg_filter_panel.visible)


func test_rescope_pins_to_the_current_matches() -> void:
	var shell := await _svg_shell()
	var red := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._on_svg_filter_toggled(true, Rect2())
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._apply_svg_filter_criteria(c)
	shell._on_svg_filter_rescope_requested()
	assert_eq(shell._svg_filter_scope_ids, PackedInt32Array([red]))
	assert_eq(shell._svg_filter_rows.size(), 1)


func test_reset_restores_the_scope_captured_at_open() -> void:
	var shell := await _svg_shell()
	var red := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var blue := _add_square(shell, Vector2(4, 0), Vector2(6, 2), Color.BLUE)
	shell._on_svg_filter_toggled(true, Rect2())  # opens with no selection -> scope == everything
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	shell._apply_svg_filter_criteria(c)
	shell._on_svg_filter_rescope_requested()
	assert_eq(shell._svg_filter_rows.size(), 1)
	shell._on_svg_filter_reset_requested()
	assert_eq(shell._svg_filter_rows.size(), 2)
	assert_true(shell._svg_selection.has(red))
	assert_true(shell._svg_selection.has(blue))


func test_a_document_switch_closes_the_filter_panel() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	shell._on_svg_filter_toggled(true, Rect2())
	assert_true(shell._svg_filter_panel.visible)
	shell._apply_document_kind()
	assert_false(shell._svg_filter_panel.visible)


## --- SVG Colors ---------------------------------------------------------------------------------
## The scope contract mirrors Filter's own (see "SVG Filter" above): empty selection scopes to every
## node, a non-empty one pins to exactly that selection. See .claude/docs/SVG_ASSETS.md
## "Similar Colors".

func test_opening_colors_with_no_selection_scopes_to_every_node() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	shell._on_svg_colors_toggled(true, Rect2())
	assert_eq(shell._svg_colors_scope_ids.size(), 0)  # empty scope == "everything"
	assert_eq(shell._svg_colors_rows.size(), 2)
	assert_true(shell._svg_colors_panel.visible)


func test_opening_colors_with_a_selection_pins_to_exactly_that_selection() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))  # NOT selected
	shell._svg_selection.select_only(a)
	shell._on_svg_colors_toggled(true, Rect2())
	assert_eq(shell._svg_colors_scope_ids, PackedInt32Array([a]))
	assert_eq(shell._svg_colors_rows.size(), 1)


func test_opening_colors_closes_the_filter_panel_and_vice_versa() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	shell._on_svg_filter_toggled(true, Rect2())
	assert_true(shell._svg_filter_panel.visible)
	shell._on_svg_colors_toggled(true, Rect2())
	assert_true(shell._svg_colors_panel.visible)
	assert_false(shell._svg_filter_panel.visible)
	shell._on_svg_filter_toggled(true, Rect2())
	assert_true(shell._svg_filter_panel.visible)
	assert_false(shell._svg_colors_panel.visible)


func test_repaint_changes_fills_pushes_one_undo_step_and_undo_restores() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var v := shell._history.version()
	var target := Color(0.10, 0.10, 0.10)
	var assignment := SvgColorSuggest.Assignment.new()
	assignment.ids = PackedInt32Array([a, b])
	assignment.color = target
	shell._on_svg_colors_repaint_requested([assignment] as Array[SvgColorSuggest.Assignment])
	assert_eq(shell._doc.svg.get_node(a).fill, target)
	assert_eq(shell._doc.svg.get_node(b).fill, target)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_ne(shell._doc.svg.get_node(b).fill, target)


func test_repaint_with_nothing_to_change_pushes_no_undo_entry() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var v := shell._history.version()
	var assignment := SvgColorSuggest.Assignment.new()
	assignment.ids = PackedInt32Array([a])
	assignment.color = Color.RED
	shell._on_svg_colors_repaint_requested([assignment] as Array[SvgColorSuggest.Assignment])
	assert_eq(shell._history.version(), v)


func test_a_repainted_group_disappears_from_the_panel() -> void:
	var shell := await _svg_shell()
	var a := _add_square(shell, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _add_square(shell, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	shell._on_svg_colors_toggled(true, Rect2())
	assert_eq(shell._svg_colors_panel._row_containers.size(), 1)
	var assignment := SvgColorSuggest.Assignment.new()
	assignment.ids = PackedInt32Array([a, b])
	assignment.color = Color(0.10, 0.10, 0.10)
	shell._on_svg_colors_repaint_requested([assignment] as Array[SvgColorSuggest.Assignment])
	assert_eq(shell._svg_colors_panel._row_containers.size(), 0)


func test_a_document_switch_closes_the_colors_panel() -> void:
	var shell := await _svg_shell()
	_add_square(shell, Vector2(0, 0), Vector2(2, 2), Color.RED)
	shell._on_svg_colors_toggled(true, Rect2())
	assert_true(shell._svg_colors_panel.visible)
	shell._apply_document_kind()
	assert_false(shell._svg_colors_panel.visible)


## --- Copy as Grid Asset ---------------------------------------------------------------------------
## The Assets column's SVG-only conversion action (see SvgToGrid). Non-destructive, writes a NEW
## store entry, does not switch the active document, and takes no undo entry -- it edits a DIFFERENT
## AssetDocument than the open one, same rule _apply_render_category's non-current branch states.

## Seeds a stored SVG asset under `key` holding one filled square, WITHOUT opening it.
func _store_svg_asset(shell: EditorShell, key: String) -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(10.0, 10.0))
	sp.add_anchor(Vector2(0.0, 10.0))
	doc.svg.get_node(id).subpaths.append(sp)
	shell._store.serialize(key, doc)


func test_copy_as_grid_writes_the_grid_twin_under_the_plain_name() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	assert_true(shell._store.has("vector"))
	var made := shell._store.materialize("vector")
	assert_false(made.is_svg())
	assert_size(made.faces.ids(), 1)
	assert_eq(made.name, "vector")


func test_copy_as_grid_leaves_the_source_untouched() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	assert_true(shell._store.materialize("vector_svg").is_svg())


func test_copy_as_grid_does_not_switch_the_active_document() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	var key_before := shell._current_key
	shell._on_fs_copy_as_grid("vector_svg")
	assert_eq(shell._current_key, key_before)


func test_copy_as_grid_pushes_no_undo_entry() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._history.clear()
	shell._on_fs_copy_as_grid("vector_svg")
	assert_false(shell._history.can_undo())


func test_copy_as_grid_on_a_grid_asset_writes_nothing() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("plain", AssetDocument.new())
	var size_before := shell._store.size()
	shell._on_fs_copy_as_grid("plain")
	assert_eq(shell._store.size(), size_before)


func test_copy_as_grid_numbers_past_a_collision() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	assert_true(shell._store.has("vector"))
	assert_true(shell._store.has("vector-2"))


func test_copy_as_grid_keeps_the_sources_folder() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "art/vector_svg")
	shell._on_fs_copy_as_grid("art/vector_svg")
	assert_true(shell._store.has("art/vector"))


func test_the_twin_and_its_source_show_under_one_name_in_the_assets_panel() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	var shown: Array = []
	for r: Dictionary in shell._store.list_tree_for_category("", {}):
		if String(r["path"]) in ["vector", "vector_svg"]:
			shown.append(String(r["name"]))
	assert_eq(shown, ["vector", "vector"])


## The twin's row is a lookalike of its source's, so Copy as Grid flashes it.
func test_copy_as_grid_flashes_the_new_twins_row() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	assert_true(await _await_until(func() -> bool:
		var row := shell._filesystem._row_for("vector")
		return row != null and row.is_highlighted(), 3000))


## --- Update Grid Asset ---------------------------------------------------------------------------
## Re-converting an SVG into its existing grid twin (the grid asset under the same name) REPLACES that
## asset (no "-2" pile-up), keeps its game metadata, reloads it if it is open, and only acts after the
## dialog's Replace.

## Adds a second square to the stored SVG asset `key`, so a re-conversion visibly differs.
func _grow_svg_asset(shell: EditorShell, key: String) -> void:
	var doc := shell._store.materialize(key)
	var id := doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2(20, 0), Vector2(30, 0), Vector2(30, 10), Vector2(20, 10)]:
		sp.add_anchor(p)
	doc.svg.get_node(id).subpaths.append(sp)
	shell._store.serialize(key, doc)


func test_update_grid_replaces_the_copy_in_place_and_keeps_its_metadata() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	var grid := shell._store.materialize("vector")
	grid.render_category = "prop"
	shell._store.serialize("vector", grid)
	_grow_svg_asset(shell, "vector_svg")
	shell._replace_grid_asset("vector_svg", "vector")
	assert_false(shell._store.has("vector-2"))
	var made := shell._store.materialize("vector")
	assert_size(made.faces.ids(), 2, "the new conversion replaced the old one")
	assert_eq(made.render_category, "prop", "the copy's own category survives")
	assert_eq(made.name, "vector")


func test_update_grid_reloads_the_open_copy_with_a_fresh_history() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	shell._do_open("vector")
	shell._ctx.begin_change()
	TopologyOps.add_default_shape(shell._doc, Vector2i(40, 40), 2, shell._doc.layers.order()[0], Color.RED)
	shell._ctx.end_change()
	_grow_svg_asset(shell, "vector_svg")
	shell._replace_grid_asset("vector_svg", "vector")
	assert_eq(shell._current_key, "vector")
	assert_size(shell._doc.faces.ids(), 2, "the open document IS the new conversion, the hand edit gone")
	assert_false(shell._history.can_undo())
	assert_size(shell._store.materialize("vector").faces.ids(), 2)


func test_update_grid_asks_before_touching_anything() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_copy_as_grid("vector_svg")
	_grow_svg_asset(shell, "vector_svg")
	shell._on_fs_update_grid("vector_svg")
	assert_true(shell._replace_grid_dialog.visible)
	assert_size(shell._store.materialize("vector").faces.ids(), 1, "nothing replaced yet")
	shell._replace_grid_dialog.hide()  # a dismissal (no Replace) leaves the copy alone
	assert_size(shell._store.materialize("vector").faces.ids(), 1)


func test_update_grid_without_a_twin_asks_nothing() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_update_grid("vector_svg")
	assert_false(shell._replace_grid_dialog.visible)


## "x_svg_svg" shows as "x_svg", whose twin key "x_svg" holds ANOTHER svg asset: that is no grid asset
## to replace, so the dialog never opens (Update would otherwise overwrite an SVG with a grid doc).
func test_update_grid_never_targets_an_svg_asset_sitting_at_the_twin_key() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "x_svg_svg")
	_store_svg_asset(shell, "x_svg")
	shell._on_fs_update_grid("x_svg_svg")
	assert_false(shell._replace_grid_dialog.visible)
	assert_true(shell._store.materialize("x_svg").is_svg())


## --- Renaming an SVG asset -----------------------------------------------------------------------

func test_renaming_the_open_svg_asset_keeps_its_hidden_suffix_and_shows_the_new_name() -> void:
	var shell := await _mount_shell()
	shell._on_open_svg_path(_write_fixture_svg("vic.svg", _DRAWABLE_SVG))
	shell._on_fs_rename("vic_svg", "head")
	assert_eq(shell._current_key, "head_svg")
	assert_eq(shell._doc.name, "head")
	assert_true(shell._store.has("head_svg"))
	assert_false(shell._store.has("vic_svg"))


func test_renaming_a_closed_svg_asset_syncs_its_stored_name() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_rename("vector_svg", "shape")
	assert_true(shell._store.has("shape_svg"))
	assert_eq(shell._store.name_of("shape_svg"), "shape")


func test_duplicating_an_svg_asset_keeps_the_hidden_suffix_last() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_duplicate("vector_svg")
	assert_true(shell._store.has("vector_copy_svg"))
	assert_eq(shell._store.name_of("vector_copy_svg"), "vector_copy")


func test_restoring_an_svg_asset_onto_a_taken_key_keeps_the_hidden_suffix_last() -> void:
	var shell := await _mount_shell()
	_store_svg_asset(shell, "vector_svg")
	shell._on_fs_delete("vector_svg")
	_store_svg_asset(shell, "vector_svg")  # the key is taken again
	var ids: Array[int] = shell._store.bin.ids()
	shell._on_bin_restore(ids, false)
	assert_true(shell._store.has("vector_restored_svg"))
	assert_eq(shell._store.name_of("vector_restored_svg"), "vector_restored")


## A saved copy of an SVG asset defaults to its stored name, so it never collides with its grid twin's.
func test_save_a_copy_defaults_an_svg_asset_to_its_stored_name() -> void:
	var shell := await _mount_shell()
	shell._on_open_svg_path(_write_fixture_svg("vic.svg", _DRAWABLE_SVG))
	shell._save_as()
	assert_eq(shell._save_dialog.current_file, "vic_svg." + DocumentIO.EXTENSION)
	shell._save_dialog.hide()


## --- Importing a .svgart file ---------------------------------------------------------------------
## `_on_open_path` mints a new store entry for ANY kind: an SVG doc's key gets the hidden suffix by its
## kind, and its name -- what the file says -- is neither stripped nor converted.

func _save_svgart(doc: AssetDocument, file: String) -> String:
	DirAccess.make_dir_recursive_absolute("user://svgedit_tmp_test")
	var path := "user://svgedit_tmp_test/%s" % file
	assert_eq(DocumentIO.save(doc, path), OK)
	return path


func test_importing_an_svg_svgart_mints_a_suffixed_key_and_keeps_its_name() -> void:
	var shell := await _mount_shell()
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.name = "vic"
	doc.svg.add(SvgNode.Kind.PATH)
	var path := _save_svgart(doc, "vic.svgart")
	shell._on_open_path(path)
	assert_eq(shell._current_key, "vic_svg")
	assert_true(shell._doc.is_svg())
	assert_eq(shell._doc.name, "vic")
	shell._on_open_path(path)
	assert_eq(shell._current_key, "vic-2_svg")
	assert_eq(shell._doc.name, "vic-2")


func test_importing_a_grid_svgart_keeps_a_plain_key() -> void:
	var shell := await _mount_shell()
	var doc := AssetDocument.new()
	doc.name = "rock"
	TopologyOps.add_default_shape(doc, Vector2i(2, 2), 2, doc.layers.order()[0], Color.RED)
	var path := _save_svgart(doc, "rock.svgart")
	shell._on_open_path(path)
	assert_eq(shell._current_key, "rock")
	assert_false(shell._doc.is_svg())


## --- Paste as Grid ------------------------------------------------------------------------------
## Clipboard SVG straight to a grid asset: the SVG source is stored (never opened), its SvgGridPipeline
## conversion lands beside it under the same name and is what becomes the active document.

func _pasted_tree() -> SvgTree:
	var tree := SvgTree.new()
	var id := tree.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(10.0, 10.0))
	sp.add_anchor(Vector2(0.0, 10.0))
	tree.get_node(id).subpaths.append(sp)
	return tree


func test_paste_as_grid_stores_the_svg_source_and_opens_its_grid_conversion() -> void:
	var shell := await _mount_shell()
	shell._land_svg_as_grid(_pasted_tree(), 16)
	assert_eq(shell._current_key, "pasted")
	assert_eq(shell._doc.name, "pasted")
	var source_key := SvgAssetKey.stored(shell._current_key)
	assert_true(shell._store.has(source_key))
	assert_true(shell._store.materialize(source_key).is_svg())
	assert_eq(shell._store.name_of(source_key), "pasted")
	assert_false(shell._doc.is_svg())
	assert_size(shell._doc.faces.ids(), 1)


## A second paste must not leave a source and a grid copy with different names, even when the plain
## name is held by something else (here a grid asset, which a naive "pasted" + "pasted_svg" would trip on).
func test_paste_as_grid_mints_a_matching_pair_past_a_taken_name() -> void:
	var shell := await _mount_shell()
	shell._store.serialize("pasted", AssetDocument.new())
	shell._land_svg_as_grid(_pasted_tree(), 16)
	assert_eq(shell._current_key, "pasted-2")
	assert_true(shell._store.has("pasted-2_svg"))
	assert_eq(shell._store.name_of("pasted-2_svg"), "pasted-2")


func test_paste_as_grid_never_grafts_into_an_open_svg_document() -> void:
	var shell := await _svg_shell()
	var open_key := shell._current_key
	var nodes_before := shell._doc.svg.size()
	shell._land_svg_as_grid(_pasted_tree(), 16)
	assert_ne(shell._current_key, open_key)
	assert_eq(shell._store.materialize(open_key).svg.size(), nodes_before)


func test_paste_as_grid_is_bound_to_its_shortcut() -> void:
	var shell := await _mount_shell()
	assert_true(shell._build_dispatch().has(ShortcutActions.SVG_PASTE_AS_GRID))


## --- "Move to Layer" (Layers panel shape rows + the canvas arrange menu) -----------------------

func test_shapes_move_to_layer_moves_every_shape_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var target := shell._doc.layers.add("Target")
	var f1 := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	var f2 := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, src, Color.BLUE)
	shell._history.clear()
	shell._on_shapes_move_to_layer_requested([f1, f2], target)
	assert_eq(shell._doc.faces.get_face(f1).layer, target)
	assert_eq(shell._doc.faces.get_face(f2).layer, target)
	# One entry for the whole batch, not one per shape -- a single Ctrl+Z puts both back.
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_eq(shell._doc.faces.get_face(f1).layer, src)
	assert_eq(shell._doc.faces.get_face(f2).layer, src)
	assert_false(shell._history.can_undo())


func test_shapes_move_to_layer_refuses_a_shape_instance() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var target := shell._doc.layers.add("Target")
	var master := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, src, Color.RED)
	ShapeComponentOps.set_shape_component_master(shell._doc, master, true)
	var inst := ShapeComponentOps.add_shape_instance(shell._doc, master)
	shell._history.clear()
	shell._on_shapes_move_to_layer_requested([inst], target)
	assert_eq(shell._doc.faces.get_face(inst).layer, src)  # still on its master's layer
	assert_false(shell._history.can_undo())                # and no dead undo step


func test_canvas_move_menu_moves_the_selection_and_is_undoable() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var target := shell._doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._history.clear()
	shell._on_canvas_move_menu_action(target)
	assert_eq(shell._doc.faces.get_face(fid).layer, target)
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).layer, src)


func test_canvas_move_menu_ignores_an_empty_selection() -> void:
	var shell := await _mount_shell()
	var target := shell._doc.layers.add("Target")
	shell._history.clear()
	shell._on_canvas_move_menu_action(target)
	assert_false(shell._history.can_undo())


func test_arrange_menu_action_ignores_the_move_to_layer_submenu_id() -> void:
	var shell := await _mount_shell()
	# The submenu's parent item id is deliberately outside _ARRANGE_MENU_ACTIONS' index range --
	# it must not index that array (the real pick arrives on _canvas_move_menu.id_pressed).
	shell._on_arrange_menu_action(EditorShell._ARRANGE_MOVE_TO_LAYER)
	assert_false(shell._history.can_undo())


## --- "Move to Layer > New Layer" (LayerMenu.NEW_LAYER, resolved by EditorShell._move_target) ----

## The layer is minted INSIDE the move's undo step: one Ctrl+Z puts the shapes back and removes it.
func test_shapes_move_to_new_layer_mints_it_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	var f2 := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, src, Color.BLUE)
	shell._history.clear()
	var layers_before: int = shell._doc.layers.count()
	shell._on_shapes_move_to_layer_requested([f1, f2], LayerMenu.NEW_LAYER)
	assert_eq(shell._doc.layers.count(), layers_before + 1)  # ONE layer for the whole batch
	var created: int = shell._doc.layers.order().back()
	assert_ne(created, src)
	assert_eq(shell._doc.faces.get_face(f1).layer, created)
	assert_eq(shell._doc.faces.get_face(f2).layer, created)
	assert_eq(shell._doc.layers.get_layer(created).name, "Layer %d" % (created + 1))  # the "+" button's default
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_false(shell._doc.layers.has(created))
	assert_eq(shell._doc.faces.get_face(f1).layer, src)
	assert_eq(shell._doc.faces.get_face(f2).layer, src)
	assert_false(shell._history.can_undo())


func test_shapes_move_to_new_layer_makes_it_the_active_layer() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	shell._set_active_layer(src)
	shell._on_shapes_move_to_layer_requested([fid], LayerMenu.NEW_LAYER)
	var created: int = shell._doc.layers.order().back()
	assert_eq(shell._active_layer, created)
	shell._undo()
	assert_eq(shell._active_layer, src)


## A batch with nothing movable refuses BEFORE a layer is minted -- no empty layer, no undo step.
func test_shapes_move_to_new_layer_refusal_leaves_no_layer_behind() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var master := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, src, Color.RED)
	ShapeComponentOps.set_shape_component_master(shell._doc, master, true)
	var inst := ShapeComponentOps.add_shape_instance(shell._doc, master)
	var layers_before: int = shell._doc.layers.count()
	shell._history.clear()
	shell._on_shapes_move_to_layer_requested([inst], LayerMenu.NEW_LAYER)
	assert_eq(shell._doc.layers.count(), layers_before)
	assert_false(shell._history.can_undo())


## A Shape Instance in a mixed batch stays put (and flashes); the rest still land on the new layer.
func test_shapes_move_to_new_layer_skips_a_shape_instance_but_moves_the_rest() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var master := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, src, Color.RED)
	ShapeComponentOps.set_shape_component_master(shell._doc, master, true)
	var inst := ShapeComponentOps.add_shape_instance(shell._doc, master)
	var plain := TopologyOps.add_default_shape(shell._doc, Vector2i(30, 30), 2, src, Color.BLUE)
	shell._on_shapes_move_to_layer_requested([inst, plain], LayerMenu.NEW_LAYER)
	var created: int = shell._doc.layers.order().back()
	assert_eq(shell._doc.faces.get_face(plain).layer, created)
	assert_eq(shell._doc.faces.get_face(inst).layer, src)


func test_canvas_move_menu_new_layer_moves_the_selection_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._history.clear()
	shell._on_canvas_move_menu_action(LayerMenu.NEW_LAYER)
	var created: int = shell._doc.layers.order().back()
	assert_ne(created, src)
	assert_eq(shell._doc.faces.get_face(fid).layer, created)
	assert_eq(shell._active_layer, created)
	shell._undo()
	assert_false(shell._doc.layers.has(created))
	assert_eq(shell._doc.faces.get_face(fid).layer, src)
	assert_false(shell._history.can_undo())


func test_canvas_move_menu_new_layer_ignores_an_empty_selection() -> void:
	var shell := await _mount_shell()
	var layers_before: int = shell._doc.layers.count()
	shell._history.clear()
	shell._on_canvas_move_menu_action(LayerMenu.NEW_LAYER)
	assert_eq(shell._doc.layers.count(), layers_before)  # no stray layer
	assert_false(shell._history.can_undo())


## --- Line row handlers (.claude/docs/LINES.md) -----------------------------------------------

func _shell_with_line(shell: EditorShell) -> Dictionary:
	var layer_id: int = shell._doc.layers.order()[0]
	var v1 := shell._doc.vertices.add(Vector2(0, 0))
	var v2 := shell._doc.vertices.add(Vector2(4, 0))
	shell._doc.edges.add(v1, v2, layer_id)
	var lid := shell._doc.lines.add(PackedInt32Array([v1, v2]), layer_id)
	shell._doc.lines.set_outline(lid, 1.0, Color.BLUE, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	return {"layer_id": layer_id, "line_id": lid, "v1": v1, "v2": v2}


func test_on_line_visibility_set_hides_and_pushes_one_undo_step() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var before := shell._history.can_undo()
	shell._on_line_visibility_set(lid, false)
	assert_true(shell._doc.lines.get_line(lid).hidden)
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_false(shell._doc.lines.get_line(lid).hidden)


func test_on_line_visibility_set_noop_when_already_matching() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var undo_before := shell._history.can_undo()
	shell._on_line_visibility_set(lid, true)  # already visible -- must not push an undo step
	assert_eq(shell._history.can_undo(), undo_before)


## The Layers panel's multi-select eye toggle (_on_line_eye_toggled) routes here when 2+ Lines are
## selected -- must land as ONE undo step for the whole batch, not one per Line.
func test_line_visibility_batch_set_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var layer_id: int = s["layer_id"]
	var lid1: int = s["line_id"]
	var v3 := shell._doc.vertices.add(Vector2(8, 0))
	var v4 := shell._doc.vertices.add(Vector2(12, 0))
	shell._doc.edges.add(v3, v4, layer_id)
	var lid2 := shell._doc.lines.add(PackedInt32Array([v3, v4]), layer_id)
	var v := shell._history.version()
	shell._on_line_visibility_batch_set([lid1, lid2], false)
	assert_true(shell._doc.lines.get_line(lid1).hidden)
	assert_true(shell._doc.lines.get_line(lid2).hidden)
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.lines.get_line(lid1).hidden)
	assert_false(shell._doc.lines.get_line(lid2).hidden)


func test_on_line_rename_requested_sets_name() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	shell._on_line_rename_requested(lid, "Fence")
	assert_eq(shell._doc.lines.get_line(lid).name, "Fence")


func test_on_line_delete_requested_removes_the_line_and_prunes_its_vertices() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var v1: int = s["v1"]
	shell._selection.add(SelectionModel.Kind.LINE, lid)
	shell._on_line_delete_requested(lid)
	assert_null(shell._doc.lines.get_line(lid))
	assert_false(shell._doc.vertices.has(v1))
	assert_false(shell._selection.has(SelectionModel.Kind.LINE, lid))


func test_on_line_move_to_layer_requested_moves_line_and_chain_edges() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var target := shell._doc.layers.add("Target")
	shell._on_line_move_to_layer_requested(lid, target)
	assert_eq(shell._doc.lines.get_line(lid).layer, target)
	for eid in TopologyOps.line_edge_ids(shell._doc, lid):
		assert_eq(shell._doc.edges.get_edge(eid).layer, target)


func test_on_line_move_to_new_layer_mints_it_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	shell._history.clear()
	shell._on_line_move_to_layer_requested(lid, LayerMenu.NEW_LAYER)
	var created: int = shell._doc.layers.order().back()
	assert_ne(created, s["layer_id"])
	assert_eq(shell._doc.lines.get_line(lid).layer, created)
	for eid in TopologyOps.line_edge_ids(shell._doc, lid):
		assert_eq(shell._doc.edges.get_edge(eid).layer, created)
	shell._undo()
	assert_false(shell._doc.layers.has(created))
	assert_eq(shell._doc.lines.get_line(lid).layer, s["layer_id"])
	assert_false(shell._history.can_undo())


## Several Lines picking "New Layer" share the ONE layer the batch mints.
func test_on_lines_move_to_new_layer_puts_every_line_on_one_new_layer() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var layer_id: int = s["layer_id"]
	var lid1: int = s["line_id"]
	var v3 := shell._doc.vertices.add(Vector2(8, 0))
	var v4 := shell._doc.vertices.add(Vector2(12, 0))
	shell._doc.edges.add(v3, v4, layer_id)
	var lid2 := shell._doc.lines.add(PackedInt32Array([v3, v4]), layer_id)
	var layers_before: int = shell._doc.layers.count()
	shell._history.clear()
	shell._on_lines_move_to_layer([lid1, lid2], LayerMenu.NEW_LAYER)
	assert_eq(shell._doc.layers.count(), layers_before + 1)
	var created: int = shell._doc.layers.order().back()
	assert_eq(shell._doc.lines.get_line(lid1).layer, created)
	assert_eq(shell._doc.lines.get_line(lid2).layer, created)
	shell._undo()
	assert_false(shell._doc.layers.has(created))
	assert_false(shell._history.can_undo())


## panel_selection_changed with a {"line_id"} entry mirrors into the real SelectionModel -- in Shape
## mode the whole Line -- and scopes the edit focus onto its chain (PanelSelection).
func test_panel_selection_changed_with_a_line_id_mirrors_into_selection_and_edit_focus() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var v1: int = s["v1"]
	shell._tools.set_edit_mode(EditTool.Mode.SHAPE)
	shell._on_panel_selection_changed([{"line_id": lid}])
	assert_true(shell._selection.has(SelectionModel.Kind.LINE, lid))
	assert_true(shell._selection.has(SelectionModel.Kind.VERTEX, v1))
	assert_true(shell._canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, v1))


## --- Outline panel: Line targets (.claude/docs/LINES.md) --------------------------------------

func _shell_line_selected(shell: EditorShell) -> Dictionary:
	var s := _shell_with_line(shell)
	shell._selection.add(SelectionModel.Kind.LINE, s["line_id"])
	return s


func test_outline_line_targets_returns_the_selected_line() -> void:
	var shell := await _mount_shell()
	var s := _shell_line_selected(shell)
	assert_eq(shell._outline_line_targets(), [s["line_id"]] as Array[int])


func test_on_outline_join_picked_applies_to_both_a_face_and_a_line_target() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var s := _shell_line_selected(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._on_outline_join_picked(FaceData.OutlineJoin.ROUND)
	assert_eq(shell._doc.faces.get_face(fid).outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(shell._doc.lines.get_line(s["line_id"]).outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(shell._ctx.line_default_join, FaceData.OutlineJoin.ROUND)


func test_on_outline_cap_picked_applies_only_to_line_targets() -> void:
	var shell := await _mount_shell()
	var s := _shell_line_selected(shell)
	shell._on_outline_cap_picked(LineData.LineCap.SQUARE)
	assert_eq(shell._doc.lines.get_line(s["line_id"]).outline_cap, LineData.LineCap.SQUARE)
	assert_eq(shell._ctx.line_default_cap, LineData.LineCap.SQUARE)


## Mixed face+line: both ALIGN and CAP disable, per ShapeOutlinePanel's own class doc.
func test_sync_outline_panel_disables_align_and_cap_for_a_mixed_selection() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var s := _shell_line_selected(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._outline_panel.visible = true
	shell._sync_outline_panel()
	assert_true(shell._outline_panel.align_button(FaceData.OutlineAlign.CENTER).disabled)
	assert_true(shell._outline_panel.cap_button(LineData.LineCap.BUTT).disabled)


## A pure line selection: ALIGN disables, CAP enables, Remove Outline stays disabled (an unoutlined
## Line is invisible everywhere -- see _on_outline_remove_requested's own doc comment).
func test_sync_outline_panel_for_a_pure_line_selection() -> void:
	var shell := await _mount_shell()
	_shell_line_selected(shell)
	shell._outline_panel.visible = true
	shell._sync_outline_panel()
	assert_true(shell._outline_panel.align_button(FaceData.OutlineAlign.CENTER).disabled)
	assert_false(shell._outline_panel.cap_button(LineData.LineCap.BUTT).disabled)
	assert_true(shell._outline_panel.remove_button().disabled)


## --- Outline alignment: a fresh outline grows OUTSIDE (.claude/docs/SHAPE_OUTLINES.md "Sticky defaults") ---

## Factory default wired end to end: the sticky default boots as OUTSIDE, the panel shows it for a
## shape with no outline yet, and the first width gives that shape a band growing that way.
func test_a_fresh_outline_grows_outside_by_default() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	assert_eq(shell._ctx.outline_default_align, FaceData.OutlineAlign.OUTSIDE)
	_enter_outline(shell)
	assert_eq(shell._outline_panel.align(), FaceData.OutlineAlign.OUTSIDE)
	shell._on_outline_width_previewed(1.0)
	shell._on_outline_width_committed(1.0)
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.OUTSIDE)


## An align pick with only outline-less shapes selected just moves the sticky default (no dead undo
## step); the next fresh outline starts there, and the panel keeps showing what it will be.
func test_picking_an_align_on_an_unoutlined_shape_only_moves_the_sticky_default() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	_enter_outline(shell)
	var undo_before: bool = shell._history.can_undo()
	shell._on_outline_align_picked(FaceData.OutlineAlign.INSIDE)
	assert_eq(shell._ctx.outline_default_align, FaceData.OutlineAlign.INSIDE)
	assert_eq(shell._history.can_undo(), undo_before)
	assert_eq(shell._outline_panel.align(), FaceData.OutlineAlign.INSIDE)
	shell._on_outline_width_previewed(2.0)
	shell._on_outline_width_committed(2.0)
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.INSIDE)


## A shape that already has an outline shows (and edits) its OWN alignment, never the default.
func test_picking_an_align_re_aligns_an_outlined_shape_in_one_undo_step() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	assert_eq(shell._outline_panel.align(), FaceData.OutlineAlign.CENTER)
	shell._on_outline_align_picked(FaceData.OutlineAlign.INSIDE)
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.INSIDE)
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.CENTER)


## --- Close Path / Open Path (.claude/docs/LINES.md) --------------------------------------------

func test_on_line_close_requested_creates_a_face_and_selects_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var v1 := shell._doc.vertices.add(Vector2(0, 0))
	var v2 := shell._doc.vertices.add(Vector2(4, 0))
	var v3 := shell._doc.vertices.add(Vector2(4, 4))
	shell._doc.edges.add(v1, v2, layer_id)
	shell._doc.edges.add(v2, v3, layer_id)
	var lid := shell._doc.lines.add(PackedInt32Array([v1, v2, v3]), layer_id)
	shell._doc.lines.set_outline(lid, 2.0, Color.RED, FaceData.OutlineJoin.MITER, LineData.LineCap.BUTT)
	shell._on_line_close_requested(lid)
	assert_null(shell._doc.lines.get_line(lid))
	assert_eq(shell._doc.faces.size(), 1)
	var fid := shell._doc.faces.ids()[0]
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_true(shell._history.can_undo())


func test_on_shape_open_path_requested_creates_a_line_and_selects_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var eid := TopologyOps.boundary_edge_ids(shell._doc, fid)[0]
	shell._on_shape_open_path_requested(fid, eid)
	assert_null(shell._doc.faces.get_face(fid))
	assert_eq(shell._doc.lines.count(), 1)
	var lid := shell._doc.lines.ids()[0]
	assert_true(shell._selection.has(SelectionModel.Kind.LINE, lid))
	assert_true(shell._history.can_undo())


func test_on_shape_open_path_requested_refuses_a_shared_edge() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var doc: AssetDocument = shell._doc
	var v: Array[int] = []
	for p: Vector2 in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4), Vector2(4, -4)]:
		v.append(doc.vertices.add(p))
	for pair: Array in [[0, 1], [1, 2], [2, 3], [3, 0], [0, 4], [4, 1]]:
		TopologyOps.connect_vertices(doc, v[pair[0]], v[pair[1]], layer_id)
	var quad := doc.faces.add(PackedInt32Array([v[0], v[1], v[2], v[3]]), layer_id, Color.RED)
	doc.faces.add(PackedInt32Array([v[0], v[4], v[1]]), layer_id, Color.BLUE)
	shell._on_shape_open_path_requested(quad, doc.edges.find_between(v[0], v[1]))
	assert_not_null(doc.faces.get_face(quad))  # refused -- the edge is shared with the triangle
	assert_eq(doc.lines.count(), 0)


# --- Shape Subtract --------------------------------------------------------------------------
## The front-most SELECTED shape's area is boolean-subtracted out of every other selected shape,
## previewed live before Apply, with each result region refit back to curves.
## See .claude/docs/SUBTRACT.md.

## One target with a cutter overlapping it, both selected. The cutter is minted LAST on the same
## layer, so it sits in front -- the picture a front-most cutter gave, though the cutter is now PICKED:
## `_open_plain_subtract` picks it once the panel is open.
func _two_subtract_doc(shell: EditorShell) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var target_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, -2), 1, layer, Color.RED)
	shell._selection.select_many(SelectionModel.Kind.FACE, [target_fid, cutter_fid])
	_cutter_to_pick = cutter_fid
	return {"layer": layer, "cutter_fid": cutter_fid, "target_fid": target_fid}


## Opens plain Subtract the way its toolbar button does, then picks the fixture's cutter the way the
## panel's Pick button plus a canvas click do (when `_two_subtract_doc` named one).
func _open_plain_subtract(shell: EditorShell) -> void:
	shell._open_subtract(false)
	if _cutter_to_pick != -1:
		shell._on_canvas_face_picked(_cutter_to_pick)


func test_subtract_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	var v := shell._history.version()
	var before := shell._doc.to_json()
	_open_plain_subtract(shell)
	shell._refresh_subtract_preview()
	assert_true(shell._subtract_plan["changed"])
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)
	assert_true(shell._canvas.has_shape_ghost())


func test_subtract_panel_names_the_resolved_pick() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._doc.faces.get_face(setup["cutter_fid"]).name = "Chisel"
	_open_plain_subtract(shell)
	shell._refresh_subtract_preview()
	assert_eq(shell._subtract_panel.cutter_label().text, "Chisel")
	assert_eq(shell._subtract_panel.targets_label().text, "1 shape(s)")


## The cutter is picked in the panel, so ONE selected shape (the one to cut) is enough to open it.
func test_subtract_button_needs_one_selected_shape_in_face_or_shape_mode() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._refresh_subtract_enabled()
	assert_false(shell._toolbar._subtract_btn.disabled)
	shell._selection.select_only(SelectionModel.Kind.FACE, setup["target_fid"])
	assert_false(shell._toolbar._subtract_btn.disabled, "one shape to cut is enough")
	shell._selection.clear()
	assert_true(shell._toolbar._subtract_btn.disabled, "nothing selected to cut")
	shell._selection.select_many(SelectionModel.Kind.FACE, [setup["target_fid"], setup["cutter_fid"]])
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	assert_true(shell._toolbar._subtract_btn.disabled)  # wrong mode


func test_subtract_apply_is_one_undo_step_and_ctrl_z_restores_the_originals() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	_open_plain_subtract(shell)
	var faces_before := shell._doc.faces.size()
	shell._on_subtract_apply_requested()
	assert_null(shell._doc.faces.get_face(setup["target_fid"]))  # replaced by a fresh face
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))       # the cutter is never touched
	assert_true(shell._history.can_undo())
	assert_false(shell._subtract_panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(setup["target_fid"]))
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))


func test_subtract_apply_with_nothing_to_subtract_pushes_no_undo_entry() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var far := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(shell._doc, Vector2i(30, 30), 1, layer, Color.RED)
	shell._selection.select_many(SelectionModel.Kind.FACE, [far, cutter])
	_open_plain_subtract(shell)
	var v := shell._history.version()
	var faces_before := shell._doc.faces.size()
	shell._on_subtract_apply_requested()
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.faces.size(), faces_before)


func test_subtract_cancel_disarms_without_mutating() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	var before := shell._doc.to_json()
	_open_plain_subtract(shell)
	shell._refresh_subtract_preview()
	shell._on_subtract_cancelled()
	assert_false(shell._subtract_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	assert_eq(shell._doc.to_json(), before)


func test_escape_cancels_an_open_subtract_panel() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._refresh_subtract_preview()
	shell._on_escape()
	assert_false(shell._subtract_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


func test_opening_subtract_closes_filter_and_the_outline() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._open_grid_filter()
	assert_true(shell._grid_filter_panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._grid_filter_panel.visible)
	assert_true(shell._subtract_panel.visible)
	_enter_outline(shell)
	assert_false(shell._subtract_panel.visible)
	assert_true(shell._outline_panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._outline_panel.visible)
	assert_false(shell._in_outline_mode())


func test_opening_filter_closes_an_open_subtract_panel_and_the_outline() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._open_grid_filter()
	assert_false(shell._subtract_panel.visible)
	_enter_outline(shell)
	assert_true(shell._outline_panel.visible)
	shell._open_grid_filter()
	assert_false(shell._outline_panel.visible)


## A live criteria tick (chip/slider) narrows _selection (and canvas draws from it directly) but
## deliberately does NOT rebuild the -- possibly large -- Layers panel on every one; only Open/
## Re-scope/Reset do, via _capture_grid_filter_scope's own explicit _refresh_layers() call.
## Bug: a Filter criteria tick narrowed _selection (canvas draws from it directly) but the Layers
## panel highlight only caught up once the mouse happened to come up elsewhere -- _selection.changed
## defers the Layers-panel rebuild behind a "mouse button still down" gate (_queue_layers_refresh)
## meant for a row's own press/drag gesture, which a filter chip/slider click can itself still be
## holding when criteria_changed fires. _apply_grid_filter_criteria now also calls
## LayersPanel.update_selection() directly -- cheap (frees no Controls), so no gate needed -- to sync
## the SAME tick, with no dependency on real mouse-button timing.
func test_grid_filter_criteria_tick_immediately_updates_layers_panel_highlight() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid_red := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 1, layer_id, Color.RED)
	var fid_blue := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 1, layer_id, Color.BLUE)
	shell._open_grid_filter()
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	shell._apply_grid_filter_criteria(c)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [fid_red])
	assert_eq(shell._layers._last_sel_faces, [fid_red])
	assert_false(shell._layers._last_sel_faces.has(fid_blue))
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_red]))
	assert_false(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_blue]))


## The corollary bug: since the Layers panel's own `_selected_shape_keys` never reflected a
## Filter-driven (or any canvas-only) selection, right-clicking a filtered row saw an "unselected"
## row, collapsed the whole match down to that ONE row, and every batch action (Group, Move to
## Layer, Duplicate, Delete...) silently acted on a single shape instead of the filtered set.
func test_grid_filter_match_right_click_offers_the_multi_row_menu() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 1, layer_id, Color.RED)
	var fid_b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 1, layer_id, Color.RED)
	TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 1, layer_id, Color.BLUE)
	shell._open_grid_filter()
	var c := GridFilter.Criteria.new()
	c.fills = [Color.RED]
	shell._apply_grid_filter_criteria(c)
	shell._layers._on_shape_context(layer_id, fid_a, Vector2(10, 10))
	assert_eq(shell._layers._shape_popup_mode, LayersPanel._ShapePopupMode.MULTI)
	assert_eq(shell._layers._selected_shape_keys.size(), 2)
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_a]))
	assert_true(shell._layers._selected_shape_keys.has("%d:%d" % [layer_id, fid_b]))


func test_document_kind_switch_closes_subtract() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	assert_true(shell._subtract_panel.visible)
	shell._apply_document_kind()
	assert_false(shell._subtract_panel.visible)


## _cancel_live_sessions runs BEFORE undo/redo replaces the document -- every fid in a pending plan
## is about to go stale, so the canvas preview must be cleared right there (the panel itself stays
## open; _after_model_change's own re-plan hook is what rebuilds a fresh ghost against whatever
## document ends up restored -- covered by test_subtract_apply_is_one_undo_step... already
## exercising a real undo end to end).
func test_cancel_live_sessions_clears_the_subtract_preview() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._refresh_subtract_preview()
	assert_true(shell._canvas.has_shape_ghost())
	shell._cancel_live_sessions()
	assert_false(shell._canvas.has_shape_ghost())


func test_apply_selects_the_resulting_shapes() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._on_subtract_apply_requested()
	var faces_after: Array[int] = shell._doc.faces.ids()
	var any_selected := false
	for fid in faces_after:
		if shell._selection.has(SelectionModel.Kind.FACE, fid):
			any_selected = true
	assert_true(any_selected)


# --- Subtract's cutter is picked (TARGET_PICK.md) ---------------------------------------------------

func test_subtract_opens_with_no_cutter_and_apply_off() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._open_subtract(false)  # no pick yet
	assert_eq(shell._target_pick.target(), -1, "the cutter starts empty on every open")
	assert_true(shell._subtract_panel.apply_button().disabled)
	assert_eq(shell._subtract_panel.cutter_label().text, "--")
	assert_eq(shell._subtract_panel.report_text().strip_edges(), ShapeSubtract.GUIDE_PICK)
	assert_false(shell._canvas.has_shape_ghost(), "nothing to preview until a cutter is picked")
	assert_eq(shell._subtract_panel.cutter_row().caption_label().text, "Cutter")


## The PICKED shape cuts, whatever the paint order: here the BACK shape is picked, so the front one is
## what gets trimmed -- the old front-most rule would have done it the other way round.
func test_the_picked_cutter_decides_not_the_paint_order() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	_cutter_to_pick = setup["target_fid"]  # the BACK, big shape
	_open_plain_subtract(shell)
	assert_eq(int(shell._subtract_plan["cutter"]), setup["target_fid"])
	shell._on_subtract_apply_requested()
	assert_true(shell._doc.faces.has(setup["target_fid"]), "the picked cutter is left untouched")
	assert_null(shell._doc.faces.get_face(setup["cutter_fid"]), "the front shape was trimmed instead")


## Picking through the canvas itself: arm the cutter row, click the shape. The cutter need not be selected.
func test_picking_the_cutter_on_the_canvas_sets_it_and_highlights_it() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(shell._doc, Vector2i(0, -2), 1, layer, Color.RED)
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, target)
	shell._open_subtract(false)
	shell._subtract_panel.cutter_row().pick_button().button_pressed = true
	assert_true(shell._target_pick.is_picking())
	assert_true(shell._canvas.is_face_pick_mode())
	_canvas_click(shell, Vector2i(0, -2))  # inside the cutter, which overlaps the target's top edge and sits in front of it
	assert_eq(shell._target_pick.target(), cutter)
	assert_false(shell._target_pick.is_picking())
	assert_eq(shell._subtract_panel.cutter_label().text, "Shape %d" % cutter)
	assert_eq(shell._canvas.target_faces(), [cutter] as Array[int])
	assert_true(shell._subtract_plan["changed"])
	assert_false(shell._subtract_panel.apply_button().disabled)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [target] as Array[int], "the selection was not touched")


## The cutter is a SHAPE: the green highlight covers every outline of a compound, selected or not.
func test_the_cutter_highlight_covers_the_whole_compound() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var primary := TopologyOps.add_default_shape(shell._doc, Vector2i(-2, 0), 1, layer, Color.RED)
	var part := TopologyOps.add_default_shape(shell._doc, Vector2i(2, 0), 1, layer, Color.RED)
	shell._doc.faces.get_face(part).part_of = primary
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, target)
	shell._open_subtract(false)
	shell._on_canvas_face_picked(part)
	var shown: Array[int] = shell._canvas.target_faces()
	shown.sort()
	assert_eq(shown, [primary, part] as Array[int])
	assert_eq(shell._subtract_panel.targets_label().text, "1 shape(s)", "the cutter's own outlines are not targets")


func test_subtract_z_never_arms_a_pick_and_a_mode_switch_clears_the_cutter() -> void:
	var shell := await _mount_shell()
	shell._on_toolbar(ToolBar.Btn.FACE)
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	assert_ne(shell._target_pick.target(), -1)
	shell._open_subtract(true)
	assert_eq(shell._target_pick.target(), -1, "a mode switch re-opens with an empty cutter")
	assert_empty(shell._canvas.target_faces())
	shell._on_subtract_pick_toggled(true)
	assert_false(shell._target_pick.is_picking(), "Subtract Z has no single cutter")
	assert_false(shell._canvas.is_face_pick_mode())


func test_closing_subtract_clears_the_cutter_and_its_highlight() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	assert_false(shell._canvas.target_faces().is_empty())
	shell._target_pick.set_picking(true)
	shell._on_subtract_cancelled()
	assert_eq(shell._target_pick.target(), -1)
	assert_false(shell._target_pick.is_picking())
	assert_empty(shell._canvas.target_faces())
	assert_false(shell._canvas.is_face_pick_mode())


## Esc backs out of an armed pick first, and only the next Esc closes the Subtract panel.
func test_escape_disarms_a_subtract_pick_before_closing_the_panel() -> void:
	var shell := await _mount_shell()
	shell._on_toolbar(ToolBar.Btn.FACE)
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._on_subtract_pick_toggled(true)
	assert_true(shell._target_pick.is_picking())
	shell._on_escape()
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._subtract_panel.visible)
	shell._on_escape()
	assert_false(shell._subtract_panel.visible)


func test_a_cutter_deleted_from_under_the_panel_is_dropped() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._ctx.begin_change()
	TopologyOps.delete_parts(shell._doc, [setup["cutter_fid"]] as Array[int])
	shell._ctx.end_change()
	assert_eq(shell._target_pick.target(), -1)
	assert_true(shell._subtract_panel.visible)
	assert_eq(shell._subtract_panel.report_text().strip_edges(), ShapeSubtract.GUIDE_PICK)


func test_subtract_logs_the_picked_cutter() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	LogCapture.start()
	shell._open_subtract(false)
	shell._on_canvas_face_picked(setup["cutter_fid"])
	var lines := LogCapture.lines("[subtract]")
	assert_eq(lines.size(), 2)
	assert_true(lines[0].begins_with("[subtract] open scope=selection faces=2 "), lines[0])
	assert_eq(lines[1], "[subtract] target f%d" % setup["cutter_fid"])


## The panel stays dim for a missing step: no cutter yet is guidance, not an error.
func test_subtract_guidance_is_dim_and_a_real_refusal_is_red() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var locked_layer := shell._doc.layers.add("Locked")
	var locked := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, locked_layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(shell._doc, Vector2i(0, -2), 1, layer, Color.RED)
	shell._doc.layers.set_locked(locked_layer, true)
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, locked)
	shell._open_subtract(false)
	var label: Label = shell._subtract_panel._refusal_label
	assert_eq(label.get_theme_color(&"font_color"), ThemeProvider.COLOR_TEXT, "no cutter yet: dim")
	shell._on_canvas_face_picked(cutter)
	assert_contains(label.text, "Nothing left to cut")
	assert_eq(label.get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING, "a real reason: red")

# --- Layer Outline (.claude/docs/LAYER_OUTLINES.md) ------------------------------------

func _two_pieces_in(shell: EditorShell) -> int:
	var layer_id: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	TopologyOps.add_default_shape(shell._doc, Vector2i(14, 4), 2, layer_id, Color.RED)
	return layer_id


func test_add_layer_outline_is_one_undo_step_and_selects_the_whole_shape() -> void:
	var shell := await _mount_shell()
	var layer_id := _two_pieces_in(shell)
	var v := shell._history.version()
	shell._rebuild_layer_outline(layer_id, null)
	var members := LayerOutline.outline_faces(shell._doc, layer_id)
	assert_eq(members.size(), 2)
	assert_eq(shell._history.version(), v + 1)
	for fid in members:
		assert_true(shell._selection.of_kind(SelectionModel.Kind.FACE).has(fid))
	shell._undo()
	assert_eq(LayerOutline.primary_of(shell._doc, layer_id), -1)


func test_add_layer_outline_on_an_empty_layer_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var v := shell._history.version()
	shell._rebuild_layer_outline(layer_id, null)
	assert_eq(shell._history.version(), v)
	assert_eq(LayerOutline.primary_of(shell._doc, layer_id), -1)


func test_update_layer_outline_discards_a_hand_edit_in_one_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._rebuild_layer_outline(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var vid := int(shell._doc.faces.get_face(primary).loop[0])
	shell._ctx.begin_change()
	shell._doc.vertices.set_pos(vid, Vector2(-20, -20))
	shell._ctx.end_change()
	var v := shell._history.version()
	shell._rebuild_layer_outline(layer_id, null)  # "Update Outline": regenerate from the recipe
	assert_eq(shell._history.version(), v + 1)
	var fresh := LayerOutline.primary_of(shell._doc, layer_id)
	for p in FaceBoundarySampler.face_polygon(shell._doc, shell._doc.faces.get_face(fresh)):
		assert_gt(p.x, 0.0)  # the dragged-away corner is gone


# --- the Layer Outline settings panel (.claude/docs/LAYER_OUTLINES.md "The settings panel") ---------

func _open_outline_panel(shell: EditorShell, layer_id: int) -> LayerOutlinePanel:
	shell._open_layer_outline_panel(layer_id)
	return shell._lo_panel


func test_opening_the_panel_seeds_the_recipe_and_previews_without_touching_the_document() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var before := shell._doc.to_json()
	var v := shell._history.version()
	var panel := _open_outline_panel(shell, layer_id)
	assert_true(panel.visible)
	assert_true(panel.recipe().equals(shell._doc.layers.get_layer(layer_id).outline))
	assert_true(shell._canvas.has_shape_ghost())  # a small layer previews at once
	assert_eq(shell._doc.to_json(), before)
	assert_eq(shell._history.version(), v)
	shell._on_lo_cancel()
	assert_false(panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


func test_apply_on_a_layer_without_an_outline_adds_it_with_the_drafts_settings_in_one_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.apply_button().text, "Add Outline")
	panel.join_button(FaceData.OutlineJoin.MITER).pressed.emit()
	panel.ring_spin(0).value = 3.0
	panel.add_ring_button().pressed.emit()
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_eq(shell._history.version(), v + 1)
	assert_false(panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	var recipe := shell._doc.layers.get_layer(layer_id).outline
	assert_eq(recipe.join, FaceData.OutlineJoin.MITER)
	assert_eq(recipe.rings.size(), 2)
	assert_eq(recipe.rings[0].width_px, 3.0)
	assert_gt(LayerOutline.primaries_of(shell._doc, layer_id, 0).size(), 0)
	assert_gt(LayerOutline.primaries_of(shell._doc, layer_id, 1).size(), 0)
	shell._undo()
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_true(shell._doc.layers.get_layer(layer_id).outline.equals(OutlineRecipe.new()))


func test_apply_of_a_colour_only_change_recolours_and_keeps_a_hand_edit() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._rebuild_layer_outline(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var vid := int(shell._doc.faces.get_face(primary).loop[0])
	shell._ctx.begin_change()
	shell._doc.vertices.set_pos(vid, Vector2(-20, -20))  # a hand edit an Update would throw away
	shell._ctx.end_change()
	var panel := _open_outline_panel(shell, layer_id)
	panel.set_ring_color(0, Color.GREEN)
	shell._on_lo_panel_changed()
	assert_eq(panel.apply_button().text, "Recolor")
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_eq(shell._history.version(), v + 1)
	assert_eq(shell._doc.vertices.get_pos(vid), Vector2(-20, -20))
	for fid in LayerOutline.outline_faces(shell._doc, layer_id):
		assert_eq(shell._doc.faces.get_face(fid).fill, Color.GREEN)
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings[0].color, Color.GREEN)


## An outlined layer's untouched draft is "Update Outline": the outline is generated, so it goes stale as the art
## changes, and the panel is where it is regenerated -- one undo step, hand edits dropped.
func test_apply_with_an_unchanged_draft_updates_the_outline_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._rebuild_layer_outline(layer_id, null)
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.apply_button().text, "Update Outline")
	assert_false(panel.apply_button().disabled)
	var old_faces := LayerOutline.outline_faces(shell._doc, layer_id)
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_eq(shell._history.version(), v + 1)
	assert_false(panel.visible)
	assert_true(LayerOutline.has_outline(shell._doc, layer_id))
	assert_ne(LayerOutline.outline_faces(shell._doc, layer_id), old_faces)  # minted afresh, not left alone


func test_cancel_and_escape_leave_the_document_and_the_recipe_alone() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var panel := _open_outline_panel(shell, layer_id)
	panel.ring_spin(0).value = 9.0
	var v := shell._history.version()
	shell._on_escape()
	assert_false(panel.visible)
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)
	assert_false(shell._lo_session.is_open())


func test_the_panel_is_one_of_the_mutually_exclusive_top_left_overlays() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._open_grid_filter()
	assert_true(shell._grid_filter_panel.visible)
	var panel := _open_outline_panel(shell, layer_id)
	assert_true(panel.visible)
	assert_false(shell._grid_filter_panel.visible)
	shell._open_grid_filter()  # opening a sibling closes the settings (and its ghost)
	assert_false(panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	shell._close_op_pages()


func test_undo_closes_the_panel() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._rebuild_layer_outline(layer_id, null)
	var panel := _open_outline_panel(shell, layer_id)
	shell._undo()
	assert_false(panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


func test_a_big_layer_waits_for_the_preview_button() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	for i in OutlineSession.AUTO_PREVIEW_REGIONS + 1:
		TopologyOps.add_default_shape(shell._doc, Vector2i(i * 4, 4), 2, layer_id, Color.RED)
	var panel := _open_outline_panel(shell, layer_id)
	assert_false(shell._canvas.has_shape_ghost())  # not planned unasked
	assert_true(panel.preview_button().visible)
	shell._on_lo_preview_requested()
	assert_true(shell._canvas.has_shape_ghost())
	shell._on_lo_cancel()


func test_the_ring_colour_popup_edits_the_draft_and_a_cancel_puts_it_back() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var panel := _open_outline_panel(shell, layer_id)
	shell._on_lo_ring_color_pressed(0, Vector2(10, 10))
	shell._on_lo_ring_color_previewed(Color.GREEN)
	assert_eq(panel.recipe().rings[0].color, Color.GREEN)
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings[0].color, OutlineRecipe.DEFAULT_COLOR)  # the draft only
	shell._on_lo_ring_color_cancelled()
	assert_eq(panel.recipe().rings[0].color, OutlineRecipe.DEFAULT_COLOR)
	shell._on_lo_cancel()


func test_a_refused_apply_keeps_the_panel_open_and_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]  # nothing to outline
	var panel := _open_outline_panel(shell, layer_id)
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_true(panel.visible)
	assert_eq(shell._history.version(), v)
	assert_false(panel.report_text().is_empty())
	shell._on_lo_cancel()


func test_the_layers_remove_item_is_one_undo_step_and_keeps_the_recipe() -> void:
	var shell := await _mount_shell()
	var layer_id := _two_pieces_in(shell)
	var draft := shell._doc.layers.get_layer(layer_id).outline.duplicate()
	draft.rings.append(OutlineRecipe.Ring.new(2.0, Color.BLUE))
	shell._rebuild_layer_outline(layer_id, draft)
	assert_true(LayerOutline.has_outline(shell._doc, layer_id))
	var v := shell._history.version()
	shell._on_layer_outline_remove_requested(layer_id)
	assert_eq(shell._history.version(), v + 1)
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings.size(), 2)  # the recipe stays
	shell._on_layer_outline_remove_requested(layer_id)  # nothing left: no dead undo step
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_gt(LayerOutline.primaries_of(shell._doc, layer_id, 1).size(), 0)


func test_copy_and_paste_outline_style_applies_the_recipe_to_another_layer_in_one_step() -> void:
	var shell := await _mount_shell()
	var a := _two_pieces_in(shell)
	var b := shell._doc.layers.add("B")
	TopologyOps.add_default_shape(shell._doc, Vector2i(30, 30), 2, b, Color.RED)
	var draft := shell._doc.layers.get_layer(a).outline.duplicate()
	draft.join = FaceData.OutlineJoin.BEVEL
	draft.rings[0].color = Color.YELLOW
	shell._rebuild_layer_outline(a, draft)
	shell._on_layers_outline_paste_requested([b] as Array[int])  # nothing copied yet: nothing happens
	assert_false(LayerOutline.has_outline(shell._doc, b))
	_open_outline_panel(shell, a)
	shell._on_lo_copy_style()  # the panel's Copy style copies what its controls show
	shell._on_lo_cancel()
	assert_true(shell._layers.has_outline_style_clipboard)
	var v := shell._history.version()
	shell._on_layers_outline_paste_requested([b] as Array[int])
	assert_eq(shell._history.version(), v + 1)
	assert_true(LayerOutline.has_outline(shell._doc, b))
	assert_true(shell._doc.layers.get_layer(b).outline.equals(draft))
	for fid in LayerOutline.outline_faces(shell._doc, b):
		assert_eq(shell._doc.faces.get_face(fid).fill, Color.YELLOW)


func test_exclude_and_include_are_one_undo_step_each_and_the_next_apply_honours_them() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var kept := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var skipped := TopologyOps.add_default_shape(shell._doc, Vector2i(14, 4), 2, layer_id, Color.RED)
	var v := shell._history.version()
	shell._on_shape_layer_outline_excluded_requested(skipped, true)
	assert_eq(shell._history.version(), v + 1)
	assert_true(shell._doc.faces.get_face(skipped).layer_outline_excluded)
	shell._on_shape_layer_outline_excluded_requested(skipped, true)  # already excluded: no dead step
	assert_eq(shell._history.version(), v + 1)
	shell._rebuild_layer_outline(layer_id, null)
	assert_eq(LayerOutline.primaries_of(shell._doc, layer_id).size(), 1)  # only `kept` is wrapped
	shell._on_shapes_layer_outline_excluded([skipped], false)
	assert_false(shell._doc.faces.get_face(skipped).layer_outline_excluded)
	assert_false(shell._doc.faces.get_face(kept).layer_outline_excluded)
	shell._rebuild_layer_outline(layer_id, null)
	assert_eq(LayerOutline.primaries_of(shell._doc, layer_id).size(), 2)


func test_include_all_in_the_panel_clears_every_exclusion_in_one_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(14, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(24, 4), 2, layer_id, Color.RED)
	shell._on_shapes_layer_outline_excluded([a, b], true)
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.excluded_text(), "2 shapes excluded")
	var v := shell._history.version()
	shell._on_lo_clear_exclusions()
	assert_eq(shell._history.version(), v + 1)
	assert_false(shell._doc.faces.get_face(a).layer_outline_excluded)
	assert_false(shell._doc.faces.get_face(b).layer_outline_excluded)
	shell._on_lo_cancel()


## Separate pieces of art get one outline shape each: deleting one of them removes that shape only.
func test_deleting_one_outline_shape_removes_that_shape_only() -> void:
	var shell := await _mount_shell()
	var layer_id := _two_pieces_in(shell)
	shell._rebuild_layer_outline(layer_id, null)
	var primaries := LayerOutline.primaries_of(shell._doc, layer_id)
	assert_eq(primaries.size(), 2)
	shell._on_layer_shape_delete(primaries[0])
	assert_null(shell._doc.faces.get_face(primaries[0]))
	assert_eq(LayerOutline.primaries_of(shell._doc, layer_id), [primaries[1]] as Array[int])


## A hollow frame of art: its outline is ONE shape split around the enclosed gap into touching parts.
func _frame_in(shell: EditorShell) -> int:
	var layer_id: int = shell._doc.layers.order()[0]
	for r: Rect2 in [Rect2(0, 0, 12, 2), Rect2(0, 10, 12, 2), Rect2(0, 2, 2, 8), Rect2(10, 2, 2, 8)]:
		var loop := PackedInt32Array()
		for p: Vector2 in [r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)]:
			loop.append(shell._doc.vertices.add(p))
		for i in 4:
			shell._doc.edges.add(loop[i], loop[(i + 1) % 4], layer_id)
		shell._doc.faces.add(loop, layer_id, Color.RED)
	return layer_id


func test_duplicating_a_compound_row_copies_every_outline_as_one_shape() -> void:
	var shell := await _mount_shell()
	var layer_id := _frame_in(shell)
	shell._rebuild_layer_outline(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var members := TopologyOps.compound_faces(shell._doc, primary).size()
	assert_gt(members, 1)
	var faces_before := shell._doc.faces.ids().size()
	shell._on_layer_shape_duplicate(primary)
	assert_eq(shell._doc.faces.ids().size(), faces_before + members)
	assert_eq(TopologyOps.parts_by_primary(shell._doc).size(), 2)  # the original compound + its copy


# --- Subtract Z: the same panel, the trim-by-paint-order planner --------------------
# See .claude/docs/SUBTRACT.md "Subtract Z".

func test_opening_subtract_z_puts_the_panel_in_z_mode_and_presses_only_that_button() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._open_subtract(true)
	assert_true(shell._subtract_panel.visible)
	assert_true(shell._subtract_panel.is_z_mode())
	assert_true(shell._toolbar._subtract_z_btn.button_pressed)
	assert_false(shell._toolbar._subtract_btn.button_pressed)
	# ...and switching back is a MODE SWITCH, not a close.
	_open_plain_subtract(shell)
	assert_true(shell._subtract_panel.visible)
	assert_false(shell._subtract_panel.is_z_mode())
	assert_true(shell._toolbar._subtract_btn.button_pressed)
	assert_false(shell._toolbar._subtract_z_btn.button_pressed)


## In Z mode the FRONT shape survives (nothing is in front of it to cut it) and the back one is
## replaced -- the mirror image of plain Subtract, where the front shape is the untouched cutter.
func test_subtract_z_apply_trims_the_back_shape_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._open_subtract(true)
	var faces_before := shell._doc.faces.size()
	shell._on_subtract_apply_requested()
	assert_null(shell._doc.faces.get_face(setup["target_fid"]))  # trimmed -> replaced
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))       # front-most: untouched
	assert_true(shell._history.can_undo())
	assert_false(shell._subtract_panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(setup["target_fid"]))


## The untouched front picks stay selected alongside the new regions -- they are as much part of
## the trimmed result as the shapes that were replaced.
func test_subtract_z_keeps_the_untouched_front_shape_selected() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._open_subtract(true)
	shell._on_subtract_apply_requested()
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, setup["cutter_fid"]))


func test_subtract_z_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	var before := shell._doc.to_json()
	var v := shell._history.version()
	shell._open_subtract(true)
	shell._refresh_subtract_preview()
	assert_true(shell._canvas.has_shape_ghost())
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)


## Z promises the art renders identically, so its preview is the result itself: each trimmed shape
## drawn opaque at its own paint slot (the in-place ghost), not plain Subtract's translucent overlay
## drawn above everything.
func test_subtract_z_preview_draws_in_place_and_plain_subtract_does_not() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._open_subtract(true)
	assert_true(shell._canvas._ghost_in_place)
	assert_true(shell._canvas._ghost_by_fid.has(int(setup["target_fid"])))
	_open_plain_subtract(shell)
	assert_true(shell._canvas.has_shape_ghost())
	assert_false(shell._canvas._ghost_in_place)


## The Z preview outlines only the edges the trim creates, as OPEN polylines -- the plan's
## `cut_runs`, not every trimmed piece's whole ring (maga56_grid read its hole-split seams and a
## barely-nicked shape's whole outline as bugs, 2026-09-27).
func test_subtract_z_preview_outlines_only_the_cut_edges() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._open_subtract(true)
	assert_true(shell._canvas._ghost_outlines_open)
	var runs: Array[PackedVector2Array] = []
	for entry in (shell._subtract_plan["faces"] as Array):
		runs.append_array(entry["cut_runs"] as Array[PackedVector2Array])
	assert_not_empty(runs)
	assert_eq(shell._canvas._ghost_outlines, runs)
	_open_plain_subtract(shell)
	assert_false(shell._canvas._ghost_outlines_open)


## Nothing selected = the whole asset for Z; plain Subtract needs a front-most pick, so it stays grey.
func test_subtract_z_stays_enabled_with_nothing_selected_and_plain_subtract_does_not() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._selection.clear()
	assert_false(shell._toolbar._subtract_z_btn.disabled)
	assert_true(shell._toolbar._subtract_btn.disabled)
	var scope := shell._subtract_scope(true)
	assert_true(scope.has(int(setup["target_fid"])))
	assert_true(scope.has(int(setup["cutter_fid"])))
	assert_true(shell._subtract_scope(false).is_empty())


func test_subtract_z_with_nothing_selected_trims_the_whole_asset_and_leaves_the_selection_empty() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._selection.clear()
	shell._open_subtract(true)
	shell._refresh_subtract_preview()
	assert_eq(shell._subtract_panel.targets_label().text, "2 shape(s), whole asset")  # candidates_z counts the front one too
	assert_true(shell._canvas.has_shape_ghost())
	var v := shell._history.version()
	shell._on_subtract_apply_requested()
	assert_eq(shell._history.version(), v + 1)  # one undo step for the whole asset
	assert_null(shell._doc.faces.get_face(setup["target_fid"]))  # trimmed -> replaced
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))       # front-most: untouched
	assert_true(shell._selection.is_empty())  # a re-run covers the whole asset again


func test_subtract_z_with_nothing_selected_is_enabled_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._selection.clear()
	shell._refresh_subtract_enabled()
	assert_false(shell._toolbar._subtract_z_btn.disabled)
	assert_true(shell._toolbar._subtract_btn.disabled)


## Anything selected means the user is focused on something: a lone vertex never widens Z.
func test_a_vertex_selection_does_not_widen_subtract_z_to_the_whole_asset() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	var f := shell._doc.faces.get_face(int(setup["target_fid"]))
	shell._selection.select_only(SelectionModel.Kind.VERTEX, f.loop[0])
	shell._refresh_subtract_enabled()
	assert_true(shell._toolbar._subtract_z_btn.disabled)
	assert_true(shell._subtract_scope(true).is_empty())


# --- Shape Simplify --------------------------------------------------------------------------
## Every selected shape loses the vertices a curved edge can carry instead, previewed live before
## Apply, and rewritten IN PLACE so the shape keeps its id/name/tags/paint.
## See .claude/docs/SIMPLIFY.md.

## One over-anchored round shape, selected. Minted straight, which is what every grid shape is.
func _simplify_doc(shell: EditorShell, n: int = 48) -> Dictionary:
	var layer: int = shell._doc.layers.order()[0]
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(shell._doc.vertices.add(Vector2(cos(a), sin(a)) * 10.0))
	for i in n:
		shell._doc.edges.add(ids[i], ids[(i + 1) % n], layer)
	var fid := shell._doc.faces.add(ids, layer, Color.BLUE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	return {"layer": layer, "fid": fid}


## `count` separate faces of `n` anchors each, all selected at once -- big enough to cross
## ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET when `count * n` is over it, for the live-preview
## budget-guard tests (a real 298-face converted-SVG asset hit this and froze the editor while
## dragging the slider, 2026-09-22).
func _big_simplify_selection(shell: EditorShell, count: int, n: int = 48) -> Array[int]:
	var layer: int = shell._doc.layers.order()[0]
	var fids: Array[int] = []
	for c in count:
		var center := Vector2(float(c) * 30.0, 0.0)
		var ids := PackedInt32Array()
		for i in n:
			var a := TAU * float(i) / float(n)
			ids.append(shell._doc.vertices.add(center + Vector2(cos(a), sin(a)) * 10.0))
		for i in n:
			shell._doc.edges.add(ids[i], ids[(i + 1) % n], layer)
		fids.append(shell._doc.faces.add(ids, layer, Color.BLUE))
	shell._selection.select_only(SelectionModel.Kind.FACE, fids[0])
	for i in range(1, fids.size()):
		shell._selection.add(SelectionModel.Kind.FACE, fids[i])
	return fids


func test_simplify_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	var v := shell._history.version()
	var before := shell._doc.to_json()
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_true(shell._simplify_plan["changed"])
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)
	assert_true(shell._canvas.has_shape_ghost())


func test_simplify_panel_names_the_shape_count() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_eq(shell._simplify_panel.shapes_label().text, "1 shape(s)")


func test_simplify_button_enables_on_a_selected_shape_in_face_mode() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._refresh_simplify_enabled()
	assert_false(shell._toolbar._simplify_btn.disabled)


## Nothing selected = the whole asset: the button stays live without a pick, and the scope is every
## face of the document.
func test_simplify_button_stays_enabled_with_nothing_selected() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._selection.clear()
	assert_false(shell._toolbar._simplify_btn.disabled)
	assert_eq(shell._simplify_scope(), [int(setup["fid"])] as Array[int])


func test_simplify_with_nothing_selected_covers_every_layer_and_leaves_the_selection_empty() -> void:
	var shell := await _mount_shell()
	var fids := _big_simplify_selection(shell, 2)
	var other := shell._doc.layers.add("other")
	var n := 48
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(shell._doc.vertices.add(Vector2(0.0, 40.0) + Vector2(cos(a), sin(a)) * 10.0))
	for i in n:
		shell._doc.edges.add(ids[i], ids[(i + 1) % n], other)
	fids.append(shell._doc.faces.add(ids, other, Color.RED))
	shell._selection.clear()
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_eq(shell._simplify_panel.shapes_label().text, "3 shape(s), whole asset")
	assert_true(shell._canvas.has_shape_ghost())
	var before: Dictionary[int, int] = {}
	for fid in fids:
		before[fid] = shell._doc.faces.get_face(fid).loop.size()
	var v := shell._history.version()
	shell._on_simplify_apply_requested()
	assert_eq(shell._history.version(), v + 1)  # one undo step for the whole asset
	for fid in fids:
		assert_lt(shell._doc.faces.get_face(fid).loop.size(), before[fid])
	assert_true(shell._selection.is_empty())  # a re-run covers the whole asset again


func test_simplify_with_nothing_selected_is_enabled_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._selection.clear()
	shell._refresh_simplify_enabled()
	assert_false(shell._toolbar._simplify_btn.disabled)


## Anything selected means the user is focused on something: a lone vertex never widens to the asset.
func test_a_vertex_selection_does_not_widen_simplify_to_the_whole_asset() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	var f := shell._doc.faces.get_face(int(setup["fid"]))
	shell._selection.select_only(SelectionModel.Kind.VERTEX, f.loop[0])
	shell._refresh_simplify_enabled()
	assert_true(shell._toolbar._simplify_btn.disabled)
	assert_true(shell._simplify_scope().is_empty())


## A picked but EMPTY layer row in Layer mode stays an empty scope -- it never falls back to the
## whole asset.
func test_an_empty_layer_row_pick_does_not_widen_simplify_to_the_whole_asset() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	var empty := shell._doc.layers.add("empty")
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(empty)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	shell._refresh_simplify_enabled()
	assert_true(shell._toolbar._simplify_btn.disabled)


func test_simplify_button_is_disabled_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._refresh_simplify_enabled()
	assert_true(shell._toolbar._simplify_btn.disabled)


## A Layer-mode layer row click selects the layer's faces (PanelSelection), which Simplify scopes to.
func test_simplify_button_enables_on_a_layer_row_pick() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(int(setup["layer"]))
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, int(setup["fid"])))
	shell._refresh_simplify_enabled()
	assert_false(shell._toolbar._simplify_btn.disabled)


## A layer pick whose selection was cleared since still scopes Layer-mode Simplify to the panel's
## picked layers -- never the whole asset.
func test_simplify_scopes_to_a_layer_row_pick_after_its_selection_is_cleared() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	var other := shell._doc.layers.add("other")
	var other_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(30, 0), 4, other, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(int(setup["layer"]))
	shell._selection.clear()
	var scope := shell._simplify_scope()
	assert_true(scope.has(int(setup["fid"])))
	assert_false(scope.has(other_fid))


## A canvas Layer-mode pick / "Select All" puts the layer's faces in the real selection -- Layer mode
## must be let through the gate for it.
func test_simplify_button_enables_on_a_layer_mode_selection() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._on_layer_select_all(int(setup["layer"]))
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	shell._refresh_simplify_enabled()
	assert_false(shell._toolbar._simplify_btn.disabled)


## Outside Layer mode a stale layer row pick is ignored: with nothing selected the scope is the whole
## asset, never just the picked layer.
func test_a_layer_row_pick_does_not_narrow_face_mode() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	var other := shell._doc.layers.add("other")
	var other_fid := TopologyOps.add_default_shape(shell._doc, Vector2i(30, 0), 4, other, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(int(setup["layer"]))
	shell._selection.clear()  # the pick's own face selection gone -- only the stale panel pick is left
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	var scope := shell._simplify_scope()
	assert_true(scope.has(int(setup["fid"])))
	assert_true(scope.has(other_fid))


func test_simplify_on_a_picked_layer_covers_every_face_including_sub_layers() -> void:
	var shell := await _mount_shell()
	var fids := _big_simplify_selection(shell, 3)
	var layer: int = shell._doc.layers.order()[0]
	var sub := shell._doc.layers.add_sub_layer(layer, "sub")
	var n := 48
	var ids := PackedInt32Array()
	for i in n:
		var a := TAU * float(i) / float(n)
		ids.append(shell._doc.vertices.add(Vector2(0.0, 40.0) + Vector2(cos(a), sin(a)) * 10.0))
	for i in n:
		shell._doc.edges.add(ids[i], ids[(i + 1) % n], sub)
	var sub_fid := shell._doc.faces.add(ids, sub, Color.RED)
	fids.append(sub_fid)
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(layer)
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_eq(shell._simplify_panel.shapes_label().text, "4 shape(s)")
	var before: Dictionary[int, int] = {}
	for fid in fids:
		before[fid] = shell._doc.faces.get_face(fid).loop.size()
	var v := shell._history.version()
	shell._on_simplify_apply_requested()
	assert_eq(shell._history.version(), v + 1)  # one undo step for the whole layer
	for fid in fids:
		assert_lt(shell._doc.faces.get_face(fid).loop.size(), before[fid])


func test_simplify_apply_is_one_undo_step_and_ctrl_z_restores_the_vertices() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	var fid: int = setup["fid"]
	var before := shell._doc.faces.get_face(fid).loop.size()
	shell._open_simplify()
	shell._on_simplify_apply_requested()
	# Rewritten IN PLACE: the same face id survives, with a shorter loop.
	assert_true(shell._doc.faces.has(fid))
	assert_lt(shell._doc.faces.get_face(fid).loop.size(), before)
	assert_true(shell._history.can_undo())
	assert_false(shell._simplify_panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).loop.size(), before)


func test_simplify_apply_with_nothing_to_simplify_pushes_no_undo_entry() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._open_simplify()
	var v := shell._history.version()
	var loop_before := shell._doc.faces.get_face(fid).loop.size()
	shell._on_simplify_apply_requested()
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.faces.get_face(fid).loop.size(), loop_before)


func test_simplify_cancel_disarms_without_mutating() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	var before := shell._doc.to_json()
	shell._open_simplify()
	shell._refresh_simplify_preview()
	shell._on_simplify_cancelled()
	assert_false(shell._simplify_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	assert_eq(shell._doc.to_json(), before)


## The last APPLIED strength is sticky (Settings), so re-running Simplify after "Update Grid Asset"
## replaced the grid copy is just open + Apply.
func test_simplify_reopens_at_the_last_applied_strength() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._simplify_panel.strength_slider().value = 60.0
	shell._on_simplify_apply_requested()
	shell._open_simplify()
	assert_eq(shell._simplify_panel.strength(), 60.0)


func test_a_cancelled_simplify_strength_is_not_remembered() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._simplify_panel.strength_slider().value = 80.0
	shell._on_simplify_cancelled()
	shell._open_simplify()
	assert_eq(shell._simplify_panel.strength(), ShapeSimplify.DEFAULT_STRENGTH)


func test_a_no_op_simplify_apply_does_not_remember_its_strength() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._open_simplify()
	shell._simplify_panel.strength_slider().value = 70.0
	shell._on_simplify_apply_requested()  # nothing to simplify: refused, no undo step
	shell._open_simplify()
	assert_eq(shell._simplify_panel.strength(), ShapeSimplify.DEFAULT_STRENGTH)


## A Layer Outline row's "Simplify" re-enters _open_simplify with the panel already open -- it must
## keep the strength the user is still dragging, not snap back to the sticky one.
func test_reopening_an_open_simplify_panel_keeps_the_live_strength() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._simplify_panel.strength_slider().value = 75.0
	shell._open_simplify()
	assert_eq(shell._simplify_panel.strength(), 75.0)


func test_escape_cancels_an_open_simplify_panel() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._refresh_simplify_preview()
	shell._on_escape()
	assert_false(shell._simplify_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


## The dock's page lane holds mutually-exclusive pages -- every opener closes the others through
## _close_op_pages, the Outline included.
func test_opening_simplify_closes_filter_subtract_and_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_grid_filter()
	shell._open_simplify()
	assert_false(shell._grid_filter_panel.visible)
	assert_true(shell._simplify_panel.visible)
	_enter_outline(shell)
	assert_false(shell._simplify_panel.visible)
	assert_true(shell._outline_panel.visible)
	shell._open_simplify()
	assert_false(shell._outline_panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._simplify_panel.visible)
	assert_true(shell._subtract_panel.visible)


## The ghost channel is SHARED between Subtract and Simplify, so opening one over the other must
## leave the newcomer's ghost armed rather than having the closer wipe it.
func test_opening_simplify_over_subtract_keeps_its_own_ghost_armed() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	_open_plain_subtract(shell)
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_false(shell._subtract_panel.visible)
	assert_true(shell._canvas.has_shape_ghost())


func test_a_document_kind_switch_closes_the_simplify_panel() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._refresh_simplify_preview()
	shell._doc.kind = "svg"
	shell._apply_document_kind()
	assert_false(shell._simplify_panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


## Opening Simplify hides the amber selection outline so the ghost's own preview line/dots read
## clearly; every close path restores it.
func test_opening_simplify_hides_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	assert_true(shell._canvas.selection_outline_hidden())


func test_cancelling_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._on_simplify_cancelled()
	assert_false(shell._canvas.selection_outline_hidden())


func test_applying_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._on_simplify_apply_requested()
	assert_false(shell._canvas.selection_outline_hidden())


func test_escaping_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._on_escape()
	assert_false(shell._canvas.selection_outline_hidden())


func test_opening_subtract_over_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	_open_plain_subtract(shell)
	assert_false(shell._canvas.selection_outline_hidden())


## The armed ghost is the IN-PLACE variant (opaque fill drawn at the real face's own paint-order
## slot), not Subtract's translucent overlay.
func test_simplifys_ghost_arms_in_place() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_true(shell._canvas._ghost_in_place)


# --- live preview budget guard: a huge selection never runs plan() while just previewing ----

func test_a_selection_over_the_live_preview_budget_skips_plan_and_shows_no_ghost() -> void:
	var shell := await _mount_shell()
	shell._simplify_live_budget = 1000
	_big_simplify_selection(shell, 40)  # 40 faces * 48 anchors = 1920, over the lowered budget
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_eq(shell._simplify_plan, {})
	assert_false(shell._canvas.has_shape_ghost())
	assert_false(shell._simplify_panel.apply_button().disabled)


func test_a_selection_under_the_budget_still_previews_normally() -> void:
	var shell := await _mount_shell()
	_big_simplify_selection(shell, 4)  # 4 * 48 = 192, well under budget
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_true(bool(shell._simplify_plan.get("changed", false)))
	assert_true(shell._canvas.has_shape_ghost())


## Apply selects its whole result through _select_pasted; that must be ONE `changed` emission, not
## one per id -- a 243-shape Simplify ran ~6k selection-changed cascades (each a Layers panel
## rebuild), overflowed Godot's message queue and crashed the app (2026-09-22).
func test_simplify_apply_selects_its_result_with_one_selection_change() -> void:
	var shell := await _mount_shell()
	_big_simplify_selection(shell, 6)
	shell._open_simplify()
	shell._simplify_panel.strength_slider().value = 60.0
	var emits: Array[bool] = []
	shell._selection.changed.connect(func() -> void: emits.append(true))
	shell._on_simplify_apply_requested()
	assert_size(shell._selection.of_kind(SelectionModel.Kind.FACE), 6)
	assert_lt(emits.size(), 3)  # the result select, plus at most end_change()'s own bookkeeping


func test_layer_select_all_emits_one_selection_change() -> void:
	var shell := await _mount_shell()
	_big_simplify_selection(shell, 6)
	var emits: Array[bool] = []
	shell._selection.changed.connect(func() -> void: emits.append(true))
	shell._on_layer_select_all(shell._doc.layers.order()[0])
	assert_eq(emits.size(), 1)
	assert_size(shell._selection.of_kind(SelectionModel.Kind.FACE), 6)


func test_restoring_ui_state_emits_one_selection_change() -> void:
	var shell := await _mount_shell()
	var fids := _big_simplify_selection(shell, 6)
	var ui := {"faces": fids, "edges": [] as Array[int], "vertices": [] as Array[int]}
	var emits: Array[bool] = []
	shell._selection.changed.connect(func() -> void: emits.append(true))
	shell._apply_ui_state(ui)
	assert_eq(emits.size(), 1)
	assert_size(shell._selection.of_kind(SelectionModel.Kind.FACE), 6)


## A burst of selection changes inside one frame rebuilds the Layers panel ONCE, at the end of the
## frame -- the queue used to call its flush inline, so with the mouse button up every single change
## rebuilt the whole panel synchronously and nothing was coalesced at all.
func test_a_burst_of_selection_changes_queues_one_deferred_layers_refresh() -> void:
	var shell := await _mount_shell()
	var fids := _big_simplify_selection(shell, 6)
	await _await_frames(2)
	for fid in fids:
		shell._selection.add(SelectionModel.Kind.FACE, fid)
	assert_true(shell._layers_refresh_queued)  # still pending -- not flushed inline
	await _await_frames(2)
	assert_false(shell._layers_refresh_queued)


## Apply always runs the REAL plan()/apply() regardless of the live-preview skip -- a deliberate
## one-time wait, not a live-dragging freeze.
func test_apply_still_works_after_the_live_preview_was_skipped() -> void:
	var shell := await _mount_shell()
	shell._simplify_live_budget = 1000
	var fids := _big_simplify_selection(shell, 40)
	var before_total := 0
	for fid in fids:
		before_total += shell._doc.faces.get_face(fid).loop.size()
	shell._open_simplify()
	shell._refresh_simplify_preview()
	assert_eq(shell._simplify_plan, {})  # preview was skipped
	shell._on_simplify_apply_requested()
	var after_total := 0
	for fid in fids:
		var f := shell._doc.faces.get_face(fid)
		assert_not_null(f)  # every face id survives -- Simplify rewrites in place, never deletes
		after_total += f.loop.size()
	assert_lt(after_total, before_total)  # the real Apply actually ran and reduced something


# --- Stray geometry (OrphanScan): prompt on open, Clear Up as one undo step, red marks ------------

## A doc whose only flaw is a stranded ring (4 edges + 4 vertices): a shape's FACE deleted,
## its edges/vertices left behind -- the historical delete_shape bug.
func _orphan_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.delete_face(doc, TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED))
	return doc


func test_adopting_an_asset_with_stray_geometry_prompts_and_marks_it() -> void:
	var shell := await _mount_shell()
	shell._adopt_document(_orphan_doc(), "orphan_asset")
	await _await_frames(2)  # the prompt is deferred past the adopt
	assert_eq((shell._orphans["edges"] as Array).size(), 4)
	assert_eq((shell._orphans["vertices"] as Array).size(), 4)
	assert_eq(shell._canvas.orphan_edge_ids().size(), 4)
	assert_true(shell._orphan_dialog.visible)
	assert_false(shell._history.can_undo())  # asking changes nothing


func test_adopting_a_clean_asset_does_not_prompt() -> void:
	var shell := await _mount_shell()
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	shell._adopt_document(doc, "clean_asset")
	await _await_frames(2)
	assert_false(shell._orphan_dialog.visible)
	assert_true(OrphanScan.is_clean(shell._orphans))


func test_the_red_marks_show_only_in_vertex_and_edge_mode() -> void:
	var shell := await _mount_shell()
	shell._adopt_document(_orphan_doc(), "orphan_asset")
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_true(shell._canvas.orphans_highlighted())
	shell._on_toolbar(ToolBar.Btn.EDGE)
	assert_true(shell._canvas.orphans_highlighted())
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_false(shell._canvas.orphans_highlighted())
	shell._on_toolbar(ToolBar.Btn.SHAPE)
	assert_false(shell._canvas.orphans_highlighted())


func test_the_edge_wireframe_shows_only_in_edge_and_curve_mode() -> void:
	var shell := await _mount_shell()
	shell._canvas.set_pref_edges(true)
	shell._on_toolbar(ToolBar.Btn.EDGE)
	assert_true(shell._canvas.edge_wire_visible())
	shell._on_toolbar(ToolBar.Btn.CURVE)
	assert_true(shell._canvas.edge_wire_visible())
	for btn: int in [ToolBar.Btn.VERTEX, ToolBar.Btn.FACE, ToolBar.Btn.SHAPE]:
		shell._on_toolbar(btn)
		assert_false(shell._canvas.edge_wire_visible())


func test_clear_up_removes_the_stray_geometry_as_one_undo_step_and_marks_dirty() -> void:
	var shell := await _mount_shell()
	shell._adopt_document(_orphan_doc(), "orphan_asset")
	shell._doc_saver.dirty = false
	shell._on_orphan_cleanup_confirmed()
	assert_true(OrphanScan.is_clean(OrphanScan.scan(shell._doc)))
	assert_true(OrphanScan.is_clean(shell._orphans))
	assert_empty(shell._canvas.orphan_edge_ids())
	assert_true(shell._history.can_undo())
	assert_true(shell._doc_saver.dirty)  # the cleanup persists like any other edit


func test_undoing_a_clear_up_brings_the_stray_geometry_and_its_red_marks_back() -> void:
	var shell := await _mount_shell()
	shell._adopt_document(_orphan_doc(), "orphan_asset")
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	shell._on_orphan_cleanup_confirmed()
	assert_false(shell._canvas.orphans_highlighted())
	shell._undo()
	assert_eq((OrphanScan.scan(shell._doc)["edges"] as Array).size(), 4)
	assert_eq(shell._canvas.orphan_edge_ids().size(), 4)
	assert_eq(shell._canvas.orphan_vertex_ids().size(), 4)
	assert_true(shell._canvas.orphans_highlighted())  # still in Vertex mode -> red again


## Clear Up on a document that is already clean must not push a dead undo step.
func test_clear_up_with_nothing_stray_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	shell._on_orphan_cleanup_confirmed()
	assert_false(shell._history.can_undo())


## A stray vertex the user had selected must not linger in the selection once it is gone.
func test_clear_up_drops_removed_ids_from_the_selection() -> void:
	var shell := await _mount_shell()
	shell._adopt_document(_orphan_doc(), "orphan_asset")
	var stray_v: int = (shell._orphans["vertices"] as Array)[0]
	shell._selection.select_only(SelectionModel.Kind.VERTEX, stray_v)
	shell._on_orphan_cleanup_confirmed()
	assert_false(shell._selection.has(SelectionModel.Kind.VERTEX, stray_v))


## A Layers-panel Ctrl+click rebuilds the panel ONCE: the row's own refresh already draws the new
## selection (EditorShell pushes it with note_selection), so the shell's queued rebuild is skipped.
func test_panel_ctrl_click_rebuilds_the_layers_panel_once() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, layer_id, Color.BLUE)
	shell._refresh_layers()
	shell._layers._on_shape_multi_toggle(layer_id, a)
	await _await_frames(2)
	var gen := shell._layers.refresh_gen()
	shell._layers._on_shape_multi_toggle(layer_id, b)
	await _await_frames(2)
	assert_eq(shell._layers.refresh_gen(), gen + 1)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, a))
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, b))


## A canvas selection change still rebuilds it: nothing else refreshed the panel since.
func test_canvas_selection_change_still_refreshes_the_layers_panel() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	await _await_frames(2)
	var gen := shell._layers.refresh_gen()
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	await _await_frames(2)
	assert_eq(shell._layers.refresh_gen(), gen + 1)


## StatusBar "Log to Clipboard": the shell flushes the pending save (so an agent reading the store by
## id sees what the editor shows), builds the SelectionReport for the live selection and echoes its
## summary on the status line (the clipboard itself is a no-op on the headless display).
func test_log_to_clipboard_flushes_and_reports_the_live_selection() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._doc_saver.mark_dirty()
	shell._on_log_to_clipboard()
	assert_false(shell._doc_saver.dirty)
	assert_eq(shell._status._action_result.text, "Selection log copied: 1 shape · 1 face")


# --- Verbose log x Log to Clipboard (.claude/docs/SESSION_LOG.md) ------------------------------

## A shell with a Face-mode face selected, logging into a throwaway dir; `verbose` via the real
## StatusBar toggle handler.
func _logging_shell(verbose: bool) -> Dictionary:
	DebugLog.use_log_dir_for_test("user://svgedit_tmp_test/logs")
	var shell := await _mount_shell()
	DebugLog.set_enabled(true)
	shell._on_verbose_log_toggled(verbose)
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	await _await_frames(3)  # the deferred [sel] trail, plus the Layers panel's deferred refresh + scroll frame
	return {"shell": shell, "fid": fid}


func _session_log() -> String:
	return FileAccess.get_file_as_string(DebugLog.session_path())


func test_verbose_selection_change_writes_one_sel_line() -> void:
	var s: Dictionary = await _logging_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)  # same selection again: no repeat
	await _await_frames(3)
	var text := _session_log()
	assert_contains(text, "[sel] f%d\n" % fid)
	assert_eq(text.count("[sel] f%d\n" % fid), 1)


func test_a_burst_of_selection_changes_logs_once() -> void:
	var s: Dictionary = await _logging_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	for v in shell._doc.faces.get_face(fid).loop:
		shell._selection.add(SelectionModel.Kind.VERTEX, int(v))  # 4 `changed` emissions, one frame
	await _await_frames(3)
	var text := _session_log()
	assert_eq(text.count("[sel] f%d also=v" % fid), 1)


func test_verbose_on_logs_the_current_selection_immediately() -> void:
	var s: Dictionary = await _logging_shell(false)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	assert_false(_session_log().contains("[sel]"))
	shell._on_verbose_log_toggled(true)
	assert_contains(_session_log(), "[boot] verbose log ON\n[sel] f%d\n" % fid)


func test_log_to_clipboard_without_verbose_is_one_log_line_with_the_trail() -> void:
	var s: Dictionary = await _logging_shell(false)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._on_log_to_clipboard()
	var text := _session_log()
	var re := RegEx.create_from_string("\\[clipboard\\] report \\d\\d:\\d\\d:\\d\\d f%d\\n$" % fid)
	assert_not_null(re.search(text), text)
	assert_false(text.contains("[sel]"))


func test_log_to_clipboard_with_verbose_mirrors_the_report_rows_into_the_log() -> void:
	var s: Dictionary = await _logging_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._on_log_to_clipboard()
	var text := _session_log()
	var re := RegEx.create_from_string("\\[clipboard\\] report \\d\\d:\\d\\d:\\d\\d\\n  faces 1:\\n  f%d Layer 1/Shape 1\\n$" % fid)
	assert_not_null(re.search(text), text)
	assert_false(text.contains("  asset="))  # the header is left to the log's own >> ctx line


# --- Toolbar session-log coverage (.claude/docs/SESSION_LOG.md "Toolbar coverage") ---------------

const LogCapture := preload("res://tests/framework/log_capture.gd")


## A shell with one square (face `fid`) and the log captured; `face_mode` selects it in Face mode.
func _toolbar_shell(face_mode: bool, verbose: bool = false) -> Dictionary:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	if face_mode:
		shell._on_toolbar(ToolBar.Btn.FACE)
		shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	await _await_frames(3)  # the deferred Layers-panel refresh + its scroll frame settle before capture
	LogCapture.start(verbose)
	return {"shell": shell, "fid": fid}


func test_flip_logs_its_axis_and_counts() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	(s["shell"] as EditorShell)._on_flip_shape_requested(TopologyOps.FlipDir.HORIZONTAL)
	assert_eq(LogCapture.lines("[flip]"), PackedStringArray(["[flip] axis=HORIZONTAL faces=1 v=4"]))


func test_center_view_logs() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	(s["shell"] as EditorShell)._on_center_view_pressed()
	assert_size(LogCapture.lines("[view] center"), 1)


func test_grid_filter_logs_open_criteria_and_close() -> void:
	var s: Dictionary = await _toolbar_shell(false, true)
	var shell: EditorShell = s["shell"]
	shell._on_grid_filter_toggled(true, Rect2())
	shell._on_grid_filter_toggled(false, Rect2())
	await _await_frames(3)
	assert_eq(LogCapture.lines("[filter]"), PackedStringArray([
		"[filter] any -> 1/1", "[filter] open scope=all faces=1", "[filter] close"]))


func test_outline_logs_open_and_a_width_commit() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	_enter_outline(shell)
	shell._on_outline_width_committed(0.5)
	assert_eq(LogCapture.lines("[outline]"), PackedStringArray([
		"[outline] open faces=1 lines=0", "[outline] width=0.5 faces=1 lines=0"]))


func test_subtract_logs_a_refused_apply() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	shell._on_subtract_toggled(true, Rect2())
	shell._on_subtract_apply_requested()
	var lines := LogCapture.lines("[subtract]")
	assert_size(lines, 2)
	assert_true(lines[0].begins_with("[subtract] open scope=selection faces=1 "), lines[0])
	assert_true(lines[1].begins_with("[subtract] refused: "), lines[1])


func test_simplify_logs_open_over_the_whole_asset_and_cancel() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	var shell: EditorShell = s["shell"]
	shell._on_simplify_toggled(true, Rect2())
	shell._on_simplify_cancelled()
	var lines := LogCapture.lines("[simplify]")
	assert_size(lines, 2)
	assert_true(lines[0].begins_with("[simplify] open scope=all faces=1 strength="), lines[0])
	assert_eq(lines[1], "[simplify] cancel")


func test_fit_logs_open_with_the_current_frame() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	(s["shell"] as EditorShell)._on_fit_toggled(true, Rect2())
	var lines := LogCapture.lines("[fit]")
	assert_size(lines, 1)
	assert_true(lines[0].begins_with("[fit] open frame="), lines[0])


func test_make_shape_logs_its_result_and_inputs_at_verbose() -> void:
	var s: Dictionary = await _toolbar_shell(false, true)
	var shell: EditorShell = s["shell"]
	var loop := shell._doc.faces.get_face(int(s["fid"])).loop
	shell._selection.select_many(SelectionModel.Kind.VERTEX, PackedInt32Array([loop[0], loop[1], loop[2]]))
	shell._on_make_shape_requested()
	await _await_frames(3)
	var lines := LogCapture.lines("[make-shape]")
	assert_size(lines, 2)
	assert_true(lines[0].ends_with(" from=3"), lines[0])
	assert_eq(lines[1], "[make-shape] from=v%d..%d" % [loop[0], loop[2]])


func test_a_nudge_run_logs_once_and_each_step_at_verbose() -> void:
	var s: Dictionary = await _toolbar_shell(true, true)
	var shell: EditorShell = s["shell"]
	shell._nudge(Vector2i(1, 0))
	shell._nudge(Vector2i(1, 0))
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
	shell._nudge(Vector2i(1, 0))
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
	shell._nudge(Vector2i(1, 0))
	assert_true(shell._doc.vertices.get_pos(v).distance_to(start + Vector2(0.1, 0)) < 0.0001)


func test_dup_scale_with_nothing_selected_logs_its_refusal() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	(s["shell"] as EditorShell)._on_toolbar(ToolBar.Btn.DUP_SCALE)
	assert_eq(LogCapture.lines("[dup-scale]"), PackedStringArray(["[dup-scale] refused: nothing selected"]))


func test_paint_flat_logs_its_colour_and_face_count() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	shell._on_toolbar(ToolBar.Btn.PAINT)
	assert_eq(LogCapture.lines("[paint]"), PackedStringArray(["[paint] flat=#%s faces=1" % shell._ctx.color.to_html(true)]))


# (the Outline page's open / close / dock tests live in the Outline page section further down)


# --- Add / Remove Outline (the live outline replacing the per-shape Outline) -----------------------------

## The Outline page's Add Outline stamps the sticky width / colour / align / join on every bare selected
## face -- one undo step, a refusal (everything already outlined) pushes none.
func test_outline_add_outline_stamps_the_sticky_outline_in_one_undo_step() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._ctx.outline_default_width_px = 2.0 * float(shell._doc.px_per_cell)  # two cells
	shell._ctx.outline_default_color = Color.GREEN
	shell._ctx.outline_default_align = FaceData.OutlineAlign.INSIDE
	shell._ctx.outline_default_join = FaceData.OutlineJoin.ROUND
	_enter_outline(shell)
	assert_false(shell._outline_panel.add_button().disabled)
	var v: int = shell._history.version()
	shell._outline_panel.add_button().emit_signal("pressed")
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	var f := shell._doc.faces.get_face(fid)
	assert_eq([f.outline_width, f.outline_color, f.outline_align, f.outline_join],
		[2.0, Color.GREEN, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.ROUND])
	assert_eq(LogCapture.lines("[outline] add"), PackedStringArray(["[outline] add faces=1 lines=0"]))
	assert_true(shell._outline_panel.add_button().disabled)  # nothing left to add
	shell._on_outline_add_requested()
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.faces.get_face(fid).has_outline())


## A stored sticky width of 0 (the old focus-out bug wrote one) must not give an invisible outline.
func test_add_outline_falls_back_to_the_factory_width_when_the_sticky_width_is_zero() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	shell._ctx.outline_default_width_px = 0.0
	_enter_outline(shell)
	shell._on_outline_add_requested()
	assert_gt(shell._doc.faces.get_face(int(s["fid"])).outline_width, 0.0)


## The sticky width is in export pixels, so the same click means the same size in every asset: 5 px is 5/16 of a
## cell at 16 px/cell and 5/8 at 8.
func test_the_sticky_outline_width_is_in_pixels_whatever_the_asset() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.px_per_cell = 16
	shell._ctx.outline_default_width_px = 5.0
	_enter_outline(shell)
	assert_eq(shell._outline_panel.width_spinbox().value, 5.0, "the panel shows the sticky pixels")
	shell._on_outline_add_requested()
	assert_eq(shell._doc.faces.get_face(fid).outline_width, 5.0 / 16.0)
	shell._undo()
	shell._doc.px_per_cell = 8
	shell._on_outline_add_requested()
	assert_eq(shell._doc.faces.get_face(fid).outline_width, 5.0 / 8.0)


## The spin shows the stored width in pixels, and follows a px-per-cell change (Settings) at once.
func test_the_width_spin_shows_pixels_and_follows_px_per_cell() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.px_per_cell = 16
	shell._doc.faces.set_outline(fid, 0.5, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	shell._resync_outline_edit()
	shell._sync_outline_panel()
	assert_eq(shell._outline_panel.width_spinbox().value, 8.0)
	shell._on_px_per_cell_changed(32)
	assert_eq(shell._outline_panel.width_spinbox().value, 16.0, "the same 0.5 cells, now 32 px a cell")
	assert_eq(shell._doc.faces.get_face(fid).outline_width, 0.5, "only the display changed")


## The Layers menu acts on whole shapes: every member of a compound gets (and loses) the outline together, so
## CompoundOutline groups them, in one undo step; a refusal costs none.
func test_layers_menu_add_and_remove_outline_cover_every_compound_member_in_one_step() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	var layer_id: int = shell._doc.layers.order()[0]
	var part := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 2, layer_id, Color.RED)
	shell._doc.faces.get_face(part).part_of = fid
	var v: int = shell._history.version()
	shell._on_shape_outline_requested(fid, true)
	assert_eq(shell._history.version(), v + 1)
	assert_true(shell._doc.faces.get_face(fid).has_outline())
	assert_true(shell._doc.faces.get_face(part).has_outline())
	assert_eq(shell._doc.faces.get_face(fid).outline_width, shell._doc.faces.get_face(part).outline_width)
	shell._on_shape_outline_requested(fid, true)  # already outlined: refused
	assert_eq(shell._history.version(), v + 1)
	shell._on_shape_outline_requested(fid, false)
	assert_eq(shell._history.version(), v + 2)
	assert_false(shell._doc.faces.get_face(fid).has_outline())
	assert_false(shell._doc.faces.get_face(part).has_outline())
	shell._on_shape_outline_requested(fid, false)  # nothing to remove: refused
	assert_eq(shell._history.version(), v + 2)
	assert_eq(LogCapture.lines("[outline] add shapes"), PackedStringArray(["[outline] add shapes=1"]))
	assert_eq(LogCapture.lines("[outline] remove shapes"), PackedStringArray(["[outline] remove shapes=1"]))


## Expand to Shapes: the selected Outside outline becomes an ordinary solid shape behind its parent, the outline is
## cleared, the new shape comes up selected -- all ONE undo step; undo brings the outline back.
func test_expand_to_shapes_is_one_undo_step_and_selects_the_new_shape() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.faces.set_outline(fid, 0.5, Color.BLUE, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	shell._resync_outline_edit()
	shell._sync_outline_panel()
	assert_false(shell._outline_panel.expand_button().disabled)
	var faces_before: int = shell._doc.faces.size()
	var v: int = shell._history.version()
	shell._outline_panel.expand_button().emit_signal("pressed")
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_eq(shell._doc.faces.size(), faces_before + 1)
	assert_false(shell._doc.faces.get_face(fid).has_outline())
	var made: Array[int] = shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_eq(made.size(), 1)
	assert_ne(made[0], fid)
	assert_eq(shell._doc.faces.get_face(made[0]).fill, Color.BLUE)
	assert_eq(LogCapture.lines("[outline] expand"), PackedStringArray(["[outline] expand shapes=1 out=1"]))
	assert_eq(shell._status._action_result.text, "Expand to Shapes: 1 outline expanded")
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.get_face(fid).has_outline())


## An Inside outline cannot be expanded: the button is off with the reason as its tooltip, and forcing the handler
## pushes no undo step.
func test_expand_to_shapes_is_refused_for_an_inside_outline_without_an_undo_step() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.faces.set_outline(fid, 0.5, Color.BLUE, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	shell._resync_outline_edit()
	shell._sync_outline_panel()
	assert_true(shell._outline_panel.expand_button().disabled)
	assert_contains(shell._outline_panel.expand_button().tooltip_text, "Outside")
	var v: int = shell._history.version()
	shell._on_outline_expand_requested()
	assert_eq(shell._history.version(), v)
	assert_true(shell._doc.faces.get_face(fid).has_outline())
	assert_contains(shell._status._action_result.text, "Expand to Shapes:")


## A see-through shape is flagged on the status line (the outline now shows behind it).
func test_expand_to_shapes_notes_a_translucent_shape() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.faces.set_fill(fid, Color(1, 0, 0, 0.5))
	shell._doc.faces.set_outline(fid, 0.5, Color.BLUE, FaceData.OutlineAlign.OUTSIDE, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	shell._on_outline_expand_requested()
	assert_contains(shell._status._action_result.text, "see-through")


## A face on a Component instance layer is rewritten from its master every tick, so no outline is offered.
func test_add_outline_is_refused_on_a_component_instance_layer() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var master: int = shell._doc.layers.add("eye")
	TopologyOps.add_default_shape(shell._doc, Vector2i(30, 8), 2, master, Color.RED)
	ComponentOps.set_component_master(shell._doc, master, true)
	var inst := ComponentOps.add_instance(shell._doc, master)
	var inst_fid: int = shell._doc.faces.ids_in_layer(inst)[0]
	var v: int = shell._history.version()
	shell._on_shape_outline_requested(inst_fid, true)
	assert_eq(shell._history.version(), v)
	assert_false(shell._doc.faces.get_face(inst_fid).has_outline())


## A focus-out on an untouched width spin fires the commit signal too: the sticky width moves only for a real
## edit -- and never to 0 (an outline being switched off) -- while with nothing selected the panel is still a
## pure default-picker.
func test_a_width_commit_moves_the_sticky_width_only_for_a_real_edit() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.faces.set_outline(fid, 3.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var ppc := float(shell._doc.px_per_cell)
	shell._ctx.outline_default_width_px = ppc  # one cell
	_enter_outline(shell)
	shell._on_outline_width_committed(3.0)  # untouched spin: no preview ran
	assert_eq(shell._ctx.outline_default_width_px, ppc)
	shell._on_outline_width_previewed(0.0)
	shell._on_outline_width_committed(0.0)  # switched off: never the sticky width
	assert_eq(shell._ctx.outline_default_width_px, ppc)
	shell._selection.clear()
	shell._resync_outline_edit()
	shell._on_outline_width_committed(4.0)  # nothing selected: the panel is a default-picker (4 cells = 4 * ppc px)
	assert_eq(shell._ctx.outline_default_width_px, 4.0 * ppc)
	assert_eq(shell._ctx.line_default_width_px, 4.0 * ppc, "a Line starts as wide")


func test_a_document_kind_switch_closes_the_outline_section() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	_enter_outline(shell)
	assert_true(shell._outline_panel.visible)
	shell._doc.kind = "svg"
	shell._apply_document_kind()
	assert_false(shell._outline_panel.visible)

# --- Outline mode: a select-only Edit mode whose page is ONE page of the dock, two faces (Shape | Layer) -------------
# (.claude/docs/OUTLINE.md) The Mode bar's Outline button (key 0) enters the mode; the page is open exactly while it is
# active; the page's Shape | Layer switch is the mode's pick unit (whole shapes | whole layers). Every other Edit mode and
# every other op page closes it. An empty layer is explained, never silently refused.

func _named_layer_with_art(shell: EditorShell, layer_name: String) -> int:
	var id: int = shell._doc.layers.add(layer_name)
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, id, Color.RED)
	return id


## Enters Outline mode the way a click on the Mode bar's button does (a no-op when already in it).
func _enter_outline(shell: EditorShell) -> void:
	if not shell._in_outline_mode():
		shell._on_toolbar(ToolBar.Btn.OUTLINE)


## The Shape | Layer switch of whichever face is showing.
func _outline_switch(shell: EditorShell) -> OutlineScopeSwitch:
	return shell._lo_panel.scope_switch() if shell._lo_panel.visible else shell._outline_panel.scope_switch()


## The user's flip of the visible face's switch.
func _flip_outline(shell: EditorShell, scope: int) -> void:
	_outline_switch(shell).scope_button(scope).emit_signal("pressed")


func test_both_faces_live_in_the_dock_with_one_title_and_one_height() -> void:
	var shell := await _mount_shell()
	var slot: Node = shell._context_dock.page_slot()
	assert_true(shell._outline_panel.get_parent() == slot)
	assert_true(shell._lo_panel.get_parent() == slot)
	assert_eq(shell._outline_panel.title_label().text, "Outline")
	assert_eq(shell._lo_panel.title_label().text, "Outline")
	assert_eq(shell._outline_panel.body_height(), shell._lo_panel.body_height())


func test_the_mode_button_enters_outline_mode_and_opens_the_page_in_the_dock() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	assert_false(shell._outline_panel.visible)
	assert_false(shell._context_dock.visible)
	shell._on_toolbar(ToolBar.Btn.OUTLINE)
	assert_true(shell._in_outline_mode())
	assert_eq(shell._tools.ui_edit_mode(), EditTool.Mode.OUTLINE)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE, "it picks whole shapes until the switch says layers")
	assert_true(shell._outline_panel.visible)
	assert_true(shell._context_dock.page_open())
	assert_true(shell._mode_bar.button_for(ToolBar.Btn.OUTLINE).button_pressed)
	shell._on_toolbar(ToolBar.Btn.OUTLINE)  # a second press turns editing off, like every mode button
	assert_false(shell._in_outline_mode())
	assert_false(shell._outline_panel.visible)
	assert_false(shell._context_dock.visible)


func test_key_zero_enters_and_leaves_outline_mode() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._unhandled_key_input(_key(KEY_0))
	assert_true(shell._in_outline_mode())
	assert_true(shell._outline_panel.visible)
	shell._unhandled_key_input(_key(KEY_0))
	assert_false(shell._in_outline_mode())
	assert_false(shell._outline_panel.visible)


func test_another_edit_mode_closes_the_page() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	assert_true(shell._outline_panel.visible)
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_false(shell._in_outline_mode())
	assert_false(shell._outline_panel.visible)
	assert_false(shell._lo_panel.visible)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._lo_panel.visible)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_false(shell._lo_panel.visible)
	assert_false(shell._lo_session.is_open())
	assert_false(shell._canvas.has_shape_ghost())


func test_the_switch_is_the_modes_pick_unit() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_false(shell._tools.edit_tool().outline_layers)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_true(shell._tools.edit_tool().outline_layers)
	assert_true(shell._lo_panel.visible)
	assert_false(shell._outline_panel.visible)
	assert_true(shell._in_outline_mode())
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_true(shell._outline_panel.visible)
	assert_false(shell._lo_panel.visible)


func test_both_switches_always_agree_on_the_scope() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._outline_panel.scope_switch().scope(), OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._lo_panel.scope_switch().scope(), OutlineScopeSwitch.Scope.LAYER)
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._outline_panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._lo_panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)


## The page's X ends the mode (back to Shape mode); the scope the user chose is kept for the next time.
func test_closing_the_page_leaves_the_mode_and_the_scope_is_remembered() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._on_outline_close_requested()
	assert_false(shell._in_outline_mode())
	assert_eq(shell._tools.ui_edit_mode(), EditTool.Mode.SHAPE)
	assert_false(shell._lo_panel.visible)
	assert_false(shell._outline_panel.visible)
	_enter_outline(shell)
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._lo_panel.visible)


## A document swap deactivates every tool (`_refresh_for_document`), Outline mode included: its pages close and the next entry
## starts on the Shape face again.
func test_a_document_swap_ends_the_mode_and_the_next_entry_starts_on_the_shape_face() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._adopt_document(AssetDocument.new(), "other_asset")
	assert_false(shell._in_outline_mode())
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.SHAPE)
	assert_false(shell._outline_panel.visible)
	assert_false(shell._lo_panel.visible)
	assert_false(shell._tools.edit_tool().outline_layers)
	_enter_outline(shell)
	assert_true(shell._outline_panel.visible)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_eq(shell._outline_panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._lo_panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)


func test_an_svg_document_has_no_outline_mode() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	shell._doc.make_svg()
	shell._apply_document_kind()
	assert_false(shell._in_outline_mode())
	assert_false(shell._outline_panel.visible)
	assert_false(shell._lo_panel.visible)


# --- exclusivity with the other op pages ---------------------------------------------------------------------

func test_another_op_page_ends_outline_mode_on_either_face_and_outline_mode_closes_the_others() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	_enter_outline(shell)
	shell._open_grid_filter()
	assert_false(shell._outline_panel.visible)
	assert_false(shell._in_outline_mode(), "the page is gone, so is the mode")
	assert_ne(shell._tools.ui_edit_mode(), EditTool.Mode.OUTLINE)
	assert_true(shell._grid_filter_panel.visible)
	_enter_outline(shell)
	assert_false(shell._grid_filter_panel.visible, "entering Outline mode closes the other page")
	assert_true(shell._outline_panel.visible)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._lo_panel.visible)
	shell._open_grid_filter()
	assert_false(shell._lo_panel.visible)
	assert_false(shell._lo_session.is_open())
	assert_false(shell._canvas.has_shape_ghost())
	assert_false(shell._in_outline_mode())


func test_only_one_page_is_open_in_the_dock_with_the_outline_on_either_face() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	_enter_outline(shell)
	for scope: int in [OutlineScopeSwitch.Scope.LAYER, OutlineScopeSwitch.Scope.SHAPE]:
		_flip_outline(shell, scope)
		var open := 0
		for page: Control in shell._context_dock.page_slot().get_children():
			if page.visible:
				open += 1
		assert_eq(open, 1)


# --- the Shape face: read-only until the selection has an outline --------------------------------------------------

func test_the_shape_face_is_read_only_until_the_selection_has_an_outline() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	_enter_outline(shell)
	var p: ShapeOutlinePanel = shell._outline_panel
	assert_false(p.is_editable(), "a shape without an outline")
	assert_true(p.swatch_button().disabled)
	assert_false(p.width_spinbox().editable)
	assert_true(p.join_button(FaceData.OutlineJoin.ROUND).disabled)
	assert_false(p.add_button().disabled, "Add Outline is how an outline starts")
	shell._selection.clear()
	shell._sync_outline_panel()
	assert_false(p.is_editable(), "nothing selected")
	assert_true(p.add_button().disabled)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._on_outline_add_requested()
	assert_true(p.is_editable(), "now it has one")
	assert_true(p.width_spinbox().editable)
	assert_false(p.swatch_button().disabled)
	assert_false(p.join_button(FaceData.OutlineJoin.ROUND).disabled)
	shell._undo()
	assert_false(p.is_editable())


# --- the Layer face -------------------------------------------------------------------------------------------

func test_flipping_to_the_shape_scope_cancels_the_layer_draft() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._lo_session.layer_id, id)
	assert_true(shell._canvas.has_shape_ghost())
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)
	assert_false(shell._lo_panel.visible)
	assert_false(shell._lo_session.is_open())
	assert_false(shell._canvas.has_shape_ghost())
	assert_true(shell._outline_panel.visible)
	assert_true(shell._in_outline_mode())


func test_the_layer_face_names_the_active_layer_and_offers_to_add() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var page: LayerOutlinePanel = shell._lo_panel
	assert_true(page.context_label().text.begins_with("robe"))
	assert_eq(page.scope_text(), "Wraps 1 shape · robe")
	assert_eq(page.apply_button().text, "Add Outline")
	assert_false(page.apply_button().disabled)
	assert_eq(page.wrap(), LayerOutlinePanel.Wrap.LAYER)


## Apply keeps the mode: the face comes back fresh on the layer, its main button now reading Update.
func test_apply_keeps_outline_mode_and_re_opens_the_face_on_the_new_recipe() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_eq(shell._history.version(), v + 1)
	assert_true(LayerOutline.has_outline(shell._doc, id))
	assert_true(shell._in_outline_mode())
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._lo_session.layer_id, id)
	assert_eq(shell._lo_panel.apply_button().text, "Update Outline")


## Cancel reverts the draft to the layer's recipe and keeps the mode; Esc does the same only while there is something to
## revert, then falls through the usual cascade.
func test_cancel_and_escape_revert_the_draft_but_never_leave_the_mode() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._lo_panel.ring_spin(0).value = 9.0
	shell._on_lo_cancel()
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._lo_panel.recipe().rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)
	shell._lo_panel.ring_spin(0).value = 9.0
	shell._on_escape()  # something to revert: Esc reverts it
	assert_eq(shell._lo_panel.recipe().rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)
	assert_true(shell._lo_panel.visible)
	shell._selection.select_only(SelectionModel.Kind.FACE, shell._doc.faces.ids_in_layer(id)[0])
	shell._on_escape()  # nothing to revert: the next rung of the cascade (deselect)
	assert_true(shell._selection.is_empty())
	assert_true(shell._in_outline_mode())
	assert_true(shell._lo_panel.visible)


func test_the_shape_face_is_left_alone_by_escape() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	_enter_outline(shell)
	shell._on_escape()  # deselects
	assert_true(shell._selection.is_empty())
	assert_true(shell._outline_panel.visible)
	assert_true(shell._in_outline_mode())


func test_remove_re_opens_the_face_fresh() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._on_lo_apply()
	assert_true(LayerOutline.has_outline(shell._doc, id))
	shell._on_lo_remove()
	assert_false(LayerOutline.has_outline(shell._doc, id))
	assert_true(shell._in_outline_mode())
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._lo_panel.apply_button().text, "Add Outline")


func test_an_undo_with_the_layer_face_open_re_opens_it() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._on_lo_apply()
	shell._undo()
	await _await_frames(2)  # the re-open is deferred past the history entry
	assert_false(LayerOutline.has_outline(shell._doc, id))
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._lo_panel.apply_button().text, "Add Outline")


func test_an_empty_layer_is_explained_on_the_face_and_add_is_off() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	shell._doc.layers.get_layer(parent).name = "robe"
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, parent, Color.RED)
	var kid: int = shell._doc.layers.add_sub_layer(parent, "Layer 6")
	shell._set_active_layer(kid)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var page: LayerOutlinePanel = shell._lo_panel
	assert_true(page.apply_button().disabled)
	assert_contains(page.report_text(), "'Layer 6' has no shapes or Lines yet")
	assert_contains(page.report_text(), "Its parent 'robe' has 1 shape")
	var v := shell._history.version()
	shell._on_lo_apply()  # through a seam: the refusal reaches the status line and pushes nothing
	assert_eq(shell._history.version(), v)


func test_the_open_page_follows_the_active_layer_and_drops_an_unapplied_draft() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b: int = shell._doc.layers.add("B")  # empty
	shell._set_active_layer(b)
	var page := _open_outline_panel(shell, b)
	assert_true(page.apply_button().disabled)
	page.ring_spin(0).value = 9.0  # a draft nobody applied ...
	shell._set_active_layer(a)
	assert_eq(shell._lo_session.layer_id, a)
	assert_eq(page.recipe().rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)  # ... is dropped, like Cancel
	assert_false(page.apply_button().disabled)
	assert_eq(page.scope_text(), "Wraps 1 shape · robe")
	assert_true(shell._canvas.has_shape_ghost())
	shell._set_active_layer(b)  # and back: the ghost goes, the reason shows
	assert_false(shell._canvas.has_shape_ghost())
	assert_true(page.apply_button().disabled)
	shell._on_lo_cancel()


func test_a_layer_row_click_retargets_the_open_page() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b: int = shell._doc.layers.add("B")
	shell._set_active_layer(b)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._lo_session.layer_id, b)
	shell._on_layer_select(a)  # the Layers panel's own row-click handler
	assert_eq(shell._lo_session.layer_id, a)
	assert_eq(shell._active_layer, a)
	shell._on_lo_cancel()


func test_the_panel_explains_an_empty_layer_instead_of_refusing() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	shell._doc.layers.get_layer(parent).name = "robe"
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, parent, Color.RED)
	var kid: int = shell._doc.layers.add_sub_layer(parent, "Layer 6")
	shell._set_active_layer(kid)
	var panel := _open_outline_panel(shell, kid)
	assert_true(panel.visible)
	assert_contains(panel.report_text(), "'Layer 6' has no shapes or Lines yet")
	assert_contains(panel.report_text(), "Its parent 'robe' has 1 shape")
	assert_true(panel.apply_button().disabled)
	assert_eq(panel.scope_text(), "")
	assert_false(shell._canvas.has_shape_ghost())
	var v := shell._history.version()
	shell._on_lo_apply()  # through a seam: still nothing, and nothing pushed
	assert_eq(shell._history.version(), v)
	assert_true(panel.visible)


func test_the_page_says_what_a_layer_with_art_wraps_and_offers_to_add() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	var panel := _open_outline_panel(shell, id)
	assert_eq(panel.scope_text(), "Wraps 1 shape · robe")
	assert_eq(panel.apply_button().text, "Add Outline")
	assert_false(panel.apply_button().disabled)
	assert_true(shell._canvas.has_shape_ghost())
	shell._on_lo_cancel()


# --- the layer row's badge and menu --------------------------------------------------------------------------

func test_the_badge_enters_outline_mode_on_the_layer_face_for_that_layer() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b := _named_layer_with_art(shell, "B")
	shell._set_active_layer(b)
	shell._layers.layer_outline_settings_requested.emit(a)
	assert_true(shell._in_outline_mode())
	assert_true(shell._lo_panel.visible)
	assert_false(shell._outline_panel.visible)
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_eq(shell._active_layer, a)
	assert_eq(shell._lo_session.layer_id, a)


func test_a_badge_click_in_outline_mode_on_the_shape_face_flips_to_the_layer_face() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	_enter_outline(shell)
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.SHAPE)
	shell._layers.layer_outline_settings_requested.emit(a)
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._lo_panel.visible)
	assert_false(shell._outline_panel.visible)
	assert_eq(shell._lo_session.layer_id, a)


# --- the Outline mode key (ShortcutActions.MODE_OUTLINE, default 0) --------------------------------

func _key(code: int, mods: int = 0) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code as Key
	if mods & KEY_MASK_SHIFT:
		k.shift_pressed = true
	k.pressed = true
	return k


func test_the_key_is_inert_on_an_svg_document() -> void:
	var shell := await _mount_shell()
	shell._doc.make_svg()
	shell._apply_document_kind()
	shell._unhandled_key_input(_key(KEY_0))
	assert_false(shell._in_outline_mode())
	assert_false(shell._outline_panel.visible)
	assert_false(shell._lo_panel.visible)


func test_the_scope_is_logged_with_how_it_was_chosen() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	LogCapture.start()  # after the mount: booting the shell points the log elsewhere
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)  # manual
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)  # manual
	shell._layers.layer_outline_settings_requested.emit(id)  # a request
	assert_eq(LogCapture.lines("[outline] scope"), PackedStringArray(["[outline] scope=layer manual",
		"[outline] scope=shape manual", "[outline] scope=layer request"]))


func test_the_layer_face_logs_its_open_retarget_and_cancel() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b := _named_layer_with_art(shell, "B")
	shell._set_active_layer(a)
	LogCapture.start()
	_open_outline_panel(shell, a)
	shell._set_active_layer(b)
	shell._on_lo_cancel()
	var lines := LogCapture.lines("[outline] layer")
	assert_eq(lines.size(), 3)
	assert_true(lines[0].begins_with("[outline] layer open L%d" % a))
	assert_eq(lines[1], "[outline] layer retarget L%d -> L%d" % [a, b])
	assert_eq(lines[2], "[outline] layer cancel")


func test_the_key_is_rebindable_and_the_old_one_stops_working() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._shortcuts.rebind(ShortcutActions.MODE_OUTLINE, PackedInt32Array([KEY_H]))
	shell._unhandled_key_input(_key(KEY_0))
	assert_false(shell._in_outline_mode())
	shell._unhandled_key_input(_key(KEY_H))
	assert_true(shell._in_outline_mode())


func test_shift_zero_still_cycles_the_curve_kind_and_never_enters_outline_mode() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._unhandled_key_input(_key(KEY_0, KEY_MASK_SHIFT))  # dispatches CURVE_CYCLE_KIND, a no-op outside Curve mode
	assert_false(shell._in_outline_mode())
	assert_false(shell._outline_panel.visible)
	assert_false(shell._lo_panel.visible)


# --- the status line: the app's one transient-message channel ---------------------------------------

func test_add_update_remove_and_copy_report_through_the_status_line() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_open_outline_panel(shell, id)
	shell._on_lo_copy_style()
	assert_eq(shell._status._action_result.text, "Layer Outline: style copied from 'robe'")
	shell._on_lo_apply()  # Add Outline
	assert_eq(shell._status._action_result.text, "Layer Outline: added to 'robe' (5 px, 1 shape)")
	_open_outline_panel(shell, id)
	shell._on_lo_apply()  # the draft is the layer's recipe: Update Outline
	assert_eq(shell._status._action_result.text, "Layer Outline: updated 'robe' (5 px, 1 shape)")
	_open_outline_panel(shell, id)
	var v := shell._history.version()
	shell._on_lo_remove()
	assert_eq(shell._history.version(), v + 1)  # one undo step
	assert_eq(shell._status._action_result.text, "Layer Outline: removed from 'robe'")
	assert_false(LayerOutline.has_outline(shell._doc, id))
	assert_false(shell._lo_panel.visible)


func test_a_recolor_reports_through_the_status_line() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._rebuild_layer_outline(id, null)
	var panel := _open_outline_panel(shell, id)
	panel.set_ring_color(0, Color.GREEN)
	shell._refresh_lo_preview(false)
	assert_eq(panel.apply_button().text, "Recolor")
	shell._on_lo_apply()
	assert_eq(shell._status._action_result.text, "Layer Outline: recolored 'robe'")


func test_a_multi_layer_add_names_the_layers_it_skipped() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b: int = shell._doc.layers.add("B")  # nothing to outline
	shell._on_layers_outline_add_requested([a, b] as Array[int])
	var text: String = shell._status._action_result.text
	assert_contains(text, "added to 'robe'")
	assert_contains(text, "Nothing to outline in 'B'")
	assert_true(LayerOutline.has_outline(shell._doc, a))
	assert_false(LayerOutline.has_outline(shell._doc, b))


func test_a_batch_where_every_layer_is_refused_says_why_and_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var b: int = shell._doc.layers.add("B")
	var v := shell._history.version()
	shell._on_layers_outline_add_requested([b] as Array[int])
	assert_eq(shell._status._action_result.text, "Layer Outline: Nothing to outline in 'B'")
	assert_eq(shell._history.version(), v)


func test_a_refused_add_from_the_panel_reports_through_the_status_line_too() -> void:
	var shell := await _mount_shell()
	var id: int = shell._doc.layers.add("robe")
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 1, id, Color.RED)  # a 2 x 2 cell square
	var recipe := OutlineRecipe.new()
	recipe.min_piece_px2 = OutlineRecipe.MAX_MIN_PIECE_PX2  # every piece of art is under it
	shell._rebuild_layer_outline(id, recipe)
	assert_contains(shell._status._action_result.text, "smaller than the minimum piece size")
	assert_false(LayerOutline.has_outline(shell._doc, id))


func test_pasting_a_style_in_the_panel_loads_the_draft_and_leaves_the_document_alone() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var styled := shell._doc.layers.get_layer(a).outline.duplicate()
	styled.join = FaceData.OutlineJoin.BEVEL
	styled.rings[0].color = Color.YELLOW
	shell._rebuild_layer_outline(a, styled)
	_open_outline_panel(shell, a)
	shell._on_lo_copy_style()
	var b := _named_layer_with_art(shell, "B")
	shell._set_active_layer(b)  # the panel follows
	var panel: LayerOutlinePanel = shell._lo_panel
	assert_false(panel.paste_button().disabled)
	assert_false(panel.recipe().equals(styled))
	var v := shell._history.version()
	shell._on_lo_paste_style()
	assert_true(panel.recipe().equals(styled))  # the controls changed ...
	assert_eq(shell._history.version(), v)  # ... the document did not
	assert_false(LayerOutline.has_outline(shell._doc, b))
	shell._on_lo_apply()  # and the main button commits it
	assert_true(shell._doc.layers.get_layer(b).outline.equals(styled))
	assert_true(LayerOutline.has_outline(shell._doc, b))


# --- the Mode bar, docked on top of the canvas --------------------------------------------------
# A strip in the canvas column (user request, 2026-10-04), no longer a floating overlay: it covers no art,
# and a kind switch that shows/hides it changes the canvas host's height.

func test_the_mode_bar_is_docked_above_the_canvas_host() -> void:
	var shell := await _mount_shell()
	var col: Node = shell._canvas_host.get_parent()
	assert_true(shell._mode_bar.get_parent() == col)
	assert_true(col.get_child(0) == shell._mode_bar)
	assert_true(col.get_child(1) == shell._canvas_host)
	assert_true(shell._mode_bar.visible)
	var bar_bottom: float = shell._mode_bar.get_global_rect().end.y
	assert_true(bar_bottom <= shell._canvas_host.get_global_rect().position.y + 0.5)  # it overlays nothing


func test_an_svg_document_hides_the_mode_bar_and_the_host_reclaims_its_row() -> void:
	var shell := await _mount_shell()
	var col: Control = shell._canvas_host.get_parent()
	var bar_h: float = shell._mode_bar.size.y
	assert_gt(bar_h, 0.0)
	assert_eq(shell._canvas_host.size.y + bar_h, col.size.y)  # the strip and the host fill the column
	shell._doc.make_svg()
	shell._apply_document_kind()
	await _await_frames(3)
	assert_false(shell._mode_bar.visible)
	assert_eq(shell._canvas_host.size.y, col.size.y)  # the host took the strip's row
	shell._doc.kind = ""
	shell._apply_document_kind()
	await _await_frames(3)
	assert_true(shell._mode_bar.visible)
	assert_eq(shell._canvas_host.size.y + shell._mode_bar.size.y, col.size.y)


## The framing _refresh_for_document does reads the host's OLD height (containers lay out a frame
## later), so a kind switch that flips the strip must frame the document again once the height landed.
func test_a_kind_switch_that_flips_the_mode_bar_reframes_the_canvas() -> void:
	var shell := await _mount_shell()
	shell._doc.make_svg()
	shell._apply_document_kind()
	await _await_frames(4)
	var framed: Vector2 = shell._canvas._pan
	shell._canvas.frame_default_view(shell._canvas_host.size)
	assert_eq(shell._canvas._pan, framed)  # already framed against the final host height


# --- the bottom ContextDock (CONTEXT_DOCK.md) ---------------------------------------------------
# Every contextual panel lives in ONE dock under the canvas: operation pages over options strips. The
# shell keeps showing a panel by setting its own `visible`; the dock follows and hides itself when idle.

func test_the_dock_sits_under_the_canvas_host_and_is_hidden_while_idle() -> void:
	var shell := await _mount_shell()
	var col: Node = shell._canvas_host.get_parent()
	assert_true(col.get_child(0) == shell._mode_bar)
	assert_true(col.get_child(1) == shell._canvas_host)
	assert_true(col.get_child(2) == shell._context_dock)
	assert_false(shell._context_dock.visible)


func test_every_contextual_panel_is_adopted_by_the_dock() -> void:
	var shell := await _mount_shell()
	var dock: ContextDock = shell._context_dock
	for page: Control in [shell._grid_filter_panel, shell._subtract_panel, shell._simplify_panel, shell._fit_panel,
			shell._target_panel, shell._lo_panel, shell._svg_filter_panel, shell._svg_colors_panel]:
		assert_true(page.get_parent() == dock.page_slot())
	for strip: Control in [shell._dup_scale_panel, shell._curve_kind_panel, shell._gradient_snap_panel,
			shell._chain_angle_panel]:
		assert_true(strip.get_parent() == dock.strip_slot())
	# The angle pickers hug the dock's right end: they are the last strip.
	assert_true(dock.strip_slot().get_child(dock.strip_slot().get_child_count() - 1) == shell._chain_angle_panel)


func test_opening_and_closing_an_op_page_shows_and_hides_the_dock() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	assert_true(shell._simplify_panel.visible)
	assert_true(shell._context_dock.visible)
	assert_true(shell._context_dock.page_open())
	shell._on_simplify_cancelled()
	assert_false(shell._simplify_panel.visible)
	assert_false(shell._context_dock.visible)


## One page at a time still holds: the shell's closers arbitrate, the dock just follows.
func test_only_one_op_page_is_open_in_the_dock_at_a_time() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_grid_filter()
	assert_true(shell._grid_filter_panel.visible)
	shell._open_simplify()
	assert_false(shell._grid_filter_panel.visible)
	assert_true(shell._simplify_panel.visible)
	var open := 0
	for page: Control in shell._context_dock.page_slot().get_children():
		if page.visible:
			open += 1
	assert_eq(open, 1)


func test_a_tool_mode_shows_its_options_strip_and_the_dock() -> void:
	var shell := await _mount_shell()
	shell._on_toolbar(ToolBar.Btn.CURVE)
	assert_true(shell._curve_kind_panel.visible)
	assert_true(shell._context_dock.visible)
	assert_true(shell._context_dock.strips_open())
	assert_false(shell._context_dock.page_open())
	shell._on_toolbar(ToolBar.Btn.FACE)  # a mode with no options leaves the dock empty again
	assert_false(shell._curve_kind_panel.visible)
	assert_false(shell._context_dock.visible)


## Layer Outline open, then Curve mode: the real three-panels-at-once case the dock stacks.
func test_an_op_page_and_an_options_strip_are_open_together() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._open_simplify()
	shell._on_toolbar(ToolBar.Btn.CURVE)
	await _await_frames(3)
	var dock: ContextDock = shell._context_dock
	assert_true(dock.page_open())
	assert_true(dock.strips_open())
	assert_lt(shell._simplify_panel.get_global_rect().position.y, shell._curve_kind_panel.get_global_rect().position.y)
	shell._on_simplify_cancelled()
	assert_true(dock.visible)  # the Curve strip still holds the dock open


## The chain-select row means something only in Edge/Curve mode; the handle-snap row only where a Snap Handle
## Angle checkbox exists (Curve mode, the Gradient tool). Edge mode alone shows just the chain row.
func test_the_angle_pickers_show_only_the_rows_that_mean_something() -> void:
	var shell := await _mount_shell()
	var chain: ChainSelectAnglePanel = shell._chain_angle_panel
	shell._on_toolbar(ToolBar.Btn.EDGE)
	assert_true(chain.visible)
	assert_true(chain.toggle_button().get_parent().visible)
	assert_false(chain.handle_snap_toggle_button().get_parent().visible)
	shell._on_toolbar(ToolBar.Btn.CURVE)
	assert_true(chain.toggle_button().get_parent().visible)
	assert_true(chain.handle_snap_toggle_button().get_parent().visible)
	shell._tools.set_active(ToolController.Id.GRADIENT)
	shell._refresh_tool_ui()
	assert_true(chain.visible)
	assert_false(chain.toggle_button().get_parent().visible)  # no double-click chain-select under Gradient
	assert_true(chain.handle_snap_toggle_button().get_parent().visible)
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_false(chain.visible)


func test_layer_stack_z_moves_a_sub_layer_through_the_stack_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	var top: int = shell._doc.layers.add("Top")
	var sub: int = shell._doc.layers.add_sub_layer(parent)  # [parent, sub, top]: an only child
	shell._on_layer_stack_z(sub, 3)
	assert_eq(shell._doc.layers.order(), [parent, top, sub] as Array[int])
	assert_eq(shell._doc.layers.stack_z(sub), 3)
	shell._undo()
	assert_eq(shell._doc.layers.order(), [parent, sub, top] as Array[int])
	assert_false(shell._history.can_undo())


func test_layer_stack_z_refusal_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	var sub: int = shell._doc.layers.add_sub_layer(parent)  # [parent, sub]
	shell._on_layer_stack_z(sub, 2)     # already there
	shell._on_layer_stack_z(sub, 7)     # out of range
	shell._on_layer_stack_z(parent, 1)  # a top-level layer has no z-index
	assert_false(shell._history.can_undo())


# --- Wrap = Selection: the selection as ONE silhouette ----------------------------------------------------
# The Layer face's Wrap switch: [Layer] the active layer's generated outline, [Selection (N)] the current selection frozen
# as one silhouette that "Create Outline" mints once behind it (nothing is remembered on any layer).

func _select_shapes(shell: EditorShell, fids: Array[int]) -> void:
	shell._on_toolbar(ToolBar.Btn.FACE)
	shell._selection.clear()
	for fid in fids:
		shell._selection.add(SelectionModel.Kind.FACE, fid)


func _two_shapes(shell: EditorShell) -> Array[int]:
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, layer_id, Color.BLUE)
	return [a, b] as Array[int]


## Face mode, `ids` selected, Outline mode on its Layer face, the Wrap switch pressed to Selection: the frozen selection page.
func _open_selection_page(shell: EditorShell, ids: Array[int]) -> void:
	_select_shapes(shell, ids)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._lo_panel.wrap_button(LayerOutlinePanel.Wrap.SELECTION).emit_signal("pressed")


func test_the_layer_face_opens_on_the_layer_and_the_wrap_switch_freezes_the_selection() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_select_shapes(shell, ids)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_false(shell._lo_session.is_selection(), "the Layer face opens on the layer")
	assert_eq(shell._lo_panel.wrap(), LayerOutlinePanel.Wrap.LAYER)
	shell._lo_panel.wrap_button(LayerOutlinePanel.Wrap.SELECTION).emit_signal("pressed")
	assert_true(shell._lo_session.is_selection())
	assert_eq(shell._lo_panel.wrap(), LayerOutlinePanel.Wrap.SELECTION)


func test_the_selection_button_counts_the_shapes_and_the_wrap_buttons_flip_the_page() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_select_shapes(shell, ids)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var page: LayerOutlinePanel = shell._lo_panel
	assert_eq(page.wrap_button(LayerOutlinePanel.Wrap.SELECTION).text, "Selection (2)")
	page.wrap_button(LayerOutlinePanel.Wrap.SELECTION).emit_signal("pressed")
	assert_true(shell._lo_session.is_selection())
	assert_true(page.is_selection_mode())
	assert_eq(page.wrap(), LayerOutlinePanel.Wrap.SELECTION)
	assert_eq(page.apply_button().text, "Create Outline")
	page.wrap_button(LayerOutlinePanel.Wrap.LAYER).emit_signal("pressed")
	assert_false(shell._lo_session.is_selection())
	assert_false(page.is_selection_mode())
	assert_eq(page.wrap(), LayerOutlinePanel.Wrap.LAYER)
	assert_eq(shell._lo_session.layer_id, shell._active_layer)
	shell._selection.clear()
	assert_true(page.wrap_button(LayerOutlinePanel.Wrap.SELECTION).disabled)


## Create keeps the mode: the face comes back on the layer (the selection page was a one-shot).
func test_create_outline_mints_one_silhouette_behind_the_selection_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	LogCapture.start()  # after the mount: booting the shell points the log elsewhere
	var layer_id: int = shell._doc.layers.order()[0]
	var before: int = shell._doc.faces.size()
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	assert_eq(shell._doc.faces.size(), before + 2, "two shapes 16 cells apart: two pieces of silhouette")
	var order := shell._doc.faces.ids_in_layer(layer_id)
	var made: Array[int] = shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_eq(made.size(), 2)
	for fid in made:
		assert_false(shell._doc.faces.get_face(fid).layer_outline, "ordinary shapes, remembered nowhere")
		assert_lt(order.find(fid), order.find(ids[0]), "behind the backmost selected shape")
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_contains(shell._status._action_result.text, "Outline Selection: 2 shapes behind the selection")
	assert_eq(LogCapture.lines("[outline] silhouette").size(), 1)
	assert_true(shell._in_outline_mode())
	assert_true(shell._lo_panel.visible)
	assert_false(shell._lo_session.is_selection(), "back on the layer")
	shell._undo()
	assert_eq(shell._doc.faces.size(), before)


func test_the_selection_page_is_seeded_from_the_sticky_outline_and_remembers_what_create_used() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	shell._ctx.outline_default_width_px = 8.0
	shell._ctx.outline_default_color = Color.GREEN
	_open_selection_page(shell, [ids[0]] as Array[int])
	assert_eq(shell._lo_panel.ring_spin(0).value, 8.0, "seeded from the sticky outline width")
	shell._lo_panel.ring_spin(0).value = 3.0
	shell._on_lo_apply()
	var made: Array[int] = shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_eq(shell._doc.faces.get_face(made[0]).fill, Color.GREEN, "seeded from the sticky outline colour")
	assert_eq(shell._selection_recipe.rings[0].width_px, 3.0, "the page's draft is what the next one starts from")
	assert_false(shell._canvas.has_shape_ghost() and shell._lo_session.is_selection())


func test_the_selection_page_arms_the_ghost() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	assert_true(shell._lo_session.is_selection())
	assert_true(shell._canvas.has_shape_ghost(), "the preview is armed")


func test_the_selection_page_is_frozen_on_its_shapes() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	var src := shell._lo_session.source
	shell._selection.clear()  # the selection changes under the open page ...
	var other: int = shell._doc.layers.add("other")
	shell._set_active_layer(other)  # ... and so does the active layer
	assert_true(shell._lo_session.is_selection())
	assert_true(shell._lo_session.source == src, "the page keeps the shapes it opened on")
	assert_true(shell._lo_panel.visible)


func test_the_selection_page_prunes_dead_shapes_and_falls_back_to_the_layer_when_none_remain() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	TopologyOps.delete_shape(shell._doc, ids[0])
	shell._flush_lo_replan()
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._lo_session.source.face_ids, [ids[1]] as Array[int])
	TopologyOps.delete_shape(shell._doc, ids[1])
	shell._flush_lo_replan()
	assert_true(shell._lo_panel.visible, "the mode keeps its face")
	assert_false(shell._lo_session.is_selection(), "... on the layer again")
	assert_true(shell._in_outline_mode())


func test_a_layer_badge_request_wraps_the_layer_never_the_selection() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	shell._layers.layer_outline_settings_requested.emit(shell._doc.layers.order()[0])
	assert_false(shell._lo_session.is_selection())
	assert_eq(shell._lo_panel.wrap(), LayerOutlinePanel.Wrap.LAYER)


func test_create_outline_refuses_a_selection_on_an_instance_layer_without_an_undo_step() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	shell._doc.layers.get_layer(shell._doc.layers.order()[0]).instance_root = 3
	shell._flush_lo_replan()  # the document changed under the open page: it re-plans
	assert_true(shell._lo_panel.apply_button().disabled)
	var v := shell._history.version()
	shell._on_lo_apply()
	assert_eq(shell._history.version(), v)
	assert_contains(shell._status._action_result.text, "Outline Selection: Instance layers are read-only")
	assert_true(shell._lo_panel.visible, "a refusal leaves the page open")


## Leaving the mode ends the selection page too.
func test_leaving_outline_mode_cancels_the_selection_page() -> void:
	var shell := await _mount_shell()
	var ids := _two_shapes(shell)
	_open_selection_page(shell, ids)
	shell._on_outline_close_requested()
	assert_false(shell._lo_panel.visible)
	assert_false(shell._lo_session.is_open())
	assert_false(shell._canvas.has_shape_ghost())
	assert_false(shell._in_outline_mode())


## Outline mode only selects: the arrow-key nudge and the right-click arrange menu are inert in it.
func test_outline_mode_never_moves_geometry_nor_offers_the_arrange_menu() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	_enter_outline(shell)
	var v := int(shell._doc.faces.get_face(fid).loop[0])
	var before := shell._doc.vertices.get_pos(v)
	shell._nudge(Vector2i(1, 0))
	assert_eq(shell._doc.vertices.get_pos(v), before)
	shell._on_canvas_arrange_menu(Vector2i(4, 4))
	assert_false(shell._arrange_menu.visible)
	shell._on_toolbar(ToolBar.Btn.SHAPE)  # the same selection moves in Shape mode
	shell._nudge(Vector2i(1, 0))
	assert_ne(shell._doc.vertices.get_pos(v), before)


## Outline mode on the Layer scope: picking a layer's art on the canvas makes it the active layer, so the Layer face edits it.
func test_picking_a_layers_art_in_outline_mode_retargets_the_layer_face() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b := _named_layer_with_art(shell, "belt")
	shell._set_active_layer(a)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._lo_session.layer_id, a)
	var comp := TopologyOps.layer_component(shell._doc, b)
	shell._selection.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["faces"]), PackedInt32Array())
	assert_eq(shell._active_layer, b)
	assert_eq(shell._lo_session.layer_id, b)
	assert_true(shell._lo_panel.context_label().text.begins_with("belt"))
	# Art from two layers leaves the active layer alone.
	var comp_a := TopologyOps.layer_component(shell._doc, a)
	shell._selection.select_sets(PackedInt32Array(comp["vertices"] + comp_a["vertices"]), PackedInt32Array(comp["edges"] + comp_a["edges"]),
		PackedInt32Array(comp["faces"] + comp_a["faces"]), PackedInt32Array())
	assert_eq(shell._active_layer, b)


# --- Outline mode: middle-click selects the shape's layer, again climbs to the parent ----------------------

## A top-level layer holding one shape near cell (4,4), with a sub-layer holding one near (20,4). Returns {parent, kid, a, b}.
func _nested_layers_with_art(shell: EditorShell) -> Dictionary:
	var parent: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, parent, Color.RED)
	var kid: int = shell._doc.layers.add_sub_layer(parent, "kid")
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 4), 2, kid, Color.GREEN)
	return {"parent": parent, "kid": kid, "a": a, "b": b}


func _climb_click(shell: EditorShell, cell: Vector2i, at: Vector2 = Vector2(100, 100)) -> void:
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(cell))
	shell._on_canvas_middle_clicked(at, false)


func test_outline_mode_middle_click_selects_the_shapes_layer_then_climbs_to_the_parent_and_stops() -> void:
	var shell := await _mount_shell()
	var s := _nested_layers_with_art(shell)
	_enter_outline(shell)
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.SHAPE)
	var v := shell._history.version()
	_climb_click(shell, Vector2i(20, 4))
	# 1st click: the shape's own layer (the sub-layer), the page flips to its Layer face
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._lo_panel.visible)
	assert_eq(shell._active_layer, s["kid"])
	assert_eq(shell._lo_session.layer_id, s["kid"])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [s["b"]] as Array[int])
	# 2nd click on the same spot: the parent layer with its sub-layers
	_climb_click(shell, Vector2i(20, 4))
	assert_eq(shell._active_layer, s["parent"])
	assert_eq(shell._lo_session.layer_id, s["parent"])
	var faces := shell._selection.of_kind(SelectionModel.Kind.FACE)
	assert_true(faces.has(s["a"]) and faces.has(s["b"]))
	# 3rd: already at the top -- it stays
	_climb_click(shell, Vector2i(20, 4))
	assert_eq(shell._active_layer, s["parent"])
	assert_eq(shell._history.version(), v, "picking costs no undo step and hides nothing")
	assert_false(shell._doc.faces.get_face(s["b"]).hidden)


func test_the_climb_starts_over_when_the_cursor_moves_or_the_selection_changes() -> void:
	var shell := await _mount_shell()
	var s := _nested_layers_with_art(shell)
	_enter_outline(shell)
	_climb_click(shell, Vector2i(20, 4))
	_climb_click(shell, Vector2i(20, 4))
	assert_eq(shell._active_layer, s["parent"])
	_climb_click(shell, Vector2i(4, 4), Vector2(300, 300))  # elsewhere: the parent-level shape's own layer
	assert_eq(shell._active_layer, s["parent"])
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [s["a"]] as Array[int])
	_climb_click(shell, Vector2i(20, 4), Vector2(500, 500))  # a new spot: back to the sub-layer
	assert_eq(shell._active_layer, s["kid"])
	shell._selection.clear()  # any other selection ends the climb
	_climb_click(shell, Vector2i(20, 4), Vector2(500, 500))
	assert_eq(shell._active_layer, s["kid"], "restarted from the shape's layer, not climbed")


func test_alt_middle_click_still_eyedrops_in_outline_mode_and_empty_space_does_nothing() -> void:
	var shell := await _mount_shell()
	var s := _nested_layers_with_art(shell)
	_enter_outline(shell)
	_climb_click(shell, Vector2i(12, 12))  # nothing there
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.SHAPE)
	assert_true(shell._selection.is_empty())
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(Vector2i(4, 4)))
	shell._on_canvas_middle_clicked(Vector2.ZERO, true)  # Alt: the select + eyedrop
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [s["a"]] as Array[int])
	assert_eq(shell._outline_scope, OutlineScopeSwitch.Scope.SHAPE)
