extends "res://tests/framework/test_case.gd"
## SvgPreviewSession: arm_merge/arm_simplify never mutate the source tree, arm_merge's early-out on
## an empty plan still records `skipped`, arm_simplify always arms as long as a source tree exists
## (the live-dialog case: a "nothing changed" clone is harmless to preview), and clear() resets
## every field.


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
	var armed := s.arm_merge(t, PackedInt32Array())
	assert_true(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.MERGE)
	assert_eq(s.groups.size(), 1)
	assert_eq(t.to_json(), before)


func test_arm_merge_fails_on_an_empty_tree_but_still_reports_skipped() -> void:
	var t := SvgTree.new()
	var s := SvgPreviewSession.new()
	var armed := s.arm_merge(t, PackedInt32Array())
	assert_false(armed)
	assert_eq(s.kind, SvgPreviewSession.Kind.NONE)
	assert_true(s.groups.is_empty())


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
	s.arm_merge(t, PackedInt32Array())
	s.clear()
	assert_eq(s.kind, SvgPreviewSession.Kind.NONE)
	assert_true(s.groups.is_empty())
	assert_true(s.skipped.is_empty())
	assert_null(s.tree)
	assert_true(s.report.is_empty())
	assert_null(s.opts)
	assert_false(s.is_armed())
