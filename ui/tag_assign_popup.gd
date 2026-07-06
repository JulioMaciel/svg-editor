class_name TagAssignPopup
extends PopupPanel
## Lightweight per-variant tag-assignment popup, opened from a VariantsPanel row's tag glyph: one
## OptionButton per TagSchema key, pre-selected to that DocumentCanvas's current value (or
## "(none)"). Read-only over the schema — no add/remove key/value here, that's TagsPanel/
## TagKeyEditPopup's job (see CLAUDE.md "Variant tags"). Every dropdown change commits immediately —
## picking from a fixed enumeration needs no drag-preview/commit/cancel machinery, unlike
## ColorEditPopup/LayerOpacityPopup. Solid opaque background comes from ThemeProvider
## .make_theme()'s shared PopupPanel stylebox.

signal value_assigned(key: String, value: String)  # value == "" means "(none)" was picked

const NONE_LABEL := "(none)"

var _list := VBoxContainer.new()


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"margin", 8)
	box.add_child(_list)
	add_child(box)


## Opens the assign popup for `current_tags` (a DocumentCanvas's tags dict) against `schema`,
## anchored at `at` (a global screen position) and clamped to the screen; `at` left at its sentinel
## default centers the popup instead.
func edit(schema: TagSchema, current_tags: Dictionary, at: Vector2 = Vector2(-1, -1)) -> void:
	for c in _list.get_children():
		c.queue_free()
	var keys := schema.keys()
	if keys.is_empty():
		var lbl := Label.new()
		lbl.text = "No tag keys defined yet — add one in the Tags panel."
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD
		_list.add_child(lbl)
	else:
		for key in keys:
			_list.add_child(_make_row(key, schema.values_for(key), String(current_tags.get(key, ""))))
	_popup_sized(at, keys.size())


func _make_row(key: String, values: PackedStringArray, current: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	var name_lbl := Label.new()
	name_lbl.text = key
	name_lbl.custom_minimum_size = Vector2(80.0, 0.0)
	row.add_child(name_lbl)

	var opt := OptionButton.new()
	opt.add_item(NONE_LABEL)
	opt.set_item_metadata(0, "")
	var selected_idx := 0
	for value in values:
		opt.add_item(value)
		var idx := opt.item_count - 1
		opt.set_item_metadata(idx, value)
		if value == current:
			selected_idx = idx
	opt.select(selected_idx)
	opt.item_selected.connect(func(_idx: int) -> void:
		value_assigned.emit(key, String(opt.get_item_metadata(opt.selected))))
	opt.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(opt)
	return row


func _popup_sized(at: Vector2, row_count: int) -> void:
	var want := Vector2i(240, 32 + maxi(1, row_count) * 32)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))
