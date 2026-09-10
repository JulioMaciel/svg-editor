extends "res://tests/framework/test_case.gd"
## SvgSubpath: the three-arrays-same-length invariant, straight-vs-bowed sampling, closed-loop point
## dropping, transform splitting anchors (full) from handles (basis only), and the sparse JSON form
## that omits handle keys entirely for a straight path.


func _square() -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(4, 0))
	sp.add_anchor(Vector2(4, 4))
	sp.add_anchor(Vector2(0, 4))
	return sp


func test_add_anchor_keeps_all_three_arrays_in_step() -> void:
	var sp := _square()
	assert_eq(sp.size(), 4)
	assert_eq(sp.anchors.size(), 4)
	assert_eq(sp.in_handles.size(), 4)
	assert_eq(sp.out_handles.size(), 4)


func test_remove_anchor_keeps_all_three_arrays_in_step() -> void:
	var sp := _square()
	sp.remove_anchor(1)
	assert_eq(sp.anchors.size(), 3)
	assert_eq(sp.in_handles.size(), 3)
	assert_eq(sp.out_handles.size(), 3)
	assert_eq(sp.anchors[1], Vector2(4, 4))


func test_segment_count_closed_wraps_open_does_not() -> void:
	var sp := _square()
	assert_eq(sp.segment_count(), 4)
	sp.closed = false
	assert_eq(sp.segment_count(), 3)


func test_segment_count_is_zero_below_two_anchors() -> void:
	var sp := SvgSubpath.new()
	assert_eq(sp.segment_count(), 0)
	sp.add_anchor(Vector2(1, 1))
	assert_eq(sp.segment_count(), 0)


func test_straight_closed_subpath_samples_to_its_own_corners() -> void:
	var sp := _square()
	assert_true(sp.is_straight())
	# No bow anywhere, so no bezier subdivision: exactly the 4 corners, closing point not repeated.
	assert_eq(sp.sample(24.0), PackedVector2Array([
		Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]))


func test_bowed_subpath_subdivides_and_stays_within_flatness() -> void:
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0, 4))
	sp.add_anchor(Vector2(4, 0), Vector2(0, 4), Vector2.ZERO)
	assert_false(sp.is_straight())
	var pts := sp.sample(24.0)
	assert_gt(pts.size(), 2)
	assert_eq(pts[0], Vector2(0, 0))
	assert_eq(pts[pts.size() - 1], Vector2(4, 0))
	# Symmetric bow: the midpoint of a cubic with both handles at +4y sits at 3/4 of that.
	var mid := pts[pts.size() / 2]
	assert_lt(absf(mid.y - 3.0), 0.2)


func test_open_subpath_keeps_its_last_point() -> void:
	var sp := _square()
	sp.closed = false
	assert_eq(sp.sample(24.0).size(), 4)


func test_transform_moves_anchors_but_only_rotates_handles() -> void:
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(1, 0), Vector2.ZERO, Vector2(2, 0))
	var moved := sp.transformed(Transform2D(0.0, Vector2(10, 5)))
	assert_eq(moved.anchors[0], Vector2(11, 5))
	# Handles are offsets from their own anchor, so a pure translate must leave them untouched.
	assert_eq(moved.out_handles[0], Vector2(2, 0))


func test_transform_scales_handles_with_the_basis() -> void:
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(1, 0), Vector2.ZERO, Vector2(2, 0))
	var scaled := sp.transformed(Transform2D.IDENTITY.scaled(Vector2(3, 3)))
	assert_eq(scaled.anchors[0], Vector2(3, 0))
	assert_eq(scaled.out_handles[0], Vector2(6, 0))


func test_straight_json_omits_handle_keys() -> void:
	var d := _square().to_json()
	assert_false(d.has("i"))
	assert_false(d.has("o"))
	assert_true(d.has("a"))
	assert_true(d.has("closed"))


func test_json_round_trip_preserves_bow_and_closed() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2(-1, 0), Vector2(1, 0))
	sp.add_anchor(Vector2(4, 2.5), Vector2(0, -1), Vector2.ZERO)
	var back := SvgSubpath.from_json(sp.to_json())
	assert_true(back.closed)
	assert_eq(back.anchors, sp.anchors)
	assert_eq(back.in_handles, sp.in_handles)
	assert_eq(back.out_handles, sp.out_handles)


func test_from_json_repairs_truncated_handle_arrays() -> void:
	# A hand-edited/partial file must still satisfy the same-length invariant rather than crashing
	# the first time something indexes in_handles[i].
	var back := SvgSubpath.from_json({"a": [0, 0, 1, 1, 2, 2], "i": [0, 0], "o": []})
	assert_eq(back.anchors.size(), 3)
	assert_eq(back.in_handles.size(), 3)
	assert_eq(back.out_handles.size(), 3)


func test_clone_is_independent() -> void:
	var sp := _square()
	var c := sp.clone()
	c.anchors[0] = Vector2(9, 9)
	c.closed = false
	assert_eq(sp.anchors[0], Vector2(0, 0))
	assert_true(sp.closed)


# --- reversed() ---------------------------------------------------------------------------------

func test_reversed_draws_the_identical_curve_backwards() -> void:
	var sp := SvgSubpath.new()
	sp.closed = false
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(1, 0))
	sp.add_anchor(Vector2(4, 0), Vector2(-1, 1), Vector2(1, -1))
	sp.add_anchor(Vector2(4, 4))
	var forward := sp.sample(64.0)
	var backward := sp.reversed().sample(64.0)
	backward.reverse()
	assert_eq(forward.size(), backward.size())
	for i in forward.size():
		assert_true(forward[i].is_equal_approx(backward[i]), "point %d" % i)


func test_reversed_swaps_in_and_out_handles_per_anchor() -> void:
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0), Vector2(-1, 0), Vector2(1, 0))
	sp.add_anchor(Vector2(4, 0), Vector2(-1, 1), Vector2(1, -1))
	var back := sp.reversed()
	assert_eq(back.anchors[0], sp.anchors[1])
	assert_eq(back.in_handles[0], sp.out_handles[1])
	assert_eq(back.out_handles[0], sp.in_handles[1])
	assert_eq(back.anchors[1], sp.anchors[0])
	assert_eq(back.in_handles[1], sp.out_handles[0])
	assert_eq(back.out_handles[1], sp.in_handles[0])


func test_reversed_twice_equals_the_original() -> void:
	var sp := _square()
	var back := sp.reversed().reversed()
	assert_eq(back.anchors, sp.anchors)
	assert_eq(back.in_handles, sp.in_handles)
	assert_eq(back.out_handles, sp.out_handles)
	assert_eq(back.closed, sp.closed)


func test_reversed_flips_the_winding_direction() -> void:
	var sp := _square()
	var forward_cw := Geometry2D.is_polygon_clockwise(sp.sample(64.0))
	var backward_cw := Geometry2D.is_polygon_clockwise(sp.reversed().sample(64.0))
	assert_ne(forward_cw, backward_cw)


func test_reversed_preserves_closed_and_handles_the_empty_case() -> void:
	var sp := SvgSubpath.new()
	var back := sp.reversed()
	assert_eq(back.size(), 0)
	assert_false(back.closed)
