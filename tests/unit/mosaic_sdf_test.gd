extends "res://tests/framework/test_case.gd"
## MosaicSdf: pure shape-distance math, validated standalone before MosaicShaderCodegen
## reproduces the same formulas in GLSL.


func test_sdf_square_center_is_negative_half_size() -> void:
	assert_eq(MosaicSdf.sdf_square(Vector2.ZERO, 1.0), -1.0)


func test_sdf_square_edge_is_zero() -> void:
	assert_lt(absf(MosaicSdf.sdf_square(Vector2(1.0, 0.0), 1.0)), 0.0001)


func test_sdf_square_outside_is_positive_distance() -> void:
	assert_eq(MosaicSdf.sdf_square(Vector2(2.0, 0.0), 1.0), 1.0)


func test_sdf_circle_center_edge_outside() -> void:
	assert_eq(MosaicSdf.sdf_circle(Vector2.ZERO, 1.0), -1.0)
	assert_lt(absf(MosaicSdf.sdf_circle(Vector2(1.0, 0.0), 1.0)), 0.0001)
	assert_eq(MosaicSdf.sdf_circle(Vector2(2.0, 0.0), 1.0), 1.0)


func test_sdf_rect_uses_independent_half_extents() -> void:
	var half := Vector2(2.0, 1.0)
	assert_eq(MosaicSdf.sdf_rect(Vector2.ZERO, half), -1.0)
	assert_lt(absf(MosaicSdf.sdf_rect(Vector2(2.0, 0.0), half)), 0.0001)
	assert_eq(MosaicSdf.sdf_rect(Vector2(3.0, 0.0), half), 1.0)


func test_sdf_for_cell_none_shape_is_unreachably_far() -> void:
	var c := MosaicCell.new(MosaicCell.Shape.NONE)
	assert_eq(MosaicSdf.sdf_for_cell(c, Vector2.ZERO), MosaicSdf.NO_SHAPE)


func test_sdf_for_cell_matches_bare_primitive_at_zero_rotation() -> void:
	var c := MosaicCell.new(MosaicCell.Shape.CIRCLE, 1.0 / MosaicCell.MAX_RADIUS_CELLS, 1.0, 0.0)
	assert_eq(MosaicSdf.sdf_for_cell(c, Vector2(2.0, 0.0)), MosaicSdf.sdf_circle(Vector2(2.0, 0.0), 1.0))


## Rotating the shape by a quarter turn and rotating the query point by the same amount must give
## an identical distance (rotating shape+point together changes nothing relative) — a geometric
## invariant, not a restatement of the rotation formula itself.
func test_sdf_for_cell_rotation_is_consistent_with_point_rotation() -> void:
	var radius_x := 1.0
	var radius_y := 0.4
	var cell0 := MosaicCell.new(MosaicCell.Shape.RECT, radius_x / MosaicCell.MAX_RADIUS_CELLS,
		radius_y / MosaicCell.MAX_RADIUS_CELLS, 0.0)
	var cell90 := MosaicCell.new(MosaicCell.Shape.RECT, radius_x / MosaicCell.MAX_RADIUS_CELLS,
		radius_y / MosaicCell.MAX_RADIUS_CELLS, 0.25)
	var p := Vector2(0.9, 0.0)
	var d0 := MosaicSdf.sdf_for_cell(cell0, p)
	var d90 := MosaicSdf.sdf_for_cell(cell90, p.rotated(PI / 2.0))
	assert_lt(absf(d0 - d90), 0.0001)
	# Sanity: the asymmetric rect actually makes rotation matter (not a coincidental match).
	assert_ne(d0, MosaicSdf.sdf_for_cell(cell90, p))


func test_smooth_union_with_zero_k_is_plain_min() -> void:
	assert_eq(MosaicSdf.smooth_union(1.0, 2.0, 0.0), 1.0)
	assert_eq(MosaicSdf.smooth_union(2.0, 1.0, 0.0), 1.0)


func test_smooth_union_rounds_below_hard_min_on_a_tie() -> void:
	var result := MosaicSdf.smooth_union(1.0, 1.0, 0.5)
	assert_lt(result, 1.0)


func test_smooth_union_is_symmetric() -> void:
	var ab := MosaicSdf.smooth_union(1.0, 2.0, 0.5)
	var ba := MosaicSdf.smooth_union(2.0, 1.0, 0.5)
	assert_lt(absf(ab - ba), 0.0001)


func test_combine_empty_is_no_shape() -> void:
	var empty: Array[float] = []
	assert_eq(MosaicSdf.combine(empty, 0.0), MosaicSdf.NO_SHAPE)


func test_combine_single_value_with_zero_k() -> void:
	var one: Array[float] = [0.5]
	assert_eq(MosaicSdf.combine(one, 0.0), 0.5)


func test_combine_picks_lower_of_two_with_zero_k() -> void:
	var two: Array[float] = [0.5, -0.3]
	assert_eq(MosaicSdf.combine(two, 0.0), -0.3)


func test_nearest_index_picks_minimum() -> void:
	var d: Array[float] = [1.0, -0.5, 0.2]
	assert_eq(MosaicSdf.nearest_index(d), 1)


func test_nearest_index_empty_is_negative_one() -> void:
	var empty: Array[float] = []
	assert_eq(MosaicSdf.nearest_index(empty), -1)
