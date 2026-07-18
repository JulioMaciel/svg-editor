extends "res://tests/framework/test_case.gd"
## ShaderTileGridResize: neighbors() adjacency/fallback (mirrors canvas_resize_test.gd), apply()
## crop/pad top-left anchored, cloned not aliased.


func test_neighbors_middle_size_has_both() -> void:
	assert_eq(ShaderTileGridResize.neighbors(32), [16, 64])


func test_neighbors_smallest_size_has_only_bigger() -> void:
	assert_eq(ShaderTileGridResize.neighbors(8), [16])


func test_neighbors_largest_size_has_only_smaller() -> void:
	assert_eq(ShaderTileGridResize.neighbors(128), [64])


func test_neighbors_non_canonical_falls_back_to_all() -> void:
	assert_eq(ShaderTileGridResize.neighbors(40), [8, 16, 32, 64, 128])


func test_apply_grow_pads_new_cells_as_none() -> void:
	var g := ShaderTileGrid.new(2, 2)
	g.set_cell(0, 0, ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5))
	var out := ShaderTileGridResize.apply(g, 4, 4)
	assert_eq(out.width, 4)
	assert_eq(out.height, 4)
	assert_eq(out.cell(0, 0).shape, ShaderTileCell.Shape.SQUARE)
	assert_eq(out.cell(3, 3).shape, ShaderTileCell.Shape.NONE)


func test_apply_shrink_crops_dropped_cells() -> void:
	var g := ShaderTileGrid.new(4, 4)
	g.set_cell(3, 3, ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5))
	var out := ShaderTileGridResize.apply(g, 2, 2)
	assert_eq(out.width, 2)
	assert_eq(out.height, 2)


func test_apply_preserves_existing_cell_values_top_left_anchored() -> void:
	var g := ShaderTileGrid.new(2, 2)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.RECT, 0.3, 0.7, 0.1, Color.RED, 2)
	g.set_cell(1, 1, c)
	var out := ShaderTileGridResize.apply(g, 4, 4)
	assert_eq(out.cell(1, 1).shape, ShaderTileCell.Shape.RECT)
	assert_eq(out.cell(1, 1).size_x, 0.3)
	assert_eq(out.cell(1, 1).size_y, 0.7)
	assert_eq(out.cell(1, 1).recipe_id, 2)


func test_apply_same_size_is_noop_returns_same_instance() -> void:
	var g := ShaderTileGrid.new(4, 4)
	var out := ShaderTileGridResize.apply(g, 4, 4)
	assert_eq(out, g)


func test_apply_clones_cells_not_aliases() -> void:
	var g := ShaderTileGrid.new(2, 2)
	g.set_cell(0, 0, ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5))
	var out := ShaderTileGridResize.apply(g, 4, 4)
	out.cell(0, 0).shape = ShaderTileCell.Shape.CIRCLE
	assert_eq(g.cell(0, 0).shape, ShaderTileCell.Shape.SQUARE)
