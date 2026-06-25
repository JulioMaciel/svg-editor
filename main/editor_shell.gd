extends Control
## Top-level coordinator for the SVG asset editor — the only place that wires panels, tools, the
## document, and the canvas together (SRP: everything else stays decoupled). Owns the active
## AssetDocument + SelectionModel and builds the app layout. Phase 4 mounts the canvas + status
## bar; the toolbar / layers / color panels and tools mount into the reserved hosts in phase 5.

var _doc: AssetDocument
var _selection := SelectionModel.new()
var _active_layer: int = 0

var _canvas: CanvasView
var _status: StatusBar
var _toolbar_host: PanelContainer
var _right_host: VBoxContainer


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_ui()
	_new_document()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 0)
	add_child(root)

	_toolbar_host = PanelContainer.new()
	_toolbar_host.custom_minimum_size = Vector2(0, 36)
	root.add_child(_toolbar_host)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 0)
	root.add_child(body)

	_canvas = CanvasView.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.clip_contents = true
	body.add_child(_canvas)

	_right_host = VBoxContainer.new()
	_right_host.custom_minimum_size = Vector2(240, 0)
	body.add_child(_right_host)

	_status = StatusBar.new()
	root.add_child(_status)

	_canvas.set_selection(_selection)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_canvas.view_changed.connect(_on_view_changed)
	_selection.changed.connect(_on_selection_changed)


func _new_document() -> void:
	_doc = AssetDocument.new()
	_doc.canvas_cells = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, SettingsKeys.DEFAULT_GRID_CELLS)
	_doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	_active_layer = _doc.layers.order()[0]
	_canvas.set_document(_doc)
	_refresh_status()
	DebugLog.line("[doc] new (%d cells, %d px/cell)" % [_doc.canvas_cells, _doc.px_per_cell])


func _on_cursor_moved(cell: Vector2i) -> void:
	_status.set_cursor_cell(cell)


func _on_view_changed() -> void:
	_status.set_zoom(_canvas.get_zoom())


func _on_selection_changed() -> void:
	_status.set_selection_count(_selection.count())


func _refresh_status() -> void:
	_status.set_zoom(_canvas.get_zoom())
	_status.set_selection_count(_selection.count())
	_status.set_canvas_size(_doc.canvas_cells)
	var l := _doc.layers.get_layer(_active_layer)
	_status.set_active_layer(l.name if l != null else "")
