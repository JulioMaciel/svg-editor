class_name VariantsPanel
extends VBoxContainer
## Variants dock: lists a document's DocumentCanvas "parts" (e.g. a creature's facings, a furniture
## orientation, an equip part) as custom-drawn rows on the shared PanelRow idiom (hover/active
## painting, hover-only trash, double-click inline rename). A variant's name IS the export identity
## (see CanvasExporter.export_name) — renaming a row renames its packed-atlas variant name. Footer
## holds "+ Add Variant" and "Export All" (opens AtlasExportDialog, the one export path — see
## .claude/docs/PREVIEW_CRISP_EDGES.md). Pure view — it emits intent signals and the shell mutates
## the document, then calls refresh(). Modeled directly on
## LayersPanel/FileSystemPanel's row-list shape. ("Variant" is the user-facing term for what the
## domain model still calls DocumentCanvas — see CLAUDE.md "Multi-canvas assets".)
##
## Each row also carries a small tag-glyph hit-rect (see CLAUDE.md "Variant tags") — clicking it
## opens TagAssignPopup for that variant's DocumentCanvas.tags. The dot is always drawn (hollow when
## untagged, filled once tagged — same "always draw, vary the fill" idiom as PalettePanel's swatch)
## so the click target reads as an affordance even on an untagged row; when tagged, a compact
## "key:value, key:value" chip sits immediately left of it, with the full untruncated list still in
## the row's tooltip. Tags never fold into `_name`/rename (that would corrupt the variant's actual
## name). A pinned "File" row sits above the variant rows — same _Row control, no rename/delete —
## for the whole file's AssetDocument.tags: file-wide defaults every variant inherits unless it
## sets its own value for the same key.

signal add_requested
signal delete_requested(id: int)
signal select_requested(id: int)
signal rename_requested(id: int, new_name: String)
signal export_all_requested
signal tags_requested(id: int, at: Vector2)
signal file_tags_requested(at: Vector2)

var _list := VBoxContainer.new()
var _active_id := -1


func _ready() -> void:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override(&"separation", 1)
	scroll.add_child(_list)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override(&"separation", 2)
	var add_btn := Button.new()
	add_btn.text = "+  Add Variant"
	add_btn.focus_mode = Control.FOCUS_NONE
	add_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_btn.pressed.connect(func() -> void: add_requested.emit())
	footer.add_child(add_btn)
	var export_btn := Button.new()
	export_btn.text = "Export All"
	export_btn.focus_mode = Control.FOCUS_NONE
	export_btn.pressed.connect(func() -> void: export_all_requested.emit())
	footer.add_child(export_btn)
	add_child(footer)


## Rebuilds the list from `doc`, highlighting `active_id`. The file's own tags get a pinned row
## above the variant rows (see class doc).
func refresh(doc: AssetDocument, active_id: int) -> void:
	_active_id = active_id
	for child in _list.get_children():
		child.queue_free()
	_list.add_child(_make_file_row(doc.tags))
	for c in doc.canvases:
		_list.add_child(_make_row(c))


func _make_file_row(tags: Dictionary) -> _Row:
	var row := _Row.new()
	row.setup_file(tags)
	row.tag_pressed.connect(func(at: Vector2) -> void: file_tags_requested.emit(at))
	return row


func _make_row(c: DocumentCanvas) -> _Row:
	var row := _Row.new()
	row.setup(c.id, c.name if not c.name.is_empty() else "Variant %d" % (c.id + 1), c.id == _active_id, c.tags)
	row.pressed.connect(func() -> void: select_requested.emit(c.id))
	row.rename_committed.connect(func(t: String) -> void: rename_requested.emit(c.id, t))
	row.delete_pressed.connect(func() -> void: delete_requested.emit(c.id))
	row.tag_pressed.connect(func(at: Vector2) -> void: tags_requested.emit(c.id, at))
	return row


## One variant row: a simple frame glyph + name on top of the shared PanelRow idiom, plus a small
## tag-glyph hit-rect immediately left of the trash column.
class _Row extends PanelRow:
	signal pressed
	signal tag_pressed(at: Vector2)

	const TAG_ICON_W := 20.0
	const CHIP_MAX_W := 96.0
	const CHIP_PAD := 6.0
	const CHIP_GAP := 4.0
	const CHIP_FONT_SIZE := 10

	var canvas_id := -1
	var _tags: Dictionary = {}
	var _is_file := false


	func setup(id: int, variant_name: String, active: bool, tags: Dictionary) -> void:
		canvas_id = id
		_name = variant_name
		_is_active = active
		_tags = tags


	## The pinned "File" row — the whole file's AssetDocument.tags, not one variant's. No rename, no
	## delete: there's no underlying canvas to remove or rename here.
	func setup_file(tags: Dictionary) -> void:
		canvas_id = -1
		_name = "File"
		_is_active = false
		_tags = tags
		_is_file = true


	func _rename_enabled() -> bool:
		return not _is_file


	func _show_trash() -> bool:
		return not _is_file


	func _draw_content(mid_y: float) -> void:
		if not _is_file:
			var col := ThemeProvider.COLOR_TEXT
			var r := 6.0
			draw_rect(Rect2(8.0 - r * 0.9, mid_y - r * 0.7, r * 1.8, r * 1.4), col, false, 1.2)

		var dot_c := Vector2(size.x - TRASH_W - TRASH_MARGIN - TAG_ICON_W * 0.5, mid_y)
		if _tags.is_empty():
			draw_arc(dot_c, 3.5, 0.0, TAU, 12, ThemeProvider.COLOR_TEXT, 1.2)
			return
		tooltip_text = "%s\n%s" % [_name, _tag_summary()]
		draw_circle(dot_c, 3.5, ThemeProvider.COLOR_ACCENT)
		var font := get_theme_default_font()
		if font == null:
			return
		var w := _chip_width(font)
		var fit := _ellipsized(font, _tag_summary(), CHIP_MAX_W - CHIP_PAD * 2.0, CHIP_FONT_SIZE)
		var rect := Rect2(dot_c.x - TAG_ICON_W * 0.5 - CHIP_GAP - w, mid_y - 9.0, w, 18.0)
		draw_rect(rect, ThemeProvider.COLOR_KEYCAP_BG, true)
		draw_string(font, Vector2(rect.position.x + CHIP_PAD, mid_y + 4.0), fit,
			HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_FONT_SIZE, ThemeProvider.COLOR_KEYCAP_TEXT)


	func _tag_summary() -> String:
		if _tags.is_empty():
			return ""
		var parts := PackedStringArray()
		for key in _tags:
			parts.append("%s:%s" % [key, _tags[key]])
		return ", ".join(parts)


	## Measured+padded pixel width of the tag chip, capped at CHIP_MAX_W — 0.0 when untagged.
	func _chip_width(font: Font) -> float:
		if _tags.is_empty() or font == null:
			return 0.0
		var fit := _ellipsized(font, _tag_summary(), CHIP_MAX_W - CHIP_PAD * 2.0, CHIP_FONT_SIZE)
		return font.get_string_size(fit, HORIZONTAL_ALIGNMENT_LEFT, -1, CHIP_FONT_SIZE).x + CHIP_PAD * 2.0


	func _right_reserved_w() -> float:
		if _tags.is_empty():
			return TAG_ICON_W
		return TAG_ICON_W + CHIP_GAP + _chip_width(get_theme_default_font())


	func _tag_rect() -> Rect2:
		return Rect2(size.x - TRASH_W - TRASH_MARGIN - TAG_ICON_W, 0.0, TAG_ICON_W, size.y)


	func _pre_input(mb: InputEventMouseButton) -> bool:
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return false
		if _tag_rect().has_point(mb.position):
			tag_pressed.emit(get_screen_position() + mb.position)
			return true
		return false


	func _on_row_pressed() -> void:
		pressed.emit()
