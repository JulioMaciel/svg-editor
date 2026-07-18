extends "res://tests/framework/node_test_case.gd"
## ViewOptionsPanel: set_state seeds button state silently; toggling a button relays option_toggled.


func test_set_state_seeds_without_emitting() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array[int] = []
	p.option_toggled.connect(func(opt: int, _on: bool) -> void: got.append(opt))
	p.set_state(false, true, true, false)
	assert_empty(got)
	assert_false(p.button_for(ViewOptionsPanel.Option.GRID).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.EDGES).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed)
	assert_false(p.button_for(ViewOptionsPanel.Option.CURVE_HANDLES).button_pressed)


func test_toggling_a_button_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.VERTICES, true]])
	p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed = false
	assert_eq(got, [[ViewOptionsPanel.Option.VERTICES, true], [ViewOptionsPanel.Option.VERTICES, false]])
