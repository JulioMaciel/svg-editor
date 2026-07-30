extends "res://tests/framework/node_test_case.gd"
## ReferencePanel: show/opacity/scale/clear controls, disabled while no image is loaded, emit
## signals out without touching document state directly.


func test_scale_and_move_buttons_disabled_while_empty() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	assert_true(p._scale_up.disabled)
	assert_true(p._scale_down.disabled)
	assert_true(p._move_up.disabled)
	assert_true(p._move_down.disabled)
	assert_true(p._move_left.disabled)
	assert_true(p._move_right.disabled)
	assert_true(p._crop.disabled)


func test_set_state_enables_scale_and_move_buttons() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(true, 0.5, true)
	assert_false(p._scale_up.disabled)
	assert_false(p._scale_down.disabled)
	assert_false(p._move_up.disabled)
	assert_false(p._move_down.disabled)
	assert_false(p._move_left.disabled)
	assert_false(p._move_right.disabled)
	assert_false(p._crop.disabled)


func test_grow_button_emits_scale_requested_true() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(true, 0.5, true)
	var got: Array[bool] = []
	p.scale_requested.connect(func(up: bool) -> void: got.append(up))
	p._scale_up.pressed.emit()
	assert_eq(got, [true])


func test_shrink_button_emits_scale_requested_false() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(true, 0.5, true)
	var got: Array[bool] = []
	p.scale_requested.connect(func(up: bool) -> void: got.append(up))
	p._scale_down.pressed.emit()
	assert_eq(got, [false])


func test_nudge_buttons_emit_move_requested_with_correct_direction() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(true, 0.5, true)
	var got: Array[Vector2i] = []
	p.move_requested.connect(func(dx: int, dy: int) -> void: got.append(Vector2i(dx, dy)))
	p._move_up.pressed.emit()
	p._move_down.pressed.emit()
	p._move_left.pressed.emit()
	p._move_right.pressed.emit()
	assert_eq(got, [Vector2i(0, -1), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(1, 0)])


func test_crop_button_toggle_emits_crop_toggled() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(true, 0.5, true)
	var got: Array[bool] = []
	p.crop_toggled.connect(func(on: bool) -> void: got.append(on))
	p._crop.button_pressed = true
	p._crop.button_pressed = false
	assert_eq(got, [true, false])


func test_set_crop_active_reflects_without_emitting() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(true, 0.5, true)
	var got: Array[bool] = []
	p.crop_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_crop_active(true)
	assert_true(p._crop.button_pressed)
	assert_eq(got, [])
