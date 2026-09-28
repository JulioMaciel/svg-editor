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


# --- backdrop: the one shape below that what shows of a hole shows ---------------------------

const TEXEL := 0.4


## A tree of `unders` (squares [at, side], each a path painted in turn) with the plate on top.
func _plate_over(tree: SvgTree, unders: Array) -> SvgNode:
	for u: Array in unders:
		_path(tree, u[0], u[1])
	return _plate(tree)


func _backdrop(tree: SvgTree, plate: SvgNode) -> SvgNode:
	var cover := SvgHoleCover.new(tree, 1.0)
	return cover.backdrop(plate.id, cover.visible_parts(plate.id, _hole()), TEXEL)


func test_the_backdrop_is_the_one_opaque_shape_under_what_shows() -> void:
	var tree := SvgTree.new()
	var plate := _plate_over(tree, [[Vector2(30.0, 30.0), 30.0]])
	assert_eq(_backdrop(tree, plate), tree.get_node(tree.roots()[0]))


## Shapes below that miss the hole are passed over; the nearest one under it wins.
func test_the_backdrop_is_the_nearest_shape_under_the_hole() -> void:
	var tree := SvgTree.new()
	var plate := _plate_over(tree, [[Vector2(30.0, 30.0), 30.0], [Vector2(35.0, 35.0), 20.0], [Vector2(0.0, 0.0), 5.0]])
	assert_eq(_backdrop(tree, plate), tree.get_node(tree.roots()[1]))


## Only what SHOWS must lie on the shape below: the rest of the hole is hidden above anyway.
func test_the_backdrop_need_only_lie_under_what_shows() -> void:
	var tree := SvgTree.new()
	var plate := _plate_over(tree, [[Vector2(45.0, 39.0), 12.0]])  # under x in [45, 57] only
	_path(tree, Vector2(39.0, 39.0), 6.0)  # above: hide x in [40, 45]
	_path(tree, Vector2(39.0, 45.0), 6.0)
	assert_eq(_backdrop(tree, plate), tree.get_node(tree.roots()[0]))


## Each of these has no one shape to stand in for what shows: two shapes side by side, a shape that is
## not a cover (translucent) nearer than an opaque one, and nothing below at all.
func test_no_backdrop_unless_one_opaque_shape_shows() -> void:
	var two := SvgTree.new()
	_path(two, Vector2(30.0, 30.0), 15.0)  # x in [30, 45]
	_path(two, Vector2(45.0, 30.0), 15.0)  # x in [45, 60]
	assert_null(_backdrop(two, _plate(two)), "two shapes show")

	var translucent := SvgTree.new()
	_path(translucent, Vector2(30.0, 30.0), 30.0)
	_path(translucent, Vector2(35.0, 35.0), 20.0).fill = Color(1, 0, 0, 0.5)
	assert_null(_backdrop(translucent, _plate(translucent)), "a translucent shape shows")

	var bare := SvgTree.new()
	assert_null(_backdrop(bare, _plate_over(bare, [[Vector2(0.0, 0.0), 5.0]])), "the empty backdrop shows")


## A shape below whose STROKE alone reaches into what shows paints there too: no backdrop.
func test_a_stroke_reaching_the_hole_from_below_blocks_the_backdrop() -> void:
	var tree := SvgTree.new()
	_path(tree, Vector2(30.0, 30.0), 30.0)
	var ring := _path(tree, Vector2(30.0, 30.0), 9.0)  # control box ends at 39, the hole starts at 40
	ring.fill_none = true
	ring.stroke_none = false
	ring.stroke_width = 4.0
	assert_null(_backdrop(tree, _plate(tree)))


## Nothing to repaint: a hole that shows only specks, or whose node is not drawn.
func test_no_backdrop_for_specks_or_a_hidden_node() -> void:
	var covered := SvgTree.new()
	var plate := _plate_over(covered, [[Vector2(30.0, 30.0), 30.0]])
	_path(covered, Vector2(39.0, 39.0), 12.0)
	assert_null(_backdrop(covered, plate), "the hole is hidden above")

	var hidden := SvgTree.new()
	var hidden_plate := _plate_over(hidden, [[Vector2(30.0, 30.0), 30.0]])
	hidden_plate.visible = false
	assert_null(_backdrop(hidden, hidden_plate))


## The speck test the conversion fills holes by: sub-texel narrow AND under 4 texels².
func test_a_speck_is_narrow_and_small() -> void:
	var speck := RegionBool.make(_square(Vector2.ZERO, 0.3).sample(SvgToGrid.SAMPLE_UNIT))
	var slit := RegionBool.make(_rect(Vector2.ZERO, Vector2(0.3, 10.0)))
	var blob := RegionBool.make(_square(Vector2.ZERO, 0.6).sample(SvgToGrid.SAMPLE_UNIT))
	assert_true(SvgHoleCover.is_speck(speck, TEXEL))
	assert_false(SvgHoleCover.is_speck(slit, TEXEL), "long")
	assert_false(SvgHoleCover.is_speck(blob, TEXEL), "a texel wide")
	assert_true(SvgHoleCover.only_specks([] as Array[Dictionary], TEXEL), "nothing at all")
	assert_false(SvgHoleCover.only_specks([speck, blob] as Array[Dictionary], TEXEL))


func _rect(at: Vector2, size: Vector2) -> PackedVector2Array:
	return PackedVector2Array([at, at + Vector2(size.x, 0.0), at + size, at + Vector2(0.0, size.y)])
