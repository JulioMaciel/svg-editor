extends "res://tests/framework/test_case.gd"
## ShapeTypes: unit corner counts and grid placement/clamping (must match the square's prior
## clamp behavior exactly).


func test_unit_corners_counts() -> void:
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.SQUARE), 4)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.TRIANGLE), 3)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.DIAMOND), 4)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.HEXAGON), 6)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.OCTAGON), 8)
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.CIRCLE), 4)


func test_unit_corners_circle_matches_diamond() -> void:
	assert_eq(ShapeTypes.unit_corners(ShapeTypes.Type.CIRCLE), ShapeTypes.unit_corners(ShapeTypes.Type.DIAMOND))


func test_grid_corners_circle_matches_diamond_shape_layout() -> void:
	var c := ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, 32, Vector2i(8, 8), 4)
	assert_eq(c, ShapeTypes.grid_corners(ShapeTypes.Type.DIAMOND, 32, Vector2i(8, 8), 4))


## THE correctness gate for the kappa math: verifies the tangent-offset sign bulges outward (a true
## round arc), not an inward-pinched bowtie. A sign error would blow this 2% tolerance by orders of
## magnitude -- the real 4-arc kappa approximation's max error is ~0.03% of r.
func test_circle_edge_curves_sampled_points_stay_on_circle() -> void:
	var half := 6
	var r := float(half)
	var corners := ShapeTypes.unit_corners(ShapeTypes.Type.CIRCLE)
	var curves := ShapeTypes.circle_edge_curves(half)
	assert_size(curves, 4)
	for i in 4:
		var pa: Vector2 = corners[i] * r
		var pb: Vector2 = corners[(i + 1) % 4] * r
		var e := EdgeData.new()
		e.curve = int(curves[i]["curve"])
		e.cp1 = curves[i]["cp1"]
		e.cp2 = curves[i]["cp2"]
		assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
		var pts := e.sample(pa, pb, 32)
		for p in pts:
			var dist: float = p.distance_to(Vector2.ZERO)
			assert_lt(absf(dist - r), r * 0.02)


func test_circle_preview_points_form_closed_loop_near_radius() -> void:
	var center := Vector2(10, 10)
	var half := 5
	var pts := ShapeTypes.circle_preview_points(center, half)
	assert_gt(pts.size(), 8)
	for p in pts:
		assert_lt(absf(p.distance_to(center) - float(half)), float(half) * 0.02)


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
