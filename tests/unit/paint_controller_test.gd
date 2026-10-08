extends "res://tests/framework/shell_test_case.gd"
## PaintController (.claude/docs/GRADIENTS.md, VERTEX_COLORS.md): the apply-to-selection actions, the Paint key's
## double-tap, the "Use Gradient" toggle and the gradient panel's target following the selection.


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
	assert_eq(shell._paint._gradient_panel_face_id, fid)
	assert_eq(shell._paint._gradient_panel._stops.size(), 2)
	assert_eq(shell._paint._gradient_panel._kind_option.get_selected_id(), FaceGradient.Kind.INNER_EDGE)


## GradientHandleTool locks its target on activate() and never re-evaluates it on hover, so with the
## tool already active, selecting a DIFFERENT gradient face left the panel showing the first one's
## stops -- selection has to re-point it.
func test_selecting_another_gradient_face_repoints_the_panel() -> void:
	var shell := await _mount_shell()
	var first := _gradient_shape_in(shell, FaceGradient.Kind.LINEAR)
	var second := _gradient_shape_in(shell, FaceGradient.Kind.RADIAL)
	shell._selection.add(SelectionModel.Kind.FACE, first)
	assert_eq(shell._paint._gradient_panel_face_id, first)
	shell._selection.clear()
	shell._selection.add(SelectionModel.Kind.FACE, second)
	assert_eq(shell._paint._gradient_panel_face_id, second)
	assert_eq(shell._paint._gradient_panel._kind_option.get_selected_id(), FaceGradient.Kind.RADIAL)


func test_a_document_swap_forgets_the_gradient_panel_target() -> void:
	var shell := await _mount_shell()
	var fid := _gradient_shape_in(shell, FaceGradient.Kind.LINEAR)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	assert_eq(shell._paint._gradient_panel_face_id, fid)
	shell._paint.on_document_swapping()
	assert_eq(shell._paint._gradient_panel_face_id, -1)


func test_apply_flat_without_a_face_selected_costs_no_undo_step() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var v := shell._history.version()
	shell._paint.apply_flat()
	assert_eq(shell._history.version(), v)


func test_apply_flat_paints_the_selected_faces_in_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._ctx.color = Color.GREEN
	var v := shell._history.version()
	shell._paint.apply_flat()
	assert_eq(shell._doc.faces.get_face(fid).fill, Color.GREEN)
	assert_eq(shell._history.version(), v + 1)


func test_apply_gradient_converts_the_selection_and_arms_the_gradient_tool() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var v := shell._history.version()
	shell._paint.apply_gradient()
	assert_true(shell._doc.faces.get_face(fid).gradient != null)
	assert_eq(shell._history.version(), v + 1)
	assert_eq(shell._tools.active_id(), ToolController.Id.GRADIENT)


func test_use_gradient_toggle_converts_then_reverts_the_selection() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._paint._on_use_gradient_toggled(true)
	assert_true(shell._doc.faces.get_face(fid).gradient != null)
	shell._paint._on_use_gradient_toggled(false)
	assert_true(shell._doc.faces.get_face(fid).gradient == null)


func test_apply_texture_without_an_armed_recipe_costs_no_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _shape_in(shell)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._ctx.pattern_recipe = -1
	var v := shell._history.version()
	shell._paint.apply_texture()
	assert_eq(shell._history.version(), v)


func test_vertex_color_targets_union_vertices_and_the_endpoints_of_selected_edges() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	var eid: int = shell._doc.edges.ids()[0]
	var e := shell._doc.edges.get_edge(eid)
	shell._selection.add(SelectionModel.Kind.EDGE, eid)
	var ids: Array[int] = shell._paint._vertex_color_target_ids()
	assert_eq(ids.size(), 2)
	assert_true(ids.has(e.a))
	assert_true(ids.has(e.b))


func test_paint_key_applies_flat_and_a_quick_second_press_applies_gradient() -> void:
	var shell := await _mount_shell()
	var pressed: Array[int] = []
	shell._paint.toolbar_requested.connect(func(btn: int) -> void: pressed.append(btn))
	shell._paint._last_g_ms = -100000
	shell._paint.paint_key(true)
	shell._paint.paint_key(true)
	assert_eq(pressed, [ToolBar.Btn.PAINT, ToolBar.Btn.GRADIENT] as Array[int])


func test_paint_key_without_double_tap_never_applies_gradient() -> void:
	var shell := await _mount_shell()
	var pressed: Array[int] = []
	shell._paint.toolbar_requested.connect(func(btn: int) -> void: pressed.append(btn))
	shell._paint.paint_key(false)
	shell._paint.paint_key(false)
	assert_eq(pressed, [ToolBar.Btn.PAINT, ToolBar.Btn.PAINT] as Array[int])


## One undo step per committed stop edit; the swatch drag's previews do not push.
func test_gradient_stop_colour_commit_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var fid := _gradient_shape_in(shell, FaceGradient.Kind.LINEAR)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	var v := shell._history.version()
	shell._paint._gradient_panel.stop_color_previewed.emit(0, Color.BLUE)
	shell._paint._gradient_panel.stop_color_committed.emit(0, Color.BLUE)
	assert_eq(shell._doc.faces.get_face(fid).gradient.stops[0].color, Color.BLUE)
	assert_eq(shell._history.version(), v + 1)
	assert_false(shell._paint._gradient_panel_change_open)
