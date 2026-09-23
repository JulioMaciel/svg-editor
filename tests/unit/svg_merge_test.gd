extends "res://tests/framework/test_case.gd"
## SvgMerge: same-or-similar-colour subpath combine (lossless only at DEFAULT_COLOR_TOLERANCE).
## Covers the eligibility gates, the pairing key (colour, clip, tint_target, effective alpha), the
## hole-subtracted overlap-or-touch test, the z-order-safety run split with its same-colour-
## interloper exemption, exact append order (target's own subpaths last), the winding-
## normalization-and-verify step, empty-group pruning, and the colour-tolerance slider (the
## anchored-split chaining guard, max_shift, and the target always keeping its own fill).


func _tree() -> SvgTree:
	return SvgTree.new()


## A closed square as one subpath, wound in the given direction (CCW by default).
func _square(a: Vector2, b: Vector2, reverse: bool = false) -> SvgSubpath:
	var pts: Array[Vector2] = [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]
	if reverse:
		pts.reverse()
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in pts:
		sp.add_anchor(p)
	return sp


func _colored_square(t: SvgTree, a: Vector2, b: Vector2, color: Color, parent: int = -1,
		reverse: bool = false) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH, parent)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square(a, b, reverse)]
	return n


func _plan_and_apply(t: SvgTree, scope: PackedInt32Array = PackedInt32Array(),
		color_tolerance: float = SvgMerge.DEFAULT_COLOR_TOLERANCE) -> Dictionary:
	var planned := SvgMerge.plan(t, scope, color_tolerance)
	return SvgMerge.apply(t, planned["groups"])


# --- lossless combine ---------------------------------------------------------------------------

func test_two_overlapping_same_colour_squares_merge_into_one_node() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)
	assert_eq(res["removed"], 1)
	assert_eq(t.size(), 1)
	var survivor := t.get_node(b.id)  # b is topmost (added last) -> the merge target
	assert_not_null(survivor)
	assert_eq(survivor.subpaths.size(), 2)


func test_exact_bezier_survival_under_a_scaled_rotated_group() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	var group := t.get_node(gid)
	group.transform = Transform2D(deg_to_rad(30.0), Vector2(5, -2)).scaled(Vector2(2.0, 2.0))
	var src_id := t.add(SvgNode.Kind.PATH, gid)
	var src := t.get_node(src_id)
	src.fill = Color.BLUE
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0), Vector2.ZERO, Vector2(0, 1))
	sp.add_anchor(Vector2(4, 0), Vector2(1, 0), Vector2.ZERO)
	sp.add_anchor(Vector2(4, 4))
	sp.add_anchor(Vector2(0, 4))
	src.subpaths = [sp]

	# Target sized to actually overlap wherever the rotated/scaled group put src in world space --
	# picking an arbitrary fixed rect here would make the merge candidacy test (touch/overlap) the
	# thing under test, when what this test wants to prove is the exact transform composition.
	var world := t.world_transform(src_id)
	var world_bounds := Rect2(world * Vector2(0, 0), Vector2.ZERO)
	for corner in [Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		world_bounds = world_bounds.expand(world * corner)
	var target := _colored_square(t, world_bounds.position - Vector2(1, 1),
		world_bounds.position + world_bounds.size + Vector2(1, 1), Color.BLUE)

	var expected := sp.transformed(target.transform.affine_inverse() * world)

	var res := _plan_and_apply(t, PackedInt32Array([src_id, target.id]))
	assert_eq(res["groups"], 1)
	var survivor := t.get_node(target.id)
	assert_eq(survivor.subpaths.size(), 2)
	var moved := survivor.subpaths[0]  # src is lower paint order -> appended first
	for i in expected.anchors.size():
		assert_true(moved.anchors[i].is_equal_approx(expected.anchors[i]), "anchor %d" % i)
		assert_true(moved.in_handles[i].is_equal_approx(expected.in_handles[i]), "in_handle %d" % i)
		assert_true(moved.out_handles[i].is_equal_approx(expected.out_handles[i]), "out_handle %d" % i)


func test_append_order_puts_the_targets_own_subpaths_last() -> void:
	var t := _tree()
	var lower := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.GREEN)
	var upper := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.GREEN)
	_plan_and_apply(t, PackedInt32Array([lower.id, upper.id]))
	var survivor := t.get_node(upper.id)
	assert_eq(survivor.subpaths.size(), 2)
	# The lower member's subpath was appended FIRST, the target's own original subpath LAST -- ring
	# paint order within one node is subpath array order, and the target is the topmost member.
	assert_true(survivor.subpaths[0].anchors[0].is_equal_approx(Vector2(0, 0)))
	assert_true(survivor.subpaths[1].anchors[0].is_equal_approx(Vector2(2, 2)))


# --- eligibility: what never becomes a candidate -------------------------------------------------

func test_different_colours_do_not_merge() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.BLUE)
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)
	assert_eq(t.size(), 2)


func test_a_stroked_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.stroke_none = false
	b.stroke_width = 0.5
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_an_evenodd_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.fill_rule = SvgNode.FillRule.EVENODD
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_a_gradient_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.gradient = FaceGradient.new()
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_a_locked_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.locked = true
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_a_hidden_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.visible = false
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_a_needs_raster_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.needs_raster = true
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_a_node_with_its_own_clip_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	var clip := SvgSubpath.new()
	clip.closed = true
	for p in [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)]:
		clip.add_anchor(p)
	b.clip_subpaths = [clip]
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_a_translucent_node_never_merges() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	b.fill.a = 0.5
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


func test_nodes_under_different_clip_ancestors_never_merge() -> void:
	var t := _tree()
	var g1 := t.add(SvgNode.Kind.GROUP)
	var clip1 := SvgSubpath.new()
	clip1.closed = true
	for p in [Vector2(-10, -10), Vector2(1, -10), Vector2(1, 10), Vector2(-10, 10)]:
		clip1.add_anchor(p)
	t.get_node(g1).clip_subpaths = [clip1]
	var g2 := t.add(SvgNode.Kind.GROUP)
	var clip2 := SvgSubpath.new()
	clip2.closed = true
	for p in [Vector2(-10, -10), Vector2(10, -10), Vector2(10, 10), Vector2(-10, 10)]:
		clip2.add_anchor(p)
	t.get_node(g2).clip_subpaths = [clip2]
	var a := _colored_square(t, Vector2(0, 0), Vector2(0.5, 4), Color.RED, g1)
	var b := _colored_square(t, Vector2(0.1, 0), Vector2(0.6, 4), Color.RED, g2)
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)


# --- grouping: overlap / touch / disjoint ---------------------------------------------------------

func test_disjoint_same_colour_squares_are_left_alone() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(10, 10), Vector2(14, 14), Color.RED)
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)
	assert_eq(t.size(), 2)


func test_squares_within_touch_tolerance_do_merge() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(4.02, 0), Vector2(8, 4), Color.RED)  # gap < TOUCH_TOLERANCE_CELLS
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)


# --- z-order safety --------------------------------------------------------------------------------

func test_a_different_colour_interloper_blocks_the_run() -> void:
	var t := _tree()
	var red_a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var blue := _colored_square(t, Vector2(1, 1), Vector2(5, 5), Color.BLUE)  # overlaps both reds
	var red_c := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var planned := SvgMerge.plan(t, PackedInt32Array([red_a.id, red_c.id]))
	assert_empty(planned["groups"])
	assert_not_empty(planned["skipped"])


func test_a_same_colour_opaque_interloper_does_not_block_the_run() -> void:
	var t := _tree()
	var red_a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	# Sits strictly between red_a and red_c in paint order but nowhere near them geometrically --
	# harmless purely because it is the same opaque colour, exercising the exemption on its own
	# rather than relying on it also overlapping something.
	var red_between := _colored_square(t, Vector2(20, 20), Vector2(24, 24), Color.RED)
	var red_c := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var res := _plan_and_apply(t, PackedInt32Array([red_a.id, red_between.id, red_c.id]))
	assert_eq(res["groups"], 1)
	assert_eq(res["removed"], 1)  # only red_a folds into red_c -- red_between is never a group member
	assert_eq(t.size(), 2, "red_a merged away, red_between and the red_c survivor remain")


# --- winding --------------------------------------------------------------------------------------

func test_nested_opposite_wound_same_colour_squares_produce_two_outers_no_holes() -> void:
	var t := _tree()
	var outer := _colored_square(t, Vector2(0, 0), Vector2(10, 10), Color.RED, -1, false)
	var inner := _colored_square(t, Vector2(2, 2), Vector2(4, 4), Color.RED, -1, true)
	var res := _plan_and_apply(t, PackedInt32Array([outer.id, inner.id]))
	assert_eq(res["groups"], 1)
	var survivor := t.get_node(inner.id)
	var built := SvgFlatten.build(t)
	assert_eq((built["polygons"] as Array).size(), 2)
	for h in built["holes"]:
		assert_true((h as Array).is_empty())


func test_a_donut_merged_with_an_overlapping_disc_keeps_its_hole() -> void:
	var t := _tree()
	var donut_id := t.add(SvgNode.Kind.PATH)
	var donut := t.get_node(donut_id)
	donut.fill = Color.RED
	donut.subpaths = [_square(Vector2(0, 0), Vector2(10, 10), false),
		_square(Vector2(3, 3), Vector2(7, 7), true)]
	var disc := _colored_square(t, Vector2(8, 8), Vector2(12, 12), Color.RED)
	var res := _plan_and_apply(t, PackedInt32Array([donut_id, disc.id]))
	assert_eq(res["groups"], 1)
	var built := SvgFlatten.build(t)
	var holes: Array = built["holes"]
	var found_hole := false
	for h in holes:
		if not (h as Array).is_empty():
			found_hole = true
	assert_true(found_hole, "the donut's own hole must survive the merge")


func _donut(t: SvgTree, color: Color) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square(Vector2(0, 0), Vector2(10, 10), false),
		_square(Vector2(3, 3), Vector2(7, 7), true)]
	return n


## Regression (2026-09-23): a hole came back from Clipper as a separate ring and was treated as SOLID
## occupied area, so a shape sitting in a donut's window "touched" the donut. A square a whole cell
## clear of the rim touches nothing and must not be grouped with it.
func test_a_shape_in_a_same_colour_donuts_hole_does_not_touch_it() -> void:
	var t := _tree()
	var donut := _donut(t, Color.RED)
	var inner := _colored_square(t, Vector2(4, 4), Vector2(6, 6), Color.RED)
	var planned := SvgMerge.plan(t, PackedInt32Array([donut.id, inner.id]))
	assert_empty(planned["groups"])


## Same bug, other test: a different-colour DONUT painted between two members used to block their
## merge as if it covered the lower one, though that member sits entirely in the donut's window --
## lifting it above the donut cannot change a pixel.
func test_a_donut_interloper_does_not_block_a_merge_through_its_hole() -> void:
	var t := _tree()
	var low := _colored_square(t, Vector2(4, 4), Vector2(6, 6), Color.RED)
	_donut(t, Color.BLUE)
	var top := _colored_square(t, Vector2(5, 5), Vector2(6.5, 6.5), Color.RED)
	var res := _plan_and_apply(t, PackedInt32Array([low.id, top.id]))
	assert_eq(res["groups"], 1)
	assert_false(t.has(low.id))
	assert_eq(t.get_node(top.id).subpaths.size(), 2)


## The fix must not overshoot: an interloper whose SOLID band really covers the lower member still
## blocks the merge.
func test_a_donut_interloper_still_blocks_a_merge_under_its_band() -> void:
	var t := _tree()
	var low := _colored_square(t, Vector2(0.5, 0.5), Vector2(2, 2), Color.RED)  # under the band
	_donut(t, Color.BLUE)
	var top := _colored_square(t, Vector2(1, 1), Vector2(2.5, 2.5), Color.RED)
	var res := _plan_and_apply(t, PackedInt32Array([low.id, top.id]))
	assert_eq(res["groups"], 0)
	assert_true(t.has(low.id))


# --- structure & purity ----------------------------------------------------------------------------

func test_empty_groups_left_by_the_merge_are_pruned() -> void:
	var t := _tree()
	var g1 := t.add(SvgNode.Kind.GROUP)
	var g2 := t.add(SvgNode.Kind.GROUP)
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED, g1)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED, g2)
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 1)
	assert_true(res["pruned_groups"] >= 1)
	var remaining_groups := 0
	for id in t.ids():
		if t.get_node(id).is_group():
			remaining_groups += 1
	assert_eq(remaining_groups, 1, "only the survivor's own group should remain")


func test_plan_mutates_nothing() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	_colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)
	var before := t.to_json()
	SvgMerge.plan(t, PackedInt32Array([a.id]))
	assert_eq(t.to_json(), before)


func test_a_determinant_collapsed_target_transform_leaves_the_group_unmerged() -> void:
	# apply() is exercised directly with a hand-built group -- a collapsed transform makes the
	# target's own region degenerate, so going through plan()'s overlap test could never reach this
	# guard organically; this is the guard's own dedicated unit test.
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color.RED)  # topmost -> the merge target
	b.transform = b.transform.scaled(Vector2(0.0, 0.0))
	var groups: Array[PackedInt32Array] = [PackedInt32Array([a.id, b.id])]
	var res := SvgMerge.apply(t, groups)
	assert_eq(res["groups"], 0)
	assert_eq(t.size(), 2)


# --- colour tolerance --------------------------------------------------------------------------

func test_near_identical_colours_do_not_merge_at_the_default_tolerance() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.0, 0.0, 0.0))
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.9, 0.0, 0.0))  # distance 0.1
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]))
	assert_eq(res["groups"], 0)
	assert_eq(t.size(), 2)


func test_near_identical_colours_merge_once_the_tolerance_is_raised() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.0, 0.0, 0.0))
	var b := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.9, 0.0, 0.0))  # distance 0.1
	var res := _plan_and_apply(t, PackedInt32Array([a.id, b.id]), 0.2)
	assert_eq(res["groups"], 1)
	assert_eq(t.size(), 1)


func test_the_surviving_node_keeps_the_topmost_members_own_fill_unchanged() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.0, 0.0, 0.0))
	var top := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.9, 0.0, 0.0))  # topmost
	var top_fill := top.fill
	_plan_and_apply(t, PackedInt32Array(), 0.2)
	var survivor := t.get_node(top.id)
	assert_true(survivor.fill.is_equal_approx(top_fill), "merge never blends -- target keeps its own fill")


## When every member of a chained union-find group is ALSO directly within tolerance of the
## eventual anchor (the topmost member), the whole group merges as one -- with the anchor's own id
## last, matching apply()'s "last id is the target" convention.
func test_all_within_tolerance_of_the_anchor_merge_into_one_group() -> void:
	var t := _tree()
	var low := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.00, 0.0, 0.0))
	var mid := _colored_square(t, Vector2(1, 1), Vector2(5, 5), Color(0.95, 0.0, 0.0))
	var top := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.90, 0.0, 0.0))  # topmost
	var planned := SvgMerge.plan(t, PackedInt32Array([low.id, mid.id, top.id]), 0.12)
	var groups: Array[PackedInt32Array] = planned["groups"]
	assert_eq(groups.size(), 1)
	var g: PackedInt32Array = groups[0]
	assert_eq(g.size(), 3)
	assert_eq(g[g.size() - 1], top.id)  # the anchor -- always the last (topmost) id in its own group
	for id in g:
		var n := t.get_node(id)
		assert_lt(SvgMerge.color_distance(n.fill, top.fill), 0.12)


## The real chaining case: the ladder's ends are FURTHER apart than tolerance, so the anchored split
## must leave the bottom member in its own group rather than transitively fusing it with the top.
func test_a_colour_chain_beyond_tolerance_end_to_end_splits_into_two_groups() -> void:
	var t := _tree()
	var low := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.00, 0.0, 0.0))
	var mid := _colored_square(t, Vector2(1, 1), Vector2(5, 5), Color(0.94, 0.0, 0.0))  # 0.06 from low
	var top := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.88, 0.0, 0.0))  # 0.06 from mid, 0.12 from low
	var planned := SvgMerge.plan(t, PackedInt32Array([low.id, mid.id, top.id]), 0.08)
	var groups: Array[PackedInt32Array] = planned["groups"]
	# `top` anchors first (topmost), pulls in `mid` (0.06 < 0.08); `low` is 0.12 from `top` (over
	# tolerance) so it is left in its own leftover bucket -- which has size 1 and merges nothing.
	assert_eq(groups.size(), 1)
	assert_false((groups[0] as PackedInt32Array).has(low.id))
	assert_true((groups[0] as PackedInt32Array).has(mid.id))
	assert_true((groups[0] as PackedInt32Array).has(top.id))


func test_max_shift_reports_the_largest_member_to_target_distance() -> void:
	var t := _tree()
	var a := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.0, 0.0, 0.0))
	var top := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.9, 0.0, 0.0))
	var planned := SvgMerge.plan(t, PackedInt32Array([a.id, top.id]), 0.2)
	assert_true(is_equal_approx(float(planned["max_shift"]), SvgMerge.color_distance(a.fill, top.fill)))


## The z-order guard must still apply once the colour tolerance widens what counts as "the same" --
## a differently-coloured shape strictly between two now-groupable members still blocks the run.
func test_z_safety_still_blocks_when_the_colour_split_leaves_a_gap() -> void:
	var t := _tree()
	var bottom := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color(1.0, 0.0, 0.0))
	var interloper := _colored_square(t, Vector2(1, 1), Vector2(5, 5), Color.BLUE)  # different colour, overlaps both
	var top := _colored_square(t, Vector2(2, 2), Vector2(6, 6), Color(0.9, 0.0, 0.0))
	var res := _plan_and_apply(t, PackedInt32Array([bottom.id, interloper.id, top.id]), 0.2)
	assert_eq(res["groups"], 0, "the interloper must block the run even though bottom/top are within tolerance")
	assert_eq(t.size(), 3)
