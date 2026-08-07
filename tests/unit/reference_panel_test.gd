extends "res://tests/framework/node_test_case.gd"
## ReferencePanel: show/opacity/scale/move/crop/clear controls, disabled while no image is loaded,
## emit signals out without touching document state directly.


func test_scale_move_crop_and_origin_buttons_disabled_while_empty() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	assert_true(p._scale_up_big.disabled)
	assert_true(p._scale_up.disabled)
	assert_true(p._scale_down.disabled)
	assert_true(p._scale_down_big.disabled)
	assert_true(p._link_drawing.disabled)
	assert_true(p._move.disabled)
	assert_true(p._crop.disabled)
	assert_true(p._to_origin.disabled)
	assert_false(p._ref_btn.disabled)  # unlike every other control here, stays live with no image loaded


func test_set_state_enables_scale_move_crop_and_origin_buttons() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	assert_false(p._scale_up_big.disabled)
	assert_false(p._scale_up.disabled)
	assert_false(p._scale_down.disabled)
	assert_false(p._scale_down_big.disabled)
	assert_false(p._link_drawing.disabled)
	assert_false(p._move.disabled)
	assert_false(p._crop.disabled)
	assert_false(p._to_origin.disabled)


func test_grow_button_emits_scale_requested_true() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.scale_requested.connect(func(up: bool, big: bool, scale_drawing: bool) -> void: got.append(up))
	p._scale_up.pressed.emit()
	assert_eq(got, [true])


func test_shrink_button_emits_scale_requested_false() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.scale_requested.connect(func(up: bool, big: bool, scale_drawing: bool) -> void: got.append(up))
	p._scale_down.pressed.emit()
	assert_eq(got, [false])


func test_grow_big_button_emits_scale_requested_true_big() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[Array] = []
	p.scale_requested.connect(func(up: bool, big: bool, scale_drawing: bool) -> void: got.append([up, big]))
	p._scale_up_big.pressed.emit()
	assert_eq(got, [[true, true]])


func test_shrink_big_button_emits_scale_requested_false_big() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[Array] = []
	p.scale_requested.connect(func(up: bool, big: bool, scale_drawing: bool) -> void: got.append([up, big]))
	p._scale_down_big.pressed.emit()
	assert_eq(got, [[false, true]])


func test_scale_requested_carries_link_drawing_toggle_state() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.scale_requested.connect(func(up: bool, big: bool, scale_drawing: bool) -> void: got.append(scale_drawing))
	p._scale_up.pressed.emit()
	p._link_drawing.button_pressed = true
	p._scale_up.pressed.emit()
	assert_eq(got, [false, true])


func test_link_drawing_toggle_emits_no_signal_of_its_own() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.scale_requested.connect(func(up: bool, big: bool, scale_drawing: bool) -> void: got.append(true))
	p._link_drawing.button_pressed = true
	p._link_drawing.button_pressed = false
	assert_eq(got, [])


func test_move_button_toggle_emits_move_toggled() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.move_toggled.connect(func(on: bool) -> void: got.append(on))
	p._move.button_pressed = true
	p._move.button_pressed = false
	assert_eq(got, [true, false])


func test_set_move_active_reflects_without_emitting() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.move_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_move_active(true)
	assert_true(p._move.button_pressed)
	assert_eq(got, [])


func test_crop_button_toggle_emits_crop_toggled() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.crop_toggled.connect(func(on: bool) -> void: got.append(on))
	p._crop.button_pressed = true
	p._crop.button_pressed = false
	assert_eq(got, [true, false])


func test_set_crop_active_reflects_without_emitting() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.crop_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_crop_active(true)
	assert_true(p._crop.button_pressed)
	assert_eq(got, [])


func test_origin_button_emits_move_to_origin_requested() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var got: Array[bool] = []
	p.move_to_origin_requested.connect(func() -> void: got.append(true))
	p._to_origin.pressed.emit()
	assert_eq(got, [true])


## _ref_btn replaced the old always-red standalone `_clear` icon button (2026-08-07) -- this used to
## be the main toolbar's own standalone Reference button, moved here and fused with clear. No image
## loaded (set_state's default/false `enabled`) -- a click activates the Reference tool, never clears.
func test_ref_btn_click_emits_activate_requested_when_no_reference() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	var activate_got: Array[bool] = []
	p.activate_requested.connect(func() -> void: activate_got.append(true))
	var clear_got: Array[bool] = []
	p.clear_requested.connect(func() -> void: clear_got.append(true))
	p._ref_btn.pressed.emit()
	assert_eq(activate_got.size(), 1)
	assert_empty(clear_got)


## A reference image is loaded (set_state(..., true)) -- a click always clears it instead.
func test_ref_btn_click_emits_clear_requested_when_reference_loaded() -> void:
	var p := ReferencePanel.new()
	_mount(p)
	p.set_state(0.5, true)
	var activate_got: Array[bool] = []
	p.activate_requested.connect(func() -> void: activate_got.append(true))
	var clear_got: Array[bool] = []
	p.clear_requested.connect(func() -> void: clear_got.append(true))
	p._ref_btn.pressed.emit()
	assert_eq(clear_got.size(), 1)
	assert_empty(activate_got)
