extends "res://tests/framework/node_test_case.gd"
## TexturePanel: refresh builds one row per recipe; row click selects, edit/trash buttons emit
## their requests, "New texture…" emits new_texture_requested.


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


func test_edit_button_emits_recipe_edit_requested() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var got: Array = []
	panel.recipe_edit_requested.connect(func(rid: int) -> void: got.append(rid))
	var row: TexturePanel._Row = panel._list.get_child(0)
	var edit_btn: Button = row.get_child(2)
	edit_btn.pressed.emit()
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


func test_new_texture_button_emits_signal() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var got: Array = []
	panel.new_texture_requested.connect(func() -> void: got.append(1))
	# the "New texture…" button is the panel's last child (after the header/divider/list)
	var new_btn: Button = panel.get_child(panel.get_child_count() - 1)
	new_btn.pressed.emit()
	assert_eq(got, [1])


func test_set_active_highlights_matching_row() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_active(id)
	var row: TexturePanel._Row = panel._list.get_child(0)
	assert_eq(row.modulate, ThemeProvider.COLOR_ACCENT)


## Without a baker wired, a row's thumbnail falls back to a flat marker-color fill (no GPU bake
## requested) — covers the dock's first-paint state before set_baker() is ever called.
func test_row_falls_back_to_marker_color_without_baker() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var row: TexturePanel._Row = panel._list.get_child(0)
	assert_eq(row._thumb.fallback, Color.GREEN)
	assert_null(row._thumb.texture)


## set_texture pushes a texture into the row's thumbnail — the same call _on_baked makes once a
## background bake lands.
func test_row_set_texture_updates_thumb() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var row: TexturePanel._Row = panel._list.get_child(0)
	var tex := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	row.set_texture(tex)
	assert_eq(row._thumb.texture, tex)


## refresh() indexes every row by recipe id so a later baked() signal can find the right row.
func test_refresh_tracks_rows_by_recipe_id() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	assert_eq(panel._rows_by_id.keys(), [id])
	assert_eq(panel._rows_by_id[id], panel._list.get_child(0))
