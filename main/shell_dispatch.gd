class_name ShellDispatch
extends RefCounted
## The shortcut-action -> handler table (`ShortcutActions` id -> Callable) the shell's key handler looks up. A friend of EditorShell:
## every entry calls a controller or a shell hub, so the table reaches them through the shell.

var _shell: EditorShell


func _init(owner: EditorShell) -> void:
	_shell = owner


## Maps every ShortcutActions id to the shell method that performs it. The single source the keyboard
## dispatch and the dispatch-coverage test rely on (every id in ShortcutActions.order() must appear).
func build() -> Dictionary[StringName, Callable]:
	var d: Dictionary[StringName, Callable] = {}
	d[ShortcutActions.FILE_NEW] = _shell._new
	d[ShortcutActions.FILE_OPEN] = _shell._open
	d[ShortcutActions.FILE_SAVE] = _shell._save
	d[ShortcutActions.FILE_SAVE_AS] = _shell._save_as
	d[ShortcutActions.FILE_EXPORT] = _shell._export_now
	d[ShortcutActions.FILE_PREVIOUS_ASSET] = _shell._open_previous_asset
	d[ShortcutActions.SVG_PASTE] = _shell._svg_import.paste
	d[ShortcutActions.SVG_PASTE_AS_GRID] = _shell._svg_import.paste_as_grid
	d[ShortcutActions.SVG_OPEN_FILE] = _shell._open_svg
	d[ShortcutActions.EDIT_UNDO] = _shell._undo
	d[ShortcutActions.EDIT_REDO] = _shell._redo
	d[ShortcutActions.REF_PASTE] = _shell._commands.paste
	d[ShortcutActions.SEL_COPY] = _shell._commands.copy_selection
	d[ShortcutActions.SEL_DUPLICATE] = _shell._commands.duplicate_selection
	d[ShortcutActions.SEL_MAKE_SHAPE] = _shell._shape_ops.make_shape
	d[ShortcutActions.SEL_SPLIT_FACE] = _shell._shape_ops.split
	d[ShortcutActions.SEL_MAKE_HOLE] = _shell._make_hole
	d[ShortcutActions.SEL_RELEASE_HOLE] = _shell._release_holes
	d[ShortcutActions.SEL_HULL_SHAPES] = func() -> void: _shell._target_ops.on_shortcut(TargetOps.Op.HULL)
	d[ShortcutActions.SEL_BRIDGE_SHAPES] = func() -> void: _shell._target_ops.on_shortcut(TargetOps.Op.BRIDGE)
	d[ShortcutActions.SEL_GROW_SHAPES] = func() -> void: _shell._target_ops.on_shortcut(TargetOps.Op.GROW)

	d[ShortcutActions.SEL_DELETE] = _shell._commands.delete_selected
	d[ShortcutActions.SEL_BRING_TO_FRONT] = func() -> void: _shell._commands.apply_order_op(ZOrderOps.bring_selection_to_front)
	d[ShortcutActions.SEL_BRING_FORWARD] = func() -> void: _shell._commands.apply_order_op(ZOrderOps.bring_selection_forward)
	d[ShortcutActions.SEL_SEND_BACKWARD] = func() -> void: _shell._commands.apply_order_op(ZOrderOps.send_selection_backward)
	d[ShortcutActions.SEL_SEND_TO_BACK] = func() -> void: _shell._commands.apply_order_op(ZOrderOps.send_selection_to_back)
	d[ShortcutActions.TOOL_ADD_SQUARE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_SQUARE)
	d[ShortcutActions.TOOL_ADD_TRIANGLE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_TRIANGLE)
	d[ShortcutActions.TOOL_ADD_DIAMOND] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_DIAMOND)
	d[ShortcutActions.TOOL_ADD_HEXAGON] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_HEXAGON)
	d[ShortcutActions.TOOL_ADD_OCTAGON] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_OCTAGON)
	d[ShortcutActions.TOOL_ADD_CIRCLE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_CIRCLE)
	d[ShortcutActions.TOOL_ADD_CAPSULE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.ADD_CAPSULE)
	d[ShortcutActions.MODE_VERTEX] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.VERTEX)
	d[ShortcutActions.MODE_EDGE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.EDGE)
	d[ShortcutActions.MODE_FACE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.FACE)
	d[ShortcutActions.MODE_SHAPE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.SHAPE)
	d[ShortcutActions.MODE_CURVE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.CURVE)
	d[ShortcutActions.MODE_LAYER] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.LAYER)
	d[ShortcutActions.CURVE_CYCLE_KIND] = func() -> void: _shell._tools.edit_tool().curve.cycle_kind()
	d[ShortcutActions.MODE_OUTLINE] = func() -> void:
		if _shell._doc != null and not _shell._doc.is_svg():  # the SVG kind has no Edit modes
			_shell._router.on_toolbar(ToolBar.Btn.OUTLINE)
	d[ShortcutActions.TOOL_PAINT] = func() -> void: _shell._paint.paint_key(true)  # double-tap opens the picker
	d[ShortcutActions.TOOL_GRADIENT] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.GRADIENT)
	d[ShortcutActions.TOOL_PATTERN] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.PATTERN)
	d[ShortcutActions.TOOL_REFERENCE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.REFERENCE)
	d[ShortcutActions.TOOL_LINE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.LINE)
	d[ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT] = func() -> void: _shell._shape_ops.mirror(TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
	d[ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT] = func() -> void: _shell._shape_ops.mirror(TransformOps.MirrorShapeDir.RIGHT_TO_LEFT)
	d[ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM] = func() -> void: _shell._shape_ops.mirror(TransformOps.MirrorShapeDir.TOP_TO_BOTTOM)
	d[ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP] = func() -> void: _shell._shape_ops.mirror(TransformOps.MirrorShapeDir.BOTTOM_TO_TOP)
	d[ShortcutActions.FLIP_SHAPE_HORIZONTAL] = func() -> void: _shell._shape_ops.flip(TransformOps.FlipDir.HORIZONTAL)
	d[ShortcutActions.FLIP_SHAPE_VERTICAL] = func() -> void: _shell._shape_ops.flip(TransformOps.FlipDir.VERTICAL)
	d[ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT] = func() -> void: _shell._shape_ops.mirror_edge_curves(TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
	d[ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT] = func() -> void: _shell._shape_ops.mirror_edge_curves(TransformOps.MirrorShapeDir.RIGHT_TO_LEFT)
	d[ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM] = func() -> void: _shell._shape_ops.mirror_edge_curves(TransformOps.MirrorShapeDir.TOP_TO_BOTTOM)
	d[ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP] = func() -> void: _shell._shape_ops.mirror_edge_curves(TransformOps.MirrorShapeDir.BOTTOM_TO_TOP)
	d[ShortcutActions.TOOL_DUP_SCALE] = func() -> void: _shell._router.on_toolbar(ToolBar.Btn.DUP_SCALE)
	d[ShortcutActions.VIEW_TILING] = _shell._view_prefs.toggle_tiling
	d[ShortcutActions.VIEW_SHOW_VERTICES] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.VERTICES)
	d[ShortcutActions.VIEW_SHOW_EDGES] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.EDGES)
	d[ShortcutActions.VIEW_SHOW_CURVE_HANDLES] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.CURVE_HANDLES)
	d[ShortcutActions.VIEW_SHOW_TILE_GRID] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.TILE_GRID)
	d[ShortcutActions.VIEW_GRADIENT_ANGLE_SNAP] = _shell._curve.toggle_gradient_angle_snap
	d[ShortcutActions.VIEW_SHOW_DECIMAL_GRID] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.DECIMAL_GRID)
	d[ShortcutActions.VIEW_CENTER] = _shell._view_prefs.center_view
	d[ShortcutActions.VIEW_FIT] = _shell._view_prefs.fit_view
	d[ShortcutActions.VIEW_FRAME_SELECTION] = _shell._view_prefs.frame_selection
	d[ShortcutActions.VIEW_ZOOM_IN] = func() -> void: _shell._view_prefs.zoom_step(1)
	d[ShortcutActions.VIEW_ZOOM_OUT] = func() -> void: _shell._view_prefs.zoom_step(-1)
	d[ShortcutActions.VIEW_SHOW_GRID] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.GRID)
	d[ShortcutActions.VIEW_SHOW_SEAMS] = func() -> void: _shell._view_prefs.toggle_option(ViewOptionsPanel.Option.SEAMS)
	d[ShortcutActions.SEL_ALL] = _shell._commands.select_all
	d[ShortcutActions.GESTURE_CANCEL] = _shell._on_escape
	d[ShortcutActions.GESTURE_CONFIRM] = func() -> void:
		if _shell._context_dock.apply_open_page():  # an open dock page's Apply wins over a tool gesture
			DebugLog.line("[confirm] applied the open page")
			return
		_shell._tools.confirm_active()
		_shell._ref.sync_toggles()
	d[ShortcutActions.NUDGE_LEFT] = func() -> void: _shell._commands.nudge(Vector2i(-1, 0))
	d[ShortcutActions.NUDGE_RIGHT] = func() -> void: _shell._commands.nudge(Vector2i(1, 0))
	d[ShortcutActions.NUDGE_UP] = func() -> void: _shell._commands.nudge(Vector2i(0, -1))
	d[ShortcutActions.NUDGE_DOWN] = func() -> void: _shell._commands.nudge(Vector2i(0, 1))
	return d
