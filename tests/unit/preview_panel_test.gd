extends "res://tests/framework/node_test_case.gd"
## PreviewPanel: zoom/rings/scale seeding, label/grid-size recompute, right-click context-menu
## checks, and view_changed emission on a submenu pick. _TiledPreview's _draw() itself isn't
## exercised — no visual assertion to make here; its crisp-edges _update_material() state (whether
## the SDF ShaderMaterial gets attached) is a plain state check, though, so that part is covered.


func _panel() -> PreviewPanel:
	return _mount(PreviewPanel.new())


func _checked_id(menu: PopupMenu) -> int:
	for i in menu.item_count:
		if menu.is_item_checked(i):
			return menu.get_item_id(i)
	return -1


func test_set_texture_updates_label_and_grid_size() -> void:
	var p := _panel()
	p.set_view(2, 1, 1)
	p.set_texture(ImageTexture.new(), 40)
	assert_contains(p._res_label.text, "40 × 40 px")
	assert_contains(p._zoom_label.text, "2×")
	assert_contains(p._tiles_label.text, "3×3")
	# 40 * zoom(2) * (2*rings(1)+1 = 3) = 240
	assert_eq(p._tiled.custom_minimum_size, Vector2(240, 240))


func test_set_view_checks_menu_items_and_recomputes_grid_with_zero_rings() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 40)
	p.set_view(4, 0, 2)
	assert_eq(_checked_id(p._zoom_menu), 4)
	assert_eq(_checked_id(p._tiling_menu), 0)
	assert_eq(_checked_id(p._resolution_menu), 2)
	# rings=0 -> single cell: 40*4*1 = 160
	assert_eq(p._tiled.custom_minimum_size, Vector2(160, 160))


func test_set_view_at_max_rings() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 10)
	p.set_view(1, 4, 1)
	# rings=4 -> 9x9: 10*1*9 = 90
	assert_eq(p._tiled.custom_minimum_size, Vector2(90, 90))


func test_zoom_menu_pick_emits_view_changed() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(zoom: int, rings: int, scale: int) -> void: got.append([zoom, rings, scale]))
	p._zoom_menu.id_pressed.emit(8)
	assert_eq(got, [[8, p._rings, p._render_scale]])
	assert_eq(_checked_id(p._zoom_menu), 8)


func test_tiling_menu_pick_emits_view_changed() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(zoom: int, rings: int, scale: int) -> void: got.append([zoom, rings, scale]))
	p._tiling_menu.id_pressed.emit(2)
	assert_eq(got, [[p._zoom, 2, p._render_scale]])
	assert_eq(_checked_id(p._tiling_menu), 2)


func test_resolution_menu_pick_emits_view_changed() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(zoom: int, rings: int, scale: int) -> void: got.append([zoom, rings, scale]))
	p._resolution_menu.id_pressed.emit(4)
	assert_eq(got, [[p._zoom, p._rings, 4]])
	assert_eq(p.get_render_scale(), 4)
	assert_eq(_checked_id(p._resolution_menu), 4)


func test_set_view_does_not_emit_view_changed() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(z: int, r: int, s: int) -> void: got.append([z, r, s]))
	p.set_view(4, 2, 4)
	assert_empty(got)


func test_default_view_is_single_tile_at_native_resolution() -> void:
	var p := _panel()
	assert_eq(p._zoom, 1)
	assert_eq(p._rings, 0)
	assert_eq(p._render_scale, 1)
	assert_eq(_checked_id(p._zoom_menu), 1)
	assert_eq(_checked_id(p._tiling_menu), 0)
	assert_eq(_checked_id(p._resolution_menu), 1)


func test_get_zoom_and_rings_reflect_current_view() -> void:
	var p := _panel()
	p.set_view(4, 2, 1)
	assert_eq(p.get_zoom(), 4)
	assert_eq(p.get_rings(), 2)


func test_get_render_scale_reflects_current_view() -> void:
	var p := _panel()
	p.set_view(1, 0, 8)
	assert_eq(p.get_render_scale(), 8)


func test_close_button_hidden_by_default() -> void:
	var p := _panel()
	assert_false(p._close_btn.visible)


func test_set_closable_shows_close_button() -> void:
	var p := _panel()
	p.set_closable(true)
	assert_true(p._close_btn.visible)


func test_close_button_press_emits_close_requested() -> void:
	var p := _panel()
	var got: Array = []
	p.close_requested.connect(func() -> void: got.append(true))
	p._close_btn.pressed.emit()
	assert_eq(got, [true])


func test_tiled_preview_has_ignore_mouse_filter_so_right_click_reaches_row() -> void:
	var p := _panel()
	assert_eq(p._tiled.mouse_filter, Control.MOUSE_FILTER_IGNORE)


func test_set_nearest_filter_true_sets_nearest_texture_filter() -> void:
	var p := _panel()
	p.set_nearest_filter(true)
	assert_eq(p._tiled.texture_filter, CanvasItem.TEXTURE_FILTER_NEAREST)


func test_set_nearest_filter_false_sets_linear_texture_filter() -> void:
	var p := _panel()
	p.set_nearest_filter(true)
	p.set_nearest_filter(false)
	assert_eq(p._tiled.texture_filter, CanvasItem.TEXTURE_FILTER_LINEAR)


func _wheel(up: bool) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	e.pressed = true
	return e


func test_zoom_label_wheel_up_cycles_to_next_option() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(z: int, r: int, s: int) -> void: got.append(z))
	p._zoom_label.gui_input.emit(_wheel(true))
	assert_eq(p.get_zoom(), 2)
	assert_eq(got, [2])


func test_zoom_label_wheel_down_clamps_at_minimum() -> void:
	var p := _panel()
	p._zoom_label.gui_input.emit(_wheel(false))
	assert_eq(p.get_zoom(), 1)


func test_zoom_label_wheel_up_clamps_at_maximum() -> void:
	var p := _panel()
	p.set_view(16, 0, 1)
	p._zoom_label.gui_input.emit(_wheel(true))
	assert_eq(p.get_zoom(), 16)


func test_tiles_label_wheel_up_cycles_rings() -> void:
	var p := _panel()
	p._tiles_label.gui_input.emit(_wheel(true))
	assert_eq(p.get_rings(), 1)


func test_res_label_wheel_up_cycles_render_scale() -> void:
	var p := _panel()
	p._res_label.gui_input.emit(_wheel(true))
	assert_eq(p.get_render_scale(), 2)


func test_set_texture_without_sdf_leaves_tile_material_null() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 40)
	assert_null(p._tiled.material)


func test_set_texture_with_sdf_attaches_shader_material() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 40, ImageTexture.new())
	assert_not_null(p._tiled.material)
	assert_true(p._tiled.material is ShaderMaterial)


func test_set_texture_dropping_sdf_afterward_clears_material() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 40, ImageTexture.new())
	p.set_texture(ImageTexture.new(), 40, null)
	assert_null(p._tiled.material)


func test_set_texture_with_light_tex_sets_shader_uniform() -> void:
	var p := _panel()
	var light_tex := ImageTexture.new()
	p.set_texture(ImageTexture.new(), 40, ImageTexture.new(), ImageTexture.new(), light_tex)
	var mat := p._tiled.material as ShaderMaterial
	assert_not_null(mat)
	assert_eq(mat.get_shader_parameter("light_tex"), light_tex)
