class_name ShaderTileWorkspace
extends Node
## Owns everything Shader-Tile-shaped on behalf of the shell (same SRP split as TextureWorkspace/
## BorderStylesController): the game-wide ShaderTileLibrary + its debounced autosave, the ShaderTileBaker,
## and the wiring of the ShaderTilePanel dock + the ShaderTileGridView paint surface. Takes the shell's
## existing TextureLibrary by reference (not its own copy) purely so a cell can link a recipe —
## mirrors how BorderStylesController.setup() takes the shell's TextureWorkspace.library/.baker for
## its own swatch picker. Downward calls into the panel/view, upward signals only.
##
## Unlike Textures/Border styles (library-level edits, no undo — see CLAUDE.md "Border styles"),
## per-cell paint strokes get their own undo/redo: a plain `History` (whole-grid JSON snapshots,
## same snapshot-diff-free approach `AssetDocument` uses — a chunk's grid is tiny) scoped to
## whichever chunk is currently open, cleared on switching to a different one so undo never jumps
## across chunks. `ShaderTileGridView.about_to_change` fires synchronously right before a cell mutation
## (the view owns no History reference itself, mirrors `ToolContext.begin_change()`'s shape without
## the coupling), so the snapshot pushed here is always the true pre-edit state.

## Fires whenever the asset open in the paint view changes (loaded, renamed, or dropped back to
## none via delete) — the shell wires this to StatusBar's asset-name/grid-size fields.
signal active_asset_changed(asset_name: String, width: int, height: int)

var library: ShaderTileLibrary
var baker: ShaderTileBaker

var _saver: Autosaver
var _panel: ShaderTilePanel
var _view: ShaderTileGridView
var _size_popup := ShaderTileGridSizePopup.new()
var _texture_library: TextureLibrary
var _editing_id := -1
var _history := History.new()


func _init(autosave_delay_sec: float) -> void:
	baker = ShaderTileBaker.new()
	add_child(baker)
	library = ShaderTileLibraryIO.open(_library_path())
	_saver = Autosaver.new(_save_library, autosave_delay_sec)
	add_child(_saver)
	add_child(_size_popup)


## Wires the dock + paint view (created by the shell's UI build) to this workspace.
func attach_ui(panel: ShaderTilePanel, view: ShaderTileGridView, texture_library: TextureLibrary) -> void:
	_panel = panel
	_view = view
	_texture_library = texture_library
	panel.set_baker(baker)
	panel.refresh(library, texture_library)
	panel.asset_selected.connect(edit_asset)
	panel.asset_edit_requested.connect(edit_asset)
	panel.asset_delete_requested.connect(_on_delete_requested)
	panel.asset_rename_requested.connect(_on_rename)
	panel.new_asset_requested.connect(_open_new_asset_popup)
	view.set_texture_library(texture_library)
	view.about_to_change.connect(_on_view_about_to_change)
	view.changed.connect(_on_view_changed)
	view.resize_requested.connect(_open_resize_popup)
	baker.baked.connect(_on_baked)
	_size_popup.created.connect(new_asset)
	_size_popup.resized.connect(resize_asset)


func has_open_asset() -> bool:
	return _editing_id != -1


## Force any pending debounced library write now (window close).
func flush() -> void:
	_saver.flush()


## Loads `id` into the paint view — used by the dock's row-click/✎ and by new_asset. Undo history
## is per-asset, not global — switching to a different asset clears it.
func edit_asset(id: int) -> void:
	var a := library.get_asset(id)
	if a == null:
		return
	if id != _editing_id:
		_history.clear()
	_editing_id = id
	_view.load_asset(a)
	_panel.set_active(id)
	_refresh_preview(id)
	active_asset_changed.emit(a.name, a.grid.width, a.grid.height)


func can_undo() -> bool:
	return _history.can_undo()


func can_redo() -> bool:
	return _history.can_redo()


## Ctrl+Z while the Shader Tile workspace is active (routed by the shell) — restores the open chunk's
## grid to its state before the last painted cell.
func undo() -> void:
	if _editing_id == -1 or not _history.can_undo():
		return
	var a := library.get_asset(_editing_id)
	if a == null:
		return
	var snap := _history.undo(a.grid.to_json())
	if snap.is_empty():
		return
	a.grid = ShaderTileGrid.from_json(snap)
	_after_history_restore(a)


func redo() -> void:
	if _editing_id == -1 or not _history.can_redo():
		return
	var a := library.get_asset(_editing_id)
	if a == null:
		return
	var snap := _history.redo(a.grid.to_json())
	if snap.is_empty():
		return
	a.grid = ShaderTileGrid.from_json(snap)
	_after_history_restore(a)


func _after_history_restore(a: ShaderTileAsset) -> void:
	baker.invalidate(a.id)
	_saver.mark_dirty()
	_refresh_preview(a.id)
	_refresh_panel()


## "+ New Asset…" (via ShaderTileGridSizePopup) — adds a blank grid of the requested size straight
## into the (game-wide) library and opens it, same no-clone/no-Save shape as TextureWorkspace.new_recipe.
func new_asset(width: int, height: int, tiling: bool) -> void:
	var id := library.add("New asset", width, height, tiling)
	_saver.mark_dirty()
	_refresh_panel()
	edit_asset(id)
	DebugLog.line("[shader_tile] new asset #%d (%dx%d, tiling=%s)" % [id, width, height, tiling])


## Resizes the currently-open asset's grid (crop/pad top-left anchored, see ShaderTileGridResize) —
## pushes the pre-resize grid onto the same per-asset undo History cell-paint already uses, so
## Ctrl+Z undoes a resize exactly like it undoes a painted cell.
func resize_asset(new_width: int, new_height: int) -> void:
	if _editing_id == -1:
		return
	var a := library.get_asset(_editing_id)
	if a == null or (new_width == a.grid.width and new_height == a.grid.height):
		return
	_history.push(a.grid.to_json())
	a.grid = ShaderTileGridResize.apply(a.grid, new_width, new_height)
	baker.invalidate(a.id)
	_view.load_asset(a)
	_saver.mark_dirty()
	_refresh_preview(a.id)
	_refresh_panel()
	active_asset_changed.emit(a.name, a.grid.width, a.grid.height)


func _open_new_asset_popup(anchor_rect: Rect2) -> void:
	_size_popup.open_for_creation(anchor_rect)


func _open_resize_popup(anchor_rect: Rect2) -> void:
	if _editing_id == -1:
		return
	var a := library.get_asset(_editing_id)
	if a == null:
		return
	_size_popup.open_for_resize(anchor_rect, a.grid.width)


## ShaderTileGridView.about_to_change: fires synchronously right before a cell mutation — push the
## still-unmutated grid as the pre-edit undo snapshot.
func _on_view_about_to_change(id: int) -> void:
	var a := library.get_asset(id)
	if a == null:
		return
	_history.push(a.grid.to_json())


## ShaderTileGridView.changed: a cell was painted/erased — invalidate the stale bake, re-bake, and
## debounce-autosave.
func _on_view_changed(id: int) -> void:
	baker.invalidate(id)
	_saver.mark_dirty()
	_refresh_preview(id)
	_refresh_panel()


func _on_rename(id: int, new_name: String) -> void:
	var a := library.get_asset(id)
	if a == null:
		return
	a.name = new_name
	_saver.mark_dirty()
	_refresh_panel()
	if id == _editing_id:
		active_asset_changed.emit(a.name, a.grid.width, a.grid.height)
	DebugLog.line("[shader_tile] asset #%d renamed -> %s" % [id, new_name])


## ✕ on an asset row deletes it outright — always saved immediately (not debounced). If the deleted
## asset is the one open in the paint view, the view drops back to its empty state.
func _on_delete_requested(id: int) -> void:
	library.remove(id)
	baker.invalidate(id)
	if _editing_id == id:
		_editing_id = -1
		_history.clear()
		_view.clear()
		active_asset_changed.emit("", 0, 0)
	_saver.mark_dirty()
	_saver.flush()
	_refresh_panel()


## ShaderTileBaker.baked: push the freshly baked preview into the paint view if it's the one open.
func _on_baked(id: int) -> void:
	_refresh_preview(id)


func _refresh_preview(id: int) -> void:
	if id != _editing_id:
		return
	var a := library.get_asset(id)
	if a == null:
		return
	var tex := baker.get_texture(a, _texture_library)
	if tex != null:
		_view.set_preview_texture(tex)


func _refresh_panel() -> void:
	_panel.refresh(library, _texture_library)


## _saver's flush action.
func _save_library() -> bool:
	return ShaderTileLibraryIO.save(library, _library_path()) == OK


func _library_path() -> String:
	return Settings.get_string(SettingsKeys.SECTION_SHADER_TILE, SettingsKeys.SHADER_TILE_LIBRARY_PATH, SettingsKeys.DEFAULT_SHADER_TILE_LIBRARY_PATH)
