extends "res://tests/framework/node_test_case.gd"
## GradientSnapPanel: one Snap Handle Angle checkbox relaying toggled() as angle_snap_toggled,
## set_angle_snap seeds silently, and it is an options strip with its lead label.


func test_checkbox_toggle_relays_angle_snap_toggled() -> void:
	var p := GradientSnapPanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.angle_snap_toggled.connect(func(on: bool) -> void: got.append(on))
	p.checkbox().button_pressed = true
	assert_eq(got, [true])
	assert_true(p.angle_snap())
	p.checkbox().button_pressed = false
	assert_eq(got, [true, false])


func test_set_angle_snap_seeds_without_emitting() -> void:
	var p := GradientSnapPanel.new()
	_mount(p)
	var got: Array[bool] = []
	p.angle_snap_toggled.connect(func(on: bool) -> void: got.append(on))
	p.set_angle_snap(true)
	assert_empty(got)
	assert_true(p.angle_snap())


## A strip, not a floating card: it lays out in whatever flow it is parented into and leads with its name.
func test_is_an_options_strip_led_by_its_name() -> void:
	var p := GradientSnapPanel.new()
	_mount(p)
	assert_true(p is ContextStrip)
	assert_eq(p.title_label().text, "Gradient")
