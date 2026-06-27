extends "res://tests/framework/test_case.gd"
## GridSnapper: pure screen<->cell mapping with pan/zoom.


func test_origin_maps_to_zero_cell() -> void:
	assert_eq(GridSnapper.screen_to_cell(Vector2.ZERO, Vector2.ZERO, 1.0, 16.0), Vector2i.ZERO)


func test_exact_cell_boundary() -> void:
	assert_eq(GridSnapper.screen_to_cell(Vector2(16, 0), Vector2.ZERO, 1.0, 16.0), Vector2i(1, 0))


func test_rounds_to_nearest_cell() -> void:
	# 20px / 16 = 1.25 -> 1 ; 28px / 16 = 1.75 -> 2
	assert_eq(GridSnapper.screen_to_cell(Vector2(20, 0), Vector2.ZERO, 1.0, 16.0), Vector2i(1, 0))
	assert_eq(GridSnapper.screen_to_cell(Vector2(28, 0), Vector2.ZERO, 1.0, 16.0), Vector2i(2, 0))


func test_respects_pan_and_zoom() -> void:
	# pan=(10,10), zoom=2, cell=16 -> unit=32. cell (1,0) sits at screen (42,10).
	assert_eq(GridSnapper.screen_to_cell(Vector2(42, 10), Vector2(10, 10), 2.0, 16.0), Vector2i(1, 0))


func test_round_trip_cell_to_screen_to_cell() -> void:
	var pan := Vector2(33, -7)
	var c := Vector2i(4, 9)
	var screen := GridSnapper.cell_to_screen(c, pan, 1.5, 16.0)
	assert_eq(GridSnapper.screen_to_cell(screen, pan, 1.5, 16.0), c)


func test_zero_unit_is_safe() -> void:
	assert_eq(GridSnapper.screen_to_cell(Vector2(5, 5), Vector2.ZERO, 0.0, 16.0), Vector2i.ZERO)


func test_world_to_screen_matches_cell_to_screen_at_integer_points() -> void:
	var pan := Vector2(10, 10)
	assert_eq(GridSnapper.world_to_screen(Vector2(2, 0), pan, 2.0, 16.0), GridSnapper.cell_to_screen(Vector2i(2, 0), pan, 2.0, 16.0))


func test_world_to_screen_handles_fractional_points() -> void:
	# pan=(0,0), zoom=1, cell=16 -> unit=16. world (0.5, 0) sits at screen (8, 0).
	assert_eq(GridSnapper.world_to_screen(Vector2(0.5, 0.0), Vector2.ZERO, 1.0, 16.0), Vector2(8.0, 0.0))
