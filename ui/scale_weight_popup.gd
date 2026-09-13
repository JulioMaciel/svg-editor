class_name ScaleWeightPopup
extends PopupPanel
## Tiny single-slider popup for the toolbar's Scale button -- opened by right-clicking it (see
## ToolBar.scale_weight_menu_requested). Steps of 10%, 10%-100% range: the wheel weight `w`, applied
## per notch as ×(1+w) growing / ÷(1+w) shrinking (see .claude/docs/SCALE.md -- w=1.0
## reproduces the old Grid+/Grid- ×2/÷2 jump exactly). Same no-preview, no-undo shape as
## PreviewAlphaPopup: this edits an app-only Setting, not the document, so every slider tick both
## applies immediately AND is the final value -- Esc and click-outside both just close, keeping
## whatever was last set. Solid opaque background comes from ThemeProvider.make_theme()'s shared
## PopupPanel stylebox.

signal weight_changed(pct: int)

const MIN_PCT := 10
const STEP_PCT := 10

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


## Opens seeded with `start_pct` (10-100, rounded to the nearest 10% step), anchored near
## `anchor_global_rect` (the Scale button's global rect) -- same clamp-to-screen idiom as
## TileGridScalePopup.open_near.
func open_near(anchor_global_rect: Rect2, start_pct: int) -> void:
	var pct := roundi(clampi(start_pct, MIN_PCT, 100) / float(STEP_PCT)) * STEP_PCT
	_slider.set_value_no_signal(pct)
	_label.text = "%d%%" % pct
	var want := Vector2i(220, 48)
	var room := get_tree().root.size
	var size := Vector2i(mini(want.x, room.x), mini(want.y, room.y))
	var pos := Vector2i(anchor_global_rect.position) + Vector2i(int(anchor_global_rect.size.x) + 8, 0)
	pos.x = clampi(pos.x, 0, maxi(0, room.x - size.x))
	pos.y = clampi(pos.y, 0, maxi(0, room.y - size.y))
	popup(Rect2i(pos, size))


func _on_value_changed(v: float) -> void:
	_label.text = "%d%%" % int(v)
	weight_changed.emit(int(v))


func _on_window_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		hide()
