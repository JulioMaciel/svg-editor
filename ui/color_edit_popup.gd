class_name ColorEditPopup
extends PopupPanel
## A color editor popup with live preview + explicit confirm/cancel, used to recolor the selection
## (`edit`), edit a named border style's color/width/hand-drawn look (`edit_border`), or edit a
## gradient-filled face's stop list/kind (`edit_gradient`). Dragging the picker emits
## `color_previewed` (plain/border mode) or `gradient_stop_previewed` (gradient mode, for whichever
## stop is currently selected); dragging the width spinbox emits `width_previewed`; dragging the
## roughness/bowing sliders or the passes spinbox emits `sketch_previewed` (the caller live-applies
## all of these, no undo); clicking outside the popup or pressing Enter commits — `edit()` sessions
## emit `color_committed`, `edit_border()` sessions emit `border_committed`, `edit_gradient()`
## sessions emit `gradient_committed` instead; Esc cancels (`edit_cancelled` / `border_cancelled` /
## `gradient_cancelled`, the caller rolls back). Exactly one committed/cancelled signal fires per
## session, matching the mode it was opened in.

signal color_previewed(c: Color)
signal color_committed(c: Color)
signal edit_cancelled
signal width_previewed(w: int)
signal sketch_previewed(roughness: float, bowing: float, passes: int)
signal border_committed(name: String, c: Color, w: int, roughness: float, bowing: float, passes: int)
signal border_cancelled
signal gradient_stop_previewed(kind: int, stops: Array[FaceGradient.Stop])
signal gradient_committed(kind: int, stops: Array[FaceGradient.Stop])
signal gradient_cancelled

enum { PENDING, CONFIRM, CANCEL }

var _picker := ColorPicker.new()
var _name := LineEdit.new()
var _width := SpinBox.new()
var _width_row: Control
var _roughness := HSlider.new()
var _bowing := HSlider.new()
var _passes := SpinBox.new()
var _sketch_box: Control
var _gradient_box: Control
var _kind_option := OptionButton.new()
var _stop_rows_box := VBoxContainer.new()
var _add_stop_btn := Button.new()
var _gradient_scratch: FaceGradient
var _active_stop_idx := 0
var _result: int = PENDING
var _border_mode := false
var _gradient_mode := false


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
	var gradient_box := VBoxContainer.new()
	_kind_option.add_item("Linear")   # index 0 == FaceGradient.Kind.LINEAR
	_kind_option.add_item("Radial")   # index 1 == FaceGradient.Kind.RADIAL
	_kind_option.item_selected.connect(_on_kind_selected)
	gradient_box.add_child(_kind_option)
	gradient_box.add_child(_stop_rows_box)
	_add_stop_btn.text = "Add stop"
	_add_stop_btn.pressed.connect(_on_add_stop_pressed)
	gradient_box.add_child(_add_stop_btn)
	gradient_box.visible = false
	box.add_child(gradient_box)
	_gradient_box = gradient_box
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


## Opens the editor seeded with `start`, centered and clamped to the screen — plain fill/stroke
## color recolor (no width/name/gradient fields).
func edit(start: Color) -> void:
	_border_mode = false
	_gradient_mode = false
	_name.visible = false
	_width_row.visible = false
	_sketch_box.visible = false
	_gradient_box.visible = false
	_result = PENDING
	_picker.color = start
	_popup_sized()


## Opens the editor in border-style mode: name/width fields and the hand-drawn roughness/bowing/
## passes controls shown alongside the color picker.
func edit_border(start_name: String, start_color: Color, start_width: int,
		start_roughness: float, start_bowing: float, start_passes: int) -> void:
	_border_mode = true
	_gradient_mode = false
	_name.visible = true
	_width_row.visible = true
	_sketch_box.visible = true
	_gradient_box.visible = false
	_result = PENDING
	_name.text = start_name
	_picker.color = start_color
	_width.set_value_no_signal(start_width)
	_roughness.set_value_no_signal(start_roughness)
	_bowing.set_value_no_signal(start_bowing)
	_passes.set_value_no_signal(start_passes)
	_popup_sized()


## Opens the editor in gradient mode: a Linear/Radial kind dropdown and an editable stop list
## (offset slider + color swatch + delete per row, clicking a row binds its color to the shared
## picker below). Geometry (the axis handles) is edited on-canvas, not here.
func edit_gradient(kind: int, stops: Array[FaceGradient.Stop]) -> void:
	_border_mode = false
	_gradient_mode = true
	_name.visible = false
	_width_row.visible = false
	_sketch_box.visible = false
	_gradient_box.visible = true
	_result = PENDING
	_gradient_scratch = FaceGradient.new()
	_gradient_scratch.kind = kind
	_gradient_scratch.stops = _clone_stops(stops)
	_kind_option.select(kind)
	_active_stop_idx = 0
	if not _gradient_scratch.stops.is_empty():
		_picker.color = _gradient_scratch.stops[0].color
	_rebuild_stop_rows()
	_popup_sized()


func _popup_sized() -> void:
	var want := Vector2i(320, 560)
	var room := get_tree().root.size
	popup_centered(Vector2i(mini(want.x, room.x), mini(want.y, room.y)))


func current() -> Color:
	return _picker.color


func _rebuild_stop_rows() -> void:
	for child in _stop_rows_box.get_children():
		child.queue_free()
	for i in _gradient_scratch.stops.size():
		var s: FaceGradient.Stop = _gradient_scratch.stops[i]
		var row := HBoxContainer.new()
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(20, 20)
		swatch.color = s.color
		var select_btn := Button.new()
		select_btn.text = "Stop %d" % i
		select_btn.pressed.connect(_on_stop_selected.bind(i))
		var offset_slider := HSlider.new()
		offset_slider.min_value = 0.0
		offset_slider.max_value = 1.0
		offset_slider.step = 0.01
		offset_slider.value = s.offset
		offset_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		offset_slider.value_changed.connect(_on_stop_offset_changed.bind(i))
		var remove_btn := Button.new()
		remove_btn.text = "x"
		remove_btn.pressed.connect(_on_stop_removed.bind(i))
		row.add_child(swatch)
		row.add_child(select_btn)
		row.add_child(offset_slider)
		row.add_child(remove_btn)
		_stop_rows_box.add_child(row)


func _on_stop_selected(i: int) -> void:
	_active_stop_idx = i
	_picker.color = _gradient_scratch.stops[i].color


func _on_stop_offset_changed(value: float, i: int) -> void:
	var s := _gradient_scratch.stops[i]
	_gradient_scratch.set_stop(i, value, s.color)
	_active_stop_idx = _gradient_scratch.stops.find(s)
	_rebuild_stop_rows()
	gradient_stop_previewed.emit(_gradient_scratch.kind, _clone_stops(_gradient_scratch.stops))


func _on_stop_removed(i: int) -> void:
	_gradient_scratch.remove_stop(i)  # no-op below 2 stops
	_active_stop_idx = clampi(_active_stop_idx, 0, _gradient_scratch.stops.size() - 1)
	_rebuild_stop_rows()
	gradient_stop_previewed.emit(_gradient_scratch.kind, _clone_stops(_gradient_scratch.stops))


func _on_add_stop_pressed() -> void:
	_active_stop_idx = _gradient_scratch.add_stop(0.5, _picker.color)
	_rebuild_stop_rows()
	gradient_stop_previewed.emit(_gradient_scratch.kind, _clone_stops(_gradient_scratch.stops))


func _on_kind_selected(idx: int) -> void:
	_gradient_scratch.kind = idx
	gradient_stop_previewed.emit(_gradient_scratch.kind, _clone_stops(_gradient_scratch.stops))


static func _clone_stops(stops: Array[FaceGradient.Stop]) -> Array[FaceGradient.Stop]:
	var out: Array[FaceGradient.Stop] = []
	for s in stops:
		out.append(s.clone())
	return out


func _on_picker_changed(c: Color) -> void:
	if _gradient_mode:
		var s := _gradient_scratch.stops[_active_stop_idx]
		_gradient_scratch.set_stop(_active_stop_idx, s.offset, c)
		_rebuild_stop_rows()
		gradient_stop_previewed.emit(_gradient_scratch.kind, _clone_stops(_gradient_scratch.stops))
		return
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
	if _gradient_mode:
		if r == CANCEL:
			gradient_cancelled.emit()
		else:
			gradient_committed.emit(_gradient_scratch.kind, _clone_stops(_gradient_scratch.stops))
		return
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
