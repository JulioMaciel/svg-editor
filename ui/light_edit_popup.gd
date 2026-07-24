class_name LightEditPopup
extends PopupPanel
## A light's full-property editor popup with live preview + explicit confirm/cancel — code-shaped
## like ColorEditPopup (a ColorPicker + labeled rows built in _ready(), Enter/Esc/click-outside
## commit/cancel via the same window-input idiom) but its own file/signals: a light's fields are
## structurally unrelated to ColorEditPopup's two existing modes, and CLAUDE.md's own Standing
## decision rules against reintroducing shared-popup signal demuxing via sentinel fields for exactly
## this situation. Doc-agnostic like every other popup here — `edit()` only reads `doc` to populate
## the target-layer dropdown, never mutates it; LightEditSession owns the actual snapshot/apply.
##
## Every signal carries the full field set as one Dictionary (name/color/intensity/shadow_weight/
## enabled/inner_radius/outer_radius/target_layer/direction) rather than ColorEditPopup's one-typed-
## signal-per-field style — that granularity exists there because different sessions (recolor vs.
## border vs. gradient stop) care about different subsets; this popup has exactly one consumer
## (LightEditSession applying the whole set to one LightData), so one aggregate shape is simpler.

signal previewed(values: Dictionary)
signal committed(values: Dictionary)
signal cancelled

enum { PENDING, CONFIRM, CANCEL }

var _name := LineEdit.new()
var _enabled := CheckBox.new()
var _picker := ColorPicker.new()
var _intensity := SpinBox.new()
var _shadow_weight := HSlider.new()
var _radius_box := VBoxContainer.new()
var _inner_radius := SpinBox.new()
var _outer_radius := SpinBox.new()
var _target_layer_row := HBoxContainer.new()
var _target_layer := OptionButton.new()
var _direction_row := HBoxContainer.new()
var _direction := SpinBox.new()
var _result: int = PENDING


func _ready() -> void:
	wrap_controls = false
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_name.placeholder_text = "Light name"
	_name.text_changed.connect(func(_t: String) -> void: _emit_preview())
	box.add_child(_name)

	_enabled.text = "Enabled"
	_enabled.focus_mode = Control.FOCUS_NONE
	_enabled.toggled.connect(func(_on: bool) -> void: _emit_preview())
	box.add_child(_enabled)

	_intensity.min_value = 0.0
	_intensity.max_value = 3.0
	_intensity.step = 0.05
	_intensity.value_changed.connect(func(_v: float) -> void: _emit_preview())
	box.add_child(_labeled_row("Intensity", _intensity))

	_shadow_weight.min_value = 0.0
	_shadow_weight.max_value = 1.0
	_shadow_weight.step = 0.01
	_shadow_weight.value_changed.connect(func(_v: float) -> void: _emit_preview())
	box.add_child(_labeled_row("Shadow weight", _shadow_weight))

	_inner_radius.min_value = 0.0
	_inner_radius.max_value = 500.0
	_inner_radius.step = 0.1
	_inner_radius.value_changed.connect(_on_inner_radius_changed)
	_radius_box.add_child(_labeled_row("Inner radius", _inner_radius))
	_outer_radius.min_value = 0.0  # matches _inner_radius's own min_value -- a nonzero floor here
		# (e.g. 0.01) would offset Range's step-snap grid off whole numbers (it snaps relative to
		# min_value), so a seeded 4.0 would silently round-trip as 4.01
	_outer_radius.max_value = 500.0
	_outer_radius.step = 0.1
	_outer_radius.value_changed.connect(_on_outer_radius_changed)
	_radius_box.add_child(_labeled_row("Outer radius", _outer_radius))
	box.add_child(_radius_box)

	var target_layer_label := Label.new()
	target_layer_label.text = "Target layer"
	_target_layer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_target_layer.item_selected.connect(func(_i: int) -> void: _emit_preview())
	_target_layer_row.add_child(target_layer_label)
	_target_layer_row.add_child(_target_layer)
	box.add_child(_target_layer_row)

	_direction.min_value = -180.0
	_direction.max_value = 180.0
	_direction.step = 1.0
	_direction.suffix = "°"
	_direction.value_changed.connect(func(_v: float) -> void: _emit_preview())
	_direction_row.add_child(_labeled_row("Direction", _direction))
	box.add_child(_direction_row)

	_picker.edit_alpha = false  # a light's tint is RGB-only
	_picker.color_changed.connect(func(_c: Color) -> void: _emit_preview())
	box.add_child(_picker)

	scroll.add_child(box)
	add_child(scroll)
	popup_hide.connect(_on_hide)
	window_input.connect(_on_window_input)


func _labeled_row(text: String, control: Control) -> Control:
	var row := HBoxContainer.new()
	var label := Label.new()
	label.text = text
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	row.add_child(control)
	return row


## Opens the editor seeded from `light` (POINT-only rows — radii/target-layer — or SUN-only —
## direction — shown per `light.kind`; the other kind's fields stay populated but hidden, harmless
## per LightData's own "kind-irrelevant fields always present but unused" tolerance), `doc` read only
## to populate the target-layer dropdown, anchored at `at` (a global screen position) and clamped to
## the screen; `at` left at its sentinel default centers the popup instead.
func edit(light: LightData, doc: AssetDocument, at: Vector2 = Vector2(-1, -1)) -> void:
	_result = PENDING
	_name.text = light.name
	_enabled.set_pressed_no_signal(light.enabled)
	_picker.color = light.color
	_intensity.set_value_no_signal(light.intensity)
	_shadow_weight.set_value_no_signal(light.shadow_weight)
	_inner_radius.set_value_no_signal(light.inner_radius)
	_outer_radius.set_value_no_signal(light.outer_radius)
	_direction.set_value_no_signal(rad_to_deg(light.direction))
	var is_point := light.kind == LightData.Kind.POINT
	_radius_box.visible = is_point
	_target_layer_row.visible = is_point
	_direction_row.visible = not is_point
	if is_point:
		_populate_target_layer(doc, light.target_layer)
	_popup_sized(at)


## add_item's own `id` param treats -1 as "auto-assign the next index" rather than literally -1
## (Godot's documented convenience default), which would silently collide with -1's real meaning
## here ("whole document") -- set_item_id() afterward has no such special-casing.
func _populate_target_layer(doc: AssetDocument, current: int) -> void:
	_target_layer.clear()
	_target_layer.add_item("Whole document")
	_target_layer.set_item_id(0, -1)
	var idx := 1
	for lid in doc.layers.order():
		var lyr := doc.layers.get_layer(lid)
		if lyr != null:
			_target_layer.add_item(lyr.name)
			_target_layer.set_item_id(idx, lid)
			idx += 1
	for i in _target_layer.item_count:
		if _target_layer.get_item_id(i) == current:
			_target_layer.select(i)
			return
	_target_layer.select(0)  # target_layer no longer exists (deleted layer) -- fall back to whole-doc


func _popup_sized(at: Vector2) -> void:
	var want := Vector2i(300, 520)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	if at.x < 0.0 and at.y < 0.0:
		popup_centered(size)
		return
	var pos := Vector2i(at) + Vector2i(16, 16)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func _on_inner_radius_changed(v: float) -> void:
	if v > _outer_radius.value:
		_outer_radius.set_value_no_signal(v)
	_emit_preview()


func _on_outer_radius_changed(v: float) -> void:
	if v < _inner_radius.value:
		_inner_radius.set_value_no_signal(v)
	_emit_preview()


func _current_values() -> Dictionary:
	return {
		"name": _name.text,
		"color": _picker.color,
		"intensity": _intensity.value,
		"shadow_weight": _shadow_weight.value,
		"enabled": _enabled.button_pressed,
		"inner_radius": _inner_radius.value,
		"outer_radius": _outer_radius.value,
		"target_layer": _target_layer.get_selected_id(),
		"direction": deg_to_rad(_direction.value),
	}


func _emit_preview() -> void:
	previewed.emit(_current_values())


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
		cancelled.emit()
	else:
		committed.emit(_current_values())  # CONFIRM (Enter) or PENDING (clicked outside)
