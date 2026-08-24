class_name PreviewAlphaPopup
extends PopupPanel
## Tiny single-slider popup for the Layers panel's app-only per-row preview alpha -- opened by
## right-clicking a layer or shape row's eye icon (see LayersPanel.layer_preview_alpha_requested/
## shape_preview_alpha_requested). Steps of 20%, floor of 20% (this control never fully hides an
## element -- use the eye toggle itself for that). Unlike LayerOpacityPopup (which edits a real,
## persisted, exported LayerData.opacity and needs Enter/Esc/click-outside to mean CONFIRM/CANCEL/
## commit against that model value) this has no model value and no undo: every slider tick both
## applies immediately AND is the final value, so there's nothing to preview-vs-commit or restore.
## Esc and click-outside both just close the popup, keeping whatever was last set. Solid opaque
## background comes from ThemeProvider.make_theme()'s shared PopupPanel stylebox.

signal alpha_changed(v: float)

const MIN_PCT := 20
const STEP_PCT := 20

var _slider := HSlider.new()
var _label := Label.new()


func _ready() -> void:
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override(&"margin", 8)
	var row := HBoxContainer.new()
	_slider.min_value = MIN_PCT
	_slider.max_value = 100
	_slider.step = STEP_PCT
	_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slider.value_changed.connect(_on_value_changed)
	row.add_child(_slider)
	row.add_child(_label)
	box.add_child(row)
	add_child(box)
	window_input.connect(_on_window_input)


## Opens the editor seeded with `start` (0.2-1.0, rounded to the nearest 20% step), anchored at
## `at` (a global screen position) and clamped to the screen; `at` left at its sentinel default
## centers the popup instead.
func edit(start: float, at: Vector2 = Vector2(-1, -1)) -> void:
	var pct := roundf(clampf(start, 0.2, 1.0) * 100.0 / STEP_PCT) * STEP_PCT
	_slider.set_value_no_signal(pct)
	_label.text = "%d%%" % int(pct)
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
	alpha_changed.emit(v / 100.0)


func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		hide()
