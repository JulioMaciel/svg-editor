extends "res://tests/framework/node_test_case.gd"
## OutlinePanel: refresh builds one row per style; a single click OR a double-click both open the
## style editor (style_edit_requested) — templates-only, no "active"/apply concept. "New style…"
## emits new_style_requested. Delete is a PanelRow hover-reveal trash glyph on the row itself (F10)
## — see also ColorEditPopup's own "Delete style" button (color_edit_popup_test.gd).


func _click(pos: Vector2, double: bool = false) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	mb.double_click = double
	return mb


func test_refresh_builds_one_row_per_style() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var lib := OutlineStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 0.2)
	lib.add("Thick", Color.RED, 0.6)
	panel.refresh(lib)
	assert_eq(panel._list.get_child_count(), 2)


func test_row_click_emits_style_edit_requested() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 0.2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_edit_requested.connect(func(sid: int) -> void: got.append(sid))
	var row: OutlinePanel._Row = panel._list.get_child(0)
	row._gui_input(_click(Vector2(50, 8)))
	assert_eq(got, [id])


func test_double_click_also_emits_style_edit_requested() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 0.2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_edit_requested.connect(func(sid: int) -> void: got.append(sid))
	var row: OutlinePanel._Row = panel._list.get_child(0)
	row._gui_input(_click(Vector2(50, 8), true))
	assert_eq(got, [id])


func test_new_style_button_emits_signal() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var got: Array = []
	panel.new_style_requested.connect(func() -> void: got.append(1))
	# the "New style…" button is the panel's last child (after the list)
	var new_btn: Button = panel.get_child(panel.get_child_count() - 1)
	new_btn.pressed.emit()
	assert_eq(got, [1])


func test_row_delete_pressed_emits_style_delete_requested() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var lib := OutlineStyleLibrary.new()
	var id := lib.add("Outline", Color.BLACK, 0.2)
	panel.refresh(lib)
	var got: Array = []
	panel.style_delete_requested.connect(func(sid: int) -> void: got.append(sid))
	var row: OutlinePanel._Row = panel._list.get_child(0)
	row.delete_pressed.emit()
	assert_eq(got, [id])


func test_row_preview_matches_style_color_and_width() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var lib := OutlineStyleLibrary.new()
	lib.add("Outline", Color.GREEN, 0.5)
	panel.refresh(lib)
	var row: OutlinePanel._Row = panel._list.get_child(0)
	assert_eq(row._preview.color, Color.GREEN)
	assert_eq(row._preview.width, 0.5)


func test_row_not_renameable_in_place() -> void:
	var panel := OutlinePanel.new()
	_mount(panel)
	var lib := OutlineStyleLibrary.new()
	lib.add("Outline", Color.BLACK, 0.2)
	panel.refresh(lib)
	var row: OutlinePanel._Row = panel._list.get_child(0)
	assert_false(row._rename_enabled())
