class_name ColorEditPopup
extends PopupPanel
## A color editor popup with live preview + explicit confirm/cancel, used to recolor the selection
## (`edit`), edit a named border style's color/width/hand-drawn look (`edit_border`), or edit a
## single gradient stop's color (`edit`, reused as-is — the shell seeds it with that stop's color
## and routes the result to a GradientEditSession instead of RecolorSession; see PaintTool's
## on-canvas stop editing, which owns add/remove/move — this popup only ever picks one RGBA color).
## Dragging the picker emits `color_previewed`; dragging the width spinbox emits `width_previewed`;
## dragging the roughness/bowing sliders or the passes spinbox emits `sketch_previewed` (the caller
## live-applies all of these, no undo); clicking outside the popup or pressing Enter commits —
## `edit()` sessions emit `color_committed`, `edit_border()` sessions emit `border_committed`
## instead; Esc cancels (`edit_cancelled` / `border_cancelled`, the caller rolls back). Exactly one
## committed/cancelled signal fires per session, matching the mode it was opened in.

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled
signal width_previewed(w: int)
signal sketch_previewed(roughness: float, bowing: float, passes: int)
signal border_committed(name: String, c: Color, w: int, roughness: float, bowing: float, passes: int)
signal border_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _picker := ColorPicker.new()
var _name := LineEdit.new()
var _width := SpinBox.new()
var _width_row: Control
var _roughness := HSlider.new()
var _bowing := HSlider.new()
var _passes := SpinBox.new()
var _sketch_box: Control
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
	var sketch_box := VBoxContainer.new()
	_roughness.min_value = 0.0
	_roughness.max_value = 2.0
	_roughness.step = 0.05
	_roughness.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_labeled_row("Roughness", _roughness))
	_bowing.min_value = 0.0
	_bowing.max_value = 2.0
	_bowing.step = 0.05
	_bowing.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_labeled_row("Bowing", _bowing))
	_passes.min_value = 1
	_passes.max_value = 3
	_passes.value_changed.connect(_on_sketch_changed)
	sketch_box.add_child(_labeled_row("Passes", _passes))
	sketch_box.visible = false
	box.add_child(sketch_box)
	_sketch_box = sketch_box
	_picker.edit_alpha = true
	_picker.color_changed.connect(_on_picker_changed)
	box.add_child(_picker)
	scroll.add_child(box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)
	_width_row = width_row


func _labeled_row(text: String, control: Control) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(control)
	return row


## Opens the editor seeded with `start`, anchored at `at` (a global screen position — the
## middle-click/stop-click that triggered this) and clamped to the screen; `at` left at its
## sentinel default centers the popup instead. Plain fill/stroke color recolor (no width/name
## fields). Also reused to edit a single gradient stop's color.
func edit(start: Color, at: Vector2 = Vector2(-1, -1)) -> void:
	_border_mode = false
	_name.visible = false
	_width_row.visible = false
	_sketch_box.visible = false
	_result = PENDING
	_picker.color = start
	_popup_sized(at)


## Opens the editor in border-style mode: name/width fields and the hand-drawn roughness/bowing/
## passes controls shown alongside the color picker. `at` — see edit().
func edit_border(start_name: String, start_color: Color, start_width: int,
		start_roughness: float, start_bowing: float, start_passes: int,
		at: Vector2 = Vector2(-1, -1)) -> void:
	_border_mode = true
	_name.visible = true
	_width_row.visible = true
	_sketch_box.visible = true
	_result = PENDING
	_name.text = start_name
	_picker.color = start_color
	_width.set_value_no_signal(start_width)
	_roughness.set_value_no_signal(start_roughness)
	_bowing.set_value_no_signal(start_bowing)
	_passes.set_value_no_signal(start_passes)
	_popup_sized(at)


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(320, 560)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func current() -> Color:
	return _picker.color


func _on_picker_changed(c: Color) -> void:
	color_previewed.emit(c)


func _on_width_changed(w: float) -> void:
	width_previewed.emit(int(w))


func _on_sketch_changed(_v: float) -> void:
	sketch_previewed.emit(_roughness.value, _bowing.value, int(_passes.value))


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
			border_committed.emit(_name.text, _picker.color, int(_width.value),
				_roughness.value, _bowing.value, int(_passes.value))
	elif r == CANCEL:
		edit_cancelled.emit()
	else:
		color_committed.emit(_picker.color)  # CONFIRM (Enter) or PENDING (clicked outside)
