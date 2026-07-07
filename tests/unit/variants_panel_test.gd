extends "res://tests/framework/node_test_case.gd"
## VariantsPanel: refresh builds a pinned File row (index 0, for AssetDocument.tags) followed by
## one row per DocumentCanvas; a variant row click emits select_requested, trash emits
## delete_requested, rename commits emit rename_requested. The File row shares the same tag
## dot/chip drawing but rejects rename/delete and emits file_tags_requested instead of
## tags_requested.


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func test_refresh_builds_file_row_plus_one_row_per_canvas() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	doc.add_canvas("north")
	panel.refresh(doc, doc.active_canvas_id)
	assert_eq(panel._list.get_child_count(), 3)  # File row + 2 canvases


func test_file_row_is_first_and_rejects_rename_and_delete() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	panel.refresh(doc, doc.active_canvas_id)
	var row: VariantsPanel._Row = panel._list.get_child(0)
	assert_false(row._rename_enabled())
	assert_false(row._show_trash())


func test_file_row_tag_icon_click_emits_file_tags_requested() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	panel.refresh(doc, doc.active_canvas_id)
	var got: Array = []
	panel.file_tags_requested.connect(func(_at: Vector2) -> void: got.append(1))
	var select_got: Array[int] = []
	panel.select_requested.connect(func(id: int) -> void: select_got.append(id))
	var row: VariantsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	var tag_rect := row._tag_rect()
	row._gui_input(_click(tag_rect.get_center()))
	assert_eq(got, [1])
	assert_empty(select_got)


func test_row_click_emits_select_requested() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var c2 := doc.add_canvas("north")
	panel.refresh(doc, doc.active_canvas_id)
	var got: Array[int] = []
	panel.select_requested.connect(func(id: int) -> void: got.append(id))
	var row: VariantsPanel._Row = panel._list.get_child(2)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(30.0, 13.0)))
	assert_eq(got, [c2.id])


func test_trash_click_emits_delete_requested() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.canvases[0].id
	panel.refresh(doc, id)
	var got: Array[int] = []
	panel.delete_requested.connect(func(cid: int) -> void: got.append(cid))
	var row: VariantsPanel._Row = panel._list.get_child(1)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(row.size.x - 8.0, 13.0)))
	assert_eq(got, [id])


func test_rename_commit_emits_rename_requested() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.canvases[0].id
	panel.refresh(doc, id)
	var got: Array = []
	panel.rename_requested.connect(func(cid: int, new_name: String) -> void: got.append([cid, new_name]))
	var row: VariantsPanel._Row = panel._list.get_child(1)
	row.begin_rename()
	row._on_rename_submitted("east")
	assert_eq(got, [[id, "east"]])


func test_tag_icon_click_emits_tags_requested_not_select() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.canvases[0].id
	panel.refresh(doc, id)
	var tag_got: Array[int] = []
	var select_got: Array[int] = []
	panel.tags_requested.connect(func(cid: int, _at: Vector2) -> void: tag_got.append(cid))
	panel.select_requested.connect(func(cid: int) -> void: select_got.append(cid))
	var row: VariantsPanel._Row = panel._list.get_child(1)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	var tag_rect := row._tag_rect()
	row._gui_input(_click(tag_rect.get_center()))
	assert_eq(tag_got, [id])
	assert_empty(select_got)


func test_right_reserved_w_grows_only_once_tagged() -> void:
	var panel := VariantsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.canvases[0].id
	panel.refresh(doc, id)
	var row: VariantsPanel._Row = panel._list.get_child(1)
	var untagged_w := row._right_reserved_w()
	assert_eq(untagged_w, VariantsPanel._Row.TAG_ICON_W)
	doc.canvases[0].tags["facing"] = "north"
	panel.refresh(doc, id)
	await _await_frames()  # let the stale (queue_free()'d) row actually clear before re-fetching
	row = panel._list.get_child(1)
	assert_gt(row._right_reserved_w(), untagged_w)
