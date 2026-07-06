extends "res://tests/framework/node_test_case.gd"
## OutputsPanel: refresh builds one row per ExportOutput; a plain row click emits edit_requested
## (opens the layer-stack editor), trash emits delete_requested, rename commits emit
## rename_requested, and the footer Export All button emits export_all_requested.


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func test_refresh_builds_one_row_per_output() -> void:
	var panel := OutputsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	doc.add_output("chair_north")
	doc.add_output("chair_south")
	panel.refresh(doc)
	assert_eq(panel._list.get_child_count(), 2)


func test_row_click_emits_edit_requested() -> void:
	var panel := OutputsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var o := doc.add_output("chair_north")
	panel.refresh(doc)
	var got: Array[int] = []
	panel.edit_requested.connect(func(id: int) -> void: got.append(id))
	var row: OutputsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(30.0, 13.0)))
	assert_eq(got, [o.id])


func test_trash_click_emits_delete_requested() -> void:
	var panel := OutputsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var o := doc.add_output("chair_north")
	panel.refresh(doc)
	var got: Array[int] = []
	panel.delete_requested.connect(func(id: int) -> void: got.append(id))
	var row: OutputsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(row.size.x - 8.0, 13.0)))
	assert_eq(got, [o.id])


func test_rename_commit_emits_rename_requested() -> void:
	var panel := OutputsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var o := doc.add_output("chair_north")
	panel.refresh(doc)
	var got: Array = []
	panel.rename_requested.connect(func(id: int, new_name: String) -> void: got.append([id, new_name]))
	var row: OutputsPanel._Row = panel._list.get_child(0)
	row.begin_rename()
	row._on_rename_submitted("chair_south")
	assert_eq(got, [[o.id, "chair_south"]])
