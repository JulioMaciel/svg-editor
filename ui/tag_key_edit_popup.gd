class_name TagKeyEditPopup
extends PopupPanel
## Value editor for one TagSchema key: add/remove/rename its allowed values (renaming the key
## itself happens via TagsPanel's own row rename — inline PanelRow idiom, not this popup). Every
## edit is live against the (game-wide) schema — no Save/Cancel, same philosophy as
## TextureGraphEditor's live recipe edits, since there's no draggable preview value here to roll
## back. Solid opaque background comes from ThemeProvider.make_theme()'s shared PopupPanel
## stylebox. Value rename: double-click a value's label swaps it for a LineEdit in place, seeded
## with the current text — Enter/blur commits (empty/unchanged is a no-op), Escape cancels back to
## the label. Mirrors PanelRow.begin_rename's contract even though these rows are plain
## HBoxContainers, not PanelRow itself (a value row has no trash-glyph/hover-bg chrome to share).

signal value_add_requested(value: String)
signal value_delete_requested(value: String)
signal value_rename_requested(old_value: String, new_value: String)

var _key := ""
var _title_label := Label.new()
var _values_box := VBoxContainer.new()
var _new_edit := LineEdit.new()


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"margin", 8)
	box.add_child(_title_label)
	box.add_child(_values_box)
	_new_edit.placeholder_text = "New value…"
	_new_edit.text_submitted.connect(_on_new_value_submitted)
	box.add_child(_new_edit)
	add_child(box)


## Opens the editor for `key`'s values, anchored at `at` (a global screen position) and clamped to
## the screen; `at` left at its sentinel default centers the popup instead.
func edit(key: String, values: PackedStringArray, at: Vector2 = Vector2(-1, -1)) -> void:
	_key = key
	_title_label.text = key
	refresh_values(values)
	_popup_sized(at)


## Rebuilds the value list — called on open and after every add/remove so the popup always shows
## the schema's current state for this key.
func refresh_values(values: PackedStringArray) -> void:
	for c in _values_box.get_children():
		c.queue_free()
	for value in values:
		var row := HBoxContainer.new()
		var lbl := Label.new()
		lbl.text = value
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.mouse_filter = Control.MOUSE_FILTER_STOP
		lbl.gui_input.connect(_on_value_label_input.bind(lbl, row, value))
		row.add_child(lbl)
		var del := Button.new()
		del.text = "x"
		del.focus_mode = Control.FOCUS_NONE
		del.pressed.connect(func() -> void: value_delete_requested.emit(value))
		row.add_child(del)
		_values_box.add_child(row)


func _on_value_label_input(event: InputEvent, lbl: Label, row: HBoxContainer, value: String) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and mb.double_click:
			_begin_value_rename(lbl, row, value)


func _begin_value_rename(lbl: Label, row: HBoxContainer, old_value: String) -> void:
	lbl.visible = false
	var edit := LineEdit.new()
	edit.text = old_value
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var cancelled := false
	var done := false
	var end_rename := func(t: String) -> void:
		if done or not is_instance_valid(edit):
			return
		done = true
		var trimmed := t.strip_edges()
		if not cancelled and not trimmed.is_empty() and trimmed != old_value:
			value_rename_requested.emit(old_value, trimmed)  # success rebuilds the whole list via refresh_values
		else:
			edit.queue_free()
			if is_instance_valid(lbl):  # sibling may already be torn down if this fires during a cascading free
				lbl.visible = true
	edit.text_submitted.connect(func(t: String) -> void: end_rename.call(t))
	edit.focus_exited.connect(func() -> void: end_rename.call(edit.text))
	edit.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventKey:
			var k := e as InputEventKey
			if k.pressed and k.keycode == KEY_ESCAPE:
				cancelled = true
				edit.release_focus())
	row.add_child(edit)
	row.move_child(edit, 0)
	edit.grab_focus()
	edit.select_all()


func _on_new_value_submitted(t: String) -> void:
	var trimmed := t.strip_edges()
	if not trimmed.is_empty():
		value_add_requested.emit(trimmed)
		_new_edit.text = ""


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(220, 64 + _values_box.get_child_count() * 28)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))
