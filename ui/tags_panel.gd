class_name TagsPanel
extends VBoxContainer
## Game-wide tag-vocabulary list (see CLAUDE.md "Variant tags") — one row per TagSchema key,
## mirrors BordersPanel/PalettePanel's row-list shape, but with no "active" concept (nothing is
## "painted with" a tag). Row click opens the value editor (TagKeyEditPopup); double-click renames
## the key inline via the shared PanelRow idiom (rename lives on the row, not in the popup — a key's
## values are the popup's whole job); hover-trash deletes the key (cascades into every open
## document's variants via AssetDocument.strip_tag_key). Footer "+ New tag key" creates a blank key
## straight into the schema and opens it for value-editing.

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
## trash, inline rename). No swatch/preview like Palette/Borders rows — a tag key has nothing
## visual to preview — so the row's own hover tooltip carries its allowed values instead.
class _Row extends PanelRow:
	signal edit_pressed

	var _values := PackedStringArray()


	func _init(key: String, values: PackedStringArray) -> void:
		super()
		_name = key
		_values = values


	func _draw_content(_mid_y: float) -> void:
		tooltip_text = "%s: %s" % [_name, ", ".join(_values)] if not _values.is_empty() else _name


	func _on_row_pressed() -> void:
		edit_pressed.emit()
