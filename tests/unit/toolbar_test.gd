extends "res://tests/framework/node_test_case.gd"
## ToolBar: the docked left tool column wiring — one button per Btn, exactly one active at a time, and a
## press emits action_selected(btn). Glyph drawing is visual and verified by running the EXE.


func test_has_one_button_per_action() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	assert_eq(tb._buttons.size(), 10)
	for btn in [ToolBar.Btn.ADD, ToolBar.Btn.VERTEX, ToolBar.Btn.EDGE,
			ToolBar.Btn.FACE, ToolBar.Btn.SHAPE, ToolBar.Btn.CURVE, ToolBar.Btn.PAINT, ToolBar.Btn.GRADIENT, ToolBar.Btn.REFERENCE, ToolBar.Btn.LINE]:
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


func test_mirror_button_emits_toggle_and_syncs() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var got: Array[bool] = []
	tb.mirror_toggled.connect(func(on: bool) -> void: got.append(on))
	tb._mirror_btn.button_pressed = true
	tb._mirror_btn.pressed.emit()
	assert_eq(got, [true])
	tb.set_mirror_active(false)
	assert_false(tb._mirror_btn.button_pressed)
	assert_eq(got, [true])   # set_mirror_active syncs the look without re-emitting the signal


func test_more_menu_items_emit_canvas_size_and_settings_requested() -> void:
	var tb := ToolBar.new()
	_mount(tb)
	var size_hits: Array[Rect2] = []
	var settings_hits: Array[bool] = []
	tb.canvas_size_requested.connect(func(r: Rect2) -> void: size_hits.append(r))
	tb.settings_requested.connect(func() -> void: settings_hits.append(true))
	tb._more_menu.id_pressed.emit(ToolBar.MoreMenu.CANVAS_SIZE)
	tb._more_menu.id_pressed.emit(ToolBar.MoreMenu.SHORTCUTS)
	assert_eq(size_hits.size(), 1)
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
	assert_eq((tb._buttons[ToolBar.Btn.GRADIENT] as Button).tooltip_text, "Gradient (U) · click a face to paint/edit its gradient, drag the axis/stop handles on-canvas")
