class_name ColorPanel
extends VBoxContainer
## Current paint color + stroke width. The pen/face tools read the color for new strokes/fills; the
## paint tool recolors what you click. Emits changes so the shell updates the ToolContext.

signal color_changed(c: Color)
signal width_changed(w: int)

var _btn := ColorPickerButton.new()
var _width := SpinBox.new()
var _warning := Label.new()


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Paint color"))
	_btn.custom_minimum_size = Vector2(0, 30)
	_btn.color = SettingsKeys.DEFAULT_PAINT_COLOR
	_btn.edit_alpha = true
	_btn.color_changed.connect(_on_color)
	add_child(_btn)

	_warning.add_theme_color_override(&"font_color", Color(1.0, 0.4, 0.4))
	_warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_warning.visible = false
	add_child(_warning)

	var wl := Label.new()
	wl.text = "Stroke width (px)"
	add_child(wl)
	_width.min_value = 1
	_width.max_value = 32
	_width.value = 2
	_width.value_changed.connect(_on_width)
	add_child(_width)


## Seeds the swatch/width without emitting (shell calls this once at startup, from Settings).
func set_defaults(c: Color, w: int) -> void:
	_btn.color_changed.disconnect(_on_color)
	_btn.color = c
	_btn.color_changed.connect(_on_color)
	_width.value_changed.disconnect(_on_width)
	_width.value = w
	_width.value_changed.connect(_on_width)


## Pops the color picker open (used by the GG keyboard shortcut). The swatch is a ColorPickerButton;
## we show its built-in popup centered rather than requiring a click on the swatch.
func open_picker() -> void:
	var popup := _btn.get_popup()
	if popup != null:
		popup.popup_centered()


func get_color() -> Color:
	return _btn.color


func get_width() -> int:
	return int(_width.value)


## Shows/hides a warning under the swatch (e.g. the current color collides with a registered
## texture marker, so painting with it would render textured instead of flat). Empty text hides it.
func set_warning(text: String) -> void:
	_warning.text = text
	_warning.visible = text != ""


func _on_color(c: Color) -> void:
	color_changed.emit(c)


func _on_width(v: float) -> void:
	width_changed.emit(int(v))
