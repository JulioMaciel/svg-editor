extends "res://tests/framework/test_case.gd"
## ShaderTileCell: plain fields + texel encode/decode + JSON round-trip.

const _EPS := 1.0 / 255.0 + 0.0001


func test_json_round_trip_flat_color() -> void:
	var c := ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 0.5, 0.5, 0.25, Color(0.2, 0.4, 0.6, 1.0))
	var d := c.to_json()
	var c2 := ShaderTileCell.from_json(d)
	assert_eq(c2.shape, ShaderTileCell.Shape.CIRCLE)
	assert_eq(c2.size_x, 0.5)
	assert_eq(c2.size_y, 0.5)
	assert_eq(c2.rotation, 0.25)
	assert_eq(c2.color, Color(0.2, 0.4, 0.6, 1.0))
	assert_eq(c2.recipe_id, -1)


func test_json_round_trip_recipe_link() -> void:
	var c := ShaderTileCell.new(ShaderTileCell.Shape.RECT, 0.3, 0.8, 0.0, Color.WHITE, 7)
	var c2 := ShaderTileCell.from_json(c.to_json())
	assert_eq(c2.recipe_id, 7)
	assert_eq(c2.shape, ShaderTileCell.Shape.RECT)


func test_from_json_defaults_on_missing_fields() -> void:
	var c := ShaderTileCell.from_json({})
	assert_eq(c.shape, ShaderTileCell.Shape.NONE)
	assert_eq(c.size_x, 0.5)
	assert_eq(c.size_y, 0.5)
	assert_eq(c.rotation, 0.0)
	assert_eq(c.recipe_id, -1)
	assert_eq(c.color, Color.WHITE)


func test_texel_round_trip_flat_color() -> void:
	var c := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.4, 0.6, 0.75, Color(0.1, 0.9, 0.3, 1.0))
	var shape_texel := c.encode_shape_texel()
	var color_texel := c.encode_color_texel()
	var back := ShaderTileCell.decode(shape_texel, color_texel)
	assert_eq(back.shape, ShaderTileCell.Shape.SQUARE)
	assert_lt(absf(back.size_x - 0.4), _EPS)
	assert_lt(absf(back.size_y - 0.6), _EPS)
	assert_lt(absf(back.rotation - 0.75), _EPS)
	assert_eq(back.recipe_id, -1)
	assert_lt(absf(back.color.r - 0.1), _EPS)
	assert_lt(absf(back.color.g - 0.9), _EPS)
	assert_lt(absf(back.color.b - 0.3), _EPS)


func test_texel_round_trip_recipe_link() -> void:
	var c := ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 1.0, 1.0, 0.0, Color.WHITE, 42)
	var back := ShaderTileCell.decode(c.encode_shape_texel(), c.encode_color_texel())
	assert_eq(back.recipe_id, 42)
	assert_eq(back.shape, ShaderTileCell.Shape.CIRCLE)


func test_color_texel_alpha_is_mode_flag() -> void:
	var flat := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5, 0.0, Color.RED)
	assert_eq(flat.encode_color_texel().a, 0.0)
	var linked := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 0.5, 0.5, 0.0, Color.WHITE, 3)
	assert_eq(linked.encode_color_texel().a, 1.0)


func test_radius_scales_by_max_radius_cells() -> void:
	var c := ShaderTileCell.new(ShaderTileCell.Shape.CIRCLE, 1.0, 0.5)
	assert_eq(c.radius_x(), ShaderTileCell.MAX_RADIUS_CELLS)
	assert_eq(c.radius_y(), ShaderTileCell.MAX_RADIUS_CELLS * 0.5)


func test_encode_clamps_and_quantizes_out_of_range_values() -> void:
	var c := ShaderTileCell.new(ShaderTileCell.Shape.SQUARE, 1.5, -0.5, 0.5)
	var t := c.encode_shape_texel()
	assert_eq(t.g, 1.0)
	assert_eq(t.b, 0.0)
