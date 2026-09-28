extends "res://tests/framework/test_case.gd"
## ColorMetric: the Euclidean RGBA distance and the tolerance range every colour-tolerance slider
## (Grid Filter, SVG Filter, Similar Colors) shares.


func test_identical_colours_are_zero_apart() -> void:
	assert_eq(ColorMetric.distance(Color(0.2, 0.4, 0.6, 1.0), Color(0.2, 0.4, 0.6, 1.0)), 0.0)


func test_one_channel_apart_is_that_channels_difference() -> void:
	assert_true(is_equal_approx(ColorMetric.distance(Color(0.1, 0.5, 0.5), Color(0.4, 0.5, 0.5)), 0.3))


func test_alpha_counts_like_any_other_channel() -> void:
	assert_true(is_equal_approx(ColorMetric.distance(Color(0.5, 0.5, 0.5, 1.0), Color(0.5, 0.5, 0.5, 0.5)), 0.5))


func test_it_is_euclidean_across_channels() -> void:
	assert_true(is_equal_approx(ColorMetric.distance(Color(0.0, 0.0, 0.0, 1.0), Color(0.3, 0.4, 0.0, 1.0)), 0.5))


func test_it_is_symmetric() -> void:
	var a := Color(0.9, 0.1, 0.3, 0.8)
	var b := Color(0.2, 0.6, 0.7, 1.0)
	assert_true(is_equal_approx(ColorMetric.distance(a, b), ColorMetric.distance(b, a)))


func test_the_full_range_spans_zero_to_two() -> void:
	assert_true(is_equal_approx(ColorMetric.distance(Color(0, 0, 0, 0), Color(1, 1, 1, 1)), 2.0))


func test_the_default_tolerance_sits_inside_the_slider_range() -> void:
	assert_true(ColorMetric.MIN_TOLERANCE <= ColorMetric.DEFAULT_TOLERANCE)
	assert_true(ColorMetric.DEFAULT_TOLERANCE <= ColorMetric.MAX_TOLERANCE)
