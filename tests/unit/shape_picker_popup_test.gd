extends "res://tests/framework/node_test_case.gd"
## ShapePickerPopup: builds one button per grid-less shape on _ready(), picking one emits
## shape_chosen and closes the popup; open_near positions/pops it near an anchor rect.


func test_ready_builds_one_button_per_shape() -> void:
	var p := ShapePickerPopup.new()
	_mount(p)
	assert_eq(p._buttons.size(), 3)
	for shape_type in ShapePickerPopup.SHAPES:
		assert_true(p._buttons.has(shape_type))


func test_pressing_a_shape_button_emits_shape_chosen_and_hides() -> void:
	var p := ShapePickerPopup.new()
	_mount(p)
	p.open_near(Rect2(10, 10, 40, 40))
	var got: Array[int] = []
	p.shape_chosen.connect(func(shape_type: int) -> void: got.append(shape_type))
	(p._buttons[ShapeTypes.Type.HEXAGON] as ToolButton).pressed.emit()
	assert_eq(got, [ShapeTypes.Type.HEXAGON])
	assert_false(p.visible)


func test_buttons_get_a_tooltip_per_shape() -> void:
	var p := ShapePickerPopup.new()
	_mount(p)
	assert_eq((p._buttons[ShapeTypes.Type.DIAMOND] as Button).tooltip_text, RichTooltip.title("Diamond"))
	assert_eq((p._buttons[ShapeTypes.Type.OCTAGON] as Button).tooltip_text, RichTooltip.title("Octagon"))


func test_open_near_clamps_within_room_bounds() -> void:
	var p := ShapePickerPopup.new()
	_mount(p)
	var room: Vector2i = p.get_tree().root.size
	# an anchor far off the bottom-right must still clamp the popup fully on-screen
	p.open_near(Rect2(room.x + 500.0, room.y + 500.0, 40.0, 40.0))
	assert_true(p.position.x <= room.x)
	assert_true(p.position.y <= room.y)
	assert_true(p.position.x >= 0)
	assert_true(p.position.y >= 0)
