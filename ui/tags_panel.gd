class_name TagsPanel
extends VBoxContainer
## Game-wide tag-vocabulary list (see CLAUDE.md "Variant tags") — one row per TagSchema key,
## mirrors BordersPanel/PalettePanel's row-list shape, but with no "active" concept (nothing is
## "painted with" a tag). Row click opens the value editor (TagKeyEditPopup); double-click renames
## the key inline via the shared PanelRow idiom (rename lives on the row, not in the popup — a key's
## values are the popup's whole job); hover-trash deletes the key (cascades into every open
## document's variants via AssetDocument.strip_tag_key). Footer "+ New tag key" creates a blank key
## straight into the schema and opens it for value-editing. Each row also shows up to 3 of its
## allowed values as small badges (+ a "+N" overflow badge), or a dim "no values" placeholder when
## empty — the full list is still in the row's tooltip on hover.

signal key_edit_requested(key: String)
signal key_delete_requested(key: String)
signal key_rename_requested(old_key: String, new_key: String)
signal new_key_requested

var _list := VBoxContainer.new()


func _ready() -> void:
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	add_child(_list)

	var new_btn := Button.new()
	new_btn.text = "+  New tag key"
	new_btn.focus_mode = Control.FOCUS_NONE
	new_btn.pressed.connect(func() -> void: new_key_requested.emit())
	add_child(new_btn)


## Rebuilds the key list from `schema` (call after any add/remove/rename/value edit).
func refresh(schema: TagSchema) -> void:
	for c in _list.get_children():
		c.queue_free()
	for key in schema.keys():
		var row := _Row.new(key, schema.values_for(key))
		row.edit_pressed.connect(func() -> void: key_edit_requested.emit(key))
		row.delete_pressed.connect(func() -> void: key_delete_requested.emit(key))
		row.rename_committed.connect(func(new_name: String) -> void: key_rename_requested.emit(key, new_name))
		_list.add_child(row)


## One tag-key row: the key name on the shared PanelRow idiom (hover/active painting, hover-only
## trash, inline rename), plus small value badges — no swatch/preview like Palette/Borders rows,
## since a tag key has no visual color/stroke to preview; badges are the closest equivalent.
class _Row extends PanelRow:
	signal edit_pressed

	const BADGE_PAD := 5.0
	const BADGE_GAP := 3.0
	const BADGE_FONT_SIZE := 10
	const BADGE_MAX_SHOWN := 3
	const NO_VALUES_LABEL := "no values"

	var _values := PackedStringArray()


	func _init(key: String, values: PackedStringArray) -> void:
		super()
		_name = key
		_values = values


	func _draw_content(mid_y: float) -> void:
		tooltip_text = "%s: %s" % [_name, ", ".join(_values)] if not _values.is_empty() else _name
		var font := get_theme_default_font()
		if font == null:
			return
		var labels := _badge_labels()
		var right := size.x - TRASH_W - TRASH_MARGIN
		for i in range(labels.size() - 1, -1, -1):
			var label := labels[i]
			var w := _badge_width(font, label)
			var rect := Rect2(right - w, mid_y - 9.0, w, 18.0)
			draw_rect(rect, ThemeProvider.COLOR_KEYCAP_BG, true)
			draw_string(font, Vector2(rect.position.x + BADGE_PAD, mid_y + 4.0), label,
				HORIZONTAL_ALIGNMENT_LEFT, -1, BADGE_FONT_SIZE, ThemeProvider.COLOR_KEYCAP_TEXT)
			right -= w + BADGE_GAP


	## Up to BADGE_MAX_SHOWN values + a "+N" overflow badge, or a single dim placeholder if
	## `_values` is empty.
	func _badge_labels() -> PackedStringArray:
		if _values.is_empty():
			return PackedStringArray([NO_VALUES_LABEL])
		var shown := PackedStringArray()
		var n := mini(_values.size(), BADGE_MAX_SHOWN)
		for i in range(n):
			shown.append(_values[i])
		if _values.size() > BADGE_MAX_SHOWN:
			shown.append("+%d" % (_values.size() - BADGE_MAX_SHOWN))
		return shown


	func _badge_width(font: Font, label: String) -> float:
		return font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, BADGE_FONT_SIZE).x + BADGE_PAD * 2.0


	func _right_reserved_w() -> float:
		var font := get_theme_default_font()
		if font == null:
			return 0.0
		var labels := _badge_labels()
		var w := 0.0
		for i in range(labels.size()):
			w += _badge_width(font, labels[i])
			if i > 0:
				w += BADGE_GAP
		return w


	func _on_row_pressed() -> void:
		edit_pressed.emit()
