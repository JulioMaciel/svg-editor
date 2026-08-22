extends "res://tests/framework/test_case.gd"
## SkinTonePalette: pure anchor-interpolation + deterministic jitter -- backs Atlas Export's
## per-creature color-variant baking. See .claude/docs/CREATURE_COLOR_VARIANTS.md.


func test_base_color_at_zero_matches_first_anchor() -> void:
	assert_eq(SkinTonePalette.base_color(0.0), SkinTonePalette._ANCHORS[0])


func test_base_color_at_one_matches_last_anchor() -> void:
	var last := SkinTonePalette._ANCHORS[SkinTonePalette._ANCHORS.size() - 1]
	assert_eq(SkinTonePalette.base_color(1.0), last)


func test_base_color_clamps_outside_unit_range() -> void:
	assert_eq(SkinTonePalette.base_color(-5.0), SkinTonePalette.base_color(0.0))
	assert_eq(SkinTonePalette.base_color(5.0), SkinTonePalette.base_color(1.0))


func test_base_color_at_midpoint_differs_from_either_end() -> void:
	var mid := SkinTonePalette.base_color(0.5)
	assert_ne(mid, SkinTonePalette.base_color(0.0))
	assert_ne(mid, SkinTonePalette.base_color(1.0))


func test_sample_is_deterministic_for_same_inputs() -> void:
	var a := SkinTonePalette.sample(0.3, 12345)
	var b := SkinTonePalette.sample(0.3, 12345)
	assert_eq(a, b)


func test_sample_differs_across_seeds_at_same_t() -> void:
	var a := SkinTonePalette.sample(0.3, 1)
	var b := SkinTonePalette.sample(0.3, 2)
	assert_ne(a, b)


func test_sample_stays_close_to_base_color() -> void:
	var base := SkinTonePalette.base_color(0.5)
	var jittered := SkinTonePalette.sample(0.5, 999)
	assert_lt(absf(jittered.r - base.r), 0.2)
	assert_lt(absf(jittered.g - base.g), 0.2)
	assert_lt(absf(jittered.b - base.b), 0.2)
