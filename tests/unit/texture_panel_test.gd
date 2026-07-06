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


func test_edit_and_delete_buttons_are_hover_reveal_in_list_mode() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var row: TexturePanel._Row = panel._list.get_child(0)
	assert_false(row._edit_btn.visible)
	assert_false(row._del_btn.visible)
	row.mouse_entered.emit()
	assert_true(row._edit_btn.visible)
	assert_true(row._del_btn.visible)
	row.mouse_exited.emit()
	assert_false(row._edit_btn.visible)
	assert_false(row._del_btn.visible)


func test_edit_button_emits_recipe_edit_requested() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var got: Array = []
	panel.recipe_edit_requested.connect(func(rid: int) -> void: got.append(rid))
	var row: TexturePanel._Row = panel._list.get_child(0)
	var edit_btn: Button = row.get_child(3)  # thumb, label, rename LineEdit, edit, delete, menu
	edit_btn.pressed.emit()
	assert_eq(got, [id])


func test_rename_commit_emits_recipe_rename_requested() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var got: Array = []
	panel.recipe_rename_requested.connect(func(rid: int, name: String) -> void: got.append([rid, name]))
	var row: TexturePanel._Row = panel._list.get_child(0)
	row._begin_rename()
	row._on_rename_submitted("Wood")
	assert_eq(got, [[id, "Wood"]])


func test_rename_esc_cancels_without_emitting() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var emitted := false
	panel.recipe_rename_requested.connect(func(_rid: int, _name: String) -> void: emitted = true)
	var row: TexturePanel._Row = panel._list.get_child(0)
	row._begin_rename()
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	row._on_rename_input(esc)
	row._on_rename_blur()
	assert_false(emitted)
	assert_false(row._renaming)


func test_delete_button_emits_recipe_delete_requested() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var got: Array = []
	panel.recipe_delete_requested.connect(func(rid: int) -> void: got.append(rid))
	var row: TexturePanel._Row = panel._list.get_child(0)
	var del: Button = row.get_child(4)  # thumb, label, rename LineEdit, edit, delete, menu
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
	assert_true(row._is_active)


func test_set_active_highlights_matching_grid_tile_via_modulate() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	panel.set_display_settings(2, panel._size)  # grid mode (columns > 1)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_active(id)
	var tile: TexturePanel._Row = panel._grid.get_child(0)
	assert_eq(tile.modulate, ThemeProvider.COLOR_ACCENT)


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


func test_set_display_settings_switches_to_grid_container_with_columns() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_display_settings(3, TexturePanel.Size.MEDIUM)
	await _await_frames()  # row removal from the previous container is deferred (queue_free)
	assert_eq(panel._grid.columns, 3)
	assert_eq(panel._grid.get_child_count(), 1)
	assert_eq(panel._list.get_child_count(), 0)
	assert_eq(panel._scroll.get_child(0), panel._grid)
	panel.set_display_settings(1, TexturePanel.Size.LARGE)
	await _await_frames()
	assert_eq(panel._scroll.get_child(0), panel._list)
	assert_eq(panel._list.get_child_count(), 1)
	assert_eq(panel._grid.get_child_count(), 0)


func test_columns_and_size_are_independent() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_display_settings(4, TexturePanel.Size.SMALL)
	await _await_frames()
	assert_eq(panel._grid.columns, 4)
	var row: TexturePanel._Row = panel._grid.get_child(0)
	assert_eq(row._thumb.custom_minimum_size, Vector2(TexturePanel.SIZE_PX[TexturePanel.Size.SMALL], TexturePanel.SIZE_PX[TexturePanel.Size.SMALL]))
	# Same column count, different size — columns stay 4, only the thumb size changes.
	panel.set_display_settings(4, TexturePanel.Size.XLARGE)
	await _await_frames()
	assert_eq(panel._grid.columns, 4)
	row = panel._grid.get_child(0)
	assert_eq(row._thumb.custom_minimum_size, Vector2(TexturePanel.SIZE_PX[TexturePanel.Size.XLARGE], TexturePanel.SIZE_PX[TexturePanel.Size.XLARGE]))


func test_set_display_settings_does_not_emit_signal() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var emitted := false
	panel.display_settings_changed.connect(func(_c: int, _s: int) -> void: emitted = true)
	panel.set_display_settings(2, TexturePanel.Size.MEDIUM)
	assert_false(emitted)


func test_columns_dropdown_pick_emits_display_settings_changed() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var got: Array = []
	panel.display_settings_changed.connect(func(c: int, s: int) -> void: got.append([c, s]))
	var index := panel._columns_option.get_item_index(3)
	panel._on_columns_selected(index)
	assert_eq(got, [[3, TexturePanel.Size.LARGE]])


func test_size_dropdown_pick_emits_display_settings_changed() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var got: Array = []
	panel.display_settings_changed.connect(func(c: int, s: int) -> void: got.append([c, s]))
	var index := panel._size_option.get_item_index(TexturePanel.Size.SMALL)
	panel._on_size_selected(index)
	assert_eq(got, [[1, TexturePanel.Size.SMALL]])


func test_grid_row_hides_label_and_buttons_and_sets_tooltip() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_display_settings(2, TexturePanel.Size.LARGE)
	var row: TexturePanel._Row = panel._grid.get_child(0)
	assert_false(row._label.visible)
	assert_eq(row.tooltip_text, "Grass")
	assert_eq(row._thumb.custom_minimum_size, Vector2(TexturePanel.SIZE_PX[TexturePanel.Size.LARGE], TexturePanel.SIZE_PX[TexturePanel.Size.LARGE]))


func test_list_mode_keeps_label_visible_no_tooltip() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	var row: TexturePanel._Row = panel._list.get_child(0)
	assert_true(row._label.visible)
	assert_eq(row.tooltip_text, "")


func test_grid_row_right_click_edit_emits_recipe_edit_requested() -> void:
	var panel := TexturePanel.new()
	_mount(panel)
	var lib := TextureLibrary.new()
	var id := lib.add("Grass", Color.GREEN)
	panel.refresh(lib)
	panel.set_display_settings(2, TexturePanel.Size.LARGE)
	var row: TexturePanel._Row = panel._grid.get_child(0)
	var got: Array = []
	panel.recipe_edit_requested.connect(func(rid: int) -> void: got.append(rid))
	row._on_menu_id_pressed(TexturePanel._Row.MENU_EDIT)
	assert_eq(got, [id])
