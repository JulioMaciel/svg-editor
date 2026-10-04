extends "res://tests/framework/node_test_case.gd"
## DupScalePanel: one Decimal Grid checkbox relaying toggled() as decimal_grid_toggled,
## set_decimal_grid seeds silently, anchor_bottom_left sits in the parent's bottom-left corner.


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


## Same off-tree-timing family of bug the floating-panel anchors (ThemeProvider.make_floating_panel_style) / ChainSelectAnglePanel
## .anchor_bottom_right document -- called after the panel is mounted and settled, it must sit
## exactly `margin` px inside the parent's bottom-left corner.
func test_anchor_bottom_left_sits_margin_from_parent_edges() -> void:
	var host := Control.new()
	host.size = Vector2(400, 300)
	_mount(host)
	var p := DupScalePanel.new()
	host.add_child(p)
	await _await_frames(2)
	p.anchor_bottom_left(10.0)
	assert_eq(p.position.x, 10.0)
	assert_eq(p.position.y + p.size.y, host.size.y - 10.0)
