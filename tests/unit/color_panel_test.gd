extends "res://tests/framework/node_test_case.gd"
## ColorPanel: open_picker() (driven by the GG shortcut) pops the swatch's built-in color picker;
## set_warning() shows/hides the marker-collision notice the shell drives. Stroke width lives in
## border styles now (see borders_panel_test.gd), not here. Which brush is active (flat vs.
## gradient) is the Paint/Gradient toolbar buttons' job now, not this dock -- the Linear/Radial
## kind toggle just emits its own signal for the shell to apply to ToolContext.gradient.kind.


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
	panel.set_defaults(Color(0.1, 0.2, 0.3, 1.0))
	assert_false(emitted)
	assert_eq(panel.get_color(), Color(0.1, 0.2, 0.3, 1.0))


func test_set_warning_shows_and_hides_label() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	panel.set_warning("Matches texture “Grass Patch”.")
	assert_true(panel._warning.visible)
	assert_eq(panel._warning.text, "Matches texture “Grass Patch”.")
	panel.set_warning("")
	assert_false(panel._warning.visible)


func test_kind_press_emits_gradient_type_changed() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	var got: Array[int] = []
	panel.gradient_type_changed.connect(func(k: int) -> void: got.append(k))
	panel._radial_btn.button_pressed = true
	panel._radial_btn.pressed.emit()
	assert_eq(got, [FaceGradient.Kind.RADIAL] as Array[int])
