extends "res://tests/framework/node_test_case.gd"
## BordersPanel: refresh builds one row per style; row click selects, double-click edits, hover
## trash needs two clicks to confirm delete, "New style…" emits new_style_requested.


func _click(pos: Vector2, double: bool = false) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.double_click = double
	return mb


func test_refresh_builds_one_row_per_style() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 2)
	lib.add("Thick", Color.RED, 6)
	panel.refresh(lib)
	assert_eq(panel._list.get_child_count(), 3)  # 2 styles + permanent "None" row


func test_row_click_emits_style_selected() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_selected.connect(func(sid: int) -> void: got.append(sid))
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	row._gui_input(_click(Vector2(50, 8)))
	assert_eq(got, [id])


func test_double_click_emits_style_edit_requested() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_edit_requested.connect(func(sid: int) -> void: got.append(sid))
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	row._gui_input(_click(Vector2(50, 8), true))
	assert_eq(got, [id])


func test_delete_requires_two_clicks_to_confirm() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_delete_requested.connect(func(sid: int) -> void: got.append(sid))
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	var del: Button = row.get_child(row.get_child_count() - 1)
	del.pressed.emit()  # arms, doesn't delete yet
	assert_empty(got)
	assert_true(row._armed)
	del.pressed.emit()  # confirms
	assert_eq(got, [id])
	assert_false(row._armed)


func test_mouse_exit_disarms_delete() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_delete_requested.connect(func(sid: int) -> void: got.append(sid))
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	var del: Button = row.get_child(row.get_child_count() - 1)
	del.pressed.emit()  # arms
	row._on_mouse_exited()
	assert_false(row._armed)
	del.pressed.emit()  # re-arms rather than deleting
	assert_empty(got)
	assert_true(row._armed)
	del.pressed.emit()  # now confirms
	assert_eq(got, [id])


func test_delete_button_hidden_until_hover() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	var del: Button = row.get_child(row.get_child_count() - 1)
	assert_eq(del.modulate.a, 0.0)
	row._on_mouse_entered()
	assert_eq(del.modulate.a, 1.0)
	row._on_mouse_exited()
	assert_eq(del.modulate.a, 0.0)


func test_new_style_button_emits_signal() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var got: Array = []
	panel.new_style_requested.connect(func() -> void: got.append(1))
	# the "New style…" button is the panel's last child (after the header/divider/list)
	var new_btn: Button = panel.get_child(panel.get_child_count() - 1)
	new_btn.pressed.emit()
	assert_eq(got, [1])


func test_set_active_highlights_matching_row() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	panel.set_active(id)
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	assert_eq(row.modulate, ThemeProvider.COLOR_ACCENT)


func test_row_preview_matches_style_color_and_width() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	lib.add("Outline", Color.GREEN, 5)
	panel.refresh(lib)
	var row: BordersPanel._Row = panel._list.get_child(1)  # 0 = None row
	assert_eq(row._preview.color, Color.GREEN)
	assert_eq(row._preview.width, 5)


func test_none_row_click_emits_style_selected_minus_one() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_selected.connect(func(sid: int) -> void: got.append(sid))
	var none_row: Node = panel._list.get_child(0)
	none_row._gui_input(_click(Vector2(50, 8)))
	assert_eq(got, [-1])


func test_set_active_minus_one_highlights_none_row() -> void:
	var panel := BordersPanel.new()
	_mount(panel)
	var lib := BorderStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 2)
	panel.refresh(lib)
	panel.set_active(-1)
	var none_row: Node = panel._list.get_child(0)
	assert_eq(none_row.modulate, ThemeProvider.COLOR_ACCENT)
	var style_row: BordersPanel._Row = panel._list.get_child(1)
	assert_eq(style_row.modulate, Color.WHITE)
