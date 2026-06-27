class_name ReferencePanel
extends VBoxContainer
## Reference-image controls: show/hide, opacity, and clear. Disabled (greyed, no-op) while no
## image is loaded. Emits changes so the shell updates the active document's ReferenceImage —
## mirrors ColorPanel's shape (plain Controls, signals out, no document access in here).

signal reference_visibility_changed(on: bool)
signal opacity_changed(v: float)
signal clear_requested

var _show := CheckButton.new()
var _opacity := HSlider.new()
var _clear := Button.new()


func _ready() -> void:
	add_child(ThemeProvider.make_divider())
	add_child(ThemeProvider.make_header("Reference image"))

	_show.text = "Show reference"
	_show.toggled.connect(_on_toggled)
	add_child(_show)

	var ol := Label.new()
	ol.text = "Opacity"
	add_child(ol)
	_opacity.min_value = 0.0
	_opacity.max_value = 1.0
	_opacity.step = 0.05
	_opacity.value = ReferenceImage.DEFAULT_OPACITY
	_opacity.value_changed.connect(_on_opacity)
	add_child(_opacity)

	_clear.text = "Clear"
	_clear.pressed.connect(func() -> void: clear_requested.emit())
	add_child(_clear)

	set_state(false, ReferenceImage.DEFAULT_OPACITY, false)


## Reflects the active document's reference state without re-emitting signals.
func set_state(visible_on: bool, opacity: float, enabled: bool) -> void:
	_show.set_pressed_no_signal(visible_on)
	_opacity.set_value_no_signal(opacity)
	_show.disabled = not enabled
	_opacity.editable = enabled
	_clear.disabled = not enabled


func _on_toggled(on: bool) -> void:
	reference_visibility_changed.emit(on)


func _on_opacity(v: float) -> void:
	opacity_changed.emit(v)
