extends "res://tests/framework/node_test_case.gd"
## PreviewPanel: zoom/rings seeding, label/grid-size recompute, and view_changed emission on a
## preset-button press. _TiledPreview's _draw() itself isn't exercised — no visual assertion to
## make here.


func _panel() -> PreviewPanel:
	return _mount(PreviewPanel.new())


func test_set_texture_updates_label_and_grid_size() -> void:
	var p := _panel()
	p.set_view(2, 1)
	p.set_texture(ImageTexture.new(), 40)
	assert_contains(p._size_label.text, "40 × 40 px")
	assert_contains(p._size_label.text, "2×")
	assert_contains(p._size_label.text, "3×3")
	# 40 * zoom(2) * (2*rings(1)+1 = 3) = 240
	assert_eq(p._tiled.custom_minimum_size, Vector2(240, 240))


func test_set_view_highlights_buttons_and_recomputes_grid_with_zero_rings() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 40)
	p.set_view(4, 0)
	assert_true((p._zoom_buttons[4] as Button).button_pressed)
	assert_true((p._ring_buttons[0] as Button).button_pressed)
	# rings=0 -> single cell: 40*4*1 = 160
	assert_eq(p._tiled.custom_minimum_size, Vector2(160, 160))


func test_set_view_at_max_rings() -> void:
	var p := _panel()
	p.set_texture(ImageTexture.new(), 10)
	p.set_view(1, 4)
	# rings=4 -> 9x9: 10*1*9 = 90
	assert_eq(p._tiled.custom_minimum_size, Vector2(90, 90))


func test_zoom_button_press_emits_view_changed() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(zoom: int, rings: int) -> void: got.append([zoom, rings]))
	(p._zoom_buttons[8] as Button).pressed.emit()
	assert_eq(got, [[8, p._rings]])


func test_rings_button_press_emits_view_changed() -> void:
	var p := _panel()
	var got: Array = []
	p.view_changed.connect(func(zoom: int, rings: int) -> void: got.append([zoom, rings]))
	(p._ring_buttons[2] as Button).pressed.emit()
	assert_eq(got, [[p._zoom, 2]])


func test_set_view_does_not_emit_view_changed() -> void:
	var p := _panel()
	var emitted := false
	p.view_changed.connect(func(_z: int, _r: int) -> void: emitted = true)
	p.set_view(4, 2)
	assert_false(emitted)


func test_default_view_is_single_tile() -> void:
	var p := _panel()
	assert_eq(p._zoom, 1)
	assert_eq(p._rings, 0)
	assert_true((p._zoom_buttons[1] as Button).button_pressed)
	assert_true((p._ring_buttons[0] as Button).button_pressed)
