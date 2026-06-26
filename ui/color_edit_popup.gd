class_name ColorEditPopup
extends PopupPanel
## A color editor popup with live preview + explicit confirm/cancel, used to recolor the selection.
## Dragging the picker emits `color_previewed` (the caller live-applies it, no undo); clicking
## outside the popup or pressing Enter commits (`color_committed`); Esc cancels (`edit_cancelled`, the
## caller rolls back). Exactly one of committed/cancelled fires per `edit()` session.

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _picker := ColorPicker.new()
var _result: int = PENDING


func _ready() -> void:
	# Gotcha (carried from the IDE): a ColorPicker can stretch a wrap_controls window off-screen.
	# Keep wrap_controls off, host the picker in a ScrollContainer, and size the popup explicitly.
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_picker.edit_alpha = true
	_picker.color_changed.connect(_on_picker_changed)
	scroll.add_child(_picker)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the editor seeded with `start`, centered and clamped to the screen.
func edit(start: Color) -> void:
	_result = PENDING
	_picker.color = start
	var want := Vector2i(320, 470)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))


func current() -> Color:
	return _picker.color


func _on_picker_changed(c: Color) -> void:
	color_previewed.emit(c)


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
	if r == CANCEL:
		edit_cancelled.emit()
	else:
		color_committed.emit(_picker.color)  # CONFIRM (Enter) or PENDING (clicked outside)
