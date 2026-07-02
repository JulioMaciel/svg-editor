extends "res://tests/framework/node_test_case.gd"
## ColorPanel: open_picker() (driven by the GG shortcut) pops the swatch's built-in color picker;
## set_warning() shows/hides the marker-collision notice the shell drives. Stroke width lives in
## border styles now (see borders_panel_test.gd), not here. Flat/Gradient mode toggle and
## Linear/Radial kind toggle emit their own signals for the shell to apply to ToolContext.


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


func test_default_paint_mode_is_flat() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	assert_eq(panel.get_paint_mode(), PaintTool.PaintMode.FLAT)
	assert_false(panel._kind_row.visible)
	assert_false(panel._edit_gradient_btn.visible)


func test_gradient_mode_press_emits_and_reveals_gradient_controls() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	var got: Array[int] = []
	panel.paint_mode_changed.connect(func(m: int) -> void: got.append(m))
	panel._gradient_btn.button_pressed = true
	panel._gradient_btn.pressed.emit()
	assert_eq(got, [PaintTool.PaintMode.GRADIENT] as Array[int])
	assert_eq(panel.get_paint_mode(), PaintTool.PaintMode.GRADIENT)
	assert_true(panel._kind_row.visible)
	assert_true(panel._edit_gradient_btn.visible)
	assert_false(panel._btn.visible)


func test_kind_press_emits_gradient_type_changed() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	var got: Array[int] = []
	panel.gradient_type_changed.connect(func(k: int) -> void: got.append(k))
	panel._radial_btn.button_pressed = true
	panel._radial_btn.pressed.emit()
	assert_eq(got, [FaceGradient.Kind.RADIAL] as Array[int])


func test_edit_gradient_button_emits_request() -> void:
	var panel := ColorPanel.new()
	_mount(panel)
	var requested := [false]
	panel.edit_gradient_requested.connect(func() -> void: requested[0] = true)
	panel._edit_gradient_btn.pressed.emit()
	assert_true(requested[0])
