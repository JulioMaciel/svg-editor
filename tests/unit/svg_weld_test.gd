extends "res://tests/framework/test_case.gd"
## SvgWeld: the lossy boolean-union sibling of SvgMerge. Covers the real union (anchor count drops
## below the input sum, area is conserved), curve recovery on a many-point circle approximation, a
## hole surviving when nothing covers it, a hole vanishing when a sibling covers it, a multi-member
## group, and the collapsed-target-transform reject path (SvgMerge's own eligibility/grouping gates
## are SvgMerge's own test file's job -- SvgWeld.apply trusts whatever groups() it is handed).

const PX_PER_CELL := 16
const ANCHOR_TOL := 0.1


func _tree() -> SvgTree:
	return SvgTree.new()


func _square_points(a: Vector2, b: Vector2) -> Array[Vector2]:
	return [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]


func _polygon_node(t: SvgTree, points: Array[Vector2], color: Color) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = color
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in points:
		sp.add_anchor(p)
	n.subpaths = [sp]
	return n


func _square_node(t: SvgTree, a: Vector2, b: Vector2, color: Color) -> SvgNode:
	return _polygon_node(t, _square_points(a, b), color)


func _circle_points(center: Vector2, radius: float, n: int) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	for i in n:
		var a := TAU * float(i) / float(n)
		pts.append(center + Vector2(cos(a), sin(a)) * radius)
	return pts


func _total_anchors(t: SvgTree, ids: PackedInt32Array) -> int:
	var total := 0
	for id in ids:
		var n := t.get_node(id)
		for sp in n.subpaths:
			total += sp.size()
	return total


func _weld(t: SvgTree, ids: PackedInt32Array,
		color_tolerance: float = SvgMerge.DEFAULT_COLOR_TOLERANCE) -> Dictionary:
	var planned := SvgMerge.plan(t, ids, color_tolerance)
	return SvgWeld.apply(t, planned["groups"], PX_PER_CELL, ANCHOR_TOL)


func _has_curve(n: SvgNode) -> bool:
	for sp in n.subpaths:
		if not sp.is_straight():
			return true
	return false


# --- the real union ---------------------------------------------------------------------------

## A square plus a taller rectangle sharing its right half unions into a 6-corner step shape --
## fewer than the 4+4 = 8 input corners (the DIAGONAL-offset pair used elsewhere in this file
## unions into an 8-corner staircase with no reduction at all, which is why this test picks a
## different overlap shape specifically to exercise real compression).
func test_two_overlapping_rectangles_weld_into_a_six_corner_step_with_fewer_anchors() -> void:
	var t := _tree()
	var a := _square_node(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _square_node(t, Vector2(2, 0), Vector2(4, 6), Color.RED)
	var before_anchors := _total_anchors(t, PackedInt32Array([a.id, b.id]))
	var res := _weld(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)
	assert_eq(res["removed"], 1)
	assert_eq(t.size(), 1)
	var survivor := t.get_node(b.id)  # b is topmost -> the weld target
	assert_not_null(survivor)
	var after_anchors := _total_anchors(t, PackedInt32Array([survivor.id]))
	assert_lt(after_anchors, before_anchors)


func test_welded_area_matches_the_true_union_area() -> void:
	var t := _tree()
	# Two 4x4 squares overlapping in a 2x2 corner -- union area is 16 + 16 - 4 = 28, computable by hand
	# so the test doesn't just compare against SvgFlatten's own area function circularly.
	var a := _square_node(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _square_node(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	var res := _weld(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)
	var survivor := t.get_node(b.id)
	var area := 0.0
	for sp in survivor.subpaths:
		area += absf(SvgFlatten.signed_area(sp.sample(SvgWeld.WELD_SAMPLE_UNIT)))
	assert_true(is_equal_approx(area, 28.0) or absf(area - 28.0) < 0.05, "union area ~28, got %f" % area)


func test_two_overlapping_circles_weld_into_a_curved_result_with_far_fewer_anchors() -> void:
	var t := _tree()
	var a := _polygon_node(t, _circle_points(Vector2(0, 0), 4.0, 32), Color.RED)
	var b := _polygon_node(t, _circle_points(Vector2(4, 0), 4.0, 32), Color.RED)
	var before_anchors := _total_anchors(t, PackedInt32Array([a.id, b.id]))  # 64
	var res := _weld(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)
	var survivor := t.get_node(b.id)
	var after_anchors := _total_anchors(t, PackedInt32Array([survivor.id]))
	assert_lt(after_anchors, before_anchors / 4)
	assert_true(_has_curve(survivor), "a welded circle pair should refit to real bezier curves")


## Two same-height rectangles overlapping only in a thin sliver fuse into ONE clean bigger
## rectangle -- exactly 4 corners, an unambiguous check that the union itself (not just the
## node-collapse) actually ran, with a hand-computed area to catch a wrong-shaped result.
func test_overlapping_rectangles_weld_into_one_clean_rectangle() -> void:
	var t := _tree()
	var a := _square_node(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _square_node(t, Vector2(3.99, 0), Vector2(7.99, 4), Color.RED)  # thin overlap sliver
	var res := _weld(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)
	assert_eq(t.size(), 1)
	var survivor := t.get_node(b.id)
	assert_eq(_total_anchors(t, PackedInt32Array([survivor.id])), 4)
	var area := 0.0
	for sp in survivor.subpaths:
		area += absf(SvgFlatten.signed_area(sp.sample(SvgWeld.WELD_SAMPLE_UNIT)))
	assert_true(absf(area - 31.96) < 0.05, "union area should be the 7.99x4 rectangle, got %f" % area)


func test_three_member_group_welds_into_one_node() -> void:
	var t := _tree()
	var a := _square_node(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _square_node(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	var c := _square_node(t, Vector2(4, 4), Vector2(8, 8), Color.RED)
	var res := _weld(t, PackedInt32Array([a.id, b.id, c.id]))
	assert_eq(res["groups"], 1)
	assert_eq(res["removed"], 2)
	assert_eq(t.size(), 1)


# --- holes -------------------------------------------------------------------------------------

func test_a_hole_survives_when_nothing_else_covers_it() -> void:
	var t := _tree()
	var donut_id := t.add(SvgNode.Kind.PATH)
	var donut := t.get_node(donut_id)
	donut.fill = Color.RED
	var outer := SvgSubpath.new()
	outer.closed = true
	for p in _square_points(Vector2(0, 0), Vector2(10, 10)):
		outer.add_anchor(p)
	var inner := SvgSubpath.new()
	inner.closed = true
	var inner_pts := _square_points(Vector2(3, 3), Vector2(7, 7))
	inner_pts.reverse()  # opposite winding -> hole under NONZERO
	for p in inner_pts:
		inner.add_anchor(p)
	donut.subpaths = [outer, inner]
	# Touches the donut's outer ring but nowhere near its hole (which sits at 3..7, 3..7).
	var tab := _square_node(t, Vector2(9, 0), Vector2(13, 4), Color.RED)
	var res := _weld(t, PackedInt32Array([donut_id, tab.id]))
	assert_eq(res["groups"], 1)
	var survivor := t.get_node(tab.id)
	var flat := SvgFlatten.build(_solo_tree(survivor))
	var found_hole := false
	for h in (flat["holes"] as Array):
		if not (h as Array).is_empty():
			found_hole = true
	assert_true(found_hole, "the donut's own hole must survive when nothing covers it")


func test_a_hole_vanishes_when_a_sibling_covers_it() -> void:
	var t := _tree()
	var donut_id := t.add(SvgNode.Kind.PATH)
	var donut := t.get_node(donut_id)
	donut.fill = Color.RED
	var outer := SvgSubpath.new()
	outer.closed = true
	for p in _square_points(Vector2(0, 0), Vector2(10, 10)):
		outer.add_anchor(p)
	var inner := SvgSubpath.new()
	inner.closed = true
	var inner_pts := _square_points(Vector2(3, 3), Vector2(7, 7))
	inner_pts.reverse()
	for p in inner_pts:
		inner.add_anchor(p)
	donut.subpaths = [outer, inner]
	# A same-colour plate covering the whole donut including its hole -- the hole must vanish.
	var plate := _square_node(t, Vector2(-1, -1), Vector2(11, 11), Color.RED)
	var res := _weld(t, PackedInt32Array([donut_id, plate.id]))
	assert_eq(res["groups"], 1)
	var survivor := t.get_node(plate.id)
	var flat := SvgFlatten.build(_solo_tree(survivor))
	for h in (flat["holes"] as Array):
		assert_true((h as Array).is_empty(), "a hole fully covered by a sibling must not survive")


## A throwaway single-node tree so SvgFlatten.build can classify one already-welded node's rings in
## isolation, independent of whatever else lived in the original tree.
func _solo_tree(n: SvgNode) -> SvgTree:
	var solo := SvgTree.new()
	var id := solo.add(SvgNode.Kind.PATH)
	var copy := solo.get_node(id)
	copy.fill = n.fill
	copy.fill_rule = n.fill_rule
	copy.subpaths = n.subpaths
	return solo


# --- reject path ---------------------------------------------------------------------------------

func test_a_determinant_collapsed_target_transform_leaves_the_group_untouched() -> void:
	var t := _tree()
	var a := _square_node(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _square_node(t, Vector2(2, 2), Vector2(6, 6), Color.RED)  # topmost -> the weld target
	b.transform = b.transform.scaled(Vector2(0.0, 0.0))
	var groups: Array[PackedInt32Array] = [PackedInt32Array([a.id, b.id])]
	var res := SvgWeld.apply(t, groups, PX_PER_CELL, ANCHOR_TOL)
	assert_eq(res["groups"], 0)
	assert_eq(res["rejected"], 1)
	assert_eq(t.size(), 2)


func test_empty_groups_is_a_no_op() -> void:
	var t := _tree()
	_square_node(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var before := t.to_json()
	var res := SvgWeld.apply(t, [], PX_PER_CELL, ANCHOR_TOL)
	assert_eq(res["groups"], 0)
	assert_eq(t.to_json(), before)
