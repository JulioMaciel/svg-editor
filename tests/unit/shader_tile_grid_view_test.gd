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
