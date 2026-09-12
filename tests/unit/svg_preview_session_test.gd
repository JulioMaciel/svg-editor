extends "res://tests/framework/test_case.gd"
## SvgPreviewSession: arm_merge/arm_weld/arm_simplify never mutate the source tree, arm_merge/
## arm_weld arm a real merged/welded CLONE (SvgMerge.apply/SvgWeld.apply against a throwaway
## round-trip, same idiom arm_simplify uses) and still set kind == MERGE/WELD + record
## `skipped`/`max_shift` even when nothing would merge/weld (the live-dialog case, same "always
## arms" contract arm_simplify already had), and clear() resets every field.


func _two_overlapping_squares() -> SvgTree:
	var t := SvgTree.new()
	var a := t.add(SvgNode.Kind.PATH)
	var na := t.get_node(a)
	na.subpaths = [_square(Vector2(0, 0), 4.0)]
	na.fill = Color.RED
	var b := t.add(SvgNode.Kind.PATH)
	var nb := t.get_node(b)
	nb.subpaths = [_square(Vector2(2, 2), 4.0)]
	nb.fill = Color.RED
	return t


## A square plus a taller rectangle sharing its right half -- unions into a 6-corner step shape,
## fewer than the 4+4 = 8 input corners. Unlike _two_overlapping_squares' diagonal offset (which
## unions into an 8-corner staircase with no reduction at all), this pair is what exercises real
## anchor-count compression.
func _square_and_taller_rectangle() -> SvgTree:
	var t := SvgTree.new()
	var a := t.add(SvgNode.Kind.PATH)
	var na := t.get_node(a)
	na.subpaths = [_rect(Vector2(0, 0), Vector2(4, 4))]
	na.fill = Color.RED
	var b := t.add(SvgNode.Kind.PATH)
	var nb := t.get_node(b)
	nb.subpaths = [_rect(Vector2(2, 0), Vector2(4, 6))]
	nb.fill = Color.RED
	return t


func _rect(a: Vector2, b: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.anchors = PackedVector2Array([a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)])
	sp.in_handles = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	sp.out_handles = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	return sp


func _square(origin: Vector2, s: float) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.anchors = PackedVector2Array([origin, origin + Vector2(s, 0), origin + Vector2(s, s), origin + Vector2(0, s)])
	sp.in_handles = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	sp.out_handles = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	return sp


func test_arm_merge_succeeds_and_never_mutates_the_source() -> void:
	var t := _two_overlapping_squares()
	var before := t.to_json()
	var s := SvgPreviewSession.new()
	var armed := s.arm_merge(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE)
	assert_true(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.MERGE)
	assert_eq(s.groups.size(), 1)
	assert_eq(t.to_json(), before)


## The armed `tree` is a real merged CLONE (SvgMerge.apply run against a throwaway round-trip), not
## just the plan -- so the canvas can show the actual recoloured result, same as SIMPLIFY.
func test_arm_merge_arms_a_clone_with_the_merge_already_applied() -> void:
	var t := _two_overlapping_squares()
	var s := SvgPreviewSession.new()
	s.arm_merge(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE)
	assert_not_null(s.tree)
	assert_ne(s.tree, t)
	assert_eq(t.size(), 2)  # source untouched
	assert_eq((s.tree as SvgTree).size(), 1)  # the clone already merged
	assert_eq(int(s.report.get("groups", 0)), 1)


func test_arm_merge_on_an_empty_tree_still_arms_kind_but_finds_nothing() -> void:
	var t := SvgTree.new()
	var s := SvgPreviewSession.new()
	var armed := s.arm_merge(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE)
	assert_false(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.MERGE)  # "always arms" -- same contract as arm_simplify
	assert_true(s.groups.is_empty())
	assert_null(s.tree)


func test_arm_weld_succeeds_and_never_mutates_the_source() -> void:
	var t := _two_overlapping_squares()
	var before := t.to_json()
	var s := SvgPreviewSession.new()
	var armed := s.arm_weld(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE, 16,
		SvgWeld.DEFAULT_ANCHOR_TOLERANCE_TEXELS)
	assert_true(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.WELD)
	assert_eq(s.groups.size(), 1)
	assert_eq(t.to_json(), before)


## The armed `tree` is a real welded CLONE (SvgWeld.apply run against a throwaway round-trip), with
## the two overlapping shapes collapsed into one node with FEWER anchors than the sum -- the actual
## union, not a subpath stack.
func test_arm_weld_arms_a_clone_with_the_weld_already_applied() -> void:
	var t := _square_and_taller_rectangle()
	var s := SvgPreviewSession.new()
	s.arm_weld(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE, 16,
		SvgWeld.DEFAULT_ANCHOR_TOLERANCE_TEXELS)
	assert_not_null(s.tree)
	assert_ne(s.tree, t)
	assert_eq(t.size(), 2)  # source untouched
	var clone: SvgTree = s.tree
	assert_eq(clone.size(), 1)  # the clone already welded
	assert_eq(int(s.report.get("groups", 0)), 1)
	var survivor_anchors := 0
	for id in clone.ids():
		for sp in clone.get_node(id).subpaths:
			survivor_anchors += sp.size()
	assert_lt(survivor_anchors, 8)  # < the 4+4 input anchors -- the union actually ran


func test_arm_weld_on_an_empty_tree_still_arms_kind_but_finds_nothing() -> void:
	var t := SvgTree.new()
	var s := SvgPreviewSession.new()
	var armed := s.arm_weld(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE, 16,
		SvgWeld.DEFAULT_ANCHOR_TOLERANCE_TEXELS)
	assert_false(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.WELD)  # "always arms" -- same contract as arm_merge
	assert_true(s.groups.is_empty())
	assert_null(s.tree)


func test_arm_simplify_produces_a_different_instance_and_never_mutates_the_source() -> void:
	var t := _two_overlapping_squares()
	var before := t.to_json()
	var s := SvgPreviewSession.new()
	var opts := SvgSimplify.Options.new()
	var armed := s.arm_simplify(t, PackedInt32Array(), 16, opts)
	assert_true(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.SIMPLIFY)
	assert_ne(s.tree, t)
	assert_eq(t.to_json(), before)


func test_arm_simplify_arms_even_when_nothing_would_change() -> void:
	var t := SvgTree.new()
	var s := SvgPreviewSession.new()
	var opts := SvgSimplify.Options.new()
	opts.structure = false
	opts.degenerate = false
	opts.reduce_anchors = false
	opts.drop_hidden = false
	var armed := s.arm_simplify(t, PackedInt32Array(), 16, opts)
	assert_true(armed)
	assert_false(bool(s.report.get("changed", true)))


func test_arm_simplify_fails_on_a_null_tree() -> void:
	var s := SvgPreviewSession.new()
	var opts := SvgSimplify.Options.new()
	assert_false(s.arm_simplify(null, PackedInt32Array(), 16, opts))


func test_clear_resets_every_field() -> void:
	var t := _two_overlapping_squares()
	var s := SvgPreviewSession.new()
	s.arm_merge(t, PackedInt32Array(), SvgMerge.DEFAULT_COLOR_TOLERANCE)
	s.clear()
	assert_eq(s.kind, SvgPreviewSession.Kind.NONE)
	assert_true(s.groups.is_empty())
	assert_true(s.skipped.is_empty())
	assert_eq(s.max_shift, 0.0)
	assert_null(s.tree)
	assert_true(s.report.is_empty())
	assert_null(s.opts)
	assert_false(s.is_armed())
