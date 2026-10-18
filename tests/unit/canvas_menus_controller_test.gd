extends "res://tests/framework/shell_test_case.gd"
## CanvasMenusController (.claude/docs/LAYERS_PANEL.md): the arrange menus' handlers -- the Layer-mode z-order menu and the Face/Shape menu's "Move to Layer" submenu.




## --- Layer mode: the canvas right-click layer z-order menu --------------------------------

## The Layer-mode right-click menu reorders the whole LAYER (the Face/Shape menu's within-layer
## face ordering does nothing when every face on the layer is selected).
func test_layer_arrange_menu_action_reorders_the_selected_layer() -> void:
	var shell := await _mount_shell()
	var bottom: int = shell._doc.layers.order()[0]
	var top := shell._doc.layers.add()
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(8, 8), 4, bottom, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	assert_eq(shell._canvas_menus._selected_layer_ids(), [bottom])
	shell._canvas_menus._on_layer_arrange_menu_action(0)  # Bring Layer to Front
	assert_eq(shell._doc.layers.order(), [top, bottom])
	shell._canvas_menus._on_layer_arrange_menu_action(3)  # Send Layer to Back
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
	shell._canvas_menus._on_layer_arrange_menu_action(3)  # already at the back
	assert_false(shell._history.can_undo())
	shell._canvas_menus._on_layer_arrange_menu_action(0)  # a real move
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
	shell._canvas_menus._on_layer_arrange_menu_action(0)  # Bring Layer to Front
	assert_eq(shell._doc.layers.order(), [top, bottom])
	shell._undo()
	assert_eq(shell._doc.layers.order(), [bottom, top])
	assert_not_null(shell._doc.faces.get_face(fid))


func test_canvas_move_menu_moves_the_selection_and_is_undoable() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var target := shell._doc.layers.add("Target")
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._history.clear()
	shell._canvas_menus._on_canvas_move_menu_action(target)
	assert_eq(shell._doc.faces.get_face(fid).layer, target)
	shell._undo()
	assert_eq(shell._doc.faces.get_face(fid).layer, src)


func test_canvas_move_menu_ignores_an_empty_selection() -> void:
	var shell := await _mount_shell()
	var target := shell._doc.layers.add("Target")
	shell._history.clear()
	shell._canvas_menus._on_canvas_move_menu_action(target)
	assert_false(shell._history.can_undo())


func test_arrange_menu_action_ignores_the_move_to_layer_submenu_id() -> void:
	var shell := await _mount_shell()
	# The submenu's parent item id is deliberately outside ARRANGE_ACTIONS' index range --
	# it must not index that array (the real pick arrives on _canvas_move_menu.id_pressed).
	shell._canvas_menus._on_arrange_menu_action(CanvasMenusController.MOVE_TO_LAYER)
	assert_false(shell._history.can_undo())


func test_canvas_move_menu_new_layer_moves_the_selection_and_is_one_undo_step() -> void:
	var shell := await _mount_shell()
	var src: int = shell._doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(shell._doc, Vector2i(4, 4), 2, src, Color.RED)
	shell._selection.add(SelectionModel.Kind.FACE, fid)
	shell._history.clear()
	shell._canvas_menus._on_canvas_move_menu_action(LayerTargets.NEW_LAYER)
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
	shell._canvas_menus._on_canvas_move_menu_action(LayerTargets.NEW_LAYER)
	assert_eq(shell._doc.layers.count(), layers_before)  # no stray layer
	assert_false(shell._history.can_undo())


func test_arrange_menu_pick_requests_the_matching_shortcut_action() -> void:
	var shell := await _mount_shell()
	var got: Array[StringName] = []
	shell._canvas_menus.action_requested.connect(func(a: StringName) -> void: got.append(a))
	shell._canvas_menus._on_arrange_menu_action(1)
	assert_eq(got, [ShortcutActions.SEL_BRING_TO_FRONT] as Array[StringName])


func test_secondary_press_in_face_mode_builds_the_arrange_menu_ending_in_the_submenu() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(Vector2i(4, 4)))
	shell._canvas_menus.on_secondary(Vector2i(4, 4))
	var menu: PopupMenu = shell._canvas_menus._arrange_menu
	assert_eq(menu.item_count, CanvasMenusController.ARRANGE_ACTIONS.size() + 2)  # actions + separator + submenu
	assert_eq(menu.get_item_id(menu.item_count - 1), CanvasMenusController.MOVE_TO_LAYER)
	menu.hide()


func test_secondary_press_on_empty_canvas_builds_no_menu() -> void:
	var shell := await _mount_shell()
	_shape_in(shell)
	shell._router.on_toolbar(ToolBar.Btn.FACE)
	shell._canvas.set_cursor_for_test(shell._canvas.view_cell_to_screen(Vector2i(60, 60)))
	shell._canvas_menus.on_secondary(Vector2i(60, 60))
	assert_eq(shell._canvas_menus._arrange_menu.item_count, 0)
