class_name ColorPanel
extends VBoxContainer
## Current paint (fill) color. The pen/face tools read it for new fills; the paint tool recolors
## the fill of what you click. Emits changes so the shell updates the ToolContext. Stroke width is
## no longer set here — see ui/borders_panel.gd: border styles (color + width) are managed and
## applied from the Borders dock instead.

signal color_changed(c: Color)

var _btn := ColorPickerButton.new()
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


## Seeds the swatch without emitting (shell calls this once at startup, from Settings).
func set_defaults(c: Color) -> void:
	_btn.color_changed.disconnect(_on_color)
	_btn.color = c
	_btn.color_changed.connect(_on_color)


## Pops the color picker open (used by the GG keyboard shortcut). The swatch is a ColorPickerButton;
## we show its built-in popup centered rather than requiring a click on the swatch.
func open_picker() -> void:
	var popup := _btn.get_popup()
	if popup != null:
		popup.popup_centered()


func get_color() -> Color:
	return _btn.color


## Shows/hides a warning under the swatch (e.g. the current color collides with a registered
## texture marker, so painting with it would render textured instead of flat). Empty text hides it.
func set_warning(text: String) -> void:
	_warning.text = text
	_warning.visible = text != ""


func _on_color(c: Color) -> void:
	color_changed.emit(c)
