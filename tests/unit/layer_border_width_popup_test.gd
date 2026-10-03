extends "res://tests/framework/node_test_case.gd"
## LayerBorderWidthPopup: Enter/click-outside commits the SpinBox value, Esc cancels. See
## .claude/docs/LAYER_BORDERS.md.


func _key(code: Key) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func test_enter_commits_the_value() -> void:
	var popup: LayerBorderWidthPopup = _mount(LayerBorderWidthPopup.new())
	var got: Array[float] = []
	popup.width_committed.connect(func(px: float) -> void: got.append(px))
	popup.edit(2.0)
	popup._spin.value = 3.5
	popup._on_window_input(_key(KEY_ENTER))
	assert_eq(got, [3.5])


func test_escape_cancels_without_committing() -> void:
	var popup: LayerBorderWidthPopup = _mount(LayerBorderWidthPopup.new())
	var committed: Array[float] = []
	var cancelled: Array[bool] = []
	popup.width_committed.connect(func(px: float) -> void: committed.append(px))
	popup.width_cancelled.connect(func() -> void: cancelled.append(true))
	popup.edit(2.0)
	popup._on_window_input(_key(KEY_ESCAPE))
	assert_empty(committed)
	assert_eq(cancelled, [true])


func test_a_plain_hide_commits_like_a_click_outside() -> void:
	var popup: LayerBorderWidthPopup = _mount(LayerBorderWidthPopup.new())
	var got: Array[float] = []
	popup.width_committed.connect(func(px: float) -> void: got.append(px))
	popup.edit(1.25)
	popup.hide()
	assert_eq(got, [1.25])


func test_edit_clamps_the_seed_into_range() -> void:
	var popup: LayerBorderWidthPopup = _mount(LayerBorderWidthPopup.new())
	popup.edit(999.0)
	assert_eq(popup.value(), LayerBorderRecipe.MAX_WIDTH_PX)
	popup.hide()
