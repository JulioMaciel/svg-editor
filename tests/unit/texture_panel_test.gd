extends "res://tests/framework/node_test_case.gd"
## TexturePanel: refresh builds one row per recipe; row click selects, trash deletes; the add row
## emits recipe_add_requested with its entered fields (or is a no-op on an empty name).


func _click(pos: Vector2) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = pos
	return mb


func test_refresh_builds_one_row_per_recipe() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	lib.add("Wood", Color(0.4, 0.25, 0.1))
	panel.refresh(lib)
	assert_eq(panel._list.get_child_count(), 2)


func test_row_click_emits_recipe_selected() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var got: Array = []
	panel.recipe_selected.connect(func(rid: int) -> void: got.append(rid))
	var row: TexturePanel._Row = panel._list.get_child(0)
	row._gui_input(_click(Vector2(50, 8)))
	assert_eq(got, [id])


func test_delete_button_emits_recipe_delete_requested() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var got: Array = []
	panel.recipe_delete_requested.connect(func(rid: int) -> void: got.append(rid))
	var row: TexturePanel._Row = panel._list.get_child(0)
	var del: Button = row.get_child(row.get_child_count() - 1)
	del.pressed.emit()
	assert_eq(got, [id])


func test_add_button_emits_recipe_add_requested_with_fields() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	panel._name_edit.text = "Stone"
	panel._color_btn.color = Color.GRAY
	panel._tiling_spin.value = 64
	var got: Array = []
	panel.recipe_add_requested.connect(func(n: String, c: Color, t: float) -> void: got.append([n, c, t]))
	panel._on_add_pressed()
	assert_eq(got, [["Stone", Color.GRAY, 64.0]])


func test_add_button_ignores_empty_name() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	panel._name_edit.text = "   "
	var got: Array = []
	panel.recipe_add_requested.connect(func(_n: String, _c: Color, _t: float) -> void: got.append(1))
	panel._on_add_pressed()
	assert_empty(got)


func test_set_active_highlights_matching_row() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_active(id)
	var row: TexturePanel._Row = panel._list.get_child(0)
	assert_eq(row.modulate, ThemeProvider.COLOR_ACCENT)
