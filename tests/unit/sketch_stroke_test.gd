extends "res://tests/framework/test_case.gd"
## SketchStroke: solid fast-path, endpoint pinning, determinism, pass divergence.


func test_zero_roughness_and_bowing_returns_base_unchanged() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out := SketchStroke.passes(base, 0.0, 0.0, 1, 42)
	assert_eq(out.size(), 1)
	assert_eq(out[0], base)


func test_passes_count_matches_request() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out := SketchStroke.passes(base, 0.3, 0.0, 3, 1)
	assert_eq(out.size(), 3)


func test_endpoints_always_pinned() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 4)])
	for pts in SketchStroke.passes(base, 0.5, 0.5, 2, 7):
		assert_eq(pts[0], base[0])
		assert_eq(pts[pts.size() - 1], base[base.size() - 1])


func test_deterministic_for_same_seed() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out1 := SketchStroke.passes(base, 0.4, 0.2, 2, 99)
	var out2 := SketchStroke.passes(base, 0.4, 0.2, 2, 99)
	assert_eq(out1.size(), out2.size())
	for i in out1.size():
		assert_eq(out1[i], out2[i])


func test_different_seed_diverges() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out1 := SketchStroke.passes(base, 0.4, 0.0, 1, 1)
	var out2 := SketchStroke.passes(base, 0.4, 0.0, 1, 2)
	assert_ne(out1[0], out2[0])


func test_second_pass_diverges_from_first() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var out := SketchStroke.passes(base, 0.4, 0.0, 2, 5)
	assert_ne(out[0], out[1])


func test_point_count_stable_across_repeated_calls() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	var n1: int = SketchStroke.passes(base, 0.3, 0.1, 1, 3)[0].size()
	var n2: int = SketchStroke.passes(base, 0.3, 0.1, 1, 3)[0].size()
	assert_eq(n1, n2)


func test_bowing_only_bends_perpendicular_to_chord() -> void:
	var base := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	var pts: PackedVector2Array = SketchStroke.passes(base, 0.0, 1.0, 1, 11)[0]
	var mid := pts[pts.size() / 2]
	assert_gt(absf(mid.y), 0.0)  # bowed off the (horizontal) chord
