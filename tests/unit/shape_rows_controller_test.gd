extends "res://tests/framework/shell_test_case.gd"
## ShapeRowsController (.claude/docs/LAYERS_PANEL.md, LINES.md): the Layers panel's shape and Line rows -- eye, rename, move to layer, group, duplicate, delete, Close / Open Path, tint, side, parent-name, Copy / Paste Painting.


func test_shape_row_click_keeps_the_live_edit_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._tools.set_edit_mode(EditTool.Mode.EDGE)
	shell._shape_rows.on_select(layer_id, fid)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.EDGE)


## --- Parent-name pattern coordination (ShapeNaming.shape_uses_parent_name) ----------------------

func test_shape_use_parent_name_requested_accepts_when_no_conflict() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(fid, "left")
	shell._shape_rows.on_use_parent_name(fid, true)
	assert_true(shell._doc.faces.get_use_parent_name(fid))


func test_shape_use_parent_name_requested_rejected_when_it_would_collide() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_use_parent_name(a, true)
	shell._doc.faces.set_side(b, "left")
	shell._shape_rows.on_use_parent_name(b, true)
	assert_false(shell._doc.faces.get_use_parent_name(b))


func test_shape_side_requested_rejected_when_candidate_tags_would_collide() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_use_parent_name(a, true)
	shell._doc.faces.set_use_parent_name(b, true)
	shell._shape_rows.on_side_requested(b, "h", "left")
	assert_eq(shell._doc.faces.get_side(b), "")


func test_shape_rename_requested_clears_use_parent_name() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(fid, "left")
	shell._doc.faces.set_use_parent_name(fid, true)
	shell._shape_rows.on_shape_rename(fid, "Custom Name")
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
	shell._shape_rows.on_shape_rename(b, "Wing")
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
	shell._shape_rows.on_shape_rename(b, "Wing")
	assert_eq(shell._doc.faces.get_face(b).name, "Wing")


## The Layers panel's multi-select eye toggle (_on_shape_eye_toggled) routes here when 2+ shapes are
## selected -- must land as ONE undo step for the whole batch, not one per shape.
func test_shape_visibility_batch_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._shape_rows.on_shape_visibility_batch([fid_a, fid_b], false)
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
	shell._shape_rows.on_shape_visibility_batch([fid_a, fid_b], true)  # both already visible
	assert_eq(shell._history.version(), v)


## --- Layers-panel multi-select menu actions: each batch is ONE undo step -----------------------

func test_shapes_delete_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._shape_rows.on_delete([fid_a, fid_b])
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
	shell._shape_rows.on_duplicate([fid_a, fid_b])
	assert_eq(shell._doc.faces.ids().size(), before + 2)
	assert_eq(shell._history.version(), v + 1)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE).size(), 2)


func test_shapes_tint_target_skips_matching_and_pushes_once() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	shell._doc.faces.set_tint_target(fid_b, true)
	var v := shell._history.version()
	shell._shape_rows.on_tint_target([fid_a, fid_b], true)
	assert_true(shell._doc.faces.get_face(fid_a).tint_target)
	assert_eq(shell._history.version(), v + 1)
	shell._shape_rows.on_tint_target([fid_a, fid_b], true)  # both already marked
	assert_eq(shell._history.version(), v + 1)


func test_shapes_paste_painting_paints_every_target_in_one_step() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	shell._shape_rows._painting_clipboard = {"fill": Color.GREEN, "gradient": null, "pattern_recipe": -1}
	var v := shell._history.version()
	shell._shape_rows.on_paste_painting([fid_a, fid_b])
	assert_eq(shell._doc.faces.get_face(fid_a).fill, Color.GREEN)
	assert_eq(shell._doc.faces.get_face(fid_b).fill, Color.GREEN)
	assert_eq(shell._history.version(), v + 1)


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
	shell._shape_rows.on_lines_delete(lines)
	assert_null(shell._doc.lines.get_line(lines[0]))
	assert_null(shell._doc.lines.get_line(lines[1]))
	assert_eq(shell._history.version(), v + 1)


## Renaming a shape silently clears use_parent_name; one undo must restore both.
func test_shape_rename_undo_restores_use_parent_name() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._doc.faces.set_side(fid, "left")
	shell._shape_rows.on_use_parent_name(fid, true)
	assert_true(shell._doc.faces.get_use_parent_name(fid))
	shell._shape_rows.on_shape_rename(fid, "Hand")
	assert_false(shell._doc.faces.get_use_parent_name(fid))
	shell._undo()
	assert_true(shell._doc.faces.get_use_parent_name(fid))


func test_shape_tint_target_and_side_tag_are_undoable() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._shape_rows.on_tint_target([fid], true)
	shell._shape_rows.on_side_requested(fid, "v", "top")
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
	shell._shape_rows.on_use_parent_name(a, true)
	shell._shape_rows.on_use_parent_name(b, true)
	var v := shell._history.version()
	shell._shape_rows.on_side_requested(b, "h", "left")       # would compose the same auto-name as a
	assert_eq(shell._doc.faces.get_side(b), "")
	assert_eq(shell._history.version(), v)


## --- "Move to Layer" (Layers panel shape rows + the canvas arrange menu) -----------------------

func test_shapes_move_to_layer_moves_every_shape_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var target := shell._doc.layers.add("Target")
	var f1 := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	var f2 := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, src, Color.BLUE)
	shell._history.clear()
	shell._shape_rows.on_shapes_move_to_layer([f1, f2], target)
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
	shell._shape_rows.on_shapes_move_to_layer([inst], target)
	assert_eq(shell._doc.faces.get_face(inst).layer, src)  # still on its master's layer
	assert_false(shell._history.can_undo())                # and no dead undo step


## --- "Move to Layer > New Layer" (LayerTargets.NEW_LAYER, resolved by EditorShell._layers_svc.move_target) ----

## The layer is minted INSIDE the move's undo step: one Ctrl+Z puts the shapes back and removes it.
func test_shapes_move_to_new_layer_mints_it_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	var f2 := TopologyOps.add_default_shape(shell._doc, Vector2i(20, 20), 2, src, Color.BLUE)
	shell._history.clear()
	var layers_before: int = shell._doc.layers.count()
	shell._shape_rows.on_shapes_move_to_layer([f1, f2], LayerTargets.NEW_LAYER)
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
	shell._shape_rows.on_shapes_move_to_layer([fid], LayerTargets.NEW_LAYER)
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
	shell._shape_rows.on_shapes_move_to_layer([inst], LayerTargets.NEW_LAYER)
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
	shell._shape_rows.on_shapes_move_to_layer([inst, plain], LayerTargets.NEW_LAYER)
	var created: int = shell._doc.layers.order().back()
	assert_eq(shell._doc.faces.get_face(plain).layer, created)
	assert_eq(shell._doc.faces.get_face(inst).layer, src)


## --- Line row handlers (.claude/docs/LINES.md) -----------------------------------------------


func test_on_line_visibility_set_hides_and_pushes_one_undo_step() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var before := shell._history.can_undo()
	shell._shape_rows.on_line_visibility(lid, false)
	assert_true(shell._doc.lines.get_line(lid).hidden)
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_false(shell._doc.lines.get_line(lid).hidden)


func test_on_line_visibility_set_noop_when_already_matching() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var undo_before := shell._history.can_undo()
	shell._shape_rows.on_line_visibility(lid, true)  # already visible -- must not push an undo step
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
	shell._shape_rows.on_line_visibility_batch([lid1, lid2], false)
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
	shell._shape_rows.on_line_rename(lid, "Fence")
	assert_eq(shell._doc.lines.get_line(lid).name, "Fence")


func test_on_line_delete_requested_removes_the_line_and_prunes_its_vertices() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var v1: int = s["v1"]
	shell._selection.add(SelectionModel.Kind.LINE, lid)
	shell._shape_rows.on_lines_delete([lid])
	assert_null(shell._doc.lines.get_line(lid))
	assert_false(shell._doc.vertices.has(v1))
	assert_false(shell._selection.has(SelectionModel.Kind.LINE, lid))


func test_on_line_move_to_layer_requested_moves_line_and_chain_edges() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var target := shell._doc.layers.add("Target")
	shell._shape_rows.on_line_move_to_layer(lid, target)
	assert_eq(shell._doc.lines.get_line(lid).layer, target)
	for eid in TopologyQueries.line_edge_ids(shell._doc, lid):
		assert_eq(shell._doc.edges.get_edge(eid).layer, target)


func test_on_line_move_to_new_layer_mints_it_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	shell._history.clear()
	shell._shape_rows.on_line_move_to_layer(lid, LayerTargets.NEW_LAYER)
	var created: int = shell._doc.layers.order().back()
	assert_ne(created, s["layer_id"])
	assert_eq(shell._doc.lines.get_line(lid).layer, created)
	for eid in TopologyQueries.line_edge_ids(shell._doc, lid):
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
	shell._shape_rows.on_lines_move_to_layer([lid1, lid2], LayerTargets.NEW_LAYER)
	assert_eq(shell._doc.layers.count(), layers_before + 1)
	var created: int = shell._doc.layers.order().back()
	assert_eq(shell._doc.lines.get_line(lid1).layer, created)
	assert_eq(shell._doc.lines.get_line(lid2).layer, created)
	shell._undo()
	assert_false(shell._doc.layers.has(created))
	assert_false(shell._history.can_undo())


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
	shell._shape_rows.on_line_close(lid)
	assert_null(shell._doc.lines.get_line(lid))
	assert_eq(shell._doc.faces.size(), 1)
	var fid := shell._doc.faces.ids()[0]
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, fid))
	assert_true(shell._history.can_undo())


func test_on_shape_open_path_requested_creates_a_line_and_selects_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, layer_id, Color.RED)
	var eid := TopologyQueries.boundary_edge_ids(shell._doc, fid)[0]
	shell._shape_rows.on_shape_open_path(fid, eid)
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
	shell._shape_rows.on_shape_open_path(quad, doc.edges.find_between(v[0], v[1]))
	assert_not_null(doc.faces.get_face(quad))  # refused -- the edge is shared with the triangle
	assert_eq(doc.lines.count(), 0)
