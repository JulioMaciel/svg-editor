class_name AssetLibraryController
extends Node
## The Assets column's store operations: filesystem refresh, rename / delete / duplicate, the SVG -> grid
## conversions (Copy as Grid, Update Grid), the Recycle Bin popup and the render-category editor.
## All of them are STORE ops, not document edits -- no undo step, except `apply_render_category` on the
## OPEN asset (a foreign document's JSON on the open history would make Ctrl+Z stamp it over the screen).
## The shell owns the active document: this asks for open / new / adopt / save through signals.
## See .claude/docs/RECYCLE_BIN.md, SVG_ASSETS.md "Copy as Grid".

signal dirtied  ## store keys / contents changed: persist and flag the atlas export
signal save_requested  ## flush the live document into the store first
signal open_requested(key: String)
signal new_document_requested
signal adopt_requested(doc: AssetDocument, key: String)  ## re-adopt a replaced document (starts its history afresh)
signal active_key_changed  ## the open asset's key moved (a rename of it or of a folder above it)
signal log_context_requested
signal status_message(text: String)

var store: AssetStore
var bin_popup: RecycleBinPopup  ## opened by the Assets panel footer's trash button
var replace_dialog: ReplaceGridDialog
var render_popup: RenderCategoryPopup
var _ctx: ToolContext
var _saver: Autosaver
var _filesystem: FileSystemPanel
var _editing_render_category_key := ""


func attach_ui(filesystem: FileSystemPanel, ctx: ToolContext, asset_store: AssetStore, saver: Autosaver) -> void:
	_filesystem = filesystem
	_ctx = ctx
	store = asset_store
	_saver = saver
	render_popup = RenderCategoryPopup.new()
	add_child(render_popup)
	render_popup.committed.connect(_on_render_category_committed)
	render_popup.cancelled.connect(func() -> void: _editing_render_category_key = "")
	replace_dialog = ReplaceGridDialog.new()
	add_child(replace_dialog)
	replace_dialog.replace_confirmed.connect(replace_grid_asset)
	bin_popup = RecycleBinPopup.new()
	add_child(bin_popup)
	bin_popup.restore_requested.connect(on_bin_restore)
	bin_popup.purge_requested.connect(on_bin_purge)
	bin_popup.empty_requested.connect(on_bin_empty)
	filesystem.refresh_requested.connect(refresh_filesystem)
	filesystem.rename_requested.connect(on_rename)
	filesystem.delete_requested.connect(on_delete)
	filesystem.duplicate_requested.connect(on_duplicate)
	filesystem.copy_as_grid_requested.connect(on_copy_as_grid)
	filesystem.update_grid_requested.connect(on_update_grid)
	filesystem.render_category_requested.connect(_on_render_category_requested)
	filesystem.render_category_drop_requested.connect(on_category_drop)
	filesystem.recycle_bin_requested.connect(on_recycle_bin_requested)


## Deferred until any held left mouse button releases: refresh() frees and recreates every
## FileSystemPanel row, and a row's own press starts a category drag -- freeing it mid-press would kill
## the drag (same fix as LayersPanel._deferred_refresh). Call sites use it as fire-and-forget.
func refresh_filesystem() -> void:
	if _filesystem == null:
		return
	while Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		await get_tree().process_frame
	_filesystem.refresh(store, _ctx.asset_key)
	_filesystem.set_bin_count(store.bin.size())


func on_rename(path: String, new_name: String) -> void:
	var new_key := store.rename(path, new_name)
	if new_key.is_empty():
		DebugLog.line("[fs] rename FAILED %s -> %s" % [path, new_name])
		refresh_filesystem()
		return
	if path == _ctx.asset_key:
		_ctx.asset_key = new_key
		_ctx.doc.name = SvgAssetKey.doc_name(new_key, _ctx.doc.is_svg())
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, new_key)
		active_key_changed.emit()
	elif _ctx.asset_key.begins_with(path + "/"):
		# a folder containing the active asset was renamed -- its key's prefix moved too
		_ctx.asset_key = new_key + _ctx.asset_key.substr(path.length())
		Settings.set_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_LAST_DOCUMENT, _ctx.asset_key)
		active_key_changed.emit()
	dirtied.emit()  # store keys changed: persist, and re-export under the new name(s)
	DebugLog.line("[fs] renamed %s -> %s" % [path, new_key])
	log_context_requested.emit()  # the asset key may have changed
	refresh_filesystem()


## Moves `key` (an asset, or every asset under a folder) into the Recycle Bin; a blank one is deleted
## outright (AssetStore.trash).
func on_delete(key: String) -> void:
	var deletes_open := key == _ctx.asset_key or _ctx.asset_key.begins_with(key + "/")
	if deletes_open:
		store.serialize(_ctx.asset_key, _ctx.doc)  # edits still inside the autosave debounce reach the bin with it
	var result := store.trash(key, TimeFormat.now_unix())
	var binned: Array[int] = result["binned"]
	var dropped: int = result["dropped"]
	if binned.is_empty() and dropped == 0:
		DebugLog.line("[fs] delete FAILED %s" % key)
		refresh_filesystem()
		return
	DebugLog.line("[fs] deleted %s bin=%s dropped=%d" % [key, _bin_ids(binned), dropped])
	if deletes_open:
		# the swap's own save flush must not reserialize + resurrect the key just deleted
		_saver.dirty = false
		open_neighbor(key, _ctx.doc.render_category)
	dirtied.emit()
	save_requested.emit()  # persist the removal now, not a debounce window later
	refresh_filesystem()
	_refresh_bin()
	if not binned.is_empty():
		_filesystem.pulse_bin()
	status_message.emit(RecycleBinText.deleted(key, binned.size(), dropped))


func on_recycle_bin_requested(anchor: Rect2) -> void:
	bin_popup.set_entries(store.bin)
	bin_popup.open_near(anchor)
	DebugLog.line("[bin] open n=%d" % store.bin.size())


## Puts bin entries `ids` back in the store (AssetStore.restore picks a free key for each) and reveals +
## flashes the first one's row. The open document stays open unless `open` ("Restore and Open").
func on_bin_restore(ids: Array[int], open: bool) -> void:
	var pairs: Array[PackedStringArray] = []
	for id in ids:
		var old_key := String(store.bin.entry(id).get("key", ""))
		var key := store.restore(id)
		if not key.is_empty():
			pairs.append(PackedStringArray([old_key, key]))
			DebugLog.verbose_line("[bin] restore #%d %s -> %s" % [id, old_key, key])
	if pairs.is_empty():
		DebugLog.line("[bin] restore FAILED %s" % _bin_ids(ids))
		_refresh_bin()
		return
	var first := pairs[0][1]
	if pairs.size() == 1:
		DebugLog.line("[bin] restored %s %s -> %s%s" % [_bin_ids(ids), pairs[0][0], first, " open" if open else ""])
	else:
		DebugLog.line("[bin] restored n=%d renamed=%d%s" % [pairs.size(), RecycleBinText.renamed_count(pairs), " open" if open else ""])
	_filesystem.reveal(first, true)
	dirtied.emit()  # back in the atlas on the next export
	save_requested.emit()
	if open:
		bin_popup.hide()
		open_requested.emit(first)
	refresh_filesystem()
	_refresh_bin()
	status_message.emit(RecycleBinText.restored(pairs))


## Permanently drops bin entries `ids`. The atlas never held them, so the export is not flagged.
func on_bin_purge(ids: Array[int]) -> void:
	var keys := PackedStringArray()
	for id in ids:
		var key := String(store.bin.entry(id).get("key", ""))
		if store.bin.remove(id):
			keys.append(key)
			DebugLog.verbose_line("[bin] purge #%d %s" % [id, key])
	if keys.is_empty():
		DebugLog.line("[bin] purge FAILED %s" % _bin_ids(ids))
		_refresh_bin()
		return
	DebugLog.line("[bin] purged %s %s" % [_bin_ids(ids), keys[0]] if keys.size() == 1 else "[bin] purged n=%d" % keys.size())
	_persist_bin()
	status_message.emit(RecycleBinText.purged(keys))


func on_bin_empty() -> void:
	var n := store.bin.size()
	if n == 0:
		return
	store.bin.clear()
	DebugLog.line("[bin] emptied n=%d" % n)
	_persist_bin()
	status_message.emit(RecycleBinText.emptied(n))


## Opens the asset next to `anchor` (AssetStore.neighbor_key), minting a blank one only for an empty
## store -- minting whenever the open asset went away refilled the panel as fast as the user deleted.
func open_neighbor(anchor: String, category: String) -> void:
	var key := store.neighbor_key(anchor, category)
	if key.is_empty():
		new_document_requested.emit()
	else:
		open_requested.emit(key)


func on_duplicate(key: String) -> void:
	if key == _ctx.asset_key:
		save_requested.emit()  # flush the live doc's own edits first, so the copy isn't stale
	var new_key := store.duplicate(key)
	if new_key.is_empty():
		DebugLog.line("[fs] duplicate FAILED %s" % key)
		return
	DebugLog.line("[fs] duplicated %s -> %s" % [key, new_key])
	dirtied.emit()
	refresh_filesystem()


## SVG rows only: writes a grid-kind CONVERSION of `key` as its grid TWIN ("x_svg" -> "x", or "x-2" when
## "x" is taken). Non-destructive, does not switch the active document, takes no undo entry.
func on_copy_as_grid(key: String) -> void:
	await ShellBusy.run(self, "Copy as Grid: working...", status_message, _copy_as_grid_now.bind(key))


func _copy_as_grid_now(key: String) -> void:
	if key == _ctx.asset_key:
		save_requested.emit()  # flush the live doc's own edits first, so the conversion isn't stale
	var src := store.materialize(key)
	if src == null or not src.is_svg():
		DebugLog.line("[svg2grid] FAILED %s -- not an SVG asset" % key)
		return
	var new_key := convert_svg_asset(src, key)
	if new_key.is_empty():
		return
	if _filesystem != null:
		_filesystem.reveal(new_key, true)
	dirtied.emit()
	refresh_filesystem()


## Runs `SvgGridPipeline` on the SVG asset `src` (stored at `key`) and writes the result as a fresh grid
## asset under the twin key (`SvgAssetKey.grid_twin`, numbered past a taken one). Returns the new key, or
## "" on failure (already logged). Shared by Copy as Grid and Paste as Grid. Faithful (no reduction --
## that is Simplify's job); lossy spots come back as warnings, one session-log line each.
func convert_svg_asset(src: AssetDocument, key: String) -> String:
	var result := SvgGridPipeline.run(src)
	var doc: AssetDocument = result["doc"]
	var warnings: Array[String] = result["warnings"]
	if doc == null:
		DebugLog.line("[svg2grid] FAILED %s -- %s" % [key, ", ".join(warnings)])
		return ""
	var new_key := store.unique_key(SvgAssetKey.grid_twin(key))
	doc.name = new_key.get_file()
	store.serialize(new_key, doc)
	DebugLog.line("[svg2grid] %s -> %s (%s)" % [key, new_key, SvgGridPipeline.summary_line(result["report"])])
	for w in warnings:
		DebugLog.line("[svg2grid] warning: %s" % w)
	return new_key


## "Update Grid Asset": re-converts `key` into its existing grid twin, REPLACING it. Every edit made to
## the copy is lost outside any undo history, so it only asks here (ReplaceGridDialog ->
## `replace_grid_asset`).
func on_update_grid(key: String) -> void:
	var grid_key := store.grid_twin_of(key)
	if grid_key.is_empty():
		DebugLog.line("[svg2grid] update FAILED %s -- no grid asset %s to replace" % [key, SvgAssetKey.grid_twin(key)])
		return
	replace_dialog.open(key, grid_key)


## Converts SVG asset `key` again over `grid_key`, keeping the old copy's game metadata. No undo entry;
## when `grid_key` is the open document it is re-adopted (its old history describes vanished geometry).
func replace_grid_asset(key: String, grid_key: String) -> void:
	await ShellBusy.run(self, "Update Grid Asset: working...", status_message, _replace_grid_now.bind(key, grid_key))


func _replace_grid_now(key: String, grid_key: String) -> void:
	if key == _ctx.asset_key or grid_key == _ctx.asset_key:
		save_requested.emit()  # flush the live doc first, so an open SVG converts from its latest edits
	var src := store.materialize(key)
	if src == null or not src.is_svg():
		DebugLog.line("[svg2grid] update FAILED %s -- not an SVG asset" % key)
		return
	var result := SvgGridPipeline.run(src)
	var doc: AssetDocument = result["doc"]
	var warnings: Array[String] = result["warnings"]
	if doc == null:
		DebugLog.line("[svg2grid] update FAILED %s -- %s" % [key, ", ".join(warnings)])
		return
	SvgGridPipeline.keep_game_metadata(store.materialize(grid_key), doc)
	doc.name = grid_key.get_file()
	store.serialize(grid_key, doc)
	DebugLog.line("[svg2grid] %s -> %s replaced (%s)" % [key, grid_key, SvgGridPipeline.summary_line(result["report"])])
	for w in warnings:
		DebugLog.line("[svg2grid] warning: %s" % w)
	if grid_key == _ctx.asset_key:
		_saver.dirty = false  # the adopt's own flush must not write the replaced doc back
		adopt_requested.emit(store.materialize(grid_key), grid_key)
	dirtied.emit()
	refresh_filesystem()


## A file row dragged onto another category section. The drag carries no facing / variant-count choice,
## so a drop into Creature keeps whatever was stored, and leaving Creature clears both. A drop into
## Terrain keeps a stored tile_period, else the popup's default (Atlas Export skips a terrain asset
## without a period).
func on_category_drop(path: String, category: String) -> void:
	var facing := ""
	var variant_count := 0
	var tile_period := 0
	var terrain_family := ""
	if category == AssetClassNaming.RENDER_CATEGORY_CREATURE:
		var cur := _read_render_category(path)
		facing = String(cur["facing"])
		variant_count = int(cur["variant_count"])
	elif category == AssetClassNaming.RENDER_CATEGORY_TERRAIN:
		var cur := _read_render_category(path)
		tile_period = int(cur["tile_period"]) if int(cur["tile_period"]) > 0 else RenderCategoryPopup._DEFAULT_PERIOD
		terrain_family = String(cur["terrain_family"])
	apply_render_category(path, category, facing, variant_count, tile_period, terrain_family)


## Mutates the store directly (or the live doc), then flags dirty -- the debounced flush writes the WHOLE
## store, so an out-of-band edit to a non-active asset persists on the next tick. ONLY the open-asset
## branch takes an undo entry.
func apply_render_category(path: String, category: String, facing: String, variant_count: int = 0,
		tile_period: int = 0, terrain_family: String = "") -> void:
	if path == _ctx.asset_key:
		var open := _ctx.doc
		_ctx.record_change()
		open.render_category = category
		open.creature_facing = facing
		open.color_variant_count = variant_count
		open.tile_period = tile_period if category == AssetClassNaming.RENDER_CATEGORY_TERRAIN else open.tile_period
		open.terrain_family = terrain_family
	else:
		var doc := store.materialize(path)
		if doc == null:
			DebugLog.line("[fs] render category FAILED -- %s no longer exists" % path)
			return
		doc.render_category = category
		doc.creature_facing = facing
		doc.color_variant_count = variant_count
		if category == AssetClassNaming.RENDER_CATEGORY_TERRAIN:
			doc.tile_period = tile_period
		doc.terrain_family = terrain_family
		store.serialize(path, doc)
	dirtied.emit()
	DebugLog.line("[fs] render category -> %s: %s" % [path, category if not category.is_empty() else "(none)"])
	refresh_filesystem()  # section / badge repaint immediately


## `path`'s render_category / facing / variant_count / tile_period / terrain_family: the live doc if it
## is the open asset, else a throwaway materialize(). Empty fields if `path` no longer exists.
func _read_render_category(path: String) -> Dictionary:
	var doc: AssetDocument = _ctx.doc if path == _ctx.asset_key else store.materialize(path)
	if doc == null:
		return {"category": "", "facing": "", "variant_count": 0, "tile_period": 0, "terrain_family": ""}
	return {"category": doc.render_category, "facing": doc.creature_facing, "variant_count": doc.color_variant_count,
		"tile_period": doc.tile_period, "terrain_family": doc.terrain_family}


func _on_render_category_requested(path: String, at: Vector2) -> void:
	_editing_render_category_key = path
	var cur := _read_render_category(path)
	render_popup.edit(String(cur["category"]), String(cur["facing"]), int(cur["variant_count"]),
		int(cur["tile_period"]), String(cur["terrain_family"]), at)


func _on_render_category_committed(category: String, facing: String, variant_count: int,
		tile_period: int, terrain_family: String) -> void:
	var path := _editing_render_category_key
	_editing_render_category_key = ""
	if path.is_empty():
		return
	apply_render_category(path, category, facing, variant_count, tile_period, terrain_family)


## Writes the store after a bin-only change (purge / empty) and refreshes the bin's views.
func _persist_bin() -> void:
	_saver.mark_dirty()
	save_requested.emit()
	_filesystem.set_bin_count(store.bin.size())
	_refresh_bin()


func _refresh_bin() -> void:
	if bin_popup != null and bin_popup.visible:
		bin_popup.set_entries(store.bin)


static func _bin_ids(ids: Array[int]) -> String:
	if ids.is_empty():
		return "-"
	var parts: PackedStringArray = []
	for id in ids:
		parts.append("#%d" % id)
	return ",".join(parts)
