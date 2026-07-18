extends "res://tests/framework/node_test_case.gd"
## ShaderTileGridView: brush-paint/erase logic — the interactive core that's independent of actual
## mouse input plumbing (already covered end-to-end by _PaintArea's own click->cell math, exercised
## indirectly here through _on_cell_clicked/_on_cell_right_clicked).


func _view_with_asset() -> Dictionary:
	var view := ShaderTileGridView.new()
	_mount(view)
	var asset := ShaderTileAsset.new(1, "Test", ShaderTileGrid.new(2, 2))
	view.load_asset(asset)
	return {"view": view, "asset": asset}


func test_load_asset_sizes_paint_area_to_grid_dims() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	assert_eq(view._paint_area._grid_w, 2)
	assert_eq(view._paint_area._grid_h, 2)


func test_click_paints_current_brush_onto_the_clicked_cell() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	view._brush_shape = ShaderTileCell.Shape.CIRCLE
	view._size_x_spin.value = 0.6
	view._size_y_spin.value = 0.7
	view._rotation_spin.value = 0.25
	view._brush_color = Color.RED
	view._on_cell_clicked(1, 0)
	var c := asset.grid.cell(1, 0)
	assert_eq(c.shape, ShaderTileCell.Shape.CIRCLE)
	assert_eq(c.size_x, 0.6)
	assert_eq(c.size_y, 0.7)
	assert_eq(c.rotation, 0.25)
	assert_eq(c.color, Color.RED)
	assert_eq(c.recipe_id, -1)
	# untouched cell stays NONE
	assert_eq(asset.grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)


func test_click_emits_changed_with_the_assets_id() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var got: Array = []
	view.changed.connect(func(id: int) -> void: got.append(id))
	view._on_cell_clicked(0, 0)
	assert_eq(got, [1])


func test_right_click_erases_a_painted_cell() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	view._on_cell_clicked(0, 0)
	assert_ne(asset.grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)
	view._on_cell_right_clicked(0, 0)
	assert_eq(asset.grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)


func test_clear_drops_the_loaded_asset_so_clicks_are_a_no_op() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	view.clear()
	assert_eq(view._paint_area._grid_w, 0)
	view._on_cell_clicked(0, 0)  # must not crash with no asset loaded


func test_click_emits_about_to_change_before_mutating_the_cell() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	var shape_at_signal_time: Array = []  # Array (reference type) so the lambda's write is visible here
	view.about_to_change.connect(func(_id: int) -> void: shape_at_signal_time.append(asset.grid.cell(0, 0).shape))
	view._on_cell_clicked(0, 0)
	assert_eq(shape_at_signal_time, [ShaderTileCell.Shape.NONE])  # still unmutated when the signal fired
	assert_ne(asset.grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)  # mutated by the time the call returns


func test_right_click_also_emits_about_to_change_first() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var order: Array = []
	view.about_to_change.connect(func(_id: int) -> void: order.append("about_to_change"))
	view.changed.connect(func(_id: int) -> void: order.append("changed"))
	view._on_cell_right_clicked(0, 0)
	assert_eq(order, ["about_to_change", "changed"])


func test_set_texture_library_populates_fill_dropdown() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN, 16.0)
	lib.add("Stone", Color.GRAY, 16.0)
	view.set_texture_library(lib)
	assert_eq(view._recipe_option.item_count, 3)  # "Flat color" + 2 recipes


## Regression: set_texture_library re-derives _brush_recipe_id from whatever was previously
## selected — with no prior recipe chosen (still -1, the flat default), it must stay -1 after
## repopulating the dropdown, not silently become 0 (see test_selecting_a_flat_cell... above for the
## underlying OptionButton id quirk).
func test_set_texture_library_keeps_flat_default_when_previously_unset() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var lib := TextureLibrary.new()
	lib.add("Grass", Color.GREEN, 16.0)
	view.set_texture_library(lib)
	assert_eq(view._brush_recipe_id, -1)


## Regression: Godot's OptionButton silently reinterprets add_item("Flat color", -1)'s explicit -1
## as "auto-assign," so it actually gets real id 0, not -1 — get_item_index(-1) always misses.
## Selecting/inspecting a flat (recipe_id == -1) cell must not corrupt _brush_recipe_id to 0, or the
## next painted cell gets stamped with a recipe id nothing resolves (magenta in the shader).
func test_selecting_a_flat_cell_keeps_brush_recipe_id_negative_one() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	view._on_cell_clicked(0, 0)  # a normal flat-color paint, recipe_id stays -1
	view._on_cell_selected(0, 0)
	assert_eq(view._brush_recipe_id, -1)
	view._on_cell_clicked(1, 1)
	assert_eq(asset.grid.cell(1, 1).recipe_id, -1)


func test_current_selected_recipe_id_defaults_to_flat() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	assert_eq(view._current_selected_recipe_id(), -1)


func test_on_cell_selected_loads_existing_values_without_mutating_grid() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	asset.grid.set_cell(1, 0, ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.6, 0.7, 0.25, Color.RED))
	view._on_cell_selected(1, 0)
	assert_eq(view._size_x_spin.value, 0.6)
	assert_eq(view._size_y_spin.value, 0.7)
	assert_eq(view._rotation_spin.value, 0.25)
	assert_eq(view._color_btn.color, Color.RED)
	assert_eq(view._brush_color, Color.RED)
	assert_true(view._shape_buttons[ShaderTileCell.Shape.CIRCLE].button_pressed)
	assert_eq(view._brush_shape, ShaderTileCell.Shape.CIRCLE)
	# never mutates the grid — selecting is inspect-only
	assert_eq(asset.grid.cell(1, 0).shape, ShaderTileCell.Shape.CIRCLE)
	assert_eq(asset.grid.cell(0, 0).shape, ShaderTileCell.Shape.NONE)


func test_selecting_non_rect_shape_hides_size_y_row() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	asset.grid.set_cell(0, 0, ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5))
	view._on_cell_selected(0, 0)
	assert_false(view._size_y_row.visible)


func test_selecting_rect_shape_shows_size_y_row() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var asset: ShaderTileAsset = d["asset"]
	asset.grid.set_cell(0, 0, ShaderTileCell.new(ShaderTileCell.Shape.RECT, 0.5, 0.5))
	view._on_cell_selected(0, 0)
	assert_true(view._size_y_row.visible)


func _press(pos: Vector2, pressed: bool) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	return mb


func _move(pos: Vector2) -> InputEventMouseMotion:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	return mm


func test_press_release_without_move_emits_cell_selected_not_painted() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var painted: Array = []
	var selected: Array = []
	view._paint_area.cell_painted.connect(func(x: int, y: int) -> void: painted.append(Vector2i(x, y)))
	view._paint_area.cell_selected.connect(func(x: int, y: int) -> void: selected.append(Vector2i(x, y)))
	view._paint_area._gui_input(_press(Vector2(5, 5), true))
	view._paint_area._gui_input(_press(Vector2(5, 5), false))
	assert_eq(selected, [Vector2i(0, 0)])
	assert_empty(painted)


func test_press_and_move_emits_cell_painted() -> void:
	var d := _view_with_asset()
	var view: ShaderTileGridView = d["view"]
	var painted: Array = []
	var selected: Array = []
	view._paint_area.cell_painted.connect(func(x: int, y: int) -> void: painted.append(Vector2i(x, y)))
	view._paint_area.cell_selected.connect(func(x: int, y: int) -> void: selected.append(Vector2i(x, y)))
	view._paint_area._gui_input(_press(Vector2(5, 5), true))
	view._paint_area._gui_input(_move(Vector2(40, 5)))  # crosses into the next cell (CELL_PX=32)
	view._paint_area._gui_input(_press(Vector2(40, 5), false))
	assert_not_empty(painted)
	assert_empty(selected)
