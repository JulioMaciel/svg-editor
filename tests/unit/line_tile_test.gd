extends "res://tests/framework/node_test_case.gd"
## LineTile: a Line in the Layers grid view -- gestures (eye corner, menu, modifier clicks), top-level
## rename, no drag, tooltip with the size in cells.


func _click(pos: Vector2, button: int = MOUSE_BUTTON_LEFT) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = button
	mb.pressed = true
	mb.position = pos
	return mb


func _tile() -> LineTile:
	var tile := LineTile.new()
	tile.setup(1, 4, "Whisker", false)
	_mount(tile)
	tile.size = Vector2(64, 64)
	return tile


func test_eye_corner_toggles_and_a_right_click_asks_for_the_menu() -> void:
	var tile := _tile()
	var vis: Array[bool] = []
	var ctx: Array[int] = []
	tile.toggled_visible.connect(func(on: bool) -> void: vis.append(on))
	tile.context_requested.connect(func(_at: Vector2) -> void: ctx.append(1))
	tile._gui_input(_click(Vector2(60, 4)))
	tile._gui_input(_click(Vector2(60, 4), MOUSE_BUTTON_RIGHT))
	assert_eq(vis, [false])
	assert_eq(ctx.size(), 1)


## Ctrl+click on the eye corner solos (keep this Line, hide everything else) instead of toggling.
func test_ctrl_click_on_the_eye_corner_asks_for_a_solo_not_a_toggle() -> void:
	var tile := _tile()
	var vis: Array[bool] = []
	var solos: Array[int] = []
	var multi: Array[int] = []
	tile.toggled_visible.connect(func(on: bool) -> void: vis.append(on))
	tile.solo_requested.connect(func() -> void: solos.append(1))
	tile.multi_toggle_requested.connect(func() -> void: multi.append(1))
	var mb := _click(Vector2(60, 4))
	mb.ctrl_pressed = true
	tile._gui_input(mb)
	assert_eq(solos.size(), 1)
	assert_empty(vis)
	assert_empty(multi)
	assert_true(tile._visible_on)


## A Line has no preview alpha, so its eye hint is the solo alone -- and only over the eye corner.
func test_the_eye_corner_tooltip_hints_the_solo_only() -> void:
	var tile := _tile()
	var tip := tile._get_tooltip(Vector2(60, 4))
	assert_contains(tip, "Ctrl+click")
	assert_false(tip.contains("alpha"))
	assert_eq(tile._get_tooltip(Vector2(20, 40)), tile.tooltip_text)


func test_a_body_click_presses_and_ctrl_toggles() -> void:
	var tile := _tile()
	var got: Array[String] = []
	tile.pressed.connect(func() -> void: got.append("press"))
	tile.multi_toggle_requested.connect(func() -> void: got.append("ctrl"))
	tile._gui_input(_click(Vector2(20, 40)))
	var mb := _click(Vector2(20, 40))
	mb.ctrl_pressed = true
	tile._gui_input(mb)
	assert_eq(got, ["press", "ctrl"])


func test_a_line_tile_never_drags() -> void:
	var tile := _tile()
	assert_null(tile._get_drag_data(Vector2(20, 40)))


func test_rename_is_top_level_and_the_tooltip_has_the_size() -> void:
	var tile := _tile()
	var art := FlatArt.new()
	art.push_fill(PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(6, 1)]), Color.BLUE)
	tile.set_thumb({"art": art, "bbox": Rect2(0, 0, 6, 1), "lum": 0.2})
	assert_eq(tile.tooltip_body(), "Whisker  ·  6×1 cells")
	tile.begin_rename()
	assert_true(tile._edit.top_level)
