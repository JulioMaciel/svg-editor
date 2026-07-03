extends Control
## Top-level coordinator — the only place that wires the file bar, toolbar, panels, tools, document,
## and canvas together (SRP: everything else stays decoupled, talking through signals and
## ToolContext). Owns the active AssetDocument, SelectionModel, and History; handles file actions,
## session restore, and app-level keyboard commands (tools/modes, undo/redo, delete, nudge).

const DOUBLE_PRESS_MS := 350  # window for a quick double-tap (GG) to register
const AUTOSAVE_DELAY_SEC := 1.0  # idle time after the last edit before the debounced write fires

# Fixed palette tried in order for a freshly-created recipe's starting marker color — `add()`
# needs *some* color and the user can immediately repick via the field row anyway.
const _NEW_RECIPE_PALETTE: Array[Color] = [
	Color(0.5, 0.5, 0.5), Color(0.8, 0.2, 0.2), Color(0.2, 0.8, 0.2), Color(0.2, 0.2, 0.8),
	Color(0.8, 0.8, 0.2), Color(0.8, 0.2, 0.8), Color(0.2, 0.8, 0.8), Color(0.6, 0.4, 0.2),
]

var _doc: AssetDocument
var _selection := SelectionModel.new()
var _history := History.new()
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0
var _current_path := ""
var _dirty := false
var _last_g_ms := -100000
var _last_a_ms := -100000
var _mirror_on := false  # live Mirror mode: the slave half is rebuilt as a mirror of the master half

var _recolor: RecolorSession
var _border_apply: BorderApplySession
var _gradient_edit: GradientEditSession
var _gradient_baker: GradientBaker
var _editing_gradient_face_id := -1  # face whose gradient a popup session (below) is editing
var _editing_gradient_stop_idx := -1  # -1: no popup-driven single-stop color edit in progress

var _shortcuts := ShortcutMap.new()
var _dispatch: Dictionary[StringName, Callable] = {}

var _canvas: CanvasView
var _canvas_host: Control  # fixed-size host around _canvas — see _panel_reference_px()
var _canvas_cell_px: int = 0  # tracks current base_cell_px for window-fit math
var _root_ui: VBoxContainer  # whole-UI container; its combined min size floors window-fit
var _status: StatusBar
var _toolbar: ToolBar
var _filesystem: FileSystemPanel
var _layers: LayersPanel
var _colors: ColorPanel
var _borders: BordersPanel
var _textures: TexturePanel
var _reference: ReferencePanel
var _preview: PreviewDock
var _preview_renderer: GamePreviewRenderer
var _texture_baker: TextureBaker
var _texture_library: TextureLibrary
var _border_library: BorderStyleLibrary
var _editing_border_id := -1
var _border_edit_original: Dictionary = {}
var _border_lib_dirty := false
var _border_autosave_timer: Timer
var _color_popup: ColorEditPopup
var _shape_picker: ShapePickerPopup
var _canvas_size_popup: CanvasSizePopup
var _shortcuts_dialog: ShortcutsDialog
var _settings_dialog: SettingsDialog
var _name_label := Label.new()
var _save_dialog: FileDialog
var _open_dialog: FileDialog
var _export_dialog: FileDialog
var _autosave_timer: Timer

# Ribbon-toggled workspaces — see CLAUDE.md "Texturized colors" / the Draw <-> Textures switch.
var _draw_view: Control
var _draw_btn: Button
var _textures_view: Control
var _tex_btn: Button
var _texture_graph: TextureGraphEditor
var _textures_dock: TexturePanel
var _editing_recipe_id := -1
var _texture_lib_dirty := false
var _texture_autosave_timer: Timer


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shortcuts.load()
	_dispatch = _build_dispatch()
	_setup_textures()
	_setup_borders()
	_gradient_baker = GradientBaker.new()
	_setup_preview()
	_build_ui()
	_setup_tools()
	_setup_autosave()
	_new_document()
	_restore_last_document()
	_restore_window_state()
	get_tree().set_auto_accept_quit(false)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_window_state()
		_flush_autosave()
		_flush_texture_autosave()
		_flush_border_autosave()
		get_tree().quit()


## Reapplies the previous session's window size/position (windowed mode) or maximized state.
func _restore_window_state() -> void:
	var win := get_window()
	var maximized := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, false)
	if maximized:
		win.mode = Window.MODE_MAXIMIZED
		return
	var size := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, Vector2i.ZERO)
	if size.x > 0 and size.y > 0:
		win.size = size
	var position := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, Vector2i(-1, -1))
	if position.x >= 0 and position.y >= 0:
		win.position = position
	_ensure_window_fits_ui()


## Persists current window geometry so the next session reopens at the same size/position.
## Maximized windows only persist the maximized flag — their reported size/position are the
## maximized geometry, not the windowed one to restore to.
func _save_window_state() -> void:
	var win := get_window()
	var maximized := win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, maximized)
	if not maximized:
		Settings.set_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, win.size)
		Settings.set_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, win.position)


## The canvas panel's reference cell count: the Settings-configured "default new-doc size" (32 out
## of the box) — NOT the currently open document's own canvas_cells, which must never drive the
## panel's size (see _fit_zoom_to_canvas).
func _panel_reference_cells() -> int:
	return Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, SettingsKeys.DEFAULT_GRID_CELLS)


## The canvas panel's fixed on-screen size in pixels: the reference cell count at 1:1 zoom.
func _panel_reference_px() -> float:
	return float(_panel_reference_cells() * _canvas_cell_px)


## Resizes the fixed canvas-panel host to match the current reference cells/px-per-cell (only
## changes when the user edits the "default cells" or "canvas zoom base" Settings, never when a
## document's own canvas_cells changes), then makes sure the window is still big enough for it.
func _refresh_canvas_panel_size() -> void:
	var px := _panel_reference_px()
	_canvas_host.custom_minimum_size = Vector2(px, px)
	_ensure_window_fits_ui()


## Fits CanvasView's zoom so the document's actual grid (whatever size it is) renders at exactly
## the same physical footprint as the reference cell count at 1:1 — i.e. the canvas panel always
## *looks* like a `_panel_reference_cells()`-cell grid, however many cells the doc really has.
## This is what keeps the fixed-size panel showing the whole grid: never resize the panel/window
## for a canvas-size change, only compensate zoom.
func _fit_zoom_to_canvas() -> void:
	if _doc.canvas_cells > 0:
		_canvas.set_zoom(float(_panel_reference_cells()) / float(_doc.canvas_cells))


## Grows the window (never shrinks it) so it's at least big enough for the whole UI's own combined
## minimum size (toolbar/docks/the fixed-size canvas panel) — NEVER based on the document's
## canvas_cells, which only ever changes CanvasView's zoom (_fit_zoom_to_canvas), not any panel/
## window size. No-ops when maximized or fullscreen, since those already give the UI all the
## screen has to offer. Deferred one frame so layout has settled before sampling the minimum size.
func _ensure_window_fits_ui() -> void:
	var win := get_window()
	if win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN:
		return
	await get_tree().process_frame
	var min_ui := _root_ui.get_combined_minimum_size()
	win.size.x = maxi(win.size.x, maxi(400, roundi(min_ui.x)))
	win.size.y = maxi(win.size.y, maxi(400, roundi(min_ui.y)))


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 0)
	add_child(root)
	_root_ui = root

	root.add_child(_build_file_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 0)
	root.add_child(body)

	_draw_view = _build_draw_view()
	body.add_child(_draw_view)

	_textures_view = _build_textures_view()
	_textures_view.visible = false
	body.add_child(_textures_view)

	_status = StatusBar.new()
	root.add_child(_status)

	_build_dialogs()

	_color_popup = ColorEditPopup.new()
	add_child(_color_popup)
	_color_popup.color_previewed.connect(_on_popup_color_preview)
	_color_popup.color_committed.connect(_on_recolor_commit)
	_color_popup.edit_cancelled.connect(_on_recolor_cancel)
	_color_popup.width_previewed.connect(_on_popup_width_preview)
	_color_popup.sketch_previewed.connect(_on_popup_sketch_preview)
	_color_popup.border_committed.connect(_on_border_committed)
	_color_popup.border_cancelled.connect(_on_border_cancelled)

	_shape_picker = ShapePickerPopup.new()
	add_child(_shape_picker)
	_shape_picker.shape_chosen.connect(_on_shape_chosen)

	_canvas_size_popup = CanvasSizePopup.new()
	add_child(_canvas_size_popup)
	_canvas_size_popup.size_chosen.connect(_on_canvas_size_chosen)

	_shortcuts_dialog = ShortcutsDialog.new()
	add_child(_shortcuts_dialog)
	_shortcuts_dialog.setup(_shortcuts)
	_shortcuts_dialog.rebind_requested.connect(_on_rebind)
	_shortcuts_dialog.reset_requested.connect(_on_reset_shortcut)
	_shortcuts_dialog.reset_all_requested.connect(_on_reset_shortcuts)

	_settings_dialog = SettingsDialog.new()
	add_child(_settings_dialog)
	_settings_dialog.grid_cells_changed.connect(_on_grid_cells_changed)
	_settings_dialog.px_per_cell_changed.connect(_on_px_per_cell_changed)
	_settings_dialog.canvas_px_changed.connect(_on_canvas_px_changed)
	_settings_dialog.target_dir_changed.connect(_on_target_dir_changed)
	_settings_dialog.debug_log_changed.connect(_on_debug_log_changed)
	_settings_dialog.curve_snap_changed.connect(_on_curve_snap_changed)
	_settings_dialog.curved_faces_changed.connect(_on_curved_faces_changed)
	_settings_dialog.shortcuts_requested.connect(_open_shortcuts)

	_canvas.set_selection(_selection)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_canvas.view_changed.connect(_on_view_changed)
	_canvas.middle_clicked.connect(_on_canvas_middle_clicked)
	_selection.changed.connect(_on_selection_changed)

	_toolbar.action_selected.connect(_on_toolbar)
	_toolbar.settings_requested.connect(_open_settings)
	_toolbar.add_options_requested.connect(_open_shape_picker)
	_toolbar.canvas_size_requested.connect(_open_canvas_size_popup)
	_toolbar.refresh_keycaps(_shortcuts)
	_colors.set_defaults(
		Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, SettingsKeys.DEFAULT_PAINT_COLOR))
	_refresh_color_warning(_colors.get_color())
	_colors.color_changed.connect(_on_color_changed)
	_colors.gradient_type_changed.connect(_on_gradient_type_changed)
	_borders.refresh(_border_library)
	_borders.style_selected.connect(_on_border_style_selected)
	_borders.style_edit_requested.connect(_open_border_style_editor)
	_borders.style_delete_requested.connect(_on_border_style_delete_requested)
	_borders.new_style_requested.connect(_new_border_style)
	_textures.set_baker(_texture_baker)
	_textures.refresh(_texture_library)
	_textures.set_active(Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_ACTIVE_RECIPE, -1))
	_textures.recipe_selected.connect(_on_texture_recipe_selected)
	_textures.recipe_edit_requested.connect(_edit_texture)
	_textures.recipe_delete_requested.connect(_on_texture_recipe_delete_requested)
	_textures.recipe_rename_requested.connect(_on_texture_recipe_rename)
	_textures.new_texture_requested.connect(_new_texture)
	_textures_dock.set_baker(_texture_baker)
	_textures_dock.refresh(_texture_library)
	_textures_dock.recipe_selected.connect(_edit_texture)
	_textures_dock.recipe_edit_requested.connect(_edit_texture)
	_textures_dock.recipe_delete_requested.connect(_on_texture_recipe_delete_requested)
	_textures_dock.recipe_rename_requested.connect(_on_texture_recipe_rename)
	_textures_dock.new_texture_requested.connect(_new_texture)
	var texture_panel_columns := Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_COLUMNS, SettingsKeys.DEFAULT_TEXTURE_PANEL_COLUMNS)
	var texture_panel_size := Settings.get_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_SIZE, SettingsKeys.DEFAULT_TEXTURE_PANEL_SIZE)
	_textures.set_display_settings(texture_panel_columns, texture_panel_size)
	_textures_dock.set_display_settings(texture_panel_columns, texture_panel_size)
	_textures.display_settings_changed.connect(_on_texture_panel_display_settings_changed)
	_textures_dock.display_settings_changed.connect(_on_texture_panel_display_settings_changed)
	_texture_graph.changed.connect(_on_texture_graph_changed)
	_texture_graph.layout_changed.connect(_on_texture_layout_changed)
	_reference.reference_visibility_changed.connect(_on_ref_visibility)
	_reference.opacity_changed.connect(_on_ref_opacity)
	_reference.clear_requested.connect(_on_ref_clear)
	_preview.states_changed.connect(_on_preview_states_changed)
	_layers.add_requested.connect(_on_layer_add)
	_layers.delete_requested.connect(_on_layer_delete)
	_layers.select_requested.connect(_on_layer_select)
	_layers.visibility_set.connect(_on_layer_visibility)
	_layers.lock_set.connect(_on_layer_lock)
	_layers.rename_requested.connect(_on_layer_rename)
	_layers.reorder_requested.connect(_on_layer_reorder)
	_filesystem.open_requested.connect(_do_open)
	_filesystem.new_requested.connect(_new)
	_filesystem.refresh_requested.connect(_refresh_filesystem)
	_filesystem.rename_requested.connect(_on_fs_rename)
	_filesystem.delete_requested.connect(_on_fs_delete)


## The SVG drawing workspace: left tool column, central canvas, right dock (Layers/Color/
## Reference), and its own Textures dock — everything the app showed before the Textures workspace
## existed, plus a dedicated column for the recipe list (it wants more room for thumbnails than the
## shared dock has to spare).
func _build_draw_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	var files_dock := PanelContainer.new()
	files_dock.custom_minimum_size = Vector2(200, 0)
	_filesystem = FileSystemPanel.new()
	_filesystem.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files_dock.add_child(_filesystem)
	view.add_child(files_dock)

	_toolbar = ToolBar.new()
	_toolbar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(_toolbar)

	# The canvas panel has a FIXED size (the default grid-cells count at 1:1 zoom) — it never grows
	# or shrinks with the document's actual canvas_cells; CanvasResize/_on_grid_cells_changed instead
	# compensate CanvasView's zoom so the (possibly bigger/smaller) grid still fits this same panel.
	# SIZE_SHRINK_CENTER (not EXPAND_FILL) keeps it from stretching to fill extra window space.
	_canvas_host = Control.new()
	_canvas_host.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_canvas_host.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_canvas_host.clip_contents = true
	view.add_child(_canvas_host)

	_canvas = CanvasView.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas_host.add_child(_canvas)
	_canvas_cell_px = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX)
	_canvas.set_base_cell_px(float(_canvas_cell_px))
	_refresh_canvas_panel_size()
	_canvas.set_texture_resolver(_texture_library, _texture_baker)
	_canvas.set_gradient_baker(_gradient_baker)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(250, 0)
	view.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_layers = LayersPanel.new()
	_layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(_layers)
	_colors = ColorPanel.new()
	right_vb.add_child(_colors)
	_borders = BordersPanel.new()
	right_vb.add_child(_borders)
	_reference = ReferencePanel.new()
	right_vb.add_child(_reference)

	var textures_dock := PanelContainer.new()
	textures_dock.custom_minimum_size = Vector2(160, 0)  # floor only — width otherwise auto-fits content
	view.add_child(textures_dock)
	_textures = TexturePanel.new()
	textures_dock.add_child(_textures)

	var preview_dock := PanelContainer.new()
	preview_dock.custom_minimum_size = Vector2(160, 0)  # floor only — width otherwise auto-fits content
	view.add_child(preview_dock)
	_preview = PreviewDock.new()
	preview_dock.add_child(_preview)

	return view


## The Textures workspace (ribbon-toggled): a node-graph editor for the active recipe, plus its
## own recipe-list dock (the same TexturePanel component the draw view uses for paint-picking) —
## click a row or its ✎ to load that recipe into the graph editor, "New texture…" creates+loads a
## blank one. Edits autosave straight into the (game-wide) TextureLibrary — see TextureGraphEditor.
func _build_textures_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	_texture_graph = TextureGraphEditor.new()
	view.add_child(_texture_graph)

	var right := PanelContainer.new()
	right.custom_minimum_size = Vector2(250, 0)
	view.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_textures_dock = TexturePanel.new()
	_textures_dock.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(_textures_dock)

	# Live preview of the recipe being edited, pinned below the recipe list — moved out of the graph
	# editor's header bar (see TextureGraphEditor.get_preview_control) so the toolbar stays compact.
	right_vb.add_child(ThemeProvider.make_divider())
	right_vb.add_child(ThemeProvider.make_header("Preview"))
	var preview_host := CenterContainer.new()
	preview_host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	preview_host.add_child(_texture_graph.get_preview_control())
	right_vb.add_child(preview_host)

	return view


func _build_file_bar() -> PanelContainer:
	var bar := PanelContainer.new()
	var hb := HBoxContainer.new()
	bar.add_child(hb)

	var view_group := ButtonGroup.new()
	_draw_btn = _view_button("Draw", view_group, func() -> void: _set_view(false))
	_draw_btn.button_pressed = true
	hb.add_child(_draw_btn)
	_tex_btn = _view_button("Textures", view_group, func() -> void: _set_view(true))
	hb.add_child(_tex_btn)
	hb.add_child(VSeparator.new())

	hb.add_child(_file_button("New", _new))
	hb.add_child(_file_button("Open", _open))
	hb.add_child(_file_button("Save As", _save_as))
	hb.add_child(VSeparator.new())
	hb.add_child(_file_button("Export SVG →", _export))
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hb.add_child(_name_label)
	return bar


## A ribbon workspace-switch toggle — accent-highlighted when active, like ToolBar's tool buttons.
func _view_button(text: String, group: ButtonGroup, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.toggle_mode = true
	b.button_group = group
	b.focus_mode = Control.FOCUS_NONE
	# Pad the accent style to match a normal button's text inset, so the active toggle's label keeps
	# the same width/position as the inactive one (no jump, no clipped "Draw" -> "Dra").
	var active := ThemeProvider.make_tool_active_style()
	active.content_margin_left = 10.0
	active.content_margin_right = 10.0
	active.content_margin_top = 4.0
	active.content_margin_bottom = 4.0
	b.add_theme_stylebox_override(&"pressed", active)
	b.add_theme_stylebox_override(&"hover_pressed", active)
	b.pressed.connect(cb)
	return b


## Switches the central+docked area between the Draw workspace (canvas + tool column + Layers/
## Color/Texture-pick/Reference dock) and the Textures workspace (node-graph editor + recipe-list
## dock). Entering Textures with nothing loaded yet auto-loads the first library recipe, if any.
func _set_view(textures: bool) -> void:
	_draw_view.visible = not textures
	_textures_view.visible = textures
	_draw_btn.button_pressed = not textures
	_tex_btn.button_pressed = textures
	if textures and _editing_recipe_id == -1 and _texture_library.size() > 0:
		_edit_texture(_texture_library.ids()[0])
	if not textures:
		_request_preview()  # catch up on any texture edits made while the Draw view was hidden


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
	_ctx.curve_snap = Settings.get_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_CURVE_SNAP, SettingsKeys.DEFAULT_CURVE_SNAP)
	_ctx.model_changed.connect(_after_model_change)
	_recolor = RecolorSession.new(_ctx)
	_border_apply = BorderApplySession.new(_ctx)
	_gradient_edit = GradientEditSession.new(_ctx)
	var active_style := Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BORDER_STYLE, -1)
	if active_style != -1 and not _border_library.has(active_style):
		active_style = -1
	_set_active_border_style(active_style)
	_tools = ToolController.new(_ctx)
	_tools.connect_canvas(_canvas)
	_tools.changed.connect(_refresh_tool_ui)
	_tools.add_tool().shape_type_changed.connect(_on_add_shape_type_changed)
	_tools.add_tool().set_shape_type(Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, ShapeTypes.Type.SQUARE))
	_toolbar.set_add_shape_glyph(_tools.add_tool().shape_type)
	_tools.paint_tool().stop_color_edit_requested.connect(_on_stop_color_edit_requested)
	_refresh_tool_ui()


## Loads the (game-wide, not per-document) texture library and starts the offscreen baker that
## renders each recipe's live canvas preview — see CLAUDE.md "Texturized colors".
func _setup_textures() -> void:
	_texture_baker = TextureBaker.new()
	add_child(_texture_baker)
	_texture_library = TextureLibraryIO.open(_texture_library_path())


## Loads the (game-wide, not per-document) border style library — see CLAUDE.md "Border styles".
## Seeds one default style if the file is missing/empty so there's always something to paint with.
func _setup_borders() -> void:
	_border_library = BorderStyleLibraryIO.open(_border_library_path())
	_border_library.seed_default_if_empty()


## Starts the offscreen game-faithful preview renderer (see GamePreviewRenderer) that backs the
## Preview dock — built before _build_ui() so the dock's PreviewDock can wire its `rendered`
## signal as soon as it exists.
func _setup_preview() -> void:
	_preview_renderer = GamePreviewRenderer.new()
	add_child(_preview_renderer)
	_preview_renderer.rendered.connect(_on_preview_rendered)


## Re-renders the game-faithful Preview dock — no-op while the Textures workspace is active (its
## Draw canvas isn't visible, so a render would be wasted; _set_view catches up when it returns).
## Renders one image per distinct resolution scale any open Preview row has picked.
func _request_preview() -> void:
	if _textures_view.visible:
		return
	_preview_renderer.request(_doc, _texture_library, _preview.get_render_scales())


func _on_preview_rendered(scale: int, tex: ImageTexture) -> void:
	_preview.set_texture_for_scale(scale, tex, tex.get_width())


func _on_preview_states_changed(states: Array[Dictionary]) -> void:
	_doc.preview_states = states
	_dirty = true
	_schedule_autosave()
	_request_preview()  # a row may have switched to a resolution scale not yet rendered


func _setup_autosave() -> void:
	_autosave_timer = Timer.new()
	_autosave_timer.one_shot = true
	_autosave_timer.wait_time = AUTOSAVE_DELAY_SEC
	add_child(_autosave_timer)
	_autosave_timer.timeout.connect(_flush_autosave)

	_texture_autosave_timer = Timer.new()
	_texture_autosave_timer.one_shot = true
	_texture_autosave_timer.wait_time = AUTOSAVE_DELAY_SEC
	add_child(_texture_autosave_timer)
	_texture_autosave_timer.timeout.connect(_flush_texture_autosave)

	_border_autosave_timer = Timer.new()
	_border_autosave_timer.one_shot = true
	_border_autosave_timer.wait_time = AUTOSAVE_DELAY_SEC
	add_child(_border_autosave_timer)
	_border_autosave_timer.timeout.connect(_flush_border_autosave)


func _new_document() -> void:
	_save()  # flush any pending autosave for the outgoing doc before it's replaced
	_doc = AssetDocument.new()
	_doc.canvas_cells = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, SettingsKeys.DEFAULT_GRID_CELLS)
	_doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	_doc.curved_faces = Settings.get_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, SettingsKeys.DEFAULT_CURVED_FACES)
	_current_path = _unique_new_path()
	_doc.name = _current_path.get_file().get_basename()
	_ctx.doc = _doc
	_history.clear()
	_selection.clear()
	_dirty = false
	_set_mirror_off()
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_fit_zoom_to_canvas()
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_preview.set_states(_doc.preview_states)
	_request_preview()
	_refresh_filesystem()
	DebugLog.line("[doc] new (%d cells, %d px/cell)" % [_doc.canvas_cells, _doc.px_per_cell])


# --- File actions -----------------------------------------------------------
func _new() -> void:
	_new_document()
	_ensure_window_fits_ui()


func _open() -> void:
	_open_dialog.current_dir = _projects_dir()
	_open_dialog.popup_centered()


## Ctrl+S: not exposed as a button (the app autosaves), but forces the pending debounced write to
## happen right now instead of waiting out AUTOSAVE_DELAY_SEC.
func _save() -> void:
	_autosave_timer.stop()
	_flush_autosave()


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
	_refresh_filesystem()


func _on_open_path(path: String) -> void:
	_do_open(path)


func _on_export_path(path: String) -> void:
	var err := SvgWriter.write(_doc, path)
	if err == OK:
		Settings.set_string(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_LAST_SUBFOLDER, path.get_base_dir())
		DebugLog.line("[export] wrote %s" % path)
		_export_textures()
	else:
		DebugLog.line("[export] FAILED (%d) %s" % [err, path])


## Re-exports the shared game-facing shader + marker registry alongside the SVG export — cheap and
## idempotent, so the game always has the contract matching the current texture library. Written
## under the export target's root (not the per-asset subfolder), since it's game-wide, not
## per-document — see CLAUDE.md "Texturized colors".
func _export_textures() -> void:
	var dir := _target_dir().path_join("textures")
	var err := TextureExport.write(_texture_library, dir)
	if err == OK:
		DebugLog.line("[export] textures -> %s" % dir)
	else:
		DebugLog.line("[export] textures FAILED (%d) %s" % [err, dir])


func _write_project(path: String) -> void:
	var err := DocumentIO.save(_doc, path)
	if err == OK:
		_dirty = false
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, path)
		_update_title()
		DebugLog.line("[io] saved %s" % path)
	else:
		DebugLog.line("[io] save FAILED (%d) %s" % [err, path])


## (Re)starts the debounce window — called on every edit so a burst of changes (e.g. a drag) writes
## once, AUTOSAVE_DELAY_SEC after the last one, instead of on every single mutation.
func _schedule_autosave() -> void:
	_autosave_timer.start()


func _flush_autosave() -> void:
	if _dirty:
		_ensure_dir(_current_path.get_base_dir())
		_write_project(_current_path)


func _do_open(path: String) -> void:
	_save()  # flush any pending autosave for the outgoing doc before it's replaced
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
	_set_mirror_off()
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_fit_zoom_to_canvas()
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_preview.set_states(_doc.preview_states)
	_request_preview()
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, path)
	_refresh_filesystem()
	_ensure_window_fits_ui()
	DebugLog.line("[io] opened %s" % path)


func _restore_last_document() -> void:
	var last := Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "")
	if not last.is_empty() and FileAccess.file_exists(last):
		_do_open(last)


# --- Keyboard ---------------------------------------------------------------
## App shortcuts are fully data-driven: the pressed key is resolved to an action id via the
## (rebindable, persisted) ShortcutMap, then dispatched to its handler. See ShortcutActions for the
## id registry and _build_dispatch for the id -> handler wiring.
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	var action := _shortcuts.resolve(k.get_keycode_with_modifiers())
	if action != &"" and _dispatch.has(action):
		_dispatch[action].call()
		get_viewport().set_input_as_handled()


## Maps every ShortcutActions id to the shell method that performs it. The single source the keyboard
## dispatch and the dispatch-coverage test rely on (every id in ShortcutActions.order() must appear).
func _build_dispatch() -> Dictionary[StringName, Callable]:
	var d: Dictionary[StringName, Callable] = {}
	d[ShortcutActions.FILE_NEW] = _new
	d[ShortcutActions.FILE_OPEN] = _open
	d[ShortcutActions.FILE_SAVE] = _save
	d[ShortcutActions.FILE_SAVE_AS] = _save_as
	d[ShortcutActions.FILE_EXPORT] = _export
	d[ShortcutActions.EDIT_UNDO] = _undo
	d[ShortcutActions.EDIT_REDO] = _redo
	d[ShortcutActions.REF_PASTE] = _paste_reference
	d[ShortcutActions.SEL_DELETE] = _delete_selected
	d[ShortcutActions.TOOL_ADD] = func() -> void: _add_key(true)
	d[ShortcutActions.MODE_VERTEX] = func() -> void: _on_toolbar(ToolBar.Btn.VERTEX)
	d[ShortcutActions.MODE_EDGE] = func() -> void: _on_toolbar(ToolBar.Btn.EDGE)
	d[ShortcutActions.MODE_FACE] = func() -> void: _on_toolbar(ToolBar.Btn.FACE)
	d[ShortcutActions.MODE_SHAPE] = func() -> void: _on_toolbar(ToolBar.Btn.SHAPE)
	d[ShortcutActions.MODE_CURVE] = func() -> void: _on_toolbar(ToolBar.Btn.CURVE)
	d[ShortcutActions.CURVE_CYCLE_KIND] = func() -> void: _tools.edit_tool().cycle_curve_kind()
	d[ShortcutActions.TOOL_PAINT] = func() -> void: _paint_key(true)  # double-tap opens the picker
	d[ShortcutActions.TOOL_GRADIENT] = func() -> void: _on_toolbar(ToolBar.Btn.GRADIENT)
	d[ShortcutActions.TOOL_REFERENCE] = func() -> void: _on_toolbar(ToolBar.Btn.REFERENCE)
	d[ShortcutActions.TOOL_LINE] = func() -> void: _on_toolbar(ToolBar.Btn.LINE)
	d[ShortcutActions.VIEW_TILING] = _toggle_tiling
	d[ShortcutActions.VIEW_MIRROR] = _toggle_mirror
	d[ShortcutActions.GESTURE_CANCEL] = _on_escape
	d[ShortcutActions.GESTURE_CONFIRM] = func() -> void: _tools.confirm_active()
	d[ShortcutActions.NUDGE_LEFT] = func() -> void: _nudge(Vector2i(-1, 0))
	d[ShortcutActions.NUDGE_RIGHT] = func() -> void: _nudge(Vector2i(1, 0))
	d[ShortcutActions.NUDGE_UP] = func() -> void: _nudge(Vector2i(0, -1))
	d[ShortcutActions.NUDGE_DOWN] = func() -> void: _nudge(Vector2i(0, 1))
	return d


# --- Escape cascade ----------------------------------------------------------
## ESC priority: (1) cancel in-progress gesture, (2) clear selection, (3) return to Edit tool.
func _on_escape() -> void:
	if _tools.cancel_active():
		return
	if not _selection.is_empty():
		_selection.clear()
		return
	if _tools.active_id() != -1:
		_tools.deactivate_all()


# --- Settings dialog ---------------------------------------------------------
func _open_settings() -> void:
	_settings_dialog.open(
		_doc.canvas_cells,
		_doc.px_per_cell,
		Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX),
		_target_dir(),
		Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true),
		_ctx.curve_snap,
		_doc.curved_faces)


func _on_grid_cells_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, v)
	_doc.canvas_cells = v
	_dirty = true
	_schedule_autosave()
	_fit_zoom_to_canvas()  # ref == v == doc.canvas_cells now, so this resets zoom to 1
	_refresh_canvas_panel_size()  # the reference cell count just changed, so the fixed panel must too
	_refresh_status()
	_request_preview()


func _on_px_per_cell_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, v)
	_doc.px_per_cell = v
	_dirty = true
	_schedule_autosave()
	_refresh_status()
	_request_preview()


func _on_canvas_px_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, v)
	_canvas_cell_px = v
	_canvas.set_base_cell_px(float(v))
	_refresh_canvas_panel_size()  # the panel's fixed px-per-reference-cell just changed


func _on_target_dir_changed(dir: String) -> void:
	Settings.set_string(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_TARGET_DIR, dir)


func _on_debug_log_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, on)
	DebugLog.set_enabled(on)


func _on_curve_snap_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_CURVE_SNAP, on)
	_ctx.curve_snap = on


## Like grid-cell/px-per-cell edits, this applies to the currently open document too, not just
## future new docs.
func _on_curved_faces_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, on)
	_doc.curved_faces = on
	_dirty = true
	_schedule_autosave()
	_canvas.queue_redraw()


# --- Shortcuts editor -------------------------------------------------------
func _open_shortcuts() -> void:
	_shortcuts_dialog.open()


func _on_rebind(action: StringName, combos: PackedInt32Array) -> void:
	_shortcuts.rebind(action, combos)
	_apply_shortcut_change()


func _on_reset_shortcut(action: StringName) -> void:
	_shortcuts.reset(action)
	_apply_shortcut_change()


func _on_reset_shortcuts() -> void:
	_shortcuts.reset_all()
	_apply_shortcut_change()


func _apply_shortcut_change() -> void:
	_shortcuts.save()
	_toolbar.refresh_keycaps(_shortcuts)
	_shortcuts_dialog.refresh()


## T toggles the seamless-tiling preview (8 faint wrapped copies of the art around the tile).
func _toggle_tiling() -> void:
	var on := _canvas.toggle_tiling_preview()
	_status.set_tiling(on)
	DebugLog.line("[view] tiling preview %s" % ("on" if on else "off"))


## M toggles live Mirror mode: a vertical symmetry axis through the canvas center. While on, the
## right (slave) half is rebuilt as a mirror of the left after every edit — you author the left and
## the right follows. Turning it on symmetrizes the current art (one undo step); turning it off just
## stops enforcing and leaves the baked, symmetric geometry. (To undo the initial symmetrize, toggle
## off — undo can't make the art asymmetric while the mode is enforcing it.)
func _toggle_mirror() -> void:
	_mirror_on = not _mirror_on
	_canvas.set_mirror_axis(_mirror_on, true, _mirror_axis_cell())
	_status.set_mirror(_mirror_on)
	if _mirror_on:
		_ctx.begin_change()
		_ctx.end_change()  # the model_changed chain symmetrizes the current art as one undo step
	DebugLog.line("[mirror] %s (axis x=%d)" % ["on" if _mirror_on else "off", _mirror_axis_cell()])


func _mirror_axis_cell() -> int:
	return _doc.canvas_cells / 2


## While Mirror mode is on, rebuild the slave half from the master after a model change (idempotent,
## so it's safe on every edit and on undo/redo). Runs before the UI refreshes so they see the result.
func _apply_mirror_if_on() -> void:
	if not _mirror_on:
		return
	TopologyOps.mirror_across_axis(_doc, true, _mirror_axis_cell())
	_doc.emit_changed()


func _set_mirror_off() -> void:
	_mirror_on = false
	_canvas.set_mirror_axis(false, true, _mirror_axis_cell())
	_status.set_mirror(false)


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
	var vertex_mode := _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.VERTEX
	_ctx.begin_change()
	if vertex_mode:
		for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
			TopologyOps.dissolve_vertex(_doc, vid)
	else:
		for fid in _selection.of_kind(SelectionModel.Kind.FACE):
			TopologyOps.delete_face(_doc, fid)
		for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
			TopologyOps.delete_edge(_doc, eid)
		for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
			TopologyOps.delete_vertex(_doc, vid)
	_selection.clear()
	_ctx.end_change()
	DebugLog.line("[delete]")


func _nudge(delta: Vector2i) -> void:
	var vset := _selected_vertex_set()
	if vset.is_empty():
		return
	_ctx.begin_change()
	for vid in vset:
		var id := int(vid)
		_doc.vertices.set_pos(id, _doc.vertices.get_pos(id) + delta)
	_ctx.end_change()


# --- Signal handlers --------------------------------------------------------
func _on_cursor_moved(cell: Vector2i) -> void:
	_status.set_cursor_cell(cell)


func _on_view_changed() -> void:
	_status.set_zoom(_canvas.get_zoom())


func _on_selection_changed() -> void:
	_status.set_selection_count(_selection.count())


## Right-click on the Add button: pop the shape picker next to it.
func _open_shape_picker(global_rect: Rect2) -> void:
	_shape_picker.open_near(global_rect)


## A pick from the shape picker becomes the active Add shape and switches to the Add tool.
func _on_shape_chosen(t: int) -> void:
	_tools.add_tool().set_shape_type(t)
	_on_toolbar(ToolBar.Btn.ADD)


## Click on the Size toolbar button: pop the canvas-size picker, offering only the current size's
## adjacent CanvasResize.SIZES entries.
func _open_canvas_size_popup(global_rect: Rect2) -> void:
	_canvas_size_popup.open_near(global_rect, CanvasResize.neighbors(_doc.canvas_cells))


## A pick from the canvas-size picker rescales the whole document to fit the new size, as one undo
## step (same shape as _toggle_mirror's symmetrize). Deliberately does NOT resize the window/panel
## — the panel is fixed-size (see _panel_reference_cells); _fit_zoom_to_canvas compensates zoom so
## the (now bigger/smaller) grid still renders at the same reference-cells footprint it always does.
func _on_canvas_size_chosen(cells: int) -> void:
	_ctx.begin_change()
	CanvasResize.apply(_doc, cells)
	_ctx.end_change()
	_fit_zoom_to_canvas()
	_dirty = true
	_schedule_autosave()
	_refresh_status()
	_request_preview()


## AddShapeTool changed shape (cycled or picked) — persist it and morph the toolbar glyph.
func _on_add_shape_type_changed(t: int) -> void:
	_toolbar.set_add_shape_glyph(t)
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, t)


func _on_toolbar(btn: int) -> void:
	match btn:
		ToolBar.Btn.ADD:
			_tools.set_active(ToolController.Id.ADD)
		ToolBar.Btn.VERTEX:
			_tools.set_edit_mode(EditTool.Mode.VERTEX)
		ToolBar.Btn.EDGE:
			_tools.set_edit_mode(EditTool.Mode.EDGE)
		ToolBar.Btn.FACE:
			_tools.set_edit_mode(EditTool.Mode.FACE)
		ToolBar.Btn.SHAPE:
			_tools.set_edit_mode(EditTool.Mode.SHAPE)
		ToolBar.Btn.CURVE:
			_tools.set_edit_mode(EditTool.Mode.CURVE)
		ToolBar.Btn.PAINT:
			_tools.set_active(ToolController.Id.PAINT)
		ToolBar.Btn.GRADIENT:
			_tools.set_active(ToolController.Id.GRADIENT)
		ToolBar.Btn.REFERENCE:
			_tools.set_active(ToolController.Id.REFERENCE)
		ToolBar.Btn.LINE:
			_tools.set_active(ToolController.Id.LINE)


## Pressing A activates Add; pressing it twice within DOUBLE_PRESS_MS cycles to the next shape
## (ShapeTypes.ORDER) instead of re-activating. Mirrors _paint_key's GG-opens-picker double-tap.
func _add_key(allow_double: bool) -> void:
	if allow_double:
		var now := Time.get_ticks_msec()
		if now - _last_a_ms <= DOUBLE_PRESS_MS:
			_last_a_ms = -100000  # consume, so a third A doesn't immediately re-trigger
			_tools.add_tool().cycle_shape_type()
			DebugLog.line("[add] cycle shape -> %s" % ShapeTypes.label(_tools.add_tool().shape_type))
			return
		_last_a_ms = now
	_on_toolbar(ToolBar.Btn.ADD)


## Any Paint binding (default G or B) activates Paint; pressing it twice within DOUBLE_PRESS_MS
## jumps on to Gradient instead (same as pressing U) -- the first press already switched to
## Paint, so a double-tap reads as "Paint, then Gradient". Opening the color popup is now a
## middle-click gesture (see _on_canvas_middle_clicked), not a keyboard one.
func _paint_key(allow_double: bool) -> void:
	if allow_double:
		var now := Time.get_ticks_msec()
		if now - _last_g_ms <= DOUBLE_PRESS_MS:
			_last_g_ms = -100000  # consume, so a third G doesn't immediately re-trigger
			_on_toolbar(ToolBar.Btn.GRADIENT)
			return
		_last_g_ms = now
	_on_toolbar(ToolBar.Btn.PAINT)


## Middle-click on the canvas: opens the color popup for whatever's directly under the cursor,
## anchored at the click. An edge linked to a border style edits that style live (see
## _open_border_style_editor) -- editing it propagates to every other edge sharing the style. A
## gradient face's body/axis is left alone (its stops are handled by the branch above -- clicking
## its body would otherwise clear the gradient via FaceStore.set_fill). Anything else recolorable
## opens a plain single-entity RecolorSession; nothing under the cursor falls back to editing the
## current paint color.
func _on_canvas_middle_clicked(at: Vector2) -> void:
	var hit := _canvas.pick_at_cursor()
	if hit["kind"] == SelectionModel.Kind.FACE:
		var fid: int = hit["id"]
		var f := _doc.faces.get_face(fid)
		if f != null and f.gradient != null:
			var stop := _canvas.pick_gradient_stop_at_cursor(fid)
			if stop["stop_idx"] != -1:
				_begin_stop_color_edit(fid, stop["stop_idx"], at)
			else:
				DebugLog.line("[gradient] middle-click no-op on gradient face f%d -- edit stops on-canvas" % fid)
			return
		if _recolor.begin([fid], []):
			_color_popup.edit(_recolor.seed_color(), at)
			DebugLog.line("[recolor] begin (face f%d, middle-click)" % fid)
		return
	if hit["kind"] == SelectionModel.Kind.EDGE:
		var eid: int = hit["id"]
		var e := _doc.edges.get_edge(eid)
		if e != null and e.style != -1:
			_open_border_style_editor(e.style, at)
			DebugLog.line("[border] edit style #%d (middle-click)" % e.style)
			return
		if _recolor.begin([], [eid]):
			_color_popup.edit(_recolor.seed_color(), at)
			DebugLog.line("[recolor] begin (edge e%d, middle-click)" % eid)
		return
	_colors.open_picker()
	DebugLog.line("[paint] color picker (middle-click, nothing under cursor)")


## Live-applies a color tweak to the style being edited and re-resolves it onto every linked edge
## — no history, mirrors RecolorSession.preview. Editing a single gradient stop's color (opened via
## PaintTool's on-canvas click) previews through GradientEditSession instead. Outside both of
## those, recolors the selection.
func _on_popup_color_preview(c: Color) -> void:
	if _editing_gradient_stop_idx != -1:
		var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
		stops[_editing_gradient_stop_idx].color = c
		_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
		return
	if _editing_border_id == -1:
		_recolor.preview(c)
		return
	var s := _border_library.get_style(_editing_border_id)
	if s != null:
		s.color = c
		_resolve_style_to_edges(_editing_border_id)


## Live-applies a width tweak to the style being edited (border-style mode only — the plain
## fill/stroke recolor popup has no width field).
func _on_popup_width_preview(w: int) -> void:
	if _editing_border_id == -1:
		return
	var s := _border_library.get_style(_editing_border_id)
	if s != null:
		s.width = w
		_resolve_style_to_edges(_editing_border_id)


## Live-applies a roughness/bowing/passes tweak to the style being edited — same shape as
## _on_popup_width_preview, border-style mode only.
func _on_popup_sketch_preview(roughness: float, bowing: float, passes: int) -> void:
	if _editing_border_id == -1:
		return
	var s := _border_library.get_style(_editing_border_id)
	if s != null:
		s.roughness = roughness
		s.bowing = bowing
		s.sketch_passes = passes
		_resolve_style_to_edges(_editing_border_id)


func _on_recolor_commit(c: Color) -> void:
	if _editing_gradient_stop_idx != -1:
		var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
		stops[_editing_gradient_stop_idx].color = c
		_gradient_edit.commit(_gradient_edit.seed_kind(), stops)
		_editing_gradient_face_id = -1
		_editing_gradient_stop_idx = -1
		return
	_recolor.commit(c)


func _on_recolor_cancel() -> void:
	if _editing_gradient_stop_idx != -1:
		_gradient_edit.cancel()
		_editing_gradient_face_id = -1
		_editing_gradient_stop_idx = -1
		return
	_recolor.cancel()


func _on_gradient_type_changed(kind: int) -> void:
	_ctx.gradient.kind = kind


## PaintTool.stop_color_edit_requested (a click-without-drag on an existing gradient stop marker,
## on-canvas) — opens the plain color popup seeded with just that stop's color, anchored at the
## current cursor position (the signal carries no screen position of its own).
func _on_stop_color_edit_requested(face_id: int, idx: int) -> void:
	_begin_stop_color_edit(face_id, idx, _canvas.get_global_mouse_position())


## Shared by _on_stop_color_edit_requested (left-click-no-drag on a stop) and
## _on_canvas_middle_clicked (middle-click on a stop) — opens the plain color popup for just that
## stop's color, anchored at `at`; commit/cancel route through GradientEditSession via
## _editing_gradient_stop_idx (see _on_popup_color_preview / _on_recolor_commit / _on_recolor_cancel).
func _begin_stop_color_edit(face_id: int, idx: int, at: Vector2) -> void:
	if not _gradient_edit.begin(face_id):
		return
	_editing_gradient_face_id = face_id
	_editing_gradient_stop_idx = idx
	_color_popup.edit(_gradient_edit.seed_stops()[idx].color, at)


func _clone_gradient_stops(stops: Array[FaceGradient.Stop]) -> Array[FaceGradient.Stop]:
	var out: Array[FaceGradient.Stop] = []
	for s in stops:
		out.append(s.clone())
	return out


## Opens the border-style popup for `id`, anchored at `at` — snapshots the original so Esc can
## roll back, then every preview tick re-resolves the style's color/width onto every edge that
## links to it (live, no document undo — see _resolve_style_to_edges).
func _open_border_style_editor(id: int, at: Vector2 = Vector2(-1, -1)) -> void:
	var s := _border_library.get_style(id)
	if s == null:
		return
	_editing_border_id = id
	_border_edit_original = {"name": s.name, "color": s.color, "width": s.width,
		"roughness": s.roughness, "bowing": s.bowing, "sketch_passes": s.sketch_passes}
	_color_popup.edit_border(s.name, s.color, s.width, s.roughness, s.bowing, s.sketch_passes, at)


## Lands the style edit: finalizes name/color/width, re-resolves every linked edge, marks both the
## document (cached stroke/width changed) and the border library dirty. Style edits aren't pushed
## onto the document's undo stack — same as a texture recipe re-bake.
func _on_border_committed(name: String, c: Color, w: int, roughness: float, bowing: float, passes: int) -> void:
	var id := _editing_border_id
	_editing_border_id = -1
	var s := _border_library.get_style(id)
	if s == null:
		return
	s.name = name
	s.color = c
	s.width = w
	s.roughness = roughness
	s.bowing = bowing
	s.sketch_passes = passes
	_resolve_style_to_edges(id)
	_dirty = true
	_schedule_autosave()
	_mark_border_dirty()
	_borders.refresh(_border_library)
	_borders.set_active(_ctx.border_style)
	DebugLog.line("[border] style #%d updated" % id)


## Esc: rolls the style back to its pre-edit snapshot and re-resolves linked edges back.
func _on_border_cancelled() -> void:
	var id := _editing_border_id
	_editing_border_id = -1
	var s := _border_library.get_style(id)
	if s != null and not _border_edit_original.is_empty():
		s.name = _border_edit_original["name"]
		s.color = _border_edit_original["color"]
		s.width = _border_edit_original["width"]
		s.roughness = _border_edit_original["roughness"]
		s.bowing = _border_edit_original["bowing"]
		s.sketch_passes = _border_edit_original["sketch_passes"]
		_resolve_style_to_edges(id)
	_borders.refresh(_border_library)
	_borders.set_active(_ctx.border_style)


## Copies style `id`'s current color/width onto every edge linking to it and redraws — the live
## link that makes editing a style update everywhere it's used.
func _resolve_style_to_edges(id: int) -> void:
	var s := _border_library.get_style(id)
	if s == null:
		return
	for eid in _doc.edges.ids():
		var e := _doc.edges.get_edge(eid)
		if e.style == id:
			e.stroke = s.color
			e.width = s.width
			e.roughness = s.roughness
			e.bowing = s.bowing
			e.sketch_passes = s.sketch_passes
	_doc.emit_changed()
	if _ctx.border_style == id:
		_ctx.stroke_color = s.color
		_ctx.width = s.width
		_ctx.roughness = s.roughness
		_ctx.bowing = s.bowing
		_ctx.sketch_passes = s.sketch_passes


## Ctrl+V: adopts the clipboard image as the tracing reference (replaces any existing one). A no-op
## if the clipboard holds no image. One undo step.
func _paste_reference() -> void:
	if not DisplayServer.clipboard_has_image():
		return
	var img := DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		return
	_ctx.begin_change()
	_doc.reference.set_from_image(img, _doc.canvas_cells)
	_ctx.end_change()
	DebugLog.line("[reference] pasted %dx%d image" % [img.get_width(), img.get_height()])


## Visibility/opacity are live view tweaks (like layer visibility) — not their own undo step.
func _on_ref_visibility(on: bool) -> void:
	_doc.reference.visible = on
	_doc.emit_changed()


func _on_ref_opacity(v: float) -> void:
	_doc.reference.opacity = v
	_doc.emit_changed()


func _on_ref_clear() -> void:
	if _doc.reference.is_empty():
		return
	_ctx.begin_change()
	_doc.reference = ReferenceImage.new()
	_ctx.end_change()


func _refresh_reference() -> void:
	var ref := _doc.reference
	_reference.set_state(ref.visible, ref.opacity, not ref.is_empty())


func _refresh_tool_ui() -> void:
	var btn := _current_btn()
	if btn == -1:
		_toolbar.clear_active()
	else:
		_toolbar.set_active(btn)
	# Vertices only make sense as a topology-editing affordance -- show them solely in Edit
	# tool's Vertex mode; every other mode/tool (Edge/Face/Shape/Curve, Paint/Gradient, Add,
	# Line, Reference) just clutters the canvas with them.
	var show_vertices := _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.VERTEX
	_canvas.set_show_vertices(show_vertices)
	_canvas.clear_hover()


func _current_btn() -> int:
	var id := _tools.active_id()
	if id == -1:
		return -1
	if id == ToolController.Id.ADD:
		return ToolBar.Btn.ADD
	if id == ToolController.Id.PAINT:
		return ToolBar.Btn.PAINT
	if id == ToolController.Id.GRADIENT:
		return ToolBar.Btn.GRADIENT
	if id == ToolController.Id.REFERENCE:
		return ToolBar.Btn.REFERENCE
	if id == ToolController.Id.LINE:
		return ToolBar.Btn.LINE
	match _tools.edit_mode():
		EditTool.Mode.VERTEX:
			return ToolBar.Btn.VERTEX
		EditTool.Mode.EDGE:
			return ToolBar.Btn.EDGE
		EditTool.Mode.FACE:
			return ToolBar.Btn.FACE
		EditTool.Mode.CURVE:
			return ToolBar.Btn.CURVE
		_:
			return ToolBar.Btn.SHAPE


func _on_color_changed(c: Color) -> void:
	_ctx.color = c
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, c)
	_refresh_color_warning(c)


## Warns (non-blocking) when the paint color matches a registered texture marker within the same
## epsilon the game shader matches on — painting with it renders textured, not flat.
func _refresh_color_warning(c: Color) -> void:
	var hit: TextureRecipe = _texture_library.recipe_for_color(c)
	_colors.set_warning("" if hit == null else
		"Matches texture “%s” — faces painted with it render textured." % hit.name)


## Sets `id` as the active border style (used by AddShapeTool for new shapes) and, if anything
## recolorable is selected, applies it immediately as one undo step (BorderApplySession — faces
## expand to their boundary edges).
func _on_border_style_selected(id: int) -> void:
	_set_active_border_style(id)
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	var edges := _selection.of_kind(SelectionModel.Kind.EDGE)
	if _border_apply.begin(faces, edges, _border_library):
		_border_apply.commit(id)
		DebugLog.line("[border] applied style #%d to selection (%d faces, %d edges)" % [id, faces.size(), edges.size()])


func _set_active_border_style(id: int) -> void:
	_ctx.border_style = id
	var s := _border_library.get_style(id)
	if s != null:
		_ctx.stroke_color = s.color
		_ctx.width = s.width
		_ctx.roughness = s.roughness
		_ctx.bowing = s.bowing
		_ctx.sketch_passes = s.sketch_passes
	else:
		_ctx.stroke_color = Color.TRANSPARENT
		_ctx.width = 1
		_ctx.roughness = 0.0
		_ctx.bowing = 0.0
		_ctx.sketch_passes = 1
	_borders.set_active(id)
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BORDER_STYLE, id)


## "New style…": adds a default-colored style straight into the (game-wide) library and opens it
## in the GG-style editor — mirrors _new_texture's no-clone/no-Save-step flow.
func _new_border_style() -> void:
	var id := _border_library.add("New style", SettingsKeys.DEFAULT_PAINT_COLOR.darkened(0.35), 2)
	_mark_border_dirty()
	_borders.refresh(_border_library)
	_open_border_style_editor(id)
	DebugLog.line("[border] new style #%d" % id)


## ✕ on a style row: detaches every edge linking to it (keeps their last resolved stroke/width —
## nothing visually jumps) and removes it from the library, always saved immediately (not
## debounced), like the texture recipe delete flow. Falls back the active style if it was deleted.
func _on_border_style_delete_requested(id: int) -> void:
	for eid in _doc.edges.ids():
		var e := _doc.edges.get_edge(eid)
		if e.style == id:
			e.style = -1
	_border_library.remove(id)
	_dirty = true
	_schedule_autosave()
	_doc.emit_changed()
	if _ctx.border_style == id:
		_set_active_border_style(-1)
	_border_autosave_timer.stop()
	_border_lib_dirty = false
	_save_border_library()
	_borders.refresh(_border_library)
	_borders.set_active(_ctx.border_style)


func _mark_border_dirty() -> void:
	_border_lib_dirty = true
	_border_autosave_timer.start()


func _flush_border_autosave() -> void:
	if _border_lib_dirty:
		_save_border_library()
		_border_lib_dirty = false


func _save_border_library() -> void:
	BorderStyleLibraryIO.save(_border_library, _border_library_path())


func _border_library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_BORDER, SettingsKeys.BORDER_LIBRARY_PATH, SettingsKeys.DEFAULT_BORDER_LIBRARY_PATH)


## Selecting a recipe just writes its marker color into the current paint color — PaintTool and
## AddShapeTool already paint with `ctx.color` unmodified, so no tool-side change was needed.
## Both TexturePanel docks share one display mode — persist it and sync the sibling panel.
func _on_texture_panel_display_settings_changed(columns: int, size: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_COLUMNS, columns)
	Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_PANEL_SIZE, size)
	_textures.set_display_settings(columns, size)
	_textures_dock.set_display_settings(columns, size)


func _on_texture_recipe_selected(id: int) -> void:
	var r := _texture_library.get_recipe(id)
	if r == null:
		return
	_ctx.color = r.marker_color
	_textures.set_active(id)
	Settings.set_int(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_ACTIVE_RECIPE, id)
	DebugLog.line("[texture] active recipe -> %s" % r.name)


## ✕ on a recipe row deletes it outright — always saved immediately (not debounced), like the
## old Save-gated flow did. If the deleted recipe is the one open in the graph editor, the editor
## drops back to its empty state rather than going on editing an orphaned object.
func _on_texture_recipe_delete_requested(id: int) -> void:
	_texture_library.remove(id)
	_texture_baker.invalidate(id)
	if _editing_recipe_id == id:
		_editing_recipe_id = -1
		_texture_graph.clear()
	_texture_autosave_timer.stop()
	_texture_lib_dirty = false
	_save_texture_library()
	_textures.refresh(_texture_library)
	_textures_dock.refresh(_texture_library)
	_canvas.queue_redraw()
	_request_preview()


## "New texture…" (from either dock): adds a blank draft straight into the (game-wide) library —
## a bare UV -> Output skeleton — and switches to the Textures workspace to edit it. No clone/Save
## step now; the recipe is live in the library from the moment it's created.
func _new_texture() -> void:
	var id := _texture_library.add("New texture", _free_marker_color(), 32.0)
	var r := _texture_library.get_recipe(id)
	r.graph.add_node(TextureNodeTypes.TYPE_UV, {}, Vector2(60, 160))
	r.graph.add_node(TextureNodeTypes.TYPE_OUTPUT, {}, Vector2(380, 160))
	_mark_texture_dirty()
	_textures.refresh(_texture_library)
	_textures_dock.refresh(_texture_library)
	_edit_texture(id)
	DebugLog.line("[texture] new recipe #%d" % id)


func _free_marker_color() -> Color:
	for c in _NEW_RECIPE_PALETTE:
		if _texture_library.is_marker_available(c):
			return c
	var c := Color(randf(), randf(), randf())  # palette exhausted (unlikely) — hunt for a free spot
	while not _texture_library.is_marker_available(c):
		c = Color(randf(), randf(), randf())
	return c


## Loads `id` into the embedded graph editor and switches to the Textures workspace — used by both
## docks' row-click/✎ and by "New texture…".
func _edit_texture(id: int) -> void:
	var r := _texture_library.get_recipe(id)
	if r == null:
		return
	_editing_recipe_id = id
	_texture_graph.load_recipe(r, _texture_library, _texture_baker)
	_textures_dock.set_active(id)
	_set_view(true)


## TextureGraphEditor.changed: a node/param/field edit landed on the live library recipe — re-bake,
## refresh both recipe docks (name/marker swatch may have changed), repaint any canvas face using
## this marker, and schedule the debounced library write.
func _on_texture_graph_changed(id: int) -> void:
	_texture_baker.invalidate(id)
	_textures.refresh(_texture_library)
	_textures_dock.refresh(_texture_library)
	_canvas.queue_redraw()
	_mark_texture_dirty()
	_request_preview()


## TextureGraphEditor.layout_changed: only node positions moved — no pixel-visible change, so just
## debounce-autosave (unlike _on_texture_graph_changed, skip the bake-invalidate/dock-refresh/redraw).
func _on_texture_layout_changed(_id: int) -> void:
	_mark_texture_dirty()


## Double-click rename on either Textures dock row — also nudges the graph editor's own name field
## if the renamed recipe happens to be the one currently loaded there.
func _on_texture_recipe_rename(id: int, new_name: String) -> void:
	var r := _texture_library.get_recipe(id)
	if r == null:
		return
	r.name = new_name
	_mark_texture_dirty()
	_textures.refresh(_texture_library)
	_textures_dock.refresh(_texture_library)
	if _editing_recipe_id == id:
		_texture_graph.load_recipe(r, _texture_library, _texture_baker)
	DebugLog.line("[texture] recipe #%d renamed -> %s" % [id, new_name])


func _mark_texture_dirty() -> void:
	_texture_lib_dirty = true
	_texture_autosave_timer.start()


func _flush_texture_autosave() -> void:
	if _texture_lib_dirty:
		_save_texture_library()
		_texture_lib_dirty = false


func _save_texture_library() -> void:
	TextureLibraryIO.save(_texture_library, _texture_library_path())


func _texture_library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_TEXTURE, SettingsKeys.TEXTURE_LIBRARY_PATH, SettingsKeys.DEFAULT_TEXTURE_LIBRARY_PATH)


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


## Lock is a live view/edit-gating tweak (like visibility) — not its own undo step.
func _on_layer_lock(id: int, locked: bool) -> void:
	_doc.layers.set_locked(id, locked)
	_doc.emit_changed()


func _on_layer_reorder(id: int, to_index: int) -> void:
	_ctx.begin_change()
	_doc.layers.reorder(id, to_index)
	_ctx.end_change()
	_refresh_layers()


func _on_layer_rename(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	_doc.layers.rename(id, new_name)
	_refresh_layers()


# --- Helpers ----------------------------------------------------------------
func _after_model_change() -> void:
	_apply_mirror_if_on()
	_dirty = true
	_schedule_autosave()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_request_preview()


func _selected_vertex_set() -> Dictionary:
	var vset: Dictionary = {}
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		vset[vid] = true
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		var e := _doc.edges.get_edge(eid)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		var f := _doc.faces.get_face(fid)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	return vset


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


func _refresh_filesystem() -> void:
	if _filesystem != null:
		_filesystem.refresh(_projects_dir(), _current_path)


func _on_fs_rename(path: String, new_name: String) -> void:
	var new_path := ProjectBrowser.rename(path, new_name)
	if new_path.is_empty():
		DebugLog.line("[fs] rename FAILED %s -> %s" % [path, new_name])
		_refresh_filesystem()
		return
	if path == _current_path:
		_current_path = new_path
		_doc.name = new_path.get_file().get_basename()
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, new_path)
		_update_title()
	DebugLog.line("[fs] renamed %s -> %s" % [path, new_path])
	_refresh_filesystem()


func _on_fs_delete(path: String) -> void:
	var err := ProjectBrowser.delete(path)
	if err != OK:
		DebugLog.line("[fs] delete FAILED (%d) %s" % [err, path])
		_refresh_filesystem()
		return
	DebugLog.line("[fs] deleted %s" % path)
	if path == _current_path:
		_new_document()  # calls _refresh_filesystem() itself
	else:
		_refresh_filesystem()


func _projects_dir() -> String:
	return SettingsKeys.DEFAULT_PROJECTS_DIR


## A new document needs a path immediately (autosave has nowhere to write otherwise) — find the first
## free "untitled[-N].svgart" in the projects dir without touching disk yet (no file written until the
## first edit actually triggers an autosave).
func _unique_new_path() -> String:
	var dir := _projects_dir()
	var n := 1
	while FileAccess.file_exists(_untitled_path(dir, n)):
		n += 1
	return _untitled_path(dir, n)


func _untitled_path(dir: String, n: int) -> String:
	var stem := "untitled" if n == 1 else "untitled-%d" % n
	return dir.path_join(stem + "." + DocumentIO.EXTENSION)


func _target_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_TARGET_DIR, SettingsKeys.DEFAULT_TARGET_DIR)


func _ensure_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
