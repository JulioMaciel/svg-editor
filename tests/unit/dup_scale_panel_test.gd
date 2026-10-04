extends "res://tests/framework/node_test_case.gd"
## DupScalePanel: one Decimal Grid checkbox relaying toggled() as decimal_grid_toggled,
## set_decimal_grid seeds silently, and it is an options strip with its lead label and gesture legend.


func test_checkbox_toggle_relays_decimal_grid_toggled() -> void:
	var p := DupScalePanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.decimal_grid_toggled.connect(func(on: bool) -> void: got.append(on))
	p.checkbox().button_pressed = true
	assert_eq(got, [true])
	assert_true(p.decimal_grid())
	p.checkbox().button_pressed = false
	assert_eq(got, [true, false])


func test_set_decimal_grid_seeds_without_emitting() -> void:
	var p := DupScalePanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.decimal_grid_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_decimal_grid(true)
	assert_empty(got)
	assert_true(p.decimal_grid())


## A strip, not a floating card: it lays out in whatever flow it is parented into and leads with its name.
func test_is_an_options_strip_led_by_its_name_and_a_gesture_legend() -> void:
	var p := DupScalePanel.new()
	_mount(p)
	assert_true(p is ContextStrip)
	assert_eq(p.title_label().text, "Dup Scale")
	var hint := ""
	for c in p.get_children():
		if c is Label and c != p.title_label():
			hint = (c as Label).text
	assert_contains(hint, "Esc cancels")
