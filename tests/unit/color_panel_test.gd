extends "res://tests/framework/node_test_case.gd"
## ColorPanel: open_picker() (driven by the GG shortcut) pops the swatch's built-in color picker.


func test_open_picker_shows_popup() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	var popup := panel._btn.get_popup()
	assert_not_null(popup)
	assert_false(popup.visible)
	panel.open_picker()
	assert_true(popup.visible)


func test_set_defaults_seeds_without_emitting() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	var emitted := false
	panel.color_changed.connect(func(_c: Color) -> void: emitted = true)
	panel.width_changed.connect(func(_w: int) -> void: emitted = true)
	panel.set_defaults(Color(0.1, 0.2, 0.3, 1.0), 7)
	assert_false(emitted)
	assert_eq(panel.get_color(), Color(0.1, 0.2, 0.3, 1.0))
	assert_eq(panel.get_width(), 7)
