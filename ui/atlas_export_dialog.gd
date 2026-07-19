class_name AtlasExportDialog
extends PopupPanel
## Selection dialog for Atlas Export: pick which .svgart files to bake, then hand the selection off
## to AtlasExportCoordinator. A flat file list, no persisted selection across sessions. Pure view +
## intent emitter — the coordinator owns the actual export.

signal export_requested(paths: PackedStringArray, page_size: int, target_dir: String)

class _FileEntry extends RefCounted:
	var path: String
	var check: CheckBox


var _entries: Dictionary[String, _FileEntry] = {}  # path -> entry, insertion order = display order

var _list := VBoxContainer.new()
var _page_size := SpinBox.new()
var _target_dir := LineEdit.new()
var _browse_dialog := FileDialog.new()
var _estimate_label := Label.new()


func _ready() -> void:
	wrap_controls = false
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 6)
	add_child(root)

	var title := Label.new()
	title.text = "Atlas Export"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	root.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.add_child(_list)
	root.add_child(scroll)

	root.add_child(_page_size_row())
	root.add_child(_target_dir_row())
	root.add_child(_estimate_label)

	var buttons := HBoxContainer.new()
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	buttons.add_child(spacer)
	var cancel := _btn("Cancel")
	cancel.pressed.connect(hide)
	buttons.add_child(cancel)
	var export_btn := _btn("Export")
	export_btn.pressed.connect(_on_export_pressed)
	buttons.add_child(export_btn)
	root.add_child(buttons)

	_browse_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_browse_dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	_browse_dialog.title = "Choose atlas output directory"
	_browse_dialog.use_native_dialog = false
	_browse_dialog.size = Vector2i(900, 600)
	_browse_dialog.dir_selected.connect(func(dir: String) -> void: _target_dir.text = dir)
	add_child(_browse_dialog)


## Opens the dialog: `root_dir` is the projects dir to enumerate; `page_size`/`target_dir` seed the
## footer (from Settings).
func open(root_dir: String, page_size: int, target_dir: String) -> void:
	_page_size.set_value_no_signal(page_size)
	_target_dir.text = target_dir
	_rebuild_file_list(root_dir)
	_update_estimate()
	var want := Vector2i(520, 560)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))


func _page_size_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	var lbl := Label.new()
	lbl.text = "Atlas page size"
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(lbl)
	_page_size.min_value = 256
	_page_size.max_value = 8192
	_page_size.step = 256
	_page_size.value_changed.connect(func(_v: float) -> void: _update_estimate())
	row.add_child(_page_size)
	return row


func _target_dir_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 8)
	var lbl := Label.new()
	lbl.text = "Output dir"
	row.add_child(lbl)
	_target_dir.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_target_dir)
	var browse := _btn("Browse")
	browse.pressed.connect(func() -> void:
		_browse_dialog.current_dir = _target_dir.text
		_browse_dialog.popup_centered())
	row.add_child(browse)
	return row


func _rebuild_file_list(root_dir: String) -> void:
	for c in _list.get_children():
		c.queue_free()
	_entries.clear()
	for path in ProjectBrowser.list_all_files(root_dir):
		_add_file_row(path, root_dir)


func _add_file_row(path: String, root_dir: String) -> void:
	var entry := _FileEntry.new()
	entry.path = path
	var check := CheckBox.new()
	check.text = path.trim_prefix(root_dir).trim_prefix("/")
	check.toggled.connect(func(_on2: bool) -> void: _update_estimate())
	entry.check = check
	_list.add_child(check)
	_entries[path] = entry


## Cheap size-only pack estimate (no baking) so the user knows roughly what they're about to run.
## Item size matches AtlasExportCoordinator's actual SDF/color bake size (ExportBounds.compute +
## GamePreviewRenderer.sdf_bake_dims), not tile_period * px_per_cell — that was the old flat
## CanvasBaker output's resolution, much larger than what's actually packed now.
func _update_estimate() -> void:
	var items: Array[AtlasPacker.Item] = []
	for path in _entries:
		var entry: _FileEntry = _entries[path]
		if not entry.check.button_pressed:
			continue
		var doc: AssetDocument = DocumentIO.open(path)
		if doc == null:
			continue
		var bounds := ExportBounds.compute(doc)
		var dims := GamePreviewRenderer.sdf_bake_dims(bounds.size.x, bounds.size.y)
		items.append(AtlasPacker.Item.new(path, int(dims["bake_w"]), int(dims["bake_h"])))
	if items.is_empty():
		_estimate_label.text = "No files selected"
		return
	var page_size := int(_page_size.value)
	var result := AtlasPacker.pack(items, page_size)
	var pages := 0
	for p in result.placements:
		pages = maxi(pages, p.page + 1)
	var text := "%d asset(s), ~%d page(s)" % [items.size(), pages]
	if not result.skipped.is_empty():
		text += " (%d too large for page size)" % result.skipped.size()
	_estimate_label.text = text


func _on_export_pressed() -> void:
	var selection := PackedStringArray()
	for path in _entries:
		var entry: _FileEntry = _entries[path]
		if entry.check.button_pressed:
			selection.append(path)
	if selection.is_empty():
		return
	export_requested.emit(selection, int(_page_size.value), _target_dir.text)
	hide()


func _btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b
