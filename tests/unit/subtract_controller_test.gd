extends "res://tests/framework/shell_test_case.gd"
## SubtractController: Subtract (picked cutter) and Subtract Z (trim by paint order) -- preview, Apply, pick, logs.


# --- Shape Subtract --------------------------------------------------------------------------
## The front-most SELECTED shape's area is boolean-subtracted out of every other selected shape,
## previewed live before Apply, with each result region refit back to curves.
## See .claude/docs/SUBTRACT.md.


func test_subtract_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	var v := shell._history.version()
	var before := shell._doc.to_json()
	_open_plain_subtract(shell)
	shell._subtract.refresh_preview()
	assert_true(shell._subtract.plan["changed"])
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)
	assert_true(shell._canvas.ghosts.is_armed())


func test_subtract_panel_names_the_resolved_pick() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._doc.faces.get_face(setup["cutter_fid"]).name = "Chisel"
	_open_plain_subtract(shell)
	shell._subtract.refresh_preview()
	assert_eq(shell._subtract.panel.cutter_label().text, "Chisel")
	assert_eq(shell._subtract.panel.targets_label().text, "1 shape(s)")


## The cutter is picked in the panel, so ONE selected shape (the one to cut) is enough to open it.
func test_subtract_button_needs_one_selected_shape_in_face_or_shape_mode() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._subtract.refresh_enabled()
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
	shell._subtract.apply()
	assert_null(shell._doc.faces.get_face(setup["target_fid"]))  # replaced by a fresh face
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))       # the cutter is never touched
	assert_true(shell._history.can_undo())
	assert_false(shell._subtract.panel.visible)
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
	shell._subtract.apply()
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.faces.size(), faces_before)


func test_subtract_cancel_disarms_without_mutating() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	var before := shell._doc.to_json()
	_open_plain_subtract(shell)
	shell._subtract.refresh_preview()
	shell._subtract.cancel()
	assert_false(shell._subtract.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())
	assert_eq(shell._doc.to_json(), before)


func test_escape_cancels_an_open_subtract_panel() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._subtract.refresh_preview()
	shell._on_escape()
	assert_false(shell._subtract.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())


func test_opening_subtract_closes_filter_and_the_outline() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._grid_filter.open()
	assert_true(shell._grid_filter.panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._grid_filter.panel.visible)
	assert_true(shell._subtract.panel.visible)
	_enter_outline(shell)
	assert_false(shell._subtract.panel.visible)
	assert_true(shell._outline.shape_face.panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._outline.shape_face.panel.visible)
	assert_false(shell._outline.in_mode())


func test_opening_filter_closes_an_open_subtract_panel_and_the_outline() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._grid_filter.open()
	assert_false(shell._subtract.panel.visible)
	_enter_outline(shell)
	assert_true(shell._outline.shape_face.panel.visible)
	shell._grid_filter.open()
	assert_false(shell._outline.shape_face.panel.visible)


func test_document_kind_switch_closes_subtract() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	assert_true(shell._subtract.panel.visible)
	shell._apply_document_kind()
	assert_false(shell._subtract.panel.visible)


## _cancel_live_sessions runs BEFORE undo/redo replaces the document -- every fid in a pending plan
## is about to go stale, so the canvas preview must be cleared right there (the panel itself stays
## open; _after_model_change's own re-plan hook is what rebuilds a fresh ghost against whatever
## document ends up restored -- covered by test_subtract_apply_is_one_undo_step... already
## exercising a real undo end to end).
func test_cancel_live_sessions_clears_the_subtract_preview() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._subtract.refresh_preview()
	assert_true(shell._canvas.ghosts.is_armed())
	shell._cancel_live_sessions()
	assert_false(shell._canvas.ghosts.is_armed())


func test_apply_selects_the_resulting_shapes() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._subtract.apply()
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
	shell._subtract.open(false)  # no pick yet
	assert_eq(shell._target_pick.target(), -1, "the cutter starts empty on every open")
	assert_true(shell._subtract.panel.apply_button().disabled)
	assert_eq(shell._subtract.panel.cutter_label().text, "--")
	assert_eq(shell._subtract.panel.report_text().strip_edges(), ShapeSubtract.GUIDE_PICK)
	assert_false(shell._canvas.ghosts.is_armed(), "nothing to preview until a cutter is picked")
	assert_eq(shell._subtract.panel.cutter_row().caption_label().text, "Cutter")


## The PICKED shape cuts, whatever the paint order: here the BACK shape is picked, so the front one is
## what gets trimmed -- the old front-most rule would have done it the other way round.
func test_the_picked_cutter_decides_not_the_paint_order() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	_cutter_to_pick = setup["target_fid"]  # the BACK, big shape
	_open_plain_subtract(shell)
	assert_eq(int(shell._subtract.plan["cutter"]), setup["target_fid"])
	shell._subtract.apply()
	assert_true(shell._doc.faces.has(setup["target_fid"]), "the picked cutter is left untouched")
	assert_null(shell._doc.faces.get_face(setup["cutter_fid"]), "the front shape was trimmed instead")


## Picking through the canvas itself: arm the cutter row, click the shape. The cutter need not be selected.
func test_picking_the_cutter_on_the_canvas_sets_it_and_highlights_it() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 2, layer, Color.BLUE)
	var cutter := TopologyOps.add_default_shape(shell._doc, Vector2i(0, -2), 1, layer, Color.RED)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, target)
	shell._subtract.open(false)
	shell._subtract.panel.cutter_row().pick_button().button_pressed = true
	assert_true(shell._target_pick.is_picking())
	assert_true(shell._canvas.is_face_pick_mode())
	_canvas_click(shell, Vector2i(0, -2))  # inside the cutter, which overlaps the target's top edge and sits in front of it
	assert_eq(shell._target_pick.target(), cutter)
	assert_false(shell._target_pick.is_picking())
	assert_eq(shell._subtract.panel.cutter_label().text, "Shape %d" % cutter)
	assert_eq(shell._canvas.highlights.target_faces(), [cutter] as Array[int])
	assert_true(shell._subtract.plan["changed"])
	assert_false(shell._subtract.panel.apply_button().disabled)
	assert_eq(shell._selection.of_kind(SelectionModel.Kind.FACE), [target] as Array[int], "the selection was not touched")


## The cutter is a SHAPE: the green highlight covers every outline of a compound, selected or not.
func test_the_cutter_highlight_covers_the_whole_compound() -> void:
	var shell := await _mount_shell()
	var layer: int = shell._doc.layers.order()[0]
	var target := TopologyOps.add_default_shape(shell._doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	var primary := TopologyOps.add_default_shape(shell._doc, Vector2i(-2, 0), 1, layer, Color.RED)
	var part := TopologyOps.add_default_shape(shell._doc, Vector2i(2, 0), 1, layer, Color.RED)
	shell._doc.faces.get_face(part).part_of = primary
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, target)
	shell._subtract.open(false)
	shell._on_canvas_face_picked(part)
	var shown: Array[int] = shell._canvas.highlights.target_faces()
	shown.sort()
	assert_eq(shown, [primary, part] as Array[int])
	assert_eq(shell._subtract.panel.targets_label().text, "1 shape(s)", "the cutter's own outlines are not targets")


func test_subtract_z_never_arms_a_pick_and_a_mode_switch_clears_the_cutter() -> void:
	var shell := await _mount_shell()
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	assert_ne(shell._target_pick.target(), -1)
	shell._subtract.open(true)
	assert_eq(shell._target_pick.target(), -1, "a mode switch re-opens with an empty cutter")
	assert_empty(shell._canvas.highlights.target_faces())
	shell._subtract.on_pick_toggled(true)
	assert_false(shell._target_pick.is_picking(), "Subtract Z has no single cutter")
	assert_false(shell._canvas.is_face_pick_mode())


func test_closing_subtract_clears_the_cutter_and_its_highlight() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	assert_false(shell._canvas.highlights.target_faces().is_empty())
	shell._target_pick.set_picking(true)
	shell._subtract.cancel()
	assert_eq(shell._target_pick.target(), -1)
	assert_false(shell._target_pick.is_picking())
	assert_empty(shell._canvas.highlights.target_faces())
	assert_false(shell._canvas.is_face_pick_mode())


## Esc backs out of an armed pick first, and only the next Esc closes the Subtract panel.
func test_escape_disarms_a_subtract_pick_before_closing_the_panel() -> void:
	var shell := await _mount_shell()
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._subtract.on_pick_toggled(true)
	assert_true(shell._target_pick.is_picking())
	shell._on_escape()
	assert_false(shell._target_pick.is_picking())
	assert_true(shell._subtract.panel.visible)
	shell._on_escape()
	assert_false(shell._subtract.panel.visible)


func test_a_cutter_deleted_from_under_the_panel_is_dropped() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._ctx.begin_change()
	CompoundOps.delete_parts(shell._doc, [setup["cutter_fid"]] as Array[int])
	shell._ctx.end_change()
	assert_eq(shell._target_pick.target(), -1)
	assert_true(shell._subtract.panel.visible)
	assert_eq(shell._subtract.panel.report_text().strip_edges(), ShapeSubtract.GUIDE_PICK)


func test_subtract_logs_the_picked_cutter() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	LogCapture.start()
	shell._subtract.open(false)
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
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._selection.select_only(SelectionModel.Kind.FACE, locked)
	shell._subtract.open(false)
	var label: Label = shell._subtract.panel._refusal_label
	assert_eq(label.get_theme_color(&"font_color"), ThemeProvider.COLOR_TEXT, "no cutter yet: dim")
	shell._on_canvas_face_picked(cutter)
	assert_contains(label.text, "Nothing left to cut")
	assert_eq(label.get_theme_color(&"font_color"), ThemeProvider.COLOR_WARNING, "a real reason: red")

# --- Subtract Z: the same panel, the trim-by-paint-order planner --------------------
# See .claude/docs/SUBTRACT.md "Subtract Z".

func test_opening_subtract_z_puts_the_panel_in_z_mode_and_presses_only_that_button() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._subtract.open(true)
	assert_true(shell._subtract.panel.visible)
	assert_true(shell._subtract.panel.is_z_mode())
	assert_true(shell._toolbar._subtract_z_btn.button_pressed)
	assert_false(shell._toolbar._subtract_btn.button_pressed)
	# ...and switching back is a MODE SWITCH, not a close.
	_open_plain_subtract(shell)
	assert_true(shell._subtract.panel.visible)
	assert_false(shell._subtract.panel.is_z_mode())
	assert_true(shell._toolbar._subtract_btn.button_pressed)
	assert_false(shell._toolbar._subtract_z_btn.button_pressed)


## In Z mode the FRONT shape survives (nothing is in front of it to cut it) and the back one is
## replaced -- the mirror image of plain Subtract, where the front shape is the untouched cutter.
func test_subtract_z_apply_trims_the_back_shape_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._subtract.open(true)
	var faces_before := shell._doc.faces.size()
	shell._subtract.apply()
	assert_null(shell._doc.faces.get_face(setup["target_fid"]))  # trimmed -> replaced
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))       # front-most: untouched
	assert_true(shell._history.can_undo())
	assert_false(shell._subtract.panel.visible)
	shell._undo()
	assert_eq(shell._doc.faces.size(), faces_before)
	assert_true(shell._doc.faces.has(setup["target_fid"]))


## The untouched front picks stay selected alongside the new regions -- they are as much part of
## the trimmed result as the shapes that were replaced.
func test_subtract_z_keeps_the_untouched_front_shape_selected() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._subtract.open(true)
	shell._subtract.apply()
	assert_true(shell._selection.has(SelectionModel.Kind.FACE, setup["cutter_fid"]))


func test_subtract_z_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	var before := shell._doc.to_json()
	var v := shell._history.version()
	shell._subtract.open(true)
	shell._subtract.refresh_preview()
	assert_true(shell._canvas.ghosts.is_armed())
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)


## Z promises the art renders identically, so its preview is the result itself: each trimmed shape
## drawn opaque at its own paint slot (the in-place ghost), not plain Subtract's translucent overlay
## drawn above everything.
func test_subtract_z_preview_draws_in_place_and_plain_subtract_does_not() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._subtract.open(true)
	assert_true(shell._canvas.ghosts.in_place)
	assert_true(shell._canvas.ghosts.by_fid.has(int(setup["target_fid"])))
	_open_plain_subtract(shell)
	assert_true(shell._canvas.ghosts.is_armed())
	assert_false(shell._canvas.ghosts.in_place)


## The Z preview outlines only the edges the trim creates, as OPEN polylines -- the plan's
## `cut_runs`, not every trimmed piece's whole ring (maga56_grid read its hole-split seams and a
## barely-nicked shape's whole outline as bugs, 2026-09-27).
func test_subtract_z_preview_outlines_only_the_cut_edges() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._subtract.open(true)
	assert_true(shell._canvas.ghosts.open_outlines)
	var runs: Array[PackedVector2Array] = []
	for entry in (shell._subtract.plan["faces"] as Array):
		runs.append_array(entry["cut_runs"] as Array[PackedVector2Array])
	assert_not_empty(runs)
	assert_eq(shell._canvas.ghosts.outline_rings, runs)
	_open_plain_subtract(shell)
	assert_false(shell._canvas.ghosts.open_outlines)


## Nothing selected = the whole asset for Z; plain Subtract needs a front-most pick, so it stays grey.
func test_subtract_z_stays_enabled_with_nothing_selected_and_plain_subtract_does_not() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.FACE)
	shell._selection.clear()
	assert_false(shell._toolbar._subtract_z_btn.disabled)
	assert_true(shell._toolbar._subtract_btn.disabled)
	var scope := shell._subtract.scope(true)
	assert_true(scope.has(int(setup["target_fid"])))
	assert_true(scope.has(int(setup["cutter_fid"])))
	assert_true(shell._subtract.scope(false).is_empty())


func test_subtract_z_with_nothing_selected_trims_the_whole_asset_and_leaves_the_selection_empty() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._selection.clear()
	shell._subtract.open(true)
	shell._subtract.refresh_preview()
	assert_eq(shell._subtract.panel.targets_label().text, "2 shape(s), whole asset")  # candidates_z counts the front one too
	assert_true(shell._canvas.ghosts.is_armed())
	var v := shell._history.version()
	shell._subtract.apply()
	assert_eq(shell._history.version(), v + 1)  # one undo step for the whole asset
	assert_null(shell._doc.faces.get_face(setup["target_fid"]))  # trimmed -> replaced
	assert_true(shell._doc.faces.has(setup["cutter_fid"]))       # front-most: untouched
	assert_true(shell._selection.is_empty())  # a re-run covers the whole asset again


func test_subtract_z_with_nothing_selected_is_enabled_in_vertex_mode() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	shell._selection.clear()
	shell._subtract.refresh_enabled()
	assert_false(shell._toolbar._subtract_z_btn.disabled)
	assert_true(shell._toolbar._subtract_btn.disabled)


## Anything selected means the user is focused on something: a lone vertex never widens Z.
func test_a_vertex_selection_does_not_widen_subtract_z_to_the_whole_asset() -> void:
	var shell := await _mount_shell()
	var setup := _two_subtract_doc(shell)
	shell._tools.set_edit_mode(EditTool.Mode.VERTEX)
	var f := shell._doc.faces.get_face(int(setup["target_fid"]))
	shell._selection.select_only(SelectionModel.Kind.VERTEX, f.loop[0])
	shell._subtract.refresh_enabled()
	assert_true(shell._toolbar._subtract_z_btn.disabled)
	assert_true(shell._subtract.scope(true).is_empty())




## The last APPLIED min area is sticky, per mode (Z has its own floor).
func test_subtract_reopens_at_the_last_applied_min_area_per_mode() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._subtract.panel.set_min_area(0.5)
	var applied: float = shell._subtract.panel.min_area()
	shell._subtract.apply()
	_open_plain_subtract(shell)
	assert_lt(absf(shell._subtract.panel.min_area() - applied), 0.001)
	shell._subtract.open(true)
	assert_lt(shell._subtract.panel.min_area(), 0.01, "Z keeps its own floor")


func test_a_cancelled_subtract_min_area_is_not_remembered() -> void:
	var shell := await _mount_shell()
	_two_subtract_doc(shell)
	_open_plain_subtract(shell)
	shell._subtract.panel.set_min_area(5.0)
	shell._subtract.cancel()
	_open_plain_subtract(shell)
	assert_lt(absf(shell._subtract.panel.min_area() - ShapeSubtract.DEFAULT_AREA), 0.01)
