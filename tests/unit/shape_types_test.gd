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
	assert_size(ShapeTypes.unit_corners(ShapeTypes.Type.CAPSULE), 6)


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


func test_capsule_edge_curves_shape() -> void:
	var curves := ShapeTypes.capsule_edge_curves(6)
	assert_size(curves, 6)
	for i in [0, 3]:
		assert_eq(int(curves[i]["curve"]), EdgeData.CurveKind.STRAIGHT)
	for i in [1, 2, 4, 5]:
		assert_eq(int(curves[i]["curve"]), EdgeData.CurveKind.CUBIC)


## Straight sides (edges 0 and 3) stay exactly straight -- EdgeData.sample() for STRAIGHT always
## returns just [pa, pb] regardless of step count.
func test_capsule_straight_edges_sample_to_exactly_two_points() -> void:
	var half := 6
	var r := float(half)
	var corners := ShapeTypes.unit_corners(ShapeTypes.Type.CAPSULE)
	var curves := ShapeTypes.capsule_edge_curves(half)
	for i in [0, 3]:
		var pa: Vector2 = corners[i] * r
		var pb: Vector2 = corners[(i + 1) % 6] * r
		var e := EdgeData.new()
		e.curve = int(curves[i]["curve"])
		var pts := e.sample(pa, pb, 32)
		assert_eq(pts, PackedVector2Array([pa, pb]))


## Same correctness gate as Circle's: each cap's two quarter-arcs must bulge outward from their own
## cap center (not the shape's overall center) and stay within 2% of the cap radius.
func test_capsule_cap_arcs_stay_on_their_own_cap_circle() -> void:
	var half := 6
	var r := float(half)
	var corners := ShapeTypes.unit_corners(ShapeTypes.Type.CAPSULE)
	var curves := ShapeTypes.capsule_edge_curves(half)
	var cap_centers := {1: Vector2(r, 0), 2: Vector2(r, 0), 4: Vector2(-r, 0), 5: Vector2(-r, 0)}
	for i in [1, 2, 4, 5]:
		var pa: Vector2 = corners[i] * r
		var pb: Vector2 = corners[(i + 1) % 6] * r
		var e := EdgeData.new()
		e.curve = int(curves[i]["curve"])
		e.cp1 = curves[i]["cp1"]
		e.cp2 = curves[i]["cp2"]
		var center: Vector2 = cap_centers[i]
		for p in e.sample(pa, pb, 32):
			assert_lt(absf(p.distance_to(center) - r), r * 0.02)


func test_capsule_preview_points_form_closed_loop() -> void:
	var center := Vector2(10, 10)
	var half := 5
	var pts := ShapeTypes.capsule_preview_points(center, half)
	assert_gt(pts.size(), 12)
	# every point stays within the capsule's overall bounding half-extent (2*half wide, half tall)
	for p in pts:
		assert_true(absf(p.x - center.x) <= float(half) * 2.0 + 0.01)
		assert_true(absf(p.y - center.y) <= float(half) + 0.01)


## vertical=true rotates the capsule 90 degrees -- long axis runs top-to-bottom instead of
## left-to-right (bounding half-extent swaps from 2*half wide/half tall to half wide/2*half tall).
func test_capsule_vertical_preview_points_swap_bounding_extent() -> void:
	var center := Vector2(10, 10)
	var half := 5
	var pts := ShapeTypes.capsule_preview_points(center, half, 16, true)
	assert_gt(pts.size(), 12)
	for p in pts:
		assert_true(absf(p.x - center.x) <= float(half) + 0.01)
		assert_true(absf(p.y - center.y) <= float(half) * 2.0 + 0.01)


## The rotation is rigid (a 90-degree turn), so unit_corners(CAPSULE, true) still has the same 6
## points, just relabeled -- and edge_curves' straight/cubic pattern is unchanged by rotation.
func test_capsule_vertical_unit_corners_same_count_different_layout() -> void:
	var horiz := ShapeTypes.unit_corners(ShapeTypes.Type.CAPSULE, false)
	var vert := ShapeTypes.unit_corners(ShapeTypes.Type.CAPSULE, true)
	assert_size(vert, 6)
	assert_ne(vert, horiz)


func test_capsule_vertical_edge_curves_shape_unchanged() -> void:
	var curves := ShapeTypes.capsule_edge_curves(6, true)
	assert_size(curves, 6)
	for i in [0, 3]:
		assert_eq(int(curves[i]["curve"]), EdgeData.CurveKind.STRAIGHT)
	for i in [1, 2, 4, 5]:
		assert_eq(int(curves[i]["curve"]), EdgeData.CurveKind.CUBIC)


## Same correctness gate as the horizontal capsule's own cap-arc test, just rotated 90 degrees --
## each cap's two quarter-arcs must bulge outward from their own (now top/bottom) cap center and
## stay within 2% of the cap radius.
func test_capsule_vertical_cap_arcs_stay_on_their_own_cap_circle() -> void:
	var half := 6
	var r := float(half)
	var corners := ShapeTypes.unit_corners(ShapeTypes.Type.CAPSULE, true)
	var curves := ShapeTypes.capsule_edge_curves(half, true)
	var cap_centers := {1: Vector2(0, r), 2: Vector2(0, r), 4: Vector2(0, -r), 5: Vector2(0, -r)}
	for i in [1, 2, 4, 5]:
		var pa: Vector2 = corners[i] * r
		var pb: Vector2 = corners[(i + 1) % 6] * r
		var e := EdgeData.new()
		e.curve = int(curves[i]["curve"])
		e.cp1 = curves[i]["cp1"]
		e.cp2 = curves[i]["cp2"]
		var center: Vector2 = cap_centers[i]
		for p in e.sample(pa, pb, 32):
			assert_lt(absf(p.distance_to(center) - r), r * 0.02)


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
