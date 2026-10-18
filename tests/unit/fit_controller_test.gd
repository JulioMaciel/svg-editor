extends "res://tests/framework/shell_test_case.gd"
## FitController: the Fit Canvas page -- ladder, plan, ghost, Apply as one undo step, page exclusivity.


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
	shell._fit.refresh_enabled()
	assert_true(shell._toolbar._fit_btn.disabled)  # an empty document offers nothing
	_fit_doc(shell)
	assert_true(shell._selection.is_empty())
	shell._fit.refresh_enabled()
	assert_false(shell._toolbar._fit_btn.disabled)


func test_fit_preview_pushes_no_history_and_does_not_mutate() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	var v := shell._history.version()
	var before := shell._doc.to_json()
	shell._fit.open()
	assert_true(shell._fit.plan["changed"])
	assert_eq(shell._history.version(), v)
	assert_eq(shell._doc.to_json(), before)
	assert_true(shell._canvas.ghosts.is_armed())
	assert_true(shell._canvas.ghosts.exclusive)


func test_fit_panel_offers_the_assets_own_ladder_largest_first_selected() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._fit.open()
	assert_eq(shell._fit.panel.target_cells(), 32)
	assert_eq(shell._fit.panel.target_text(), "32 cells")
	assert_eq(int(shell._fit.panel.target_slider().max_value), 2)  # 8, 16, 32


func test_fit_replans_when_the_target_moves() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._fit.open()
	shell._fit.panel.target_slider().set_value_no_signal(0.0)
	shell._fit.on_params_changed()
	assert_eq(int(shell._fit.plan["target"]), 8)
	assert_true(int(shell._fit.plan["after_frame"].x) <= 8)


func test_fit_apply_is_one_undo_step_and_ctrl_z_restores_the_asset() -> void:
	var shell := await _mount_shell()
	var setup := _fit_doc(shell)
	var frame_before := ExportBounds.compute(shell._doc)
	var verts_before := shell._doc.vertices.size()
	shell._fit.open()
	var v := shell._history.version()
	shell._fit.apply()
	assert_eq(shell._history.version(), v + 1)  # exactly one entry
	assert_false(shell._fit.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())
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
	shell._fit.apply()  # the ladder is empty: the panel's target is 0
	assert_eq(shell._history.version(), v)


## The restored snapshot can drop vertices the user had selected (Simplify's), so Apply filters the
## selection through the undo path's own dead-id filter rather than leaving it pointing at nothing.
func test_fit_apply_drops_selected_ids_the_fit_removed() -> void:
	var shell := await _mount_shell()
	var setup := _fit_doc(shell)
	for vid in (setup["ids"] as PackedInt32Array):
		shell._selection.add(SelectionModel.Kind.VERTEX, int(vid))
	shell._fit.open()
	shell._fit.apply()
	for vid in shell._selection.of_kind(SelectionModel.Kind.VERTEX):
		assert_true(shell._doc.vertices.has(vid))


func test_fit_cancel_disarms_without_mutating() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	var before := shell._doc.to_json()
	shell._fit.open()
	shell._fit.cancel()
	assert_false(shell._fit.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())
	assert_eq(shell._doc.to_json(), before)


func test_escape_cancels_an_open_fit_panel() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._fit.open()
	shell._on_escape()
	assert_false(shell._fit.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())


## The dock's page lane holds mutually-exclusive pages: every opener closes the others through `_close_op_pages`, the
## Outline (on either face) included.
func test_opening_fit_closes_the_other_pages_and_each_closes_it() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._grid_filter.open()
	shell._fit.open()
	assert_false(shell._grid_filter.panel.visible)
	assert_true(shell._fit.panel.visible)
	_enter_outline(shell)
	assert_false(shell._fit.panel.visible, "opening the Outline closes Fit")
	assert_true(shell._outline.shape_face.panel.visible)
	shell._fit.open()
	assert_false(shell._outline.shape_face.panel.visible, "opening Fit closes the Outline")
	assert_false(shell._outline.in_mode())
	shell._simplify.open()
	assert_false(shell._fit.panel.visible)
	shell._fit.open()
	assert_false(shell._simplify.panel.visible)
	_open_plain_subtract(shell)
	assert_false(shell._fit.panel.visible)


## The ghost channel is shared, so opening Fit over Simplify must leave Fit's own ghost armed.
func test_opening_fit_over_simplify_keeps_its_own_ghost_armed() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._selection.select_only(SelectionModel.Kind.FACE, shell._doc.faces.ids()[0])
	shell._simplify.open()
	shell._fit.open()
	assert_false(shell._simplify.panel.visible)
	assert_true(shell._canvas.ghosts.is_armed())
	assert_true(shell._canvas.ghosts.exclusive)


func test_a_document_kind_switch_closes_the_fit_panel() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._fit.open()
	shell._doc.kind = "svg"
	shell._apply_document_kind()
	assert_false(shell._fit.panel.visible)
	assert_false(shell._canvas.ghosts.is_armed())




## The last APPLIED detail is sticky.
func test_fit_reopens_at_the_last_applied_detail() -> void:
	var shell := await _mount_shell()
	_fit_doc(shell)
	shell._fit.open()
	shell._fit.panel.set_strength(55.0)
	shell._fit.apply()
	shell._fit.open()
	assert_eq(shell._fit.panel.strength(), 55.0)
