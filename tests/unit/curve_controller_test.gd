extends "res://tests/framework/shell_test_case.gd"
## CurveController (.claude/docs/CURVES.md): Match Vertices rotation, the curve Copy / Paste buffer and the kind panel's button state.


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
	shell._curve._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, 3))
	shell._curve._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, -2))
	shell._curve._on_curve_match_requested()
	assert_eq(target.cp1, Vector2(0, 3))


## The rotation counts against ONE edge: selecting a different edge restarts it at the first
## candidate rather than resuming mid-cycle.
func test_curve_match_rotation_restarts_on_a_new_selection() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	shell._curve._curve_kind_panel.visible = true  # the reset lives in CurveController.sync_kind_panel, which no-ops on a hidden panel exactly as it does outside Curve mode
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["target"])
	shell._curve._on_curve_match_requested()  # applied candidate 1, index now on candidate 2
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["first"])
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["target"])
	shell._curve._on_curve_match_requested()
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
	assert_eq(shell._curve._curve_match_count(), 2)  # the busiest edge's candidate count
	shell._history.clear()
	shell._curve._on_curve_match_requested()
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
	assert_eq(shell._curve._curve_match_count(), 0)
	shell._selection.add(SelectionModel.Kind.EDGE, lonely)
	assert_eq(shell._curve._curve_match_count(), 0)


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
	shell._curve._on_curve_match_requested()
	assert_false(shell._history.can_undo())
	shell._curve._on_curve_match_requested()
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
	shell._curve._on_curve_copy_requested()
	shell._selection.select_only(SelectionModel.Kind.EDGE, dst)
	shell._history.clear()
	shell._curve._on_curve_paste_requested()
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
	shell._curve._on_curve_paste_requested()  # empty buffer
	assert_false(shell._history.can_undo())
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)
	shell._curve._on_curve_copy_requested()
	shell._curve._on_curve_paste_requested()  # onto itself -- identical, so nothing changes
	assert_false(shell._history.can_undo())


## Copy needs exactly one edge to lift a curve from; Paste only needs the buffer plus any edge
## selection. The panel's greyed-out state follows both.
func test_curve_clipboard_button_state_follows_selection_and_buffer() -> void:
	var shell := await _mount_shell()
	var doc: AssetDocument = shell._doc
	var layer: int = doc.layers.order()[0]
	var e1 := doc.edges.add(doc.vertices.add(Vector2i(0, 0)), doc.vertices.add(Vector2i(10, 0)), layer)
	var e2 := doc.edges.add(doc.vertices.add(Vector2i(0, 6)), doc.vertices.add(Vector2i(10, 6)), layer)
	shell._curve._curve_kind_panel.visible = true  # CurveController.sync_kind_panel no-ops on a hidden panel, as outside Curve mode
	shell._selection.select_only(SelectionModel.Kind.EDGE, e1)
	assert_false(shell._curve._curve_kind_panel.copy_button().disabled)
	assert_true(shell._curve._curve_kind_panel.paste_button().disabled)  # nothing copied yet
	shell._curve._on_curve_copy_requested()
	assert_false(shell._curve._curve_kind_panel.paste_button().disabled)
	shell._selection.add(SelectionModel.Kind.EDGE, e2)
	assert_true(shell._curve._curve_kind_panel.copy_button().disabled)  # 2 edges -- no single bow to lift
	assert_false(shell._curve._curve_kind_panel.paste_button().disabled)
	shell._selection.clear()
	assert_true(shell._curve._curve_kind_panel.paste_button().disabled)


## Regression: the whole Match Vertices path through the real Curve-mode UI -- toolbar switch (which
## is what makes the panel visible, and so what makes CurveController.sync_kind_panel do anything), then a
## selection, then the button's actual enabled state.
func test_match_button_enables_in_curve_mode_for_a_coincident_curve() -> void:
	var shell := await _mount_shell()
	var ids := _seed_coincident_curves(shell)
	shell._router.on_toolbar(ToolBar.Btn.CURVE)
	shell._selection.select_only(SelectionModel.Kind.EDGE, ids["target"])
	assert_true(shell._curve._curve_kind_panel.visible)
	assert_eq(shell._curve._curve_match_count(), 2)
	assert_false(shell._curve._curve_kind_panel.match_button().disabled)
