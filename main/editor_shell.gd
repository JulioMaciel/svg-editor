extends Control
## Top-level coordinator — the only place that wires the file bar, toolbar, panels, tools, document,
## and canvas together (SRP: everything else stays decoupled, talking through signals and
## ToolContext). Owns the active AssetDocument, SelectionModel, and History; handles file actions,
## session restore, and app-level keyboard commands (tools/modes, undo/redo, delete, nudge).

const DOUBLE_PRESS_MS := 350  # window for a quick double-tap (GG) to register
const AUTOSAVE_DELAY_SEC := 1.0  # idle time after the last edit before the debounced write fires
## Fit size for a pasted reference image on a freeform (tile_period<=0) doc — usually a brand-new
## document with no geometry yet (paste-then-trace workflow), so there's no content bbox to center
## against; a bounded doc uses its own tile_period instead (see _paste_reference).
const REFERENCE_DEFAULT_FIT_CELLS := 32
const REFERENCE_SCALE_STEP := 1.1  # per-click grow/shrink factor for the Reference panel's scale buttons

# Ribbon workspace-switch target.
enum View { DRAW, TEXTURES }

# Toolbar button -> what it activates, one table per kind (a standalone tool vs an Edit-tool mode).
# _on_toolbar walks them forward; _current_btn inverts them via find_key.
const _BTN_TO_TOOL: Dictionary[int, int] = {
	ToolBar.Btn.ADD_SQUARE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_TRIANGLE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_DIAMOND: ToolController.Id.ADD,
	ToolBar.Btn.ADD_HEXAGON: ToolController.Id.ADD,
	ToolBar.Btn.ADD_OCTAGON: ToolController.Id.ADD,
	ToolBar.Btn.ADD_CIRCLE: ToolController.Id.ADD,
	ToolBar.Btn.ADD_CAPSULE: ToolController.Id.ADD,
	ToolBar.Btn.REFERENCE: ToolController.Id.REFERENCE,
	ToolBar.Btn.LINE: ToolController.Id.LINE,
	ToolBar.Btn.DUP_SCALE: ToolController.Id.DUP_SCALE,
	ToolBar.Btn.DUP_SCALE_FREE: ToolController.Id.DUP_SCALE_FREE,
}
const _BTN_TO_MODE: Dictionary[int, int] = {
	ToolBar.Btn.VERTEX: EditTool.Mode.VERTEX,
	ToolBar.Btn.EDGE: EditTool.Mode.EDGE,
	ToolBar.Btn.FACE: EditTool.Mode.FACE,
	ToolBar.Btn.SHAPE: EditTool.Mode.SHAPE,
	ToolBar.Btn.CURVE: EditTool.Mode.CURVE,
}
## Which ShapeTypes.Type each Add-shape toolbar button drops -- all 7 buttons share Id.ADD
## (_BTN_TO_TOOL above), so _on_toolbar/_current_btn disambiguate via this table.
const _BTN_TO_SHAPE: Dictionary[int, int] = {
	ToolBar.Btn.ADD_SQUARE: ShapeTypes.Type.SQUARE,
	ToolBar.Btn.ADD_TRIANGLE: ShapeTypes.Type.TRIANGLE,
	ToolBar.Btn.ADD_DIAMOND: ShapeTypes.Type.DIAMOND,
	ToolBar.Btn.ADD_HEXAGON: ShapeTypes.Type.HEXAGON,
	ToolBar.Btn.ADD_OCTAGON: ShapeTypes.Type.OCTAGON,
	ToolBar.Btn.ADD_CIRCLE: ShapeTypes.Type.CIRCLE,
	ToolBar.Btn.ADD_CAPSULE: ShapeTypes.Type.CAPSULE,
}
## Compact tool/mode labels for DebugLog.set_context's session-log context line -- see
## _tool_context_label() and .claude/docs/SESSION_LOG.md.
const _TOOL_ID_LABEL: Dictionary[int, String] = {
	ToolController.Id.EDIT: "EDIT", ToolController.Id.ADD: "ADD",
	ToolController.Id.GRADIENT: "GRADIENT",
	ToolController.Id.REFERENCE: "REFERENCE", ToolController.Id.LINE: "LINE",
	ToolController.Id.DUP_SCALE: "DUP_SCALE", ToolController.Id.DUP_SCALE_FREE: "DUP_SCALE_FREE",
}
const _EDIT_MODE_LABEL: Dictionary[int, String] = {
	EditTool.Mode.VERTEX: "VERTEX", EditTool.Mode.EDGE: "EDGE", EditTool.Mode.FACE: "FACE",
	EditTool.Mode.SHAPE: "SHAPE", EditTool.Mode.CURVE: "CURVE",
}
## Right-click arrange menu item order (index = PopupMenu item id) -> ShortcutActions id, so the
## same _dispatch table built for the keyboard drives the menu too.
const _ARRANGE_MENU_ACTIONS: Array[StringName] = [
	ShortcutActions.SEL_COPY,
	ShortcutActions.SEL_BRING_TO_FRONT, ShortcutActions.SEL_BRING_FORWARD,
	ShortcutActions.SEL_SEND_BACKWARD, ShortcutActions.SEL_SEND_TO_BACK,
]

var _doc: AssetDocument
var _store: AssetStore  # every asset, resident in memory — see AssetStore/AssetStoreIO
var _selection := SelectionModel.new()
var _history := History.new()
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0
var _dup_scale_return_btn := -1  # toolbar button active right before Dup+Scale was picked, restored on commit
var _current_key := ""  # virtual key of the active asset in _store, e.g. "props/chair" (no extension)
var _clipboard: Dictionary = {}  # last Ctrl+C payload (a ClipboardOps blob) — never touched by
# _adopt_document, so it survives an asset switch
var _outline_clipboard: OutlineStyle = null  # last "Copy Outline Style" snapshot, see _on_shape_copy_outline_requested — same "survives an asset switch" convention as _clipboard
var _last_g_ms := -100000
var _layers_refresh_queued := false  # coalesces bursts of _selection.changed, see _queue_layers_refresh

var _flat_recolor_session: RecolorSession  # live-sync recolor of the current SelectionModel selection while the Flat accordion section is open, see _resync_flat_recolor
var _gradient_edit: GradientEditSession
var _gradient_baker: GradientBaker
var _gradient_panel: GradientPanel  # embedded in the Paint column's Gradient section: type/reverse/bar/stop-list editing
var _gradient_panel_face_id := -1  # which face the panel is currently showing/editing, -1: hidden
var _gradient_panel_change_open := false  # true mid-gesture (bar drag or swatch drag) after
# _gradient_edit.begin() but before commit() -- mirrors GradientHandleTool._change_open's lazy-begin idiom;
# one flag covers both gesture sources since Godot's exclusive mouse capture means they can't interleave
var _editing_layer_tag_id := -1  # -1: no popup-driven layer-color-tag edit in progress

var _opacity_popup: LayerOpacityPopup
var _editing_opacity_layer_id := -1
var _opacity_orig := 1.0

var _shortcuts := ShortcutMap.new()
var _dispatch: Dictionary[StringName, Callable] = {}

var _canvas: CanvasView
var _canvas_host: Control  # expand-fill host around _canvas, same as any other dock
var _view_options: ViewOptionsPanel  # floating top-right overlay: grid/edges/vertices/curve/gradient-angle-snap toggles
var _color_bar: ColorBar  # embedded in the Paint column: paint color + recent-colors history
var _paint_panel: PaintPanel  # dock column right after the canvas: every painting tool grouped in one place
var _canvas_cell_px: int = 0  # tracks current base_cell_px for the zoom-fit math
var _root_ui: VBoxContainer  # whole-UI container; its combined min size floors window-fit
var _status: StatusBar
var _toolbar: ToolBar
var _filesystem: FileSystemPanel
var _layers: LayersPanel
var _outline_panel: OutlinePanel
var _textures: TexturePanel
var _reference: ReferencePanel
# Whole-column ribbon hide/show (distinct from each DockSection's own header collapse — see
# _wire_dock_column_toggles).
var _layers_col: PanelContainer
var _textures_col: PanelContainer
var _layers_col_btn: Button
var _textures_col_btn: Button
var _tex_ws: TextureWorkspace  # owns the texture library/baker/graph-editing + both recipe docks
var _outline_ctl: OutlineStylesController  # owns the outline-style library/editing + the Outline dock
var _line_ctl: LineToolController  # owns the middle-click segment / shift+click whole-line raw-stroke editors
var _atlas_export: AtlasExportCoordinator  # owns the Atlas Export batch pipeline, run autonomously
var _export_progress_dialog: AtlasExportProgressDialog  # opened around every _run_export() call
var _color_popup: ColorEditPopup
var _tile_grid_popup: TileGridScalePopup
var _mirror_shape_popup: DirectionPickerPopup  # opened by the toolbar's single Mirror Shape trigger button
var _flip_shape_popup: DirectionPickerPopup  # opened by the toolbar's single Flip Shape trigger button
var _mirror_curve_popup: DirectionPickerPopup  # opened by the toolbar's single Copy Curve trigger button
var _shape_picker_popup: ShapePickerPopup  # opened by right-clicking the toolbar's Add Square button
var _set_outline_popup: SetOutlinePopup  # opened by a Layers-panel shape row's "Set Outline" context-menu item
var _pending_outline_kind := -1  # the shape row _set_outline_popup was opened for -- resolved when style_chosen fires
var _pending_outline_seed_id := -1
var _arrange_menu: PopupMenu  # right-click Bring to Front/Forward/Send Backward/to Back on a Face/Shape-mode hit
var _settings_dialog: SettingsDialog
var _name_label := Label.new()
var _size_label := Label.new()
var _save_dialog: FileDialog
var _open_dialog: FileDialog

# Debounced dirty-tracking writer (see Autosaver) for the document — the game-wide libraries'
# equivalents live inside TextureWorkspace / OutlineStylesController.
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


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shortcuts.load()
	_dispatch = _build_dispatch()
	_load_store()
	_setup_autosave()
	_setup_textures()
	_setup_outline()
	_setup_atlas_export()
	_gradient_baker = GradientBaker.new()
	_build_ui()
	_setup_tools()
	_new_document()
	_restore_last_document()
	await _restore_window_state()
	get_tree().set_auto_accept_quit(false)
	_schedule_startup_refit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_window_state()
		_doc_saver.flush()
		_tex_ws.flush()
		_outline_ctl.flush()
		# _export_saver is deliberately NOT flushed here -- export is manual-only (status bar click /
		# Ctrl+E); quitting with a pending export just leaves the atlas stale until next launch's edit
		# + explicit export. Source data above is already safe on disk either way.
		get_tree().quit()


## Reapplies the previous session's window size/position (windowed mode) or maximized state.
## Awaited from _ready (see there) so _schedule_startup_refit's own settle-wait starts only AFTER
## any auto-grow resize below has actually happened -- it used to fire this off unawaited, racing
## _ensure_window_fits_ui's own deferred resize: if the window grew (or the maximized state applied)
## after frame_default_view's freeform zoom fit had already run against the still-small pre-resize
## _canvas_host.size, the doc opened over-zoomed (fit to a viewport smaller than the real one),
## reported as e.g. 57% zoom on a 70x87 asset instead of the ~29% that actually fits it.
func _restore_window_state() -> void:
	var win := get_window()
	var maximized := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_MAXIMIZED, false)
	if maximized:
		win.mode = Window.MODE_MAXIMIZED
		await get_tree().process_frame  # let the maximize actually land before callers trust window/canvas size
		return
	var size := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_SIZE, Vector2i.ZERO)
	if size.x > 0 and size.y > 0:
		win.size = size
	var position := Settings.get_vector2i(SettingsKeys.SECTION_UI, SettingsKeys.UI_WINDOW_POSITION, Vector2i(-1, -1))
	if position.x >= 0 and position.y >= 0:
		win.position = position
	await _ensure_window_fits_ui()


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


## Fits CanvasView's zoom so a bounded (tile_period>0) document's whole grid — however many cells
## it has, at whatever on-screen px-per-cell the user has set — exactly fills the canvas host's
## current on-screen size (the square-est it can be: the smaller of the host's width/height), and
## centers it. No-ops for a freeform (infinite) document — see CanvasView.fit_to_available. Called
## whenever tile_period or the px-per-cell setting changes (neither resizes _canvas_host, so
## CanvasView's own self-healing NOTIFICATION_RESIZED — see canvas_view.gd — never fires for these).
## The host's own resize is instead handled by CanvasView itself now: it used to be wired here via
## _canvas_host.resized, but that signal could fire mid-settle (a DockSection resolving its
## persisted collapse state, a multi-step OS window resize) before _canvas's own anchor-propagated
## resize had landed — reading a stale _canvas_host.size at that instant desynced pan from zoom
## badly enough to park the grid off-screen. CanvasView reacting to its own NOTIFICATION_RESIZED
## has no such race (see fit_to_available/_notification there).
func _fit_zoom_to_canvas() -> void:
	_canvas.fit_to_available(_canvas_host.size)


## Belt-and-braces: forces one more authoritative fit a couple of idle frames after _ready(),
## once startup's window-restore/layout dust has fully settled — regardless of whether
## CanvasView's own self-healing NOTIFICATION_RESIZED already caught up. Cheap and idempotent, and
## covers cases that skip normal resize handling entirely (e.g. a maximized-window restore returns
## early out of _restore_window_state before even calling _ensure_window_fits_ui).
## Also re-runs frame_default_view for a freeform doc: _refresh_for_document's own call to it (at
## boot, before this function's two-frame wait) ran against a still-stale/zero _canvas_host.size,
## so a freeform doc's content-fit zoom came out wrong (parked near the origin instead of framing
## the actual artwork) — _fit_zoom_to_canvas alone can't fix that since it's fit_to_available, which
## deliberately no-ops for freeform docs.
func _schedule_startup_refit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_fit_zoom_to_canvas()
	if _doc != null and _doc.is_freeform():
		_canvas.frame_default_view(_canvas_host.size)
	# Deferred to here (not _build_draw_view, at construction time) deliberately: ViewOptionsPanel's
	# own combined minimum size (PanelContainer + its just-set stylebox override) isn't reliably
	# resolved yet at that earlier synchronous point -- same "layout hasn't settled" reason this
	# whole function already waits two frames before trusting _root_ui's minimum size above.
	_view_options.anchor_top_right()


## Grows the window (never shrinks it) so it's at least big enough for the whole UI's own combined
## minimum size (toolbar/docks/etc) — NEVER based on the document's tile_period, which only ever
## changes CanvasView's zoom (_fit_zoom_to_canvas), not any panel/window size. No-ops when
## maximized or fullscreen, since those already give the UI all the screen has to offer. Deferred
## one frame so layout has settled before sampling the minimum size.
##
## Clamped to the current screen's usable area (excludes the taskbar): the Textures dock has no
## ScrollContainer, so its natural minimum height grows unbounded with content (many texture
## recipes) — confirmed via a real rendered screenshot
## (get_viewport().get_texture().get_image().save_png(...), see CLAUDE.md gotchas) that a library
## built up over normal use had driven the combined UI minimum to 1923x3457, well past any real
## monitor. Uncapped, the OS still only gives the window the screen's actual size, so the canvas —
## sized off the *requested* height, not what was actually granted — ended up a tall sliver mostly
## off-screen, reported as "grid appears way down" / a blank canvas. Clamping here means a window
## that's still too small for the full UI just clips/overflows visibly (same as any other
## undersized-window layout), which is a far smaller problem than the window silently growing off
## the desktop.
func _ensure_window_fits_ui() -> void:
	var win := get_window()
	if win.mode == Window.MODE_MAXIMIZED or win.mode == Window.MODE_FULLSCREEN:
		return
	await get_tree().process_frame
	var min_ui := _root_ui.get_combined_minimum_size()
	var screen_size := DisplayServer.screen_get_usable_rect(win.current_screen).size
	win.size.x = clampi(maxi(win.size.x, roundi(min_ui.x)), 400, maxi(400, screen_size.x))
	win.size.y = clampi(maxi(win.size.y, roundi(min_ui.y)), 400, maxi(400, screen_size.y))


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
	_wire_dock_column_toggles()

	_textures_view = _build_textures_view()
	_textures_view.visible = false
	body.add_child(_textures_view)

	_status = StatusBar.new()
	root.add_child(_status)
	_status.export_requested.connect(_on_export_requested)

	_export_progress_dialog = AtlasExportProgressDialog.new()
	add_child(_export_progress_dialog)
	_atlas_export.export_progress.connect(_status.set_export_progress)
	_atlas_export.export_progress.connect(_export_progress_dialog.set_overall_progress)
	_atlas_export.export_phase_progress.connect(_export_progress_dialog.set_phase_progress)
	_atlas_export.export_item_logged.connect(_export_progress_dialog.log_line)

	_build_dialogs()

	# Layer color-tag popup — its only remaining caller (plain face/edge recolor moved to the
	# middle-click eyedrop + Paint Selection arm, see CLAUDE.md's Paint column standing decision).
	# Outline-style editing has its own popup instance inside OutlineStylesController, so no outline
	# signals are wired here. Gradient stop colors are edited directly in GradientPanel
	# (ColorPickerButton per row), not through this popup.
	_color_popup = ColorEditPopup.new()
	add_child(_color_popup)
	_color_popup.color_previewed.connect(_on_popup_color_preview)
	_color_popup.color_committed.connect(_on_recolor_commit)
	_color_popup.edit_cancelled.connect(_on_recolor_cancel)

	_opacity_popup = LayerOpacityPopup.new()
	add_child(_opacity_popup)
	_opacity_popup.opacity_previewed.connect(_on_layer_opacity_previewed)
	_opacity_popup.opacity_committed.connect(_on_layer_opacity_committed)
	_opacity_popup.opacity_cancelled.connect(_on_layer_opacity_cancelled)

	_tile_grid_popup = TileGridScalePopup.new()
	add_child(_tile_grid_popup)
	_tile_grid_popup.scale_chosen.connect(_on_tile_grid_scale_chosen)

	_mirror_shape_popup = DirectionPickerPopup.new()
	add_child(_mirror_shape_popup)
	var mirror_shape_tips: Dictionary[int, String] = {
		TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT: "Mirror Left to Right · mirrors the selection's left half onto its right half, replacing the right side's vertices",
		TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT: "Mirror Right to Left · mirrors the selection's right half onto its left half, replacing the left side's vertices",
		TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM: "Mirror Top to Bottom · mirrors the selection's top half onto its bottom half, replacing the bottom side's vertices",
		TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP: "Mirror Bottom to Top · mirrors the selection's bottom half onto its top half, replacing the top side's vertices",
	}
	_mirror_shape_popup.setup(ToolButton.Glyph.MIRROR_SHAPE, mirror_shape_tips)
	_mirror_shape_popup.dir_chosen.connect(_on_mirror_shape_requested)

	_flip_shape_popup = DirectionPickerPopup.new()
	add_child(_flip_shape_popup)
	var flip_shape_tips: Dictionary[int, String] = {
		TopologyOps.FlipDir.HORIZONTAL: "Flip Horizontal · mirrors the selection's vertex positions and curve bows left-right about its own bounding-box center, in place",
		TopologyOps.FlipDir.VERTICAL: "Flip Vertical · mirrors the selection's vertex positions and curve bows top-bottom about its own bounding-box center, in place",
	}
	_flip_shape_popup.setup(ToolButton.Glyph.FLIP, flip_shape_tips, [TopologyOps.FlipDir.HORIZONTAL, TopologyOps.FlipDir.VERTICAL])
	_flip_shape_popup.dir_chosen.connect(_on_flip_shape_requested)

	_mirror_curve_popup = DirectionPickerPopup.new()
	add_child(_mirror_curve_popup)
	var mirror_curve_tips: Dictionary[int, String] = {
		TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT: "Copy Curve Left to Right · copies each selected left-side edge's curve onto its already-existing mirrored right-side edge, flipped",
		TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT: "Copy Curve Right to Left · copies each selected right-side edge's curve onto its already-existing mirrored left-side edge, flipped",
		TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM: "Copy Curve Top to Bottom · copies each selected top-side edge's curve onto its already-existing mirrored bottom-side edge, flipped",
		TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP: "Copy Curve Bottom to Top · copies each selected bottom-side edge's curve onto its already-existing mirrored top-side edge, flipped",
	}
	_mirror_curve_popup.setup(ToolButton.Glyph.MIRROR_CURVE, mirror_curve_tips)
	_mirror_curve_popup.dir_chosen.connect(_on_mirror_edge_curves_requested)

	_shape_picker_popup = ShapePickerPopup.new()
	add_child(_shape_picker_popup)
	_shape_picker_popup.shape_chosen.connect(_on_shape_picked)

	_set_outline_popup = SetOutlinePopup.new()
	add_child(_set_outline_popup)
	_set_outline_popup.style_chosen.connect(_on_outline_template_chosen)

	_arrange_menu = PopupMenu.new()
	add_child(_arrange_menu)
	_arrange_menu.id_pressed.connect(_on_arrange_menu_action)

	_settings_dialog = SettingsDialog.new()
	add_child(_settings_dialog)
	_settings_dialog.setup_shortcuts(_shortcuts)
	_settings_dialog.tile_period_changed.connect(_on_tile_period_changed)
	_settings_dialog.px_per_cell_changed.connect(_on_px_per_cell_changed)
	_settings_dialog.canvas_px_changed.connect(_on_canvas_px_changed)
	_settings_dialog.page_size_changed.connect(_on_page_size_changed)
	_settings_dialog.target_dir_changed.connect(_on_target_dir_changed)
	_settings_dialog.debug_log_changed.connect(_on_debug_log_changed)
	_settings_dialog.curve_snap_changed.connect(_on_curve_snap_changed)
	_settings_dialog.curved_faces_changed.connect(_on_curved_faces_changed)
	_settings_dialog.shortcut_rebind_requested.connect(_on_rebind)
	_settings_dialog.shortcut_reset_requested.connect(_on_reset_shortcut)
	_settings_dialog.shortcut_reset_all_requested.connect(_on_reset_shortcuts)

	_atlas_export.setup(_tex_ws.library)

	_canvas.set_selection(_selection)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_canvas.view_changed.connect(_on_view_changed)
	_canvas.middle_clicked.connect(_on_canvas_middle_clicked)
	_canvas.pointer_pressed.connect(_on_canvas_pointer_pressed_no_tool)
	_canvas.secondary_pressed.connect(_on_canvas_arrange_menu)
	_canvas.grid_scale_requested.connect(_on_grid_scale_requested)
	_canvas.decimal_grid_requested.connect(_on_decimal_grid_requested)
	_selection.changed.connect(_on_selection_changed)

	_toolbar.action_selected.connect(_on_toolbar)
	_toolbar.center_view_pressed.connect(_on_center_view_pressed)
	_toolbar.grid_scale_requested.connect(_on_grid_scale_requested)
	_toolbar.decimal_grid_toggled.connect(_on_decimal_grid_toggled)
	_toolbar.mirror_shape_menu_requested.connect(_open_mirror_shape_popup)
	_toolbar.flip_shape_menu_requested.connect(_open_flip_shape_popup)
	_toolbar.mirror_curve_menu_requested.connect(_open_mirror_curve_popup)
	_toolbar.add_shape_menu_requested.connect(_open_shape_picker_popup)
	_toolbar.add_capsule_vertical_requested.connect(_on_add_capsule_vertical_requested)
	_toolbar.make_shape_requested.connect(_on_make_shape_requested)
	_toolbar.merge_vertices_requested.connect(_on_merge_vertices_requested)
	_toolbar.refresh_keycaps(_shortcuts)
	_paint_panel.refresh_keycaps(_shortcuts)
	_color_bar.set_paint_color(
		Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, SettingsKeys.DEFAULT_PAINT_COLOR))
	_refresh_color_warning(_color_bar.get_paint_color())
	_color_bar.color_changed.connect(_on_color_changed)
	_color_bar.color_committed.connect(_on_paint_color_committed)
	_tex_ws.attach_ui(_textures, _textures_dock, _texture_graph)
	_reference.opacity_changed.connect(_on_ref_opacity)
	_reference.scale_requested.connect(_on_ref_scale)
	_reference.move_toggled.connect(_on_ref_move_toggled)
	_reference.crop_toggled.connect(_on_ref_crop_toggled)
	_reference.move_to_origin_requested.connect(_on_ref_move_to_origin)
	_reference.clear_requested.connect(_on_ref_clear)
	_reference.activate_requested.connect(func() -> void: _on_toolbar(ToolBar.Btn.REFERENCE))
	_layers.add_requested.connect(_on_layer_add)
	_layers.add_sub_layer_requested.connect(_on_layer_add_sub)
	_layers.delete_requested.connect(_on_layer_delete)
	_layers.select_requested.connect(_on_layer_select)
	_layers.visibility_set.connect(_on_layer_visibility)
	_layers.lock_set.connect(_on_layer_lock)
	_layers.rename_requested.connect(_on_layer_rename)
	_layers.reorder_requested.connect(_on_layer_reorder)
	_layers.select_all_requested.connect(_on_layer_select_all)
	_layers.duplicate_requested.connect(_on_layer_duplicate)
	_layers.copy_requested.connect(_on_layer_copy)
	_layers.merge_down_requested.connect(_on_layer_merge_down)
	_layers.move_selection_requested.connect(_on_layer_move_selection)
	_layers.opacity_requested.connect(_on_layer_opacity_requested)
	_layers.color_tag_requested.connect(_on_layer_color_tag_requested)
	_layers.color_tag_cleared.connect(_on_layer_color_tag_cleared)
	_layers.shape_select_requested.connect(_on_layer_shape_select)
	_layers.panel_selection_changed.connect(_on_panel_selection_changed)
	_layers.shape_select_kind_requested.connect(_on_layer_shape_select_kind)
	_layers.shape_duplicate_requested.connect(_on_layer_shape_duplicate)
	_layers.shape_delete_requested.connect(_on_layer_shape_delete)
	_layers.shape_convert_to_lines_requested.connect(_on_layer_shape_convert_to_lines)
	_layers.shape_hover_requested.connect(_on_layer_shape_hover)
	_layers.shape_hover_cleared.connect(_on_layer_shape_hover_cleared)
	_layers.shape_visibility_set.connect(_on_shape_visibility_set)
	_layers.shape_outline_visibility_set.connect(_on_shape_outline_visibility_set)
	_layers.shape_set_outline_requested.connect(_on_shape_set_outline_requested)
	_layers.shape_remove_outline_requested.connect(_on_shape_remove_outline_requested)
	_layers.shape_copy_outline_requested.connect(_on_shape_copy_outline_requested)
	_layers.shape_paste_outline_requested.connect(_on_shape_paste_outline_requested)
	_layers.shape_rename_requested.connect(_on_shape_rename_requested)
	_layers.shape_reorder_requested.connect(_on_shape_reorder_requested)
	_layers.shape_move_to_layer_requested.connect(_on_shape_move_to_layer_requested)
	_layers.shape_whole_edit_requested.connect(_on_shape_whole_edit_requested)
	_layers.whole_layer_edit_requested.connect(_on_whole_layer_edit_requested)
	_layers.group_requested.connect(_on_group_requested)
	_layers.merge_lines_requested.connect(_on_merge_lines_requested)
	_filesystem.open_requested.connect(_do_open)
	_filesystem.new_requested.connect(_new)
	_filesystem.refresh_requested.connect(_refresh_filesystem)
	_filesystem.rename_requested.connect(_on_fs_rename)
	_filesystem.delete_requested.connect(_on_fs_delete)
	_filesystem.duplicate_requested.connect(_on_fs_duplicate)


## The SVG drawing workspace: Assets browser | tool column (Vertex/Edge/Face/Shape/Curve modes +
## arrange/grid actions, see ToolBar) | canvas | Paint column (every painting tool grouped in one
## place — color swatch/history, Gradient/Pattern/Paint buttons, gradient stop editor, Paint
## Selection toggle — see PaintPanel) | right dock of collapsible sections (Layers / Outline — see
## DockSection) | Textures column (Textures panel + Reference image, stacked). The Paint column is
## plain and always-visible (like ToolBar itself), not a collapsible DockSection. Textures keeps its
## own dedicated column for width, but is itself a DockSection so a click minimizes the whole column
## to its header strip.
func _build_draw_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	var files_dock := _build_dock_column(200)
	_filesystem = FileSystemPanel.new()
	_filesystem.size_flags_vertical = Control.SIZE_EXPAND_FILL
	files_dock.add_child(_filesystem)
	view.add_child(files_dock)

	_toolbar = ToolBar.new()
	_toolbar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(_toolbar)

	# The canvas panel fills whatever leftover space sits between the left and right docks — it
	# grows/shrinks with the window and with docked columns collapsing/expanding. CanvasView paints
	# its own full-rect background (COLOR_CANVAS_BG), so no themed wrapper Control is needed.
	# CanvasView re-fits+centers itself on its own resize (see canvas_view.gd) — the grid panel is
	# always as big as the window has room for, never a hard-coded pixel size.
	_canvas_host = Control.new()
	_canvas_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas_host.clip_contents = true
	view.add_child(_canvas_host)

	_canvas = CanvasView.new()
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas_host.add_child(_canvas)
	# No _canvas_host.resized wiring needed — CanvasView re-fits itself on its own resize (see
	# canvas_view.gd's _notification/fit_to_available), which happens automatically whenever the
	# host resizes it via its full-rect anchors.
	var saved_cell_px := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX)
	_canvas_cell_px = saved_cell_px if saved_cell_px > 0 else SettingsKeys.DEFAULT_CANVAS_CELL_PX
	_canvas.set_base_cell_px(float(_canvas_cell_px))
	_canvas.set_texture_resolver(_tex_ws.library, _tex_ws.baker)
	_canvas.set_gradient_baker(_gradient_baker)
	var tile_grid_on := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, SettingsKeys.DEFAULT_TILE_GRID_ENABLED)
	var tile_grid_scale := Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, SettingsKeys.DEFAULT_TILE_GRID_SCALE)
	_canvas.set_tile_grid(tile_grid_on, tile_grid_scale)

	var view_show_grid := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, SettingsKeys.DEFAULT_VIEW_SHOW_GRID)
	var view_show_edges := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_EDGES, SettingsKeys.DEFAULT_VIEW_SHOW_EDGES)
	var view_show_vertices := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_VERTICES, SettingsKeys.DEFAULT_VIEW_SHOW_VERTICES)
	var view_show_curve_handles := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_CURVE_HANDLES, SettingsKeys.DEFAULT_VIEW_SHOW_CURVE_HANDLES)
	var gradient_angle_snap_on := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP, SettingsKeys.DEFAULT_VIEW_GRADIENT_ANGLE_SNAP)
	_canvas.set_pref_grid(view_show_grid)
	_canvas.set_pref_edges(view_show_edges)
	_canvas.set_pref_vertices(view_show_vertices)
	_canvas.set_pref_curve_handles(view_show_curve_handles)
	_ctx.gradient_angle_snap = gradient_angle_snap_on
	# Decimal grid is deliberately session-only, not persisted -- always boots off (CanvasView
	# ._pref_decimal_grid/ToolBar's Decimal button both already default off, so nothing to set here).

	_view_options = ViewOptionsPanel.new()
	_view_options.set_state(view_show_grid, view_show_edges, view_show_vertices, view_show_curve_handles, tile_grid_on, gradient_angle_snap_on)
	_view_options.option_toggled.connect(_on_view_option_toggled)
	_view_options.tile_grid_scale_requested.connect(_open_tile_grid_popup)
	_canvas_host.add_child(_view_options)
	# anchor_top_right() is deferred to _schedule_startup_refit (a couple frames later) -- see its
	# comment there for why calling it this early bakes a wrong position/size.

	_color_bar = ColorBar.new()

	_gradient_panel = GradientPanel.new()
	_gradient_panel.set_baker(_gradient_baker)
	_gradient_panel.kind_changed.connect(_on_gradient_panel_kind_changed)
	_gradient_panel.reverse_requested.connect(_on_gradient_panel_reverse_requested)
	_gradient_panel.stop_add_requested.connect(_on_gradient_panel_stop_add_requested)
	_gradient_panel.stop_remove_requested.connect(_on_gradient_panel_stop_remove_requested)
	_gradient_panel.stop_move_requested.connect(_on_gradient_panel_stop_move_requested)
	_gradient_panel.stop_offset_previewed.connect(_on_gradient_panel_offset_previewed)
	_gradient_panel.stop_offset_committed.connect(_on_gradient_panel_offset_committed)
	_gradient_panel.stop_color_previewed.connect(_on_gradient_panel_color_previewed)
	_gradient_panel.stop_color_committed.connect(_on_gradient_panel_color_committed)

	# Paint column: every painting tool grouped in one place, right after the canvas. Doesn't own
	# ColorBar/GradientPanel -- they're parented into its slots here, keeping every existing setter/
	# signal wire above untouched.
	_paint_panel = PaintPanel.new()
	_paint_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_paint_panel.color_slot().add_child(_color_bar)
	_paint_panel.gradient_slot().add_child(_gradient_panel)
	_paint_panel.action_selected.connect(_on_toolbar)
	_paint_panel.section_changed.connect(_on_paint_panel_section_changed)
	view.add_child(_paint_panel)

	# Right dock: collapsible DockSections, each remembering its state via Settings.
	_layers_col = _build_dock_column(250)
	view.add_child(_layers_col)
	var right_vb := VBoxContainer.new()
	_layers_col.add_child(right_vb)
	_layers = LayersPanel.new()
	_layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(DockSection.new("Layers", _layers, true, true))
	_outline_panel = OutlinePanel.new()
	right_vb.add_child(DockSection.new("Outline", _outline_panel, false))

	# Textures keeps its own dock column (it wants the width for thumbnails), but is a DockSection
	# so the whole column minimizes to its header strip when collapsed. Reference image lives at the
	# bottom of this same column now (swapped with Outline, moved off the right dock).
	_textures_col = _build_dock_column(160)  # floor only — width otherwise auto-fits content
	view.add_child(_textures_col)
	var textures_vb := VBoxContainer.new()
	_textures_col.add_child(textures_vb)
	_textures = TexturePanel.new()
	_textures.embedded = true
	textures_vb.add_child(DockSection.new("Textures", _textures, true, true, "textures_column"))
	_reference = ReferencePanel.new()
	textures_vb.add_child(DockSection.new("Reference image", _reference, false))

	return view


## One dock column's outer panel: a width floor (columns auto-fit content beyond it) and
## full-row-height stretch, shared by Files/right/Textures (and the Textures workspace's own
## right dock) so every column follows the same construction instead of ad hoc literals per site.
func _build_dock_column(min_width: float) -> PanelContainer:
	var col := PanelContainer.new()
	col.custom_minimum_size = Vector2(min_width, 0)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return col


## Applies each column's persisted visibility to itself and its ribbon button. Called once, after
## _build_draw_view has constructed _layers_col/_textures_col (the ribbon buttons
## themselves are built earlier, in _build_file_bar, before those columns exist).
func _wire_dock_column_toggles() -> void:
	var layers_shown := Settings.get_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + "layers"), true)
	_layers_col.visible = layers_shown
	_layers_col_btn.button_pressed = layers_shown
	# Textures defaults OFF (Layers stays on) — new-install starting state; any prior choice
	# a user already made is still respected via Settings.
	var textures_shown := Settings.get_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + "textures"), false)
	_textures_col.visible = textures_shown
	_textures_col_btn.button_pressed = textures_shown


func _set_dock_column_visible(col: PanelContainer, shown: bool, slug: String) -> void:
	col.visible = shown
	Settings.set_bool(SettingsKeys.SECTION_UI, StringName(SettingsKeys.UI_DOCK_COLUMN_VISIBLE_PREFIX + slug), shown)


func _on_layers_col_toggled() -> void:
	_set_dock_column_visible(_layers_col, _layers_col_btn.button_pressed, "layers")


func _on_textures_col_toggled() -> void:
	_set_dock_column_visible(_textures_col, _textures_col_btn.button_pressed, "textures")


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

	var right := _build_dock_column(250)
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
	_draw_btn = _view_button("Draw", view_group, func() -> void: _set_view(View.DRAW))
	_draw_btn.button_pressed = true
	hb.add_child(_draw_btn)
	_tex_btn = _view_button("Textures", view_group, func() -> void: _set_view(View.TEXTURES))
	hb.add_child(_tex_btn)
	hb.add_child(VSeparator.new())

	hb.add_child(_file_button("New", _new))
	hb.add_child(_file_button("Import", _open))
	hb.add_child(_file_button("Save Copy", _save_as))

	# Splitter separates the file actions above from Settings -- opens the single Settings popup
	# (General/Atlas Export/Display/Keyboard Shortcuts, each an expandable DockSection).
	hb.add_child(VSeparator.new())
	hb.add_child(_file_button("Settings", _open_settings))

	# Whole-column show/hide for the Draw workspace's docks — coarser than each column's own
	# DockSection collapse (which only shrinks to a header strip, not zero width). An expand-fill
	# spacer either side of the group (this one, plus name_box's own below) roughly centers it in
	# the bar. Wired up in _wire_dock_column_toggles once _build_draw_view has built the columns.
	hb.add_child(VSeparator.new())
	var col_spacer := Control.new()
	col_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(col_spacer)
	# Explicit width floor: the pressed/hover_pressed accent stylebox (_view_button) pads more than
	# the engine's default normal-state Button stylebox, so a button whose minimum size gets computed
	# while unpressed (e.g. Textures, which defaults to hidden — see _wire_dock_column_toggles) can
	# end up a few px too narrow once it switches to the accent style, clipping the label
	# ("Textures" -> "Textur"). A shared floor wide enough for the longest label ("Textures")
	# sidesteps the mismatch regardless of which state sized it first.
	_layers_col_btn = _view_button("Layers", null, _on_layers_col_toggled)
	_layers_col_btn.custom_minimum_size.x = 92.0
	hb.add_child(_layers_col_btn)
	_textures_col_btn = _view_button("Textures", null, _on_textures_col_toggled)
	_textures_col_btn.custom_minimum_size.x = 92.0
	hb.add_child(_textures_col_btn)

	# Name + size sit together at the far right — the size chip reads the document's actual
	# computed export bounds (see _update_title), never the filename, so the two can't silently
	# disagree (F3).
	var name_box := HBoxContainer.new()
	name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_box.alignment = BoxContainer.ALIGNMENT_END
	name_box.add_theme_constant_override(&"separation", 8)
	_size_label.add_theme_color_override("font_color", ThemeProvider.COLOR_TEXT)
	name_box.add_child(_size_label)
	name_box.add_child(_name_label)
	hb.add_child(name_box)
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
## dock). Entering Textures with nothing loaded yet auto-loads the first library entry, if any.
func _set_view(view: int) -> void:
	_draw_view.visible = view == View.DRAW
	_textures_view.visible = view == View.TEXTURES
	_draw_btn.button_pressed = view == View.DRAW
	_tex_btn.button_pressed = view == View.TEXTURES
	if view == View.TEXTURES and not _tex_ws.has_open_recipe() and _tex_ws.library.size() > 0:
		_tex_ws.edit_recipe(_tex_ws.library.ids()[0])


func _build_dialogs() -> void:
	var proj_filter := PackedStringArray(["*.svgart ; SVG Editor project"])
	_save_dialog = _make_file_dialog(FileDialog.FILE_MODE_SAVE_FILE, "Save a copy", proj_filter)
	_save_dialog.file_selected.connect(_on_save_path)
	_open_dialog = _make_file_dialog(FileDialog.FILE_MODE_OPEN_FILE, "Import .svgart file", proj_filter)
	_open_dialog.file_selected.connect(_on_open_path)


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
	_ctx.color = _color_bar.get_paint_color()
	_ctx.curve_snap = Settings.get_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_CURVE_SNAP, SettingsKeys.DEFAULT_CURVE_SNAP)
	# ctx.decimal_grid is deliberately left at its false default -- decimal grid is session-only,
	# never persisted, always boots off (see the matching comment in _build_ui()).
	_ctx.gradient_kind = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_KIND, FaceGradient.Kind.LINEAR)
	_ctx.active_paint_kind = Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_PANEL_SECTION, FaceData.PaintKind.FLAT)
	_ctx.model_changed.connect(_after_model_change)
	_ctx.deselected_empty_click.connect(_layers.clear_selection)
	_flat_recolor_session = RecolorSession.new(_ctx)
	_gradient_edit = GradientEditSession.new(_ctx)
	_outline_ctl.setup(_outline_panel, self)
	_line_ctl = LineToolController.new()
	add_child(_line_ctl)
	_line_ctl.setup(_ctx, self)
	_tools = ToolController.new(_ctx)
	_tools.connect_canvas(_canvas)
	_tools.deactivate_all()  # no mode/tool active at boot -- canvas is pan/zoom-only until picked
	_tools.changed.connect(_refresh_tool_ui)
	_tools.line_whole_edit_requested.connect(_on_line_whole_edit_requested)
	_tools.add_tool().shape_type_changed.connect(_on_add_shape_type_changed)
	_tools.add_tool().set_shape_type(Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, ShapeTypes.Type.SQUARE))
	_tools.gradient_handle_tool().gradient_target_changed.connect(_on_gradient_target_changed)
	_tools.dup_scale_tool().duplicated.connect(_on_dup_scale_duplicated)
	_refresh_tool_ui()


## Creates the TextureWorkspace coordinator — it loads the (game-wide, not per-document) texture
## library, starts the offscreen baker, and later (attach_ui) wires both recipe docks + the graph
## editor. See CLAUDE.md "Texturized colors".
func _setup_textures() -> void:
	_tex_ws = TextureWorkspace.new(AUTOSAVE_DELAY_SEC)
	add_child(_tex_ws)
	_tex_ws.repaint_needed.connect(_on_texture_repaint)
	_tex_ws.open_requested.connect(func() -> void: _set_view(View.TEXTURES))
	_tex_ws.paint_color_selected.connect(func(c: Color) -> void: _ctx.color = c)
	_tex_ws.recipe_deleted.connect(_on_pattern_recipe_deleted)
	_tex_ws.set_context(_ctx)


## A recipe's pixels or the marker registry changed — repaint canvas faces using it.
func _on_texture_repaint() -> void:
	_canvas.queue_redraw()


## TextureWorkspace.recipe_deleted — unlinks any face in the *currently open* document from the
## deleted recipe (mirrors OutlineStylesController's own edge-unlink-on-delete scope; a document
## that isn't open right now just degrades gracefully to flat fill next time it's opened/exported,
## same as a dangling/missing link already does).
func _on_pattern_recipe_deleted(id: int) -> void:
	if _doc == null:
		return
	var touched := false
	for fid in _doc.faces.ids():
		var f := _doc.faces.get_face(fid)
		if f != null and f.pattern_recipe == id:
			_doc.faces.clear_pattern(fid)
			touched = true
	if _ctx.pattern_recipe == id:
		_ctx.pattern_recipe = -1
	if touched:
		_doc.emit_changed()
		_mark_dirty()


## Creates the OutlineStylesController — it loads the (game-wide, not per-document) outline style
## library (seeding one default style) and later (setup) wires the Outline dock + its own style
## editor popup. See CLAUDE.md "Outline styles".
func _setup_outline() -> void:
	_outline_ctl = OutlineStylesController.new(AUTOSAVE_DELAY_SEC)
	add_child(_outline_ctl)


## Creates the AtlasExportCoordinator — full wiring (the dialog, built by _build_ui) happens later
## via setup(). See CLAUDE.md "Atlas Export".
func _setup_atlas_export() -> void:
	_atlas_export = AtlasExportCoordinator.new()
	add_child(_atlas_export)


## Loads the single asset store once at boot — every asset lives resident in memory from here on
## (see AssetStore/AssetStoreIO). A missing file (first run, or before the one-time migration tool
## has been run against a pre-existing per-file projects dir) is a valid empty store; a genuine
## parse error just logs and starts empty too — there's nothing else to do this early at boot.
func _load_store() -> void:
	var loaded := AssetStoreIO.open(_store_path())
	if loaded == null:
		DebugLog.line("[io] asset store FAILED to parse %s -- starting empty" % _store_path())
		loaded = AssetStore.new()
	_store = loaded


func _setup_autosave() -> void:
	_doc_saver = Autosaver.new(_write_current, AUTOSAVE_DELAY_SEC)
	add_child(_doc_saver)
	_export_saver = Autosaver.new(_run_export, 0.0)  # delay unused -- flush() only ever called
	add_child(_export_saver)  # explicitly (status bar click / Ctrl+E), never on a timer


## Marks the document dirty (fast, ~1s debounced disk save) and flags the atlas export as pending --
## export itself no longer auto-fires; it only runs when the user forces a flush (status bar click
## or Ctrl+E), so the game-facing atlas can lag the doc until they ask for it.
func _mark_dirty() -> void:
	_doc_saver.mark_dirty()
	_export_saver.dirty = true
	_status.set_export_pending(true)


func _new_document() -> void:
	_save()  # flush first — the outgoing doc may itself be an unwritten untitled that _unique_key must see
	var doc := AssetDocument.new()  # tile_period defaults to 0 (freeform/infinite) — no Settings seed
	doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	doc.curved_faces = Settings.get_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, SettingsKeys.DEFAULT_CURVED_FACES)
	var key := _unique_key("untitled")
	doc.name = key.get_file()
	_adopt_document(doc, key)
	DebugLog.line("[doc] new (tile_period=%d, %d px/cell)" % [_doc.tile_period, _doc.px_per_cell])


## Swaps the incoming document in as the active one — the shared reset used by _new_document and
## _do_open: flushes the outgoing doc's pending autosave first, then rebinds ctx/canvas and re-syncs
## history/selection and every panel.
func _adopt_document(doc: AssetDocument, key: String) -> void:
	_save()  # flush any pending autosave for the outgoing doc before it's replaced
	_doc = doc
	_ctx.doc = doc
	_history.clear()
	_selection.clear()
	_current_key = key
	_doc_saver.dirty = false
	_layers.set_asset_key(key)
	_refresh_for_document()
	_refresh_filesystem()


## The whole-document UI refresh — run whenever a new document is adopted (see _adopt_document).
func _refresh_for_document() -> void:
	# A stale Gradient-tool target (or GradientPanel seed) from the PREVIOUS document would otherwise
	# point at a face id that means nothing in the new one -- more likely to bite now that selection
	# changes auto-activate the Gradient tool (see _sync_paint_target_from_selection).
	_tools.deactivate_all()
	_gradient_panel_face_id = -1
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_canvas.frame_default_view(_canvas_host.size)
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_toolbar.set_grid_scale_down_enabled(TopologyOps.can_scale_grid_down(_doc))
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_mirror_curve_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_sync_paint_target_from_selection()  # new doc/switch always starts with an empty selection -- collapses+disables the Paint column


# --- File actions -----------------------------------------------------------
func _new() -> void:
	_new_document()
	_ensure_window_fits_ui()


## Ctrl+O: imports an arbitrary standalone .svgart file (e.g. one produced by "Save a copy", or sent
## by someone else) as a new entry in the store — the store itself has nothing left to "browse to,"
## since every resident asset already shows in the FileSystem dock.
func _open() -> void:
	_open_dialog.current_dir = _projects_dir()
	_open_dialog.popup_centered()


## Ctrl+S: not exposed as a button (the app autosaves), but forces the pending debounced write to
## happen right now instead of waiting out AUTOSAVE_DELAY_SEC.
func _save() -> void:
	_doc_saver.flush()


## Ctrl+Shift+S: exports a standalone copy of the active asset to an arbitrary external .svgart file
## — a one-way disk export (e.g. for backup/sharing), not a rename. Renaming the active asset itself
## is the FileSystem dock's job now (inline rename on its row), same as any other entry.
func _save_as() -> void:
	_ensure_dir(_projects_dir())
	_save_dialog.current_dir = _projects_dir()
	_save_dialog.current_file = _doc.name + "." + DocumentIO.EXTENSION
	_save_dialog.popup_centered()


func _on_save_path(path: String) -> void:
	var err := DocumentIO.save(_doc, path)
	if err == OK:
		DebugLog.line("[io] saved copy -> %s" % path)
	else:
		DebugLog.line("[io] save copy FAILED (%d) %s" % [err, path])


## Imports `path` as a brand-new store entry (never overwrites an existing one) and switches to it.
func _on_open_path(path: String) -> void:
	var loaded := DocumentIO.open(path)
	if loaded == null:
		DebugLog.line("[io] import FAILED %s" % path)
		return
	var key := _unique_key(loaded.name if not loaded.name.is_empty() else "untitled")
	_store.serialize(key, loaded)  # seed the entry now so it's in the FileSystem dock immediately
	_adopt_document(loaded, key)
	_mark_dirty()  # the imported entry still needs to land in the store file for real
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	_ensure_window_fits_ui()
	DebugLog.line("[io] imported %s -> %s" % [path, key])


## _doc_saver's flush action — serializes the active doc into the store and writes the whole store.
func _write_current() -> bool:
	_store.serialize(_current_key, _doc)
	_ensure_dir(_store_path().get_base_dir())
	var err := AssetStoreIO.save(_store, _store_path())
	if err == OK:
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, _current_key)
		_update_title()
		DebugLog.line("[io] saved %s" % _current_key)
	else:
		DebugLog.line("[io] save FAILED (%d) %s" % [err, _current_key])
	return err == OK


## _export_saver's flush action — re-bakes + writes the atlas export for every asset in the store,
## and reflects success/failure on the status bar + the AtlasExportProgressDialog popup. Manual-only:
## this runs exclusively when the user forces a flush (status bar click / Ctrl+E), never on a timer.
## A coroutine — run_export yields to the main loop between assets and parallelizes its own CPU bake
## across worker threads (see AtlasExportCoordinator), reporting live progress via `export_progress`/
## `export_phase_progress`/`export_item_logged` (wired to both StatusBar and the dialog in _build_ui)
## instead of running as one uninterrupted blocking call — Autosaver.flush() awaits its flush_action
## either way, so this stays correct either way.
func _run_export() -> bool:
	_status.set_export_running(true)
	_export_progress_dialog.open()
	var ok: bool = await _atlas_export.run_export(_store)
	_status.set_export_status(ok)
	_export_progress_dialog.finish()
	return ok


## StatusBar's pending-export pill was clicked — runs the atlas export now. The only two triggers
## for an export are this and Ctrl+E (_export_now) -- there is no automatic background export.
func _on_export_requested() -> void:
	await _export_saver.flush()


func _do_open(key: String) -> void:
	_save()  # flush first — in case the outgoing doc has an edit still in its own debounce window
	var loaded := _store.materialize(key)
	if loaded == null:
		DebugLog.line("[io] open FAILED %s" % key)
		return
	_adopt_document(loaded, key)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, key)
	_ensure_window_fits_ui()
	DebugLog.line("[io] opened %s" % key)


func _restore_last_document() -> void:
	var last := Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, "")
	if not last.is_empty() and _store.has(last):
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
	d[ShortcutActions.FILE_EXPORT] = _export_now
	d[ShortcutActions.EDIT_UNDO] = _undo
	d[ShortcutActions.EDIT_REDO] = _redo
	d[ShortcutActions.REF_PASTE] = _paste
	d[ShortcutActions.SEL_COPY] = _copy_selection
	d[ShortcutActions.SEL_DUPLICATE] = _duplicate_selection
	d[ShortcutActions.SEL_MAKE_SHAPE] = _on_make_shape_requested
	d[ShortcutActions.SEL_MERGE_VERTICES] = _on_merge_vertices_requested
	d[ShortcutActions.SEL_DELETE] = _delete_selected
	d[ShortcutActions.SEL_BRING_TO_FRONT] = func() -> void: _apply_order_op(TopologyOps.bring_selection_to_front)
	d[ShortcutActions.SEL_BRING_FORWARD] = func() -> void: _apply_order_op(TopologyOps.bring_selection_forward)
	d[ShortcutActions.SEL_SEND_BACKWARD] = func() -> void: _apply_order_op(TopologyOps.send_selection_backward)
	d[ShortcutActions.SEL_SEND_TO_BACK] = func() -> void: _apply_order_op(TopologyOps.send_selection_to_back)
	d[ShortcutActions.TOOL_ADD_SQUARE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_SQUARE)
	d[ShortcutActions.TOOL_ADD_TRIANGLE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_TRIANGLE)
	d[ShortcutActions.TOOL_ADD_DIAMOND] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_DIAMOND)
	d[ShortcutActions.TOOL_ADD_HEXAGON] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_HEXAGON)
	d[ShortcutActions.TOOL_ADD_OCTAGON] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_OCTAGON)
	d[ShortcutActions.TOOL_ADD_CIRCLE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_CIRCLE)
	d[ShortcutActions.TOOL_ADD_CAPSULE] = func() -> void: _on_toolbar(ToolBar.Btn.ADD_CAPSULE)
	d[ShortcutActions.MODE_VERTEX] = func() -> void: _on_toolbar(ToolBar.Btn.VERTEX)
	d[ShortcutActions.MODE_EDGE] = func() -> void: _on_toolbar(ToolBar.Btn.EDGE)
	d[ShortcutActions.MODE_FACE] = func() -> void: _on_toolbar(ToolBar.Btn.FACE)
	d[ShortcutActions.MODE_SHAPE] = func() -> void: _on_toolbar(ToolBar.Btn.SHAPE)
	d[ShortcutActions.MODE_CURVE] = func() -> void: _on_toolbar(ToolBar.Btn.CURVE)
	d[ShortcutActions.CURVE_CYCLE_KIND] = func() -> void: _tools.edit_tool().cycle_curve_kind()
	d[ShortcutActions.TOOL_PAINT] = func() -> void: _paint_key(true)  # double-tap opens the picker
	d[ShortcutActions.TOOL_GRADIENT] = func() -> void: _on_toolbar(ToolBar.Btn.GRADIENT)
	d[ShortcutActions.TOOL_PATTERN] = func() -> void: _on_toolbar(ToolBar.Btn.PATTERN)
	d[ShortcutActions.TOOL_REFERENCE] = func() -> void: _on_toolbar(ToolBar.Btn.REFERENCE)
	d[ShortcutActions.TOOL_LINE] = func() -> void: _on_toolbar(ToolBar.Btn.LINE)
	d[ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	d[ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT)
	d[ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	d[ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP] = func() -> void: _on_mirror_shape_requested(TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP)
	d[ShortcutActions.FLIP_SHAPE_HORIZONTAL] = func() -> void: _on_flip_shape_requested(TopologyOps.FlipDir.HORIZONTAL)
	d[ShortcutActions.FLIP_SHAPE_VERTICAL] = func() -> void: _on_flip_shape_requested(TopologyOps.FlipDir.VERTICAL)
	d[ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT)
	d[ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT)
	d[ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM)
	d[ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP] = func() -> void: _on_mirror_edge_curves_requested(TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP)
	d[ShortcutActions.TOOL_DUP_SCALE] = func() -> void: _on_toolbar(ToolBar.Btn.DUP_SCALE)
	d[ShortcutActions.TOOL_DUP_SCALE_FREE] = func() -> void: _on_toolbar(ToolBar.Btn.DUP_SCALE_FREE)
	# ColorBar's picker is permanently embedded/visible in the Paint column now (2026-08-10) -- there's
	# nothing left to "open", so this action (still real/rebindable, see ShortcutActions) is inert.
	d[ShortcutActions.TOOL_CHANGE_COLOR] = func() -> void: pass
	d[ShortcutActions.VIEW_TILING] = _toggle_tiling
	d[ShortcutActions.VIEW_SHOW_VERTICES] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.VERTICES)
	d[ShortcutActions.VIEW_SHOW_EDGES] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.EDGES)
	d[ShortcutActions.VIEW_SHOW_CURVE_HANDLES] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.CURVE_HANDLES)
	d[ShortcutActions.VIEW_SHOW_TILE_GRID] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.TILE_GRID)
	d[ShortcutActions.VIEW_GRADIENT_ANGLE_SNAP] = func() -> void: _toggle_view_pref(ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP)
	d[ShortcutActions.VIEW_TOGGLE_DECIMAL_GRID] = _toggle_decimal_grid
	d[ShortcutActions.VIEW_CENTER] = _on_center_view_pressed
	d[ShortcutActions.GRID_SCALE_UP] = func() -> void: _on_grid_scale_requested(true)
	d[ShortcutActions.GRID_SCALE_DOWN] = func() -> void: _on_grid_scale_requested(false)
	d[ShortcutActions.GESTURE_CANCEL] = _on_escape
	d[ShortcutActions.GESTURE_CONFIRM] = func() -> void:
		_tools.confirm_active()
		_sync_reference_toggles()
	d[ShortcutActions.NUDGE_LEFT] = func() -> void: _nudge(Vector2i(-1, 0))
	d[ShortcutActions.NUDGE_RIGHT] = func() -> void: _nudge(Vector2i(1, 0))
	d[ShortcutActions.NUDGE_UP] = func() -> void: _nudge(Vector2i(0, -1))
	d[ShortcutActions.NUDGE_DOWN] = func() -> void: _nudge(Vector2i(0, 1))
	return d


# --- Escape cascade ----------------------------------------------------------
## ESC priority: (1) cancel in-progress gesture, (2) clear selection, (3) return to Edit tool --
## EXCEPT when the active tool IS the Edit tool (Vertex/Edge/Face/Shape/Curve mode selection), which
## Esc leaves alone (narrowed 2026-08-07, reversing the earlier same-day "Esc never deactivates
## anything" cut -- that went too far). The distinction: a directly-mouse-click-dependent tool (Add,
## Line, Paint, Gradient, Reference, Texture, Dup Scale, ...) still backs out on Esc, same as
## before this feature ever touched Esc at all -- only the Edit tool's 5 mode buttons are a
## "selection mode" group where Esc backing out doesn't make sense (there's no tool-less state to
## fall back to that isn't also just "no mode selected", and re-clicking the active mode/switching to
## another already covers turning it off). Those 5 buttons instead only turn off via re-clicking the
## active one, its own shortcut, or switching to a different mode (see ToolBar/ToolController).
func _on_escape() -> void:
	if _tools.cancel_active():
		_sync_reference_toggles()
		return
	if not _selection.is_empty():
		_selection.clear()
		return
	if _tools.active_id() != -1 and _tools.active_id() != ToolController.Id.EDIT:
		_tools.deactivate_all()


# --- Settings dialog ---------------------------------------------------------
func _open_settings() -> void:
	_settings_dialog.open(
		_doc.tile_period,
		_doc.px_per_cell,
		Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX),
		Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE),
		_target_dir(),
		Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true),
		_ctx.curve_snap,
		_doc.curved_faces)


## Ctrl+E: runs the atlas export now. Export is manual-only (see _mark_dirty/_run_export) -- this and
## the status bar's pending-export pill are the only two ways it ever runs.
func _export_now() -> void:
	_save()  # flush the doc first, in case the active document has an edit still in its own debounce
	_export_saver.flush()


## tile_period is a per-document, non-destructive export/tiling-preview policy flag (0 = freeform) —
## unlike the old CanvasResize-driven canvas-size popup, changing it never rescales any geometry and
## never persists a global default (new docs always start freeform).
func _on_tile_period_changed(v: int) -> void:
	_doc.tile_period = v
	_mark_dirty()
	_fit_zoom_to_canvas()  # refits when switching TO bounded; no-ops when switching to freeform
	_refresh_status()


func _on_px_per_cell_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, v)
	_doc.px_per_cell = v
	_mark_dirty()
	_refresh_status()


func _on_canvas_px_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, v)
	_canvas_cell_px = v
	_canvas.set_base_cell_px(float(v))
	_fit_zoom_to_canvas()


func _on_target_dir_changed(dir: String) -> void:
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, dir)
	_mark_dirty()  # target dir moved — re-export into the new location right away


func _on_page_size_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, v)
	_mark_dirty()


func _on_debug_log_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, on)
	DebugLog.set_enabled(on)


func _on_curve_snap_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_CURVE_SNAP, on)
	_ctx.curve_snap = on


## Toolbar Grid Scale Up/Down buttons + Ctrl+Wheel both land here (see ToolBar.grid_scale_requested/
## CanvasView.grid_scale_requested) — a normal undoable step each click. Down is a no-op when
## TopologyOps.can_scale_grid_down(_doc) is false (would round/lose geometry); the toolbar button
## is kept disabled in that state too (see _after_model_change/_refresh_for_document), this guard
## just covers the Ctrl+Wheel path (see CLAUDE.md "Grid resolution scale").
func _on_grid_scale_requested(up: bool) -> void:
	if _doc == null:
		return
	if not up and not TopologyOps.can_scale_grid_down(_doc):
		return
	_ctx.begin_change()
	if up:
		TopologyOps.scale_grid_up(_doc)
	else:
		TopologyOps.scale_grid_down(_doc)
	_ctx.end_change()
	_mark_dirty()


## ToolBar Decimal button click — applies (never persists; see the boot comments in _build_ui()/
## _setup_tools() -- decimal grid always starts off, a transient session-only state). Also flips
## ctx.decimal_grid, which is what actually unlocks 0.1-snapped EditTool dragging (the sub-grid
## overlay and the drag behavior are two effects of the same one toggle).
func _on_decimal_grid_toggled(on: bool) -> void:
	_canvas.set_pref_decimal_grid(on)
	_ctx.decimal_grid = on


## Alt+Wheel over the canvas (see CanvasView.decimal_grid_requested) — directional (up=show,
## down=hide), not a flip-toggle. Resyncs the ToolBar button silently so it doesn't loop back
## through decimal_grid_toggled.
func _on_decimal_grid_requested(show: bool) -> void:
	if show == _canvas.is_pref_decimal_grid():
		return
	_on_decimal_grid_toggled(show)
	_toolbar.set_decimal_grid_state(show)


## Keyboard-driven counterpart (VIEW_TOGGLE_DECIMAL_GRID, no default key — mouse-only by default).
func _toggle_decimal_grid() -> void:
	_on_decimal_grid_requested(not _canvas.is_pref_decimal_grid())


## Called for whichever direction the user picks in the Mirror Shape popup (DirectionPickerPopup,
## opened by the toolbar's single trigger button) or via its 4 individual keyboard shortcuts --
## only meaningful in Shape or Face mode with something selected (the trigger button is greyed out
## otherwise, see _refresh_mirror_shape_enabled, but a click/shortcut can still race a mode/
## selection change, so re-check here too). Face mode's selection is just
## the bare face id (no boundary edges/vertices auto-added, unlike Shape mode -- see
## EditTool._select_target), so TopologyOps.selection_target resolves it out to the whole shape
## the same way Duplicate & Scale does.
func _on_mirror_shape_requested(dir: int) -> void:
	if not _mirror_shape_mode_active():
		return
	var target := TopologyOps.selection_target(_doc, _selection)
	if target.is_empty():
		return
	_ctx.begin_change()
	var verts := TopologyOps.mirror_shape(_doc, target, dir)
	_ctx.end_change()
	_select_pasted({"vertices": verts})


## Shape or Face mode + a non-empty selection is the only state the Mirror Shape trigger button
## does anything in -- called after every mode switch (_refresh_tool_ui), selection change
## (_on_selection_changed), and model change/doc switch so the greyed-out state never goes stale.
func _refresh_mirror_shape_enabled() -> void:
	_toolbar.set_mirror_shape_enabled(_mirror_shape_mode_active() and not _selection.is_empty())


## Shape or Face mode + a non-empty selection -- shared by Mirror Shape (above) and Flip Shape
## (below), whose gating predicate is identical (unlike Copy Curve's, which genuinely differs:
## Edge/Curve mode + 2+ edges).
func _mirror_shape_mode_active() -> bool:
	if _tools.active_id() != ToolController.Id.EDIT:
		return false
	var mode := _tools.edit_mode()
	return mode == EditTool.Mode.SHAPE or mode == EditTool.Mode.FACE


## Called for whichever direction the user picks in the Flip Shape popup (DirectionPickerPopup,
## opened by the toolbar's single trigger button) or via its 2 individual keyboard shortcuts --
## only meaningful in Shape or Face mode with something selected, same gating as Mirror Shape (see
## _mirror_shape_mode_active, shared by both). Unlike _on_mirror_shape_requested, flip_shape never
## creates or destroys an id (every touched vertex/edge/face just moves/updates in place), so
## there's no result selection to reconcile afterward -- _selection already still points at the
## same ids.
func _on_flip_shape_requested(axis: int) -> void:
	if not _mirror_shape_mode_active():
		return
	var target := TopologyOps.selection_target(_doc, _selection)
	if target.is_empty():
		return
	_ctx.begin_change()
	TopologyOps.flip_shape(_doc, target, axis)
	_ctx.end_change()


## Shape or Face mode + a non-empty selection is the only state the Flip Shape trigger button does
## anything in -- same predicate/call-site list as Mirror Shape's own _refresh_mirror_shape_enabled.
func _refresh_flip_shape_enabled() -> void:
	_toolbar.set_flip_shape_enabled(_mirror_shape_mode_active() and not _selection.is_empty())


## Called for whichever direction the user picks in the Copy Curve popup (opened by the toolbar's
## single trigger button) or via its 4 individual keyboard shortcuts -- only meaningful in Edge or
## Curve mode with 2+ edges selected (the trigger button is greyed out otherwise, see
## _refresh_mirror_curve_enabled, but a click/shortcut can still race a mode/selection change, so
## re-check here too). Unlike Mirror Shape above, this never creates/moves geometry -- it only
## overwrites curve fields on edges that already exist, so there's no result selection to
## reconcile afterward.
func _on_mirror_edge_curves_requested(dir: int) -> void:
	if not _mirror_curve_mode_active():
		return
	var ids := _selection.of_kind(SelectionModel.Kind.EDGE)
	if ids.size() < 2:
		return
	_ctx.begin_change()
	var touched := TopologyOps.mirror_edge_curves(_doc, ids, dir)
	_ctx.end_change()
	DebugLog.line("[mirror-curve] %d edge(s) curve-copied" % touched.size())


## Edge or Curve mode + 2+ edges selected is the only state the Copy Curve trigger button does anything in
## -- called after every mode switch (_refresh_tool_ui), selection change (_on_selection_changed),
## and model change/doc switch so the greyed-out state never goes stale.
func _refresh_mirror_curve_enabled() -> void:
	_toolbar.set_mirror_curve_enabled(_mirror_curve_mode_active() and _selection.of_kind(SelectionModel.Kind.EDGE).size() >= 2)


func _mirror_curve_mode_active() -> bool:
	if _tools.active_id() != ToolController.Id.EDIT:
		return false
	var mode := _tools.edit_mode()
	return mode == EditTool.Mode.EDGE or mode == EditTool.Mode.CURVE


## Make Shape toolbar button/shortcut -- copies the selected vertices (3+) into a brand-new shape
## on the active layer, using the current paint color, same as AddShapeTool (no outline -- see
## TopologyOps.apply_outline_style). Selects the new shape afterward (same pattern as
## _duplicate_selection).
func _on_make_shape_requested() -> void:
	var ids := _selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() < 3:
		return
	_ctx.begin_change()
	var fid := TopologyOps.make_shape_from_vertices(_doc, ids, _active_layer, _ctx.color, Color.TRANSPARENT, 0.0)
	_ctx.end_change()
	_select_pasted(TopologyOps.connected_component(_doc, SelectionModel.Kind.FACE, fid))
	DebugLog.line("[make-shape] f%d from %d vertices" % [fid, ids.size()])


## Make Shape is only meaningful with 3+ vertices selected -- called after every selection change
## (_on_selection_changed) and model change/doc switch so the greyed-out state never goes stale.
func _refresh_make_shape_enabled() -> void:
	_toolbar.set_make_shape_enabled(_selection.of_kind(SelectionModel.Kind.VERTEX).size() >= 3)


## Merge Vertices toolbar button/shortcut -- averages 2+ selected vertices into one without
## breaking the shape (see TopologyOps.merge_vertices). Selects the survivor afterward, same
## "select the result" pattern _on_make_shape_requested uses.
func _on_merge_vertices_requested() -> void:
	var ids := _selection.of_kind(SelectionModel.Kind.VERTEX)
	if ids.size() < 2:
		return
	_ctx.begin_change()
	var survivor := TopologyOps.merge_vertices(_doc, ids)
	_ctx.end_change()
	_selection.clear()
	if survivor != -1:
		_selection.select_only(SelectionModel.Kind.VERTEX, survivor)
	DebugLog.line("[merge-vertices] %d -> v%d" % [ids.size(), survivor])


## Merge Vertices is only meaningful with 2+ vertices selected -- called after every selection
## change (_on_selection_changed) and model change/doc switch so the greyed-out state never goes
## stale, same pattern as _refresh_make_shape_enabled.
func _refresh_merge_vertices_enabled() -> void:
	_toolbar.set_merge_vertices_enabled(_selection.of_kind(SelectionModel.Kind.VERTEX).size() >= 2)


## Like grid-cell/px-per-cell edits, this applies to the currently open document too, not just
## future new docs.
func _on_curved_faces_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, on)
	_doc.curved_faces = on
	_mark_dirty()
	_canvas.queue_redraw()


# --- Shortcuts editor -------------------------------------------------------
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
	_paint_panel.refresh_keycaps(_shortcuts)
	_settings_dialog.refresh_shortcuts()


## T toggles the seamless-tiling preview (8 faint wrapped copies of the art around the tile).
func _toggle_tiling() -> void:
	var on := _canvas.toggle_tiling_preview()
	_status.set_tiling(on)
	DebugLog.line("[view] tiling preview %s" % ("on" if on else "off"))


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


## Face/edge deletion is a hard cascade (see TopologyOps); vertex deletion always goes through
## `dissolve_vertex` regardless of active tool mode, since vertices stay pickable/selectable in
## every mode -- a degree-2 vertex reconnects its neighbours, matching Figma-style node delete.
## Falls back to the old cascading delete on its own when the vertex isn't degree-2 (dead end,
## junction, or already stripped bare by the face/edge deletes above).
func _delete_selected() -> void:
	if _selection.is_empty():
		return
	_ctx.begin_change()
	for fid in _selection.of_kind(SelectionModel.Kind.FACE):
		TopologyOps.delete_face(_doc, fid)
	for eid in _selection.of_kind(SelectionModel.Kind.EDGE):
		TopologyOps.delete_edge(_doc, eid)
	for vid in _selection.of_kind(SelectionModel.Kind.VERTEX):
		TopologyOps.dissolve_vertex(_doc, vid)
	_selection.clear()
	_ctx.end_change()
	DebugLog.line("[delete]")


## Shared by the keyboard shortcuts and the right-click arrange menu -- `op` is one of
## TopologyOps' bring/send-selection functions (doc, face_ids, edge_ids). No-ops when nothing
## orderable (face/edge) is selected.
func _apply_order_op(op: Callable) -> void:
	var face_ids := _selection.of_kind(SelectionModel.Kind.FACE)
	var edge_ids := _selection.of_kind(SelectionModel.Kind.EDGE)
	if face_ids.is_empty() and edge_ids.is_empty():
		return
	_ctx.begin_change()
	op.call(_doc, face_ids, edge_ids)
	_ctx.end_change()


## Shift held = 8x step (8 cells, or 0.8 cell in decimal-grid mode) -- a fast-nudge modifier, same
## spirit as EditTool's own Shift cardinal/45° drag-lock but orthogonal to it (nudge has no angle to
## lock, only a distance to scale).
func _nudge(dir: Vector2i) -> void:
	var vset := _selected_vertex_set()
	if vset.is_empty():
		return
	var delta := Vector2(dir)
	if Input.is_key_pressed(KEY_SHIFT):
		delta *= 8.0
	if _ctx.decimal_grid:
		delta *= 0.1
	_ctx.begin_change()
	for vid in vset:
		var id := int(vid)
		_doc.vertices.set_pos(id, _doc.vertices.get_pos(id) + delta)
	for fid in TopologyOps.gradient_faces_fully_in(_doc, vset):
		var f := _doc.faces.get_face(fid)
		f.gradient.p0 += delta
		f.gradient.p1 += delta
	_ctx.end_change()


# --- Signal handlers --------------------------------------------------------
func _on_cursor_moved(cell: Vector2i) -> void:
	_status.set_cursor_cell(cell)


func _on_view_changed() -> void:
	_status.set_zoom(_canvas.get_zoom())


func _on_selection_changed() -> void:
	_status.set_selection_count(_selection.count())
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_mirror_curve_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_sync_paint_target_from_selection()
	_resync_flat_recolor()
	_queue_layers_refresh()


## The sole selected face's paint kind drives the Paint column: expands the matching accordion
## section, and (Gradient only) auto-switches the active tool so on-canvas axis handles appear
## without an extra click. Multi-select or an empty/edge-only selection leaves the accordion/tool
## wherever they already were — mirrors the sole-selected-face-wins precedent
## GradientHandleTool._gradient_handle_target already uses, no ambiguous "which one wins" for a
## mixed-kind multi-select. An empty selection (nothing for any "Set to X" button to act on) instead
## collapses the whole accordion and disables all 3 buttons — see PaintPanel.set_selection_active.
func _sync_paint_target_from_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	var edges := _selection.of_kind(SelectionModel.Kind.EDGE)
	_refresh_texture_target_label()
	_paint_panel.set_selection_active(not faces.is_empty() or not edges.is_empty())
	if faces.size() != 1:
		return
	var f := _doc.faces.get_face(faces[0])
	if f == null:
		return
	var kind := f.paint_kind()
	_paint_panel.expand_section(kind)
	if kind == FaceData.PaintKind.GRADIENT:
		if _tools.active_id() != ToolController.Id.GRADIENT:
			_tools.set_active(ToolController.Id.GRADIENT)
	elif _tools.active_id() == ToolController.Id.GRADIENT:
		_tools.deactivate_all()


## Selection changed while the Flat accordion section is open — commits whatever was live-previewed
## on the OLD selection (finalizing any in-flight drag so nothing is silently dropped), then begins a
## fresh session over the NEW selection. No-op while a different section is open.
func _resync_flat_recolor() -> void:
	_flat_recolor_session.commit(_color_bar.get_paint_color())
	if _ctx.active_paint_kind != FaceData.PaintKind.FLAT:
		return
	_flat_recolor_session.begin(_selection.of_kind(SelectionModel.Kind.FACE), _selection.of_kind(SelectionModel.Kind.EDGE))


## PaintPanel.section_changed — the open accordion section changed (header click or expand_section()).
## Re-derives the Flat live-recolor arm state from the current selection immediately, so manually
## opening Flat with a selection already present arms it right away rather than waiting for the next
## selection change.
func _on_paint_panel_section_changed(kind: int) -> void:
	_ctx.active_paint_kind = kind
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_PANEL_SECTION, kind)
	_resync_flat_recolor()


## Texture section's linked-recipe read-out — reflects the sole selected face's pattern_recipe, or
## hides (empty string) for a multi/empty selection.
func _refresh_texture_target_label() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.size() != 1:
		_paint_panel.set_texture_target_label("")
		return
	var f := _doc.faces.get_face(faces[0])
	if f == null or f.pattern_recipe == -1:
		_paint_panel.set_texture_target_label("No texture linked")
		return
	var r := _tex_ws.library.get_recipe(f.pattern_recipe)
	_paint_panel.set_texture_target_label("Linked: %s" % (r.name if r != null else "?"))


## Coalesces bursts of `_selection.changed` (e.g. box-select emits once per added id) into a single
## Layers panel rebuild, so canvas selection/deselection mirrors into the dock (see
## LayersPanel.refresh's canvas_selected highlighting) without rebuilding the whole row list N times.
##
## A Layers panel row's own press handler synchronously calls `_selection.clear()` (see
## `_on_layer_shape_select`) mid-press, which emits `changed` and lands here -- a plain one-shot
## `call_deferred` (the original version of this method) rebuilds on the very next frame regardless
## of whether the mouse button is still held, freeing the just-pressed row mid-hold and killing
## Godot's automatic drag-and-drop before it starts. This is a second, independent path to the exact
## same "row freed mid-gesture" bug `_deferred_refresh_layers` already guards against -- routing
## through it here too instead of a bare `call_deferred` closes it (see that method's own doc comment
## for why a self-requeuing `call_deferred` isn't safe either).
func _queue_layers_refresh() -> void:
	if _layers_refresh_queued:
		return
	_layers_refresh_queued = true
	_flush_layers_refresh()


func _flush_layers_refresh() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_layers_refresh_queued = false
	_refresh_layers()


## Right-click on the View Options panel's Tile Grid button: pop the fixed-scale picker next to it.
func _open_tile_grid_popup(global_rect: Rect2) -> void:
	_tile_grid_popup.open_near(global_rect)


## Click on the toolbar's single Mirror Shape trigger button: pop the 4-direction picker below it --
## picking a direction there calls _on_mirror_shape_requested via the popup's dir_chosen connection.
func _open_mirror_shape_popup(global_rect: Rect2) -> void:
	_mirror_shape_popup.open_near(global_rect)


## Click on the toolbar's single Flip Shape trigger button: pop the 2-direction picker below it --
## picking a direction there calls _on_flip_shape_requested via the popup's dir_chosen connection.
func _open_flip_shape_popup(global_rect: Rect2) -> void:
	_flip_shape_popup.open_near(global_rect)


## Click on the toolbar's single Copy Curve trigger button: pop the 4-direction picker below it --
## picking a direction there calls _on_mirror_edge_curves_requested via the popup's dir_chosen
## connection.
func _open_mirror_curve_popup(global_rect: Rect2) -> void:
	_mirror_curve_popup.open_near(global_rect)


## Right-click on the toolbar's Add Square button (the only one of the 4 grid buttons this opens
## for): pop the Diamond/Hexagon/Octagon picker below it -- picking one there calls _on_shape_picked
## via the popup's shape_chosen connection.
func _open_shape_picker_popup(global_rect: Rect2) -> void:
	_shape_picker_popup.open_near(global_rect)


## A pick from the shape picker reuses _on_toolbar's existing Btn.ADD_* handling (set the shape,
## activate Id.ADD) via _BTN_TO_SHAPE's reverse lookup -- same disambiguation _add_btn_for_shape()
## already does for _current_btn().
func _on_shape_picked(shape_type: int) -> void:
	_on_toolbar(_BTN_TO_SHAPE.find_key(shape_type))


## Right-click on the toolbar's Add Capsule button: activates Add Capsule (same as a plain left
## click) but places the alternate (vertical) orientation instead of the default horizontal one --
## unlike Square's right-click, this is a direct alternate placement, not a picker popup, since
## there's only ever the one alternative. _on_toolbar's own Btn.ADD_* handling always resets
## capsule_vertical to false, so this must set it back to true right after.
func _on_add_capsule_vertical_requested() -> void:
	_on_toolbar(ToolBar.Btn.ADD_CAPSULE)
	_tools.add_tool().set_capsule_vertical(true)


## A pick from the tile-grid scale picker sets the highlighted size and turns the overlay on.
func _on_tile_grid_scale_chosen(cells: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, cells)
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, true)
	_view_options.set_tile_grid_active(true)
	_canvas.set_tile_grid(true, cells)


## Recenter the camera on the artwork's content bounding box, keeping the current zoom.
func _on_center_view_pressed() -> void:
	_canvas.center_on_content(_canvas_host.size)


## View Options panel toggle — persists the pref and applies it to the canvas immediately.
func _on_view_option_toggled(option: int, on: bool) -> void:
	match option:
		ViewOptionsPanel.Option.GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, on)
			_canvas.set_pref_grid(on)
		ViewOptionsPanel.Option.EDGES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_EDGES, on)
			_canvas.set_pref_edges(on)
		ViewOptionsPanel.Option.VERTICES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_VERTICES, on)
			_canvas.set_pref_vertices(on)
		ViewOptionsPanel.Option.CURVE_HANDLES:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_CURVE_HANDLES, on)
			_canvas.set_pref_curve_handles(on)
		ViewOptionsPanel.Option.TILE_GRID:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, on)
			_canvas.set_tile_grid(on, _canvas.tile_grid_scale())
			DebugLog.line("[view] tile grid %s" % ("on" if on else "off"))
		ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP:
			Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP, on)
			_ctx.gradient_angle_snap = on


## Keyboard-driven counterpart to clicking a View Options button (ALT+1/2/5 -- see ShortcutActions
## VIEW_SHOW_*): flips the pref via the same persist+apply path as a click, then resyncs the panel's
## own button state (set_state is silent, so this doesn't re-emit option_toggled and loop back here).
func _toggle_view_pref(option: int) -> void:
	_on_view_option_toggled(option, not _current_view_pref(option))
	_view_options.set_state(_canvas.is_pref_grid(), _canvas.is_pref_edges(),
		_canvas.is_pref_vertices(), _canvas.is_pref_curve_handles(), _canvas.is_tile_grid(),
		_ctx.gradient_angle_snap)


func _current_view_pref(option: int) -> bool:
	match option:
		ViewOptionsPanel.Option.GRID: return _canvas.is_pref_grid()
		ViewOptionsPanel.Option.EDGES: return _canvas.is_pref_edges()
		ViewOptionsPanel.Option.VERTICES: return _canvas.is_pref_vertices()
		ViewOptionsPanel.Option.CURVE_HANDLES: return _canvas.is_pref_curve_handles()
		ViewOptionsPanel.Option.TILE_GRID: return _canvas.is_tile_grid()
		ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP: return _ctx.gradient_angle_snap
	return false


## AddShapeTool changed shape (one of the 5 dedicated buttons was picked) — persist it, so the next
## boot resumes with the same shape ready to drop.
func _on_add_shape_type_changed(t: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, t)


## DuplicateScaleTool committed a duplicate -- select the new geometry and hand back to whatever
## tool/mode (e.g. Shape or Face) was active before Dup+Scale was picked, so the user lands back
## where they were rather than always being dropped into Vertex mode.
func _on_dup_scale_duplicated(ids: Dictionary) -> void:
	_select_pasted(ids)
	var return_btn := _dup_scale_return_btn
	if return_btn == -1 or _is_dup_scale_btn(return_btn):
		return_btn = ToolBar.Btn.VERTEX
	_on_toolbar(return_btn)


## True for either Dup+Scale variant (Snap or Free) -- they share one DuplicateScaleTool instance
## and both need the same empty-selection guard / return-button bookkeeping.
func _is_dup_scale_btn(btn: int) -> bool:
	return btn == ToolBar.Btn.DUP_SCALE or btn == ToolBar.Btn.DUP_SCALE_FREE


func _on_toolbar(btn: int) -> void:
	if _is_dup_scale_btn(btn):
		if _selection.is_empty():
			return  # nothing selected to duplicate -- ignore the click rather than activate an inert tool
		var cur := _current_btn()
		if not _is_dup_scale_btn(cur):
			_dup_scale_return_btn = cur  # remember what was active so commit can hand back to it
	if _BTN_TO_SHAPE.has(btn):
		_tools.add_tool().set_shape_type(_BTN_TO_SHAPE[btn])
		_tools.add_tool().set_capsule_vertical(false)  # a plain left click always places the default (horizontal) orientation
	match btn:
		ToolBar.Btn.PAINT:
			_apply_flat_to_selection()
			return
		ToolBar.Btn.GRADIENT:
			_apply_gradient_to_selection()
			return
		ToolBar.Btn.PATTERN:
			_apply_texture_to_selection()
			return
	if _BTN_TO_TOOL.has(btn):
		_tools.set_active(_BTN_TO_TOOL[btn])
	elif _BTN_TO_MODE.has(btn):
		var mode: int = _BTN_TO_MODE[btn]
		if _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == mode:
			_tools.deactivate_all()  # re-clicking the active mode turns editing off, not a no-op
		else:
			_tools.set_edit_mode(mode)


## Which Add-shape toolbar button matches AddShapeTool's current shape_type -- since all 5 Add
## buttons share Id.ADD, _current_btn() can't disambiguate via a blind find_key.
func _add_btn_for_shape() -> int:
	return _BTN_TO_SHAPE.find_key(_tools.add_tool().shape_type)


## "Set to Flat" -- PaintApply.apply_flat over the current selection's faces/edges, one undo step.
## No-op if nothing applicable is selected. Deactivates the Gradient tool first if it was active
## (its target is about to stop being a gradient).
func _apply_flat_to_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	var edges := _selection.of_kind(SelectionModel.Kind.EDGE)
	if faces.is_empty() and edges.is_empty():
		DebugLog.line("[paint] Set to Flat: nothing selected, ignoring")
		return
	PaintApply.apply_flat(_ctx, faces, edges)
	_push_color_history(_ctx.color)
	if _tools.active_id() == ToolController.Id.GRADIENT:
		_tools.deactivate_all()
	_paint_panel.expand_section(FaceData.PaintKind.FLAT)


## "Set to Gradient" -- PaintApply.apply_gradient over the current selection's faces, one undo step,
## then expands the Gradient section and switches the active tool so axis handles show immediately.
## No-op if no face is selected.
func _apply_gradient_to_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if faces.is_empty():
		DebugLog.line("[paint] Set to Gradient: no face selected, ignoring")
		return
	PaintApply.apply_gradient(_ctx, faces)
	_paint_panel.expand_section(FaceData.PaintKind.GRADIENT)
	_tools.set_active(ToolController.Id.GRADIENT)


## "Set to Texture" -- PaintApply.apply_texture over the current selection's faces, one undo step.
## No-op if no face is selected or no recipe is armed (ctx.pattern_recipe, set by clicking a row in
## the Textures dock while the Texture section is open).
func _apply_texture_to_selection() -> void:
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if not PaintApply.apply_texture(_ctx, faces):
		DebugLog.line("[paint] Set to Texture: no face selected or no recipe armed, ignoring")
		return
	_push_color_history(_ctx.color)
	if _tools.active_id() == ToolController.Id.GRADIENT:
		_tools.deactivate_all()
	_paint_panel.expand_section(FaceData.PaintKind.PATTERN)
	_refresh_texture_target_label()


## Any Paint binding (default G or B) applies Flat to the current selection; pressing it twice
## within DOUBLE_PRESS_MS applies Gradient instead, landing on whichever kind (Linear/Radial) was
## last used -- the first press already applied Flat, so a double-tap reads as "Flat, then Gradient".
## Opening the color popup is a middle-click gesture (see _on_canvas_middle_clicked), not a keyboard one.
func _paint_key(allow_double: bool) -> void:
	if allow_double:
		var now := Time.get_ticks_msec()
		if now - _last_g_ms <= DOUBLE_PRESS_MS:
			_last_g_ms = -100000  # consume, so a third G doesn't immediately re-trigger
			_on_toolbar(ToolBar.Btn.GRADIENT)
			return
		_last_g_ms = now
	_on_toolbar(ToolBar.Btn.PAINT)


## Middle-click on the canvas: acts on whatever's directly under the cursor. A standalone-line edge
## opens the full raw-stroke segment editor (LineToolController), unchanged from before. A FACE's
## boundary edge instead opens the SAME editor scoped to the WHOLE shape's boundary at once
## (generalized as part of the outline redesign -- a face's boundary is one cohesive outline unit,
## same "shape" grouping used everywhere else in this codebase). A gradient face's body/axis is left
## alone entirely — a flat middle-click recolor would clobber the gradient via FaceStore.set_fill,
## and there's nothing else to open here anymore (stops/kind are the embedded GradientPanel's job
## now, see ui/gradient_panel.gd). A plain face is a select + eyedropper, not a popup (reversed as
## part of the painting-tools reorg — see CLAUDE.md's Paint column standing decision): selects the
## face and seeds the Paint column's swatch from its resolved fill; selecting it already expands the
## Flat section and arms its live-recolor (see _sync_paint_target_from_selection/_resync_flat_recolor),
## so the very next color change repaints it (and anything else selected) in place. A normal pick()
## miss (e.g. a locked layer/group, or a hidden face) falls back to Picker.pick_sole_shape -- if exactly one shape
## unambiguously occupies that point, it's the obvious target regardless of what's selected in the
## Layers panel. Nothing under the cursor is a no-op now — the picker is already always visible in
## the Paint column, so there's nothing left to open (was `ColorBar.open_color_picker()` before).
## Left-click empty canvas while NO tool is active (the app's default boot state, see Standing
## decisions "No tool active is a real, first-class state") -- ToolController._on_pressed no-ops
## entirely in that state (`_active` is null), so a plain click there never reached EditTool's own
## empty-click deselect (ctx.deselected_empty_click) at all. This is a second, independent listener
## on the same `pointer_pressed` signal, scoped to exactly the case EditTool can't handle (a real
## tool being active means EditTool is already covering this click, so bail immediately).
func _on_canvas_pointer_pressed_no_tool(_cell: Vector2i, additive: bool) -> void:
	if _tools.active_id() != -1 or additive:
		return
	if _canvas.pick_at_cursor()["kind"] == Picker.NONE:
		_selection.clear()
		_layers.clear_selection()


func _on_canvas_middle_clicked(at: Vector2) -> void:
	var hit := _canvas.pick_at_cursor()
	if hit["kind"] == Picker.NONE:
		hit = _canvas.pick_at_cursor_sole_shape()
	if hit["kind"] == SelectionModel.Kind.FACE:
		var fid: int = hit["id"]
		var f := _doc.faces.get_face(fid)
		if f == null:
			return
		if f.gradient != null:
			DebugLog.line("[gradient] middle-click no-op on gradient face f%d -- edit in the panel" % fid)
			return
		_selection.select_only(SelectionModel.Kind.FACE, fid)
		_color_bar.set_paint_color(f.fill)
		_ctx.color = f.fill
		DebugLog.line("[paint] select + eyedrop face f%d (middle-click)" % fid)
		return
	if hit["kind"] == SelectionModel.Kind.EDGE:
		var eid: int = hit["id"]
		var e := _doc.edges.get_edge(eid)
		if e == null:
			return
		var owning_fid := TopologyOps.face_owning_boundary_edge(_doc, eid)
		if owning_fid != -1:
			_line_ctl.open_whole_line_editor(TopologyOps.boundary_edge_ids(_doc, owning_fid), at)
			DebugLog.line("[outline] edit shape outline f%d (middle-click)" % owning_fid)
			return
		_line_ctl.open_segment_editor(eid, at)
		DebugLog.line("[line] edit segment e%d (middle-click)" % eid)
		return
	# Nothing under the cursor -- ColorBar's picker is already permanently visible in the Paint
	# column (2026-08-10), so there's nothing left to open here.


## Shift+left-click on a standalone line (ToolController._on_pressed intercepts it before any tool
## sees the click) -- opens the whole-chain raw-stroke editor, anchored at the live cursor position
## (the signal itself only carries edge ids, not a screen position, unlike middle_clicked).
func _on_line_whole_edit_requested(edge_ids: Array[int]) -> void:
	_line_ctl.open_whole_line_editor(edge_ids, _canvas.get_global_mouse_position())
	DebugLog.line("[line] edit whole line (%d segments, shift+click)" % edge_ids.size())


## Middle-click on a line row in the Layers panel (same whole-line editor shift+click on canvas
## opens, triggered from the dock instead), OR the "Edit Outline" context-menu item on either kind
## of shape row -- both land here, both resolve to the same whole-shape edge set (boundary for a
## FACE, standalone chain for an EDGE) via TopologyOps.shape_outline_edge_ids.
func _on_shape_whole_edit_requested(kind: int, seed_id: int, at: Vector2) -> void:
	var edge_ids := TopologyOps.shape_outline_edge_ids(_doc, kind, seed_id)
	if edge_ids.is_empty():
		return
	_line_ctl.open_whole_line_editor(edge_ids, at)
	DebugLog.line("[outline] edit whole shape outline (%d segments)" % edge_ids.size())


## Middle-click on a layer/sub-layer row whose own shapes are all standalone lines (LayersPanel
## already gates this to a lines-only layer, see _Row._lines_only) -- edits every line on that
## layer at once, unlike a single line row's own middle-click (scoped to just that one line/chain).
func _on_whole_layer_edit_requested(layer_id: int, at: Vector2) -> void:
	var edge_ids := _doc.edges.ids_in_layer(layer_id)
	if edge_ids.is_empty():
		return
	_line_ctl.open_whole_line_editor(edge_ids, at)
	DebugLog.line("[outline] edit whole layer (%d lines)" % edge_ids.size())


## Right-click arrange menu (Bring to Front/Forward/Send Backward/to Back) -- only in Face/Shape
## mode, where EditTool.on_secondary is otherwise a no-op (Vertex/Edge/Curve modes already give
## right-click a different meaning there -- dissolve/insert/straighten -- left untouched). Hitting
## something not already selected selects it first (Shape mode still expands to the whole
## connected component via EditTool.ensure_selected), then opens the menu for the resulting
## face/edge selection.
func _on_canvas_arrange_menu(_cell: Vector2i) -> void:
	if _tools.active_id() != ToolController.Id.EDIT:
		return
	var mode := _tools.edit_mode()
	if mode != EditTool.Mode.FACE and mode != EditTool.Mode.SHAPE:
		return
	var hit := _canvas.pick_at_cursor_mode(mode)
	if hit["kind"] == Picker.NONE:
		return
	if not _selection.has(hit["kind"], hit["id"]):
		_tools.edit_tool().ensure_selected(hit["kind"], hit["id"])
	if _selection.of_kind(SelectionModel.Kind.FACE).is_empty() and _selection.of_kind(SelectionModel.Kind.EDGE).is_empty():
		return
	_arrange_menu.clear()
	for i in _ARRANGE_MENU_ACTIONS.size():
		var action := _ARRANGE_MENU_ACTIONS[i]
		var combos := _shortcuts.display_strings(action)
		var hint := " (%s)" % combos[0] if not combos.is_empty() else ""
		_arrange_menu.add_item(ShortcutActions.label(action) + hint, i)
	_arrange_menu.popup(Rect2i(Vector2i(get_global_mouse_position()), Vector2i.ZERO))


func _on_arrange_menu_action(id: int) -> void:
	var action := _ARRANGE_MENU_ACTIONS[id]
	if _dispatch.has(action):
		_dispatch[action].call()


## _color_popup's only remaining caller is the layer color-tag editor (_on_layer_color_tag_requested)
## -- the plain face/edge recolor it used to also serve is gone, replaced by the middle-click
## eyedrop + Paint Selection arm (see _on_canvas_middle_clicked and CLAUDE.md's Paint column standing
## decision), so these 3 handlers no longer need to branch on _editing_layer_tag_id.
func _on_popup_color_preview(_c: Color) -> void:
	pass  # a color tag has no live canvas effect — nothing to preview


func _on_recolor_commit(c: Color) -> void:
	_doc.layers.set_color_tag(_editing_layer_tag_id, Color(c.r, c.g, c.b, 1.0))
	_mark_dirty()
	_editing_layer_tag_id = -1
	_refresh_layers()


func _on_recolor_cancel() -> void:
	_editing_layer_tag_id = -1


func _clone_gradient_stops(stops: Array[FaceGradient.Stop]) -> Array[FaceGradient.Stop]:
	var out: Array[FaceGradient.Stop] = []
	for s in stops:
		out.append(s.clone())
	return out


## GradientHandleTool.gradient_target_changed — which face (if any) the embedded GradientPanel
## should show right now. Its own DockSection wrapper (see ui/paint_panel.gd) controls actual
## visibility now — this only tracks which face's stops to seed. Guarded on actual change:
## GradientHandleTool.on_hover fires on every mouse-motion tick, and a naive unconditional reseed
## would rebuild the stop rows (and steal focus from an in-progress hex field edit) every time the
## mouse merely jiggles over an already-targeted face.
func _on_gradient_target_changed(face_id: int) -> void:
	if face_id == _gradient_panel_face_id:
		return
	if face_id == -1:
		_gradient_panel_face_id = -1
		return
	var f := _doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		_gradient_panel_face_id = -1
		return
	_gradient_panel_face_id = face_id
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


## Re-seeds the panel from the model whenever it's tracking a target — called from
## _after_model_change, so it fires on every GradientEditSession commit AND on Undo/Redo, without
## repeating a reseed call in every one of the panel-signal handlers below.
func _refresh_gradient_panel() -> void:
	if _gradient_panel_face_id == -1:
		return
	var f := _doc.faces.get_face(_gradient_panel_face_id)
	if f == null or f.gradient == null:
		_gradient_panel_face_id = -1
		return
	_gradient_panel.set_gradient(f.gradient.kind, f.gradient.stops)


func _on_gradient_panel_kind_changed(kind: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	_gradient_edit.commit(kind, _clone_gradient_stops(_gradient_edit.seed_stops()))
	_ctx.gradient_kind = kind
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_KIND, kind)


func _on_gradient_panel_reverse_requested() -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	for s in stops:
		s.offset = 1.0 - s.offset
	_sort_gradient_stops(stops)  # flipping every offset also flips ascending order -- see helper doc
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


func _on_gradient_panel_stop_add_requested(at_t: float) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var f := _doc.faces.get_face(_gradient_panel_face_id)
	var t := f.gradient.next_stop_offset() if at_t < 0.0 else at_t
	var color: Color = f.gradient.to_gradient().sample(t)
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	stops.append(FaceGradient.Stop.new(t, color))
	_sort_gradient_stops(stops)  # a mid-bar click lands `t` between two existing stops -- see helper doc
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


func _on_gradient_panel_stop_remove_requested(idx: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if stops.size() <= 2 or idx < 0 or idx >= stops.size():
		_gradient_edit.cancel()
		return
	stops.remove_at(idx)
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


## Swaps stop `idx`'s color with its neighbor at `idx + delta` (-1: the row above, +1: below) —
## offsets are left untouched, so the two rows simply exchange which color/hex shows at that list
## position (see gradient_panel.gd's stop_move_requested doc). The panel already disables the
## up/down button at whichever end has no such neighbor, but guard here too since the signal isn't
## otherwise validated.
func _on_gradient_panel_stop_move_requested(idx: int, delta: int) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	var other := idx + delta
	if idx < 0 or idx >= stops.size() or other < 0 or other >= stops.size():
		_gradient_edit.cancel()
		return
	var tmp := stops[idx].color
	stops[idx].color = stops[other].color
	stops[other].color = tmp
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)


## GradientEditSession.preview() replaces f.gradient.stops with a brand-new array of cloned Stop
## objects on every call (see gradient_edit_session.gd), orphaning whatever `stops` array the panel's
## bar was drawing from — without the explicit refresh_bar() call below, the bar's marker (position
## AND color) would sit frozen at its pre-drag state for the whole gesture, only catching up once
## _refresh_gradient_panel() ran on commit. The on-canvas shape itself has no such bug (CanvasView
## reads f.gradient fresh every redraw), which is why only the panel's own bar visibly lagged.
func _on_gradient_panel_offset_previewed(idx: int, t: float) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open:
		if not _gradient_edit.begin(_gradient_panel_face_id):
			return
		_gradient_panel_change_open = true
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if idx < 0 or idx >= stops.size():
		return
	stops[idx].offset = t
	_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
	_gradient_panel.refresh_bar(stops)


## Re-sorts before landing the commit -- dragging a stop's marker past a neighbor's on the bar
## must not leave the Stops list's row order (still the pre-drag array order) out of sync with the
## bar's actual left-to-right marker order (the bug this fixes: the list kept showing the dragged
## stop at its old row position even though its marker had visibly moved past another one). Tracks
## the dragged Stop object through the sort and re-selects its new index BEFORE commit() triggers
## the reseed chain (set_gradient -> _rebuild_stops_list, synchronous), so the right row still shows
## highlighted afterward instead of whichever stop happens to now sit at the old numeric index.
func _on_gradient_panel_offset_committed(idx: int, t: float) -> void:
	if _gradient_panel_face_id == -1 or not _gradient_panel_change_open:
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	var dragged: FaceGradient.Stop = null
	if idx >= 0 and idx < stops.size():
		stops[idx].offset = t
		dragged = stops[idx]
	_sort_gradient_stops(stops)
	if dragged != null:
		_gradient_panel.select_stop(stops.find(dragged))
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)
	_gradient_panel_change_open = false


## Keeps `stops` in the same offset-ascending order FaceGradient.add_stop/set_stop already enforce
## as their own class invariant (_sort_stops) -- GradientEditSession._apply() writes whatever it's
## given verbatim, with no sort of its own, so any handler whose edit can change stops' relative
## offset order (drag, add-mid-bar, reverse) must re-sort here before commit, or the Stops list's
## row order (array order) silently falls out of sync with the bar's actual left-to-right marker
## order (offset order) -- see DEVLOG 2026-08-06.
func _sort_gradient_stops(stops: Array[FaceGradient.Stop]) -> void:
	stops.sort_custom(func(a: FaceGradient.Stop, b: FaceGradient.Stop) -> bool: return a.offset < b.offset)


func _on_gradient_panel_color_previewed(idx: int, c: Color) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open:
		if not _gradient_edit.begin(_gradient_panel_face_id):
			return
		_gradient_panel_change_open = true
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if idx < 0 or idx >= stops.size():
		return
	stops[idx].color = c
	_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
	_gradient_panel.refresh_bar(stops)


func _on_gradient_panel_color_committed(idx: int, c: Color) -> void:
	if _gradient_panel_face_id == -1:
		return
	if not _gradient_panel_change_open and not _gradient_edit.begin(_gradient_panel_face_id):
		return
	var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
	if idx >= 0 and idx < stops.size():
		stops[idx].color = c
	_gradient_edit.commit(_gradient_edit.seed_kind(), stops)
	_gradient_panel_change_open = false


## Ctrl+V: adopts the clipboard image as the tracing reference (replaces any existing one). A no-op
## if the clipboard holds no image. One undo step. Only reached by _paste() when the internal
## shape/layer clipboard is empty — see _paste()'s own doc comment.
func _paste_reference() -> void:
	if not DisplayServer.clipboard_has_image():
		return
	var img := DisplayServer.clipboard_get_image()
	if img == null or img.is_empty():
		return
	_ctx.begin_change()
	var fit_cells := _doc.tile_period if _doc.tile_period > 0 else REFERENCE_DEFAULT_FIT_CELLS
	_doc.reference.set_from_image(img, fit_cells)
	_ctx.end_change()
	DebugLog.line("[reference] pasted %dx%d image" % [img.get_width(), img.get_height()])


func _copy_selection() -> void:
	if _selection.is_empty():
		return
	var blob := ClipboardOps.copy_selection(_doc, _selection)
	if blob.is_empty():
		return
	_clipboard = blob
	DebugLog.line("[clipboard] copied selection (%d edges, %d faces)" % [
		(blob["edges"] as Array).size(), (blob["faces"] as Array).size()])


## Internal shape/layer clipboard always wins over the OS image clipboard. Pastes back into the
## same open document (offset, so it's visibly distinct from the original) or, after switching
## assets via the FileSystem dock, into a different one — _clipboard is fully self-contained (see
## its own field comment). Falls back to the pre-existing OS-image reference paste only when the
## internal clipboard is empty.
func _paste() -> void:
	match _clipboard.get("kind", ""):
		"selection":
			_ctx.begin_change()
			var new_ids := ClipboardOps.paste_selection(_doc, _clipboard, _active_layer)
			_ctx.end_change()
			_select_pasted(new_ids)
			DebugLog.line("[clipboard] pasted selection onto layer %d" % _active_layer)
		"layer":
			_ctx.begin_change()
			var new_id := ClipboardOps.paste_layer(_doc, _clipboard)
			_ctx.end_change()
			if new_id != -1:
				_set_active_layer(new_id)
			_refresh_layers()
			DebugLog.line("[clipboard] pasted layer -> L%d" % new_id)
		_:
			_paste_reference()


## Same {"vertices","edges","faces"} shape ClipboardOps.paste_selection, TopologyOps
## .commit_duplicate_scaled, and TopologyOps.mirror_shape (vertices only) all return. Also extends
## the Layers panel's edit-focus scope (CanvasView.add_edit_focus_vertex) with every new vertex --
## a stale focus snapshot from before the op has no way to know about ids that didn't exist yet, so
## without this the new geometry's handles vanish/become unpickable the instant the transient
## selection set here stops covering them (see DEVLOG 2026-08-03, the edge-insert regression this
## same bug class was first caught on).
func _select_pasted(ids: Dictionary) -> void:
	_selection.clear()
	for v in ids.get("vertices", []):
		_selection.add(SelectionModel.Kind.VERTEX, int(v))
		_canvas.add_edit_focus_vertex(int(v))
	for e in ids.get("edges", []):
		_selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in ids.get("faces", []):
		_selection.add(SelectionModel.Kind.FACE, int(f))


func _on_layer_copy(id: int) -> void:
	var blob := ClipboardOps.copy_layer(_doc, id)
	if blob.is_empty():
		return
	_clipboard = blob
	DebugLog.line("[clipboard] copied layer %d" % id)


## Ctrl+D on canvas: copy + paste the current selection in one undo step, onto the same
## (active) layer, offset by ClipboardOps.PASTE_OFFSET -- same mechanics as _copy_selection +
## _paste's "selection" branch, just fused into one step and without touching _clipboard (a
## duplicate isn't a copy the user asked to keep around for a later, unrelated paste).
func _duplicate_selection() -> void:
	if _selection.is_empty():
		return
	var blob := ClipboardOps.copy_selection(_doc, _selection)
	if blob.is_empty():
		return
	_ctx.begin_change()
	var new_ids := ClipboardOps.paste_selection(_doc, blob, _active_layer)
	_ctx.end_change()
	_select_pasted(new_ids)
	DebugLog.line("[duplicate] duplicated selection (%d edges, %d faces)" % [
		(blob["edges"] as Array).size(), (blob["faces"] as Array).size()])


## Layers panel per-shape "Duplicate" (right-click a single shape/line row): duplicates just that
## row's own shape (TopologyOps.shape_component -- same unit z-order/hide/rename already treat as
## "the shape"), regardless of what's currently selected on canvas, onto the shape's own layer.
## See "Directional duplicate naming" (CLAUDE.md): if the source shape/line's own name carries a
## lone left/right cue, the copy is flipped horizontally in place and named with the opposite term
## instead of keeping the default auto "Shape N"/"Line N" label.
func _on_layer_shape_duplicate(kind: int, seed_id: int) -> void:
	var layer_id := -1
	var src_name := ""
	if kind == SelectionModel.Kind.FACE:
		var f := _doc.faces.get_face(seed_id)
		if f == null:
			return
		layer_id = f.layer
		src_name = f.name
	else:
		var e := _doc.edges.get_edge(seed_id)
		if e == null:
			return
		layer_id = e.layer
		src_name = e.name
	var comp := TopologyOps.shape_component(_doc, kind, seed_id)
	var blob := ClipboardOps.copy_component(_doc, comp)
	if blob.is_empty():
		return
	_ctx.begin_change()
	var new_ids := ClipboardOps.paste_selection(_doc, blob, layer_id)
	var swapped_name := TopologyOps.opposite_directional_name(src_name)
	if swapped_name != "":
		TopologyOps.flip_shape(_doc, new_ids, TopologyOps.FlipDir.HORIZONTAL)
		var new_seed_id := TopologyOps.mapped_new_seed(kind, seed_id, comp, new_ids)
		if new_seed_id != -1:
			TopologyOps.set_shape_name(_doc, kind, new_seed_id, swapped_name)
	_ctx.end_change()
	_select_pasted(new_ids)
	_refresh_layers()
	DebugLog.line("[layers] duplicated shape kind=%d seed=%d -> layer %d" % [kind, seed_id, layer_id])


## Layers panel per-shape "Delete" (right-click a single shape/line row): deletes just that row's
## own shape (TopologyOps.delete_shape -- same shape_component unit "Duplicate" above uses),
## regardless of what's currently selected on canvas. NOT connected_component -- a touching-but-
## separate shape (sharing just a vertex, or even a whole boundary edge with a neighboring face)
## must not get swept in or corrupted.
func _on_layer_shape_delete(kind: int, seed_id: int) -> void:
	var comp := TopologyOps.shape_component(_doc, kind, seed_id)
	if (comp["edges"] as Array).is_empty() and (comp["faces"] as Array).is_empty():
		return
	_ctx.begin_change()
	var result := TopologyOps.delete_shape(_doc, kind, seed_id)
	_ctx.end_change()
	for fid in (result["faces"] as Array):
		_selection.remove(SelectionModel.Kind.FACE, int(fid))
	for eid in (result["edges"] as Array):
		_selection.remove(SelectionModel.Kind.EDGE, int(eid))
	for vid in (result["vertices"] as Array):
		if not _doc.vertices.has(int(vid)):
			_selection.remove(SelectionModel.Kind.VERTEX, int(vid))
	_refresh_layers()
	DebugLog.line("[layers] deleted shape kind=%d seed=%d" % [kind, seed_id])


## Layers panel per-shape "Convert to Lines" (right-click a single FACE-kind row): discards the
## shape's fill/polygon identity and reborns its boundary as fully independent standalone lines on
## a fresh sub-layer of the shape's own layer (see TopologyOps.convert_shape_to_lines). FACE-only --
## the context menu only ever offers this for a FACE row.
func _on_layer_shape_convert_to_lines(kind: int, seed_id: int) -> void:
	if kind != SelectionModel.Kind.FACE:
		return
	_ctx.begin_change()
	var sub_id := TopologyOps.convert_shape_to_lines(_doc, seed_id)
	_ctx.end_change()
	if sub_id != -1:
		_set_active_layer(sub_id)
		DebugLog.line("[layers] converted shape %d to lines on sub-layer #%d" % [seed_id, sub_id])
	_refresh_layers()


## A live view tweak (like layer visibility) — not its own undo step.
func _on_ref_opacity(v: float) -> void:
	_doc.reference.opacity = v
	_doc.emit_changed()
	_mark_dirty()


## Grows/shrinks the reference rect by REFERENCE_SCALE_STEP around its own center (the panel's ++/--
## buttons raise the step to the 10th power for a x10 jump instead), floored at ReferenceTool
## .MIN_SIZE so a shrink can't collapse it to nothing. Undo-tracked, unlike the live-tweak
## visibility/opacity handlers above — same category as ReferenceTool's own drag-resize. When the
## panel's link-drawing toggle is on, also scales the whole document's geometry by the same factor
## around the same center (TopologyOps.scale_document_around, rounded to whole grid cells) as one
## combined undo step.
func _on_ref_scale(up: bool, big: bool, scale_drawing: bool) -> void:
	if _doc.reference.is_empty():
		return
	var rect := _doc.reference.rect
	var step := pow(REFERENCE_SCALE_STEP, 10.0) if big else REFERENCE_SCALE_STEP
	var factor := step if up else 1.0 / step
	var new_size := rect.size * factor
	if not up:
		new_size = Vector2(maxf(new_size.x, ReferenceTool.MIN_SIZE), maxf(new_size.y, ReferenceTool.MIN_SIZE))
	var center := rect.position + rect.size * 0.5
	_ctx.begin_change()
	_doc.reference.rect = Rect2(center - new_size * 0.5, new_size)
	if scale_drawing:
		TopologyOps.scale_document_around(_doc, center, factor)
	_ctx.end_change()


## Panel's Move toggle. Pressed on: switches to the Reference tool (if not already active) so a
## canvas drag moves/resizes the image, exactly like it always could -- this button is just a
## discoverable on-ramp into that, not a new capability. Pressed off (re-click): there's no pending
## state to apply (a drag already commits live, see ReferenceTool), so this just leaves the tool
## entirely, mirroring what Esc's "no gesture, no selection" step already does.
func _on_ref_move_toggled(on: bool) -> void:
	if not on:
		_tools.deactivate_all()
		_sync_reference_toggles()
		return
	if _doc.reference.is_empty():
		_reference.set_move_active(false)  # nothing to move -- revert the toggle
		return
	_on_toolbar(ToolBar.Btn.REFERENCE)
	_sync_reference_toggles()


## Panel's Crop toggle. Pressed on: switches to the Reference tool (if not already active) and
## starts its on-canvas crop-selection gesture. Pressed off (re-click): applies whatever selection
## is pending, same as Enter -- ReferenceTool.confirm() owns ctx.begin_change()/end_change() for
## that step directly and is a safe no-op if nothing was actually being cropped.
func _on_ref_crop_toggled(on: bool) -> void:
	if not on:
		_tools.reference_tool().confirm()
		_sync_reference_toggles()
		return
	if _doc.reference.is_empty():
		_reference.set_crop_active(false)  # nothing to crop -- revert the toggle
		return
	_on_toolbar(ToolBar.Btn.REFERENCE)
	_tools.reference_tool().start_crop()
	_sync_reference_toggles()


## Snaps the reference rect's top-left back to (0, 0), keeping its size -- useful after a crop,
## which never re-centers the placement (see ReferenceTool.confirm). Undo-tracked, same category as
## _on_ref_scale/_on_ref_clear, unlike the live-tweak opacity handler.
func _on_ref_move_to_origin() -> void:
	if _doc.reference.is_empty():
		return
	var rect := _doc.reference.rect
	if rect.position == Vector2.ZERO:
		return
	_ctx.begin_change()
	_doc.reference.rect = Rect2(Vector2.ZERO, rect.size)
	_ctx.end_change()


func _on_ref_clear() -> void:
	if _doc.reference.is_empty():
		return
	_ctx.begin_change()
	_doc.reference = ReferenceImage.new()
	_ctx.end_change()


func _refresh_reference() -> void:
	var ref := _doc.reference
	_reference.set_state(ref.opacity, not ref.is_empty())


## Compact "TOOL" or "TOOL/MODE" label for the session log's context line -- ADD includes the
## active shape type (cheap, ShapeTypes.label() already backs the tool's own [add] log line).
func _tool_context_label() -> String:
	var id := _tools.active_id()
	var label: String = _TOOL_ID_LABEL.get(id, "NONE")
	if id == ToolController.Id.EDIT:
		label += "/" + _EDIT_MODE_LABEL.get(_tools.edit_mode(), "?")
	elif id == ToolController.Id.ADD:
		label += "/" + ShapeTypes.label(_tools.add_tool().shape_type).to_upper()
	return label


func _refresh_tool_ui() -> void:
	DebugLog.set_context(_current_key, _tool_context_label(), _active_layer)
	var btn := _current_btn()
	if btn == -1:
		_toolbar.clear_active()
	else:
		_toolbar.set_active(btn)
	# Vertices only make sense as a topology-editing affordance -- show them solely in Edit
	# tool's Vertex mode; every other mode/tool (Edge/Face/Shape/Curve, Gradient, Add,
	# Line, Reference) just clutters the canvas with them.
	var show_vertices := _tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.VERTEX
	_canvas.set_show_vertices(show_vertices)
	# Off-grid edges' muted "locked" read-only tint (see CLAUDE.md "Decimal (0.1) sub-grid") is only
	# actionable from Edge or Curve mode -- everywhere else it just repaints a perfectly normal-
	# looking edge's real stroke for a reason the user can't act on from that mode.
	var edit_mode := _tools.edit_mode() if _tools.active_id() == ToolController.Id.EDIT else -1
	_canvas.set_show_edge_readonly_tint(edit_mode == EditTool.Mode.EDGE or edit_mode == EditTool.Mode.CURVE)
	_canvas.clear_hover()
	# Curve handles are Curve mode's own overlay (EditTool.on_hover only ever sets them there) --
	# belt-and-suspenders clear here too, same spot vertices/hover already get reset on every
	# tool/mode change, so a stale handle from a HANDLE-drag interrupted mid-gesture can't survive
	# a mode switch or full deactivate.
	if not (_tools.active_id() == ToolController.Id.EDIT and _tools.edit_mode() == EditTool.Mode.CURVE):
		_canvas.clear_curve_handles()
	# Switching tools deactivates the old one, which exits any in-progress crop (ReferenceTool
	# .deactivate() -> _exit_crop()) -- keep the panel's Move/Crop toggles in sync either way.
	_sync_reference_toggles()
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_mirror_curve_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()


## Recomputes ReferencePanel's Move/Crop toggle states from the Reference tool's actual state,
## rather than any single caller guessing what it should be -- both buttons only ever reflect
## ground truth, so callers can freely mix _on_toolbar (which itself fires this indirectly via
## _refresh_tool_ui) with a following call to this, in any order, and always end up correct. Move
## reads as "the tool is active and not specifically cropping" (dragging plainly moves/resizes),
## which stays true after an Esc/Enter that ends a crop without leaving the tool -- intentional,
## since dragging really does go back to plain move/resize at that point.
func _sync_reference_toggles() -> void:
	var ref_tool := _tools.reference_tool()
	var ref_active := _tools.active_id() == ToolController.Id.REFERENCE
	_reference.set_move_active(ref_active and not ref_tool.is_cropping())
	_reference.set_crop_active(ref_tool.is_cropping())


## Inverse of _on_toolbar's tables: which toolbar button represents the active tool (or, for the
## Edit tool, its active mode). Id.GRADIENT is no longer in _BTN_TO_TOOL (Flat/Gradient/Texture are
## momentary "Set to X" actions now, not toggled tools with a pressed state to reflect) — guarded
## explicitly rather than falling through to a bad find_key lookup.
func _current_btn() -> int:
	var id := _tools.active_id()
	if id == -1:
		return -1
	if id == ToolController.Id.EDIT:
		var mode_btn: int = _BTN_TO_MODE.find_key(_tools.edit_mode())
		return mode_btn
	if id == ToolController.Id.ADD:
		return _add_btn_for_shape()
	if id == ToolController.Id.GRADIENT:
		return -1
	var tool_btn: int = _BTN_TO_TOOL.find_key(id)
	return tool_btn


func _on_color_changed(c: Color) -> void:
	_ctx.color = c
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, c)
	_refresh_color_warning(c)
	if _ctx.active_paint_kind == FaceData.PaintKind.FLAT:
		_flat_recolor_session.preview(c)  # live feedback only, no undo step -- see _on_paint_color_committed


## ColorBar.color_committed — a color choice is final (picker popup closed, or a history swatch was
## clicked). If the Flat accordion section is open, collapses whatever was just live-previewed into
## one undo step and re-begins the session over the same selection so the next drag can preview
## again (RecolorSession.commit() always ends the session, see recolor_session.gd) — then feeds the
## recent-colors history the same way PaintApply's own callers do, since this IS a paint action.
func _on_paint_color_committed(c: Color) -> void:
	if _ctx.active_paint_kind != FaceData.PaintKind.FLAT:
		return
	_flat_recolor_session.commit(c)
	_push_color_history(c)
	_flat_recolor_session.begin(_selection.of_kind(SelectionModel.Kind.FACE), _selection.of_kind(SelectionModel.Kind.EDGE))


## Warns (non-blocking) when the paint color matches a registered texture marker within the same
## epsilon the game shader matches on — painting with it renders textured, not flat.
func _refresh_color_warning(c: Color) -> void:
	var hit: TextureRecipe = _tex_ws.library.recipe_for_color(c)
	_color_bar.set_color_warning("" if hit == null else
		"Matches texture “%s” — faces painted with it render textured." % hit.name)


## A color actually landed on the model via a "Set to X" action (Flat fill/stroke or Texture tint,
## not a gradient) — feeds the app-wide RecentColors history (ColorBar's strip mirrors it). Called
## directly by _apply_flat_to_selection/_apply_texture_to_selection now (was PaintTool.painted, a
## signal — that click-to-paint tool is gone).
func _push_color_history(c: Color) -> void:
	RecentColors.push(c)


func _on_layer_add() -> void:
	_ctx.begin_change()
	var id := _doc.layers.add()
	_ctx.end_change()
	_set_active_layer(id)
	_refresh_layers()


## Right-click "Add Sub-layer" on a top-level row -- LayersPanel already refuses to offer this item
## on a sub-layer row, so `_doc.layers.add_sub_layer`'s own one-level-only guard is just defense in
## depth here (its -1 return is checked, never surfaced to the user).
func _on_layer_add_sub(parent_id: int) -> void:
	_ctx.begin_change()
	var id := _doc.layers.add_sub_layer(parent_id)
	_ctx.end_change()
	if id != -1:
		_set_active_layer(id)
	_refresh_layers()


## Deleting `id` cascades into its own sub-layers too (TopologyOps.delete_layer) -- the "always keep
## at least one layer" guard must therefore compare against however many layers this delete would
## actually remove (1 + `id`'s current sub-layer count), not just 1.
func _on_layer_delete(id: int) -> void:
	var remove_count := 1 + _doc.layers.children_of(id).size()
	if _doc.layers.count() <= remove_count:
		return
	_ctx.begin_change()
	TopologyOps.delete_layer(_doc, id)
	_ctx.end_change()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()


func _on_layer_select(id: int) -> void:
	_selection.clear()  # drop any stale selection so the panel's own focus scope actually shows
	_set_active_layer(id)
	_deferred_refresh_layers()


func _on_layer_visibility(id: int, vis: bool) -> void:
	_doc.layers.set_visible(id, vis)
	_doc.emit_changed()
	_mark_dirty()


## Lock is a live view/edit-gating tweak (like visibility) — not its own undo step.
func _on_layer_lock(id: int, locked: bool) -> void:
	_doc.layers.set_locked(id, locked)
	_doc.emit_changed()
	_mark_dirty()


func _on_layer_reorder(id: int, to_index: int) -> void:
	_ctx.begin_change()
	_doc.layers.reorder(id, to_index)
	_ctx.end_change()
	_refresh_layers()


func _on_layer_rename(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	_doc.layers.rename(id, new_name)
	_mark_dirty()
	_refresh_layers()


func _on_layer_select_all(id: int) -> void:
	_selection.clear()
	for eid in _doc.edges.ids_in_layer(id):
		_selection.add(SelectionModel.Kind.EDGE, eid)
	for fid in _doc.faces.ids_in_layer(id):
		_selection.add(SelectionModel.Kind.FACE, fid)


## Layers panel shape row click: joins the row into the panel's own multi-select (see
## LayersPanel.panel_selection_changed / _on_panel_selection_changed below, which actually resolves
## the canvas edit-focus) and marks its layer active (unrelated "new shapes go here" concept) --
## deliberately does NOT populate `_selection`; use the row's right-click "Select ..." actions
## (_on_layer_shape_select_kind) to actually select.
func _on_layer_shape_select(layer_id: int, _kind: int, _seed_id: int) -> void:
	_selection.clear()  # drop any stale selection so the panel's own focus scope actually shows
	_set_active_layer(layer_id)
	_deferred_refresh_layers()


## Layers panel shape row right-click -> "Select Vertices"/"Select Edges"/"Select Faces"/"Select
## Shape"/"Select Line": the explicit, opt-in path to actually populate `_selection` from a Layers
## panel row (a plain click deliberately doesn't, see _on_layer_shape_select above).
## `select_kind` is a `SelectionModel.Kind` to select just that part, or `LayersPanel.SELECT_ALL`
## for the whole connected component ("Select Shape"/"Select Line"). Either way the toolbar's Edit
## mode switches to match, same as clicking the mode button directly would.
func _on_layer_shape_select_kind(kind: int, seed_id: int, select_kind: int) -> void:
	var comp := TopologyOps.connected_component(_doc, kind, seed_id)
	_selection.clear()
	match select_kind:
		SelectionModel.Kind.VERTEX:
			for v in comp["vertices"]:
				_selection.add(SelectionModel.Kind.VERTEX, int(v))
			_tools.set_edit_mode(EditTool.Mode.VERTEX)
		SelectionModel.Kind.EDGE:
			for e in comp["edges"]:
				_selection.add(SelectionModel.Kind.EDGE, int(e))
			_tools.set_edit_mode(EditTool.Mode.EDGE)
		SelectionModel.Kind.FACE:
			for f in comp["faces"]:
				_selection.add(SelectionModel.Kind.FACE, int(f))
			_tools.set_edit_mode(EditTool.Mode.FACE)
		_:  # LayersPanel.SELECT_ALL -- the whole shape/line, same as an on-canvas Shape-mode click
			for v in comp["vertices"]:
				_selection.add(SelectionModel.Kind.VERTEX, int(v))
			for e in comp["edges"]:
				_selection.add(SelectionModel.Kind.EDGE, int(e))
			for f in comp["faces"]:
				_selection.add(SelectionModel.Kind.FACE, int(f))
			_tools.set_edit_mode(EditTool.Mode.SHAPE)
	_refresh_layers()


## Hovering a Layers panel shape row: preview the same connected geometry on canvas (the same
## per-element hover styling CanvasView already draws, applied to the whole shape) without touching
## selection.
func _on_layer_shape_hover(kind: int, seed_id: int) -> void:
	_canvas.set_hover_preview(TopologyOps.connected_component(_doc, kind, seed_id))


func _on_layer_shape_hover_cleared() -> void:
	_canvas.clear_hover_preview()


## Shape row eye toggle — editor-only draw/pick hide, live like layer visibility (no undo step).
func _on_shape_visibility_set(kind: int, seed_id: int, visible: bool) -> void:
	TopologyOps.set_shape_hidden(_doc, kind, seed_id, not visible)
	_doc.emit_changed()
	_mark_dirty()


## Shape row outline-swatch toggle — editor-only canvas DRAW hide of just the stroke, fill/shape
## stays visible and pickable either way (see TopologyOps.set_shape_outline_hidden). No undo step,
## same as the eye toggle above.
func _on_shape_outline_visibility_set(kind: int, seed_id: int, visible: bool) -> void:
	TopologyOps.set_shape_outline_hidden(_doc, kind, seed_id, not visible)
	_doc.emit_changed()
	_mark_dirty()


## "Set Outline" context-menu item -- opens the template picker at the click's screen position,
## remembering which shape it's for so _on_outline_template_chosen knows what to apply to.
func _on_shape_set_outline_requested(kind: int, seed_id: int, at: Vector2) -> void:
	_pending_outline_kind = kind
	_pending_outline_seed_id = seed_id
	_set_outline_popup.open(_outline_ctl.library, at)


## SetOutlinePopup.style_chosen -- one-shot copy of the picked template's fields onto the pending
## shape's edges (TopologyOps.apply_outline_style), one undo step. Never links an id -- editing the
## template afterward doesn't touch this shape, and editing this shape afterward doesn't touch the
## template (see CLAUDE.md "Outline styles").
func _on_outline_template_chosen(id: int) -> void:
	var style := _outline_ctl.library.get_style(id)
	if style == null:
		return
	var edge_ids := TopologyOps.shape_outline_edge_ids(_doc, _pending_outline_kind, _pending_outline_seed_id)
	if edge_ids.is_empty():
		return
	_ctx.begin_change()
	TopologyOps.apply_outline_style(_doc, edge_ids, style)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[outline] applied template #%d (%d edges)" % [id, edge_ids.size()])


## "Remove Outline" context-menu item -- resets the shape's edges to the "no outline" state
## (TopologyOps.clear_outline), one undo step.
func _on_shape_remove_outline_requested(kind: int, seed_id: int) -> void:
	var edge_ids := TopologyOps.shape_outline_edge_ids(_doc, kind, seed_id)
	if edge_ids.is_empty():
		return
	_ctx.begin_change()
	TopologyOps.clear_outline(_doc, edge_ids)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[outline] removed outline (%d edges)" % edge_ids.size())


## "Copy Outline Style" context-menu item -- snapshots the shape's resolved outline fields
## (TopologyOps.outline_style_from_edges) into _outline_clipboard. No undo step (nothing mutated).
func _on_shape_copy_outline_requested(kind: int, seed_id: int) -> void:
	var edge_ids := TopologyOps.shape_outline_edge_ids(_doc, kind, seed_id)
	if edge_ids.is_empty():
		return
	_outline_clipboard = TopologyOps.outline_style_from_edges(_doc, edge_ids)
	_layers.set_outline_clipboard_available(_outline_clipboard != null)
	DebugLog.line("[outline] copied style (%d edges)" % edge_ids.size())


## "Paste Outline Style" context-menu item -- one-shot copy of _outline_clipboard's fields onto the
## target shape's edges (TopologyOps.apply_outline_style), one undo step. Same mechanism as "Set
## Outline", just sourced from a copied shape instead of a picked template.
func _on_shape_paste_outline_requested(kind: int, seed_id: int) -> void:
	if _outline_clipboard == null:
		return
	var edge_ids := TopologyOps.shape_outline_edge_ids(_doc, kind, seed_id)
	if edge_ids.is_empty():
		return
	_ctx.begin_change()
	TopologyOps.apply_outline_style(_doc, edge_ids, _outline_clipboard)
	_ctx.end_change()
	_refresh_layers()
	DebugLog.line("[outline] pasted style (%d edges)" % edge_ids.size())


func _on_shape_rename_requested(kind: int, seed_id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	TopologyOps.set_shape_name(_doc, kind, seed_id, new_name)
	_mark_dirty()
	_refresh_layers()


func _on_shape_reorder_requested(layer_id: int, kind: int, seed_id: int, target_kind: int, target_seed_id: int, before: bool) -> void:
	_ctx.begin_change()
	TopologyOps.reorder_shape(_doc, layer_id, kind, seed_id, target_kind, target_seed_id, before)
	_ctx.end_change()
	_refresh_layers()
	_canvas.queue_redraw()


## Layers panel: a shape row was dragged from a different layer and dropped directly on a layer row
## (not one of its shape/group children) -- moves the whole shape unit there.
func _on_shape_move_to_layer_requested(kind: int, seed_id: int, target_layer_id: int) -> void:
	_ctx.begin_change()
	var moved := TopologyOps.move_shape_to_layer(_doc, kind, seed_id, target_layer_id)
	_ctx.end_change()
	if moved:
		_refresh_layers()
		_canvas.queue_redraw()


## Layers panel "Group" (multi-selected shape rows, FACE and/or EDGE, right-click): creates a
## sub-layer and reassigns the selected shapes onto it, one undo step -- see CLAUDE.md "Groups are
## sub-layers". The new sub-layer inherits opacity/color-tag/delete/rename/reorder/merge-down for
## free (it's an ordinary LayerData entry), unlike the old GroupData it replaces.
func _on_group_requested(layer_id: int, member_seeds: Array[Dictionary]) -> void:
	_ctx.begin_change()
	var sub_id := TopologyOps.create_group(_doc, layer_id, member_seeds, "")
	_ctx.end_change()
	if sub_id != -1:
		_set_active_layer(sub_id)
		DebugLog.line("[layers] grouped %d shapes into sub-layer #%d" % [member_seeds.size(), sub_id])
	_refresh_layers()


## Layers panel "Merge Lines" (multi-selected EDGE-kind rows, right-click): welds the selected lines
## into one connected line, one undo step -- see TopologyOps.merge_lines.
func _on_merge_lines_requested(_layer_id: int, member_seeds: Array[Dictionary]) -> void:
	var seed_ids: Array[int] = []
	for d in member_seeds:
		seed_ids.append(int(d["seed_id"]))
	_ctx.begin_change()
	var survivor := TopologyOps.merge_lines(_doc, seed_ids)
	_ctx.end_change()
	if survivor != -1:
		DebugLog.line("[layers] merged %d lines" % member_seeds.size())
	_refresh_layers()


## LayersPanel's own multi-select (layers/shapes/groups) changed -- resolves every entry into
## TopologyOps.connected_component, unions the vertices touched, and feeds CanvasView.set_edit_focus
## (empty when nothing's selected in the panel -- no restriction at all, see CanvasView
## ._vertex_in_edit_scope). This is also the one place a panel selection mirrors into the REAL
## SelectionModel (so the picked rows actually highlight on the canvas grid) -- built from each
## shape's own TopologyOps.shape_component, deliberately NOT the flooded connected_component above:
## flooding through a shared vertex used to pull in whatever else that vertex touched too, so a
## later drag/nudge moved far more than the clicked rows and stretched neighboring curves (real bug,
## see DEVLOG 2026-08-11 (5)/(6)). Does NOT force Edit tool mode -- selection highlighting is
## mode-independent; only the row's right-click "Select ..." actions (_on_layer_shape_select_kind)
## switch mode, matching a plain canvas click.
func _on_panel_selection_changed(shapes: Array) -> void:
	var verts: Dictionary[int, bool] = {}
	var own_verts: Dictionary[int, bool] = {}
	var own_edges: Dictionary[int, bool] = {}
	var own_faces: Dictionary[int, bool] = {}
	for s in shapes:
		var d: Dictionary = s
		var kind := int(d["kind"])
		var seed_id := int(d["seed_id"])
		var comp := TopologyOps.connected_component(_doc, kind, seed_id)
		for v in comp["vertices"]:
			verts[int(v)] = true
		var own := TopologyOps.shape_component(_doc, kind, seed_id)
		for v in own["vertices"]:
			own_verts[int(v)] = true
		for e in own["edges"]:
			own_edges[int(e)] = true
		for f in own["faces"]:
			own_faces[int(f)] = true
	var arr: Array[int] = []
	for v in verts:
		arr.append(v)
	_canvas.set_edit_focus(arr)
	var own_arr: Array[int] = []
	for v in own_verts:
		own_arr.append(v)
	_sync_decimal_grid_to_selection(own_arr)

	_selection.clear()
	for v in own_verts:
		_selection.add(SelectionModel.Kind.VERTEX, int(v))
	for e in own_edges:
		_selection.add(SelectionModel.Kind.EDGE, int(e))
	for f in own_faces:
		_selection.add(SelectionModel.Kind.FACE, int(f))
	_deferred_refresh_layers()  # sync refresh here frees the just-pressed row mid-press, killing drag -- see _refresh_layers()'s own doc comment


## Auto-syncs the Decimal sub-grid toggle to whatever the Layers panel selection above just
## resolved to: ON if ANY selected vertex is off-grid (Duplicate & Scale Free / decimal-drag
## placed), OFF otherwise; untouched only on an empty selection (nothing to declare). Deliberately
## "any", not "every" -- a shape built mostly from decimal-dragged vertices can still happen to land
## one of them back on an exact integer coordinate (e.g. its original placement before dragging the
## rest), which used to read as "mixed" under an all-or-nothing rule and silently leave the toggle
## wherever it last was, even though the shape is unmistakably a decimal one. Takes the selected
## shapes' OWN geometry (TopologyOps.shape_component, not the flooded connected_component set
## `_on_panel_selection_changed` builds for edit-focus above) -- a shape merely touching an unrelated
## on-grid shape at a shared vertex must not count that neighbor's vertex toward this decision.
## Reuses _on_decimal_grid_requested so the ToolBar button and ctx.decimal_grid stay in lockstep
## exactly like the Alt+Wheel gesture, and no-ops if already in the right state.
func _sync_decimal_grid_to_selection(vertex_ids: Array[int]) -> void:
	if vertex_ids.is_empty():
		return
	var any_off := false
	for vid in vertex_ids:
		if TopologyOps.vertex_is_off_grid(_doc, vid):
			any_off = true
			break
	_on_decimal_grid_requested(any_off)


func _on_layer_duplicate(id: int) -> void:
	_ctx.begin_change()
	var new_id := TopologyOps.duplicate_layer(_doc, id)
	_ctx.end_change()
	if new_id != -1:
		_set_active_layer(new_id)
	_refresh_layers()


func _on_layer_merge_down(id: int) -> void:
	if _doc.layers.index_of(id) <= 0:
		return  # bottom-most (or unknown) — nothing below to merge into
	_ctx.begin_change()
	TopologyOps.merge_layer_down(_doc, id)
	_ctx.end_change()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()


func _on_layer_move_selection(id: int) -> void:
	if _selection.is_empty():
		DebugLog.line("[layers] move selection to L%d: nothing selected" % id)
		return
	_ctx.begin_change()
	TopologyOps.move_selection_to_layer(_doc, _selection, id)
	_ctx.end_change()
	_refresh_layers()


func _on_layer_opacity_requested(id: int, at: Vector2) -> void:
	_editing_opacity_layer_id = id
	_opacity_orig = _doc.layers.get_opacity(id)
	_opacity_popup.edit(_opacity_orig, at)


func _on_layer_opacity_previewed(v: float) -> void:
	_doc.layers.set_opacity(_editing_opacity_layer_id, v)
	_doc.emit_changed()


func _on_layer_opacity_committed(v: float) -> void:
	_doc.layers.set_opacity(_editing_opacity_layer_id, v)
	_doc.emit_changed()
	_mark_dirty()
	_editing_opacity_layer_id = -1


func _on_layer_opacity_cancelled() -> void:
	_doc.layers.set_opacity(_editing_opacity_layer_id, _opacity_orig)
	_doc.emit_changed()
	_editing_opacity_layer_id = -1


func _on_layer_color_tag_requested(id: int, at: Vector2) -> void:
	var current := _doc.layers.get_color_tag(id)
	_editing_layer_tag_id = id
	_color_popup.edit(current if current.a > 0.0 else Color.WHITE, at)


func _on_layer_color_tag_cleared(id: int) -> void:
	_doc.layers.set_color_tag(id, Color(0, 0, 0, 0))
	_mark_dirty()
	_refresh_layers()


# --- Helpers ----------------------------------------------------------------
func _after_model_change() -> void:
	_mark_dirty()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_toolbar.set_grid_scale_down_enabled(TopologyOps.can_scale_grid_down(_doc))
	_refresh_mirror_shape_enabled()
	_refresh_flip_shape_enabled()
	_refresh_mirror_curve_enabled()
	_refresh_make_shape_enabled()
	_refresh_merge_vertices_enabled()
	_refresh_gradient_panel()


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
	DebugLog.set_context(_current_key, _tool_context_label(), _active_layer)


func _top_layer() -> int:
	var order := _doc.layers.order()
	return order[order.size() - 1] if not order.is_empty() else 0


func _refresh_layers() -> void:
	_layers.refresh(_doc, _active_layer, _selection.of_kind(SelectionModel.Kind.FACE),
		_selection.of_kind(SelectionModel.Kind.EDGE), _selection.of_kind(SelectionModel.Kind.VERTEX))


## `_refresh_layers()` frees and recreates every LayersPanel row. Calling it synchronously from a
## row's own PRESS handler (routed here via a signal emitted mid-press, e.g. shape_select_requested)
## destroys the very Control the engine's automatic drag-and-drop needs to stay alive
## (`Viewport.gui.mouse_focus`) long enough to see a subsequent drag-threshold motion and call
## `_get_drag_data` on it -- freed too early, no drag ever starts, silently. A single one-frame
## `call_deferred` isn't long enough either: a real press-and-HOLD-then-move gesture keeps the button
## down for many frames before crossing the drag threshold, so the row still gets freed mid-hold,
## before the drag ever starts.
##
## Re-checking via a self-requeuing `call_deferred` (tried first, reverted) is NOT safe here: Godot's
## `MessageQueue.flush()` drains messages a deferred call itself enqueues within that SAME flush pass,
## not the next real frame -- so a self-requeuing `call_deferred` spins synchronously for as long as
## the button stays down, hanging/crashing the app instead of waiting a frame. `await
## get_tree().process_frame` genuinely suspends until the next real process frame, so this coroutine
## polls at most once per actual frame and can't runaway. Fire-and-forget: GDScript runs a coroutine
## started without `await` in the background, so callers keep calling this like a plain function.
## See LayersPanel._deferred_refresh, the same fix on the panel's own internal selection handlers.
func _deferred_refresh_layers() -> void:
	_refresh_layers_once_mouse_released()


func _refresh_layers_once_mouse_released() -> void:
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_refresh_layers()


func _refresh_status() -> void:
	_status.set_zoom(_canvas.get_zoom())
	_status.set_selection_count(_selection.count())
	var bounds := ExportBounds.compute(_doc)
	_status.set_canvas_size(bounds.size, _doc.is_freeform())
	_status.set_reference_size(_doc.reference.rect.size)
	var l := _doc.layers.get_layer(_active_layer)
	_status.set_active_layer(l.name if l != null else "")


func _update_title() -> void:
	var mark := "*" if _doc_saver.dirty else ""
	var label := "%s%s" % [_doc.name, mark]
	_name_label.text = label
	var bounds := ExportBounds.compute(_doc)
	_size_label.text = "%d × %d%s" % [bounds.size.x, bounds.size.y, " (auto)" if _doc.is_freeform() else ""]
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
		_filesystem.refresh(_store, _current_key)


func _on_fs_rename(path: String, new_name: String) -> void:
	var new_key := _store.rename(path, new_name)
	if new_key.is_empty():
		DebugLog.line("[fs] rename FAILED %s -> %s" % [path, new_name])
		_refresh_filesystem()
		return
	if path == _current_key:
		_current_key = new_key
		_doc.name = new_key.get_file()
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, new_key)
		_layers.rekey_asset(new_key)
		_update_title()
	elif _current_key.begins_with(path + "/"):
		# a folder containing the active asset was renamed — its key's prefix moved too
		_current_key = new_key + _current_key.substr(path.length())
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, _current_key)
		_layers.rekey_asset(_current_key)
	_mark_dirty()  # store keys changed — persist, and re-export under the new name(s)
	DebugLog.line("[fs] renamed %s -> %s" % [path, new_key])
	DebugLog.set_context(_current_key, _tool_context_label(), _active_layer)  # asset key may have changed
	_refresh_filesystem()


func _on_fs_delete(key: String) -> void:
	var deleted := _store.delete(key)
	if not deleted:
		DebugLog.line("[fs] delete FAILED %s" % key)
		_refresh_filesystem()
		return
	DebugLog.line("[fs] deleted %s" % key)
	if key == _current_key or _current_key.begins_with(key + "/"):
		# the outgoing doc's own key was just deleted -- _new_document()'s internal _save() flush
		# must not reserialize + resurrect it under that (still current, not yet swapped) key
		_doc_saver.dirty = false
		_new_document()  # calls _refresh_filesystem() itself
		_ensure_dir(_store_path().get_base_dir())
		AssetStoreIO.save(_store, _store_path())  # persist the deletion now -- the fresh blank doc won't mark the saver dirty on its own
	else:
		_mark_dirty()
		_refresh_filesystem()


func _on_fs_duplicate(key: String) -> void:
	if key == _current_key:
		_save()  # flush the live doc's own edits first, so the copy isn't stale
	var new_key := _store.duplicate(key)
	if new_key.is_empty():
		DebugLog.line("[fs] duplicate FAILED %s" % key)
		return
	DebugLog.line("[fs] duplicated %s -> %s" % [key, new_key])
	_mark_dirty()
	_refresh_filesystem()


func _projects_dir() -> String:
	return SettingsKeys.DEFAULT_PROJECTS_DIR


func _store_path() -> String:
	return SettingsKeys.DEFAULT_STORE_PATH


## A new/imported document needs a key immediately (autosave has nowhere to write otherwise) — find
## the first free "base[-N]" not already in the store, without inserting an entry yet (nothing
## persists until the first edit/import actually triggers a write).
func _unique_key(base: String) -> String:
	var n := 1
	while _store.has(_numbered_key(base, n)) or _store.has_folder(_numbered_key(base, n)):
		n += 1
	return _numbered_key(base, n)


func _numbered_key(base: String, n: int) -> String:
	return base if n == 1 else "%s-%d" % [base, n]


func _target_dir() -> String:
	return Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR)


func _ensure_dir(path: String) -> void:
	if not DirAccess.dir_exists_absolute(path):
		DirAccess.make_dir_recursive_absolute(path)
