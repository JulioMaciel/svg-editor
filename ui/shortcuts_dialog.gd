class_name ShortcutsDialog
extends PopupPanel
## Modal editor for rebindable keyboard shortcuts. Lists every action (grouped by category) with its
## current key combos as clickable chips: click a chip to re-capture it, ✕ to remove (kept ≥1), + to
## add an alias, Reset per row, Reset all at the bottom. Capture listens for the next non-modifier
## key (Esc cancels the capture, not the dialog); a combo already in use is rejected with an inline
## warning. The dialog only displays/validates against the live ShortcutMap and emits intents upward —
## the shell mutates, persists, refreshes the toolbar, then calls refresh() here.

signal rebind_requested(action: StringName, combos: PackedInt32Array)
signal reset_requested(action: StringName)
signal reset_all_requested

const _MODIFIER_KEYS: Array[int] = [KEY_CTRL, KEY_SHIFT, KEY_ALT, KEY_META]

var _sm: ShortcutMap
var _rows: VBoxContainer
var _status: Label
var _cap_action: StringName = &""
var _cap_index: int = -1  # -1 = add a new combo; else replace the combo at this index


func _ready() -> void:
	wrap_controls = false
	var root := VBoxContainer.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override(&"separation", 6)
	add_child(root)

	var title := Label.new()
	title.text = "Keyboard Shortcuts"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	root.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_rows)

	_status = Label.new()
	_status.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
	root.add_child(_status)

	var bottom := HBoxContainer.new()
	var reset_all := _btn("Reset all")
	reset_all.pressed.connect(func() -> void: reset_all_requested.emit())
	bottom.add_child(reset_all)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var close := _btn("Close")
	close.pressed.connect(hide)
	bottom.add_child(close)
	root.add_child(bottom)

	window_input.connect(_on_window_input)
	popup_hide.connect(func() -> void: _cap_action = &"")


## Bind the live map this dialog reads/validates against (shell owns it).
func setup(shortcuts: ShortcutMap) -> void:
	_sm = shortcuts


func open() -> void:
	_cap_action = &""
	_set_status("Click a key to rebind it · Esc cancels a capture")
	refresh()
	var want := Vector2i(540, 620)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))


## Rebuild every row from the current bindings (called after the shell applies a change).
func refresh() -> void:
	if _sm == null or _rows == null:
		return
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.free()
	var last_cat := ""
	for action in ShortcutActions.order():
		var cat := ShortcutActions.category(action)
		if cat != last_cat:
			last_cat = cat
			_rows.add_child(_make_header(cat))
		_rows.add_child(_make_row(action))


func _make_header(text: String) -> Label:
	var h := Label.new()
	h.text = text.to_upper()
	h.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
	return h


func _make_row(action: StringName) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 4)
	var name_lbl := Label.new()
	name_lbl.text = ShortcutActions.label(action)
	name_lbl.custom_minimum_size = Vector2(190.0, 0.0)
	row.add_child(name_lbl)

	var chips := HBoxContainer.new()
	chips.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var combos := _sm.combos_for(action)
	for i in combos.size():
		var chip := _btn(OS.get_keycode_string(combos[i]))
		chip.tooltip_text = "Click to rebind"
		chip.pressed.connect(_start_capture.bind(action, i))
		chips.add_child(chip)
		if combos.size() > 1:
			var rm := _btn("✕")
			rm.tooltip_text = "Remove this key"
			rm.pressed.connect(_remove_combo.bind(action, combos[i]))
			chips.add_child(rm)
	var add := _btn("+")
	add.tooltip_text = "Add another key"
	add.pressed.connect(_start_capture.bind(action, -1))
	chips.add_child(add)
	row.add_child(chips)

	var reset := _btn("Reset")
	reset.pressed.connect(func() -> void: reset_requested.emit(action))
	row.add_child(reset)
	return row


func _start_capture(action: StringName, index: int) -> void:
	_cap_action = action
	_cap_index = index
	var verb := "new key" if index == -1 else "key"
	_set_status("Press a %s for “%s” … (Esc cancels)" % [verb, ShortcutActions.label(action)])


func _remove_combo(action: StringName, combo: int) -> void:
	var combos := _sm.combos_for(action).duplicate()
	var i := combos.find(combo)
	if i != -1:
		combos.remove_at(i)
	rebind_requested.emit(action, combos)


# Capture the next key while a chip/+ is armed. Esc cancels; pure modifiers are ignored; a combo
# already bound elsewhere is rejected with an inline warning.
func _on_window_input(event: InputEvent) -> void:
	if _cap_action == &"":
		return
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	get_viewport().set_input_as_handled()  # don't let Esc close the dialog mid-capture
	if k.keycode in _MODIFIER_KEYS:
		return
	if k.keycode == KEY_ESCAPE:
		_cap_action = &""
		_set_status("Capture cancelled")
		return
	var combo := k.get_keycode_with_modifiers()
	var owner: StringName = _sm.conflict(combo, _cap_action)
	if owner != &"":
		_cap_action = &""
		_set_status("“%s” already used by %s" % [OS.get_keycode_string(combo), ShortcutActions.label(owner)])
		return
	var combos := _sm.combos_for(_cap_action).duplicate()
	if _cap_index == -1:
		if not combos.has(combo):
			combos.append(combo)
	else:
		combos[_cap_index] = combo
	var act := _cap_action
	_cap_action = &""
	_set_status("")
	rebind_requested.emit(act, combos)


func _set_status(text: String) -> void:
	if _status != null:
		_status.text = text


func _btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE  # so keys during capture never activate a focused button
	return b
