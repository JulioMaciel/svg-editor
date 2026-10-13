class_name FocusSubtractTab
extends FocusTab
## Focus Bench's Subtract tab: one picked CUTTER is cut out of the other shapes of the step (flush, exact), or -- with Z -- each
## shape cuts the ones behind it (`ShapeSubtract.plan` / `plan_z`). Specks smaller than the minimum area are dropped.

var _z := CheckBox.new()
var _min_area := SpinBox.new()


func _init() -> void:
	super(FocusOps.Tab.SUBTRACT, true, "Pick cutter")
	var box := VBoxContainer.new()
	box.add_theme_constant_override(&"separation", 3)
	_z.text = "Subtract Z (each shape cuts the ones behind it)"
	_z.tooltip_text = "Trims hidden overdraw: no cutter to pick, every shape in front cuts the ones behind"
	_z.add_theme_font_size_override(&"font_size", 11)
	_z.toggled.connect(func(on: bool) -> void: _on_z(on, true))
	box.add_child(_z)
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", 6)
	row.add_child(_dim_label("Drop specks under"))
	_min_area.min_value = 0.0
	_min_area.max_value = 50.0
	_min_area.step = 0.01
	_min_area.suffix = "cells²"
	_min_area.value_changed.connect(func(_v: float) -> void: params_changed.emit())
	row.add_child(_min_area)
	box.add_child(row)
	add_section("Subtract", box, 300.0)
	reset_knobs()


func z_mode() -> bool:
	return _z.button_pressed


func fill_request(req: Dictionary) -> void:
	req["z"] = _z.button_pressed
	req["min_area"] = _min_area.value


func reset_knobs() -> void:
	_z.set_pressed_no_signal(false)
	_min_area.set_value_no_signal(0.0)
	_on_z(false, false)


func z_check() -> CheckBox:
	return _z


func _on_z(on: bool, emit: bool) -> void:
	if _pick_btn != null:
		_pick_btn.disabled = on
	if emit:
		params_changed.emit()
