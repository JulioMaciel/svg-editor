extends "res://tests/framework/node_test_case.gd"
## DockResizeHandle: a left-edge grip that drags a dock column's width floor, clamped, persisted.


func _press(x: float, pressed: bool = true) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.global_position = Vector2(x, 10.0)
	return mb


func _move(x: float) -> InputEventMouseMotion:
	var mm := InputEventMouseMotion.new()
	mm.global_position = Vector2(x, 10.0)
	return mm


func _column() -> Dictionary:
	var col := PanelContainer.new()
	col.custom_minimum_size = Vector2(250.0, 0.0)
	var handle := DockResizeHandle.new(col, 250.0, "test")
	handle.max_width_override = 1000.0  # the headless test window is narrower than any dock
	col.add_child(handle)
	_mount(col)
	return {"col": col, "handle": handle}


## The grip is on the column's LEFT edge: dragging left widens it.
func test_dragging_left_widens_and_right_narrows() -> void:
	var s := _column()
	var col: PanelContainer = s["col"]
	var handle: DockResizeHandle = s["handle"]
	handle._gui_input(_press(500.0))
	assert_true(handle.is_dragging())
	handle._gui_input(_move(440.0))
	assert_eq(col.custom_minimum_size.x, 310.0)
	handle._gui_input(_move(470.0))
	assert_eq(col.custom_minimum_size.x, 280.0)
	handle._gui_input(_press(470.0, false))
	assert_false(handle.is_dragging())


func test_width_never_drops_below_the_minimum() -> void:
	var s := _column()
	var handle: DockResizeHandle = s["handle"]
	assert_eq(handle.set_width(100.0), 250.0)


func test_width_is_capped() -> void:
	var s := _column()
	var handle: DockResizeHandle = s["handle"]
	assert_eq(handle.set_width(100000.0), 1000.0)


## Without the seam the cap is a fraction of the window -- never below the minimum.
func test_the_default_cap_is_a_fraction_of_the_window() -> void:
	var s := _column()
	var handle: DockResizeHandle = s["handle"]
	handle.max_width_override = -1.0
	var cap := handle.get_viewport().get_visible_rect().size.x * DockResizeHandle.MAX_FRACTION
	assert_eq(handle.set_width(100000.0), maxf(250.0, cap))


func test_release_persists_and_a_new_handle_restores_it() -> void:
	var s := _column()
	var handle: DockResizeHandle = s["handle"]
	handle._gui_input(_press(500.0))
	handle._gui_input(_move(460.0))
	handle._gui_input(_press(460.0, false))
	var key := StringName(SettingsKeys.UI_DOCK_WIDTH_PREFIX + "test")
	assert_eq(Settings.get_int(SettingsKeys.SECTION_UI, key, -1), 290)
	var col2 := PanelContainer.new()
	col2.custom_minimum_size = Vector2(250.0, 0.0)
	DockResizeHandle.new(col2, 250.0, "test").free()
	assert_eq(col2.custom_minimum_size.x, 290.0)
	col2.free()
