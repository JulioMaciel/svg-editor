extends "res://tests/framework/test_case.gd"
## StrokeRibbon: offset translation, polygon shape for straight/bent bases, cap/join point counts.


func test_offset_zero_distance_returns_unchanged() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out := StrokeRibbon.offset(base, 0.0)
	assert_eq(out[0], base[0])
	assert_eq(out[1], base[1])


func test_offset_straight_base_is_parallel_translation() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out := StrokeRibbon.offset(base, 2.0)
	assert_eq(out[0], Vector2(0, 2))
	assert_eq(out[1], Vector2(10, 2))


func test_build_polygon_straight_butt_is_rectangle() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	assert_size(poly, 4)
	var min_y := INF
	var max_y := -INF
	for p in poly:
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)
	assert_eq(max_y - min_y, 4.0)


func test_build_polygon_square_cap_extends_beyond_endpoints() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.SQUARE, StrokeRibbon.Join.BEVEL)
	var max_x := -INF
	var min_x := INF
	for p in poly:
		max_x = maxf(max_x, p.x)
		min_x = minf(min_x, p.x)
	assert_eq(max_x, 12.0)  # extends half-width (2.0) past the endpoint at x=10
	assert_eq(min_x, -2.0)  # extends half-width past the start at x=0


func test_build_polygon_butt_cap_does_not_extend_past_endpoints() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	var max_x := -INF
	var min_x := INF
	for p in poly:
		max_x = maxf(max_x, p.x)
		min_x = minf(min_x, p.x)
	assert_eq(max_x, 10.0)
	assert_eq(min_x, 0.0)


func test_build_polygon_round_cap_adds_arc_points() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var butt := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	var round_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.BEVEL)
	assert_gt(round_poly.size(), butt.size())


func test_build_polygon_degenerate_base_is_empty() -> void:
	var base := PackedVector2Array([Vector2(0, 0)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.ROUND)
	assert_empty(poly)


func test_build_polygon_zero_width_is_empty() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var poly := StrokeRibbon.build_polygon(base, 0.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.ROUND)
	assert_empty(poly)


func test_build_strip_straight_butt_has_two_point_rails_and_no_caps() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	assert_size(strip["right"], 2)
	assert_size(strip["left"], 2)
	assert_empty(strip["start_cap"])
	assert_empty(strip["end_cap"])


func test_build_strip_round_cap_adds_arc_points() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.BEVEL)
	assert_gt((strip["end_cap"] as PackedVector2Array).size(), 0)
	assert_gt((strip["start_cap"] as PackedVector2Array).size(), 0)


## start_cap_override/end_cap_override (see CanvasView._joint_cap_overrides) let one end of a strip
## use a different cap than the other, e.g. BUTT at a shared "Merge Lines" joint while the free end
## stays ROUND.
func test_build_strip_start_and_end_cap_overrides_apply_independently() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.BEVEL,
		StrokeRibbon.Cap.BUTT, StrokeRibbon.Cap.ROUND)
	assert_empty(strip["start_cap"])  # overridden to BUTT
	assert_gt((strip["end_cap"] as PackedVector2Array).size(), 0)  # overridden to (still) ROUND


## -1 (the default) means "use `cap`" -- omitting the override params must reproduce the exact same
## geometry as before this param was added.
func test_build_strip_default_overrides_match_plain_cap() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var plain := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.BEVEL)
	var explicit := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.BEVEL, -1, -1)
	assert_eq(plain["start_cap"], explicit["start_cap"])
	assert_eq(plain["end_cap"], explicit["end_cap"])


func test_build_polygon_forwards_cap_overrides_to_build_strip() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.BEVEL,
		StrokeRibbon.Cap.BUTT, StrokeRibbon.Cap.BUTT)
	var butt := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	assert_eq(poly, butt)


## The offset-0 "mid" rail (see build_strip's own doc comment) lets a gradient caller sample the
## true centerline color instead of only interpolating straight between the two stroke edges --
## real bug this fixes: a gradient with the same color at both edges (e.g. transparent-in/black-
## middle/transparent-out) used to render fully invisible, since the old right-to-left-only quad
## had no vertex anywhere sampling the interior stop. Guaranteed same length as right/left (same
## join topology, just offset 0), and each point sits exactly halfway between its rail counterparts.
func test_build_strip_mid_rail_matches_rail_length_and_sits_between_right_and_left() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND)
	var right: PackedVector2Array = strip["right"]
	var left: PackedVector2Array = strip["left"]
	var mid: PackedVector2Array = strip["mid"]
	assert_size(mid, right.size())
	assert_size(mid, left.size())
	for i in mid.size():
		assert_lt(mid[i].distance_to((right[i] + left[i]) * 0.5), 0.001)


## A gradient caller needs each cap's own local travel direction to color its fan against a fixed
## local frame instead of searching the whole centerline -- see CanvasView._cap_gradient_colors.
func test_build_strip_exposes_end_and_start_tangent() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND)
	assert_lt((strip["end_tangent"] as Vector2).distance_to(Vector2(1, 0)), 0.001)
	assert_lt((strip["start_tangent"] as Vector2).distance_to(Vector2(-1, 0)), 0.001)


func test_build_strip_degenerate_base_is_all_empty() -> void:
	var base := PackedVector2Array([Vector2(0, 0)])
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.ROUND)
	assert_empty(strip["right"])
	assert_empty(strip["left"])


## build_polygon() is just build_strip()'s pieces flattened into one loop -- verify the refactor
## (2026-08-14, splitting the two apart so a gradient caller can triangulate the strip locally)
## didn't change build_polygon()'s own output.
func test_build_polygon_matches_flattened_build_strip() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND)
	var strip := StrokeRibbon.build_strip(base, 4.0, StrokeRibbon.Cap.ROUND, StrokeRibbon.Join.ROUND)
	var expected := PackedVector2Array()
	expected.append_array(strip["right"])
	expected.append_array(strip["end_cap"])
	var left: PackedVector2Array = strip["left"]
	for i in range(left.size() - 1, -1, -1):
		expected.append(left[i])
	expected.append_array(strip["start_cap"])
	assert_eq(poly, expected)


func test_bevel_join_adds_two_points_at_bend() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	var poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	assert_size(poly, 8)  # 3 base points/rail, +1 extra per rail from the bevel's 2-point bend


func test_miter_join_uses_fewer_points_than_bevel_within_limit() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	var miter_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER)
	var bevel_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	assert_lt(miter_poly.size(), bevel_poly.size())


func test_miter_join_falls_back_to_bevel_past_miter_limit() -> void:
	var dir_next := Vector2(1, 0).rotated(deg_to_rad(170))
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 0) + dir_next * 10])
	var miter_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER)
	var bevel_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.BEVEL)
	assert_eq(miter_poly.size(), bevel_poly.size())


func test_straight_two_point_base_ignores_join() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var miter_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.MITER)
	var round_poly := StrokeRibbon.build_polygon(base, 4.0, StrokeRibbon.Cap.BUTT, StrokeRibbon.Join.ROUND)
	assert_eq(miter_poly.size(), round_poly.size())  # no interior bend to join either way


## --- join_bridge -- public entry point onto the same bend math, for CanvasView to bridge two
## INDEPENDENT edges at a shared vertex (2026-08-15). Same underlying `_bend_points`, so the per-join
## shapes mirror the interior-bend tests above.

func test_join_bridge_bevel_returns_the_two_rail_corner_points() -> void:
	var p := Vector2(5, 5)
	var pts := StrokeRibbon.join_bridge(p, Vector2(0, 1), Vector2(1, 0), 4.0, StrokeRibbon.Join.BEVEL)
	assert_size(pts, 2)
	assert_eq(pts[0], p + Vector2(0, 1) * 4.0)
	assert_eq(pts[1], p + Vector2(1, 0) * 4.0)


func test_join_bridge_miter_within_limit_returns_one_tip_point() -> void:
	var p := Vector2(5, 5)
	var pts := StrokeRibbon.join_bridge(p, Vector2(0, 1), Vector2(1, 0), 4.0, StrokeRibbon.Join.MITER)
	assert_size(pts, 1)


func test_join_bridge_round_points_stay_equidistant_from_the_shared_vertex() -> void:
	var p := Vector2(5, 5)
	var pts := StrokeRibbon.join_bridge(p, Vector2(0, 1), Vector2(1, 0), 4.0, StrokeRibbon.Join.ROUND)
	assert_true(pts.size() > 0)
	for pt in pts:
		assert_true(is_equal_approx(pt.distance_to(p), 4.0))
