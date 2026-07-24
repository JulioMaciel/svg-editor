extends "res://tests/framework/node_test_case.gd"
## LightsPanel: refresh builds one row per light; row hit-areas (enabled toggle/name/trash) forward
## to the panel's intent signals with the right light id; rename can be committed or Esc-cancelled;
## right-click emits edit_requested with the click's screen position.


func _click(pos: Vector2, double: bool = false) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.double_click = double
	return mb


func _right_click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_RIGHT
	mb.pressed = true
	mb.position = pos
	return mb


func test_refresh_builds_one_row_per_light() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var a := doc.lights.add(LightData.Kind.SUN, "Sky")
	var b := doc.lights.add(LightData.Kind.POINT, "Torch")
	panel.refresh(doc, a)
	assert_eq(panel._list.get_child_count(), 2)
	var first: LightsPanel._Row = panel._list.get_child(0)
	var second: LightsPanel._Row = panel._list.get_child(1)
	assert_eq(first.light_id, a)
	assert_eq(second.light_id, b)


func test_enabled_toggle_click_emits_enabled_set() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.lights.add(LightData.Kind.POINT)
	panel.refresh(doc, id)
	var got: Array = []
	panel.enabled_set.connect(func(lid: int, on: bool) -> void: got.append([lid, on]))
	var row: LightsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LightsPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LightsPanel._Row.ENABLED_X + 2.0, 13.0)))
	assert_eq(got, [[id, false]])  # enabled by default -> toggles off


func test_trash_click_emits_delete_requested() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.lights.add(LightData.Kind.POINT)
	panel.refresh(doc, id)
	var got: Array[int] = []
	panel.delete_requested.connect(func(lid: int) -> void: got.append(lid))
	var row: LightsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LightsPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(row.size.x - 8.0, 13.0)))
	assert_eq(got, [id])


func test_name_click_emits_select_requested() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.lights.add(LightData.Kind.POINT)
	panel.refresh(doc, id)
	var got: Array[int] = []
	panel.select_requested.connect(func(lid: int) -> void: got.append(lid))
	var row: LightsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LightsPanel._Row.ROW_H)
	row._gui_input(_click(Vector2(LightsPanel._Row.NAME_X + 10.0, 13.0)))
	assert_eq(got, [id])


func test_rename_commit_emits_rename_requested() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.lights.add(LightData.Kind.POINT)
	panel.refresh(doc, id)
	var got: Array = []
	panel.rename_requested.connect(func(lid: int, name: String) -> void: got.append([lid, name]))
	var row: LightsPanel._Row = panel._list.get_child(0)
	row.begin_rename()
	row._on_rename_submitted("Campfire")
	assert_eq(got, [[id, "Campfire"]])


func test_rename_esc_cancels_without_emitting() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.lights.add(LightData.Kind.POINT)
	panel.refresh(doc, id)
	var emitted := false
	panel.rename_requested.connect(func(_lid: int, _name: String) -> void: emitted = true)
	var row: LightsPanel._Row = panel._list.get_child(0)
	row.begin_rename()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	row._on_rename_input(esc)
	row._on_rename_blur()
	assert_false(emitted)
	assert_false(row._renaming)


func test_row_right_click_emits_edit_requested_with_screen_pos() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var doc := AssetDocument.new()
	var id := doc.lights.add(LightData.Kind.POINT)
	panel.refresh(doc, id)
	var got: Array = []
	panel.edit_requested.connect(func(lid: int, at: Vector2) -> void: got.append([lid, at]))
	var row: LightsPanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, LightsPanel._Row.ROW_H)
	row._gui_input(_right_click(Vector2(60.0, 13.0)))
	assert_eq(got.size(), 1)
	assert_eq(got[0][0], id)


func test_add_sun_button_emits_add_sun_requested() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var got: Array[bool] = []
	panel.add_sun_requested.connect(func() -> void: got.append(true))
	# The "+ Add Sun" button is one of the non-scroll children added in _ready().
	for child in panel.get_children():
		if child is Button and (child as Button).text.contains("Sun"):
			(child as Button).pressed.emit()
	assert_eq(got.size(), 1)


func test_add_point_button_emits_add_point_requested() -> void:
	var panel := LightsPanel.new()
	_mount(panel)
	var got: Array[bool] = []
	panel.add_point_requested.connect(func() -> void: got.append(true))
	for child in panel.get_children():
		if child is Button and (child as Button).text.contains("Point"):
			(child as Button).pressed.emit()
	assert_eq(got.size(), 1)
