class_name ColorPanel
extends VBoxContainer
## Current paint (fill) color, or — Gradient brush — the current gradient kind + a button to edit
## its stops. The paint tool reads whichever is active (`ctx.paint_mode`) and recolors/paints the
## fill of what you click. Emits changes so the shell updates the ToolContext. Stroke width is no
## longer set here — see ui/borders_panel.gd: border styles (color + width) are managed and applied
## from the Borders dock instead.

signal color_changed(c: Color)
signal paint_mode_changed(mode: int)
signal gradient_type_changed(kind: int)
signal edit_gradient_requested

var _btn := ColorPickerButton.new()
var _warning := Label.new()
var _mode_group := ButtonGroup.new()
var _flat_btn := Button.new()
var _gradient_btn := Button.new()
var _kind_row: Control
var _kind_group := ButtonGroup.new()
var _linear_btn := Button.new()
var _radial_btn := Button.new()
var _edit_gradient_btn := Button.new()


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Paint color"))

	var mode_row := HBoxContainer.new()
	_flat_btn.text = "Flat"
	_flat_btn.toggle_mode = true
	_flat_btn.button_pressed = true
	_flat_btn.button_group = _mode_group
	_flat_btn.pressed.connect(_on_mode_pressed.bind(PaintTool.PaintMode.FLAT))
	_gradient_btn.text = "Gradient"
	_gradient_btn.toggle_mode = true
	_gradient_btn.button_group = _mode_group
	_gradient_btn.pressed.connect(_on_mode_pressed.bind(PaintTool.PaintMode.GRADIENT))
	mode_row.add_child(_flat_btn)
	mode_row.add_child(_gradient_btn)
	add_child(mode_row)

	_btn.custom_minimum_size = Vector2(0, 30)
	_btn.color = SettingsKeys.DEFAULT_PAINT_COLOR
	_btn.edit_alpha = true
	_btn.color_changed.connect(_on_color)
	add_child(_btn)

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
	kind_row.visible = false
	add_child(kind_row)
	_kind_row = kind_row

	_edit_gradient_btn.text = "Edit gradient…"
	_edit_gradient_btn.visible = false
	_edit_gradient_btn.pressed.connect(func() -> void: edit_gradient_requested.emit())
	add_child(_edit_gradient_btn)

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


## Which brush is active: PaintTool.PaintMode.FLAT or .GRADIENT.
func get_paint_mode() -> int:
	return PaintTool.PaintMode.GRADIENT if _gradient_btn.button_pressed else PaintTool.PaintMode.FLAT


## Shows/hides a warning under the swatch (e.g. the current color collides with a registered
## texture marker, so painting with it would render textured instead of flat). Empty text hides it.
func set_warning(text: String) -> void:
	_warning.text = text
	_warning.visible = text != ""


func _on_color(c: Color) -> void:
	color_changed.emit(c)


func _on_mode_pressed(mode: int) -> void:
	_btn.visible = mode == PaintTool.PaintMode.FLAT
	_kind_row.visible = mode == PaintTool.PaintMode.GRADIENT
	_edit_gradient_btn.visible = mode == PaintTool.PaintMode.GRADIENT
	paint_mode_changed.emit(mode)


func _on_kind_pressed(kind: int) -> void:
	gradient_type_changed.emit(kind)
