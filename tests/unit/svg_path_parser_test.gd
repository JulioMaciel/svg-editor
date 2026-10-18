extends "res://tests/framework/test_case.gd"
## SvgPathParser: every command letter in both cases, implicit repetition, the implicit-lineto after
## M, the S/T reflection rules, quadratic degree elevation, arc conversion against known circular
## arcs, the packed number forms real exporters emit, and tolerance of malformed input.


func _one(d: String) -> SvgSubpath:
	var sps := SvgPathParser.parse(d)
	assert_eq(sps.size(), 1, "expected exactly one subpath from: " + d)
	return sps[0]


# --- moveto / lineto -----------------------------------------------------------------------------

func test_absolute_move_and_line() -> void:
	var sp := _one("M 1 2 L 5 6")
	assert_eq(sp.anchors, PackedVector2Array([Vector2(1, 2), Vector2(5, 6)]))
	assert_false(sp.closed)


func test_relative_move_and_line() -> void:
	var sp := _one("m 1 2 l 4 4")
	assert_eq(sp.anchors, PackedVector2Array([Vector2(1, 2), Vector2(5, 6)]))


func test_extra_pairs_after_moveto_are_implicit_linetos() -> void:
	var sp := _one("M0 0 1 1 2 2")
	assert_eq(sp.anchors, PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(2, 2)]))


func test_extra_pairs_after_relative_moveto_are_relative_linetos() -> void:
	var sp := _one("m0 0 1 1 2 2")
	assert_eq(sp.anchors, PackedVector2Array([Vector2(0, 0), Vector2(1, 1), Vector2(3, 3)]))


func test_implicit_repetition_of_lineto() -> void:
	var sp := _one("M0 0 L1 0 2 0 3 0")
	assert_eq(sp.anchors.size(), 4)
	assert_eq(sp.anchors[3], Vector2(3, 0))


func test_horizontal_and_vertical_absolute_and_relative() -> void:
	var sp := _one("M1 1 H5 V7 h-2 v-3")
	assert_eq(sp.anchors, PackedVector2Array([
		Vector2(1, 1), Vector2(5, 1), Vector2(5, 7), Vector2(3, 7), Vector2(3, 4)]))


func test_second_moveto_starts_a_second_subpath() -> void:
	var sps := SvgPathParser.parse("M0 0 L1 0 M5 5 L6 5")
	assert_size(sps, 2)
	assert_eq(sps[0].anchors[0], Vector2(0, 0))
	assert_eq(sps[1].anchors[0], Vector2(5, 5))


func test_lone_moveto_draws_nothing() -> void:
	assert_empty(SvgPathParser.parse("M5 5"))


func test_empty_string_yields_nothing() -> void:
	assert_empty(SvgPathParser.parse(""))
	assert_empty(SvgPathParser.parse("   "))


# --- closepath -----------------------------------------------------------------------------------

func test_z_closes_the_subpath() -> void:
	var sp := _one("M0 0 L4 0 L4 4 Z")
	assert_true(sp.closed)
	assert_eq(sp.anchors.size(), 3)


func test_z_drops_an_explicit_duplicate_of_the_start_point() -> void:
	var sp := _one("M0 0 L4 0 L4 4 L0 0 Z")
	assert_true(sp.closed)
	assert_eq(sp.anchors.size(), 3, "the explicit return to the start must not become a 4th anchor")


func test_command_after_z_starts_a_new_subpath_at_the_start_point() -> void:
	var sps := SvgPathParser.parse("M2 2 L4 2 Z l0 3")
	assert_size(sps, 2)
	assert_true(sps[0].closed)
	# Relative lineto after Z resolves against the closed subpath's start point, not its last anchor.
	assert_eq(sps[1].anchors, PackedVector2Array([Vector2(2, 2), Vector2(2, 5)]))


func test_lowercase_z_also_closes() -> void:
	assert_true(_one("M0 0 L4 0 L4 4 z").closed)


# --- cubic ---------------------------------------------------------------------------------------

func test_cubic_stores_handles_relative_to_their_own_anchors() -> void:
	var sp := _one("M0 0 C1 2 3 4 4 0")
	assert_eq(sp.anchors, PackedVector2Array([Vector2(0, 0), Vector2(4, 0)]))
	assert_eq(sp.out_handles[0], Vector2(1, 2))   # c0 (1,2) minus anchor (0,0)
	assert_eq(sp.in_handles[1], Vector2(-1, 4))   # c1 (3,4) minus anchor (4,0)


func test_relative_cubic_resolves_against_the_current_point() -> void:
	var sp := _one("M10 10 c1 2 3 4 4 0")
	assert_eq(sp.anchors[1], Vector2(14, 10))
	assert_eq(sp.out_handles[0], Vector2(1, 2))


func test_smooth_cubic_reflects_the_previous_control() -> void:
	var sp := _one("M0 0 C0 2 2 2 2 0 S4 -2 4 0")
	# Previous c1 was (2,2) and the joint is (2,0), so the reflected control is (2,-2).
	assert_eq(sp.out_handles[1], Vector2(0, -2))
	assert_eq(sp.anchors[2], Vector2(4, 0))


func test_smooth_cubic_after_a_non_cubic_uses_the_current_point() -> void:
	var sp := _one("M0 0 L2 0 S4 2 4 0")
	# No preceding cubic, so the first control coincides with the current point: zero offset.
	assert_eq(sp.out_handles[1], Vector2.ZERO)


# --- quadratic -----------------------------------------------------------------------------------

func test_quadratic_is_degree_elevated_to_cubic() -> void:
	var sp := _one("M0 0 Q2 3 4 0")
	# c0 = p0 + 2/3(c - p0), c1 = p1 + 2/3(c - p1)
	_assert_near(sp.out_handles[0], Vector2(4.0 / 3.0, 2.0))
	_assert_near(sp.in_handles[1], Vector2(-4.0 / 3.0, 2.0))


func test_elevated_quadratic_traces_the_same_curve() -> void:
	var sp := _one("M0 0 Q2 4 4 0")
	var pts := sp.sample(64.0)
	var mid := pts[pts.size() / 2]
	# A quadratic's midpoint is (p0 + 2c + p1)/4 = (2, 2).
	assert_lt(mid.distance_to(Vector2(2, 2)), 0.05)


func test_smooth_quadratic_reflects_the_previous_control() -> void:
	var sp := _one("M0 0 Q1 2 2 0 T4 0")
	# Previous quad control (1,2) reflected about (2,0) is (3,-2); elevated, the outgoing handle is
	# 2/3 of the way there from the anchor.
	_assert_near(sp.out_handles[1], Vector2(2.0 / 3.0, -4.0 / 3.0))


func test_smooth_quadratic_after_a_non_quadratic_traces_a_straight_line() -> void:
	# With no preceding quadratic the implied control coincides with the current point, so the curve
	# is geometrically a straight line. Degree-elevating that still yields a NON-zero incoming
	# handle (c1 = p1 + 2/3(c - p1) = two thirds of the way back along the chord) -- the parser
	# deliberately does not normalize collinear handles away, so a later handle drag starts from the
	# parameterization the source file actually described.
	var sp := _one("M0 0 L2 0 T4 0")
	assert_eq(sp.out_handles[1], Vector2.ZERO)
	assert_ne(sp.in_handles[2], Vector2.ZERO)
	for p in sp.sample(64.0):
		assert_lt(absf(p.y), 0.0001, "a degenerate quadratic must still trace a straight line")


# --- arcs ----------------------------------------------------------------------------------------

func test_arc_quarter_circle_traces_the_real_arc() -> void:
	# Quarter circle of radius 10, centred on the origin, from (10,0) to (0,10), sweeping positive.
	var sp := _one("M10 0 A10 10 0 0 1 0 10")
	assert_eq(sp.anchors[0], Vector2(10, 0))
	assert_eq(sp.anchors[sp.size() - 1], Vector2(0, 10))
	for p in sp.sample(64.0):
		assert_lt(absf(p.length() - 10.0), 0.05, "arc point strayed off the circle: " + str(p))


func test_arc_large_flag_takes_the_long_way_round() -> void:
	# Two circles of radius 10 pass through both (10,0) and (0,10): one centred on the origin and
	# one on (10,10). With sweep=1, the SHORT arc is the 90-degree one about the origin and the LONG
	# arc is the 270-degree one about (10,10) -- the large-arc flag picks the other CENTRE, not just
	# the other side of the same one.
	var small := _one("M10 0 A10 10 0 0 1 0 10").sample(64.0)
	var large := _one("M10 0 A10 10 0 1 1 0 10").sample(64.0)
	assert_gt(_length(large), _length(small) * 2.0)
	for p in large:
		assert_lt(absf(p.distance_to(Vector2(10, 10)) - 10.0), 0.05,
			"large arc point strayed off its own circle: " + str(p))


func test_arc_sweep_flag_mirrors_the_bulge() -> void:
	var cw := _one("M10 0 A10 10 0 0 1 0 10").sample(32.0)
	var ccw := _one("M10 0 A10 10 0 0 0 0 10").sample(32.0)
	# Same endpoints, opposite sides: one bulges away from the origin, the other towards it.
	assert_gt(_centroid(cw).length(), _centroid(ccw).length())


func test_arc_lands_exactly_on_its_commanded_endpoint() -> void:
	var sp := _one("M3 7 A5 2.5 30 1 0 11.5 -2")
	assert_eq(sp.anchors[sp.size() - 1], Vector2(11.5, -2))


func test_arc_with_zero_radius_is_a_straight_line() -> void:
	var sp := _one("M0 0 A0 0 0 0 1 4 0")
	assert_eq(sp.anchors, PackedVector2Array([Vector2(0, 0), Vector2(4, 0)]))


func test_arc_to_the_same_point_is_omitted() -> void:
	var sp := _one("M0 0 L2 0 A5 5 0 1 1 2 0")
	assert_eq(sp.anchors.size(), 2)


func test_arc_flags_may_be_packed_against_the_next_number() -> void:
	# "0 011 1" is: large=0, sweep=1, then the pair (1,1) -- flags are single characters and must not
	# be scanned as numbers.
	var sp := _one("M0 0a1 1 0 011 1")
	assert_eq(sp.anchors[sp.size() - 1], Vector2(1, 1))


# --- number grammar ------------------------------------------------------------------------------

func test_negative_numbers_need_no_separator() -> void:
	var sp := _one("M0 0L1-2")
	assert_eq(sp.anchors[1], Vector2(1, -2))


func test_a_second_decimal_point_starts_a_new_number() -> void:
	var sp := _one("M0 0L.5.5")
	assert_eq(sp.anchors[1], Vector2(0.5, 0.5))


func test_exponent_notation_parses() -> void:
	var sp := _one("M0 0L1e2 2E-1")
	assert_eq(sp.anchors[1], Vector2(100.0, 0.2))


func test_a_trailing_e_is_not_swallowed_as_an_exponent() -> void:
	# "2e" has no exponent digits, so the "e" is not part of the number; it is also not a command, so
	# the parse stops there having kept everything valid before it.
	var sps := SvgPathParser.parse("M0 0 L1 2e")
	assert_size(sps, 1)
	assert_eq(sps[0].anchors[1], Vector2(1, 2))


func test_commas_and_newlines_are_separators() -> void:
	var sp := _one("M0,0\n\tL 4 , 4")
	assert_eq(sp.anchors[1], Vector2(4, 4))


func test_leading_plus_sign_parses() -> void:
	assert_eq(_one("M0 0 L+3 +4").anchors[1], Vector2(3, 4))


# --- tolerance -----------------------------------------------------------------------------------

func test_truncated_command_keeps_what_was_already_valid() -> void:
	var sps := SvgPathParser.parse("M0 0 L4 0 L4")
	assert_size(sps, 1)
	assert_eq(sps[0].anchors, PackedVector2Array([Vector2(0, 0), Vector2(4, 0)]))


func test_unknown_command_letter_stops_the_parse_without_losing_earlier_work() -> void:
	var sps := SvgPathParser.parse("M0 0 L4 0 X9 9 L8 8")
	assert_size(sps, 1)
	assert_eq(sps[0].anchors.size(), 2)


func test_garbage_input_yields_nothing_rather_than_erroring() -> void:
	assert_empty(SvgPathParser.parse("not a path at all"))


func test_leading_whitespace_and_lowercase_start_are_fine() -> void:
	assert_eq(_one("   m 2 2 l 1 1").anchors[0], Vector2(2, 2))


# --- helpers -------------------------------------------------------------------------------------

func _length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in pts.size() - 1:
		total += pts[i].distance_to(pts[i + 1])
	return total


func _centroid(pts: PackedVector2Array) -> Vector2:
	var sum := Vector2.ZERO
	for p in pts:
		sum += p
	return sum / float(maxi(pts.size(), 1))


## Vector2 comparison with a float-error tolerance -- the elevation and arc math accumulate a few
## ULPs, so the framework's exact assert_eq is the wrong tool for a computed control point.
func _assert_near(actual: Vector2, expected: Vector2, tol: float = 0.0001) -> void:
	assert_lt(actual.distance_to(expected), tol, "expected ~%s, got %s" % [expected, actual])


func test_infinite_number_ends_the_path_instead_of_reaching_the_geometry() -> void:
	var subs := SvgPathParser.parse("M 0 0 L 1e999 5 L 2 2")
	assert_lt(subs.size(), 2)
	for sp in subs:
		for a: Vector2 in sp.anchors:
			assert_true(is_finite(a.x) and is_finite(a.y), "no INF anchor survives")
