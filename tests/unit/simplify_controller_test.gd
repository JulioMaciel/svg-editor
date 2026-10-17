extends "res://tests/framework/shell_test_case.gd"
## SimplifyController: the Simplify page -- scope (selection / layer rows / whole asset), preview budget, Apply, sticky strength.


# --- Shape Simplify --------------------------------------------------------------------------
## Every selected shape loses the vertices a curved edge can carry instead, previewed live before
## Apply, and rewritten IN PLACE so the shape keeps its id/name/tags/paint.
## See .claude/docs/SIMPLIFY.md.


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
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_true(shell._simplify.plan["changed"])
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)
	assert_true(shell._canvas.ghosts.is_armed())


func test_simplify_panel_names_the_shape_count() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_eq(shell._simplify.panel.shapes_label().text, "1 shape(s)")


func test_simplify_button_enables_on_a_selected_shape_in_face_mode() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._simplify.refresh_enabled()
	assert_false(shell._toolbar._simplify_btn.disabled)


## Nothing selected = the whole asset: the button stays live without a pick, and the scope is every
## face of the document.
func test_simplify_button_stays_enabled_with_nothing_selected() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._selection.clear()
	assert_false(shell._toolbar._simplify_btn.disabled)
	assert_eq(shell._simplify.scope(), [int(setup["fid"])] as Array[int])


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
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_eq(shell._simplify.panel.shapes_label().text, "3 shape(s), whole asset")
	assert_true(shell._canvas.ghosts.is_armed())
	var before: Dictionary[int, int] = {}
	for fid in fids:
		before[fid] = shell._doc.faces.get_face(fid).loop.size()
	var v := shell._history.version()
	shell._simplify.apply()
	assert_eq(shell._history.version(), v + 1)  # one undo step for the whole asset
	for fid in fids:
		assert_lt(shell._doc.faces.get_face(fid).loop.size(), before[fid])
	assert_true(shell._selection.is_empty())  # a re-run covers the whole asset again


func test_simplify_with_nothing_selected_is_enabled_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._selection.clear()
	shell._simplify.refresh_enabled()
	assert_false(shell._toolbar._simplify_btn.disabled)


## Anything selected means the user is focused on something: a lone vertex never widens to the asset.
func test_a_vertex_selection_does_not_widen_simplify_to_the_whole_asset() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	var f := shell._doc.faces.get_face(int(setup["fid"]))
	shell._selection.select_only(SelectionModel.Kind.VERTEX, f.loop[0])
	shell._simplify.refresh_enabled()
	assert_true(shell._toolbar._simplify_btn.disabled)
	assert_true(shell._simplify.scope().is_empty())


## A picked but EMPTY layer row in Layer mode stays an empty scope -- it never falls back to the
## whole asset.
func test_an_empty_layer_row_pick_does_not_widen_simplify_to_the_whole_asset() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	var empty := shell._doc.layers.add("empty")
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(empty)
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	shell._simplify.refresh_enabled()
	assert_true(shell._toolbar._simplify_btn.disabled)


func test_simplify_button_is_disabled_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._simplify.refresh_enabled()
	assert_true(shell._toolbar._simplify_btn.disabled)


## A Layer-mode layer row click selects the layer's faces (PanelSelection), which Simplify scopes to.
func test_simplify_button_enables_on_a_layer_row_pick() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.LAYER)
	shell._layers._on_layer_row_selected(int(setup["layer"]))
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, int(setup["fid"])))
	shell._simplify.refresh_enabled()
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
	var scope := shell._simplify.scope()
	assert_true(scope.has(int(setup["fid"])))
	assert_false(scope.has(other_fid))


## A canvas Layer-mode pick / "Select All" puts the layer's faces in the real selection -- Layer mode
## must be let through the gate for it.
func test_simplify_button_enables_on_a_layer_mode_selection() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	shell._layer_rows.on_select_all([int(setup["layer"])])
	assert_eq(shell._tools.edit_mode(), EditTool.Mode.LAYER)
	shell._simplify.refresh_enabled()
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
	var scope := shell._simplify.scope()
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
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_eq(shell._simplify.panel.shapes_label().text, "4 shape(s)")
	var before: Dictionary[int, int] = {}
	for fid in fids:
		before[fid] = shell._doc.faces.get_face(fid).loop.size()
	var v := shell._history.version()
	shell._simplify.apply()
	assert_eq(shell._history.version(), v + 1)  # one undo step for the whole layer
	for fid in fids:
		assert_lt(shell._doc.faces.get_face(fid).loop.size(), before[fid])


func test_simplify_apply_is_one_undo_step_and_ctrl_z_restores_the_vertices() -> void:
	var shell := await _mount_shell()
	var setup := _simplify_doc(shell)
	var fid: int = setup["fid"]
	var before := shell._doc.faces.get_face(fid).loop.size()
	shell._simplify.open()
	shell._simplify.apply()
	# Rewritten IN PLACE: the same face id survives, with a shorter loop.
	assert_true(shell._doc.faces.has(fid))
	assert_lt(shell._doc.faces.get_face(fid).loop.size(), before)
	assert_true(shell._history.can_undo())
	assert_false(shell._simplify.panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).loop.size(), before)


func test_simplify_apply_with_nothing_to_simplify_pushes_no_undo_entry() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._simplify.open()
	var v := shell._history.version()
	var loop_before := shell._doc.faces.get_face(fid).loop.size()
	shell._simplify.apply()
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.faces.get_face(fid).loop.size(), loop_before)


func test_simplify_cancel_disarms_without_mutating() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	var before := shell._doc.to_json()
	shell._simplify.open()
	shell._simplify.refresh_preview()
	shell._simplify.cancel()
	assert_false(shell._simplify.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())
	assert_eq(shell._doc.to_json(), before)


## The last APPLIED strength is sticky (Settings), so re-running Simplify after "Update Grid Asset"
## replaced the grid copy is just open + Apply.
func test_simplify_reopens_at_the_last_applied_strength() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.panel.strength_slider().value = 60.0
	shell._simplify.apply()
	shell._simplify.open()
	assert_eq(shell._simplify.panel.strength(), 60.0)


func test_a_cancelled_simplify_strength_is_not_remembered() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.panel.strength_slider().value = 80.0
	shell._simplify.cancel()
	shell._simplify.open()
	assert_eq(shell._simplify.panel.strength(), ShapeSimplify.DEFAULT_STRENGTH)


func test_a_no_op_simplify_apply_does_not_remember_its_strength() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	shell._selection.select_only(SelectionModel.Kind.FACE, fid)
	shell._simplify.open()
	shell._simplify.panel.strength_slider().value = 70.0
	shell._simplify.apply()  # nothing to simplify: refused, no undo step
	shell._simplify.open()
	assert_eq(shell._simplify.panel.strength(), ShapeSimplify.DEFAULT_STRENGTH)


## A Layer Outline row's "Simplify" re-enters SimplifyController.open with the panel already open -- it must
## keep the strength the user is still dragging, not snap back to the sticky one.
func test_reopening_an_open_simplify_panel_keeps_the_live_strength() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.panel.strength_slider().value = 75.0
	shell._simplify.open()
	assert_eq(shell._simplify.panel.strength(), 75.0)


func test_escape_cancels_an_open_simplify_panel() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.refresh_preview()
	shell._on_escape()
	assert_false(shell._simplify.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())


## The dock's page lane holds mutually-exclusive pages -- every opener closes the others through
## _close_op_pages, the Outline included.
func test_opening_simplify_closes_filter_subtract_and_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._grid_filter.open()
	shell._simplify.open()
	assert_false(shell._grid_filter.panel.visible)
	assert_true(shell._simplify.panel.visible)
	_enter_outline(shell)
	assert_false(shell._simplify.panel.visible)
	assert_true(shell._outline.shape_face.panel.visible)
	shell._simplify.open()
	assert_false(shell._outline.shape_face.panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._simplify.panel.visible)
	assert_true(shell._subtract.panel.visible)


## The ghost channel is SHARED between Subtract and Simplify, so opening one over the other must
## leave the newcomer's ghost armed rather than having the closer wipe it.
func test_opening_simplify_over_subtract_keeps_its_own_ghost_armed() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	_open_plain_subtract(shell)
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_false(shell._subtract.panel.visible)
	assert_true(shell._canvas.ghosts.is_armed())


func test_a_document_kind_switch_closes_the_simplify_panel() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.refresh_preview()
	shell._doc.kind = "svg"
	shell._apply_document_kind()
	assert_false(shell._simplify.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())


## Opening Simplify hides the amber selection outline so the ghost's own preview line/dots read
## clearly; every close path restores it.
func test_opening_simplify_hides_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	assert_true(shell._canvas.selection_outline_hidden())


func test_cancelling_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.cancel()
	assert_false(shell._canvas.selection_outline_hidden())


func test_applying_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.apply()
	assert_false(shell._canvas.selection_outline_hidden())


func test_escaping_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._on_escape()
	assert_false(shell._canvas.selection_outline_hidden())


func test_opening_subtract_over_simplify_restores_the_selection_outline() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	_open_plain_subtract(shell)
	assert_false(shell._canvas.selection_outline_hidden())


## The armed ghost is the IN-PLACE variant (opaque fill drawn at the real face's own paint-order
## slot), not Subtract's translucent overlay.
func test_simplifys_ghost_arms_in_place() -> void:
	var shell := await _mount_shell()
	_simplify_doc(shell)
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_true(shell._canvas.ghosts.in_place)


# --- live preview budget guard: a huge selection never runs plan() while just previewing ----

func test_a_selection_over_the_live_preview_budget_skips_plan_and_shows_no_ghost() -> void:
	var shell := await _mount_shell()
	shell._simplify.live_budget = 1000
	_big_simplify_selection(shell, 40)  # 40 faces * 48 anchors = 1920, over the lowered budget
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_eq(shell._simplify.plan, {})
	assert_false(shell._canvas.ghosts.is_armed())
	assert_false(shell._simplify.panel.apply_button().disabled)


func test_a_selection_under_the_budget_still_previews_normally() -> void:
	var shell := await _mount_shell()
	_big_simplify_selection(shell, 4)  # 4 * 48 = 192, well under budget
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_true(bool(shell._simplify.plan.get("changed", false)))
	assert_true(shell._canvas.ghosts.is_armed())


## Apply selects its whole result through ToolContext.select_result; that must be ONE `changed` emission, not
## one per id -- a 243-shape Simplify ran ~6k selection-changed cascades (each a Layers panel
## rebuild), overflowed Godot's message queue and crashed the app (2026-09-22).
func test_simplify_apply_selects_its_result_with_one_selection_change() -> void:
	var shell := await _mount_shell()
	_big_simplify_selection(shell, 6)
	shell._simplify.open()
	shell._simplify.panel.strength_slider().value = 60.0
	var emits: Array[bool] = []
	shell._selection.changed.connect(func() -> void: emits.append(true))
	shell._simplify.apply()
	assert_size(shell._selection.of_kind(SelectionModel.Kind.FACE), 6)
	assert_lt(emits.size(), 3)  # the result select, plus at most end_change()'s own bookkeeping


func test_layer_select_all_emits_one_selection_change() -> void:
	var shell := await _mount_shell()
	_big_simplify_selection(shell, 6)
	var emits: Array[bool] = []
	shell._selection.changed.connect(func() -> void: emits.append(true))
	shell._layer_rows.on_select_all([shell._doc.layers.order()[0]])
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
	shell._simplify.live_budget = 1000
	var fids := _big_simplify_selection(shell, 40)
	var before_total := 0
	for fid in fids:
		before_total += shell._doc.faces.get_face(fid).loop.size()
	shell._simplify.open()
	shell._simplify.refresh_preview()
	assert_eq(shell._simplify.plan, {})  # preview was skipped
	shell._simplify.apply()
	var after_total := 0
	for fid in fids:
		var f := shell._doc.faces.get_face(fid)
		assert_not_null(f)  # every face id survives -- Simplify rewrites in place, never deletes
		after_total += f.loop.size()
	assert_lt(after_total, before_total)  # the real Apply actually ran and reduced something


