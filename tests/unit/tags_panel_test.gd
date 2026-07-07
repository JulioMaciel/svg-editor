extends "res://tests/framework/node_test_case.gd"
## TagsPanel: refresh builds one row per schema key; row click opens the value editor, double-click
## renames inline (inherited PanelRow idiom), hover-trash deletes, "+ New tag key" emits.


func _click(pos: Vector2, double: bool = false) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.double_click = double
	return mb


func test_refresh_builds_one_row_per_key() -> void:
	var panel := TagsPanel.new()
	_mount(panel)
	var schema := TagSchema.new()
	schema.add_key("facing")
	schema.add_key("equip")
	panel.refresh(schema)
	assert_eq(panel._list.get_child_count(), 2)


func test_row_click_emits_key_edit_requested() -> void:
	var panel := TagsPanel.new()
	_mount(panel)
	var schema := TagSchema.new()
	schema.add_key("facing")
	panel.refresh(schema)
	var got: Array[String] = []
	panel.key_edit_requested.connect(func(k: String) -> void: got.append(k))
	var row: TagsPanel._Row = panel._list.get_child(0)
	row._gui_input(_click(Vector2(50, 8)))
	assert_eq(got, ["facing"] as Array[String])


func test_row_delete_pressed_emits_key_delete_requested() -> void:
	var panel := TagsPanel.new()
	_mount(panel)
	var schema := TagSchema.new()
	schema.add_key("facing")
	panel.refresh(schema)
	var got: Array[String] = []
	panel.key_delete_requested.connect(func(k: String) -> void: got.append(k))
	var row: TagsPanel._Row = panel._list.get_child(0)
	row.delete_pressed.emit()
	assert_eq(got, ["facing"] as Array[String])


func test_row_rename_emits_key_rename_requested() -> void:
	var panel := TagsPanel.new()
	_mount(panel)
	var schema := TagSchema.new()
	schema.add_key("facing")
	panel.refresh(schema)
	var got: Array = []
	panel.key_rename_requested.connect(func(old_key: String, new_key: String) -> void: got.append([old_key, new_key]))
	var row: TagsPanel._Row = panel._list.get_child(0)
	row.rename_committed.emit("direction")
	assert_eq(got, [["facing", "direction"]])


func test_new_key_button_emits_signal() -> void:
	var panel := TagsPanel.new()
	_mount(panel)
	var got: Array = []
	panel.new_key_requested.connect(func() -> void: got.append(1))
	var new_btn: Button = panel.get_child(panel.get_child_count() - 1)
	new_btn.pressed.emit()
	assert_eq(got, [1])


func test_right_reserved_w_reserves_space_for_placeholder_and_real_badges() -> void:
	var panel := TagsPanel.new()
	_mount(panel)
	var schema := TagSchema.new()
	schema.add_key("facing")
	panel.refresh(schema)
	var row: TagsPanel._Row = panel._list.get_child(0)
	assert_gt(row._right_reserved_w(), 0.0)  # "no values" placeholder badge still reserves width
	schema.add_value("facing", "north")
	panel.refresh(schema)
	await _await_frames()  # let the stale (queue_free()'d) row actually clear before re-fetching
	row = panel._list.get_child(0)
	assert_gt(row._right_reserved_w(), 0.0)
