extends "res://tests/framework/node_test_case.gd"
## DirectionPickerPopup: builds 4 direction buttons on setup(), picking one emits dir_chosen and
## closes the popup; open_near positions/pops it near an anchor rect.


func test_setup_builds_one_button_per_direction() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.MIRROR_SHAPE, {})
	assert_eq(p._buttons.size(), 4)
	for dir in DirectionPickerPopup.DIRS:
		assert_true(p._buttons.has(dir))


func test_pressing_a_direction_button_emits_dir_chosen_and_hides() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.MIRROR_CURVE, {})
	p.open_near(Rect2(10, 10, 40, 40))
	var got: Array[int] = []
	p.dir_chosen.connect(func(dir: int) -> void: got.append(dir))
	(p._buttons[TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM] as ToolButton).pressed.emit()
	assert_eq(got, [TopologyOps.MirrorShapeDir.TOP_TO_BOTTOM])
	assert_false(p.visible)


func test_setup_applies_tooltip_per_direction() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	var tips: Dictionary[int, String] = {TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT: "L2R tip"}
	p.setup(ToolButton.Glyph.MIRROR_SHAPE, tips)
	assert_eq((p._buttons[TopologyOps.MirrorShapeDir.LEFT_TO_RIGHT] as Button).tooltip_text, "L2R tip")
	# a direction missing from the dict falls back to an empty tooltip rather than crashing
	assert_eq((p._buttons[TopologyOps.MirrorShapeDir.RIGHT_TO_LEFT] as Button).tooltip_text, "")


## Flip Shape passes its own 2-entry TopologyOps.FlipDir set instead of the default 4-way DIRS.
func test_setup_with_explicit_dirs_builds_only_those_buttons() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.FLIP, {}, [TopologyOps.FlipDir.HORIZONTAL, TopologyOps.FlipDir.VERTICAL])
	assert_eq(p._buttons.size(), 2)
	assert_true(p._buttons.has(TopologyOps.FlipDir.HORIZONTAL))
	assert_true(p._buttons.has(TopologyOps.FlipDir.VERTICAL))


func test_open_near_clamps_within_room_bounds() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.MIRROR_SHAPE, {})
	var room: Vector2i = p.get_tree().root.size
	# an anchor far off the bottom-right must still clamp the popup fully on-screen
	p.open_near(Rect2(room.x + 500.0, room.y + 500.0, 40.0, 40.0))
	assert_true(p.position.x <= room.x)
	assert_true(p.position.y <= room.y)
	assert_true(p.position.x >= 0)
	assert_true(p.position.y >= 0)
