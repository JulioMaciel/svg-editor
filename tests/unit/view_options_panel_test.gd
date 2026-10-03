extends "res://tests/framework/node_test_case.gd"
## ViewOptionsPanel: set_state seeds button state silently; toggling a button relays option_toggled.


func test_set_state_seeds_without_emitting() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array[int] = []
	p.option_toggled.connect(func(opt: int, _on: bool) -> void: got.append(opt))
	p.set_state(false, true, true, false, true, true, true)
	assert_empty(got)
	assert_false(p.button_for(ViewOptionsPanel.Option.GRID).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.EDGES).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.SEAMS).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed)
	assert_false(p.button_for(ViewOptionsPanel.Option.CURVE_HANDLES).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.TILE_GRID).button_pressed)
	assert_true(p.button_for(ViewOptionsPanel.Option.DECIMAL_GRID).button_pressed)


## The panel is a small grid docked in the toolbar column: every toggle is one cell of a 4-column
## grid (two rows for seven buttons), and the whole grid is no wider than a toolbar button, so it never
## widens the column it sits in.
func test_lays_the_seven_toggles_out_as_a_four_column_grid() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	await _await_frames(2)
	assert_eq(p.columns, ViewOptionsPanel.COLUMNS)
	assert_eq(p.get_child_count(), 7)
	assert_lt(p.get_combined_minimum_size().x, ToolButton.BTN_SIZE.x + 1.0)
	var first: Button = p.button_for(ViewOptionsPanel.Option.GRID)
	var fifth: Button = p.button_for(ViewOptionsPanel.Option.CURVE_HANDLES)
	assert_eq(fifth.position.x, first.position.x)  # the fifth wraps to the first column of row two
	assert_gt(fifth.position.y, first.position.y)


func test_toggling_a_button_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.VERTICES, true]])
	p.button_for(ViewOptionsPanel.Option.VERTICES).button_pressed = false
	assert_eq(got, [[ViewOptionsPanel.Option.VERTICES, true], [ViewOptionsPanel.Option.VERTICES, false]])


func test_decimal_grid_toggling_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.DECIMAL_GRID).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.DECIMAL_GRID, true]])
	p.button_for(ViewOptionsPanel.Option.DECIMAL_GRID).button_pressed = false
	assert_eq(got, [[ViewOptionsPanel.Option.DECIMAL_GRID, true], [ViewOptionsPanel.Option.DECIMAL_GRID, false]])


func test_seams_toggling_relays_option_toggled() -> void:
	var p := ViewOptionsPanel.new()
	_mount(p)
	var got: Array = []
	p.option_toggled.connect(func(opt: int, on: bool) -> void: got.append([opt, on]))
	p.button_for(ViewOptionsPanel.Option.SEAMS).button_pressed = true
	assert_eq(got, [[ViewOptionsPanel.Option.SEAMS, true]])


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
