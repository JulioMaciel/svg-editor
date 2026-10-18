class_name EditorShell
extends Control
## Top-level coordinator and the only place that wires the file bar, toolbar, panels, tools, document and canvas together;
## everything else talks through signals and `ToolContext`. Owns the active `AssetDocument`, `SelectionModel` and
## `History`. The feature controllers live in `main/controllers/` (SHELL_CONTROLLERS.md).

const AUTOSAVE_DELAY_SEC := 1.0  # idle time after the last edit before the debounced write fires

## "New" (ribbon, Assets footer, Ctrl+N) opens the kind chooser instead of creating directly: one decision, one place.
enum NewKind { GRID = 0, SVG = 1, TRACE = 2 }
const _NEW_KIND_LABELS: Array[String] = ["New Grid Asset", "New SVG Asset", "Trace Image..."]

var _doc: AssetDocument
var _store: AssetStore  # every asset, resident in memory — see AssetStore/AssetStoreIO
var _store_locked: bool = false  # the library file was unreadable AND could not be set aside: never write over it
var _boot_note: String = ""  # what the boot load had to do to the library; shown once the status bar exists
var _selection := SelectionModel.new()
var _selection_readout := CoalescedCall.new(_refresh_selection_readout)
var _history := History.new()
var _sessions := AssetSessions.new()  # per-asset undo / selection / camera for A -> B -> A within this session
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0
var _router := ShellToolRouter.new(self)  # toolbar button -> tool / Edit mode, Add-shape and Dup+Scale hand-backs
var _previous_key: String = ""  # the asset the editor left last (Ctrl+Tab goes back to it)
var _current_key: String:  # virtual key of the active asset in _store, e.g. "props/chair" (no extension)
	get: return _ctx.asset_key
	set(v): _ctx.asset_key = v
var _layers_refresh_queued := false  # coalesces bursts of _selection.changed, see _queue_layers_refresh
var _layers_gen_at_change := -1  # LayersPanel.refresh_gen() at the latest selection change, see _flush_layers_refresh


var _orphans: Dictionary = {"edges": [], "vertices": []}  # latest OrphanScan of _doc -- also pushed to the canvas for the red Vertex/Edge-mode marks

var _shortcuts := ShortcutMap.new()
var _dispatch: Dictionary[StringName, Callable] = {}
var _layout := ShellLayout.new(self)  # builds the widget tree (file bar, columns, dialogs)
var _view_prefs := ShellViewPrefs.new(self)  # persisted View settings, tile grid, Center View, tiling preview
var _svg_import := ShellSvgImport.new(self)  # Paste SVG / Paste as Grid / Open SVG / Trace result / new SVG asset
var _dispatcher := ShellDispatch.new(self)  # the shortcut-action table

var _canvas: CanvasView
var _canvas_panel: MarginContainer  # stacks the canvas column and the Trace workspace (which covers it) -- see ShellLayout.build_canvas_column
var _canvas_host: Control  # expand-fill host around _canvas, same as any other dock
var _view_options: ViewOptionsPanel  # the toolbar's bottom grid (owned by ToolBar): grid/edges/vertices/curve toggles
var _canvas_cell_px: int = 0  # tracks current base_cell_px for the zoom-fit math
var _root_ui: VBoxContainer  # whole-UI container; its combined min size floors window-fit
var _status: StatusBar
var _toolbar: ToolBar
var _mode_bar: ModeBar  # docked strip above the canvas holding the six edit-mode buttons (grid docs only)
var _context_dock: ContextDock  # the bottom dock under the canvas: operation pages over tool options strips
var _filesystem: FileSystemPanel
var _layers: LayersPanel
## The SVG kind's counterpart to _layers, sharing the right dock. Exactly one of the two DockSections
## below is visible at a time -- see _apply_document_kind.
var _svg_tree := SvgTreeController.new()
var _svg_layers_section: DockSection
var _grid_layers_section: DockSection
## Paste SVG / Copy SVG, pulled off the ribbon into the bottom of the Assets column -- visible only
## on an SVG document, same one-of-two-per-kind idiom as the Layers/SVG-Nodes pair above.
var _svg_actions: SvgActionsPanel
var _svg_actions_section: DockSection
## Which SvgNodes are selected in an SVG document. A sibling of _selection rather than a fourth kind
## inside it -- see SvgSelection's own doc comment.
var _svg_selection := SvgSelection.new()
var _target_pick := TargetPick.new()  # the pick session Subtract's cutter and the target ops share (TARGET_PICK.md)
var _target_ops := TargetOpController.new()
var _outline := OutlineController.new()
var _layer_rows := LayerRowsController.new()
var _shape_rows := ShapeRowsController.new()
var _components := ComponentsController.new()
var _paint := PaintController.new()
var _curve := CurveController.new()
var _ref := ReferenceController.new()
var _canvas_menus := CanvasMenusController.new()
var _window_state := WindowStateController.new()
var _session_log := SessionLogController.new()
var _commands := EditCommandsController.new()
var _textures: TexturePanel
# Whole-column ribbon hide/show (distinct from each DockSection's own header collapse — see
# ShellLayout.wire_dock_column_toggles).
var _layers_col: PanelContainer
var _textures_col: PanelContainer
var _layers_col_btn: Button
var _textures_col_btn: Button
var _tex_ws: TextureWorkspace  # owns the texture library/baker/graph-editing + both recipe docks
var _svg_filter := SvgFilterController.new()  # SVG toolbar Filter page
var _svg_colors := SvgColorsController.new()  # SVG toolbar Colors page
var _assets := AssetLibraryController.new()  # Assets column store ops, Recycle Bin, render category
var _op_scope := OpScope.new(_ctx)  # what the grid op pages act on: mode gates, whole-asset fallback, labels
var _layers_svc := LayersService.new(_ctx)  # what the Layers-panel handler controllers share: repaint, active layer, Edit-mode keep
var _subtract := SubtractController.new()  # Subtract / Subtract Z page
var _simplify := SimplifyController.new()  # Simplify page
var _fit := FitController.new()  # Fit Canvas page
var _trace := TraceImageController.new()  # Trace Image workspace (a raster -> a new grid asset; covers the canvas panel; RASTER_TRACE.md)
var _focus := FocusBenchController.new()  # Focus Bench workspace (Before / After over the canvas panel, a tab per op; FOCUS_BENCH.md)
var _grid_filter := GridFilterController.new()  # grid toolbar Filter page
var _atlas_export: AtlasExportCoordinator  # owns the Atlas Export batch pipeline, run autonomously
var _export_progress_dialog: AtlasExportProgressDialog  # opened around every _run_export() call
var _tile_grid_popup: TileGridScalePopup
var _shape_ops := ShapeOpsController.new()
var _holes := HolesController.new()
var _shape_picker_popup: ShapePickerPopup  # opened by right-clicking the toolbar's Add Square button
var _new_kind_menu: PopupMenu  # opened by "New" -- which kind (grid/SVG) to create, see NewKind
var _settings := SettingsController.new()  # the Settings dialog + its field handlers + the shortcuts editor
var _name_label := Label.new()
var _size_label := Label.new()
var _save_dialog: FileDialog
var _open_dialog: FileDialog
var _svg_open_dialog: FileDialog  # "Open SVG" file-bar button -- picks an .svg file off disk (see _svg_import.open_path)

# Debounced dirty-tracking writer (see Autosaver) for the document — the game-wide libraries'
# equivalent lives inside TextureWorkspace.
var _doc_saver: Autosaver
# Second, independently-debounced Autosaver that re-bakes + writes the atlas export (see
# AtlasExportCoordinator) on every doc edit — replaces the old manual "Export ->" dialog.
var _export_saver: Autosaver

# Ribbon-toggled workspaces — see CLAUDE.md "Texturized colors" / the Draw <-> Textures switch.
var _draw_view: Control
var _draw_btn: Button
var _textures_view: Control
var _tex_btn: Button
var _texture_graph: TextureGraphEditor
var _textures_dock: TexturePanel


func _enter_tree() -> void:
	FocusHandback.attach(get_tree())  # before the UI is built, so every field it adds is wired


func _ready() -> void:
	_session_log.install_sink()  # first, so a boot error reaches the log
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.set_verbose(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED, false))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shortcuts.load()
	_dispatch = _dispatcher.build()
	_load_store()
	_setup_autosave()
	_setup_textures()
	_setup_atlas_export()
	_add_controllers()
	_build_ui()
	ShellBusy.indicator = _status.set_busy
	_window_state.attach(_ctx, _root_ui, _canvas_host)
	_session_log.attach(_ctx, _doc_saver, _status, _layers)
	_commands.attach(_ctx, _layers_svc)
	_setup_tools()
	_open_initial_document()
	if not _boot_note.is_empty():
		_status.set_action_error(_boot_note)
	await _window_state.restore()
	get_tree().set_auto_accept_quit(false)
	await _window_state.schedule_startup_refit()
	Settings.set_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BOOT_PENDING, false)  # the first frames drew: the open survived


## Feature controllers are shell children: Nodes whose own signals drive them, wired in _build_ui.
func _add_controllers() -> void:
	for c: Node in [_svg_filter, _svg_colors, _grid_filter, _svg_tree, _assets, _subtract, _simplify, _fit, _trace, _focus, _target_ops, _shape_ops, _holes, _outline, _layer_rows, _shape_rows, _components, _paint, _curve, _ref, _canvas_menus, _window_state, _session_log, _commands, _settings]:
		add_child(c)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_session_log.on_quit()
		_atlas_export.cancel_requested = true  # unstarted bake tasks turn into no-ops, so closing never waits out a whole export
		_window_state.save()
		_doc_saver.flush()
		_tex_ws.flush()
		# _export_saver is deliberately NOT flushed: export is manual-only (status click / Ctrl+E), so quitting leaves the atlas
		# stale until then. Source data is already safe on disk.
		get_tree().quit()


func _build_ui() -> void:
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 0)
	add_child(root)
	_root_ui = root

	root.add_child(_layout.build_file_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 0)
	root.add_child(body)

	_draw_view = _layout.build_draw_view()
	body.add_child(_draw_view)
	_layout.wire_dock_column_toggles()

	_textures_view = _layout.build_textures_view()
	_textures_view.visible = false
	body.add_child(_textures_view)

	_status = StatusBar.new()
	root.add_child(_status)
	_status.export_requested.connect(_on_export_requested)
	_status.verbose_log_toggled.connect(_session_log.on_verbose_log_toggled)
	_status.log_to_clipboard_requested.connect(_session_log.on_log_to_clipboard)
	_status.set_verbose_log(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED, false))

	_export_progress_dialog = AtlasExportProgressDialog.new()
	add_child(_export_progress_dialog)
	_atlas_export.export_progress.connect(_status.set_export_progress)
	_atlas_export.export_progress.connect(_export_progress_dialog.set_overall_progress)
	_atlas_export.export_phase_progress.connect(_export_progress_dialog.set_phase_progress)
	_atlas_export.export_item_logged.connect(_export_progress_dialog.log_line)

	_layout.build_dialogs()

	_layer_rows.attach_ui(_ctx, _layers_svc)
	_shape_rows.attach_ui(_ctx, _layers_svc)
	_components.attach_ui(_ctx, _layers_svc)

	_build_popups()

	_atlas_export.setup(_tex_ws.library)

	_wire_canvas()
	_wire_controllers()
	_wire_panels()
	_wire_assets()


## Tile-grid / shape-picker / new-kind popups, the canvas menus and the Settings dialog.
func _build_popups() -> void:
	_tile_grid_popup = TileGridScalePopup.new()
	add_child(_tile_grid_popup)
	_tile_grid_popup.scale_chosen.connect(_view_prefs.on_tile_grid_scale_chosen)

	_shape_picker_popup = ShapePickerPopup.new()
	add_child(_shape_picker_popup)
	_shape_picker_popup.shape_chosen.connect(_router.on_shape_picked)

	_canvas_menus.attach_ui(_ctx, _layers_svc, _shortcuts)

	_new_kind_menu = PopupMenu.new()
	add_child(_new_kind_menu)
	for i in _NEW_KIND_LABELS.size():
		_new_kind_menu.add_item(_NEW_KIND_LABELS[i], i)
	_new_kind_menu.set_item_tooltip(NewKind.TRACE, "Turn a picture (clipboard, file or drop) into a new grid asset")
	_new_kind_menu.id_pressed.connect(_on_new_kind_chosen)

	_settings.attach_ui(_ctx, _shortcuts)
	_settings.dialog.debug_log_changed.connect(_session_log.on_debug_log_changed)


## Canvas, selection and cursor signals.
func _wire_canvas() -> void:
	_canvas.set_selection(_selection)
	_canvas.cursor_point_moved.connect(_status.set_cursor_point)
	_canvas.view_changed.connect(_on_view_changed)
	_canvas.middle_clicked.connect(_on_canvas_middle_clicked)
	_canvas.pointer_pressed.connect(_on_canvas_pointer_pressed_no_tool)
	_canvas.secondary_pressed.connect(_canvas_menus.on_secondary)
	_canvas.face_picked.connect(_on_canvas_face_picked)
	_canvas.face_pick_cancelled.connect(_on_canvas_face_pick_cancelled)
	_target_pick.changed.connect(_on_target_pick_changed)
	_selection.changed.connect(_on_selection_changed)
	_svg_selection.changed.connect(_session_log.queue_trail)


## Toolbar, op-page and feature-controller signals: cross-controller wiring lives only in the shell.
func _wire_controllers() -> void:
	_toolbar.action_selected.connect(_router.on_toolbar)
	_toolbar.center_view_pressed.connect(_view_prefs.center_view)
	_shape_ops.attach_ui(_toolbar, _ctx, _op_scope)
	_holes.attach_ui(_toolbar, _ctx, _op_scope)
	_toolbar.add_shape_menu_requested.connect(_router.open_shape_picker)
	_toolbar.add_capsule_vertical_requested.connect(_router.on_add_capsule_vertical)
	_svg_filter.page_opening.connect(_svg_colors.close)
	_svg_colors.page_opening.connect(_svg_filter.close)
	_svg_filter.selection_narrowed.connect(_on_svg_selection_narrowed)
	_svg_colors.svg_changed.connect(_svg_tree.after_change)
	_svg_tree.dirtied.connect(_mark_dirty)
	_svg_tree.status_message.connect(_status.set_action_result)
	_svg_tree.status_refusal.connect(_status.set_action_error)
	_svg_tree.status_refresh_requested.connect(_refresh_status)
	_svg_colors.status_message.connect(_status.set_action_result)
	_svg_colors.status_refusal.connect(_status.set_action_error)
	_grid_filter.page_opening.connect(_close_op_pages)
	_grid_filter.edit_mode_requested.connect(func(mode: int) -> void: _tools.set_edit_mode(mode))
	_grid_filter.layers_refresh_requested.connect(_layers_svc.refresh)
	_grid_filter.layers = _layers
	_op_scope.layers = _layers
	_layers_svc.layers = _layers
	_layers_svc.activate = _set_active_layer
	for op: Node in [_subtract, _simplify, _fit, _target_ops, _outline]:
		op.page_opening.connect(_close_op_pages)
		op.status_message.connect(_status.set_action_result)
		op.status_refusal.connect(_status.set_action_error)
	_settings.dirtied.connect(_mark_dirty)
	_settings.status_refresh_requested.connect(_refresh_status)
	_settings.fit_zoom_requested.connect(_window_state.fit_zoom)
	_settings.canvas_cell_px_changed.connect(_on_canvas_cell_px_changed)
	_settings.shortcuts_changed.connect(_refresh_keycaps)
	_trace.apply_requested.connect(_svg_import.on_trace_applied)
	_trace.opening.connect(_on_trace_opening)
	_trace.status_message.connect(_status.set_action_result)
	_trace.status_refusal.connect(_status.set_action_error)
	_focus.opening.connect(_on_focus_opening)
	_focus.closed.connect(_on_focus_closed)
	_focus.status_message.connect(_status.set_action_result)
	_focus.status_refusal.connect(_status.set_action_error)
	_toolbar.focus_bench_requested.connect(_focus.open)
	_shape_ops.status_message.connect(_status.set_action_result)
	_shape_ops.status_refusal.connect(_status.set_action_error)
	_holes.status_message.connect(_status.set_action_result)
	_holes.status_refusal.connect(_status.set_action_error)
	_outline.active_layer_requested.connect(_set_active_layer)
	_outline.layers_refresh_requested.connect(_layers_svc.refresh)
	_outline.layers_deferred_refresh_requested.connect(_layers_svc.refresh_deferred)
	_outline.tool_ui_refresh_requested.connect(_refresh_tool_ui)
	_outline.outline_tool_requested.connect(_router.on_toolbar.bind(ToolBar.Btn.OUTLINE))
	_outline.dirtied.connect(_mark_dirty)
	_layer_rows.dirtied.connect(_mark_dirty)
	_shape_rows.dirtied.connect(_mark_dirty)
	_components.dirtied.connect(_mark_dirty)
	_ref.dirtied.connect(_mark_dirty)
	_commands.svg_changed.connect(_svg_tree.after_change)
	_commands.image_paste_requested.connect(_ref.paste_image)
	_commands.status_message.connect(_status.set_action_result)
	_commands.status_refusal.connect(_status.set_action_error)
	_canvas_menus.dirtied.connect(_mark_dirty)
	_canvas_menus.action_requested.connect(_run_action)
	_canvas_menus.color_picked.connect(_paint.set_paint_color)


## Keycaps, Mode bar, Textures workspace, Layers-panel and file-panel connections.
func _wire_panels() -> void:
	_toolbar.refresh_keycaps(_shortcuts)
	_mode_bar.action_selected.connect(_router.on_toolbar)

	_mode_bar.refresh_keycaps(_shortcuts)
	_view_options.refresh_keys(_shortcuts)
	_paint.refresh_keycaps(_shortcuts)
	_tex_ws.attach_ui(_textures, _textures_dock, _texture_graph)
	_paint.connect_textures(_textures)
	_outline.connect_layers(_layers)
	_layer_rows.connect_layers(_layers, _canvas)
	_shape_rows.connect_layers(_layers)
	_holes.connect_layers(_layers)
	_components.connect_layers(_layers)
	_layers.copy_requested.connect(_commands.on_layer_copy)
	_filesystem.open_requested.connect(_do_open)
	_svg_actions.paste_requested.connect(_svg_import.paste)
	_svg_actions.copy_requested.connect(_commands.copy_as_svg)


## The asset list and the Assets controller.
func _wire_assets() -> void:
	_filesystem.new_requested.connect(_new)
	_assets.attach_ui(_filesystem, _ctx, _store, _doc_saver)
	_assets.dirtied.connect(_mark_dirty)
	_assets.save_requested.connect(_save)
	_assets.open_requested.connect(_do_open)
	_assets.new_document_requested.connect(_new_document)
	_assets.adopt_requested.connect(_adopt_document)
	_assets.active_key_changed.connect(_on_active_key_changed)
	_assets.log_context_requested.connect(_session_log.sync_context)
	_assets.status_message.connect(_status.set_action_result)




















func _setup_tools() -> void:
	_ctx.selection = _selection
	_ctx.svg_selection = _svg_selection
	_canvas.svg_paint.set_selection(_svg_selection)
	_ctx.canvas = _canvas
	_ctx.history = _history
	_ctx.color = _paint.paint_color()
	_ctx.gradient_kind = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_KIND, FaceGradient.Kind.LINEAR)
	_ctx.model_changed.connect(_after_model_change)
	_ctx.ui_state_applier = _apply_ui_state
	_ctx.ui_state_provider = _capture_ui_state  # rides along in every undo entry -- see _apply_ui_state
	_ctx.deselected_empty_click.connect(_layers.sel.clear_selection)
	_tools = ToolController.new(_ctx)
	_op_scope.tools = _tools
	_layers_svc.tools = _tools
	_paint.tools = _tools
	_curve.tools = _tools
	_ref.tools = _tools
	_canvas_menus.tools = _tools
	_session_log.tools = _tools
	_commands.tools = _tools
	_tools.connect_canvas(_canvas)
	_tools.deactivate_all()  # no mode/tool active at boot -- canvas is pan/zoom-only until picked
	_tools.changed.connect(_refresh_tool_ui)
	_tools.add_tool().shape_type_changed.connect(_router.on_add_shape_type_changed)
	_tools.add_tool().shape_added.connect(_router.on_shape_created)
	_tools.add_tool().set_shape_type(Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, ShapeTypes.Type.SQUARE))
	_tools.gradient_handle_tool().gradient_target_changed.connect(_paint.on_gradient_target_changed)
	_tools.dup_scale_tool().duplicated.connect(_router.on_dup_scale_duplicated)
	_refresh_tool_ui()


## Creates the TextureWorkspace: loads the game-wide texture library, starts the offscreen baker and later (`attach_ui`)
## wires both recipe docks and the graph editor.
func _setup_textures() -> void:
	_tex_ws = TextureWorkspace.new(AUTOSAVE_DELAY_SEC)
	add_child(_tex_ws)
	_tex_ws.repaint_needed.connect(_on_texture_repaint)
	_tex_ws.open_requested.connect(func() -> void: _layout.set_view(ShellLayout.View.TEXTURES))
	_tex_ws.recipe_deleted.connect(_on_pattern_recipe_deleted)
	_tex_ws.set_context(_ctx)


## A recipe's pixels or the marker registry changed — repaint canvas faces using it.
func _on_texture_repaint() -> void:
	_canvas.queue_redraw()


## TextureWorkspace.recipe_deleted: unlinks the open document's faces from the deleted recipe (a closed document degrades
## to flat fill, like any dangling link). The snapshot is pushed only if a face was unlinked.
func _on_pattern_recipe_deleted(id: int) -> void:
	if _doc == null:
		return
	var snapshot := _ctx.make_entry()
	var touched := false
	for fid in _doc.faces.ids():
		var f := _doc.faces.get_face(fid)
		if f != null and f.pattern_recipe == id:
			_doc.faces.clear_pattern(fid)
			touched = true
	if _ctx.pattern_recipe == id:
		_ctx.pattern_recipe = -1
	if touched:
		_history.push(snapshot)
		_doc.emit_changed()
		_mark_dirty()


## Creates the AtlasExportCoordinator — full wiring (the dialog, built by _build_ui) happens later
## via setup(). See CLAUDE.md "Atlas Export".
func _setup_atlas_export() -> void:
	_atlas_export = AtlasExportCoordinator.new()
	add_child(_atlas_export)


## Loads the single asset store at boot; every asset lives resident from then on (AssetStore / AssetStoreIO). A missing or
## unparsable file starts empty (logged).
func _load_store() -> void:
	var res := AssetStoreIO.open_recovering(_store_path())
	_store = res["store"]
	_store_locked = bool(res["locked"])
	_boot_note = String(res["note"])
	if not _boot_note.is_empty():
		DebugLog.line("[io] asset store unreadable %s -- %s locked=%s" % [_store_path(), _boot_note, _store_locked])


func _setup_autosave() -> void:
	_doc_saver = Autosaver.new(_write_current, AUTOSAVE_DELAY_SEC)
	_doc_saver.retry_failed = true  # a failed save keeps trying; the status line says so (_write_current)
	add_child(_doc_saver)
	_export_saver = Autosaver.new(_run_export, 1.0)  # delay unused -- flush() only ever called
	add_child(_export_saver)  # explicitly (status bar click / Ctrl+E), never on a timer -- Timer
	# rejects a wait_time of 0 (ERROR: "Time should be greater than zero"), so this must stay > 0
	# even though _export_saver's timer itself never starts (see the two flush() call sites)


## Marks the document dirty (~1s debounced save) and the atlas export pending; export only runs when forced (status click
## / Ctrl+E).
func _mark_dirty() -> void:
	_doc_saver.mark_dirty()
	_export_saver.dirty = true
	_status.set_export_pending(true)


func _new_document() -> void:
	_save()  # flush first — the outgoing doc may itself be an unwritten untitled that _mint_key must see
	var doc := AssetDocument.new()  # tile_period defaults to 0 (freeform/infinite) — no Settings seed
	doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	doc.curved_faces = Settings.get_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, SettingsKeys.DEFAULT_CURVED_FACES)
	var key := _mint_key(doc, "untitled")
	_adopt_new_asset(doc, key)
	DebugLog.line("[doc] new (tile_period=%d, %d px/cell)" % [_doc.tile_period, _doc.px_per_cell])


## A new asset's store key: `base`, or `base-2`, `base-3`... on a collision, with `doc.name` following it. An SVG key
## keeps its hidden suffix AFTER the number (`vic-2_svg`, SvgAssetKey). Nothing is inserted until the first edit or
## import.
func _mint_key(doc: AssetDocument, base: String) -> String:
	var svg := doc.is_svg()
	var key := _store.unique_key(base, SvgAssetKey.SUFFIX if svg else "")
	doc.name = SvgAssetKey.doc_name(key, svg)
	return key


## Seeds a freshly minted asset into the store and switches to it with its Assets row revealed (else it had no row until
## its first autosave).
func _adopt_new_asset(doc: AssetDocument, key: String) -> void:
	_store.serialize(key, doc)
	if _filesystem != null:
		_filesystem.reveal(key)
	_adopt_document(doc, key)
	_mark_dirty()  # the seeded entry still needs to land in the store file for real


## Swaps the incoming document in as the active one (the shared reset of `_new_document` / `_do_open`): flushes the
## outgoing autosave, rebinds ctx / canvas, re-syncs history, selection and every panel.
func _adopt_document(doc: AssetDocument, key: String) -> void:
	_save()  # flush any pending autosave for the outgoing doc before it's replaced
	_stash_session(key)
	if not _current_key.is_empty() and _current_key != key:
		_previous_key = _current_key
	_doc = doc
	_ctx.doc = doc
	_history = History.new()
	_ctx.history = _history
	_selection.clear()
	_current_key = key
	_doc_saver.dirty = false
	_layers.set_asset_key(key)
	_refresh_for_document()
	_restore_session(key)
	_assets.refresh_filesystem()


## The outgoing asset's undo history, selection, Edit mode and camera go to `_sessions` (called while `_doc` is still the
## outgoing one, after its save): reopening it within this session puts them back (`_restore_session`).
func _stash_session(incoming_key: String) -> void:
	if _doc == null or _current_key.is_empty() or _current_key == incoming_key or not _store.has(_current_key):
		return
	_sessions.stash(_current_key, _store.content_hash(_current_key), {
		"history": _history,
		"ui": _capture_ui_state(),
		"mode": _tools.ui_edit_mode() if _tools.active_id() == ToolController.Id.EDIT else -1,
		"center": _canvas.view_center_cell(),
		"zoom": _canvas.get_zoom(),
	})


## The other half, run after `_refresh_for_document` has framed the document by default. Only while the asset still has the
## content it left with (`AssetSessions`).
func _restore_session(key: String) -> void:
	var s := _sessions.take(key, _store.content_hash(key))
	if s.is_empty():
		return
	_history = s["history"]
	_ctx.history = _history
	if not _doc.is_svg():
		var mode: int = s["mode"]
		if mode != -1:
			_tools.set_edit_mode(mode)
		_apply_ui_state(s["ui"])
	_canvas.set_view_center(s["center"], s["zoom"])
	DebugLog.line("[session] restored %s (undo=%s)" % [key, _history.can_undo()])

## Re-scans the open document for stray geometry (OrphanScan) and pushes it to the canvas's red marks. Cheap and linear,
## so it runs after EVERY model change, undo / redo included.
func _refresh_orphans() -> void:
	_orphans = OrphanScan.scan(_doc)
	_session_log.orphans = _orphans
	_canvas.set_orphans(_orphans)


## The whole-document UI refresh — run whenever a new document is adopted (see _adopt_document).
func _refresh_for_document() -> void:
	_focus.close()  # a bench is scoped to the document it opened on: ids restart in every AssetDocument
	# Face / layer ids restart in every new AssetDocument: stale gradient targets and preview-alpha maps would hit unrelated elements.
	_outline.on_document_swapping()  # FIRST: _set_active_layer below must not retarget it across a document swap
	_tools.deactivate_all()
	_paint.on_document_swapping()
	_canvas.clear_preview_alpha()
	_layers.clear_preview_alpha()
	_shape_rows.clear_painting_clipboard()
	_set_active_layer(_layers_svc.top_layer())
	_canvas.set_document(_doc)
	_refresh_orphans()
	_canvas.frame_default_view(_canvas_host.size)
	_layers_svc.refresh()
	_refresh_status()
	_ref.refresh()
	_update_title()
	_apply_document_kind()
	_refresh_op_gates()
	_fit.refresh_enabled()
	_paint.on_selection_changed()  # a new document starts with an empty selection: collapses + disables the Paint column


## Adapts the UI to the open document's KIND (SVG_ASSETS.md) -- the single branch point, inside `_refresh_for_document`
## because `_adopt_document` funnels every new / open / import / switch through it. Swaps whole tool columns (grid tools
## are inert on a node tree) and arms the SVG kind's one tool; `_tools.deactivate_all()` has already collapsed the
## tool-scoped strips.
func _apply_document_kind() -> void:
	var is_svg := _doc != null and _doc.is_svg()
	# The Filter / Colors pages are user-held with no tool driving their visibility, and a pinned scope
	# from the old document makes no sense here.
	_svg_filter.close()
	_svg_colors.close()
	_grid_filter.close()
	_outline.on_document_kind_changed()  # abandons a live drag, closes the page (grid-only), the next document starts on the Shape face
	# The grid op pages act on grid geometry and hold a stale plan on an SVG doc: close them all (the grid Filter closed above).
	_close_op_pages()
	_toolbar.set_kind(is_svg)
	var strip_flipped := _mode_bar.visible == is_svg
	_mode_bar.visible = not is_svg  # an SVG document has no edit modes -- see ToolBar's own short SVG column
	if strip_flipped:
		_reframe_after_layout()
	if is_svg:
		_tools.set_active(ToolController.Id.SVG_SELECT)
	if _grid_layers_section != null:
		_grid_layers_section.visible = not is_svg
	if _svg_layers_section != null:
		_svg_layers_section.visible = is_svg
	if _svg_actions_section != null:
		_svg_actions_section.visible = is_svg
	_svg_selection.clear()
	_svg_tree.refresh()


## The Mode bar shows / hides on a grid <-> SVG switch, changing the host height a frame after `_refresh_for_document`
## framed the document: frames again once the new height landed.
func _reframe_after_layout() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if _doc != null:
		_canvas.frame_default_view(_canvas_host.size)


## The SVG Filter rewrote the SVG selection.
func _on_svg_selection_narrowed() -> void:
	_svg_tree.refresh()
	_refresh_status()


## Closes every grid operation page of the ContextDock except `keep` (null = all): Filter, Subtract, Simplify, Fit, the
## target-op page and the Layer Outline settings share the dock's one page slot, and every opener funnels through here.
## Also the document switch's teardown. Either Outline panel as `keep` keeps both; the SVG pair (Filter, Colors) toggle
## themselves.
func _close_op_pages(keep: Control = null) -> void:
	if _grid_filter.panel != null and keep != _grid_filter.panel:
		_grid_filter.close()
	if _subtract.panel != null and keep != _subtract.panel:
		_subtract.close()
	if _simplify.panel != null and keep != _simplify.panel:
		_simplify.close()
	if _fit.panel != null and keep != _fit.panel:
		_fit.close()
	if _target_ops.panel != null and keep != _target_ops.panel:
		_target_ops.close()
	_outline.on_page_opening(keep)


# --- File actions -----------------------------------------------------------
## Opens the kind chooser: ribbon New, the Assets footer's + New and Ctrl+N all route here.
func _new() -> void:
	_new_kind_menu.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i.ZERO))


func _on_new_kind_chosen(id: int) -> void:
	if id == NewKind.SVG:
		_svg_import.new_document()
	elif id == NewKind.TRACE:
		_trace.open_with_clipboard(_svg_import.trace_px_per_cell())
	else:
		_new_document()
		_window_state.ensure_fits_ui()


## Ctrl+O: imports a standalone .svgart file (a "Save a copy", or one sent by someone) as a new store entry.
func _open() -> void:
	_open_dialog.current_dir = _projects_dir()
	_open_dialog.popup_centered()


## The "Open SVG" file-bar button: always mints the file as a new SVG asset (`_svg_import.open_path`), never grafts into the
## open document.
func _open_svg() -> void:
	_svg_open_dialog.current_dir = Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_SVG_DIR, _projects_dir())
	_svg_open_dialog.popup_centered()


## Ctrl+S: not exposed as a button (the app autosaves), but forces the pending debounced write to
## happen right now instead of waiting out AUTOSAVE_DELAY_SEC.
func _save() -> void:
	_doc_saver.flush()


## Ctrl+Shift+S: exports a standalone copy of the active asset to an external .svgart (backup / sharing), not a rename
## (the Assets panel renames).
func _save_as() -> void:
	_ensure_dir(_projects_dir())
	_save_dialog.current_dir = _projects_dir()
	# An SVG asset is saved under its stored name ("x_svg.svgart"): its grid twin is "x.svgart".
	var file_name := SvgAssetKey.stored(_doc.name) if _doc.is_svg() else _doc.name
	_save_dialog.current_file = file_name + "." + DocumentIO.EXTENSION
	_save_dialog.popup_centered()


func _on_save_path(path: String) -> void:
	var err := DocumentIO.save(_doc, path)
	if err == OK:
		DebugLog.line("[io] saved copy -> %s" % path)
	else:
		DebugLog.line("[io] save copy FAILED (%d) %s" % [err, path])
		_status.set_action_error("Save a copy FAILED (error %d): %s" % [err, path.get_file()])


## Imports `path` as a brand-new store entry (never overwrites an existing one) and switches to it.
func _on_open_path(path: String) -> void:
	var loaded := DocumentIO.open(path)
	if loaded == null:
		DebugLog.line("[io] import FAILED %s" % path)
		_status.set_action_error("Import FAILED: %s is not a readable .svgart" % path.get_file())
		return
	var key := _mint_key(loaded, loaded.name if not loaded.name.is_empty() else "untitled")
	_adopt_new_asset(loaded, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	_window_state.ensure_fits_ui()
	DebugLog.line("[io] imported %s -> %s" % [path, key])


## _doc_saver's flush action — serializes the active doc into the store and writes the whole store.
func _write_current() -> bool:
	if _store_locked:
		# Reported once at boot; answering true stops the autosaver re-serializing the library every retry.
		return true
	_store.serialize(_current_key, _doc)
	_ensure_dir(_store_path().get_base_dir())
	var err := AssetStoreIO.save(_store, _store_path())
	if err == OK:
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, _current_key)
		_update_title()
		DebugLog.line("[io] saved %s" % _current_key)
	else:
		DebugLog.line("[io] save FAILED (%d) %s" % [err, _current_key])
		_status.set_action_error("Save FAILED (error %d) -- retrying; your last edits are not on disk yet" % err)
	return err == OK


## `_export_saver`'s flush action: re-bakes and writes the atlas for every asset, reporting to the status bar and the
## progress dialog. Manual-only (status click / Ctrl+E). A coroutine: `run_export` yields between assets and bakes on
## worker threads.
func _run_export() -> bool:
	if _atlas_export.running:
		_status.set_action_error("An export is already running")
		return true  # a refusal, not a failure: the saver must not retry it
	_status.set_export_running(true)
	_export_progress_dialog.open()
	var ok: bool = await _atlas_export.run_export(_store)
	_status.set_export_status(ok, _atlas_export.last_failure)
	_export_progress_dialog.finish()
	return ok


## StatusBar's pending-export pill was clicked — runs the atlas export now. The only two triggers
## for an export are this and Ctrl+E (_export_now) -- there is no automatic background export.
func _on_export_requested() -> void:
	await _export_saver.flush()


## Ctrl+Tab: back to the asset the editor left last (pressing it again returns).
func _open_previous_asset() -> void:
	if _previous_key.is_empty() or not _store.has(_previous_key):
		_status.set_action_error("No previous asset")
		return
	var key := _previous_key
	DebugLog.line("[io] previous-asset -> %s" % key)
	_do_open(key)


func _do_open(key: String) -> void:
	_save()  # flush first — in case the outgoing doc has an edit still in its own debounce window
	var loaded := _store.materialize(key)
	if loaded == null:
		DebugLog.line("[io] open FAILED %s" % key)
		return
	_adopt_document(loaded, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	_window_state.ensure_fits_ui()
	DebugLog.line("[io] opened %s" % key)


## Boot: reopens the last session's asset, else its neighbour, else a blank one for an empty store.
## Never mints the blank first and opens over it -- that left one stray "untitled-N" per launch.
func _open_initial_document() -> void:
	var last := Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "")
	# The flag outlives a crash or a kill during the open below, so a last asset that takes the editor down is skipped once
	# instead of failing every launch the same way.
	if Settings.get_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BOOT_PENDING, false):
		DebugLog.line("[io] last launch did not finish opening %s -- skipped" % last)
		_boot_note = "Last launch did not finish opening '%s' -- opened another asset instead" % last
		_assets.open_neighbor("", "")
		return
	Settings.set_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_BOOT_PENDING, true)
	if _store.has(last):
		_do_open(last)
	else:
		_assets.open_neighbor(last, "")


# --- Keyboard ---------------------------------------------------------------
## Data-driven shortcuts: the key resolves to an action id via the rebindable ShortcutMap, then dispatches through
## `ShellDispatch.build`.
func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if _trace.is_open():  # the Trace workspace covers the canvas panel and owns the keyboard (Esc, Enter, Ctrl+V, view keys)
		_trace.handle_key(k)
		get_viewport().set_input_as_handled()
		return
	if _focus.is_open():  # the Focus Bench covers the canvas panel and owns the keyboard, except undo / redo / save
		var focus_action := _shortcuts.resolve(k.get_keycode_with_modifiers())
		if focus_action in [ShortcutActions.EDIT_UNDO, ShortcutActions.EDIT_REDO, ShortcutActions.FILE_SAVE]:
			_dispatch[focus_action].call()
		else:
			_focus.handle_key(k)
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_F2 and _layers.try_rename_selected():
		get_viewport().set_input_as_handled()
		return
	# Arrows over the Layers panel move its selection; anywhere else they stay the canvas nudge.
	if k.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT] and _layers.nav.try_navigate(k):
		get_viewport().set_input_as_handled()
		return
	var action := _shortcuts.resolve(k.get_keycode_with_modifiers())
	if action != &"" and _dispatch.has(action):
		_dispatch[action].call()
		get_viewport().set_input_as_handled()



# --- Escape cascade ----------------------------------------------------------
## Esc priority: (1) cancel the in-progress gesture, (2) clear the selection, (3) leave the active tool -- except the Edit
## tool, whose mode buttons only turn off by re-clicking, their own key or another mode (ToolBar / ToolController).
func _on_escape() -> void:
	# The Trace workspace covers the whole canvas panel: Esc leaves it first. Nothing was minted before Accept.
	if _trace.is_open():
		_trace.cancel()
		return
	if _focus.is_open():
		_focus.escape()
		return
	# An armed canvas pick comes first, whichever panel armed it: Esc backs out of the pick alone, a
	# second Esc then closes the panel (the next arms). Nothing was mutated either way.
	if _target_pick.is_picking():
		_target_pick.set_picking(false)
		return
	# An armed Subtract preview is the most gesture-like state, and `_tools.cancel_active()` cannot see it (Subtract is not a
	# tool): first in the cascade. Pushes nothing.
	if _subtract.panel != null and _subtract.panel.visible:
		_subtract.cancel()
		return
	if _simplify.panel != null and _simplify.panel.visible:
		_simplify.cancel()  # the same reasoning, one panel over -- Simplify is not a tool either
		return
	if _fit.panel != null and _fit.panel.visible:
		_fit.cancel()  # the same reasoning, one panel over -- Fit Canvas is not a tool either
		return
	if _target_ops.panel != null and _target_ops.panel.visible:
		_target_ops.cancel()  # and the target-op panel (Grow, ...)
		return
	# The filter / colour pages own no live preview: Esc just closes them (before it would clear the selection they made).
	if _grid_filter.panel != null and _grid_filter.panel.visible:
		_grid_filter.close()
		return
	if _svg_filter.panel != null and _svg_filter.panel.visible:
		_svg_filter.close()
		return
	if _svg_colors.panel != null and _svg_colors.panel.visible:
		_svg_colors.close()
		return
	if _outline.handle_escape():
		return  # the Layer Outline draft reverted (the mode stays; a second Esc falls through)
	if _tools.cancel_active():
		_ref.sync_toggles()
		return
	if not _selection.is_empty():
		_selection.clear()
		return
	if _tools.active_id() != -1 and _tools.active_id() != ToolController.Id.EDIT:
		_tools.deactivate_all()


# --- Settings dialog ---------------------------------------------------------


## Ctrl+E: runs the atlas export now. Export is manual-only (see _mark_dirty/_run_export) -- this and
## the status bar's pending-export pill are the only two ways it ever runs.
func _export_now() -> void:
	_save()  # flush the doc first, in case the active document has an edit still in its own debounce
	_export_saver.flush()


## The Settings dialog moved the canvas cell size: both canvases re-base and the zoom refits.
func _on_canvas_cell_px_changed(px: int) -> void:
	_canvas_cell_px = px
	_canvas.set_base_cell_px(float(px))
	_focus.set_base_cell_px(px)
	_window_state.fit_zoom()


## A shortcut was rebound / reset: every keycap on the toolbars follows.
func _refresh_keycaps() -> void:
	_toolbar.refresh_keycaps(_shortcuts)
	_mode_bar.refresh_keycaps(_shortcuts)
	_view_options.refresh_keys(_shortcuts)
	_paint.refresh_keycaps(_shortcuts)


## Make Hole / Release Hole by document kind: a grid doc's selected shapes (HolesController), an SVG doc's selected
## nodes (SvgTreeController). The shortcut and the canvas arrange menu share these.
func _make_hole() -> void:
	if _ctx.doc != null and _ctx.doc.is_svg():
		_svg_tree.make_hole(_ctx.svg_selection.ids())
	else:
		_holes.make_hole()


func _release_holes() -> void:
	if _ctx.doc != null and _ctx.doc.is_svg():
		_svg_tree.release_holes(_ctx.svg_selection.ids())
	else:
		_holes.release_holes()


## Enabled state of every selection-gated toolbar op, in the one order the hubs refresh them (Fit is
## document-gated and refreshed separately).
func _refresh_op_gates() -> void:
	_shape_ops.refresh_enabled()
	_holes.refresh_enabled()
	_target_ops.refresh_enabled()
	_subtract.refresh_enabled()
	_simplify.refresh_enabled()
	var bench_why := FocusBenchController.refusal(_doc)
	_toolbar.set_focus_bench_enabled(bench_why.is_empty(), bench_why)


## TargetPick changed (a target set, the pick armed or ended): mirror it to the canvas and the panel.
func _on_target_pick_changed() -> void:
	_canvas.set_face_pick_mode(_target_pick.is_picking())
	if _target_ops.active_op != -1:
		_target_ops.refresh_preview()
	else:
		_subtract.on_pick_changed()


## A click on a shape while the canvas is armed: that shape is the target (the pick is one-shot). A click
## lands on one outline of a compound; the target is the whole shape, so it names the primary.
func _on_canvas_face_picked(fid: int) -> void:
	var tag := TargetOps.tag(_target_ops.active_op) if _target_ops.active_op != -1 else "subtract"
	if _target_ops.active_op == -1 and not _subtract.pick_open():
		return
	var shape := CompoundOps.compound_primary(_doc, fid)
	_target_pick.set_target(shape)
	DebugLog.line("[%s] target f%d" % [tag, shape])


## A right-click while armed backs out of the pick alone, Esc's first arm.
func _on_canvas_face_pick_cancelled() -> void:
	_target_pick.set_picking(false)





func _undo() -> void:
	if not _history.can_undo():
		_status.set_action_error("Nothing to undo")
		return
	_cancel_live_sessions()  # BEFORE make_entry() -- see the function's own comment
	var label := _history.undo_label()
	var entry := _history.undo(_ctx.make_entry(label))  # the redo entry carries the step's label
	if entry.is_empty():
		return
	_restore_entry(entry)
	_status.set_action_result(_history_step_text("Undid", label))
	DebugLog.line("[undo] %s" % label)


func _redo() -> void:
	if not _history.can_redo():
		_status.set_action_error("Nothing to redo")
		return
	_cancel_live_sessions()
	var label := _history.redo_label()
	var entry := _history.redo(_ctx.make_entry(label))
	if entry.is_empty():
		return
	_restore_entry(entry)
	_status.set_action_result(_history_step_text("Redid", label))
	DebugLog.line("[redo] %s" % label)


## "Undid: Simplify" / "Undid last change" -- what Undo / Redo just did, for the status line.
static func _history_step_text(verb: String, label: String) -> String:
	return "%s: %s" % [verb, label] if not label.is_empty() else "%s last change" % verb


## Abandons anything live-previewed onto the CURRENT document before undo / redo replaces it wholesale, so no deferred
## commit re-applies pre-undo state onto the restored document (UNDO.md). The popups are disarmed first (their commit handlers
## early-return on no ids).
func _cancel_live_sessions() -> void:
	_paint.cancel_live()
	_outline.cancel_live_edit()
	_canvas.ghosts.clear()  # every fid in a pending Subtract/Simplify plan is now stale
	_layer_rows.cancel_live_popups()
	_outline.close_layer_face_for_restore()
	_ref.cancel_live()


## Restores one history entry: the document, then its UI state (first, so `_after_model_change` sees the restored
## selection and its dead-active-layer fallback holds). `_doc.name` is pinned across a restore: it is the asset store's
## business, and a snapshot carrying an old name would desync from `_current_key`. Finishing through `_ctx.end_change()`
## re-derives Shape Instance geometry.
func _restore_entry(entry: Dictionary) -> void:
	var keep_name := _doc.name
	_doc.from_json(entry.get("doc", {}))
	_doc.name = keep_name
	_apply_ui_state(entry.get("ui", {}))
	_ctx.end_change()


## Installed on ToolContext as `ui_state_provider`, so EVERY history entry carries it. Runs before the mutation, so
## undoing a delete restores the selection from the instant before it.
func _capture_ui_state() -> Dictionary:
	return {
		"faces": _selection.of_kind(SelectionModel.Kind.FACE),
		"edges": _selection.of_kind(SelectionModel.Kind.EDGE),
		"vertices": _selection.of_kind(SelectionModel.Kind.VERTEX),
		"focus": _canvas.scope.edit_focus_ids(),
		"active_layer": _active_layer,
		"panel": _layers.sel.selection_state(),
	}


## Puts back `_capture_ui_state`'s dict, dropping ids the restored document no longer has (they would scope tools onto
## nothing). An absent dict clears the selection.
func _apply_ui_state(ui: Dictionary) -> void:
	# ONE select_sets() -- undoing a big Simplify/Subtract restores thousands of ids, and a per-id
	# add() re-ran the whole _on_selection_changed cascade for each (see SelectionModel.add_sets).
	var faces := UiStateFilter.surviving_ids(ui, "faces", _doc.faces.has)
	var edges := UiStateFilter.surviving_ids(ui, "edges", _doc.edges.has)
	var verts := UiStateFilter.surviving_ids(ui, "vertices", _doc.vertices.has)
	_selection.select_sets(verts, edges, faces, PackedInt32Array())
	var focus: Array[int] = []
	for vid in UiStateFilter.surviving_ids(ui, "focus", _doc.vertices.has):
		focus.append(vid)
	_canvas.scope.set_edit_focus(focus)
	var active: int = int(ui.get("active_layer", _active_layer))
	_set_active_layer(active if _doc.layers.has(active) else _layers_svc.top_layer())
	_layers.sel.set_selection_state(UiStateFilter.surviving_panel_selection(_doc, ui.get("panel", {})))


# --- Signal handlers --------------------------------------------------------
func _on_view_changed() -> void:
	_status.set_zoom(_canvas.get_zoom())


func _on_selection_changed() -> void:
	_commands.on_selection_changed()
	_outline.refresh_wrap_count()  # the Layer face's Selection button counts the selected shapes
	_selection_readout.queue()  # deferred: this handler fires once PER id in Shape mode
	_refresh_op_gates()
	_subtract.queue_replan()  # deferred: this handler fires once PER id in Shape mode
	_simplify.queue_replan()  # same, and a plan runs the reducer over every selected face
	_target_ops.queue_replan()  # same, and a Grow plan walks every selected shape's outline
	_paint.on_selection_changed()
	_curve.sync_kind_panel()
	_outline.on_selection_changed()
	_paint.resync_flat_recolor()
	# A selected edge keeps its bend handles pinned (`CurveHandleGesture.handle_pins`); only on_hover pushes them, so a selection
	# made without moving the mouse needs this refresh.
	if _tools != null and _tools.active_id() == ToolController.Id.EDIT:
		_tools.edit_tool().curve.refresh_handles()
	_queue_layers_refresh()
	_session_log.queue_trail()


## Coalesces bursts of `_selection.changed` (box-select emits once per id) into one Layers panel rebuild, deferred to the
## end of the frame, never inline (inline coalesced nothing: a 298-shape SVG asset overflowed Godot's message queue,
## 2026-09-22). `_flush_layers_refresh` waits out a held mouse button so a pressed row is not freed mid-press
## (`LayersService.refresh_deferred`).
func _queue_layers_refresh() -> void:
	_layers.note_selection(_selection.of_kind(SelectionModel.Kind.FACE), _selection.of_kind(SelectionModel.Kind.EDGE),
		_selection.of_kind(SelectionModel.Kind.VERTEX), _selection.of_kind(SelectionModel.Kind.LINE))
	_layers_gen_at_change = _layers.refresh_gen()
	if _layers_refresh_queued:
		return
	_layers_refresh_queued = true
	_flush_layers_refresh.call_deferred()


func _flush_layers_refresh() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_layers_refresh_queued = false
	# A row click refreshes the panel itself once the button is up and already handed it the selection: a second rebuild
	# is pure waste.
	if _layers.refresh_gen() != _layers_gen_at_change and _layers.active_id() == _active_layer:
		return
	_layers_svc.refresh()


















## Empty-canvas left-click with NO tool active (EditTool's own empty-click deselect never sees it): clears the selection.
func _on_canvas_pointer_pressed_no_tool(_cell: Vector2i, additive: bool) -> void:
	if _tools.active_id() != -1 or additive:
		return
	if _canvas.pick_at_cursor()["kind"] == Picker.NONE:
		_selection.clear()
		_layers.sel.clear_selection()


## Middle-click on the canvas (a drag still pans): Alt = select + eyedrop; Outline mode = the layer climb (hiding is not
## outline work); Curve mode on an edge = cycle that edge's curve kind (CURVES.md); otherwise hide (CanvasMenusController).
func _on_canvas_middle_clicked(at: Vector2, alt: bool) -> void:
	if alt:
		_canvas_menus.eyedrop_at_cursor()
		return
	if _outline.in_mode():
		_outline.climb(at, _canvas_menus.hide_pick)
		return
	if _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.CURVE \
			and _tools.edit_tool().curve.cycle_kind_at_cursor():
		return
	_canvas_menus.hide_at_cursor()


## An arrange-menu pick runs the same handler as its key.
func _run_action(action: StringName) -> void:
	if _dispatch.has(action):
		_dispatch[action].call()






## The Trace workspace is about to cover the canvas panel: no dock page or armed pick may stay behind it.
func _on_trace_opening() -> void:
	_focus.close()
	_close_op_pages()
	_target_pick.set_picking(false)


## The Focus Bench is about to cover the canvas panel: no dock page, armed pick, Trace workspace or toolbar may stay in reach.
func _on_focus_opening() -> void:
	_trace.cancel()
	_close_op_pages()
	_target_pick.set_picking(false)
	_tools.cancel_active()
	_toolbar.visible = false


func _on_focus_closed() -> void:
	_toolbar.visible = true
	_refresh_op_gates()






func _refresh_tool_ui() -> void:
	_session_log.sync_context()
	_session_log.queue_trail()  # the trail reads the selection in the new mode's unit
	var btn := _router.current_btn()
	if btn == -1:
		_toolbar.clear_active()
	else:
		_toolbar.set_active(btn)
		_mode_bar.set_active(btn)
	# Vertices show only in the Edit tool's Vertex mode; elsewhere they just clutter the canvas.
	var show_vertices := _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.VERTEX
	_canvas.set_show_vertices(show_vertices)
	var draws := btn != -1 and ((btn >= ToolBar.Btn.ADD_SQUARE and btn <= ToolBar.Btn.ADD_CAPSULE) \
			or btn == ToolBar.Btn.LINE or btn == ToolBar.Btn.SVG_PEN)
	_canvas.set_tool_cursor(Control.CURSOR_CROSS if draws else Control.CURSOR_ARROW)  # drawing tools aim with a crosshair
	# The decimal sub-grid is capable in every Edit mode except Curve (its bend handles snap to 0.1 or an angle
	# increment themselves; `CurveHandleGesture.drag`).
	var edit_mode := _tools.edit_mode() if _tools.active_id() == ToolController.Id.EDIT else -1
	_canvas.set_decimal_grid_capable(edit_mode != -1 and edit_mode != EditTool.Mode.CURVE)
	# Stray geometry is marked red only where the user can act on a stray point or edge.
	_canvas.set_orphan_highlight_capable(edit_mode == EditTool.Mode.VERTEX or edit_mode == EditTool.Mode.EDGE)
	# Edges have no outline of their own: the modes that pick them draw them as a wireframe.
	_canvas.set_show_edge_wire(edit_mode == EditTool.Mode.EDGE or edit_mode == EditTool.Mode.CURVE)
	_target_pick.set_picking(false)  # a tool/mode change ends an armed pick (the panel itself stays open)
	_canvas.highlights.clear_hover()
	# Curve handles are Curve mode's own overlay: clear them on every other tool / mode so a stale handle from an
	# interrupted drag cannot survive a switch.
	if not (_tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.CURVE):
		_canvas.clear_curve_handles()
	# Switching tools deactivates the old one, which exits any in-progress crop (ReferenceTool
	# .deactivate() -> _exit_crop()) -- keep the panel's Move/Crop toggles in sync either way.
	_ref.sync_toggles()
	_curve.refresh_strips(_op_scope.edge_curve_mode())
	_refresh_op_gates()
	_outline.sync_mode()  # the Outline page opens and closes with Outline mode
	_target_ops.queue_replan()  # an open target-op panel reports "Switch to Face or Shape mode" outside its mode



# --- Helpers ----------------------------------------------------------------
func _after_model_change() -> void:
	_mark_dirty()
	_refresh_orphans()
	# Undo/redo and every tool edit land here; an SVG document's dock has to repaint from the
	# restored tree just as the Layers dock does for a grid one.
	_svg_tree.refresh()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_layers_svc.top_layer())
	_layers_svc.refresh()
	_refresh_status()
	_ref.refresh()
	_update_title()
	_refresh_op_gates()
	_fit.refresh_enabled()
	_paint.on_model_changed()
	_curve.sync_kind_panel()  # a right-click straighten / 0-key cycle / handle-drag promotion retypes edges without touching the selection
	_outline.sync_panel()  # a width/align/join edit made some other way (undo/redo, etc.) must not leave the panel showing stale state
	# A tool-driven SVG edit and undo/redo both land here: a pinned filter scope's data may have moved.
	# (record_change()-only dock toggles -- visibility/lock/rename -- don't reach model_changed and don't
	# affect filter stats.)
	_svg_filter.on_model_changed()
	_svg_colors.on_model_changed()
	_grid_filter.on_model_changed()
	_target_pick.sync(_doc)  # before any panel re-plans: a cutter or target lost to undo/delete is dropped NOW
	if _subtract.panel != null and _subtract.panel.visible:
		# A geometry edit, or an undo/redo, may have invalidated the pending plan (every fid in it can
		# be stale) -- re-plan against whatever the document is now.
		_subtract.refresh_preview()
	if _simplify.panel != null and _simplify.panel.visible:
		_simplify.refresh_preview()  # same hook, same reason
	if _fit.panel != null and _fit.panel.visible:
		_fit.queue_replan()  # coalesced
	# (The pick was synced above, before the Subtract re-plan: undo restores the id counter, so a stale id
	# could alias a shape minted in between.)
	_target_ops.refresh_preview()
	_outline.queue_replan()  # the art under the draft changed: the cached plan and the ghost are stale


func _set_active_layer(id: int) -> void:
	_active_layer = id
	_ctx.active_layer = id
	var l := _doc.layers.get_layer(id)
	_status.set_active_layer(l.name if l != null else "")
	_session_log.sync_context()
	_outline.follow_active_layer()


## The status line's selection text (a SVG doc's selection lives in `_svg_selection`, a SIBLING of the grid one).
func _refresh_selection_readout() -> void:
	if _doc == null:
		return
	if _doc.is_svg():
		_status.set_selection_text(str(_svg_selection.count()))
	else:
		_status.set_selection_text(SelectionReadout.text(_selection, _doc))


func _refresh_status() -> void:
	_status.set_zoom(_canvas.get_zoom())
	# SVG selection lives in _svg_selection, a SIBLING of the grid _selection (see SvgSelection's
	# own doc comment) -- reading the wrong one here left an SVG document permanently "selected 0".
	_refresh_selection_readout()
	var bounds := ExportBounds.compute(_doc)
	_status.set_canvas_size(bounds.size, _doc.is_freeform())
	_status.set_reference_size(_doc.reference.rect.size)
	var l := _doc.layers.get_layer(_active_layer)
	_status.set_active_layer(l.name if l != null else "")
	_status.set_model_counts(_model_counts_text())


## "layers 3 · sub 7 · shapes 24" for a grid document (outlines/parts excluded, see
## TopologyOps.document_counts), "nodes 142 · paths 96" for an SVG one.
func _model_counts_text() -> String:
	if _doc.is_svg():
		var c := _doc.svg.counts()
		return "nodes  %d · paths %d" % [int(c["nodes"]), int(c["paths"])]
	var c := TopologyOps.document_counts(_doc)
	return "layers  %d · sub %d · shapes %d" % [int(c["layers"]), int(c["sub_layers"]), int(c["shapes"])]


func _update_title() -> void:
	var mark := "*" if _doc_saver.dirty else ""
	var label := "%s%s" % [_doc.name, mark]
	_name_label.text = label
	var bounds := ExportBounds.compute(_doc)
	_size_label.text = "%d × %d%s" % [bounds.size.x, bounds.size.y, " (auto)" if _doc.is_freeform() else ""]
	var win := get_window()
	if win != null:
		win.title = "SVG Editor — " + label


## The open asset (or a folder above it) was renamed: the Layers panel and title follow the new key.
func _on_active_key_changed() -> void:
	_layers.rekey_asset(_current_key)
	_update_title()



func _projects_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_PROJECTS_DIR, SettingsKeys.DEFAULT_PROJECTS_DIR)


func _store_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, SettingsKeys.DEFAULT_STORE_PATH)


func _target_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)


func _ensure_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
