extends "res://tests/framework/test_case.gd"
## CanvasGridSpan: the spacing floor and segment clip that keep per-frame grid drawing bounded at any zoom.


func test_step_is_one_when_cells_are_wide_enough() -> void:
	assert_eq(CanvasGridSpan.step(24.0), 1)


func test_step_grows_by_eights_until_lines_clear_the_floor() -> void:
	assert_eq(CanvasGridSpan.step(0.5), 8)  # 4 px
	assert_eq(CanvasGridSpan.step(0.024), 512)  # 1, 8, 64 give 1.5 px; 512 gives 12 px
	assert_gt(0.024 * CanvasGridSpan.step(0.024), CanvasGridSpan.MIN_LINE_PX - 0.001)


func test_step_respects_a_base_stride() -> void:
	assert_eq(CanvasGridSpan.step(1.0, 4), 4)
	assert_eq(CanvasGridSpan.step(0.1, 4), 256)  # 4, 32 give 3.2 px


func test_step_of_a_degenerate_unit_draws_next_to_nothing() -> void:
	assert_eq(CanvasGridSpan.step(0.0), CanvasGridSpan.MAX_STEP)
	assert_eq(CanvasGridSpan.step(NAN), CanvasGridSpan.MAX_STEP)


func test_visible_line_count_stays_bounded_at_min_zoom() -> void:
	var unit := 24.0 * 0.001
	var stride := CanvasGridSpan.step(unit)
	var screen_cells := 4000.0 / unit  # a 4000 px wide view
	assert_lt(screen_cells / stride, 1100.0, "about one line per MIN_LINE_PX of screen")


func test_clip_segment_cuts_a_long_line_to_the_rect() -> void:
	var seg := CanvasGridSpan.clip_segment(Vector2(-100000, 50), Vector2(100000, 50), Rect2(0, 0, 800, 600))
	assert_eq(seg.size(), 2)
	assert_eq(seg[0], Vector2(0, 50))
	assert_eq(seg[1], Vector2(800, 50))


func test_clip_segment_misses_entirely_outside() -> void:
	var seg := CanvasGridSpan.clip_segment(Vector2(-10, -10), Vector2(-5, 1000), Rect2(0, 0, 800, 600))
	assert_eq(seg.size(), 0)


func test_clip_segment_keeps_an_inside_segment() -> void:
	var seg := CanvasGridSpan.clip_segment(Vector2(10, 10), Vector2(20, 30), Rect2(0, 0, 800, 600))
	assert_eq(seg, PackedVector2Array([Vector2(10, 10), Vector2(20, 30)]))
