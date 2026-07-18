class_name AtlasExportDialog
extends PopupPanel
## Selection dialog for Atlas Export: pick which .svgart files, which canvases (variants) within
## each, and optional tag filters, then hand the selection off to AtlasExportCoordinator. Minimal-
## viable per this project's existing stance on variant/tag UI (see VariantsPanel/TagAssignPopup):
## a flat file list, lazy per-file load only on check (discarded again if unchecked), no persisted
## selection across sessions. Pure view + intent emitter — the coordinator owns the actual export.

signal export_requested(selection: Dictionary, page_size: int, target_dir: String)

class _FileEntry extends RefCounted:
	var path: String
	var doc: AssetDocument
	var file_check: CheckBox
	var variant_box: VBoxContainer
	var variant_checks: Dictionary[int, CheckBox] = {}  # canvas id -> its checkbox


var _schema: TagSchema
var _entries: Dictionary[String, _FileEntry] = {}  # path -> entry, insertion order = display order
var _filter_options: Dictionary[String, OptionButton] = {}  # schema key -> its filter dropdown

var _list := VBoxContainer.new()
var _filter_row := HBoxContainer.new()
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

	root.add_child(_filter_row)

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


## Opens the dialog: `root_dir` is the projects dir to enumerate; `schema` seeds the optional
## per-key tag filter row; `page_size`/`target_dir` seed the footer (from Settings).
func open(root_dir: String, schema: TagSchema, page_size: int, target_dir: String) -> void:
	_schema = schema
	_page_size.set_value_no_signal(page_size)
	_target_dir.text = target_dir
	_rebuild_filter_row()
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


func _rebuild_filter_row() -> void:
	for c in _filter_row.get_children():
		c.queue_free()
	_filter_options.clear()
	var keys := _schema.keys() if _schema != null else PackedStringArray()
	for key in keys:
		var opt := OptionButton.new()
		opt.add_item("(any %s)" % key)
		opt.set_item_metadata(0, "")
		for value in _schema.values_for(key):
			opt.add_item(value)
			opt.set_item_metadata(opt.item_count - 1, value)
		opt.item_selected.connect(func(_idx: int) -> void: _apply_filters())
		_filter_row.add_child(opt)
		_filter_options[key] = opt


func _rebuild_file_list(root_dir: String) -> void:
	for c in _list.get_children():
		c.queue_free()
	_entries.clear()
	for path in ProjectBrowser.list_all_files(root_dir):
		_add_file_row(path, root_dir)


func _add_file_row(path: String, root_dir: String) -> void:
	var entry := _FileEntry.new()
	entry.path = path
	var container := VBoxContainer.new()

	var check := CheckBox.new()
	check.text = path.trim_prefix(root_dir).trim_prefix("/")
	check.toggled.connect(func(on: bool) -> void: _on_file_toggled(entry, on))
	entry.file_check = check
	container.add_child(check)

	entry.variant_box = VBoxContainer.new()
	entry.variant_box.add_theme_constant_override(&"separation", 0)
	var indent := MarginContainer.new()
	indent.add_theme_constant_override(&"margin_left", 24)
	indent.add_child(entry.variant_box)
	container.add_child(indent)

	_list.add_child(container)
	_entries[path] = entry


func _on_file_toggled(entry: _FileEntry, on: bool) -> void:
	for c in entry.variant_box.get_children():
		c.queue_free()
	entry.variant_checks.clear()
	if not on:
		entry.doc = null
		_update_estimate()
		return
	entry.doc = DocumentIO.open(entry.path)
	if entry.doc == null:
		entry.file_check.button_pressed = false
		_update_estimate()
		return
	for canvas in entry.doc.canvases:
		var row := HBoxContainer.new()
		var vcheck := CheckBox.new()
		var summary := ", ".join(_tag_summary(canvas.tags))
		var label_text := CanvasExporter.export_name(entry.doc, canvas)
		if not summary.is_empty():
			label_text += "  (%s)" % summary
		vcheck.text = label_text
		vcheck.button_pressed = _matches_filters(canvas.tags)
		vcheck.toggled.connect(func(_on2: bool) -> void: _update_estimate())
		row.add_child(vcheck)
		entry.variant_box.add_child(row)
		entry.variant_checks[canvas.id] = vcheck
	_update_estimate()


func _tag_summary(tags: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for key in tags:
		out.append("%s: %s" % [key, tags[key]])
	return out


func _apply_filters() -> void:
	for entry in _entries.values():
		if entry.doc == null:
			continue
		for canvas in entry.doc.canvases:
			if entry.variant_checks.has(canvas.id):
				entry.variant_checks[canvas.id].button_pressed = _matches_filters(canvas.tags)
	_update_estimate()


func _matches_filters(tags: Dictionary) -> bool:
	for key in _filter_options:
		var opt: OptionButton = _filter_options[key]
		var wanted := String(opt.get_item_metadata(opt.selected))
		if wanted.is_empty():
			continue
		if String(tags.get(key, "")) != wanted:
			return false
	return true


## Cheap size-only pack estimate (no baking) so the user knows roughly what they're about to run.
## Item size matches AtlasExportCoordinator's actual SDF/color bake size
## (GamePreviewRenderer.sdf_bake_dims), not canvas_cells * px_per_cell — that was the old flat
## CanvasBaker output's resolution, much larger than what's actually packed now.
func _update_estimate() -> void:
	var items: Array[AtlasPacker.Item] = []
	var count := 0
	for path in _entries:
		var entry: _FileEntry = _entries[path]
		if entry.doc == null:
			continue
		for canvas in entry.doc.canvases:
			if entry.variant_checks.has(canvas.id) and entry.variant_checks[canvas.id].button_pressed:
				count += 1
				var side: int = GamePreviewRenderer.sdf_bake_dims(canvas.canvas_cells)["bake_cells"]
				items.append(AtlasPacker.Item.new("%s#%d" % [path, canvas.id], side, side))
	if count == 0:
		_estimate_label.text = "No variants selected"
		return
	var page_size := int(_page_size.value)
	var result := AtlasPacker.pack(items, page_size)
	var pages := 0
	for p in result.placements:
		pages = maxi(pages, p.page + 1)
	var text := "%d variant(s), ~%d page(s)" % [count, pages]
	if not result.skipped.is_empty():
		text += " (%d too large for page size)" % result.skipped.size()
	_estimate_label.text = text


func _on_export_pressed() -> void:
	var selection: Dictionary = {}
	for path in _entries:
		var entry: _FileEntry = _entries[path]
		if entry.doc == null:
			continue
		var ids := PackedInt32Array()
		for canvas_id in entry.variant_checks:
			if entry.variant_checks[canvas_id].button_pressed:
				ids.append(canvas_id)
		if not ids.is_empty():
			selection[path] = ids
	if selection.is_empty():
		return
	export_requested.emit(selection, int(_page_size.value), _target_dir.text)
	hide()


func _btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	return b
