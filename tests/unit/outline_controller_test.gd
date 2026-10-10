extends "res://tests/framework/shell_test_case.gd"
## OutlineController: Outline mode and its page (Shape | Layer faces), the Shape face's live edit, Add / Remove / Expand, the Layer face's draft / ghost / Apply, Wrap = Selection and the middle-click layer climb.


## --- Outline panel: Line targets (.claude/docs/LINES.md) --------------------------------------

func _shell_line_selected(shell: EditorShell) -> Dictionary:
	var s := _shell_with_line(shell)
	shell._selection.add(SelectionModel.Kind.LINE, s["line_id"])
	return s


func test_outline_line_targets_returns_the_selected_line() -> void:
	var shell := await _mount_shell()
	var s := _shell_line_selected(shell)
	assert_eq(shell._outline.shape_face.line_targets(), [s["line_id"]] as Array[int])


func test_on_outline_join_picked_applies_to_both_a_face_and_a_line_target() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	shell._doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var s := _shell_line_selected(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._outline.shape_face.on_join_picked(FaceData.OutlineJoin.ROUND)
	assert_eq(shell._doc.faces.get_face(fid).outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(shell._doc.lines.get_line(s["line_id"]).outline_join, FaceData.OutlineJoin.ROUND)
	assert_eq(shell._ctx.line_default_join, FaceData.OutlineJoin.ROUND)


func test_on_outline_cap_picked_applies_only_to_line_targets() -> void:
	var shell := await _mount_shell()
	var s := _shell_line_selected(shell)
	shell._outline.shape_face.on_cap_picked(LineData.LineCap.SQUARE)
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
	shell._outline.shape_face.panel.visible = true
	shell._outline.shape_face.sync_panel()
	assert_true(shell._outline.shape_face.panel.align_button(FaceData.OutlineAlign.CENTER).disabled)
	assert_true(shell._outline.shape_face.panel.cap_button(LineData.LineCap.BUTT).disabled)


## A pure line selection: ALIGN disables, CAP enables, Remove Outline stays disabled (an unoutlined
## Line is invisible everywhere -- see ShapeOutlineFace.remove's own doc comment).
func test_sync_outline_panel_for_a_pure_line_selection() -> void:
	var shell := await _mount_shell()
	_shell_line_selected(shell)
	shell._outline.shape_face.panel.visible = true
	shell._outline.shape_face.sync_panel()
	assert_true(shell._outline.shape_face.panel.align_button(FaceData.OutlineAlign.CENTER).disabled)
	assert_false(shell._outline.shape_face.panel.cap_button(LineData.LineCap.BUTT).disabled)
	assert_true(shell._outline.shape_face.panel.remove_button().disabled)


## --- Outline alignment: a fresh outline grows OUTSIDE (.claude/docs/SHAPE_OUTLINES.md "Sticky defaults") ---

## Factory default wired end to end: the sticky default boots as OUTSIDE, the panel shows it for a
## shape with no outline yet, and the first width gives that shape a band growing that way.
func test_a_fresh_outline_grows_outside_by_default() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	assert_eq(shell._ctx.outline_default_align, FaceData.OutlineAlign.OUTSIDE)
	_enter_outline(shell)
	assert_eq(shell._outline.shape_face.panel.align(), FaceData.OutlineAlign.OUTSIDE)
	shell._outline.shape_face.on_width_previewed(1.0)
	shell._outline.shape_face.on_width_committed(1.0)
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.OUTSIDE)


## An align pick with only outline-less shapes selected just moves the sticky default (no dead undo
## step); the next fresh outline starts there, and the panel keeps showing what it will be.
func test_picking_an_align_on_an_unoutlined_shape_only_moves_the_sticky_default() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	_enter_outline(shell)
	var undo_before: bool = shell._history.can_undo()
	shell._outline.shape_face.on_align_picked(FaceData.OutlineAlign.INSIDE)
	assert_eq(shell._ctx.outline_default_align, FaceData.OutlineAlign.INSIDE)
	assert_eq(shell._history.can_undo(), undo_before)
	assert_eq(shell._outline.shape_face.panel.align(), FaceData.OutlineAlign.INSIDE)
	shell._outline.shape_face.on_width_previewed(2.0)
	shell._outline.shape_face.on_width_committed(2.0)
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.INSIDE)


## A shape that already has an outline shows (and edits) its OWN alignment, never the default.
func test_picking_an_align_re_aligns_an_outlined_shape_in_one_undo_step() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.faces.set_outline(fid, 1.0, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	assert_eq(shell._outline.shape_face.panel.align(), FaceData.OutlineAlign.CENTER)
	shell._outline.shape_face.on_align_picked(FaceData.OutlineAlign.INSIDE)
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.INSIDE)
	assert_true(shell._history.can_undo())
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).outline_align, FaceData.OutlineAlign.CENTER)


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
	shell._outline.layer_face.rebuild(layer_id, null)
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
	shell._outline.layer_face.rebuild(layer_id, null)
	assert_eq(shell._history.version(), v)
	assert_eq(LayerOutline.primary_of(shell._doc, layer_id), -1)


func test_update_layer_outline_discards_a_hand_edit_in_one_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var vid := int(shell._doc.faces.get_face(primary).loop[0])
	shell._ctx.begin_change()
	shell._doc.vertices.set_pos(vid, Vector2(-20, -20))
	shell._ctx.end_change()
	var v := shell._history.version()
	shell._outline.layer_face.rebuild(layer_id, null)  # "Update Outline": regenerate from the recipe
	assert_eq(shell._history.version(), v + 1)
	var fresh := LayerOutline.primary_of(shell._doc, layer_id)
	for p in FaceBoundarySampler.face_polygon(shell._doc, shell._doc.faces.get_face(fresh)):
		assert_gt(p.x, 0.0)  # the dragged-away corner is gone


# --- the Layer Outline settings panel (.claude/docs/LAYER_OUTLINES.md "The settings panel") ---------

func _open_outline_panel(shell: EditorShell, layer_id: int) -> LayerOutlinePanel:
	shell._outline.layer_face.open(layer_id)
	return shell._outline.layer_face.panel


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
	shell._outline.layer_face.on_cancel()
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
	shell._outline.layer_face.on_apply()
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
	shell._outline.layer_face.rebuild(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var vid := int(shell._doc.faces.get_face(primary).loop[0])
	shell._ctx.begin_change()
	shell._doc.vertices.set_pos(vid, Vector2(-20, -20))  # a hand edit an Update would throw away
	shell._ctx.end_change()
	var panel := _open_outline_panel(shell, layer_id)
	panel.set_ring_color(0, Color.GREEN)
	shell._outline.layer_face.on_panel_changed()
	assert_eq(panel.apply_button().text, "Recolor")
	var v := shell._history.version()
	shell._outline.layer_face.on_apply()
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
	shell._outline.layer_face.rebuild(layer_id, null)
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.apply_button().text, "Update Outline")
	assert_false(panel.apply_button().disabled)
	var old_faces := LayerOutline.outline_faces(shell._doc, layer_id)
	var v := shell._history.version()
	shell._outline.layer_face.on_apply()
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
	assert_false(shell._outline.layer_face.session.is_open())


func test_the_panel_is_one_of_the_mutually_exclusive_top_left_overlays() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._grid_filter.open()
	assert_true(shell._grid_filter.panel.visible)
	var panel := _open_outline_panel(shell, layer_id)
	assert_true(panel.visible)
	assert_false(shell._grid_filter.panel.visible)
	shell._grid_filter.open()  # opening a sibling closes the settings (and its ghost)
	assert_false(panel.visible)
	assert_false(shell._canvas.has_shape_ghost())
	shell._close_op_pages()


func test_undo_closes_the_panel() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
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
	shell._outline.layer_face.on_preview_requested()
	assert_true(shell._canvas.has_shape_ghost())
	shell._outline.layer_face.on_cancel()


func test_the_ring_colour_popup_edits_the_draft_and_a_cancel_puts_it_back() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var panel := _open_outline_panel(shell, layer_id)
	shell._outline.layer_face.on_ring_color_pressed(0, Vector2(10, 10))
	shell._outline.layer_face.on_ring_color_previewed(Color.GREEN)
	assert_eq(panel.recipe().rings[0].color, Color.GREEN)
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings[0].color, OutlineRecipe.DEFAULT_COLOR)  # the draft only
	shell._outline.layer_face.on_ring_color_cancelled()
	assert_eq(panel.recipe().rings[0].color, OutlineRecipe.DEFAULT_COLOR)
	shell._outline.layer_face.on_cancel()


func test_a_refused_apply_keeps_the_panel_open_and_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]  # nothing to outline
	var panel := _open_outline_panel(shell, layer_id)
	var v := shell._history.version()
	shell._outline.layer_face.on_apply()
	assert_true(panel.visible)
	assert_eq(shell._history.version(), v)
	assert_false(panel.report_text().is_empty())
	shell._outline.layer_face.on_cancel()


## "Export as Shape" on an outlined layer with an untouched draft: the shapes on the canvas are released as they are.
func test_export_as_shape_releases_the_existing_outline_as_is_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var vid := int(shell._doc.faces.get_face(primary).loop[0])
	shell._ctx.begin_change()
	shell._doc.vertices.set_pos(vid, Vector2(-20, -20))  # a hand edit an Update would throw away
	shell._ctx.end_change()
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.apply_button().text, "Update Outline")
	assert_false(panel.export_button().disabled)
	var v := shell._history.version()
	shell._outline.layer_face.on_export()
	assert_eq(shell._history.version(), v + 1)
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_true(shell._doc.faces.has(primary))  # the very same shape, now a plain one
	assert_eq(shell._doc.vertices.get_pos(vid), Vector2(-20, -20))  # exported as it was, not regenerated
	assert_true(shell._selection.of_kind(SelectionModel.Kind.FACE).has(primary))
	shell._undo()
	assert_eq(LayerOutline.primary_of(shell._doc, layer_id), primary)


## A colour-only draft recolours first (hand edits survive), then releases.
func test_export_as_shape_with_a_colour_only_draft_recolours_then_releases() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	var panel := _open_outline_panel(shell, layer_id)
	panel.set_ring_color(0, Color.GREEN)
	shell._outline.layer_face.on_panel_changed()
	assert_eq(panel.apply_button().text, "Recolor")
	var v := shell._history.version()
	shell._outline.layer_face.on_export()
	assert_eq(shell._history.version(), v + 1)
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_eq(shell._doc.faces.get_face(primary).fill, Color.GREEN)
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings[0].color, Color.GREEN)


## No outline yet (or a geometry change): the draft is generated, then released -- one undo step takes both back.
func test_export_as_shape_on_a_layer_without_an_outline_generates_then_releases_it() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	var art_only := shell._doc.faces.ids_in_layer(layer_id).size()
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.apply_button().text, "Add Outline")
	panel.ring_spin(0).value = 3.0
	var v := shell._history.version()
	shell._outline.layer_face.on_export()
	assert_eq(shell._history.version(), v + 1)
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))  # plain shapes: the layer has no outline
	assert_gt(shell._doc.faces.ids_in_layer(layer_id).size(), art_only)  # ... but the rim is there
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings[0].width_px, 3.0)
	shell._undo()
	assert_eq(shell._doc.faces.ids_in_layer(layer_id).size(), art_only)


## Regression (user report, 2026-10-08): Remove re-opened the face on the layer with the ghost of "Add Outline" already
## drawn, so the outline looked as if it had not gone. The face now stays ghost-free until a control moves or Preview.
func test_remove_outline_leaves_no_ghost_until_a_control_moves_or_preview_is_pressed() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var face := shell._outline.layer_face
	var panel := face.panel
	assert_true(panel.visible)
	face.on_remove()
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_true(panel.visible, "the face re-opens on the layer")
	assert_false(shell._canvas.has_shape_ghost())
	assert_true(panel.preview_button().visible)
	assert_eq(panel.apply_button().text, "Add Outline")
	assert_false(panel.apply_button().disabled)
	face.flush_replan()  # the model change under the page re-plans: still no ghost
	assert_false(shell._canvas.has_shape_ghost())
	face.on_preview_requested()
	assert_true(shell._canvas.has_shape_ghost())
	var v := shell._history.version()
	face.on_remove()  # nothing left to remove: no dead undo step, the page stays
	assert_eq(shell._history.version(), v)
	assert_true(panel.visible)


func test_a_control_move_after_remove_previews_again() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var face := shell._outline.layer_face
	face.on_remove()
	assert_false(shell._canvas.has_shape_ghost())
	face.on_panel_changed()  # a control moved
	assert_true(shell._canvas.has_shape_ghost())


func test_export_as_shape_leaves_no_ghost_over_the_released_rim() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var layer_id: int = shell._doc.layers.order()[0]
	shell._outline.layer_face.rebuild(layer_id, null)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._outline.layer_face.on_export()
	assert_true(shell._outline.layer_face.panel.visible)
	assert_false(shell._canvas.has_shape_ghost())


func test_export_as_shape_with_nothing_to_wrap_pushes_no_undo_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	var panel := _open_outline_panel(shell, layer_id)  # an empty layer
	assert_true(panel.export_button().disabled)
	var v := shell._history.version()
	shell._outline.layer_face.on_export()
	assert_eq(shell._history.version(), v)
	assert_true(shell._outline.layer_face.session.is_open())  # the page stays


func test_the_layers_remove_item_is_one_undo_step_and_keeps_the_recipe() -> void:
	var shell := await _mount_shell()
	var layer_id := _two_pieces_in(shell)
	var draft := shell._doc.layers.get_layer(layer_id).outline.duplicate()
	draft.rings.append(OutlineRecipe.Ring.new(2.0, Color.BLUE))
	shell._outline.layer_face.rebuild(layer_id, draft)
	assert_true(LayerOutline.has_outline(shell._doc, layer_id))
	var v := shell._history.version()
	shell._outline.layer_face.on_layer_remove_requested(layer_id)
	assert_eq(shell._history.version(), v + 1)
	assert_false(LayerOutline.has_outline(shell._doc, layer_id))
	assert_eq(shell._doc.layers.get_layer(layer_id).outline.rings.size(), 2)  # the recipe stays
	shell._outline.layer_face.on_layer_remove_requested(layer_id)  # nothing left: no dead undo step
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
	shell._outline.layer_face.rebuild(a, draft)
	shell._outline.layer_face.on_layers_paste_requested([b] as Array[int])  # nothing copied yet: nothing happens
	assert_false(LayerOutline.has_outline(shell._doc, b))
	_open_outline_panel(shell, a)
	shell._outline.layer_face.on_copy_style()  # the panel's Copy style copies what its controls show
	shell._outline.layer_face.on_cancel()
	assert_true(shell._layers.has_outline_style_clipboard)
	var v := shell._history.version()
	shell._outline.layer_face.on_layers_paste_requested([b] as Array[int])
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
	shell._outline.layer_face.on_shape_excluded_requested(skipped, true)
	assert_eq(shell._history.version(), v + 1)
	assert_true(shell._doc.faces.get_face(skipped).layer_outline_excluded)
	shell._outline.layer_face.on_shape_excluded_requested(skipped, true)  # already excluded: no dead step
	assert_eq(shell._history.version(), v + 1)
	shell._outline.layer_face.rebuild(layer_id, null)
	assert_eq(LayerOutline.primaries_of(shell._doc, layer_id).size(), 1)  # only `kept` is wrapped
	shell._outline.layer_face.on_shapes_excluded([skipped], false)
	assert_false(shell._doc.faces.get_face(skipped).layer_outline_excluded)
	assert_false(shell._doc.faces.get_face(kept).layer_outline_excluded)
	shell._outline.layer_face.rebuild(layer_id, null)
	assert_eq(LayerOutline.primaries_of(shell._doc, layer_id).size(), 2)


func test_include_all_in_the_panel_clears_every_exclusion_in_one_step() -> void:
	var shell := await _mount_shell()
	var layer_id: int = shell._doc.layers.order()[0]
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, layer_id, Color.RED)
	var a := TopologyOps.add_default_shape(shell._doc, Vector2i(14, 4), 2, layer_id, Color.RED)
	var b := TopologyOps.add_default_shape(shell._doc, Vector2i(24, 4), 2, layer_id, Color.RED)
	shell._outline.layer_face.on_shapes_excluded([a, b], true)
	var panel := _open_outline_panel(shell, layer_id)
	assert_eq(panel.excluded_text(), "2 shapes excluded")
	var v := shell._history.version()
	shell._outline.layer_face.on_clear_exclusions()
	assert_eq(shell._history.version(), v + 1)
	assert_false(shell._doc.faces.get_face(a).layer_outline_excluded)
	assert_false(shell._doc.faces.get_face(b).layer_outline_excluded)
	shell._outline.layer_face.on_cancel()


## Separate pieces of art get one outline shape each: deleting one of them removes that shape only.
func test_deleting_one_outline_shape_removes_that_shape_only() -> void:
	var shell := await _mount_shell()
	var layer_id := _two_pieces_in(shell)
	shell._outline.layer_face.rebuild(layer_id, null)
	var primaries := LayerOutline.primaries_of(shell._doc, layer_id)
	assert_eq(primaries.size(), 2)
	shell._shape_rows.on_delete([primaries[0]])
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


func test_duplicating_a_holed_outline_copies_its_hole_ring() -> void:
	var shell := await _mount_shell()
	var layer_id := _frame_in(shell)
	shell._outline.layer_face.rebuild(layer_id, null)
	var primary := LayerOutline.primary_of(shell._doc, layer_id)
	assert_eq(shell._doc.faces.get_face(primary).holes.size(), 1)
	var faces_before := shell._doc.faces.ids().size()
	shell._shape_rows.on_duplicate([primary])
	assert_eq(shell._doc.faces.ids().size(), faces_before + 1)
	var copies := 0
	for fid in shell._doc.faces.ids():
		var f := shell._doc.faces.get_face(fid)
		if f.holes.size() == 1 and fid != primary:
			copies += 1
			assert_false(f.holes[0].has(shell._doc.faces.get_face(primary).holes[0][0]), "the copy has its own hole vertices")
	assert_eq(copies, 1)


func test_outline_logs_open_and_a_width_commit() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	_enter_outline(shell)
	shell._outline.shape_face.on_width_committed(0.5)
	assert_eq(LogCapture.lines("[outline]"), PackedStringArray([
		"[outline] open faces=1 lines=0", "[outline] width=0.5 faces=1 lines=0"]))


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
	assert_false(shell._outline.shape_face.panel.add_button().disabled)
	var v: int = shell._history.version()
	shell._outline.shape_face.panel.add_button().emit_signal("pressed")
	assert_eq(shell._history.version(), v + 1, "exactly one undo step")
	var f := shell._doc.faces.get_face(fid)
	assert_eq([f.outline_width, f.outline_color, f.outline_align, f.outline_join],
		[2.0, Color.GREEN, FaceData.OutlineAlign.INSIDE, FaceData.OutlineJoin.ROUND])
	assert_eq(LogCapture.lines("[outline] add"), PackedStringArray(["[outline] add faces=1 lines=0"]))
	assert_true(shell._outline.shape_face.panel.add_button().disabled)  # nothing left to add
	shell._outline.shape_face.add()
	assert_eq(shell._history.version(), v + 1)
	shell._undo()
	assert_false(shell._doc.faces.get_face(fid).has_outline())


## A stored sticky width of 0 (the old focus-out bug wrote one) must not give an invisible outline.
func test_add_outline_falls_back_to_the_factory_width_when_the_sticky_width_is_zero() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	shell._ctx.outline_default_width_px = 0.0
	_enter_outline(shell)
	shell._outline.shape_face.add()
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
	assert_eq(shell._outline.shape_face.panel.width_spinbox().value, 5.0, "the panel shows the sticky pixels")
	shell._outline.shape_face.add()
	assert_eq(shell._doc.faces.get_face(fid).outline_width, 5.0 / 16.0)
	shell._undo()
	shell._doc.px_per_cell = 8
	shell._outline.shape_face.add()
	assert_eq(shell._doc.faces.get_face(fid).outline_width, 5.0 / 8.0)


## The spin shows the stored width in pixels, and follows a px-per-cell change (Settings) at once.
func test_the_width_spin_shows_pixels_and_follows_px_per_cell() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	shell._doc.px_per_cell = 16
	shell._doc.faces.set_outline(fid, 0.5, Color.BLUE, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	_enter_outline(shell)
	shell._outline.shape_face.resync_edit()
	shell._outline.shape_face.sync_panel()
	assert_eq(shell._outline.shape_face.panel.width_spinbox().value, 8.0)
	shell._on_px_per_cell_changed(32)
	assert_eq(shell._outline.shape_face.panel.width_spinbox().value, 16.0, "the same 0.5 cells, now 32 px a cell")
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
	shell._outline.shape_face.on_shape_outline_requested(fid, true)
	assert_eq(shell._history.version(), v + 1)
	assert_true(shell._doc.faces.get_face(fid).has_outline())
	assert_true(shell._doc.faces.get_face(part).has_outline())
	assert_eq(shell._doc.faces.get_face(fid).outline_width, shell._doc.faces.get_face(part).outline_width)
	shell._outline.shape_face.on_shape_outline_requested(fid, true)  # already outlined: refused
	assert_eq(shell._history.version(), v + 1)
	shell._outline.shape_face.on_shape_outline_requested(fid, false)
	assert_eq(shell._history.version(), v + 2)
	assert_false(shell._doc.faces.get_face(fid).has_outline())
	assert_false(shell._doc.faces.get_face(part).has_outline())
	shell._outline.shape_face.on_shape_outline_requested(fid, false)  # nothing to remove: refused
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
	shell._outline.shape_face.resync_edit()
	shell._outline.shape_face.sync_panel()
	assert_false(shell._outline.shape_face.panel.expand_button().disabled)
	var faces_before: int = shell._doc.faces.size()
	var v: int = shell._history.version()
	shell._outline.shape_face.panel.expand_button().emit_signal("pressed")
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
	shell._outline.shape_face.resync_edit()
	shell._outline.shape_face.sync_panel()
	assert_true(shell._outline.shape_face.panel.expand_button().disabled)
	assert_contains(shell._outline.shape_face.panel.expand_button().tooltip_text, "Outside")
	var v: int = shell._history.version()
	shell._outline.shape_face.expand()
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
	shell._outline.shape_face.expand()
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
	shell._outline.shape_face.on_shape_outline_requested(inst_fid, true)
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
	shell._outline.shape_face.on_width_committed(3.0)  # untouched spin: no preview ran
	assert_eq(shell._ctx.outline_default_width_px, ppc)
	shell._outline.shape_face.on_width_previewed(0.0)
	shell._outline.shape_face.on_width_committed(0.0)  # switched off: never the sticky width
	assert_eq(shell._ctx.outline_default_width_px, ppc)
	shell._selection.clear()
	shell._outline.shape_face.resync_edit()
	shell._outline.shape_face.on_width_committed(4.0)  # nothing selected: the panel is a default-picker (4 cells = 4 * ppc px)
	assert_eq(shell._ctx.outline_default_width_px, 4.0 * ppc)
	assert_eq(shell._ctx.line_default_width_px, 4.0 * ppc, "a Line starts as wide")


func test_a_document_kind_switch_closes_the_outline_section() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	_enter_outline(shell)
	assert_true(shell._outline.shape_face.panel.visible)
	shell._doc.kind = "svg"
	shell._apply_document_kind()
	assert_false(shell._outline.shape_face.panel.visible)


# --- Outline mode: a select-only Edit mode whose page is ONE page of the dock, two faces (Shape | Layer) -------------
# (.claude/docs/OUTLINE.md) The Mode bar's Outline button (key 0) enters the mode; the page is open exactly while it is
# active; the page's Shape | Layer switch is the mode's pick unit (whole shapes | whole layers). Every other Edit mode and
# every other op page closes it. An empty layer is explained, never silently refused.

func _named_layer_with_art(shell: EditorShell, layer_name: String) -> int:
	var id: int = shell._doc.layers.add(layer_name)
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, id, Color.RED)
	return id



func test_both_faces_live_in_the_dock_with_one_title_and_one_height() -> void:
	var shell := await _mount_shell()
	var slot: Node = shell._context_dock.page_slot()
	assert_true(shell._outline.shape_face.panel.get_parent() == slot)
	assert_true(shell._outline.layer_face.panel.get_parent() == slot)
	assert_eq(shell._outline.shape_face.panel.title_label().text, "Outline")
	assert_eq(shell._outline.layer_face.panel.title_label().text, "Outline")
	assert_eq(shell._outline.shape_face.panel.body_height(), shell._outline.layer_face.panel.body_height())


func test_the_mode_button_enters_outline_mode_and_opens_the_page_in_the_dock() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._context_dock.visible)
	shell._on_toolbar(ToolBar.Btn.OUTLINE)
	assert_true(shell._outline.in_mode())
	assert_eq(shell._tools.ui_edit_mode(), EditTool.Mode.OUTLINE)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE, "it picks whole shapes until the switch says layers")
	assert_true(shell._outline.shape_face.panel.visible)
	assert_true(shell._context_dock.page_open())
	assert_true(shell._mode_bar.button_for(ToolBar.Btn.OUTLINE).button_pressed)
	shell._on_toolbar(ToolBar.Btn.OUTLINE)  # a second press turns editing off, like every mode button
	assert_false(shell._outline.in_mode())
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._context_dock.visible)


func test_key_zero_enters_and_leaves_outline_mode() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._unhandled_key_input(_key(KEY_0))
	assert_true(shell._outline.in_mode())
	assert_true(shell._outline.shape_face.panel.visible)
	shell._unhandled_key_input(_key(KEY_0))
	assert_false(shell._outline.in_mode())
	assert_false(shell._outline.shape_face.panel.visible)


func test_another_edit_mode_closes_the_page() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	assert_true(shell._outline.shape_face.panel.visible)
	shell._on_toolbar(ToolBar.Btn.FACE)
	assert_false(shell._outline.in_mode())
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.layer_face.panel.visible)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._outline.layer_face.panel.visible)
	shell._on_toolbar(ToolBar.Btn.VERTEX)
	assert_false(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.layer_face.session.is_open())
	assert_false(shell._canvas.has_shape_ghost())


func test_the_switch_is_the_modes_pick_unit() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_false(shell._tools.edit_tool().outline_layers)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_true(shell._tools.edit_tool().outline_layers)
	assert_true(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.shape_face.panel.visible)
	assert_true(shell._outline.in_mode())
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_true(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.layer_face.panel.visible)


func test_both_switches_always_agree_on_the_scope() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._outline.shape_face.panel.scope_switch().scope(), OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._outline.layer_face.panel.scope_switch().scope(), OutlineScopeSwitch.Scope.LAYER)
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._outline.shape_face.panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._outline.layer_face.panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)


## The page's X ends the mode (back to Shape mode); the scope the user chose is kept for the next time.
func test_closing_the_page_leaves_the_mode_and_the_scope_is_remembered() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._outline.on_close_requested()
	assert_false(shell._outline.in_mode())
	assert_eq(shell._tools.ui_edit_mode(), EditTool.Mode.SHAPE)
	assert_false(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.shape_face.panel.visible)
	_enter_outline(shell)
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._outline.layer_face.panel.visible)


## A document swap deactivates every tool (`_refresh_for_document`), Outline mode included: its pages close and the next entry
## starts on the Shape face again.
func test_a_document_swap_ends_the_mode_and_the_next_entry_starts_on_the_shape_face() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._adopt_document(AssetDocument.new(), "other_asset")
	assert_false(shell._outline.in_mode())
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.SHAPE)
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.layer_face.panel.visible)
	assert_false(shell._tools.edit_tool().outline_layers)
	_enter_outline(shell)
	assert_true(shell._outline.shape_face.panel.visible)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.SHAPE)
	assert_eq(shell._outline.shape_face.panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)
	assert_eq(shell._outline.layer_face.panel.scope_switch().scope(), OutlineScopeSwitch.Scope.SHAPE)


func test_an_svg_document_has_no_outline_mode() -> void:
	var shell := await _mount_shell()
	_enter_outline(shell)
	shell._doc.make_svg()
	shell._apply_document_kind()
	assert_false(shell._outline.in_mode())
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.layer_face.panel.visible)


# --- exclusivity with the other op pages ---------------------------------------------------------------------

func test_another_op_page_ends_outline_mode_on_either_face_and_outline_mode_closes_the_others() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	_enter_outline(shell)
	shell._grid_filter.open()
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.in_mode(), "the page is gone, so is the mode")
	assert_ne(shell._tools.ui_edit_mode(), EditTool.Mode.OUTLINE)
	assert_true(shell._grid_filter.panel.visible)
	_enter_outline(shell)
	assert_false(shell._grid_filter.panel.visible, "entering Outline mode closes the other page")
	assert_true(shell._outline.shape_face.panel.visible)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._outline.layer_face.panel.visible)
	shell._grid_filter.open()
	assert_false(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.layer_face.session.is_open())
	assert_false(shell._canvas.has_shape_ghost())
	assert_false(shell._outline.in_mode())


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
	var p: ShapeOutlinePanel = shell._outline.shape_face.panel
	assert_false(p.is_editable(), "a shape without an outline")
	assert_true(p.swatch_button().disabled)
	assert_false(p.width_spinbox().editable)
	assert_true(p.join_button(FaceData.OutlineJoin.ROUND).disabled)
	assert_false(p.add_button().disabled, "Add Outline is how an outline starts")
	shell._selection.clear()
	shell._outline.shape_face.sync_panel()
	assert_false(p.is_editable(), "nothing selected")
	assert_true(p.add_button().disabled)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._outline.shape_face.add()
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
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._outline.layer_face.session.layer_id, id)
	assert_true(shell._canvas.has_shape_ghost())
	_flip_outline(shell, OutlineScopeSwitch.Scope.SHAPE)
	assert_false(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.layer_face.session.is_open())
	assert_false(shell._canvas.has_shape_ghost())
	assert_true(shell._outline.shape_face.panel.visible)
	assert_true(shell._outline.in_mode())


func test_the_layer_face_names_the_active_layer_and_offers_to_add() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var page: LayerOutlinePanel = shell._outline.layer_face.panel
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
	shell._outline.layer_face.on_apply()
	assert_eq(shell._history.version(), v + 1)
	assert_true(LayerOutline.has_outline(shell._doc, id))
	assert_true(shell._outline.in_mode())
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._outline.layer_face.session.layer_id, id)
	assert_eq(shell._outline.layer_face.panel.apply_button().text, "Update Outline")


## Cancel reverts the draft to the layer's recipe and keeps the mode; Esc does the same only while there is something to
## revert, then falls through the usual cascade.
func test_cancel_and_escape_revert_the_draft_but_never_leave_the_mode() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._outline.layer_face.panel.ring_spin(0).value = 9.0
	shell._outline.layer_face.on_cancel()
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._outline.layer_face.panel.recipe().rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)
	shell._outline.layer_face.panel.ring_spin(0).value = 9.0
	shell._on_escape()  # something to revert: Esc reverts it
	assert_eq(shell._outline.layer_face.panel.recipe().rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)
	assert_true(shell._outline.layer_face.panel.visible)
	shell._selection.select_only(SelectionModel.Kind.FACE, shell._doc.faces.ids_in_layer(id)[0])
	shell._on_escape()  # nothing to revert: the next rung of the cascade (deselect)
	assert_true(shell._selection.is_empty())
	assert_true(shell._outline.in_mode())
	assert_true(shell._outline.layer_face.panel.visible)


func test_the_shape_face_is_left_alone_by_escape() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	_enter_outline(shell)
	shell._on_escape()  # deselects
	assert_true(shell._selection.is_empty())
	assert_true(shell._outline.shape_face.panel.visible)
	assert_true(shell._outline.in_mode())


func test_remove_re_opens_the_face_fresh() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._outline.layer_face.on_apply()
	assert_true(LayerOutline.has_outline(shell._doc, id))
	shell._outline.layer_face.on_remove()
	assert_false(LayerOutline.has_outline(shell._doc, id))
	assert_true(shell._outline.in_mode())
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._outline.layer_face.panel.apply_button().text, "Add Outline")


func test_an_undo_with_the_layer_face_open_re_opens_it() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	shell._outline.layer_face.on_apply()
	shell._undo()
	await _await_frames(2)  # the re-open is deferred past the history entry
	assert_false(LayerOutline.has_outline(shell._doc, id))
	assert_true(shell._outline.layer_face.panel.visible)
	assert_eq(shell._outline.layer_face.panel.apply_button().text, "Add Outline")


func test_an_empty_layer_is_explained_on_the_face_and_add_is_off() -> void:
	var shell := await _mount_shell()
	var parent: int = shell._doc.layers.order()[0]
	shell._doc.layers.get_layer(parent).name = "robe"
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, parent, Color.RED)
	var kid: int = shell._doc.layers.add_sub_layer(parent, "Layer 6")
	shell._set_active_layer(kid)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	var page: LayerOutlinePanel = shell._outline.layer_face.panel
	assert_true(page.apply_button().disabled)
	assert_contains(page.report_text(), "'Layer 6' has no shapes or Lines yet")
	assert_contains(page.report_text(), "Its parent 'robe' has 1 shape")
	var v := shell._history.version()
	shell._outline.layer_face.on_apply()  # through a seam: the refusal reaches the status line and pushes nothing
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
	assert_eq(shell._outline.layer_face.session.layer_id, a)
	assert_eq(page.recipe().rings[0].width_px, OutlineRecipe.DEFAULT_WIDTH_PX)  # ... is dropped, like Cancel
	assert_false(page.apply_button().disabled)
	assert_eq(page.scope_text(), "Wraps 1 shape · robe")
	assert_true(shell._canvas.has_shape_ghost())
	shell._set_active_layer(b)  # and back: the ghost goes, the reason shows
	assert_false(shell._canvas.has_shape_ghost())
	assert_true(page.apply_button().disabled)
	shell._outline.layer_face.on_cancel()


func test_a_layer_row_click_retargets_the_open_page() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b: int = shell._doc.layers.add("B")
	shell._set_active_layer(b)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._outline.layer_face.session.layer_id, b)
	shell._layer_rows.on_select(a)  # the Layers panel's own row-click handler
	assert_eq(shell._outline.layer_face.session.layer_id, a)
	assert_eq(shell._active_layer, a)
	shell._outline.layer_face.on_cancel()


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
	shell._outline.layer_face.on_apply()  # through a seam: still nothing, and nothing pushed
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
	shell._outline.layer_face.on_cancel()


# --- the layer row's badge and menu --------------------------------------------------------------------------

func test_the_badge_enters_outline_mode_on_the_layer_face_for_that_layer() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b := _named_layer_with_art(shell, "B")
	shell._set_active_layer(b)
	shell._layers.layer_outline_settings_requested.emit(a)
	assert_true(shell._outline.in_mode())
	assert_true(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.shape_face.panel.visible)
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_eq(shell._active_layer, a)
	assert_eq(shell._outline.layer_face.session.layer_id, a)


func test_a_badge_click_in_outline_mode_on_the_shape_face_flips_to_the_layer_face() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	_enter_outline(shell)
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.SHAPE)
	shell._layers.layer_outline_settings_requested.emit(a)
	assert_eq(shell._outline.scope, OutlineScopeSwitch.Scope.LAYER)
	assert_true(shell._outline.layer_face.panel.visible)
	assert_false(shell._outline.shape_face.panel.visible)
	assert_eq(shell._outline.layer_face.session.layer_id, a)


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
	assert_false(shell._outline.in_mode())
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.layer_face.panel.visible)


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
	shell._outline.layer_face.on_cancel()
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
	assert_false(shell._outline.in_mode())
	shell._unhandled_key_input(_key(KEY_H))
	assert_true(shell._outline.in_mode())


func test_shift_zero_still_cycles_the_curve_kind_and_never_enters_outline_mode() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._unhandled_key_input(_key(KEY_0, KEY_MASK_SHIFT))  # dispatches CURVE_CYCLE_KIND, a no-op outside Curve mode
	assert_false(shell._outline.in_mode())
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.layer_face.panel.visible)


# --- the status line: the app's one transient-message channel ---------------------------------------

func test_add_update_remove_and_copy_report_through_the_status_line() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._set_active_layer(id)
	_open_outline_panel(shell, id)
	shell._outline.layer_face.on_copy_style()
	assert_eq(shell._status._action_result.text, "Layer Outline: style copied from 'robe'")
	shell._outline.layer_face.on_apply()  # Add Outline
	assert_eq(shell._status._action_result.text, "Layer Outline: added to 'robe' (5 px, 1 shape)")
	_open_outline_panel(shell, id)
	shell._outline.layer_face.on_apply()  # the draft is the layer's recipe: Update Outline
	assert_eq(shell._status._action_result.text, "Layer Outline: updated 'robe' (5 px, 1 shape)")
	_open_outline_panel(shell, id)
	var v := shell._history.version()
	shell._outline.layer_face.on_remove()
	assert_eq(shell._history.version(), v + 1)  # one undo step
	assert_eq(shell._status._action_result.text, "Layer Outline: removed from 'robe'")
	assert_false(LayerOutline.has_outline(shell._doc, id))
	assert_false(shell._outline.layer_face.panel.visible)


func test_a_recolor_reports_through_the_status_line() -> void:
	var shell := await _mount_shell()
	var id := _named_layer_with_art(shell, "robe")
	shell._outline.layer_face.rebuild(id, null)
	var panel := _open_outline_panel(shell, id)
	panel.set_ring_color(0, Color.GREEN)
	shell._outline.layer_face.refresh_preview(false)
	assert_eq(panel.apply_button().text, "Recolor")
	shell._outline.layer_face.on_apply()
	assert_eq(shell._status._action_result.text, "Layer Outline: recolored 'robe'")


func test_a_multi_layer_add_names_the_layers_it_skipped() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b: int = shell._doc.layers.add("B")  # nothing to outline
	shell._outline.layer_face.on_layers_add_requested([a, b] as Array[int])
	var text: String = shell._status._action_result.text
	assert_contains(text, "added to 'robe'")
	assert_contains(text, "Nothing to outline in 'B'")
	assert_true(LayerOutline.has_outline(shell._doc, a))
	assert_false(LayerOutline.has_outline(shell._doc, b))


func test_a_batch_where_every_layer_is_refused_says_why_and_pushes_nothing() -> void:
	var shell := await _mount_shell()
	var b: int = shell._doc.layers.add("B")
	var v := shell._history.version()
	shell._outline.layer_face.on_layers_add_requested([b] as Array[int])
	assert_eq(shell._status._action_result.text, "Layer Outline: Nothing to outline in 'B'")
	assert_eq(shell._history.version(), v)


func test_a_refused_add_from_the_panel_reports_through_the_status_line_too() -> void:
	var shell := await _mount_shell()
	var id: int = shell._doc.layers.add("robe")
	TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 1, id, Color.RED)  # a 2 x 2 cell square
	var recipe := OutlineRecipe.new()
	recipe.min_piece_px2 = OutlineRecipe.MAX_MIN_PIECE_PX2  # every piece of art is under it
	shell._outline.layer_face.rebuild(id, recipe)
	assert_contains(shell._status._action_result.text, "smaller than the minimum piece size")
	assert_false(LayerOutline.has_outline(shell._doc, id))


func test_pasting_a_style_in_the_panel_loads_the_draft_and_leaves_the_document_alone() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var styled := shell._doc.layers.get_layer(a).outline.duplicate()
	styled.join = FaceData.OutlineJoin.BEVEL
	styled.rings[0].color = Color.YELLOW
	shell._outline.layer_face.rebuild(a, styled)
	_open_outline_panel(shell, a)
	shell._outline.layer_face.on_copy_style()
	var b := _named_layer_with_art(shell, "B")
	shell._set_active_layer(b)  # the panel follows
	var panel: LayerOutlinePanel = shell._outline.layer_face.panel
	assert_false(panel.paste_button().disabled)
	assert_false(panel.recipe().equals(styled))
	var v := shell._history.version()
	shell._outline.layer_face.on_paste_style()
	assert_true(panel.recipe().equals(styled))  # the controls changed ...
	assert_eq(shell._history.version(), v)  # ... the document did not
	assert_false(LayerOutline.has_outline(shell._doc, b))
	shell._outline.layer_face.on_apply()  # and the main button commits it
	assert_true(shell._doc.layers.get_layer(b).outline.equals(styled))
	assert_true(LayerOutline.has_outline(shell._doc, b))


func test_every_contextual_panel_is_adopted_by_the_dock() -> void:
	var shell := await _mount_shell()
	var dock: ContextDock = shell._context_dock
	for page: Control in [shell._grid_filter.panel, shell._subtract.panel, shell._simplify.panel, shell._fit.panel,
			shell._target_ops.panel, shell._outline.layer_face.panel, shell._svg_filter.panel, shell._svg_colors.panel]:
		assert_true(page.get_parent() == dock.page_slot())
	for strip: Control in [shell._curve._dup_scale_panel, shell._curve._curve_kind_panel, shell._curve._gradient_snap_panel,
			shell._curve._chain_angle_panel]:
		assert_true(strip.get_parent() == dock.strip_slot())
	# The angle pickers hug the dock's right end: they are the last strip.
	assert_true(dock.strip_slot().get_child(dock.strip_slot().get_child_count() - 1) == shell._curve._chain_angle_panel)


## Outline mode only selects: the arrow-key nudge and the right-click arrange menu are inert in it.
func test_outline_mode_never_moves_geometry_nor_offers_the_arrange_menu() -> void:
	var s: Dictionary = await _toolbar_shell(true)
	var shell: EditorShell = s["shell"]
	var fid: int = s["fid"]
	_enter_outline(shell)
	var v := int(shell._doc.faces.get_face(fid).loop[0])
	var before := shell._doc.vertices.get_pos(v)
	shell._commands.nudge(Vector2i(1, 0))
	assert_eq(shell._doc.vertices.get_pos(v), before)
	shell._canvas_menus.on_secondary(Vector2i(4, 4))
	assert_false(shell._canvas_menus._arrange_menu.visible)
	shell._on_toolbar(ToolBar.Btn.SHAPE)  # the same selection moves in Shape mode
	shell._commands.nudge(Vector2i(1, 0))
	assert_ne(shell._doc.vertices.get_pos(v), before)


## Outline mode on the Layer scope: picking a layer's art on the canvas makes it the active layer, so the Layer face edits it.
func test_picking_a_layers_art_in_outline_mode_retargets_the_layer_face() -> void:
	var shell := await _mount_shell()
	var a := _named_layer_with_art(shell, "robe")
	var b := _named_layer_with_art(shell, "belt")
	shell._set_active_layer(a)
	_enter_outline(shell)
	_flip_outline(shell, OutlineScopeSwitch.Scope.LAYER)
	assert_eq(shell._outline.layer_face.session.layer_id, a)
	var comp := TopologyOps.layer_component(shell._doc, b)
	shell._selection.select_sets(PackedInt32Array(comp["vertices"]), PackedInt32Array(comp["edges"]),
		PackedInt32Array(comp["faces"]), PackedInt32Array())
	assert_eq(shell._active_layer, b)
	assert_eq(shell._outline.layer_face.session.layer_id, b)
	assert_true(shell._outline.layer_face.panel.context_label().text.begins_with("belt"))
	# Art from two layers leaves the active layer alone.
	var comp_a := TopologyOps.layer_component(shell._doc, a)
	shell._selection.select_sets(PackedInt32Array(comp["vertices"] + comp_a["vertices"]), PackedInt32Array(comp["edges"] + comp_a["edges"]),
		PackedInt32Array(comp["faces"] + comp_a["faces"]), PackedInt32Array())
	assert_eq(shell._active_layer, b)


