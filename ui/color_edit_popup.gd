class_name ColorEditPopup
extends PopupPanel
## A color editor popup with live preview + explicit confirm/cancel, used to recolor the selection
## (`edit`) or to edit a named border style's color/width (`edit_border`). Dragging the picker
## emits `color_previewed`/dragging the width spinbox emits `width_previewed` (the caller
## live-applies them, no undo); clicking outside the popup or pressing Enter commits — `edit()`
## sessions emit `color_committed`, `edit_border()` sessions emit `border_committed` instead; Esc
## cancels (`edit_cancelled` / `border_cancelled`, the caller rolls back). Exactly one
## committed/cancelled signal fires per session, matching the mode it was opened in.

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled
signal width_previewed(w: int)
signal border_committed(name: String, c: Color, w: int)
signal border_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _picker := ColorPicker.new()
var _name := LineEdit.new()
var _width := SpinBox.new()
var _width_row: Control
var _result: int = PENDING
var _border_mode := false


func _ready() -> void:
	# Gotcha (carried from the IDE): a ColorPicker can stretch a wrap_controls window off-screen.
	# Keep wrap_controls off, host the contents in a ScrollContainer, and size the popup explicitly.
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name.placeholder_text = "Style name"
	_name.visible = false
	box.add_child(_name)
	var width_row := HBoxContainer.new()
	var width_label := Label.new()
	width_label.text = "Width (px)"
	_width.min_value = 1
	_width.max_value = 32
	_width.value_changed.connect(_on_width_changed)
	width_row.add_child(width_label)
	width_row.add_child(_width)
	width_row.visible = false
	box.add_child(width_row)
	_picker.edit_alpha = true
	_picker.color_changed.connect(_on_picker_changed)
	box.add_child(_picker)
	scroll.add_child(box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)
	_width_row = width_row


## Opens the editor seeded with `start`, centered and clamped to the screen — plain fill/stroke
## color recolor (no width/name fields).
func edit(start: Color) -> void:
	_border_mode = false
	_name.visible = false
	_width_row.visible = false
	_result = PENDING
	_picker.color = start
	_popup_sized()


## Opens the editor in border-style mode: name + width fields shown alongside the color picker.
func edit_border(start_name: String, start_color: Color, start_width: int) -> void:
	_border_mode = true
	_name.visible = true
	_width_row.visible = true
	_result = PENDING
	_name.text = start_name
	_picker.color = start_color
	_width.set_value_no_signal(start_width)
	_popup_sized()


func _popup_sized() -> void:
	var want := Vector2i(320, 470)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))


func current() -> Color:
	return _picker.color


func _on_picker_changed(c: Color) -> void:
	color_previewed.emit(c)


func _on_width_changed(w: float) -> void:
	width_previewed.emit(int(w))


# Esc cancels (rollback), Enter confirms. Click-outside is handled by _on_hide (PENDING -> commit).
func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_ESCAPE:
		_result = CANCEL
		hide()
	elif k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER:
		_result = CONFIRM
		hide()


func _on_hide() -> void:
	var r := _result
	_result = PENDING
	if _border_mode:
		if r == CANCEL:
			border_cancelled.emit()
		else:
			border_committed.emit(_name.text, _picker.color, int(_width.value))
	elif r == CANCEL:
		edit_cancelled.emit()
	else:
		color_committed.emit(_picker.color)  # CONFIRM (Enter) or PENDING (clicked outside)
