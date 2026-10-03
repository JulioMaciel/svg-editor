extends "res://tests/framework/test_case.gd"
## MoveLanding: a lone vertex's move lands ON the 0.1 grid (a Subtract junction is repaired by a hand
## move); a multi-vertex move stays a rigid translation. See .claude/docs/MOVE_LANDING.md.

const JUNCTION := Vector2(24.568562, 58.369026)  # the maga5.5 v6842 that raised the rule


func test_one_point_needs_every_start_on_the_same_position() -> void:
	assert_true(MoveLanding.is_one_point([JUNCTION]))
	assert_true(MoveLanding.is_one_point([JUNCTION, JUNCTION, JUNCTION]))  # a vertex + stacked seam twins
	assert_false(MoveLanding.is_one_point([JUNCTION, JUNCTION + Vector2(0.1, 0)]))
	assert_false(MoveLanding.is_one_point([]))


func test_a_grid_vertex_keeps_its_step() -> void:
	assert_eq(MoveLanding.landing_delta(Vector2(4, 4), Vector2(6, -2)), Vector2(6, -2))
	# float32: 4.8 - 4.5 is 0.3000002, so the step is the same only to storage precision
	var d := MoveLanding.landing_delta(Vector2(4.5, 4), Vector2(0.3, 0))
	assert_true(d.distance_to(Vector2(0.3, 0)) < 0.0001, str(d))


func test_an_off_grid_vertex_lands_on_the_nearest_grid_point() -> void:
	var d := MoveLanding.landing_delta(JUNCTION, Vector2(0.1, -0.3))
	var landed := JUNCTION + d
	assert_true(TopologyOps.on_decimal_grid(landed.x))
	assert_true(TopologyOps.on_decimal_grid(landed.y))
	assert_eq(TopologyOps.snap_decimal(landed), TopologyOps.snap_decimal(JUNCTION + Vector2(0.1, -0.3)))


func test_a_whole_cell_step_still_ends_on_the_grid() -> void:
	var landed := JUNCTION + MoveLanding.landing_delta(JUNCTION, Vector2(1, 1))
	assert_true(TopologyOps.on_decimal_grid(landed.x))
	assert_true(TopologyOps.on_decimal_grid(landed.y))
