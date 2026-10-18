class_name ShortcutsSection
extends VBoxContainer
## Rebindable keyboard-shortcuts editor, embedded as the "Keyboard Shortcuts" DockSection content
## inside SettingsDialog. Lists every
## action (grouped by category) with its current key combos as clickable chips: click a chip to
## re-capture it, ✕ to remove (can go to zero — fully unbinds the action, mouse-only from then on),
## + to add an alias, Reset per row, Reset all at the bottom.
## Capture listens for the next non-modifier key (Esc cancels the capture, not the popup); a combo
## already in use is rejected with an inline warning. Only displays/validates against the live
## ShortcutMap and emits intents upward — the shell mutates, persists, refreshes the toolbar, then
## calls refresh() here. No ScrollContainer of its own — the owning popup scrolls the whole dialog,
## which is exactly why status text is a signal (status_changed) rather than an inline Label: with
## ~60 rows, a status line sitting inside this same scrolled content can end up scrolled off-screen
## the moment you click a chip near the top, making a successful capture-arm look like a dead click.
## The owning popup pins a single always-visible Label outside the scroll area instead.

signal rebind_requested(action: StringName, combos: PackedInt32Array)
signal reset_requested(action: StringName)
signal reset_all_requested
signal status_changed(text: String)

const HINT := "Click a key to rebind it · Esc cancels a capture"
const _MODIFIER_KEYS: Array[int] = [KEY_CTRL, KEY_SHIFT, KEY_ALT, KEY_META]

var _sm: ShortcutMap
var _rows: VBoxContainer
var _cap_action: StringName = &""
var _cap_index: int = -1  # -1 = add a new combo; else replace the combo at this index


func _ready() -> void:
	add_theme_constant_override(&"separation", 6)

	_rows = VBoxContainer.new()
	_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_child(_rows)

	var bottom := HBoxContainer.new()
	var reset_all := _btn("Reset all")
	reset_all.pressed.connect(func() -> void: reset_all_requested.emit())
	bottom.add_child(reset_all)
	add_child(bottom)


## Bind the live map this section reads/validates against (shell owns it).
func setup(shortcuts: ShortcutMap) -> void:
	_sm = shortcuts


## Rebuild every row from the current bindings (called after the shell applies a change, and when
## the owning popup opens).
func refresh() -> void:
	if _sm == null or _rows == null:
		return
	_set_status(HINT)
	for c in _rows.get_children():
		_rows.remove_child(c)
		c.queue_free()  # never free(): a row button's own pressed signal can be what called refresh()
	var last_cat := ""
	for action in ShortcutActions.order():
		var cat := ShortcutActions.category(action)
		if cat != last_cat:
			last_cat = cat
			_rows.add_child(_make_header(cat))
		_rows.add_child(_make_row(action))


## Called by the owning popup on popup_hide -- an in-progress capture shouldn't survive a close.
func cancel_capture() -> void:
	_cap_action = &""


## Forward window_input here from the owning popup. Returns true if the event was consumed (the
## caller should then set_input_as_handled(), e.g. so Esc doesn't also close the popup mid-capture).
func handle_key_input(event: InputEvent) -> bool:
	if _cap_action == &"":
		return false
	if not (event is InputEventKey):
		return false
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return false
	if k.keycode in _MODIFIER_KEYS:
		return true
	if k.keycode == KEY_ESCAPE:
		_cap_action = &""
		_set_status("Capture cancelled")
		return true
	var combo := k.get_keycode_with_modifiers()
	var owner: StringName = _sm.conflict(combo, _cap_action)
	if owner != &"":
		_cap_action = &""
		_set_status("“%s” already used by %s" % [OS.get_keycode_string(combo), ShortcutActions.label(owner)])
		return true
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
	return true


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
		var rm := _btn("✕")
		rm.tooltip_text = "Remove this key"
		rm.pressed.connect(_remove_combo.bind(action, combos[i]))
		chips.add_child(rm)
	if combos.is_empty():
		var unbound := Label.new()
		unbound.text = "Unbound — mouse only"
		unbound.add_theme_color_override(&"font_color", ThemeProvider.COLOR_KEYCAP_TEXT)
		chips.add_child(unbound)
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


func _set_status(text: String) -> void:
	status_changed.emit(text)


func _btn(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE  # so keys during capture never activate a focused button
	return b
