extends "res://tests/framework/node_test_case.gd"
## ToolBar: the docked left tool column wiring — one button per Btn, exactly one active at a time, and a
## press emits action_selected(btn). Glyph drawing is visual and verified by running the EXE.


func test_has_one_button_per_action() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._buttons.size(), 19)
	for btn in [ToolBar.Btn.ADD_SQUARE, ToolBar.Btn.ADD_TRIANGLE, ToolBar.Btn.ADD_DIAMOND,
			ToolBar.Btn.ADD_HEXAGON, ToolBar.Btn.ADD_OCTAGON, ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE,
			ToolBar.Btn.FACE, ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.PAINT,
			ToolBar.Btn.GRADIENT_LINEAR, ToolBar.Btn.GRADIENT_RADIAL, ToolBar.Btn.PATTERN, ToolBar.Btn.REFERENCE, ToolBar.Btn.LINE,
			ToolBar.Btn.MIRROR_REGION, ToolBar.Btn.DUP_SCALE, ToolBar.Btn.DUP_SCALE_FREE]:
		assert_true(tb._buttons.has(btn))


func test_set_active_lights_exactly_one() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.SHAPE)
	var pressed := 0
	for k in tb._buttons:
		if (tb._buttons[k] as Button).button_pressed:
			pressed += 1
	assert_eq(pressed, 1)
	assert_true((tb._buttons[ToolBar.Btn.SHAPE] as Button).button_pressed)


func test_press_emits_action_selected() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[int] = []
	tb.action_selected.connect(func(btn: int) -> void: got.append(btn))
	(tb._buttons[ToolBar.Btn.FACE] as Button).pressed.emit()
	assert_eq(got, [ToolBar.Btn.FACE])


func test_grid_scale_down_button_is_independent_of_mode_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.VERTEX)
	tb._grid_scale_down_btn.pressed.emit()
	assert_true((tb._buttons[ToolBar.Btn.VERTEX] as Button).button_pressed)  # untouched by the click


func test_grid_scale_down_button_emits_grid_scale_requested_false() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.grid_scale_requested.connect(func(up: bool) -> void: got.append(up))
	tb._grid_scale_down_btn.pressed.emit()
	assert_eq(got, [false])


func test_set_grid_scale_down_enabled_toggles_disabled_without_emitting() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.grid_scale_requested.connect(func(up: bool) -> void: got.append(up))
	tb.set_grid_scale_down_enabled(false)
	assert_true(tb._grid_scale_down_btn.disabled)
	assert_eq(got, [])
	tb.set_grid_scale_down_enabled(true)
	assert_false(tb._grid_scale_down_btn.disabled)


func test_more_menu_shortcuts_item_emits_settings_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var settings_hits: Array[bool] = []
	tb.settings_requested.connect(func() -> void: settings_hits.append(true))
	tb._more_menu.id_pressed.emit(ToolBar.MoreMenu.SHORTCUTS)
	assert_eq(settings_hits.size(), 1)


func test_mode_buttons_advertise_number_and_paint_shortcuts() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	# The vertex/edge/face modes bind to 1/2/3 and paint to G — the tooltip surfaces them.
	assert_eq((tb._buttons[ToolBar.Btn.VERTEX] as Button).tooltip_text, "Vertex (1)")
	assert_eq((tb._buttons[ToolBar.Btn.EDGE] as Button).tooltip_text, "Edge (2)")
	assert_eq((tb._buttons[ToolBar.Btn.FACE] as Button).tooltip_text, "Face (3)")
	assert_eq((tb._buttons[ToolBar.Btn.CURVE] as Button).tooltip_text, "Curve (5) · cycle kind (C)")
	# Paint advertises G (activate) and GG (jump on to Gradient); the color popup is middle-click now.
	assert_eq((tb._buttons[ToolBar.Btn.PAINT] as Button).tooltip_text, "Paint (G) · double-tap for Gradient (GG) · middle-click to recolor")
	assert_eq((tb._buttons[ToolBar.Btn.GRADIENT_LINEAR] as Button).tooltip_text, "Gradient Linear (U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
	assert_eq((tb._buttons[ToolBar.Btn.GRADIENT_RADIAL] as Button).tooltip_text, "Gradient Radial (Shift+U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")


func test_gradient_linear_and_radial_share_group_with_other_tools() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var group := (tb._buttons[ToolBar.Btn.PAINT] as Button).button_group
	assert_eq((tb._buttons[ToolBar.Btn.GRADIENT_LINEAR] as Button).button_group, group)
	assert_eq((tb._buttons[ToolBar.Btn.GRADIENT_RADIAL] as Button).button_group, group)


func test_center_view_press_emits_center_view_pressed() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.center_view_pressed.connect(func() -> void: got.append(true))
	tb._center_view_btn.pressed.emit()
	assert_eq(got.size(), 1)


## Center View is a momentary action, not a mode -- it must sit outside the exclusive ButtonGroup so
## pressing it never disturbs whichever edit-mode/tool button is currently active.
func test_center_view_is_not_part_of_the_exclusive_tool_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.SHAPE)
	tb._center_view_btn.pressed.emit()
	assert_true((tb._buttons[ToolBar.Btn.SHAPE] as Button).button_pressed)
