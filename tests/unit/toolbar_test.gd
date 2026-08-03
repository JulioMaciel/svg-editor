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


## Grid Scale Up/Down and the 4 Mirror Shape buttons used to have no ShortcutActions entry at all
## (no keyboard shortcut, no keycap badge, not listed in the shortcuts editor) -- refresh_keycaps()
## must now populate all 6 from the live ShortcutMap, same as every other tool button.
func test_refresh_keycaps_covers_grid_scale_and_mirror_shape_buttons() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var sm := ShortcutMap.new()
	tb.refresh_keycaps(sm)
	assert_eq(tb._grid_scale_up_btn._view.keys, sm.display_strings(ShortcutActions.GRID_SCALE_UP))
	assert_eq(tb._grid_scale_down_btn._view.keys, sm.display_strings(ShortcutActions.GRID_SCALE_DOWN))
	assert_eq((tb._mirror_shape_btns[TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_SHAPE_LEFT_TO_RIGHT))
	assert_eq((tb._mirror_shape_btns[TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_SHAPE_RIGHT_TO_LEFT))
	assert_eq((tb._mirror_shape_btns[TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_SHAPE_TOP_TO_BOTTOM))
	assert_eq((tb._mirror_shape_btns[TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_SHAPE_BOTTOM_TO_TOP))


## set_mirror_shape_enabled iterates the (now Dictionary-backed) _mirror_shape_btns and must still
## reach and grey out every one of the 4 buttons.
func test_set_mirror_shape_enabled_toggles_all_four_buttons() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_mirror_shape_enabled(false)
	for b in tb._mirror_shape_btns.values():
		assert_true((b as ToolButton).disabled)
	tb.set_mirror_shape_enabled(true)
	for b in tb._mirror_shape_btns.values():
		assert_false((b as ToolButton).disabled)


## The 4 Copy Curve buttons mirror the Mirror Shape buttons' keycap wiring exactly, just against
## their own MIRROR_CURVE_ACTION/ShortcutActions ids.
func test_refresh_keycaps_covers_mirror_curve_buttons() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var sm := ShortcutMap.new()
	tb.refresh_keycaps(sm)
	assert_eq((tb._mirror_curve_btns[TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_CURVE_LEFT_TO_RIGHT))
	assert_eq((tb._mirror_curve_btns[TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_CURVE_RIGHT_TO_LEFT))
	assert_eq((tb._mirror_curve_btns[TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_CURVE_TOP_TO_BOTTOM))
	assert_eq((tb._mirror_curve_btns[TopologyOps.MirrorShapeDir.BOTTOM_TO_TOP] as ToolButton)._view.keys,
		sm.display_strings(ShortcutActions.MIRROR_CURVE_BOTTOM_TO_TOP))


## set_mirror_curve_enabled iterates _mirror_curve_btns and must reach and grey out all 4 buttons,
## same idiom as set_mirror_shape_enabled above.
func test_set_mirror_curve_enabled_toggles_all_four_buttons() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_mirror_curve_enabled(false)
	for b in tb._mirror_curve_btns.values():
		assert_true((b as ToolButton).disabled)
	tb.set_mirror_curve_enabled(true)
	for b in tb._mirror_curve_btns.values():
		assert_false((b as ToolButton).disabled)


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
