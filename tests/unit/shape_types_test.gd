extends "res://tests/framework/test_case.gd"
## ShapeTypes: unit corner counts, grid placement/clamping (must match the square's prior
## clamp behavior exactly), and the double-press-A cycle order.


func test_unit_corners_counts() -> void:
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.SQUARE), 4)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.TRIANGLE), 3)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.DIAMOND), 4)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.HEXAGON), 6)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.OCTAGON), 8)


func test_grid_corners_square_matches_default_shape_corners() -> void:
	var c := ShapeTypes.grid_corners(ShapeTypes.Type.SQUARE, 32, Vector2i(8, 8), 4)
	assert_eq(c, TopologyOps.default_shape_corners(32, Vector2i(8, 8), 4))


func test_grid_corners_clamped_near_canvas_edge() -> void:
	var c := ShapeTypes.grid_corners(ShapeTypes.Type.SQUARE, 32, Vector2i(1, 1), 4)
	assert_eq(c, [Vector2i(0, 0), Vector2i(5, 0), Vector2i(5, 5), Vector2i(0, 5)] as Array[Vector2i])


func test_grid_corners_triangle_count() -> void:
	var c := ShapeTypes.grid_corners(ShapeTypes.Type.TRIANGLE, 32, Vector2i(8, 8), 4)
	assert_size(c, 3)


## tile_period <= 0 (freeform/infinite doc) — corners are unclamped, even past where a fixed
## canvas edge would've clamped them.
func test_grid_corners_unclamped_when_freeform() -> void:
	var c := ShapeTypes.grid_corners(ShapeTypes.Type.SQUARE, 0, Vector2i(1, 1), 4)
	assert_eq(c, [Vector2i(-3, -3), Vector2i(5, -3), Vector2i(5, 5), Vector2i(-3, 5)] as Array[Vector2i])


func test_next_cycles_and_wraps() -> void:
	assert_eq(ShapeTypes.next(ShapeTypes.Type.SQUARE), ShapeTypes.Type.TRIANGLE)
	assert_eq(ShapeTypes.next(ShapeTypes.Type.TRIANGLE), ShapeTypes.Type.DIAMOND)
	assert_eq(ShapeTypes.next(ShapeTypes.Type.DIAMOND), ShapeTypes.Type.HEXAGON)
	assert_eq(ShapeTypes.next(ShapeTypes.Type.HEXAGON), ShapeTypes.Type.OCTAGON)
	assert_eq(ShapeTypes.next(ShapeTypes.Type.OCTAGON), ShapeTypes.Type.SQUARE)
