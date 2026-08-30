extends "res://tests/framework/node_test_case.gd"
## ViewOptionsPanel: set_state seeds button state silently; toggling a button relays option_toggled.


func test_set_state_seeds_without_emitting() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array[int] = []
	p.option_toggled.connect(func(opt: int, _on: bool) -> void: got.append(opt))
	p.set_state(false, true, true, false, true, false, true)
	assert_empty(got)
	assert_false(p.button_for(ViewOptionsPanel.Option.GRID).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.EDGES).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed)
	assert_false(p.button_for(ViewOptionsPanel.Option.CURVE_HANDLES).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.TILE_GRID).button_pressed)
	assert_false(p.button_for(ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.DECIMAL_GRID).button_pressed)


## Regression: anchor_top_right() must be called after the panel is mounted and settled (which is
## why editor_shell now defers the call to _schedule_startup_refit, a couple frames post-ready,
## instead of calling it inline at construction time in _build_draw_view) -- called too early, this
## panel's own combined minimum size (PanelContainer + its just-set stylebox override) isn't
## reliably resolved yet, silently baking a smaller-than-real size into the offsets and landing the
## panel ~12px further right than intended (overlapping whatever dock sits to its right). Once
## mounted and settled, the panel must sit exactly `margin` px inside its parent's top-right corner.
func test_anchor_top_right_sits_margin_from_parent_edges() -> void:
	var host := Control.new()
	host.size = Vector2(400, 300)
	_mount(host)
	var p := ViewOptionsPanel.new()
	host.add_child(p)
	await _await_frames(2)
	p.anchor_top_right(10.0)
	assert_gt(p.size.x, 0.0)
	assert_gt(p.size.y, 0.0)
	assert_eq(p.position.x + p.size.x, host.size.x - 10.0)
	assert_eq(p.position.y, 10.0)


func test_toggling_a_button_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.VERTICES, true]])
	p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed = false
	assert_eq(got, [[ViewOptionsPanel.Option.VERTICES, true], [ViewOptionsPanel.Option.VERTICES, false]])


func test_gradient_angle_snap_toggling_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP, true]])
	p.button_for(ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP).button_pressed = false
	assert_eq(got, [[ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP, true], [ViewOptionsPanel.Option.GRADIENT_ANGLE_SNAP, false]])


func test_decimal_grid_toggling_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.DECIMAL_GRID).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.DECIMAL_GRID, true]])
	p.button_for(ViewOptionsPanel.Option.DECIMAL_GRID).button_pressed = false
	assert_eq(got, [[ViewOptionsPanel.Option.DECIMAL_GRID, true], [ViewOptionsPanel.Option.DECIMAL_GRID, false]])


func test_tile_grid_toggling_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.TILE_GRID).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.TILE_GRID, true]])


func test_tile_grid_right_click_emits_scale_requested() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array[Rect2] = []
	p.tile_grid_scale_requested.connect(func(r: Rect2) -> void: got.append(r))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	p.button_for(ViewOptionsPanel.Option.TILE_GRID).gui_input.emit(mb)
	assert_eq(got.size(), 1)


func test_tile_grid_left_click_does_not_emit_scale_requested() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array[Rect2] = []
	p.tile_grid_scale_requested.connect(func(r: Rect2) -> void: got.append(r))
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	p.button_for(ViewOptionsPanel.Option.TILE_GRID).gui_input.emit(mb)
	assert_empty(got)


func test_set_tile_grid_active_seeds_without_emitting() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array[int] = []
	p.option_toggled.connect(func(opt: int, _on: bool) -> void: got.append(opt))
	p.set_tile_grid_active(true)
	assert_empty(got)
	assert_true(p.button_for(ViewOptionsPanel.Option.TILE_GRID).button_pressed)
