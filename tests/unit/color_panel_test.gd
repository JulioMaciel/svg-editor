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
