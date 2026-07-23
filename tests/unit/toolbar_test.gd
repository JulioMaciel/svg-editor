extends "res://tests/framework/node_test_case.gd"
## ToolBar: the docked left tool column wiring — one button per Btn, exactly one active at a time, and a
## press emits action_selected(btn). Glyph drawing is visual and verified by running the EXE.


func test_has_one_button_per_action() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._buttons.size(), 15)
	for btn in [ToolBar.Btn.ADD, ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE,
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


func test_half_snap_button_is_independent_of_mode_group() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_active(ToolBar.Btn.VERTEX)
	tb._half_snap_btn.button_pressed = true
	assert_true((tb._buttons[ToolBar.Btn.VERTEX] as Button).button_pressed)  # untouched by the toggle


func test_half_snap_button_emits_half_snap_toggled() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.half_snap_toggled.connect(func(on: bool) -> void: got.append(on))
	tb._half_snap_btn.button_pressed = true
	assert_eq(got, [true])


func test_set_half_snap_pressed_is_silent() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.half_snap_toggled.connect(func(on: bool) -> void: got.append(on))
	tb.set_half_snap_pressed(true)
	assert_true(tb._half_snap_btn.button_pressed)
	assert_eq(got, [])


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


func test_paint_color_round_trips_and_emits() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_paint_color(Color(0.1, 0.2, 0.3, 1.0))
	assert_eq(tb.get_paint_color(), Color(0.1, 0.2, 0.3, 1.0))
	var got: Array[Color] = []
	tb.color_changed.connect(func(c: Color) -> void: got.append(c))
	tb._swatch.color = Color(0.4, 0.5, 0.6, 1.0)
	tb._swatch.color_changed.emit(Color(0.4, 0.5, 0.6, 1.0))
	assert_eq(got, [Color(0.4, 0.5, 0.6, 1.0)])


func test_set_paint_color_mirrors_pattern_swatch() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_paint_color(Color(0.1, 0.2, 0.3, 1.0))
	assert_eq(tb._pattern_swatch.color, Color(0.1, 0.2, 0.3, 1.0))


func test_editing_pattern_swatch_emits_color_changed() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[Color] = []
	tb.color_changed.connect(func(c: Color) -> void: got.append(c))
	tb._pattern_swatch.color = Color(0.4, 0.5, 0.6, 1.0)
	tb._pattern_swatch.color_changed.emit(Color(0.4, 0.5, 0.6, 1.0))
	assert_eq(got, [Color(0.4, 0.5, 0.6, 1.0)])


func test_set_paint_color_does_not_emit() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var emitted := false
	tb.color_changed.connect(func(_c: Color) -> void: emitted = true)
	tb.set_paint_color(Color(0.7, 0.8, 0.9, 1.0))
	assert_false(emitted)


func test_color_warning_sets_and_clears_tooltip() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	tb.set_color_warning("Matches texture “Grass Patch”.")
	assert_eq(tb._swatch.tooltip_text, "Matches texture “Grass Patch”.")
	tb.set_color_warning("")
	assert_eq(tb._swatch.tooltip_text, "")


func test_set_gradient_preview_assigns_textures() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var linear_tex := GradientTexture2D.new()
	var radial_tex := GradientTexture2D.new()
	tb.set_gradient_preview(linear_tex, radial_tex)
	assert_eq(tb._linear_preview.texture, linear_tex)
	assert_eq(tb._radial_preview.texture, radial_tex)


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
