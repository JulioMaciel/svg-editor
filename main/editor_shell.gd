extends Control
## Top-level coordinator — the only place that wires the file bar, toolbar, panels, tools,
## document, and canvas together (SRP: everything else stays decoupled, talking through signals
## and ToolContext). Owns the active AssetDocument, SelectionModel, and History; handles file
## actions (new/open/save/export), session restore, and app-level keyboard commands.

var _doc: AssetDocument
var _selection := SelectionModel.new()
var _history := History.new()
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0
var _current_path := ""
var _dirty := false

var _canvas: CanvasView
var _status: StatusBar
var _toolbar: ToolBar
var _layers: LayersPanel
var _colors: ColorPanel
var _name_label := Label.new()
var _save_dialog: FileDialog
var _open_dialog: FileDialog
var _export_dialog: FileDialog


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_setup_tools()
	_new_document()
	_restore_last_document()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 0)
	add_child(root)

	root.add_child(_build_file_bar())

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

	_build_dialogs()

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


func _build_file_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	var hb := HBoxContainer.new()
	bar.add_child(hb)
	hb.add_child(_file_button("New", _new))
	hb.add_child(_file_button("Open", _open))
	hb.add_child(_file_button("Save", _save))
	hb.add_child(_file_button("Save As", _save_as))
	var sep := VSeparator.new()
	hb.add_child(sep)
	hb.add_child(_file_button("Export SVG →", _export))
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hb.add_child(_name_label)
	return bar


func _build_dialogs() -> void:
	var proj_filter := PackedStringArray(["*.svgart ; SVG Editor project"])
	var svg_filter := PackedStringArray(["*.svg ; SVG image"])
	_save_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save project", proj_filter)
	_save_dialog.file_selected.connect(_on_save_path)
	_open_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Open project", proj_filter)
	_open_dialog.file_selected.connect(_on_open_path)
	_export_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Export SVG to game assets", svg_filter)
	_export_dialog.file_selected.connect(_on_export_path)


func _make_file_dialog(mode: FileDialog.FileMode, title: String, filters: PackedStringArray) -> FileDialog:
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = mode
	fd.title = title
	fd.filters = filters
	fd.use_native_dialog = false
	fd.size = Vector2i(900, 600)
	add_child(fd)
	return fd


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
	_current_path = ""
	_dirty = false
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_refresh_layers()
	_refresh_status()
	_update_title()
	DebugLog.line("[doc] new (%d cells, %d px/cell)" % [_doc.canvas_cells, _doc.px_per_cell])


# --- File actions -----------------------------------------------------------
func _new() -> void:
	_new_document()


func _open() -> void:
	_open_dialog.current_dir = _projects_dir()
	_open_dialog.popup_centered()


func _save() -> void:
	if _current_path.is_empty():
		_save_as()
		return
	_write_project(_current_path)


func _save_as() -> void:
	_ensure_dir(_projects_dir())
	_save_dialog.current_dir = _projects_dir()
	_save_dialog.current_file = _doc.name + "." + DocumentIO.EXTENSION
	_save_dialog.popup_centered()


func _export() -> void:
	var target := _target_dir()
	_ensure_dir(target)
	_export_dialog.current_dir = target
	_export_dialog.current_file = _doc.name + ".svg"
	_export_dialog.popup_centered()


func _on_save_path(path: String) -> void:
	_current_path = path
	_doc.name = path.get_file().get_basename()
	_write_project(path)


func _on_open_path(path: String) -> void:
	_do_open(path)


func _on_export_path(path: String) -> void:
	var err := SvgWriter.write(_doc, path)
	if err == OK:
		Settings.set_string(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_LAST_SUBFOLDER, path.get_base_dir())
		DebugLog.line("[export] wrote %s" % path)
	else:
		DebugLog.line("[export] FAILED (%d) %s" % [err, path])


func _write_project(path: String) -> void:
	var err := DocumentIO.save(_doc, path)
	if err == OK:
		_dirty = false
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, path)
		_update_title()
		DebugLog.line("[io] saved %s" % path)
	else:
		DebugLog.line("[io] save FAILED (%d) %s" % [err, path])


func _do_open(path: String) -> void:
	var loaded := DocumentIO.open(path)
	if loaded == null:
		DebugLog.line("[io] open FAILED %s" % path)
		return
	_doc = loaded
	_ctx.doc = _doc
	_history.clear()
	_selection.clear()
	_current_path = path
	_dirty = false
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_refresh_layers()
	_refresh_status()
	_update_title()
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, path)
	DebugLog.line("[io] opened %s" % path)


func _restore_last_document() -> void:
	var last := Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "")
	if not last.is_empty() and FileAccess.file_exists(last):
		_do_open(last)


# --- Keyboard ---------------------------------------------------------------
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var handled := true
	if k.ctrl_pressed and k.keycode == KEY_N:
		_new()
	elif k.ctrl_pressed and k.keycode == KEY_O:
		_open()
	elif k.ctrl_pressed and k.keycode == KEY_S and k.shift_pressed:
		_save_as()
	elif k.ctrl_pressed and k.keycode == KEY_S:
		_save()
	elif k.ctrl_pressed and k.keycode == KEY_E:
		_export()
	elif k.ctrl_pressed and k.keycode == KEY_Z and not k.shift_pressed:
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
	_dirty = true
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	_refresh_status()
	_update_title()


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


func _update_title() -> void:
	var mark := "*" if _dirty else ""
	var label := "%s%s" % [_doc.name, mark]
	_name_label.text = label
	var win := get_window()
	if win != null:
		win.title = "SVG Editor — " + label


func _file_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


func _projects_dir() -> String:
	return SettingsKeys.DEFAULT_PROJECTS_DIR


func _target_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_TARGET_DIR, SettingsKeys.DEFAULT_TARGET_DIR)


func _ensure_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
