extends "res://tests/framework/node_test_case.gd"
## InstanceTransformPopup: edit() seeds the X/Y offset spinboxes and flip checkbox; every control
## change live-fires transform_previewed; hide() commits unless Esc was pressed first (Enter/click-
## outside both commit) -- same PENDING/CONFIRM/CANCEL "outside-click commits" convention as
## LayerOpacityPopup.


func _popup() -> InstanceTransformPopup:
	var p := InstanceTransformPopup.new()
	_mount(p)
	return p


func test_edit_seeds_offset_and_flip() -> void:
	var p := _popup()
	p.edit(Vector2i(3, -2), true)
	assert_eq(int(p._x_spin.value), 3)
	assert_eq(int(p._y_spin.value), -2)
	assert_true(p._flip_check.button_pressed)


func test_changing_x_spin_previews_current_offset_and_flip() -> void:
	var p := _popup()
	p.edit(Vector2i.ZERO, false)
	var got: Array = []
	p.transform_previewed.connect(func(offset: Vector2i, flip_h: bool) -> void: got.append([offset, flip_h]))
	p._x_spin.value = 7
	assert_eq(got, [[Vector2i(7, 0), false]])


func test_toggling_flip_previews() -> void:
	var p := _popup()
	p.edit(Vector2i.ZERO, false)
	var got: Array = []
	p.transform_previewed.connect(func(offset: Vector2i, flip_h: bool) -> void: got.append([offset, flip_h]))
	p._flip_check.button_pressed = true
	assert_eq(got, [[Vector2i.ZERO, true]])


func test_hide_without_esc_commits() -> void:
	var p := _popup()
	p.edit(Vector2i.ZERO, false)
	var committed_fired := [false]
	var cancelled_fired := [false]
	p.committed.connect(func() -> void: committed_fired[0] = true)
	p.cancelled.connect(func() -> void: cancelled_fired[0] = true)
	p.hide()
	assert_true(committed_fired[0])
	assert_false(cancelled_fired[0])


func test_esc_then_hide_cancels() -> void:
	var p := _popup()
	p.edit(Vector2i.ZERO, false)
	var committed_fired := [false]
	var cancelled_fired := [false]
	p.committed.connect(func() -> void: committed_fired[0] = true)
	p.cancelled.connect(func() -> void: cancelled_fired[0] = true)
	var k := InputEventKey.new()
	k.pressed = true
	k.keycode = KEY_ESCAPE
	p._on_window_input(k)
	assert_false(committed_fired[0])
	assert_true(cancelled_fired[0])
