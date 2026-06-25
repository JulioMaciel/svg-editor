extends Control
## Top-level coordinator — the only place that wires the toolbar, panels, tools, document, and
## canvas together (SRP: everything else stays decoupled, talking through signals and ToolContext).
## Owns the active AssetDocument, SelectionModel, and History; handles app-level keyboard commands
## (undo/redo, delete, escape, tool shortcuts).

var _doc: AssetDocument
var _selection := SelectionModel.new()
var _history := History.new()
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0

var _canvas: CanvasView
var _status: StatusBar
var _toolbar: ToolBar
var _layers: LayersPanel
var _colors: ColorPanel


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_setup_tools()
	_new_document()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 0)
	add_child(root)

	_toolbar = ToolBar.new()
	root.add_child(_toolbar)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 0)
	root.add_child(body)

	_canvas = CanvasView.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.clip_contents = true
	body.add_child(_canvas)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(250, 0)
	body.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_layers = LayersPanel.new()
	_layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(_layers)
	_colors = ColorPanel.new()
	right_vb.add_child(_colors)

	_status = StatusBar.new()
	root.add_child(_status)

	_canvas.set_selection(_selection)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_canvas.view_changed.connect(_on_view_changed)
	_selection.changed.connect(_on_selection_changed)

	_toolbar.tool_selected.connect(_on_tool_selected)
	_colors.color_changed.connect(_on_color_changed)
	_colors.width_changed.connect(_on_width_changed)
	_layers.add_requested.connect(_on_layer_add)
	_layers.delete_requested.connect(_on_layer_delete)
	_layers.select_requested.connect(_on_layer_select)
	_layers.visibility_set.connect(_on_layer_visibility)
	_layers.move_requested.connect(_on_layer_move)
	_layers.rename_requested.connect(_on_layer_rename)


func _setup_tools() -> void:
	_ctx.selection = _selection
	_ctx.canvas = _canvas
	_ctx.history = _history
	_ctx.color = _colors.get_color()
	_ctx.width = _colors.get_width()
	_ctx.model_changed.connect(_after_model_change)
	_tools = ToolController.new(_ctx)
	_tools.connect_canvas(_canvas)


func _new_document() -> void:
	_doc = AssetDocument.new()
	_doc.canvas_cells = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, SettingsKeys.DEFAULT_GRID_CELLS)
	_doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	_ctx.doc = _doc
	_history.clear()
	_selection.clear()
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_refresh_layers()
	_refresh_status()
	DebugLog.line("[doc] new (%d cells, %d px/cell)" % [_doc.canvas_cells, _doc.px_per_cell])


# --- Keyboard ---------------------------------------------------------------
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var handled := true
	if k.ctrl_pressed and k.keycode == KEY_Z and not k.shift_pressed:
		_undo()
	elif k.ctrl_pressed and (k.keycode == KEY_Y or (k.keycode == KEY_Z and k.shift_pressed)):
		_redo()
	elif k.keycode == KEY_DELETE or k.keycode == KEY_BACKSPACE:
		_delete_selected()
	elif k.keycode == KEY_ESCAPE:
		_tools.cancel_active()
	elif k.keycode == KEY_V:
		_switch_tool(ToolController.Id.SELECT)
	elif k.keycode == KEY_P:
		_switch_tool(ToolController.Id.PEN)
	elif k.keycode == KEY_F:
		_switch_tool(ToolController.Id.FACE)
	elif k.keycode == KEY_B:
		_switch_tool(ToolController.Id.PAINT)
	else:
		handled = false
	if handled:
		get_viewport().set_input_as_handled()


func _switch_tool(id: int) -> void:
	_tools.set_active(id)
	_toolbar.set_active(id)


func _undo() -> void:
	if not _history.can_undo():
		return
	var snap := _history.undo(_doc.snapshot())
	if snap.is_empty():
		return
	_doc.from_json(snap)
	_selection.clear()
	_doc.emit_changed()
	_after_model_change()
	DebugLog.line("[undo]")


func _redo() -> void:
	if not _history.can_redo():
		return
	var snap := _history.redo(_doc.snapshot())
	if snap.is_empty():
		return
	_doc.from_json(snap)
	_selection.clear()
	_doc.emit_changed()
	_after_model_change()
	DebugLog.line("[redo]")


func _delete_selected() -> void:
	if _selection.is_empty():
		return
	_ctx.begin_change()
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		TopologyOps.delete_vertex(_doc, vid)
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		TopologyOps.delete_edge(_doc, eid)
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		TopologyOps.delete_face(_doc, fid)
	_selection.clear()
	_ctx.end_change()
	DebugLog.line("[delete]")


# --- Signal handlers --------------------------------------------------------
func _on_cursor_moved(cell: Vector2i) -> void:
	_status.set_cursor_cell(cell)


func _on_view_changed() -> void:
	_status.set_zoom(_canvas.get_zoom())


func _on_selection_changed() -> void:
	_status.set_selection_count(_selection.count())


func _on_tool_selected(id: int) -> void:
	_tools.set_active(id)


func _on_color_changed(c: Color) -> void:
	_ctx.color = c


func _on_width_changed(w: int) -> void:
	_ctx.width = w


func _on_layer_add() -> void:
	_ctx.begin_change()
	var id := _doc.layers.add()
	_ctx.end_change()
	_set_active_layer(id)
	_refresh_layers()


func _on_layer_delete(id: int) -> void:
	if _doc.layers.count() <= 1:
		return
	_ctx.begin_change()
	TopologyOps.delete_layer(_doc, id)
	_ctx.end_change()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()


func _on_layer_select(id: int) -> void:
	_set_active_layer(id)
	_refresh_layers()


func _on_layer_visibility(id: int, vis: bool) -> void:
	_doc.layers.set_visible(id, vis)
	_doc.emit_changed()


func _on_layer_move(id: int, delta: int) -> void:
	_ctx.begin_change()
	_doc.layers.reorder(id, _doc.layers.index_of(id) + delta)
	_ctx.end_change()
	_refresh_layers()


func _on_layer_rename(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	_doc.layers.rename(id, new_name)
	_refresh_layers()


# --- Helpers ----------------------------------------------------------------
func _after_model_change() -> void:
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	_refresh_status()


func _set_active_layer(id: int) -> void:
	_active_layer = id
	_ctx.active_layer = id
	var l := _doc.layers.get_layer(id)
	_status.set_active_layer(l.name if l != null else "")


func _top_layer() -> int:
	var order := _doc.layers.order()
	return order[order.size() - 1] if not order.is_empty() else 0


func _refresh_layers() -> void:
	_layers.refresh(_doc, _active_layer)


func _refresh_status() -> void:
	_status.set_zoom(_canvas.get_zoom())
	_status.set_selection_count(_selection.count())
	_status.set_canvas_size(_doc.canvas_cells)
	var l := _doc.layers.get_layer(_active_layer)
	_status.set_active_layer(l.name if l != null else "")
