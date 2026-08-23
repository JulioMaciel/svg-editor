class_name InstanceTransformPopup
extends PopupPanel
## Live offset/flip editor for a Component Instance root (ComponentOps.set_instance_offset/
## set_instance_flip, see .claude/docs/COMPONENTS.md) -- two integer SpinBoxes (X/Y offset, grid
## cells) + a horizontal-flip CheckButton. Live-previews on every change (no undo -- the caller
## re-syncs the instance and redraws via ToolContext.emit_live_change(), same idea as
## RecolorSession.preview()); Enter/click-outside commits (`committed` -- the caller collapses the
## whole edit into one undo step), Esc restores the values it opened with (`cancelled`). Same
## PENDING/CONFIRM/CANCEL "outside-click commits" convention as LayerOpacityPopup -- offset/flip is
## a live, already-visible canvas change by the time you'd click away, same as opacity.

signal transform_previewed(offset: Vector2i, flip_h: bool)
signal committed
signal cancelled

enum { PENDING, CONFIRM, CANCEL }

var _x_spin := SpinBox.new()
var _y_spin := SpinBox.new()
var _flip_check := CheckButton.new()
var _result: int = PENDING


func _ready() -> void:
	var panel_style := ThemeProvider.make_theme().get_stylebox("panel", "PopupPanel").duplicate() as StyleBoxFlat
	panel_style.border_color = ThemeProvider.COLOR_ISLAND_BORDER
	panel_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", panel_style)

	wrap_controls = false
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"separation", 8)
	box.add_theme_constant_override(&"margin", 8)

	var title := Label.new()
	title.text = "Instance Transform"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	box.add_child(title)

	var offset_row := HBoxContainer.new()
	offset_row.add_theme_constant_override(&"separation", 6)
	box.add_child(offset_row)
	var x_label := Label.new()
	x_label.text = "X"
	offset_row.add_child(x_label)
	_x_spin.min_value = -4096
	_x_spin.max_value = 4096
	_x_spin.step = 1
	_x_spin.custom_minimum_size = Vector2(72.0, 0.0)
	_x_spin.value_changed.connect(func(_v: float) -> void: _preview())
	offset_row.add_child(_x_spin)
	var y_label := Label.new()
	y_label.text = "Y"
	offset_row.add_child(y_label)
	_y_spin.min_value = -4096
	_y_spin.max_value = 4096
	_y_spin.step = 1
	_y_spin.custom_minimum_size = Vector2(72.0, 0.0)
	_y_spin.value_changed.connect(func(_v: float) -> void: _preview())
	offset_row.add_child(_y_spin)

	_flip_check.text = "Flip Horizontal"
	_flip_check.focus_mode = Control.FOCUS_NONE
	_flip_check.toggled.connect(func(_on: bool) -> void: _preview())
	box.add_child(_flip_check)

	add_child(box)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


## Opens the editor seeded with the instance's current offset/flip, anchored at `at` (a global
## screen position, clamped to the screen); `at` left at its sentinel default centers the popup.
func edit(offset: Vector2i, flip_h: bool, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	_x_spin.set_value_no_signal(offset.x)
	_y_spin.set_value_no_signal(offset.y)
	_flip_check.set_pressed_no_signal(flip_h)
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(220, 120)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func _preview() -> void:
	transform_previewed.emit(Vector2i(int(_x_spin.value), int(_y_spin.value)), _flip_check.button_pressed)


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
		cancelled.emit()
	else:
		committed.emit()  # CONFIRM (Enter) or PENDING (clicked outside) both commit, mirrors LayerOpacityPopup
