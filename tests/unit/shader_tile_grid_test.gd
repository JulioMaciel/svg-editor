extends "res://tests/framework/test_case.gd"
## ShaderTileGrid: cell storage, wraparound neighbor lookup, JSON round-trip.


func test_new_grid_defaults_every_cell_to_none() -> void:
	var g := ShaderTileGrid.new(4, 3)
	assert_eq(g.width, 4)
	assert_eq(g.height, 3)
	for y in g.height:
		for x in g.width:
			assert_eq(g.cell(x, y).shape, ShaderTileCell.Shape.NONE)


func test_set_and_get_cell() -> void:
	var g := ShaderTileGrid.new(4, 4)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5)
	g.set_cell(1, 2, c)
	assert_eq(g.cell(1, 2).shape, ShaderTileCell.Shape.CIRCLE)
	assert_eq(g.cell(0, 0).shape, ShaderTileCell.Shape.NONE)


func test_in_bounds() -> void:
	var g := ShaderTileGrid.new(4, 4)
	assert_true(g.in_bounds(0, 0))
	assert_true(g.in_bounds(3, 3))
	assert_false(g.in_bounds(-1, 0))
	assert_false(g.in_bounds(4, 0))


func test_wrapped_cell_wraps_negative_and_overflow_indices() -> void:
	var g := ShaderTileGrid.new(4, 4)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5)
	g.set_cell(0, 0, c)
	assert_eq(g.wrapped_cell(4, 0).shape, ShaderTileCell.Shape.SQUARE)
	assert_eq(g.wrapped_cell(-4, 0).shape, ShaderTileCell.Shape.SQUARE)
	assert_eq(g.wrapped_cell(0, 4).shape, ShaderTileCell.Shape.SQUARE)
	assert_eq(g.wrapped_cell(-1, -1).shape, g.cell(3, 3).shape)


func test_neighbor_cell_wraps_when_tiling() -> void:
	var g := ShaderTileGrid.new(4, 4)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5)
	g.set_cell(0, 0, c)
	assert_eq(g.neighbor_cell(4, 0, true).shape, ShaderTileCell.Shape.SQUARE)
	assert_eq(g.neighbor_cell(-1, -1, true).shape, g.cell(3, 3).shape)


func test_neighbor_cell_returns_none_out_of_range_when_not_tiling() -> void:
	var g := ShaderTileGrid.new(4, 4)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5)
	g.set_cell(0, 0, c)
	assert_eq(g.neighbor_cell(4, 0, false).shape, ShaderTileCell.Shape.NONE)
	assert_eq(g.neighbor_cell(-1, 0, false).shape, ShaderTileCell.Shape.NONE)


func test_neighbor_cell_returns_real_cell_in_range_when_not_tiling() -> void:
	var g := ShaderTileGrid.new(4, 4)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5)
	g.set_cell(2, 2, c)
	assert_eq(g.neighbor_cell(2, 2, false).shape, ShaderTileCell.Shape.CIRCLE)


func test_json_round_trip() -> void:
	var g := ShaderTileGrid.new(2, 2)
	g.set_cell(0, 0, ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5, 0.0, Color.RED))
	g.set_cell(1, 1, ShaderTileCell.new(ShaderTileCell.Shape.RECT, 0.3, 0.9, 0.1, Color.WHITE, 5))
	var g2 := ShaderTileGrid.from_json(g.to_json())
	assert_eq(g2.width, 2)
	assert_eq(g2.height, 2)
	assert_eq(g2.cell(0, 0).shape, ShaderTileCell.Shape.CIRCLE)
	assert_eq(g2.cell(0, 0).color, Color.RED)
	assert_eq(g2.cell(1, 1).recipe_id, 5)


func test_from_json_defaults_on_missing_fields() -> void:
	var g := ShaderTileGrid.from_json({})
	assert_eq(g.width, 8)
	assert_eq(g.height, 8)
	assert_eq(g.cell(0, 0).shape, ShaderTileCell.Shape.NONE)


func test_to_shape_image_matches_each_cells_encoding() -> void:
	var g := ShaderTileGrid.new(2, 1)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.4, 0.6, 0.25)
	g.set_cell(1, 0, c)
	var img := g.to_shape_image()
	assert_eq(img.get_width(), 2)
	assert_eq(img.get_height(), 1)
	assert_eq(img.get_pixel(0, 0), ShaderTileCell.new().encode_shape_texel())
	assert_eq(img.get_pixel(1, 0), c.encode_shape_texel())


func test_to_color_image_matches_each_cells_encoding() -> void:
	var g := ShaderTileGrid.new(2, 1)
	var c := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5, 0.0, Color.WHITE, 3)
	g.set_cell(1, 0, c)
	var img := g.to_color_image()
	assert_eq(img.get_pixel(0, 0), ShaderTileCell.new().encode_color_texel())
	assert_eq(img.get_pixel(1, 0), c.encode_color_texel())
