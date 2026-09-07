extends "res://tests/framework/test_case.gd"
## SvgPicker: paint-order hit testing, hole pass-through, lock/hide rules, marquee containment, and
## anchor picking. Geometry comes from the same SvgFlatten call the canvas draws from, so "what you
## can click" is "what you can see".


func _tree() -> SvgTree:
	return SvgTree.new()


func _square(t: SvgTree, a: Vector2, b: Vector2, parent: int = -1, reverse: bool = false) -> int:
	var id := t.add(SvgNode.Kind.PATH, parent)
	var pts: Array[Vector2] = [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
	if reverse:
		pts.reverse()
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in pts:
		sp.add_anchor(p)
	t.get_node(id).subpaths = [sp]
	return id


func test_a_point_inside_a_node_picks_it() -> void:
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), id)


func test_a_point_outside_everything_picks_nothing() -> void:
	var t := _tree()
	_square(t, Vector2.ZERO, Vector2(10, 10))
	assert_eq(SvgPicker.node_at(t, Vector2(50, 50)), -1)


func test_the_topmost_node_wins_where_two_overlap() -> void:
	var t := _tree()
	_square(t, Vector2.ZERO, Vector2(10, 10))
	var top := _square(t, Vector2(2, 2), Vector2(8, 8))
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), top)


func test_clicking_through_a_hole_picks_what_is_behind_it() -> void:
	# A hole is genuinely not part of the node, exactly as the bake and the canvas both render it.
	var t := _tree()
	var behind := _square(t, Vector2(3, 3), Vector2(7, 7))
	var donut := t.add(SvgNode.Kind.PATH)
	var outer := SvgSubpath.new()
	outer.closed = true
	for p in [Vector2.ZERO, Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		outer.add_anchor(p)
	var hole := SvgSubpath.new()
	hole.closed = true
	for p in [Vector2(2, 2), Vector2(2, 8), Vector2(8, 8), Vector2(8, 2)]:
		hole.add_anchor(p)
	t.get_node(donut).subpaths = [outer, hole]
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), behind, "the hole must not claim the click")
	assert_eq(SvgPicker.node_at(t, Vector2(1, 1)), donut, "the ring itself still picks")


func test_a_hidden_node_is_not_pickable() -> void:
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	t.get_node(id).visible = false
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), -1)


func test_a_locked_node_is_visible_but_not_pickable() -> void:
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	t.get_node(id).locked = true
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), -1)
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5), true), id)


func test_a_stroke_only_path_is_pickable_along_its_stroke() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(10, 0))
	var n := t.get_node(id)
	n.subpaths = [sp]
	n.fill_none = true
	n.stroke_none = false
	n.stroke_width = 2.0
	assert_eq(SvgPicker.node_at(t, Vector2(5, 0.5)), id)
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), -1)


func test_a_group_transform_moves_where_its_child_is_pickable() -> void:
	var t := _tree()
	var g := t.add(SvgNode.Kind.GROUP)
	t.get_node(g).transform = Transform2D(0.0, Vector2(100, 0))
	_square(t, Vector2.ZERO, Vector2(10, 10), g)
	assert_eq(SvgPicker.node_at(t, Vector2(5, 5)), -1)
	assert_ne(SvgPicker.node_at(t, Vector2(105, 5)), -1)


func test_a_null_tree_picks_nothing() -> void:
	assert_eq(SvgPicker.node_at(null, Vector2.ZERO), -1)


# --- marquee -------------------------------------------------------------------------------------

func test_the_marquee_takes_only_fully_enclosed_nodes() -> void:
	var t := _tree()
	var inside := _square(t, Vector2(1, 1), Vector2(4, 4))
	_square(t, Vector2(8, 8), Vector2(20, 20))
	assert_eq(SvgPicker.nodes_in_rect(t, Rect2(0, 0, 6, 6)), PackedInt32Array([inside]))


func test_the_marquee_skips_locked_nodes() -> void:
	var t := _tree()
	var id := _square(t, Vector2(1, 1), Vector2(4, 4))
	t.get_node(id).locked = true
	assert_empty(SvgPicker.nodes_in_rect(t, Rect2(0, 0, 6, 6)))


func test_an_empty_marquee_takes_nothing() -> void:
	var t := _tree()
	_square(t, Vector2(1, 1), Vector2(4, 4))
	assert_empty(SvgPicker.nodes_in_rect(t, Rect2(0, 0, 0, 0)))


# --- bounds --------------------------------------------------------------------------------------

func test_world_bounds_covers_the_geometry() -> void:
	var t := _tree()
	var id := _square(t, Vector2(2, 3), Vector2(6, 9))
	assert_eq(SvgPicker.world_bounds(t.get_node(id), Transform2D.IDENTITY), Rect2(2, 3, 4, 6))


func test_selection_bounds_merges_several_nodes() -> void:
	var t := _tree()
	var a := _square(t, Vector2.ZERO, Vector2(2, 2))
	var b := _square(t, Vector2(8, 8), Vector2(10, 10))
	assert_eq(SvgPicker.selection_bounds(t, PackedInt32Array([a, b])), Rect2(0, 0, 10, 10))


func test_selection_bounds_of_nothing_is_empty() -> void:
	assert_eq(SvgPicker.selection_bounds(_tree(), PackedInt32Array()), Rect2())


# --- anchors -------------------------------------------------------------------------------------

func test_an_anchor_within_tolerance_is_found() -> void:
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	var key := SvgPicker.anchor_at(t.get_node(id), Transform2D.IDENTITY, Vector2(10.1, 0.1), 0.5)
	assert_eq(SvgSelection.anchor_subpath(key), 0)
	assert_eq(SvgSelection.anchor_index(key), 1)


func test_no_anchor_within_tolerance_returns_minus_one() -> void:
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	assert_eq(SvgPicker.anchor_at(t.get_node(id), Transform2D.IDENTITY, Vector2(5, 5), 0.5), -1)


func test_anchor_picking_respects_the_node_transform() -> void:
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	var xf := Transform2D(0.0, Vector2(100, 0))
	assert_ne(SvgPicker.anchor_at(t.get_node(id), xf, Vector2(100, 0), 0.5), -1)
	assert_eq(SvgPicker.anchor_at(t.get_node(id), xf, Vector2(0, 0), 0.5), -1)


func test_anchor_keys_round_trip_through_their_packing() -> void:
	var key := SvgSelection.anchor_key(3, 7)
	assert_eq(SvgSelection.anchor_subpath(key), 3)
	assert_eq(SvgSelection.anchor_index(key), 7)


## --- Regressions ---------------------------------------------------------------------------------

func test_a_clipped_away_region_is_not_pickable() -> void:
	# Regression: hit testing ignored clip paths, so you could select and drag geometry that the
	# canvas and the atlas both cut away.
	var t := _tree()
	var id := _square(t, Vector2.ZERO, Vector2(10, 10))
	var clip := SvgSubpath.new()
	clip.closed = true
	for p in [Vector2(0, 0), Vector2(5, 0), Vector2(5, 10), Vector2(0, 10)]:
		clip.add_anchor(p)
	t.get_node(id).clip_subpaths = [clip]
	assert_eq(SvgPicker.node_at(t, Vector2(2, 5)), id, "the surviving half still picks")
	assert_eq(SvgPicker.node_at(t, Vector2(8, 5)), -1, "the clipped-away half must not")
