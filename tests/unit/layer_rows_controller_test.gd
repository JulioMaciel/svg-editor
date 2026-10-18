extends "res://tests/framework/shell_test_case.gd"
## LayerRowsController (.claude/docs/LAYERS_PANEL.md): the Layers panel's layer-row handlers -- eye / lock / solo, opacity and preview-alpha popups, reparent / delete / duplicate, side and name rules, panel selection.


## A Layers-panel row click keeps the live Edit mode (user rule, 2026-09-29) -- see LAYERS_PANEL.md
## "Edit focus ≠ selection".
func test_layer_row_click_keeps_the_live_edit_mode() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._layer_rows.on_select(layer_id)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.VERTEX)


## With no Edit mode live (another tool active, or editing toggled off) a row click still switches
## to the mode matching the row, as before.
func test_layer_row_click_falls_back_to_layer_mode_with_another_tool_active() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._tools.set_active(ToolController.Id.ADD)
	shell._layer_rows.on_select(layer_id)
	assert_eq(shell._tools.active_id(), ToolController.Id.EDIT)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)


func test_force_children_names_requested_accepts_when_no_conflict() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_side(b, "right")
	shell._layer_rows.on_force_children_names_requested(layer_id, true)
	assert_true(shell._doc.layers.get_force_children_names(layer_id))


func test_force_children_names_requested_rejected_when_children_share_tags() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_side(a, "left")
	shell._doc.faces.set_side(b, "left")
	shell._layer_rows.on_force_children_names_requested(layer_id, true)
	assert_false(shell._doc.layers.get_force_children_names(layer_id))


## Same rule for a layer rename: colliding with a sibling that shares the SAME (side, side_v,
## side_r) tuple (most commonly both untagged) auto-suffixes.
func test_layer_rename_dedupes_against_untagged_sibling() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("Other")
	shell._layer_rows.on_rename(a, "Body")
	shell._layer_rows.on_rename(b, "Body")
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
	shell._layer_rows.on_rename(a, "eye")
	shell._layer_rows.on_rename(b, "eye")
	assert_eq(shell._doc.layers.get_layer(b).name, "eye")


## The reported bug, end to end: a geometry edit, then a layer visibility toggle, then undo. The
## toggle must undo BY ITSELF and leave the geometry alone.
func test_undo_after_a_layer_visibility_toggle_reverts_only_the_toggle() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := _shape_in(shell)
	var faces_after_add := shell._doc.faces.size()
	shell._layer_rows.on_visibility(layer_id, false)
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
	shell._layer_rows.on_lock(layer_id, true)
	assert_false(shell._history.can_redo())
	assert_true(shell._doc.layers.get_layer(layer_id).locked)


func test_layer_lock_rename_and_side_tag_are_each_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var orig_name: String = shell._doc.layers.get_layer(layer_id).name
	shell._layer_rows.on_lock(layer_id, true)
	shell._layer_rows.on_rename(layer_id, "Arm")
	shell._layer_rows.on_side_requested(layer_id, "h", "left")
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
	shell._layer_rows.on_visibility(layer_id, false)
	var v := shell._history.version()
	shell._layer_rows.on_visibility(layer_id, false)          # same value again
	shell._layer_rows.on_rename(layer_id, shell._doc.layers.get_layer(layer_id).name)
	shell._layer_rows.on_side_requested(layer_id, "h", "")
	assert_eq(shell._history.version(), v)               # a no-op costs no undo step


## The Layers panel's multi-select eye toggle (_on_layer_eye_toggled) routes here when 2+ layers are
## selected -- must land as ONE undo step for the whole batch, not one per layer.
func test_layer_visibility_batch_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var v := shell._history.version()
	shell._layer_rows.on_visibility_batch([a, b], false)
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
	shell._layer_rows.on_visibility_batch([a, b], true)  # both already visible
	assert_eq(shell._history.version(), v)


## --- Ctrl+click on a Layers-panel eye: solo (VisibilitySolo) ---------------------------------------

func test_visibility_solo_keeps_the_shape_and_hides_the_rest_as_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var b := _far_shape_in(shell)
	var v := shell._history.version()
	shell._layer_rows.on_visibility_solo([], [a], [])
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
	shell._layer_rows.on_visibility_solo([a], [], [])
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
	shell._layer_rows.on_visibility_solo([], [a, b], [])
	assert_false(shell._doc.faces.get_face(a).hidden)
	assert_false(shell._doc.faces.get_face(b).hidden)
	assert_true(shell._doc.faces.get_face(c).hidden)


func test_visibility_solo_keeps_a_line_and_hides_the_shape_beside_it() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	shell._layer_rows.on_visibility_solo([], [], [lid])
	assert_false(shell._doc.lines.get_line(lid).hidden)
	assert_true(shell._doc.faces.get_face(a).hidden)


## Already the only thing showing: nothing changes, so no undo step (and no dirty autosave).
func test_visibility_solo_that_changes_nothing_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var v := shell._history.version()
	shell._layer_rows.on_visibility_solo([], [a], [])
	assert_eq(shell._history.version(), v)
	assert_false(shell._doc.faces.get_face(a).hidden)


func test_visibility_solo_naming_nothing_alive_hides_nothing() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var v := shell._history.version()
	shell._layer_rows.on_visibility_solo([], [9999], [])
	assert_false(shell._doc.faces.get_face(a).hidden)
	assert_eq(shell._history.version(), v)


func test_visibility_solo_logs_one_hide_line() -> void:
	var shell := await _mount_shell()
	var a := _shape_in(shell)
	var b := _far_shape_in(shell)
	LogCapture.start(true)
	shell._layer_rows.on_visibility_solo([], [a], [])
	assert_eq(LogCapture.lines("[hide] solo"),
		PackedStringArray(["[hide] solo keep=1 hid layers=0 shapes=1 lines=0 shown=0"]))
	assert_eq(LogCapture.lines("[hide] keep="), PackedStringArray(["[hide] keep=f%d hid=f%d shown=-" % [a, b]]))


## Right-clicking the eye of a multi-selected row: the popup seeds from the clicked row, every slider
## tick dims ALL targets, and still never touches history.
func test_shape_preview_alpha_applies_to_every_target() -> void:
	var shell := await _mount_shell()
	var fid_a := _shape_in(shell)
	var fid_b := _shape_in(shell)
	var v := shell._history.version()
	shell._layer_rows.on_shape_preview_alpha_requested([fid_a, fid_b], Vector2(10, 10))
	shell._layer_rows.on_preview_alpha_changed(0.4)
	shell._layer_rows._preview_alpha_popup.hide()
	assert_eq(shell._canvas.get_face_preview_alpha(fid_a), 0.4)
	assert_eq(shell._canvas.get_face_preview_alpha(fid_b), 0.4)
	assert_eq(shell._history.version(), v)


func test_layer_preview_alpha_applies_to_every_target() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	shell._layer_rows.on_layer_preview_alpha_requested([b, a], Vector2(10, 10))
	shell._layer_rows.on_preview_alpha_changed(0.6)
	shell._layer_rows._preview_alpha_popup.hide()
	assert_eq(shell._canvas.get_layer_preview_alpha(a), 0.6)
	assert_eq(shell._canvas.get_layer_preview_alpha(b), 0.6)


func test_layers_delete_is_one_undo_step_and_keeps_a_layer() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var c := shell._doc.layers.add("C")
	var v := shell._history.version()
	shell._layer_rows.on_delete([a, b, c])  # would leave no layer -- refused, nothing pushed
	assert_eq(shell._doc.layers.count(), 3)
	assert_eq(shell._history.version(), v)
	shell._layer_rows.on_delete([b, c])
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
	shell._layer_rows.on_opacity_requested([a, b], Vector2.ZERO)
	shell._layer_rows.on_opacity_previewed(0.3)
	shell._layer_rows.on_opacity_previewed(0.4)
	shell._layer_rows.on_opacity_committed(0.4)
	shell._layer_rows._opacity_popup.hide()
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
	shell._layer_rows.on_opacity_requested([a, b], Vector2.ZERO)
	shell._layer_rows.on_opacity_previewed(0.2)
	shell._layer_rows.on_opacity_cancelled()
	shell._layer_rows._opacity_popup.hide()
	assert_eq(shell._doc.layers.get_opacity(a), 1.0)
	assert_eq(shell._doc.layers.get_opacity(b), 0.5)


func test_layers_move_to_parent_pushes_only_when_something_moved() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b := shell._doc.layers.add("B")
	var parent := shell._doc.layers.add("Parent")
	var v := shell._history.version()
	shell._layer_rows.on_move_to_parent([a, b], parent)
	assert_eq(shell._doc.layers.get_layer(a).parent_id, parent)
	assert_eq(shell._doc.layers.get_layer(b).parent_id, parent)
	assert_eq(shell._history.version(), v + 1)
	shell._layer_rows.on_move_to_parent([a, b], parent)  # already there -- refused, no dead step
	assert_eq(shell._history.version(), v + 1)


## "To Root" (-1): the batch's nested layers un-nest in ONE undo step; a top-level layer in it is skipped,
## and a repeat finds nothing to un-nest and pushes nothing.
func test_layers_move_to_root_un_nests_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var sub := shell._doc.layers.add_sub_layer(a, "sub")
	var other := shell._doc.layers.add("Other")
	var v := shell._history.version()
	shell._layer_rows.on_move_to_parent([sub, other], -1)
	assert_eq(shell._doc.layers.get_layer(sub).parent_id, -1)
	assert_eq(shell._history.version(), v + 1)
	shell._layer_rows.on_move_to_parent([sub, other], -1)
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
	shell._layer_rows.on_move_to_parent([b], a)
	assert_eq(shell._doc.layers.get_layer(b).parent_id, a)
	assert_eq(shell._history.version(), v + 1)
	shell._layer_rows.on_move_to_parent([b], a)  # already there
	shell._layer_rows.on_move_to_parent([a], a)  # onto itself
	assert_eq(shell._history.version(), v + 1)
	shell._layer_rows.on_move_to_parent([b], -1)
	assert_eq(shell._doc.layers.get_layer(b).parent_id, -1)
	assert_eq(LogCapture.lines("[layers] moved"), PackedStringArray([
		"[layers] moved 1 layer(s) into L%d" % a, "[layers] moved 1 layer(s) to root"]))


func test_undo_while_the_opacity_popup_is_open_does_not_commit_it() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._ctx.begin_change()
	_shape_in(shell)
	shell._ctx.end_change()
	shell._layer_rows.on_opacity_requested([layer_id], Vector2.ZERO)
	shell._layer_rows.on_opacity_previewed(0.25)
	shell._undo()
	assert_empty(shell._layer_rows._editing_opacity_layer_ids)
	assert_eq(shell._doc.layers.get_opacity(layer_id), 1.0)     # the preview was rolled back
	assert_false(shell._history.can_undo())                     # ...and committed nothing


func test_layer_opacity_drag_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._layer_rows.on_opacity_requested([layer_id], Vector2.ZERO)
	shell._layer_rows.on_opacity_previewed(0.8)
	shell._layer_rows.on_opacity_previewed(0.6)
	shell._layer_rows.on_opacity_previewed(0.4)
	shell._layer_rows.on_opacity_committed(0.4)
	assert_eq(shell._doc.layers.get_opacity(layer_id), 0.4)
	shell._undo()
	assert_eq(shell._doc.layers.get_opacity(layer_id), 1.0)
	assert_false(shell._history.can_undo())


func test_layer_opacity_cancel_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	shell._layer_rows.on_opacity_requested([layer_id], Vector2.ZERO)
	shell._layer_rows.on_opacity_previewed(0.3)
	shell._layer_rows.on_opacity_cancelled()
	assert_eq(shell._doc.layers.get_opacity(layer_id), 1.0)
	assert_false(shell._history.can_undo())


func test_undo_restores_the_active_layer_and_falls_back_when_it_is_gone() -> void:
	var shell := await _mount_shell()
	var first: int = shell._doc.layers.order()[0]
	shell._layer_rows.on_add()
	var added := shell._active_layer
	assert_ne(added, first)
	shell._undo()                                   # undoes the add -- `added` no longer exists
	assert_false(shell._doc.layers.has(added))
	assert_eq(shell._active_layer, first)


## Anything else touching history between two taps breaks the run, so the second nudge can't be
## folded into an undo step that no longer describes the state it started from.
func test_an_edit_between_nudges_starts_a_new_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	var vid := int(shell._doc.faces.get_face(fid).loop[0])
	shell._selection.add(SelectionModel.Kind.VERTEX, vid)
	shell._commands.nudge(Vector2i(1, 0))
	var mid := shell._doc.vertices.get_pos(vid)
	shell._layer_rows.on_rename(shell._doc.layers.order()[0], "Between")
	shell._commands.nudge(Vector2i(1, 0))
	shell._undo()
	assert_eq(shell._doc.vertices.get_pos(vid), mid)  # only the second nudge came back


## panel_selection_changed with a {"line_id"} entry mirrors into the real SelectionModel -- in Shape
## mode the whole Line -- and scopes the edit focus onto its chain (PanelSelection).
func test_panel_selection_changed_with_a_line_id_mirrors_into_selection_and_edit_focus() -> void:
	var shell := await _mount_shell()
	var s := _shell_with_line(shell)
	var lid: int = s["line_id"]
	var v1: int = s["v1"]
	shell._tools.set_edit_mode(EditTool.Mode.SHAPE)
	shell._layer_rows.on_panel_selection_changed([{"line_id": lid}])
	assert_true(shell._selection.has(SelectionModel.Kind.LINE, lid))
	assert_true(shell._selection.has(SelectionModel.Kind.VERTEX, v1))
	assert_true(shell._canvas.scope.is_in_edit_scope(SelectionModel.Kind.VERTEX, v1))


func test_layer_stack_z_moves_a_sub_layer_through_the_stack_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	var top: int = shell._doc.layers.add("Top")
	var sub: int = shell._doc.layers.add_sub_layer(parent)  # [parent, sub, top]: an only child
	shell._layer_rows.on_stack_z(sub, 3)
	assert_eq(shell._doc.layers.order(), [parent, top, sub] as Array[int])
	assert_eq(shell._doc.layers.stack_z(sub), 3)
	shell._undo()
	assert_eq(shell._doc.layers.order(), [parent, sub, top] as Array[int])
	assert_false(shell._history.can_undo())


func test_layer_stack_z_refusal_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	var sub: int = shell._doc.layers.add_sub_layer(parent)  # [parent, sub]
	shell._layer_rows.on_stack_z(sub, 2)     # already there
	shell._layer_rows.on_stack_z(sub, 7)     # out of range
	shell._layer_rows.on_stack_z(parent, 1)  # a top-level layer has no z-index
	assert_false(shell._history.can_undo())


## --- Layer colour tags (the one ColorEditPopup) ---------------------------------------------------

func test_color_tag_commit_tags_every_layer_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b: int = shell._doc.layers.add("Second")
	var before: int = shell._history.version()
	shell._layer_rows.on_color_tag_requested([a, b], Vector2.ZERO)
	shell._layer_rows.on_tag_committed(Color(0.2, 0.4, 0.6))
	assert_eq(shell._doc.layers.get_color_tag(a), Color(0.2, 0.4, 0.6, 1.0))
	assert_eq(shell._doc.layers.get_color_tag(b), Color(0.2, 0.4, 0.6, 1.0))
	assert_eq(shell._history.version(), before + 1)
	shell._layer_rows._color_popup.hide()


func test_color_tag_commit_with_the_same_tag_costs_no_undo_step() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	shell._layer_rows.on_color_tag_requested([a], Vector2.ZERO)
	shell._layer_rows.on_tag_committed(Color(0.2, 0.4, 0.6))
	var before: int = shell._history.version()
	shell._layer_rows.on_color_tag_requested([a], Vector2.ZERO)
	shell._layer_rows.on_tag_committed(Color(0.2, 0.4, 0.6))
	assert_eq(shell._history.version(), before)
	shell._layer_rows._color_popup.hide()


func test_color_tag_clear_drops_the_tag_and_skips_untagged_layers() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	var b: int = shell._doc.layers.add("Second")
	shell._doc.layers.set_color_tag(a, Color.RED)
	var before: int = shell._history.version()
	shell._layer_rows.on_color_tag_cleared([a, b])
	assert_false(shell._doc.layers.has_color_tag(a))
	assert_eq(shell._history.version(), before + 1)
	shell._layer_rows.on_color_tag_cleared([a, b])  # nothing tagged any more
	assert_eq(shell._history.version(), before + 1)


## Undo / document switch disarms a pending tag edit: the popup's late commit must not tag anything.
func test_cancel_live_popups_disarms_a_pending_color_tag_edit() -> void:
	var shell := await _mount_shell()
	var a: int = shell._doc.layers.order()[0]
	shell._layer_rows.on_color_tag_requested([a], Vector2.ZERO)
	shell._cancel_live_sessions()
	shell._layer_rows.on_tag_committed(Color.GREEN)
	assert_false(shell._doc.layers.has_color_tag(a))
