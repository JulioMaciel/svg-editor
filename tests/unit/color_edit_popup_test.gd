extends "res://tests/framework/node_test_case.gd"
## ColorEditPopup: resolves each session to exactly one outcome — Esc -> edit_cancelled, Enter ->
## color_committed, clicking outside (plain hide) -> color_committed; and relays picker changes as
## color_previewed. Its only remaining callers are the layer color-tag editor and single-gradient-
## stop editing (see CLAUDE.md); every outline/segment/style-editing mode was removed along with
## Lines/Outlines. (Actual popup rendering/input routing is exercised by running the EXE.)


func _key(code: int) -> InputEventKey:
	var k := InputEventKey.new()
	k.keycode = code
	k.pressed = true
	return k


func test_esc_cancels() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.color_committed.connect(func(_c: Color) -> void: committed[0] = true)
	p.edit_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(Color.RED)
	p._on_window_input(_key(KEY_ESCAPE))
	assert_true(cancelled[0])
	assert_false(committed[0])


func test_enter_commits_current_color() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[Color] = []
	p.color_committed.connect(func(c: Color) -> void: got.append(c))
	p.edit(Color.RED)
	p._on_window_input(_key(KEY_ENTER))
	assert_eq(got, [Color.RED] as Array[Color])


func test_click_outside_commits() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var committed := [false]
	var cancelled := [false]
	p.color_committed.connect(func(_c: Color) -> void: committed[0] = true)
	p.edit_cancelled.connect(func() -> void: cancelled[0] = true)
	p.edit(Color.RED)
	p.hide()  # plain hide (clicked outside the popup) -> commit, not cancel
	assert_true(committed[0])
	assert_false(cancelled[0])


func test_picker_change_relays_as_preview() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	var got: Array[Color] = []
	p.color_previewed.connect(func(c: Color) -> void: got.append(c))
	p._on_picker_changed(Color.BLUE)
	assert_eq(got, [Color.BLUE] as Array[Color])


func test_current_returns_pickers_color() -> void:
	var p := ColorEditPopup.new()
	_mount(p)
	p.edit(Color.GREEN)
	assert_eq(p.current(), Color.GREEN)
