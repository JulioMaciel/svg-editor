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
	(p._buttons[TransformOps.MirrorShapeDir.TOP_TO_BOTTOM] as ToolButton).pressed.emit()
	assert_eq(got, [TransformOps.MirrorShapeDir.TOP_TO_BOTTOM])
	assert_false(p.visible)


func test_setup_applies_tooltip_per_direction() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	var tips: Dictionary[int, String] = {TransformOps.MirrorShapeDir.LEFT_TO_RIGHT: "L2R tip"}
	p.setup(ToolButton.Glyph.MIRROR_SHAPE, tips)
	assert_eq((p._buttons[TransformOps.MirrorShapeDir.LEFT_TO_RIGHT] as Button).tooltip_text, "L2R tip")
	# a direction missing from the dict falls back to an empty tooltip rather than crashing
	assert_eq((p._buttons[TransformOps.MirrorShapeDir.RIGHT_TO_LEFT] as Button).tooltip_text, "")


## Flip Shape passes its own 2-entry TransformOps.FlipDir set instead of the default 4-way DIRS.
func test_setup_with_explicit_dirs_builds_only_those_buttons() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.FLIP, {}, [TransformOps.FlipDir.HORIZONTAL, TransformOps.FlipDir.VERTICAL])
	assert_eq(p._buttons.size(), 2)
	assert_true(p._buttons.has(TransformOps.FlipDir.HORIZONTAL))
	assert_true(p._buttons.has(TransformOps.FlipDir.VERTICAL))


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


## Hovering a button emits dir_hovered(dir); leaving it, and closing the popup, emit dir_hovered(-1)
## -- Mirror Shape's live preview arms and clears on exactly these.
func test_hover_emits_dir_hovered_and_leaving_clears() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.MIRROR_SHAPE, {})
	p.open_near(Rect2(10, 10, 40, 40))
	var got: Array[int] = []
	p.dir_hovered.connect(func(dir: int) -> void: got.append(dir))
	var b := p._buttons[TransformOps.MirrorShapeDir.RIGHT_TO_LEFT] as ToolButton
	b.mouse_entered.emit()
	b.mouse_exited.emit()
	assert_eq(got, [TransformOps.MirrorShapeDir.RIGHT_TO_LEFT, -1])
	got.clear()
	p.hide()
	assert_eq(got, [-1])


## Picking clears the hover BEFORE dir_chosen, so a preview is gone before the real change lands.
func test_pick_clears_hover_before_choosing() -> void:
	var p := DirectionPickerPopup.new()
	_mount(p)
	p.setup(ToolButton.Glyph.MIRROR_SHAPE, {})
	p.open_near(Rect2(10, 10, 40, 40))
	var order: Array[String] = []
	p.dir_hovered.connect(func(dir: int) -> void: order.append("hover %d" % dir))
	p.dir_chosen.connect(func(dir: int) -> void: order.append("chosen %d" % dir))
	(p._buttons[TransformOps.MirrorShapeDir.LEFT_TO_RIGHT] as ToolButton).pressed.emit()
	assert_eq(order[0], "hover -1")
	assert_eq(order[1], "chosen %d" % TransformOps.MirrorShapeDir.LEFT_TO_RIGHT)
