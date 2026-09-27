extends "res://tests/framework/test_case.gd"
## SvgFilter: scope snapshotting (stats), colour clustering (palette), range summary (ranges), and
## criteria matching (match_ids) -- the pure logic behind the SVG toolbar's Filter panel. Pure
## RefCounted, no scene tree needed.


func _tree() -> SvgTree:
	return SvgTree.new()


## A closed axis-aligned square as one subpath, CCW -- area == (b.x - a.x) * (b.y - a.y), 4 anchors.
func _square(a: Vector2, b: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	return sp


func _colored_square(t: SvgTree, a: Vector2, b: Vector2, color: Color, parent: int = -1) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH, parent)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square(a, b)]
	return n


# --- stats() -----------------------------------------------------------------------------------

func test_stats_returns_one_row_per_path_with_area_and_anchor_count() -> void:
	var t := _tree()
	var n := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)  # area 16
	var rows := SvgFilter.stats(t, PackedInt32Array([n.id]))
	assert_eq(rows.size(), 1)
	var row: Dictionary = rows[0]
	assert_eq(int(row["id"]), n.id)
	assert_true(bool(row["has_fill"]))
	assert_false(bool(row["has_stroke"]))
	assert_true(is_equal_approx(float(row["area"]), 16.0))
	assert_eq(int(row["anchors"]), 4)


func test_a_group_in_scope_expands_to_its_path_descendants() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	var a := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED, gid)
	var b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.BLUE, gid)
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.GREEN)  # outside the group -- must NOT appear
	var rows := SvgFilter.stats(t, PackedInt32Array([gid]))
	assert_eq(rows.size(), 2)
	var ids := PackedInt32Array()
	for row in rows:
		ids.append(int(row["id"]))
	assert_true(ids.has(a.id))
	assert_true(ids.has(b.id))


func test_stats_includes_hidden_nodes() -> void:
	var t := _tree()
	var n := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)
	n.visible = false
	var rows := SvgFilter.stats(t, PackedInt32Array())
	assert_eq(rows.size(), 1)
	assert_eq(int(rows[0]["id"]), n.id)


func test_stats_area_subtracts_the_nodes_own_hole() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = Color.RED
	n.fill_rule = SvgNode.FillRule.EVENODD
	var outer := _square(Vector2(0, 0), Vector2(4, 4))  # area 16
	var inner := _square(Vector2(1, 1), Vector2(3, 3))  # area 4, nested -> EVENODD hole
	n.subpaths = [outer, inner]
	var rows := SvgFilter.stats(t, PackedInt32Array([id]))
	assert_true(is_equal_approx(float(rows[0]["area"]), 12.0))


func test_stats_never_mutates_the_tree() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var before := t.to_json()
	SvgFilter.stats(t, PackedInt32Array())
	assert_eq(t.to_json(), before)


# --- palette() -----------------------------------------------------------------------------------

func test_palette_clusters_within_tolerance_and_sorts_by_count_descending() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(1.0, 0.0, 0.0))
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.98, 0.0, 0.0))  # within tolerance of red
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color(0.0, 0.0, 1.0))
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var pal := SvgFilter.palette(rows, "fill", 0.1)
	assert_eq(pal.size(), 2)
	assert_eq(int(pal[0]["count"]), 2)  # the red cluster, dominant, chips first
	assert_eq(int(pal[1]["count"]), 1)


func test_palette_ignores_rows_with_no_fill() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill_none = true
	n.subpaths = [_square(Vector2(0, 0), Vector2(2, 2))]
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var pal := SvgFilter.palette(rows, "fill", 0.02)
	assert_true(pal.is_empty())


# --- ranges() -----------------------------------------------------------------------------------

func test_ranges_spans_the_scopes_area_and_anchors() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)  # area 4
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)  # area 16
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var rng := SvgFilter.ranges(rows)
	assert_true(is_equal_approx(float(rng["area_min"]), 4.0))
	assert_true(is_equal_approx(float(rng["area_max"]), 16.0))
	assert_eq(int(rng["anchors_min"]), 4)
	assert_eq(int(rng["anchors_max"]), 4)


func test_ranges_on_an_empty_scope_is_zeroed() -> void:
	var rng := SvgFilter.ranges([])
	assert_true(is_equal_approx(float(rng["area_min"]), 0.0))
	assert_true(is_equal_approx(float(rng["area_max"]), 0.0))


# --- match_ids() ---------------------------------------------------------------------------------

func test_an_empty_criteria_matches_every_row_in_scope() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var b := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var matched := SvgFilter.match_ids(rows, SvgFilter.Criteria.new())
	assert_eq(matched.size(), 2)
	assert_true(matched.has(a.id))
	assert_true(matched.has(b.id))


func test_match_ids_ands_colour_and_area_clauses() -> void:
	var t := _tree()
	var small_red := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)  # area 4
	var big_red := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)    # area 16
	_colored_square(t, Vector2(0, 0), Vector2(6, 6), Color.BLUE)                  # area 36, wrong colour
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	c.area_min = 10.0  # excludes small_red (area 4), keeps big_red (area 16)
	var matched := SvgFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], big_red.id)
	assert_false(matched.has(small_red.id))


func test_invert_returns_the_complement_within_scope() -> void:
	var t := _tree()
	var red_a := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var red_b := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)
	var blue := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.BLUE)
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var c := SvgFilter.Criteria.new()
	c.fills = [Color.RED]
	c.color_tolerance = 0.05
	c.invert = true
	var matched := SvgFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], blue.id)
	assert_false(matched.has(red_a.id))
	assert_false(matched.has(red_b.id))


func test_match_ids_filters_by_anchor_count() -> void:
	var t := _tree()
	var quad := _colored_square(t, Vector2(0, 0), Vector2(2, 2), Color.RED)  # 4 anchors
	var tri_id := t.add(SvgNode.Kind.PATH)
	var tri := t.get_node(tri_id)
	tri.fill = Color.RED
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(2, 0))
	sp.add_anchor(Vector2(1, 2))
	tri.subpaths = [sp]
	var rows := SvgFilter.stats(t, PackedInt32Array())
	var c := SvgFilter.Criteria.new()
	c.anchors_min = 4
	c.anchors_max = 4
	var matched := SvgFilter.match_ids(rows, c)
	assert_eq(matched.size(), 1)
	assert_eq(matched[0], quad.id)
	assert_false(matched.has(tri.id))


func test_describe_lists_only_the_set_constraints() -> void:
	var c := SvgFilter.Criteria.new()
	assert_eq(c.describe(), "any")
	c.strokes = [Color.BLACK]
	c.anchors_min = 3
	assert_true(c.describe().begins_with("stroke=#000000ff tol="))
	assert_true(c.describe().ends_with(" anchors=3.."))
