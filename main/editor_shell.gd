extends Control
## Top-level coordinator — the only place that wires the file bar, toolbar, panels, tools, document,
## and canvas together (SRP: everything else stays decoupled, talking through signals and
## ToolContext). Owns the active AssetDocument, SelectionModel, and History; handles file actions,
## session restore, and app-level keyboard commands (tools/modes, undo/redo, delete, nudge).

const DOUBLE_PRESS_MS := 350  # window for a quick double-tap (GG) to register
const AUTOSAVE_DELAY_SEC := 1.0  # idle time after the last edit before the debounced write fires

# Ribbon workspace-switch target — see CLAUDE.md "Shader Tiles" for the third (Shader Tile) workspace.
enum View { DRAW, TEXTURES, SHADER_TILE }

# Toolbar button -> what it activates, one table per kind (a standalone tool vs an Edit-tool mode).
# _on_toolbar walks them forward; _current_btn inverts them via find_key.
const _BTN_TO_TOOL: Dictionary[int, int] = {
	ToolBar.Btn.ADD: ToolController.Id.ADD,
	ToolBar.Btn.PAINT: ToolController.Id.PAINT,
	ToolBar.Btn.GRADIENT_LINEAR: ToolController.Id.GRADIENT,
	ToolBar.Btn.GRADIENT_RADIAL: ToolController.Id.GRADIENT,
	ToolBar.Btn.REFERENCE: ToolController.Id.REFERENCE,
	ToolBar.Btn.LINE: ToolController.Id.LINE,
}
const _BTN_TO_MODE: Dictionary[int, int] = {
	ToolBar.Btn.VERTEX: EditTool.Mode.VERTEX,
	ToolBar.Btn.EDGE: EditTool.Mode.EDGE,
	ToolBar.Btn.FACE: EditTool.Mode.FACE,
	ToolBar.Btn.SHAPE: EditTool.Mode.SHAPE,
	ToolBar.Btn.CURVE: EditTool.Mode.CURVE,
}

var _doc: AssetDocument
var _selection := SelectionModel.new()
var _history := History.new()
var _ctx := ToolContext.new()
var _tools: ToolController
var _active_layer: int = 0
var _current_path := ""
var _last_g_ms := -100000
var _last_a_ms := -100000

var _recolor: RecolorSession
var _gradient_edit: GradientEditSession
var _gradient_baker: GradientBaker
var _editing_gradient_face_id := -1  # face whose gradient a popup session (below) is editing
var _editing_gradient_stop_idx := -1  # -1: no popup-driven single-stop color edit in progress
var _editing_layer_tag_id := -1  # -1: no popup-driven layer-color-tag edit in progress

var _opacity_popup: LayerOpacityPopup
var _editing_opacity_layer_id := -1
var _opacity_orig := 1.0

var _shortcuts := ShortcutMap.new()
var _dispatch: Dictionary[StringName, Callable] = {}

var _canvas: CanvasView
var _canvas_host: Control  # expand-fill host around _canvas, same as any other dock
var _canvas_cell_px: int = 0  # tracks current base_cell_px for the zoom-fit math
var _root_ui: VBoxContainer  # whole-UI container; its combined min size floors window-fit
var _status: StatusBar
var _toolbar: ToolBar
var _filesystem: FileSystemPanel
var _variants: VariantsPanel
var _layers: LayersPanel
var _palette: PalettePanel
var _editing_palette_color_id := -1
var _editing_palette_color_original := Color.WHITE
var _borders: BordersPanel
var _tags: TagsPanel
var _tag_ctl: TagSchemaController  # owns the game-wide TagSchema/its dock + popup — see CLAUDE.md "Variant tags"
var _tag_assign_popup: TagAssignPopup
var _editing_tags_canvas_id := -1
var _editing_doc_tags := false  # true while TagAssignPopup is open for the file's own tags, not a variant's
var _textures: TexturePanel
var _reference: ReferencePanel
var _preview: PreviewDock
var _preview_renderer: GamePreviewRenderer
var _preview_crisp := false  # hard alpha-threshold pass toggle, see preview_crisp_cb
var _tex_ws: TextureWorkspace  # owns the texture library/baker/graph-editing + both recipe docks
var _shader_tile_ws: ShaderTileWorkspace  # owns the shader-tile library/baker + the Shader Tile dock + paint view
var _border_ctl: BorderStylesController  # owns the border-style library/editing + the Borders dock
var _atlas_export: AtlasExportCoordinator  # owns the Atlas Export batch pipeline + its dialog
var _atlas_export_dialog: AtlasExportDialog
var _color_popup: ColorEditPopup
var _shape_picker: ShapePickerPopup
var _canvas_size_popup: CanvasSizePopup
var _tile_grid_popup: TileGridScalePopup
var _shortcuts_dialog: ShortcutsDialog
var _settings_dialog: SettingsDialog
var _name_label := Label.new()
var _size_label := Label.new()
var _save_dialog: FileDialog
var _open_dialog: FileDialog
var _export_dialog: FileDialog

# Debounced dirty-tracking writer (see Autosaver) for the document — the game-wide libraries'
# equivalents live inside TextureWorkspace / BorderStylesController.
var _doc_saver: Autosaver

# Ribbon-toggled workspaces — see CLAUDE.md "Texturized colors" / the Draw <-> Textures switch.
var _draw_view: Control
var _draw_btn: Button
var _textures_view: Control
var _tex_btn: Button
var _texture_graph: TextureGraphEditor
var _textures_dock: TexturePanel
var _shader_tile_view: Control
var _shader_tile_btn: Button
var _shader_tile_panel: ShaderTilePanel
var _shader_tile_grid_view: ShaderTileGridView


func _ready() -> void:
	DebugLog.set_enabled(Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true))
	DebugLog.line("[boot] svg-editor shell ready")
	theme = ThemeProvider.make_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shortcuts.load()
	_dispatch = _build_dispatch()
	_setup_autosave()
	_setup_textures()
	_setup_shader_tiles()
	_setup_borders()
	_setup_tags()
	_setup_atlas_export()
	_gradient_baker = GradientBaker.new()
	_setup_preview()
	_build_ui()
	_setup_tools()
	_new_document()
	_restore_last_document()
	_restore_window_state()
	get_tree().set_auto_accept_quit(false)
	_schedule_startup_refit()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_save_window_state()
		_doc_saver.flush()
		_tex_ws.flush()
		_shader_tile_ws.flush()
		_border_ctl.flush()
		_tag_ctl.flush()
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


## Fits CanvasView's zoom so the document's whole grid — however many cells it has, at whatever
## on-screen px-per-cell the user has set — exactly fills the canvas host's current on-screen size
## (the square-est it can be: the smaller of the host's width/height), and centers it. Called
## whenever canvas_cells or the px-per-cell setting changes (neither resizes _canvas_host, so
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
func _schedule_startup_refit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_fit_zoom_to_canvas()


## Grows the window (never shrinks it) so it's at least big enough for the whole UI's own combined
## minimum size (toolbar/docks/etc) — NEVER based on the document's canvas_cells, which only ever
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

	_textures_view = _build_textures_view()
	_textures_view.visible = false
	body.add_child(_textures_view)

	_shader_tile_view = _build_shader_tile_view()
	_shader_tile_view.visible = false
	body.add_child(_shader_tile_view)

	_status = StatusBar.new()
	root.add_child(_status)

	_build_dialogs()

	# Shared recolor/gradient-stop popup — border-style editing has its own popup instance inside
	# BorderStylesController, so no border signals are wired here.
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

	_tag_assign_popup = TagAssignPopup.new()
	add_child(_tag_assign_popup)
	_tag_assign_popup.value_assigned.connect(_on_tag_value_assigned)
	_tag_assign_popup.new_value_requested.connect(_on_tag_new_value_requested)
	_tag_assign_popup.new_key_requested.connect(_on_tag_new_key_requested)

	_shape_picker = ShapePickerPopup.new()
	add_child(_shape_picker)
	_shape_picker.shape_chosen.connect(_on_shape_chosen)

	_canvas_size_popup = CanvasSizePopup.new()
	add_child(_canvas_size_popup)
	_canvas_size_popup.size_chosen.connect(_on_canvas_size_chosen)

	_tile_grid_popup = TileGridScalePopup.new()
	add_child(_tile_grid_popup)
	_tile_grid_popup.scale_chosen.connect(_on_tile_grid_scale_chosen)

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

	_atlas_export_dialog = AtlasExportDialog.new()
	add_child(_atlas_export_dialog)
	_atlas_export.setup(_atlas_export_dialog, _tex_ws.library, _tag_ctl.schema)

	_canvas.set_selection(_selection)
	_canvas.cursor_moved.connect(_on_cursor_moved)
	_canvas.view_changed.connect(_on_view_changed)
	_canvas.middle_clicked.connect(_on_canvas_middle_clicked)
	_selection.changed.connect(_on_selection_changed)

	_toolbar.action_selected.connect(_on_toolbar)
	_toolbar.settings_requested.connect(_open_settings)
	_toolbar.atlas_export_requested.connect(_open_atlas_export)
	_toolbar.add_options_requested.connect(_open_shape_picker)
	_toolbar.canvas_size_requested.connect(_open_canvas_size_popup)
	_toolbar.tile_grid_toggled.connect(_on_tile_grid_toggled)
	_toolbar.tile_grid_scale_requested.connect(_open_tile_grid_popup)
	_toolbar.mirror_toggled.connect(_set_mirror)
	_toolbar.refresh_keycaps(_shortcuts)
	_toolbar.set_paint_color(
		Settings.get_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, SettingsKeys.DEFAULT_PAINT_COLOR))
	_refresh_color_warning(_toolbar.get_paint_color())
	_toolbar.color_changed.connect(_on_color_changed)
	_tex_ws.attach_ui(_textures, _textures_dock, _texture_graph)
	_shader_tile_ws.attach_ui(_shader_tile_panel, _shader_tile_grid_view, _tex_ws.library)
	_shader_tile_ws.active_asset_changed.connect(_status.set_asset_name.unbind(2))
	_shader_tile_ws.active_asset_changed.connect(func(_n: String, w: int, h: int) -> void: _status.set_grid_size(w, h))
	_shader_tile_grid_view.cell_hovered.connect(func(x: int, y: int) -> void: _status.set_cursor_cell(Vector2i(x, y)))
	_reference.reference_visibility_changed.connect(_on_ref_visibility)
	_reference.opacity_changed.connect(_on_ref_opacity)
	_reference.clear_requested.connect(_on_ref_clear)
	_preview.states_changed.connect(_on_preview_states_changed)
	_variants.add_requested.connect(_on_canvas_add)
	_variants.delete_requested.connect(_on_canvas_delete)
	_variants.select_requested.connect(_on_canvas_select)
	_variants.rename_requested.connect(_on_canvas_rename)
	_variants.export_all_requested.connect(_export_all_canvases)
	_variants.tags_requested.connect(_on_variant_tags_requested)
	_variants.file_tags_requested.connect(_on_document_tags_requested)
	_palette.color_selected.connect(_on_palette_color_selected)
	_palette.swatch_edit_requested.connect(_on_palette_swatch_edit_requested)
	_palette.rename_requested.connect(_on_palette_rename_requested)
	_palette.delete_requested.connect(_on_palette_delete_requested)
	_palette.add_requested.connect(_on_palette_add_requested)
	_layers.add_requested.connect(_on_layer_add)
	_layers.delete_requested.connect(_on_layer_delete)
	_layers.select_requested.connect(_on_layer_select)
	_layers.visibility_set.connect(_on_layer_visibility)
	_layers.lock_set.connect(_on_layer_lock)
	_layers.rename_requested.connect(_on_layer_rename)
	_layers.reorder_requested.connect(_on_layer_reorder)
	_layers.select_all_requested.connect(_on_layer_select_all)
	_layers.duplicate_requested.connect(_on_layer_duplicate)
	_layers.merge_down_requested.connect(_on_layer_merge_down)
	_layers.move_selection_requested.connect(_on_layer_move_selection)
	_layers.opacity_requested.connect(_on_layer_opacity_requested)
	_layers.color_tag_requested.connect(_on_layer_color_tag_requested)
	_layers.color_tag_cleared.connect(_on_layer_color_tag_cleared)
	_filesystem.open_requested.connect(_do_open)
	_filesystem.new_requested.connect(_new)
	_filesystem.refresh_requested.connect(_refresh_filesystem)
	_filesystem.rename_requested.connect(_on_fs_rename)
	_filesystem.delete_requested.connect(_on_fs_delete)


## The SVG drawing workspace: Files browser | tool column (paint swatch + Gradient Linear/Radial
## live there now, see ToolBar) | canvas | right dock of collapsible sections (Layers /
## Reference — see DockSection) | Textures column (Textures panel + Borders, stacked) | Preview
## column. Textures/Preview keep dedicated columns for width, but each is itself a DockSection so a
## click minimizes the whole column to its header strip.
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
	_toolbar.set_tile_grid_active(tile_grid_on)

	# Right dock: collapsible DockSections, each remembering its state via Settings.
	var right := _build_dock_column(250)
	view.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_variants = VariantsPanel.new()
	_variants.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(DockSection.new("Variants", _variants, false, true))
	# Tags sits directly under Variants (not in the Textures column, where TagsPanel used to live) —
	# tag assignment happens via a glyph on a Variants row, so the schema-management panel now lives
	# right next to where that assignment actually happens. Expanded by default (was collapsed) —
	# it's now central to the Variants workflow, not a secondary Textures-adjacent panel.
	_tags = TagsPanel.new()
	right_vb.add_child(DockSection.new("Tags", _tags, true))
	_layers = LayersPanel.new()
	_layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(DockSection.new("Layers", _layers, true, true))
	_reference = ReferencePanel.new()
	right_vb.add_child(DockSection.new("Reference image", _reference, false))

	# Textures keeps its own dock column (it wants the width for thumbnails), but is a DockSection
	# so the whole column minimizes to its header strip when collapsed. Borders lives at the bottom
	# of this same column now (moved off the right dock) — its section shows the active style name
	# via DockSection.set_subtitle, wired to BordersPanel.active_name_changed right below.
	var textures_dock := _build_dock_column(160)  # floor only — width otherwise auto-fits content
	view.add_child(textures_dock)
	var textures_vb := VBoxContainer.new()
	textures_dock.add_child(textures_vb)
	_textures = TexturePanel.new()
	_textures.embedded = true
	textures_vb.add_child(DockSection.new("Textures", _textures, true, true, "textures_column"))
	_borders = BordersPanel.new()
	var borders_section := DockSection.new("Borders", _borders, false)
	_borders.active_name_changed.connect(borders_section.set_subtitle)
	textures_vb.add_child(borders_section)
	_palette = PalettePanel.new()
	textures_vb.add_child(DockSection.new("Palette", _palette, false))

	var preview_dock := _build_dock_column(160)  # floor only — width otherwise auto-fits content
	view.add_child(preview_dock)
	_preview = PreviewDock.new()
	# PreviewDock caps its own combined minimum height with an internal ScrollContainer (see its own
	# docstring) — without it, several open rows (a document can persist more than one) easily pass
	# 1000px+ combined minimum height, which used to force the *whole* window layout to overflow past
	# the screen's bottom edge (Godot containers never render below their own computed minimum size,
	# even when that's taller than the window) — reported as the canvas grid rendering "way down"/
	# off-screen on documents with several preview rows open.
	# expand_when_open=true (like Textures' own DockSection above) so the section actually claims
	# leftover column height for PreviewDock's internal ScrollContainer viewport.
	var preview_section := DockSection.new("Preview", _preview, true, true, "preview_column")
	# The offscreen preview render is skipped while this section is hidden — catch up on expand.
	preview_section.toggled.connect(func(on: bool) -> void:
		if on:
			_request_preview())
	preview_dock.add_child(preview_section)

	# Nearest-neighbor toggle for the preview tiles (default: linear, matching Godot's own filter) —
	# a display-only preference, not per-document, so it lives in Settings' ui section like
	# UI_TILE_GRID_ENABLED rather than riding doc.preview_states.
	var preview_nearest_cb := CheckBox.new()
	preview_nearest_cb.focus_mode = Control.FOCUS_NONE
	preview_nearest_cb.tooltip_text = "Nearest-neighbor sampling (crisp pixels) instead of linear (smooth)"
	preview_nearest_cb.button_pressed = Settings.get_bool(SettingsKeys.SECTION_UI,
		SettingsKeys.UI_PREVIEW_NEAREST_FILTER, SettingsKeys.DEFAULT_PREVIEW_NEAREST_FILTER)
	_preview.set_nearest_filter(preview_nearest_cb.button_pressed)
	preview_nearest_cb.toggled.connect(func(on: bool) -> void:
		Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_PREVIEW_NEAREST_FILTER, on)
		_preview.set_nearest_filter(on))
	preview_section.add_header_control(preview_nearest_cb)

	# Crisp-edges toggle: hard alpha-threshold shader pass (GamePreviewRenderer._CRISP_SHADER_SRC)
	# so diagonal/curved edges read as a clean binary stair-step instead of thorvg's antialiased blur
	# under nearest-filter zoom — same crispness class straight edges already have for free. Same
	# Settings-persisted-bool wiring as preview_nearest_cb above; a plain content-independent shader,
	# the real fix belongs in stronghold (this app never builds the game) — prototyped here first.
	# Given text (unlike preview_nearest_cb, which had no text as the sole header control) so the two
	# checkboxes read distinctly now that there are two.
	var preview_crisp_cb := CheckBox.new()
	preview_crisp_cb.focus_mode = Control.FOCUS_NONE
	preview_crisp_cb.text = "Crisp"
	preview_crisp_cb.tooltip_text = "Hard alpha-threshold edges (no antialiasing blur) — previews the runtime crisp-edge shader technique"
	preview_crisp_cb.button_pressed = Settings.get_bool(SettingsKeys.SECTION_UI,
		SettingsKeys.UI_PREVIEW_CRISP_EDGES, SettingsKeys.DEFAULT_PREVIEW_CRISP_EDGES)
	_preview_crisp = preview_crisp_cb.button_pressed
	preview_crisp_cb.toggled.connect(func(on: bool) -> void:
		Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_PREVIEW_CRISP_EDGES, on)
		_preview_crisp = on
		_request_preview())
	preview_section.add_header_control(preview_crisp_cb)

	return view


## One dock column's outer panel: a width floor (columns auto-fit content beyond it) and
## full-row-height stretch, shared by Files/right/Textures/Preview (and the Textures workspace's own
## right dock) so every column follows the same construction instead of ad hoc literals per site.
func _build_dock_column(min_width: float) -> PanelContainer:
	var col := PanelContainer.new()
	col.custom_minimum_size = Vector2(min_width, 0)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return col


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


## The Shader Tile workspace (ribbon-toggled) — see `.claude/docs/SHADER_TILES.md`: a paint view
## over the active asset's grid, plus its own asset-list dock (click a row or its ✎ to load that
## asset, "+ New Asset…" opens the size/tiling popup then creates+loads a blank one). Edits autosave
## straight into the (game-wide) ShaderTileLibrary — see ShaderTileGridView/ShaderTileWorkspace.
func _build_shader_tile_view() -> HBoxContainer:
	var view := HBoxContainer.new()
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_theme_constant_override(&"separation", 0)

	_shader_tile_grid_view = ShaderTileGridView.new()
	_shader_tile_grid_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shader_tile_grid_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.add_child(_shader_tile_grid_view)

	var right := _build_dock_column(250)
	view.add_child(right)
	var right_vb := VBoxContainer.new()
	right.add_child(right_vb)
	_shader_tile_panel = ShaderTilePanel.new()
	_shader_tile_panel.embedded = true
	_shader_tile_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_vb.add_child(DockSection.new("Shader Tiles", _shader_tile_panel, true, true, "shader_tiles_column"))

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
	_shader_tile_btn = _view_button("Shader", view_group, func() -> void: _set_view(View.SHADER_TILE))
	hb.add_child(_shader_tile_btn)
	hb.add_child(VSeparator.new())

	hb.add_child(_file_button("New", _new))
	hb.add_child(_file_button("Open", _open))
	hb.add_child(_file_button("Save As", _save_as))
	hb.add_child(VSeparator.new())
	hb.add_child(_file_button("Export SVG →", _export))

	# Name + size sit together at the far right — the size chip reads the document's actual
	# canvas_cells (see _update_title), never the filename, so the two can't silently disagree (F3).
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
## Color/Texture-pick/Reference dock), the Textures workspace (node-graph editor + recipe-list
## dock), and the Shader Tile workspace (paint view + chunk-list dock — see CLAUDE.md "Shader Tiles").
## Entering Textures/Shader Tile with nothing loaded yet auto-loads the first library entry, if any.
func _set_view(view: int) -> void:
	_draw_view.visible = view == View.DRAW
	_textures_view.visible = view == View.TEXTURES
	_shader_tile_view.visible = view == View.SHADER_TILE
	_draw_btn.button_pressed = view == View.DRAW
	_tex_btn.button_pressed = view == View.TEXTURES
	_shader_tile_btn.button_pressed = view == View.SHADER_TILE
	_status.set_shader_tile_context(view == View.SHADER_TILE)
	if view == View.TEXTURES and not _tex_ws.has_open_recipe() and _tex_ws.library.size() > 0:
		_tex_ws.edit_recipe(_tex_ws.library.ids()[0])
	if view == View.SHADER_TILE and not _shader_tile_ws.has_open_asset() and _shader_tile_ws.library.size() > 0:
		_shader_tile_ws.edit_asset(_shader_tile_ws.library.ids()[0])
	if view != View.TEXTURES:
		_request_preview()  # catch up on any texture edits made while the Draw view was hidden (no-op in Shader Tile, see _request_preview's own guard)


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
	_ctx.color = _toolbar.get_paint_color()
	_ctx.curve_snap = Settings.get_bool(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_CURVE_SNAP, SettingsKeys.DEFAULT_CURVE_SNAP)
	var saved_gradient := Settings.get_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_TEMPLATE, {})
	if not saved_gradient.is_empty():
		_ctx.gradient = FaceGradient.from_json(saved_gradient)
	_ctx.gradient_template_changed.connect(_on_gradient_template_changed)
	_refresh_gradient_preview()
	_ctx.model_changed.connect(_after_model_change)
	_recolor = RecolorSession.new(_ctx)
	_gradient_edit = GradientEditSession.new(_ctx)
	_border_ctl.setup(_ctx, _borders, self)
	_tag_ctl.setup(_tags, self)
	_tag_ctl.key_removed.connect(_on_tag_key_removed)
	_tag_ctl.key_renamed.connect(_on_tag_key_renamed)
	_tag_ctl.value_removed.connect(_on_tag_value_removed)
	_tag_ctl.value_renamed.connect(_on_tag_value_renamed)
	_tools = ToolController.new(_ctx)
	_tools.connect_canvas(_canvas)
	_tools.changed.connect(_refresh_tool_ui)
	_tools.add_tool().shape_type_changed.connect(_on_add_shape_type_changed)
	_tools.add_tool().set_shape_type(Settings.get_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, ShapeTypes.Type.SQUARE))
	_toolbar.set_add_shape_glyph(_tools.add_tool().shape_type)
	_tools.paint_tool().stop_color_edit_requested.connect(_on_stop_color_edit_requested)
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


## A recipe's pixels or the marker registry changed — repaint canvas faces using it + the preview,
## and refresh the Shader Tile paint view's "Fill" dropdown (a cell may link a recipe by id/name).
func _on_texture_repaint() -> void:
	_canvas.queue_redraw()
	_request_preview()
	_shader_tile_grid_view.set_texture_library(_tex_ws.library)


## Creates the ShaderTileWorkspace coordinator — it loads the (game-wide, not per-document) shader-tile
## library and starts the offscreen baker; attach_ui (in _build_ui) wires the dock + paint view and
## takes _tex_ws.library by reference so a cell can link a texture recipe. See CLAUDE.md
## "Shader Tiles".
func _setup_shader_tiles() -> void:
	_shader_tile_ws = ShaderTileWorkspace.new(AUTOSAVE_DELAY_SEC)
	add_child(_shader_tile_ws)


## Creates the BorderStylesController — it loads the (game-wide, not per-document) border style
## library (seeding one default style) and later (setup) wires the Borders dock + its own style
## editor popup. See CLAUDE.md "Border styles".
func _setup_borders() -> void:
	_border_ctl = BorderStylesController.new(AUTOSAVE_DELAY_SEC)
	add_child(_border_ctl)
	_border_ctl.document_dirtied.connect(func() -> void: _doc_saver.mark_dirty())


## Creates the TagSchemaController — it loads the (game-wide, not per-document) tag vocabulary and
## later (setup) wires the Tags dock + its own value-editor popup. See CLAUDE.md "Variant tags".
func _setup_tags() -> void:
	_tag_ctl = TagSchemaController.new(AUTOSAVE_DELAY_SEC)
	add_child(_tag_ctl)


## Creates the AtlasExportCoordinator — full wiring (the dialog, built by _build_ui) happens later
## via setup(). See CLAUDE.md "Atlas Export".
func _setup_atlas_export() -> void:
	_atlas_export = AtlasExportCoordinator.new()
	add_child(_atlas_export)


## Starts the offscreen game-faithful preview renderer (see GamePreviewRenderer) that backs the
## Preview dock — built before _build_ui() so the dock's PreviewDock can wire its `rendered`
## signal as soon as it exists.
func _setup_preview() -> void:
	_preview_renderer = GamePreviewRenderer.new()
	add_child(_preview_renderer)
	_preview_renderer.rendered.connect(_on_preview_rendered)


## Re-renders the game-faithful Preview dock — no-op while it can't be seen (Textures workspace
## active, or the Preview dock section collapsed); _set_view / the section's expand toggle catch
## up when it comes back. Renders one image per distinct resolution scale any open row has picked.
func _request_preview() -> void:
	if _textures_view.visible or not _preview.is_visible_in_tree():
		return
	_preview_renderer.request(_doc, _tex_ws.library, _preview.get_render_scales(), _preview_crisp)


func _on_preview_rendered(scale: int, tex: ImageTexture) -> void:
	_preview.set_texture_for_scale(scale, tex, tex.get_width())


func _on_preview_states_changed(states: Array[Dictionary]) -> void:
	_doc.preview_states = states
	_doc_saver.mark_dirty()
	_request_preview()  # a row may have switched to a resolution scale not yet rendered


func _setup_autosave() -> void:
	_doc_saver = Autosaver.new(_write_current, AUTOSAVE_DELAY_SEC)
	add_child(_doc_saver)


func _new_document() -> void:
	_save()  # flush first — the outgoing doc may itself be an unwritten untitled that _unique_new_path must see
	var doc := AssetDocument.new()
	doc.canvas_cells = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, SettingsKeys.DEFAULT_GRID_CELLS)
	doc.px_per_cell = Settings.get_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, SettingsKeys.DEFAULT_PX_PER_CELL)
	doc.curved_faces = Settings.get_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, SettingsKeys.DEFAULT_CURVED_FACES)
	doc.preview_states = PreviewDefaults.states_for(doc.canvas_cells)
	var path := _unique_new_path()
	doc.name = path.get_file().get_basename()
	_adopt_document(doc, path)
	DebugLog.line("[doc] new (%d cells, %d px/cell)" % [_doc.canvas_cells, _doc.px_per_cell])


## Swaps the incoming document in as the active one — the shared reset used by _new_document and
## _do_open: flushes the outgoing doc's pending autosave first, then rebinds ctx/canvas and re-syncs
## history/selection/mirror and every panel.
func _adopt_document(doc: AssetDocument, path: String) -> void:
	_save()  # flush any pending autosave for the outgoing doc before it's replaced
	_doc = doc
	_ctx.doc = doc
	_history.clear()
	_selection.clear()
	_current_path = path
	_doc_saver.dirty = false
	_refresh_for_active_canvas()
	_refresh_filesystem()


## Switches which DocumentCanvas is being edited. No CanvasView/tool/panel changes are needed for
## this — they all read through AssetDocument's forwarding properties (vertices/edges/faces/
## layers/etc.), which already follow active_canvas_id. Abandons any in-flight drag/line-chain
## first, since its vertex ids belong to the canvas being left.
func _switch_canvas(id: int) -> void:
	if id == _doc.active_canvas_id or not _doc.has_canvas(id):
		return
	_selection.clear()
	_tools.cancel_active()
	_doc.active_canvas_id = id
	_refresh_for_active_canvas()


## The shared per-canvas UI refresh — run both when a whole new document is adopted and when the
## active canvas is switched within the same document (see _adopt_document / _switch_canvas).
func _refresh_for_active_canvas() -> void:
	_sync_mirror_ui()
	_set_active_layer(_top_layer())
	_canvas.set_document(_doc)
	_fit_zoom_to_canvas()
	_refresh_layers()
	_refresh_canvases()
	_refresh_palette()
	_refresh_status()
	_refresh_reference()
	_update_title()
	_preview.set_states(_doc.preview_states, _doc.canvas_cells)
	_request_preview()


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
	_doc_saver.flush()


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
		_export_shader_tiles()
	else:
		DebugLog.line("[export] FAILED (%d) %s" % [err, path])


## Re-exports the shared game-facing shader + marker registry alongside the SVG export — cheap and
## idempotent, so the game always has the contract matching the current texture library. Written
## under the export target's root (not the per-asset subfolder), since it's game-wide, not
## per-document — see CLAUDE.md "Texturized colors".
func _export_textures() -> void:
	var dir := _target_dir().path_join("textures")
	var err := TextureExport.write(_tex_ws.library, dir)
	if err == OK:
		DebugLog.line("[export] textures -> %s" % dir)
	else:
		DebugLog.line("[export] textures FAILED (%d) %s" % [err, dir])


## Re-exports the shared Shader Tiles shader + per-chunk control textures + registry alongside the
## SVG export — same "cheap and idempotent, game-wide not per-document" treatment as
## _export_textures. See CLAUDE.md "Shader Tiles".
func _export_shader_tiles() -> void:
	var dir := _target_dir().path_join("shader_tiles")
	var err := ShaderTileExport.write(_shader_tile_ws.library, _tex_ws.library, dir)
	if err == OK:
		DebugLog.line("[export] shader_tiles -> %s" % dir)
	else:
		DebugLog.line("[export] shader_tiles FAILED (%d) %s" % [err, dir])


func _write_project(path: String) -> bool:
	var err := DocumentIO.save(_doc, path)
	if err == OK:
		_doc_saver.dirty = false
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, path)
		_update_title()
		DebugLog.line("[io] saved %s" % path)
	else:
		DebugLog.line("[io] save FAILED (%d) %s" % [err, path])
	return err == OK


## _doc_saver's flush action — writes the document to its current path.
func _write_current() -> bool:
	_ensure_dir(_current_path.get_base_dir())
	return _write_project(_current_path)


func _do_open(path: String) -> void:
	_save()  # flush first — `path` may be the currently open file, which must be read post-write
	var loaded := DocumentIO.open(path)
	if loaded == null:
		DebugLog.line("[io] open FAILED %s" % path)
		return
	_adopt_document(loaded, path)
	Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, path)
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
	d[ShortcutActions.TOOL_GRADIENT_LINEAR] = func() -> void: _on_toolbar(ToolBar.Btn.GRADIENT_LINEAR)
	d[ShortcutActions.TOOL_GRADIENT_RADIAL] = func() -> void: _on_toolbar(ToolBar.Btn.GRADIENT_RADIAL)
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


## Atlas Export always re-reads every selected file fresh from disk via DocumentIO — flush any
## pending autosave first, in case the active document is among the selection and has an edit
## still sitting in the debounce window.
func _open_atlas_export() -> void:
	_save()
	_atlas_export.open_dialog(_projects_dir())


func _on_grid_cells_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_DEFAULT_CELLS, v)
	_doc.canvas_cells = v
	_doc_saver.mark_dirty()
	_sync_mirror_ui()  # the axis cell (canvas_cells / 2) just moved
	_fit_zoom_to_canvas()
	_refresh_status()
	_request_preview()


func _on_px_per_cell_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, v)
	_doc.px_per_cell = v
	_doc_saver.mark_dirty()
	_refresh_status()
	_request_preview()


func _on_canvas_px_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, v)
	_canvas_cell_px = v
	_canvas.set_base_cell_px(float(v))
	_fit_zoom_to_canvas()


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
	_doc_saver.mark_dirty()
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


## M / toolbar toggles live Mirror mode: a vertical symmetry axis through the canvas center. While
## on, the right (slave) half is rebuilt as a mirror of the left after every edit — live during
## drags too (ToolContext.emit_live_change), not just on commit — you author the left and the right
## follows, read-only and dimmed. Turning it on symmetrizes the current art (one undo step); turning
## it off just stops enforcing and leaves the baked, symmetric geometry. (To undo the initial
## symmetrize, toggle off — undo can't make the art asymmetric while the mode is enforcing it.)
## The flag lives on the document (AssetDocument.mirror_on) so it persists to disk and rides undo
## snapshots.
func _toggle_mirror() -> void:
	_set_mirror(not _doc.mirror_on)


func _set_mirror(on: bool) -> void:
	if on == _doc.mirror_on:
		return
	if on:
		_selection.clear()  # the symmetrize below wipes/regenerates slave-side ids
		_ctx.begin_change()
		_doc.mirror_on = true
		_sync_mirror_ui()
		_ctx.end_change()  # the model_changed chain symmetrizes the current art as one undo step
	else:
		_doc.mirror_on = false
		_sync_mirror_ui()
		_doc_saver.mark_dirty()
		_doc.emit_changed()
	DebugLog.line("[mirror] %s (axis x=%d)" % ["on" if _doc.mirror_on else "off", _mirror_axis_cell()])


func _mirror_axis_cell() -> int:
	return _doc.canvas_cells / 2


## While Mirror mode is on, rebuild the slave half from the master after a model change (idempotent,
## so it's safe on every edit and on undo/redo). Runs before the UI refreshes so they see the result.
func _apply_mirror_if_on() -> void:
	if not _doc.mirror_on:
		return
	TopologyOps.mirror_across_axis(_doc, true, _mirror_axis_cell())
	_doc.emit_changed()


## Pushes the document's mirror flag out to every consumer: ctx (tools' live-drag/clamp hook),
## canvas guide+dimming, status bar, toolbar toggle. Cheap + idempotent — called from _adopt_document,
## _after_model_change (undo/redo can flip the flag), and the grid-cells setting change (axis moves).
func _sync_mirror_ui() -> void:
	var on := _doc.mirror_on
	_ctx.mirror_axis = _mirror_axis_cell() if on else -1
	_canvas.set_mirror_axis(on, true, _mirror_axis_cell())
	_status.set_mirror(on)
	_toolbar.set_mirror_active(on)


## Ctrl+Z — routed to whichever workspace is active. The Shader Tile workspace owns its own per-chunk
## History (see ShaderTileWorkspace); every other workspace shares the document's.
func _undo() -> void:
	if _shader_tile_view.visible:
		_shader_tile_ws.undo()
		return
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
	if _shader_tile_view.visible:
		_shader_tile_ws.redo()
		return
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
	if _doc.mirror_on:
		var origs: Array[Vector2i] = []
		for vid in vset:
			origs.append(_doc.vertices.get_pos(int(vid)))
		delta = TopologyOps.clamp_delta_to_master(origs, delta, true, _mirror_axis_cell())
		if delta == Vector2i.ZERO:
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
## — _fit_zoom_to_canvas compensates zoom so the (now bigger/smaller) grid still renders at the
## same on-screen footprint (the canvas host's current size) it always does.
func _on_canvas_size_chosen(cells: int) -> void:
	_ctx.begin_change()
	CanvasResize.apply(_doc, cells)
	_ctx.end_change()
	_fit_zoom_to_canvas()
	_doc_saver.mark_dirty()
	_refresh_status()
	_request_preview()


## Right-click on the Tile Grid button: pop the fixed-scale picker next to it.
func _open_tile_grid_popup(global_rect: Rect2) -> void:
	_tile_grid_popup.open_near(global_rect)


## Click on the Tile Grid button: toggle the overlay on/off at its current scale.
func _on_tile_grid_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, on)
	_canvas.set_tile_grid(on, _canvas.tile_grid_scale())
	DebugLog.line("[view] tile grid %s" % ("on" if on else "off"))


## A pick from the tile-grid scale picker sets the highlighted size and turns the overlay on.
func _on_tile_grid_scale_chosen(cells: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_SCALE, cells)
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_TILE_GRID_ENABLED, true)
	_toolbar.set_tile_grid_active(true)
	_canvas.set_tile_grid(true, cells)


## AddShapeTool changed shape (cycled or picked) — persist it and morph the toolbar glyph.
func _on_add_shape_type_changed(t: int) -> void:
	_toolbar.set_add_shape_glyph(t)
	Settings.set_int(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_ADD_SHAPE, t)


func _on_toolbar(btn: int) -> void:
	if btn == ToolBar.Btn.GRADIENT_LINEAR or btn == ToolBar.Btn.GRADIENT_RADIAL:
		_ctx.gradient.kind = FaceGradient.Kind.RADIAL if btn == ToolBar.Btn.GRADIENT_RADIAL else FaceGradient.Kind.LINEAR
		_on_gradient_template_changed()  # kind-only change -- no face to sync from, but still persist+refresh
	if _BTN_TO_TOOL.has(btn):
		_tools.set_active(_BTN_TO_TOOL[btn])
	elif _BTN_TO_MODE.has(btn):
		_tools.set_edit_mode(_BTN_TO_MODE[btn])


## Rebakes the Linear/Radial toolbar swatches from the current "paint next" gradient template.
func _refresh_gradient_preview() -> void:
	var linear_tex := _gradient_baker.get_preview_texture(_ctx.gradient, FaceGradient.Kind.LINEAR)
	var radial_tex := _gradient_baker.get_preview_texture(_ctx.gradient, FaceGradient.Kind.RADIAL)
	_toolbar.set_gradient_preview(linear_tex, radial_tex)


## ToolContext.gradient_template_changed -- the gradient template's kind/stops actually changed
## (a paint or on-canvas stop edit synced it, or the toolbar kind buttons were clicked). Persists
## it so the gradient brush picks up where you left off next session, and refreshes the swatches.
func _on_gradient_template_changed() -> void:
	Settings.set_dictionary(SettingsKeys.SECTION_UI, SettingsKeys.UI_GRADIENT_TEMPLATE, _ctx.gradient.to_json())
	_refresh_gradient_preview()


## Which Gradient toolbar button matches the current gradient-template kind — shared by
## _current_btn (reflect active state) and the GG/keyboard jumps below (don't silently reset an
## already-chosen kind back to Linear).
func _gradient_btn_for_kind() -> int:
	return ToolBar.Btn.GRADIENT_RADIAL if _ctx.gradient.kind == FaceGradient.Kind.RADIAL else ToolBar.Btn.GRADIENT_LINEAR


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
## jumps on to Gradient instead, landing on whichever kind (Linear/Radial) was last used -- the
## first press already switched to Paint, so a double-tap reads as "Paint, then Gradient". Opening
## the color popup is now a middle-click gesture (see _on_canvas_middle_clicked), not a keyboard one.
func _paint_key(allow_double: bool) -> void:
	if allow_double:
		var now := Time.get_ticks_msec()
		if now - _last_g_ms <= DOUBLE_PRESS_MS:
			_last_g_ms = -100000  # consume, so a third G doesn't immediately re-trigger
			_on_toolbar(_gradient_btn_for_kind())
			return
		_last_g_ms = now
	_on_toolbar(ToolBar.Btn.PAINT)


## Middle-click on the canvas: opens the color popup for whatever's directly under the cursor,
## anchored at the click. An edge linked to a border style edits that style live (see
## BorderStylesController.open_editor) -- editing it propagates to every edge sharing the style. A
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
			_border_ctl.open_editor(e.style, at)
			DebugLog.line("[border] edit style #%d (middle-click)" % e.style)
			return
		if _recolor.begin([], [eid]):
			_color_popup.edit(_recolor.seed_color(), at)
			DebugLog.line("[recolor] begin (edge e%d, middle-click)" % eid)
		return
	_toolbar.open_color_picker()
	DebugLog.line("[paint] color picker (middle-click, nothing under cursor)")


## Editing a single gradient stop's color (opened via PaintTool's on-canvas click) previews through
## GradientEditSession; otherwise recolors the selection — no history until commit, either way.
func _on_popup_color_preview(c: Color) -> void:
	if _editing_layer_tag_id != -1:
		return  # a color tag has no live canvas effect — nothing to preview
	if _editing_palette_color_id != -1:
		_doc.set_palette_color(_editing_palette_color_id, c)
		if _ctx.palette_color == _editing_palette_color_id:
			_ctx.color = c
		_doc.emit_changed()
		return
	if _editing_gradient_stop_idx != -1:
		var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
		stops[_editing_gradient_stop_idx].color = c
		_gradient_edit.preview(_gradient_edit.seed_kind(), stops)
		return
	_recolor.preview(c)


func _on_recolor_commit(c: Color) -> void:
	if _editing_layer_tag_id != -1:
		_doc.layers.set_color_tag(_editing_layer_tag_id, Color(c.r, c.g, c.b, 1.0))
		_editing_layer_tag_id = -1
		_refresh_layers()
		return
	if _editing_palette_color_id != -1:
		_doc.set_palette_color(_editing_palette_color_id, c)
		if _ctx.palette_color == _editing_palette_color_id:
			_ctx.color = c
		_editing_palette_color_id = -1
		_doc_saver.mark_dirty()
		_doc.emit_changed()
		_refresh_palette()
		return
	if _editing_gradient_stop_idx != -1:
		var stops := _clone_gradient_stops(_gradient_edit.seed_stops())
		stops[_editing_gradient_stop_idx].color = c
		_gradient_edit.commit(_gradient_edit.seed_kind(), stops)
		_editing_gradient_face_id = -1
		_editing_gradient_stop_idx = -1
		return
	_recolor.commit(c)


func _on_recolor_cancel() -> void:
	if _editing_layer_tag_id != -1:
		_editing_layer_tag_id = -1
		return
	if _editing_palette_color_id != -1:
		_doc.set_palette_color(_editing_palette_color_id, _editing_palette_color_original)
		if _ctx.palette_color == _editing_palette_color_id:
			_ctx.color = _editing_palette_color_original
		_editing_palette_color_id = -1
		_doc.emit_changed()
		_refresh_palette()
		return
	if _editing_gradient_stop_idx != -1:
		_gradient_edit.cancel()
		_editing_gradient_face_id = -1
		_editing_gradient_stop_idx = -1
		return
	_recolor.cancel()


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


## Inverse of _on_toolbar's tables: which toolbar button represents the active tool (or, for the
## Edit tool, its active mode; for Gradient, its current kind -- _BTN_TO_TOOL maps two buttons onto
## Id.GRADIENT, so find_key alone can't disambiguate which one is actually showing).
func _current_btn() -> int:
	var id := _tools.active_id()
	if id == -1:
		return -1
	if id == ToolController.Id.EDIT:
		var mode_btn: int = _BTN_TO_MODE.find_key(_tools.edit_mode())
		return mode_btn
	if id == ToolController.Id.GRADIENT:
		return _gradient_btn_for_kind()
	var tool_btn: int = _BTN_TO_TOOL.find_key(id)
	return tool_btn


func _on_color_changed(c: Color) -> void:
	_ctx.color = c
	_ctx.palette_color = -1  # a manually-picked raw color severs the "paint with this palette entry" link
	_palette.set_active(-1)
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_PAINT_COLOR, c)
	_refresh_color_warning(c)


## Warns (non-blocking) when the paint color matches a registered texture marker within the same
## epsilon the game shader matches on — painting with it renders textured, not flat.
func _refresh_color_warning(c: Color) -> void:
	var hit: TextureRecipe = _tex_ws.library.recipe_for_color(c)
	_toolbar.set_color_warning("" if hit == null else
		"Matches texture “%s” — faces painted with it render textured." % hit.name)


func _on_canvas_add() -> void:
	_ctx.begin_change()
	var c := _doc.add_canvas()
	_ctx.end_change()
	_switch_canvas(c.id)


func _on_canvas_delete(id: int) -> void:
	if _doc.canvases.size() <= 1:
		return
	_ctx.begin_change()
	_doc.remove_canvas(id)
	_ctx.end_change()
	_refresh_for_active_canvas()


func _on_canvas_select(id: int) -> void:
	_switch_canvas(id)


func _on_canvas_rename(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	_doc.rename_canvas(id, new_name)
	_refresh_canvases()


## Writes every canvas as its own "<canvas.name>.svg" (see CanvasExporter) — a canvas IS the export
## unit now, no separate Output/Transform layer.
func _export_all_canvases() -> void:
	var target := _target_dir()
	_ensure_dir(target)
	var results := CanvasExporter.export_all(_doc, target)
	for canvas_name in results:
		var err: Error = results[canvas_name]
		var label: String = canvas_name if canvas_name == VariantManifest.FILENAME else "%s.svg" % canvas_name
		if err == OK:
			DebugLog.line("[export] wrote %s" % label)
		else:
			DebugLog.line("[export] FAILED (%d) %s" % [err, label])


## Opens TagAssignPopup for `id`'s DocumentCanvas.tags, anchored at `at` — see CLAUDE.md
## "Variant tags". Passes the file-wide tags as `inherited_tags` so an unset key shows what this
## variant would inherit by default instead of a bare "(none)".
func _on_variant_tags_requested(id: int, at: Vector2) -> void:
	var c := _doc.get_canvas(id)
	if c == null:
		return
	_editing_doc_tags = false
	_editing_tags_canvas_id = id
	_tag_assign_popup.edit(_tag_ctl.schema, c.tags, at, _doc.tags)


## Opens TagAssignPopup for the whole file's AssetDocument.tags — the defaults every variant
## inherits unless it sets its own value for the same key. See CLAUDE.md "Variant tags".
func _on_document_tags_requested(at: Vector2) -> void:
	_editing_doc_tags = true
	_editing_tags_canvas_id = -1
	_tag_assign_popup.edit(_tag_ctl.schema, _doc.tags, at)


## A tag-assign dropdown changed — commits immediately to whichever tags dict TagAssignPopup was
## last opened for (the file's own, or one variant's — see _editing_doc_tags). Metadata edit, not
## an undo step (same treatment as canvas rename/layer visibility) — mark_dirty() explicitly since
## AssetDocument.changed only triggers CanvasView's redraw, not autosave.
func _on_tag_value_assigned(key: String, value: String) -> void:
	var target: Dictionary
	if _editing_doc_tags:
		target = _doc.tags
	else:
		var c := _doc.get_canvas(_editing_tags_canvas_id)
		if c == null:
			return
		target = c.tags
	if value.is_empty():
		target.erase(key)
	else:
		target[key] = value
	_doc_saver.mark_dirty()
	_refresh_canvases()


## A TagSchema key was deleted — strip it from every canvas's tags so nothing dangles.
func _on_tag_key_removed(key: String) -> void:
	_doc.strip_tag_key(key)
	_doc_saver.mark_dirty()
	_refresh_canvases()


## A TagSchema key was renamed — migrate the assignment on every canvas that used it.
func _on_tag_key_renamed(old_key: String, new_key: String) -> void:
	_doc.rename_tag_key(old_key, new_key)
	_doc_saver.mark_dirty()
	_refresh_canvases()


## A TagSchema value was deleted — clear it from any canvas currently assigned that value.
func _on_tag_value_removed(key: String, value: String) -> void:
	_doc.strip_tag_value(key, value)
	_doc_saver.mark_dirty()
	_refresh_canvases()


## TagAssignPopup's inline "+ New value…" bridge — adds `value` to `key`'s schema, then commits it
## as the current assignment exactly like a normal dropdown pick, and refreshes the popup in place
## (no repositioning) so the user never has to leave it. See CLAUDE.md "Variant tags".
func _on_tag_new_value_requested(key: String, value: String) -> void:
	if not _tag_ctl.add_value_for_key(key, value):
		return  # duplicate/empty — TagSchema.add_value's own contract, silently ignored
	_on_tag_value_assigned(key, value)
	_tag_assign_popup.refresh()


## TagAssignPopup's inline "+ New tag type…" bridge — creates a brand-new schema key (+ optional
## first value), then commits that value as the current assignment exactly like a normal pill pick,
## and refreshes the popup in place. See CLAUDE.md "Variant tags".
func _on_tag_new_key_requested(key: String, value: String) -> void:
	if not _tag_ctl.add_key_with_value(key, value):
		return  # empty/duplicate key — TagSchema.add_key's own contract, silently ignored
	_on_tag_value_assigned(key, value)
	_tag_assign_popup.refresh()


## A TagSchema value was renamed — migrate the assignment on every canvas/file using it (unlike
## deleting a value, a rename must not orphan existing assignments).
func _on_tag_value_renamed(key: String, old_value: String, new_value: String) -> void:
	_doc.rename_tag_value(key, old_value, new_value)
	_doc_saver.mark_dirty()
	_refresh_canvases()


## A row click sets the active palette color AND applies it to the current face selection in one
## undo step (mirrors BorderStylesController._on_style_selected, simpler — no BorderApplySession
## needed, just FaceStore.link_palette_color on every selected face).
func _on_palette_color_selected(id: int) -> void:
	_ctx.palette_color = id
	var e := _doc.palette.get_color(id)
	if e != null:
		_ctx.color = e.color
		_toolbar.set_paint_color(e.color)
	var faces := _selection.of_kind(SelectionModel.Kind.FACE)
	if not faces.is_empty() and e != null:
		_ctx.begin_change()
		for fid in faces:
			_doc.faces.link_palette_color(fid, id, e.color)
		_ctx.end_change()
	_palette.set_active(id)


func _on_palette_swatch_edit_requested(id: int, at: Vector2) -> void:
	var e := _doc.palette.get_color(id)
	if e == null:
		return
	_editing_palette_color_id = id
	_editing_palette_color_original = e.color
	_color_popup.edit(e.color, at)


func _on_palette_add_requested() -> void:
	_ctx.begin_change()
	_doc.palette.add_color("", _ctx.color)
	_ctx.end_change()
	_refresh_palette()


func _on_palette_rename_requested(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	_doc.palette.rename_color(id, new_name)
	_refresh_palette()


func _on_palette_delete_requested(id: int) -> void:
	_ctx.begin_change()
	_doc.remove_palette_color(id)
	_ctx.end_change()
	if _ctx.palette_color == id:
		_ctx.palette_color = -1
	_refresh_palette()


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


func _on_layer_select_all(id: int) -> void:
	_selection.clear()
	for eid in _doc.edges.ids_in_layer(id):
		_selection.add(SelectionModel.Kind.EDGE, eid)
	for fid in _doc.faces.ids_in_layer(id):
		_selection.add(SelectionModel.Kind.FACE, fid)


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
	_refresh_layers()


# --- Helpers ----------------------------------------------------------------
func _after_model_change() -> void:
	_sync_mirror_ui()
	_apply_mirror_if_on()
	_doc_saver.mark_dirty()
	if not _doc.layers.has(_active_layer):
		_set_active_layer(_top_layer())
	_refresh_layers()
	_refresh_canvases()
	_refresh_palette()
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


func _refresh_canvases() -> void:
	_variants.refresh(_doc, _doc.active_canvas_id)


func _refresh_palette() -> void:
	_palette.refresh(_doc.palette, _ctx.palette_color)


func _refresh_status() -> void:
	_status.set_zoom(_canvas.get_zoom())
	_status.set_selection_count(_selection.count())
	_status.set_canvas_size(_doc.canvas_cells)
	var l := _doc.layers.get_layer(_active_layer)
	_status.set_active_layer(l.name if l != null else "")


func _update_title() -> void:
	var mark := "*" if _doc_saver.dirty else ""
	var label := "%s%s" % [_doc.name, mark]
	_name_label.text = label
	_size_label.text = "%d × %d" % [_doc.canvas_cells, _doc.canvas_cells]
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
