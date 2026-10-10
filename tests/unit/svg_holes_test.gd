extends "res://tests/framework/test_case.gd"
## SvgHoles: Make Hole / Release Hole on an SVG tree -- the encloser search, the winding rule per fill rule,
## nested islands, refusals, and make/release as inverses.


func _square(a: Vector2, b: Vector2, reverse: bool = false) -> SvgSubpath:
	var pts: Array[Vector2] = [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
	if reverse:
		pts.reverse()
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in pts:
		sp.add_anchor(p)
	return sp


func _path(t: SvgTree, a: Vector2, b: Vector2, name: String = "", rule: int = SvgNode.FillRule.NONZERO) -> int:
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	var subs: Array[SvgSubpath] = [_square(a, b)]
	n.subpaths = subs
	n.name = name
	n.fill_rule = rule
	return id


func _ids(a: int) -> PackedInt32Array:
	return PackedInt32Array([a])


func test_a_path_inside_another_becomes_its_hole() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(10, 10), "big")
	var small := _path(t, Vector2(3, 3), Vector2(7, 7), "small")
	var plan := SvgHoles.plan_make(t, _ids(small))
	assert_eq(plan["refusal"], "")
	var touched := SvgHoles.make(t, plan["pairs"])
	assert_eq(touched, [big])
	assert_false(t.has(small))
	assert_eq(t.get_node(big).subpaths.size(), 2)
	assert_eq(SvgHoles.count(t.get_node(big)), 1)


func test_nonzero_reverses_the_ring_so_it_reads_as_a_hole() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(10, 10))
	var small := _path(t, Vector2(3, 3), Vector2(7, 7))  # same winding as the outer
	var plan := SvgHoles.plan_make(t, _ids(small))
	SvgHoles.make(t, plan["pairs"])
	var rings: Array[PackedVector2Array] = []
	for sp in t.get_node(big).subpaths:
		rings.append(sp.sample(SvgHoles.UNIT))
	assert_ne(SvgFlatten.signed_area(rings[0]) > 0.0, SvgFlatten.signed_area(rings[1]) > 0.0)
	var region := SvgFlatten.classify_rings(rings, SvgNode.FillRule.NONZERO)
	assert_eq((region["outers"] as Array).size(), 1)
	assert_eq(((region["holes"] as Array)[0] as Array).size(), 1)


func test_evenodd_appends_the_ring_as_is() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(10, 10), "", SvgNode.FillRule.EVENODD)
	var small := _path(t, Vector2(3, 3), Vector2(7, 7))
	var plan := SvgHoles.plan_make(t, _ids(small))
	SvgHoles.make(t, plan["pairs"])
	assert_eq(t.get_node(big).subpaths[1].anchors, _square(Vector2(3, 3), Vector2(7, 7)).anchors)
	assert_eq(SvgHoles.count(t.get_node(big)), 1)


func test_the_encloser_is_the_topmost_shape_beneath_that_encloses() -> void:
	var t := SvgTree.new()
	var bottom := _path(t, Vector2(0, 0), Vector2(20, 20), "bottom")
	var middle := _path(t, Vector2(1, 1), Vector2(12, 12), "middle")
	var narrow := _path(t, Vector2(10, 10), Vector2(30, 30), "narrow")  # only partly covers the pick
	var small := _path(t, Vector2(4, 4), Vector2(8, 8), "small")
	var found := SvgHoles.encloser(t, small)
	assert_eq(found["node"], middle)
	assert_ne(found["node"], bottom)
	assert_ne(found["node"], narrow)


func test_a_pick_with_nothing_beneath_is_refused() -> void:
	var t := SvgTree.new()
	var small := _path(t, Vector2(3, 3), Vector2(7, 7), "small")
	_path(t, Vector2(0, 0), Vector2(10, 10), "above")  # above it: never an encloser
	var plan := SvgHoles.plan_make(t, _ids(small))
	assert_contains(plan["refusal"], "no shape beneath")
	assert_contains(plan["refusal"], "'small'")
	assert_empty(plan["pairs"])


func test_a_pick_overlapping_a_hole_is_refused() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(20, 20), "big")
	var first := _path(t, Vector2(4, 4), Vector2(10, 10))
	SvgHoles.make(t, SvgHoles.plan_make(t, _ids(first))["pairs"])
	var second := _path(t, Vector2(8, 8), Vector2(14, 14), "second")  # half over the hole, half on solid
	var plan := SvgHoles.plan_make(t, _ids(second))
	assert_contains(plan["refusal"], "overlaps a hole of")
	assert_true(t.has(big))


func test_a_pick_wholly_inside_a_hole_falls_through_to_the_shape_beneath() -> void:
	var t := SvgTree.new()
	var floor_id := _path(t, Vector2(-5, -5), Vector2(25, 25), "floor")
	var big := _path(t, Vector2(0, 0), Vector2(20, 20), "big")
	var first := _path(t, Vector2(4, 4), Vector2(16, 16))
	SvgHoles.make(t, SvgHoles.plan_make(t, _ids(first))["pairs"])
	var inside := _path(t, Vector2(8, 8), Vector2(12, 12), "inside")
	var found := SvgHoles.encloser(t, inside)
	assert_eq(found["node"], floor_id)
	assert_ne(found["node"], big)


func test_refusals_for_groups_open_paths_and_holed_picks() -> void:
	var t := SvgTree.new()
	_path(t, Vector2(0, 0), Vector2(20, 20), "big")
	var group := t.add(SvgNode.Kind.GROUP)
	assert_contains(SvgHoles.inner_refusal(t, group), "not a path")
	var open_id := _path(t, Vector2(3, 3), Vector2(7, 7))
	t.get_node(open_id).subpaths[0].closed = false
	assert_contains(SvgHoles.inner_refusal(t, open_id), "open path")
	var locked := _path(t, Vector2(3, 3), Vector2(7, 7))
	t.get_node(locked).locked = true
	assert_contains(SvgHoles.inner_refusal(t, locked), "locked")
	var holed := _path(t, Vector2(0, 0), Vector2(10, 10), "holed")
	var inner := _path(t, Vector2(2, 2), Vector2(4, 4))
	SvgHoles.make(t, SvgHoles.plan_make(t, _ids(inner))["pairs"])
	assert_contains(SvgHoles.inner_refusal(t, holed), "release them first")


func test_two_picks_with_the_same_encloser_must_not_overlap() -> void:
	var t := SvgTree.new()
	_path(t, Vector2(0, 0), Vector2(20, 20), "big")
	var a := _path(t, Vector2(2, 2), Vector2(8, 8), "a")
	var b := _path(t, Vector2(6, 6), Vector2(12, 12), "b")
	var plan := SvgHoles.plan_make(t, PackedInt32Array([a, b]))
	assert_contains(plan["refusal"], "overlap")
	var c := _path(t, Vector2(14, 14), Vector2(18, 18), "c")
	assert_eq(SvgHoles.plan_make(t, PackedInt32Array([a, c]))["refusal"], "")


func test_a_transformed_group_is_compared_in_document_space() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(100, 100), "big")
	var group := t.add(SvgNode.Kind.GROUP)
	t.get_node(group).transform = Transform2D(0.0, Vector2(2, 2), 0.0, Vector2(40, 40))
	var small := t.add(SvgNode.Kind.PATH, group)
	var subs: Array[SvgSubpath] = [_square(Vector2(0, 0), Vector2(10, 10))]  # 20x20 at (40,40) in the document
	t.get_node(small).subpaths = subs
	var plan := SvgHoles.plan_make(t, _ids(small))
	assert_eq(plan["refusal"], "")
	SvgHoles.make(t, plan["pairs"])
	var ring: SvgSubpath = t.get_node(big).subpaths[1]
	var box := Rect2(ring.anchors[0], Vector2.ZERO)
	for p in ring.anchors:
		box = box.expand(p)
	assert_eq(box, Rect2(40, 40, 20, 20))


func test_release_turns_every_hole_into_its_own_node_above_the_encloser() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(30, 30), "big")
	var top := _path(t, Vector2(0, 0), Vector2(1, 1), "top")  # above everything: must stay above the new nodes
	var h1 := _path(t, Vector2(2, 2), Vector2(8, 8))
	var h2 := _path(t, Vector2(12, 12), Vector2(20, 20))
	SvgHoles.make(t, SvgHoles.plan_make(t, PackedInt32Array([h1, h2]))["pairs"])
	t.get_node(big).fill = Color.RED
	assert_eq(SvgHoles.count(t.get_node(big)), 2)
	assert_eq(SvgHoles.release_refusal(t, big), "")
	var made := SvgHoles.release(t, big)
	assert_eq(made.size(), 2)
	assert_eq(t.get_node(big).subpaths.size(), 1)
	assert_eq(SvgHoles.count(t.get_node(big)), 0)
	assert_eq(t.roots(), PackedInt32Array([big, made[0], made[1], top]))
	assert_eq(t.get_node(made[0]).fill, Color.RED)
	assert_true(t.get_node(made[0]).stroke_none)
	assert_eq(t.get_node(made[0]).name, "big hole")
	assert_eq(t.get_node(made[0]).subpaths.size(), 1)


func test_release_carries_an_island_inside_the_hole_and_it_stays_a_hole_there() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(30, 30), "big")
	var n := t.get_node(big)
	# outer CW (as built), hole reversed, island wound like the outer (solid in `big`).
	n.subpaths.append(_square(Vector2(5, 5), Vector2(25, 25), true))
	n.subpaths.append(_square(Vector2(12, 12), Vector2(18, 18)))
	assert_eq(SvgHoles.count(n), 1)
	var made := SvgHoles.release(t, big)
	assert_eq(made.size(), 1)
	assert_eq(n.subpaths.size(), 1)
	var released := t.get_node(made[0])
	assert_eq(released.subpaths.size(), 2)
	var rings: Array[PackedVector2Array] = []
	for sp in released.subpaths:
		rings.append(sp.sample(SvgHoles.UNIT))
	var region := SvgFlatten.classify_rings(rings, SvgNode.FillRule.NONZERO)
	assert_eq((region["outers"] as Array).size(), 1)
	assert_eq(((region["holes"] as Array)[0] as Array).size(), 1)


func test_make_then_release_round_trips_the_geometry() -> void:
	var t := SvgTree.new()
	var big := _path(t, Vector2(0, 0), Vector2(10, 10), "big")
	var small := _path(t, Vector2(3, 3), Vector2(7, 7))
	SvgHoles.make(t, SvgHoles.plan_make(t, _ids(small))["pairs"])
	var made := SvgHoles.release(t, big)
	assert_eq(made.size(), 1)
	var box := Rect2(t.get_node(made[0]).subpaths[0].anchors[0], Vector2.ZERO)
	for p in t.get_node(made[0]).subpaths[0].anchors:
		box = box.expand(p)
	assert_eq(box, Rect2(3, 3, 4, 4))
	assert_eq(t.get_node(big).subpaths.size(), 1)


func test_count_is_zero_without_holes() -> void:
	var t := SvgTree.new()
	var a := _path(t, Vector2(0, 0), Vector2(10, 10))
	assert_eq(SvgHoles.count(t.get_node(a)), 0)
	t.get_node(a).subpaths.append(_square(Vector2(20, 20), Vector2(30, 30)))  # disjoint sibling, not a hole
	assert_eq(SvgHoles.count(t.get_node(a)), 0)
	assert_eq(SvgHoles.release_refusal(t, a), "has no holes")
