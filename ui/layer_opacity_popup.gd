class_name LayerOpacityPopup
extends PopupPanel
## Tiny single-slider popup for a layer's opacity (0-100%). Not a ColorEditPopup mode — that class
## is Color-contract-shaped throughout (every mode picks an RGBA value); opacity has no color.
## Live-drags via `opacity_previewed` (which touches no history), Enter/click-outside commits
## (`opacity_committed` — the shell rewinds the preview and lands the whole session as ONE undo
## step, see LayerRowsController.on_opacity_committed), Esc restores the value it opened with
## (`opacity_cancelled`). Note `opacity_committed` also fires on a PENDING hide, which is how the
## shell disarms an open popup during undo — see EditorShell._cancel_live_sessions.
## Solid opaque background comes from ThemeProvider.make_theme()'s shared PopupPanel stylebox.

signal opacity_previewed(v: float)
signal opacity_committed(v: float)
signal opacity_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _slider := HSlider.new()
var _label := Label.new()
var _result: int = PENDING


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"margin", 8)
	var row := HBoxContainer.new()
	_slider.min_value = 0
	_slider.max_value = 100
	_slider.step = 1
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.value_changed.connect(_on_value_changed)
	row.add_child(_slider)
	row.add_child(_label)
	box.add_child(row)
	add_child(box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the editor seeded with `start` (0.0-1.0), anchored at `at` (a global screen position) and
## clamped to the screen; `at` left at its sentinel default centers the popup instead.
func edit(start: float, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	_slider.set_value_no_signal(roundf(clampf(start, 0.0, 1.0) * 100.0))
	_label.text = "%d%%" % int(_slider.value)
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(220, 48)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func _on_value_changed(v: float) -> void:
	_label.text = "%d%%" % int(v)
	opacity_previewed.emit(v / 100.0)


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
		opacity_cancelled.emit()
	else:
		opacity_committed.emit(_slider.value / 100.0)  # CONFIRM (Enter) or PENDING (clicked outside)
