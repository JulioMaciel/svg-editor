extends "res://tests/framework/test_case.gd"
## SvgHoleCover: what of a hole shows -- the hole less every opaque fill painted above its node.


## A closed straight square subpath, top-left `at`.
func _square(at: Vector2, side: float) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(at)
	sp.add_anchor(at + Vector2(side, 0.0))
	sp.add_anchor(at + Vector2(side, side))
	sp.add_anchor(at + Vector2(0.0, side))
	return sp


func _path(tree: SvgTree, at: Vector2, side: float, parent: int = -1) -> SvgNode:
	var n := tree.get_node(tree.add(SvgNode.Kind.PATH, parent))
	n.subpaths.append(_square(at, side))
	return n


## A tree whose first node is a "plate" with nothing on it yet; the hole tested is always the 10-cell
## square at (40, 40).
func _plate(tree: SvgTree) -> SvgNode:
	return _path(tree, Vector2.ZERO, 100.0)


func _hole() -> PackedVector2Array:
	return _square(Vector2(40.0, 40.0), 10.0).sample(SvgToGrid.SAMPLE_UNIT)


func _shown_area(parts: Array[Dictionary]) -> float:
	var a := 0.0
	for r in parts:
		a += RegionBool.net_area(r)
	return a


func test_a_hole_under_an_opaque_shape_painted_above_shows_nothing() -> void:
	var tree := SvgTree.new()
	var plate := _plate(tree)
	_path(tree, Vector2(39.0, 39.0), 12.0)
	assert_empty(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole()))


func test_a_shape_painted_below_covers_nothing() -> void:
	var tree := SvgTree.new()
	_path(tree, Vector2(39.0, 39.0), 12.0)
	var plate := _plate(tree)
	assert_lt(absf(_shown_area(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole())) - 100.0), 0.01)


func test_two_shapes_above_cover_a_hole_together() -> void:
	var tree := SvgTree.new()
	var plate := _plate(tree)
	_path(tree, Vector2(39.0, 39.0), 6.0).subpaths.append(_square(Vector2(39.0, 45.0), 6.0))
	_path(tree, Vector2(45.0, 39.0), 6.0).subpaths.append(_square(Vector2(45.0, 45.0), 6.0))
	assert_empty(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole()))


func test_a_partial_cover_leaves_the_rest_showing() -> void:
	var tree := SvgTree.new()
	var plate := _plate(tree)
	_path(tree, Vector2(39.0, 39.0), 6.0)  # covers x,y in [40, 45]: 25 of the hole's 100 cells²
	assert_lt(absf(_shown_area(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole())) - 75.0), 0.01)


## Only a shape that certainly hides what is under it counts: each of these is ignored.
func test_a_cover_must_be_visible_flat_opaque_and_unclipped() -> void:
	var cases: Array[Callable] = [
		func(n: SvgNode) -> void: n.fill = Color(1, 0, 0, 0.5),
		func(n: SvgNode) -> void: n.opacity = 0.5,
		func(n: SvgNode) -> void: n.visible = false,
		func(n: SvgNode) -> void: n.fill_none = true,
		func(n: SvgNode) -> void: n.gradient = FaceGradient.new(),
		func(n: SvgNode) -> void: n.clip_subpaths.append(_square(Vector2(0.0, 0.0), 1000.0)),
	]
	for i in cases.size():
		var tree := SvgTree.new()
		var plate := _plate(tree)
		cases[i].call(_path(tree, Vector2(39.0, 39.0), 12.0))
		assert_lt(absf(_shown_area(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole())) - 100.0), 0.01,
				"case %d is not a cover" % i)


func test_a_translucent_group_makes_its_children_no_cover() -> void:
	var tree := SvgTree.new()
	var plate := _plate(tree)
	var g := tree.get_node(tree.add(SvgNode.Kind.GROUP))
	g.opacity = 0.5
	_path(tree, Vector2(39.0, 39.0), 12.0, g.id)
	assert_lt(absf(_shown_area(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole())) - 100.0), 0.01)


## A hidden node is not drawn, so nothing is known to cover it: its whole hole shows.
func test_a_hidden_nodes_hole_is_returned_whole() -> void:
	var tree := SvgTree.new()
	var plate := _plate(tree)
	plate.visible = false
	_path(tree, Vector2(39.0, 39.0), 12.0)
	assert_lt(absf(_shown_area(SvgHoleCover.new(tree, 1.0).visible_parts(plate.id, _hole())) - 100.0), 0.01)


## Covers are measured in the same grid space as the hole: the conversion's scale applies to them.
func test_covers_take_the_grid_scale() -> void:
	var tree := SvgTree.new()
	var plate := _plate(tree)
	_path(tree, Vector2(19.5, 19.5), 6.0)  # (39, 39) + 12 once doubled
	assert_empty(SvgHoleCover.new(tree, 2.0).visible_parts(plate.id, _hole()))
