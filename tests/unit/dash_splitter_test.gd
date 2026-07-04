extends "res://tests/framework/test_case.gd"
## DashSplitter: solid fast-path, segment counts, phase, arc length.


func test_zero_dash_or_gap_returns_base_unchanged() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out := DashSplitter.split(base, 0.0, 5.0)
	assert_eq(out.size(), 1)
	assert_eq(out[0], base)
	out = DashSplitter.split(base, 5.0, 0.0)
	assert_eq(out.size(), 1)
	assert_eq(out[0], base)


func test_degenerate_base_returns_base_unchanged() -> void:
	var base := PackedVector2Array([Vector2(0, 0)])
	var out := DashSplitter.split(base, 2.0, 2.0)
	assert_eq(out.size(), 1)
	assert_eq(out[0], base)


func test_known_dash_gap_pattern_produces_expected_runs() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(20, 0)])
	var out := DashSplitter.split(base, 5.0, 5.0)
	assert_eq(out.size(), 2)
	assert_eq(out[0][0], Vector2(0, 0))
	assert_eq(out[0][out[0].size() - 1], Vector2(5, 0))
	assert_eq(out[1][0], Vector2(10, 0))
	assert_eq(out[1][out[1].size() - 1], Vector2(15, 0))


func test_first_dash_starts_at_base_start() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(3, 0)])
	var out := DashSplitter.split(base, 5.0, 5.0)
	assert_eq(out.size(), 1)
	assert_eq(out[0][0], base[0])


func test_arc_length_sums_segment_distances() -> void:
	var pts := PackedVector2Array([Vector2(0, 0), Vector2(3, 4), Vector2(6, 4)])
	assert_eq(DashSplitter.arc_length(pts), 8.0)
