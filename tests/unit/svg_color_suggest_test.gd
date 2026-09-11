extends "res://tests/framework/test_case.gd"
## SvgColorSuggest: clusters SvgFilter.stats() rows into near-identical-fill groups (anchored on the
## dominant/largest-area colour, same shape SvgMerge._split_by_color_anchor uses), computes the
## area-weighted average target, and applies a bulk repaint. Pure RefCounted, no scene tree needed.


func _tree() -> SvgTree:
	return SvgTree.new()


## A closed axis-aligned square as one subpath, CCW -- area == (b.x - a.x) * (b.y - a.y), 4 anchors.
## `a == b` (zero-size) is used for the zero-area test below.
func _square(a: Vector2, b: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	return sp


func _colored_square(t: SvgTree, a: Vector2, b: Vector2, color: Color) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square(a, b)]
	return n


func _rows(t: SvgTree) -> Array[Dictionary]:
	return SvgFilter.stats(t, PackedInt32Array())


# --- suggest() -----------------------------------------------------------------------------------

func test_a_single_uniform_colour_suggests_nothing() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)
	_colored_square(t, Vector2(4, 0), Vector2(6, 2), Color.RED)
	assert_true(SvgColorSuggest.suggest(_rows(t)).is_empty())


func test_two_near_fills_suggest_one_group() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))  # area 16, dominant
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))  # area 4, dist 0.05
	var groups := SvgColorSuggest.suggest(_rows(t))
	assert_eq(groups.size(), 1)
	assert_eq(int(groups[0]["count"]), 2)
	assert_true(is_equal_approx(float(groups[0]["area"]), 20.0))


func test_group_colours_are_sorted_by_area_share_descending_and_sum_to_one() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))  # area 16
	_colored_square(t, Vector2(0, 0), Vector2(3, 3), Color(0.12, 0.10, 0.10))  # area 9
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.14, 0.10, 0.10))  # area 4
	var groups := SvgColorSuggest.suggest(_rows(t))
	assert_eq(groups.size(), 1)
	var colors: Array = groups[0]["colors"]
	assert_eq(colors.size(), 3)
	assert_true(float(colors[0]["area"]) >= float(colors[1]["area"]))
	assert_true(float(colors[1]["area"]) >= float(colors[2]["area"]))
	var share_sum := 0.0
	for c in colors:
		share_sum += float(c["share"])
	assert_true(is_equal_approx(share_sum, 1.0))


func test_two_distant_fills_suggest_nothing() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.1, 0.1, 0.1))
	_colored_square(t, Vector2(4, 0), Vector2(6, 2), Color(0.9, 0.1, 0.1))
	assert_true(SvgColorSuggest.suggest(_rows(t)).is_empty())


## A~B~C chain (adjacent distances < tolerance) where A~C is NOT < tolerance: anchoring on the
## dominant colour (A, the largest area) must group only {A, B} and drop C entirely -- the same
## "anchor on the dominant, don't chain" guard SvgMerge._split_by_color_anchor documents.
func test_a_color_chain_does_not_merge_across_the_anchor_bound() -> void:
	var t := _tree()
	var a_color := Color(0.10, 0.10, 0.10)
	var b_color := Color(0.15, 0.10, 0.10)  # dist(A,B) == 0.05 < DEFAULT_TOLERANCE (0.08)
	var c_color := Color(0.20, 0.10, 0.10)  # dist(A,C) == 0.10 >= tolerance; dist(B,C) == 0.05 < tolerance
	_colored_square(t, Vector2(0, 0), Vector2(10, 10), a_color)  # area 100 -- the dominant anchor
	_colored_square(t, Vector2(0, 0), Vector2(5, 5), b_color)    # area 25
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), c_color)    # area 4
	var groups := SvgColorSuggest.suggest(_rows(t))
	assert_eq(groups.size(), 1)
	assert_eq(int(groups[0]["count"]), 2)
	var colors: Array = groups[0]["colors"]
	var grouped_colors: Array[Color] = []
	for c in colors:
		grouped_colors.append(c["color"])
	assert_true(grouped_colors.has(a_color))
	assert_true(grouped_colors.has(b_color))
	assert_false(grouped_colors.has(c_color))


func test_gradient_filled_nodes_are_excluded() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.12, 0.10, 0.10))
	b.gradient = FaceGradient.new()
	assert_true(SvgColorSuggest.suggest(_rows(t)).is_empty())
	# `a` alone with a distant, non-gradient third node still finds a legitimate pair once the
	# gradient one is out of the running.
	var c := _colored_square(t, Vector2(0, 0), Vector2(1, 1), Color(0.11, 0.10, 0.10))
	var groups := SvgColorSuggest.suggest(_rows(t))
	assert_eq(groups.size(), 1)
	assert_eq(int(groups[0]["count"]), 2)
	var ids: PackedInt32Array = groups[0]["ids"]
	assert_true(ids.has(a.id))
	assert_true(ids.has(c.id))
	assert_false(ids.has(b.id))


func test_locked_nodes_are_excluded() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.12, 0.10, 0.10))
	b.locked = true
	assert_true(SvgColorSuggest.suggest(_rows(t)).is_empty())


func test_hidden_nodes_are_excluded() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.12, 0.10, 0.10))
	b.visible = false
	assert_true(SvgColorSuggest.suggest(_rows(t)).is_empty())


func test_zero_area_group_falls_back_to_count_based_shares() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(0, 0), Color(0.10, 0.10, 0.10))
	_colored_square(t, Vector2(0, 0), Vector2(0, 0), Color(0.12, 0.10, 0.10))
	var groups := SvgColorSuggest.suggest(_rows(t))
	assert_eq(groups.size(), 1)
	assert_true(is_equal_approx(float(groups[0]["area"]), 0.0))
	var colors: Array = groups[0]["colors"]
	for c in colors:
		assert_true(is_equal_approx(float(c["share"]), 0.5))


func test_average_is_the_exact_share_weighted_mean() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.0, 0.0, 0.0))  # area 16, share 16/20
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.05, 0.0, 0.0))  # area 4, share 4/20
	var groups := SvgColorSuggest.suggest(_rows(t))
	assert_eq(groups.size(), 1)
	var avg: Color = groups[0]["average"]
	var expected_r := 0.0 * (16.0 / 20.0) + 0.05 * (4.0 / 20.0)
	assert_true(is_equal_approx(avg.r, expected_r))


func test_average_stays_within_tolerance_of_the_dominant_colour() -> void:
	var t := _tree()
	var dominant := Color(0.10, 0.10, 0.10)
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), dominant)
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var groups := SvgColorSuggest.suggest(_rows(t))
	var avg: Color = groups[0]["average"]
	assert_lt(SvgMerge.color_distance(avg, dominant), SvgColorSuggest.DEFAULT_TOLERANCE)


# --- repaint() / count_changes() ------------------------------------------------------------------

func _assignment(ids: PackedInt32Array, color: Color) -> SvgColorSuggest.Assignment:
	var a := SvgColorSuggest.Assignment.new()
	a.ids = ids
	a.color = color
	return a


func test_repaint_sets_fill_on_every_member_and_returns_the_changed_count() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(1.0, 0.1, 0.1))
	var target := Color.RED
	var assignments: Array[SvgColorSuggest.Assignment] = [_assignment(PackedInt32Array([a.id, b.id]), target)]
	var changed := SvgColorSuggest.repaint(t, assignments)
	assert_eq(changed, 1)  # `a` was already RED -- only `b` actually changes
	assert_eq(t.get_node(a.id).fill, target)
	assert_eq(t.get_node(b.id).fill, target)


func test_count_changes_matches_repaints_own_return_value() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	var target := Color(0.10, 0.10, 0.10)
	var assignments: Array[SvgColorSuggest.Assignment] = [_assignment(PackedInt32Array([a.id, b.id]), target)]
	var predicted := SvgColorSuggest.count_changes(t, assignments)
	var actual := SvgColorSuggest.repaint(t, assignments)
	assert_eq(predicted, actual)


func test_repaint_skips_locked_and_missing_ids() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(0.10, 0.10, 0.10))
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.15, 0.10, 0.10))
	b.locked = true
	var target := Color(0.5, 0.5, 0.5)
	var missing_id := b.id + 1000
	var assignments: Array[SvgColorSuggest.Assignment] = [
		_assignment(PackedInt32Array([a.id, b.id, missing_id]), target),
	]
	var changed := SvgColorSuggest.repaint(t, assignments)
	assert_eq(changed, 1)
	assert_eq(t.get_node(a.id).fill, target)
	assert_ne(t.get_node(b.id).fill, target)  # locked -- untouched


func test_count_changes_is_zero_when_every_member_already_matches() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var assignments: Array[SvgColorSuggest.Assignment] = [_assignment(PackedInt32Array([a.id]), Color.RED)]
	assert_eq(SvgColorSuggest.count_changes(t, assignments), 0)
