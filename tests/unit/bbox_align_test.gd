extends "res://tests/framework/test_case.gd"
## BboxAlign: the bounding-box smart-align magnet EditTool's Layer mode drags with -- box anchors
## (left/center/right, top/middle/bottom) against a flat list of candidate coordinates, each axis
## matched independently.


func test_anchors_are_min_mid_max_on_each_axis() -> void:
	var a := BboxAlign.anchors(Vector2(2, 4), Vector2(10, 5))
	assert_eq(Array(a["xs"]), [2.0, 6.0, 10.0])
	assert_eq(Array(a["ys"]), [4.0, 4.5, 5.0])


func test_snap_matches_both_axes_independently() -> void:
	var m := BboxAlign.snap(PackedFloat64Array([3.0]), PackedFloat64Array([8.0]),
		PackedFloat64Array([3.4]), PackedFloat64Array([7.6]), 0.5)
	assert_true(m["has_x"])
	assert_true(is_equal_approx(m["x"], 3.4))
	assert_true(is_equal_approx(m["offset_x"], 0.4))
	assert_true(m["has_y"])
	assert_true(is_equal_approx(m["y"], 7.6))
	assert_true(is_equal_approx(m["offset_y"], -0.4))


func test_snap_can_match_one_axis_only() -> void:
	var m := BboxAlign.snap(PackedFloat64Array([3.0]), PackedFloat64Array([8.0]),
		PackedFloat64Array([3.2]), PackedFloat64Array([20.0]), 0.5)
	assert_true(m["has_x"])
	assert_false(m["has_y"])


func test_snap_reports_nothing_outside_the_tolerance() -> void:
	var m := BboxAlign.snap(PackedFloat64Array([3.0]), PackedFloat64Array([8.0]),
		PackedFloat64Array([9.0]), PackedFloat64Array([2.0]), 0.5)
	assert_false(m["has_x"])
	assert_false(m["has_y"])
	assert_eq(m["offset_x"], 0.0)


func test_snap_picks_the_nearest_candidate_across_every_anchor_pair() -> void:
	# box 0..10 -> anchors 0/5/10; the right edge is 0.1 off 10.1, the center 0.4 off 5.4
	var box := BboxAlign.anchors(Vector2(0, 0), Vector2(10, 10))
	var m := BboxAlign.snap(box["xs"], box["ys"],
		PackedFloat64Array([5.4, 10.1]), PackedFloat64Array([]), 0.5)
	assert_true(m["has_x"])
	assert_true(is_equal_approx(m["x"], 10.1))
	assert_true(is_equal_approx(m["offset_x"], 0.1))


func test_snap_aligns_center_to_center() -> void:
	var box := BboxAlign.anchors(Vector2(0, 0), Vector2(4, 4))  # center 2,2
	var m := BboxAlign.snap(box["xs"], box["ys"],
		PackedFloat64Array([2.3]), PackedFloat64Array([2.3]), 0.5)
	assert_true(is_equal_approx(m["offset_x"], 0.3))
	assert_true(is_equal_approx(m["offset_y"], 0.3))


func test_on_grid_only_drops_the_coordinates_off_the_tenth_grid() -> void:
	var kept := BboxAlign.on_grid_only(PackedFloat64Array([2.0, 2.05, 24.8, 24.568562, -0.3]))
	assert_eq(Array(kept), [2.0, 24.8, -0.3])
	assert_empty(BboxAlign.on_grid_only(PackedFloat64Array()))


func test_snap_is_a_no_op_for_a_non_positive_tolerance() -> void:
	var m := BboxAlign.snap(PackedFloat64Array([3.0]), PackedFloat64Array([3.0]),
		PackedFloat64Array([3.0]), PackedFloat64Array([3.0]), 0.0)
	assert_false(m["has_x"])
	assert_false(m["has_y"])
