class_name SettingsController
extends Node
## The Settings dialog and what its fields do: the per-document fields (tile period, px per cell, curved faces: ONE undo
## step each, a no-op costs none), the app-wide ones (canvas cell size, atlas page size / target dir / res path prefix:
## Settings writes) and the shortcuts editor. The dialog is built by `attach_ui`; everything shell-level goes up as a
## signal (`dirtied`, `fit_zoom_requested`, `canvas_cell_px_changed`, `shortcuts_changed`, ...). SHELL_CONTROLLERS.md

signal dirtied
signal status_refresh_requested
## The zoom-to-fit the window controller owns (tile period / canvas cell size moved).
signal fit_zoom_requested
## The canvas cell size (`UI_CANVAS_CELL_PX`) changed: the shell re-bases both canvases.
signal canvas_cell_px_changed(px: int)
## The key bindings changed and were saved: the shell refreshes the keycaps on its toolbars.
signal shortcuts_changed

var dialog: SettingsDialog

var _ctx: ToolContext
var _shortcuts: ShortcutMap


func attach_ui(ctx: ToolContext, shortcuts: ShortcutMap) -> void:
	_ctx = ctx
	_shortcuts = shortcuts
	dialog = SettingsDialog.new()
	add_child(dialog)
	dialog.setup_shortcuts(shortcuts)
	dialog.tile_period_changed.connect(on_tile_period_changed)
	dialog.px_per_cell_changed.connect(on_px_per_cell_changed)
	dialog.canvas_px_changed.connect(on_canvas_px_changed)
	dialog.page_size_changed.connect(on_page_size_changed)
	dialog.target_dir_changed.connect(on_target_dir_changed)
	dialog.res_path_prefix_changed.connect(on_res_path_prefix_changed)
	dialog.curved_faces_changed.connect(on_curved_faces_changed)
	dialog.shortcut_rebind_requested.connect(on_rebind)
	dialog.shortcut_reset_requested.connect(on_reset_shortcut)
	dialog.shortcut_reset_all_requested.connect(on_reset_shortcuts)


func open() -> void:
	var doc := _ctx.doc
	dialog.open(
		doc.tile_period,
		doc.px_per_cell,
		Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, SettingsKeys.DEFAULT_CANVAS_CELL_PX),
		Settings.get_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, SettingsKeys.DEFAULT_ATLAS_PAGE_SIZE),
		Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, SettingsKeys.DEFAULT_ATLAS_TARGET_DIR),
		Settings.get_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_RES_PATH_PREFIX, SettingsKeys.DEFAULT_ATLAS_RES_PATH_PREFIX),
		Settings.get_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, true),
		doc.curved_faces)


## tile_period is a per-document, non-destructive export / tiling-preview flag (0 = freeform): changing it never rescales
## geometry and never persists a global default.
func on_tile_period_changed(v: int) -> void:
	var doc := _ctx.doc
	if doc.tile_period == v:
		return  # a no-op costs no undo step
	_ctx.record_change()
	doc.tile_period = v
	dirtied.emit()
	fit_zoom_requested.emit()  # refits when switching TO bounded; no-ops when switching to freeform
	status_refresh_requested.emit()


## Only the per-document field is undoable; the Settings write is the app-wide default for FUTURE docs (same split in
## `on_curved_faces_changed`).
func on_px_per_cell_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_GRID, SettingsKeys.GRID_PX_PER_CELL, v)
	var doc := _ctx.doc
	if doc.px_per_cell == v:
		return  # a no-op costs no undo step
	_ctx.record_change()
	doc.px_per_cell = v
	dirtied.emit()
	status_refresh_requested.emit()


func on_canvas_px_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_CANVAS_CELL_PX, v)
	canvas_cell_px_changed.emit(v)


func on_target_dir_changed(dir: String) -> void:
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_TARGET_DIR, dir)
	dirtied.emit()  # target dir moved -- re-export into the new location right away


func on_page_size_changed(v: int) -> void:
	Settings.set_int(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_PAGE_SIZE, v)
	dirtied.emit()


func on_res_path_prefix_changed(prefix: String) -> void:
	Settings.set_string(SettingsKeys.SECTION_ATLAS, SettingsKeys.ATLAS_RES_PATH_PREFIX, prefix)
	dirtied.emit()  # generated classes' preload() paths depend on this -- re-export to regenerate them


func on_curved_faces_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_EXPORT, SettingsKeys.EXPORT_CURVED_FACES, on)
	var doc := _ctx.doc
	if doc.curved_faces == on:
		return  # a no-op costs no undo step
	_ctx.record_change()  # the doc field is undoable; the Settings default above is not
	doc.curved_faces = on
	dirtied.emit()
	_ctx.canvas.queue_redraw()


# --- Shortcuts editor -------------------------------------------------------
func on_rebind(action: StringName, combos: PackedInt32Array) -> void:
	_shortcuts.rebind(action, combos)
	_apply_shortcut_change()


func on_reset_shortcut(action: StringName) -> void:
	_shortcuts.reset(action)
	_apply_shortcut_change()


func on_reset_shortcuts() -> void:
	_shortcuts.reset_all()
	_apply_shortcut_change()


func _apply_shortcut_change() -> void:
	_shortcuts.save()
	shortcuts_changed.emit()
	dialog.refresh_shortcuts()
