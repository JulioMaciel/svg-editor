extends "res://tests/framework/test_case.gd"
## HandleAlign.snap_angle: rounds a dragged point's angle around a pivot to the nearest step,
## preserving distance -- shared by GradientHandleTool (around p0) and EditTool's Curve mode (around
## a bend handle's own anchor).


func test_snap_angle_rounds_to_nearest_step_preserving_distance() -> void:
	var origin := Vector2(0, 2)
	var target := origin + Vector2(cos(deg_to_rad(10.0)), sin(deg_to_rad(10.0))) * 5.0
	var snapped := HandleAlign.snap_angle(origin, target, 15.0)
	var delta := snapped - origin
	assert_true(is_equal_approx(delta.angle(), deg_to_rad(15.0)))
	assert_true(is_equal_approx(delta.length(), 5.0))


func test_snap_angle_uses_the_given_step_not_a_hardcoded_one() -> void:
	var origin := Vector2.ZERO
	var target := origin + Vector2(cos(deg_to_rad(12.0)), sin(deg_to_rad(12.0))) * 4.0
	var snapped_5 := HandleAlign.snap_angle(origin, target, 5.0)
	assert_true(is_equal_approx((snapped_5 - origin).angle(), deg_to_rad(10.0)))
	var snapped_15 := HandleAlign.snap_angle(origin, target, 15.0)
	assert_true(is_equal_approx((snapped_15 - origin).angle(), deg_to_rad(15.0)))


func test_snap_angle_leaves_a_near_zero_delta_untouched() -> void:
	var origin := Vector2(3, 3)
	var target := origin + Vector2(0.0002, 0.0)
	assert_eq(HandleAlign.snap_angle(origin, target, 15.0), target)


func test_snap_angle_treats_a_non_positive_step_as_one_degree() -> void:
	var origin := Vector2.ZERO
	var target := origin + Vector2(cos(deg_to_rad(10.4)), sin(deg_to_rad(10.4))) * 3.0
	var snapped := HandleAlign.snap_angle(origin, target, 0.0)
	assert_true(is_equal_approx((snapped - origin).angle(), deg_to_rad(10.0)))
