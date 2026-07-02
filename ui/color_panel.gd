class_name ColorPanel
extends VBoxContainer
## Current flat paint (fill) color, plus which gradient kind (Linear/Radial) the dedicated Gradient
## toolbar tool paints next. Which brush is active (flat vs. gradient) is now the Paint/Gradient
## toolbar buttons' job (ToolController.Id.PAINT/GRADIENT), not this dock — both rows here stay
## visible regardless of the active tool. A gradient's stops (add/remove/move/recolor) are edited
## directly on-canvas by PaintTool, not here. Stroke width is no longer set here either — see
## ui/borders_panel.gd: border styles (color + width) are managed and applied from the Borders
## dock instead.

signal color_changed(c: Color)
signal gradient_type_changed(kind: int)

var _btn := ColorPickerButton.new()
var _warning := Label.new()
var _kind_group := ButtonGroup.new()
var _linear_btn := Button.new()
var _radial_btn := Button.new()


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Paint color"))

	_btn.custom_minimum_size = Vector2(0, 30)
	_btn.color = SettingsKeys.DEFAULT_PAINT_COLOR
	_btn.edit_alpha = true
	_btn.color_changed.connect(_on_color)
	add_child(_btn)

	add_child(ThemeProvider.make_header("Gradient kind"))
	var kind_row := HBoxContainer.new()
	_linear_btn.text = "Linear"
	_linear_btn.toggle_mode = true
	_linear_btn.button_pressed = true
	_linear_btn.button_group = _kind_group
	_linear_btn.pressed.connect(_on_kind_pressed.bind(FaceGradient.Kind.LINEAR))
	_radial_btn.text = "Radial"
	_radial_btn.toggle_mode = true
	_radial_btn.button_group = _kind_group
	_radial_btn.pressed.connect(_on_kind_pressed.bind(FaceGradient.Kind.RADIAL))
	kind_row.add_child(_linear_btn)
	kind_row.add_child(_radial_btn)
	add_child(kind_row)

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


func _on_kind_pressed(kind: int) -> void:
	gradient_type_changed.emit(kind)
