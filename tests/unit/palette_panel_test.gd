extends "res://tests/framework/node_test_case.gd"
## PalettePanel: refresh builds one row per Palette color entry; a plain row click emits
## color_selected, clicking the swatch emits swatch_edit_requested, trash emits delete_requested,
## rename commits emit rename_requested.


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func test_refresh_builds_one_row_per_color() -> void:
	var panel := PalettePanel.new()
	_mount(panel)
	var palette := Palette.new()
	palette.add_color("wood", Color.RED)
	palette.add_color("trim", Color.BLUE)
	panel.refresh(palette, -1)
	assert_eq(panel._list.get_child_count(), 2)


func test_row_click_emits_color_selected() -> void:
	var panel := PalettePanel.new()
	_mount(panel)
	var palette := Palette.new()
	var e := palette.add_color("wood", Color.RED)
	panel.refresh(palette, -1)
	var got: Array[int] = []
	panel.color_selected.connect(func(id: int) -> void: got.append(id))
	var row: PalettePanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(60.0, 13.0)))  # past the swatch, on the name area
	assert_eq(got, [e.id])


func test_swatch_click_emits_swatch_edit_requested() -> void:
	var panel := PalettePanel.new()
	_mount(panel)
	var palette := Palette.new()
	var e := palette.add_color("wood", Color.RED)
	panel.refresh(palette, -1)
	var got: Array[int] = []
	panel.swatch_edit_requested.connect(func(id: int, _at: Vector2) -> void: got.append(id))
	var row: PalettePanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(PalettePanel._Row.SWATCH_X + 2.0, 13.0)))
	assert_eq(got, [e.id])


func test_trash_click_emits_delete_requested() -> void:
	var panel := PalettePanel.new()
	_mount(panel)
	var palette := Palette.new()
	var e := palette.add_color("wood", Color.RED)
	panel.refresh(palette, -1)
	var got: Array[int] = []
	panel.delete_requested.connect(func(id: int) -> void: got.append(id))
	var row: PalettePanel._Row = panel._list.get_child(0)
	row.size = Vector2(200.0, PanelRow.ROW_H)
	row._gui_input(_click(Vector2(row.size.x - 8.0, 13.0)))
	assert_eq(got, [e.id])


func test_rename_commit_emits_rename_requested() -> void:
	var panel := PalettePanel.new()
	_mount(panel)
	var palette := Palette.new()
	var e := palette.add_color("wood", Color.RED)
	panel.refresh(palette, -1)
	var got: Array = []
	panel.rename_requested.connect(func(id: int, new_name: String) -> void: got.append([id, new_name]))
	var row: PalettePanel._Row = panel._list.get_child(0)
	row.begin_rename()
	row._on_rename_submitted("dark_wood")
	assert_eq(got, [[e.id, "dark_wood"]])
