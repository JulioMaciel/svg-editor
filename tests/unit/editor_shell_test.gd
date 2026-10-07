extends "res://tests/framework/shell_test_case.gd"
## Coordination-logic coverage for EditorShell: toolbar mode switches, Layers-panel row clicks and the
## cross-feature hubs. Each feature controller has its own suite; the mount/isolation setup is
## `shell_test_case.gd`.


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


## --- Layer mode: the canvas right-click layer z-order menu --------------------------------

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


# --- Undo/redo: every persisted document mutation is an undo step ------------
# See .claude/docs/UNDO.md. Before this, the Layers panel's metadata handlers mutated + persisted
# without pushing, so a later Ctrl+Z restored a snapshot predating the edit and silently reverted it
# (and Ctrl+Y threw it away, since only History.push forks the redo stack).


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

const _EMPTY_SVG := '<svg xmlns="http://www.w3.org/2000/svg"></svg>'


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


func test_flip_logs_its_axis_and_counts() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	(s["shell"] as EditorShell)._shape_ops.flip(TopologyOps.FlipDir.HORIZONTAL)
	assert_eq(LogCapture.lines("[flip]"), PackedStringArray(["[flip] axis=HORIZONTAL faces=1 v=4"]))


func test_center_view_logs() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	(s["shell"] as EditorShell)._on_center_view_pressed()
	assert_size(LogCapture.lines("[view] center"), 1)


func test_grid_filter_logs_open_criteria_and_close() -> void:
	var s: Dictionary = await _toolbar_shell(false, true)
	var shell: EditorShell = s["shell"]
	shell._grid_filter.on_toggled(true, Rect2())
	shell._grid_filter.on_toggled(false, Rect2())
	await _await_frames(3)
	assert_eq(LogCapture.lines("[filter]"), PackedStringArray([
		"[filter] any -> 1/1", "[filter] open scope=all faces=1", "[filter] close"]))


func test_subtract_logs_a_refused_apply() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	shell._subtract.on_toggled(true, Rect2())
	shell._subtract.apply()
	var lines := LogCapture.lines("[subtract]")
	assert_size(lines, 2)
	assert_true(lines[0].begins_with("[subtract] open scope=selection faces=1 "), lines[0])
	assert_true(lines[1].begins_with("[subtract] refused: "), lines[1])


func test_simplify_logs_open_over_the_whole_asset_and_cancel() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	var shell: EditorShell = s["shell"]
	shell._simplify.on_toggled(true, Rect2())
	shell._simplify.cancel()
	var lines := LogCapture.lines("[simplify]")
	assert_size(lines, 2)
	assert_true(lines[0].begins_with("[simplify] open scope=all faces=1 strength="), lines[0])
	assert_eq(lines[1], "[simplify] cancel")


func test_fit_logs_open_with_the_current_frame() -> void:
	var s: Dictionary = await _toolbar_shell(false)
	(s["shell"] as EditorShell)._fit.on_toggled(true, Rect2())
	var lines := LogCapture.lines("[fit]")
	assert_size(lines, 1)
	assert_true(lines[0].begins_with("[fit] open frame="), lines[0])


func test_make_shape_logs_its_result_and_inputs_at_verbose() -> void:
	var s: Dictionary = await _toolbar_shell(false, true)
	var shell: EditorShell = s["shell"]
	var loop := shell._doc.faces.get_face(int(s["fid"])).loop
	shell._selection.select_many(SelectionModel.Kind.VERTEX, PackedInt32Array([loop[0], loop[1], loop[2]]))
	shell._shape_ops.make_shape()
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


func test_opening_and_closing_an_op_page_shows_and_hides_the_dock() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	assert_true(shell._simplify.panel.visible)
	assert_true(shell._context_dock.visible)
	assert_true(shell._context_dock.page_open())
	shell._simplify.cancel()
	assert_false(shell._simplify.panel.visible)
	assert_false(shell._context_dock.visible)


## One page at a time still holds: the shell's closers arbitrate, the dock just follows.
func test_only_one_op_page_is_open_in_the_dock_at_a_time() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._grid_filter.open()
	assert_true(shell._grid_filter.panel.visible)
	shell._simplify.open()
	assert_false(shell._grid_filter.panel.visible)
	assert_true(shell._simplify.panel.visible)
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
	shell._simplify.open()
	shell._on_toolbar(ToolBar.Btn.CURVE)
	await _await_frames(3)
	var dock: ContextDock = shell._context_dock
	assert_true(dock.page_open())
	assert_true(dock.strips_open())
	assert_lt(shell._simplify.panel.get_global_rect().position.y, shell._curve_kind_panel.get_global_rect().position.y)
	shell._simplify.cancel()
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


