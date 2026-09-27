extends "res://tests/framework/test_case.gd"
## SvgSimplify: structure cleanup (empty/single-child groups, identity fold), degenerate geometry
## (coincident anchors, sub-area subpaths, dead paths), lossy anchor reduction (bounded by the
## measured-against-the-original-artwork contract), and dropping fully-hidden shapes -- plus the
## preview()/run() parity that keeps the dialog's readout honest.


func _tree() -> SvgTree:
	return SvgTree.new()


func _square_subpath(a: Vector2, b: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	return sp


func _colored_square(t: SvgTree, a: Vector2, b: Vector2, color: Color, parent: int = -1) -> SvgNode:
	var id := t.add(SvgNode.Kind.PATH, parent)
	var n := t.get_node(id)
	n.fill = color
	n.subpaths = [_square_subpath(a, b)]
	return n


func _opts(structure := true, degenerate := true, reduce := true, hidden := true,
		tolerance := 0.25) -> SvgSimplify.Options:
	var o := SvgSimplify.Options.new()
	o.structure = structure
	o.degenerate = degenerate
	o.reduce_anchors = reduce
	o.drop_hidden = hidden
	o.tolerance_texels = tolerance
	return o


# --- structure --------------------------------------------------------------------------------

func test_an_empty_group_is_removed() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	var report := SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_true(report["changed"])
	assert_false(t.has(gid))


func test_single_child_group_collapses_composing_transform_and_opacity() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	var group := t.get_node(gid)
	group.transform = Transform2D(Vector2(2, 0), Vector2(0, 2), Vector2(5, 0))
	group.opacity = 0.5
	var child := _colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED, gid)
	child.transform = Transform2D(Vector2(1, 0), Vector2(0, 1), Vector2(1, 1))
	child.opacity = 0.8
	var expected_world := t.world_transform(child.id)
	var expected_opacity := group.opacity * child.opacity

	var report := SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_true(report["changed"])
	assert_false(t.has(gid))
	assert_true(t.has(child.id))
	assert_true(t.world_transform(child.id).is_equal_approx(expected_world),
		"the child's WORLD transform (not just its own field) must be unchanged")
	assert_true(is_equal_approx(child.opacity, expected_opacity))


func test_collapse_refused_for_a_clipped_group() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	var clip := SvgSubpath.new()
	clip.closed = true
	for p in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
		clip.add_anchor(p)
	t.get_node(gid).clip_subpaths = [clip]
	_colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED, gid)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_true(t.has(gid), "a clipped group has nowhere to put its clip on the child")


func test_collapse_refused_for_a_needs_raster_group() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	t.get_node(gid).needs_raster = true
	_colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED, gid)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_true(t.has(gid))


func test_collapse_refused_for_a_hidden_group() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	t.get_node(gid).visible = false
	_colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED, gid)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_true(t.has(gid), "collapsing a hidden group would make its child appear")


func test_collapse_is_not_refused_merely_for_non_unit_opacity() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	t.get_node(gid).opacity = 0.3
	var child := _colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED, gid)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_false(t.has(gid))
	assert_true(t.has(child.id))
	assert_true(is_equal_approx(child.opacity, 0.3))


func test_near_identity_transform_folds_to_the_literal_identity() -> void:
	var t := _tree()
	var n := _colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED)
	n.transform = Transform2D(Vector2(1, 0), Vector2(0, 1), Vector2(1e-7, -1e-7))
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_eq(n.transform, Transform2D.IDENTITY)
	assert_false(n.to_json().has("xf"))


# --- degenerate geometry -----------------------------------------------------------------------

func test_coincident_anchors_collapse_carrying_the_far_tangent() -> void:
	var t := _tree()
	var n := _colored_square(t, Vector2(0, 0), Vector2(10, 10), Color.RED)
	var sp := n.subpaths[0]
	# Insert a near-duplicate of anchor 1 right after it (add_anchor only appends, so this needs a
	# direct array insert to land ADJACENT to anchor 1), with a real outward handle on the far side
	# -- collapsing must keep that handle, not silently straighten the corner.
	var moved := Vector2(0, 2)
	sp.anchors.insert(2, sp.anchors[1] + Vector2(0.0001, 0))
	sp.in_handles.insert(2, Vector2.ZERO)
	sp.out_handles.insert(2, moved)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(true, true, false, false))
	assert_eq(n.subpaths[0].size(), 4)
	assert_true(n.subpaths[0].out_handles[1].is_equal_approx(moved))


func test_a_sub_area_closed_subpath_is_dropped() -> void:
	var t := _tree()
	var n := t.get_node(t.add(SvgNode.Kind.PATH))
	n.fill = Color.RED
	n.subpaths = [_square_subpath(Vector2(0, 0), Vector2(0.001, 0.001))]
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(true, true, false, false))
	assert_true(n.subpaths.is_empty())


func test_a_fill_none_strokeless_path_is_dropped() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill_none = true
	n.subpaths = [_square_subpath(Vector2(0, 0), Vector2(4, 4))]
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts())
	assert_false(t.has(id))


func test_a_stroked_sub_pixel_subpath_survives() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke_width = 0.2
	n.subpaths = [_square_subpath(Vector2(0, 0), Vector2(0.001, 0.001))]
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(true, true, false, false))
	assert_eq(n.subpaths.size(), 1, "a stroked node still paints a visible dot there")


# --- anchor reduction (lossy) -------------------------------------------------------------------

## A closed, STRAIGHT-edged regular polygon of `n` points approximating a circle -- what a real
## export tool's "flatten curves to points" produces, and simple enough to reason exactly about the
## deviation a merge introduces (every point already lies exactly on its own two straight chords).
func _ngon_subpath(radius: float, n: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(Vector2(radius * cos(a), radius * sin(a)))
	return sp


func test_anchor_reduction_stays_within_tolerance_of_the_original() -> void:
	var t := _tree()
	var n := t.get_node(t.add(SvgNode.Kind.PATH))
	n.fill = Color.RED
	# radius 2, 64 anchors: adjacent-pair merge sagitta is ~0.0096 world units, comfortably inside
	# the default tolerance's ~0.0156 local budget (0.25 texels / 16 px-per-cell), so this is a
	# realistic "reduce a 64-anchor circle" case, not a contrived one.
	var sp := _ngon_subpath(2.0, 64)
	var original_samples := sp.sample(64.0)
	n.subpaths = [sp]
	var before := sp.size()

	var report := SvgSimplify.run(t, PackedInt32Array(), 16,
		_opts(false, false, true, false, SvgSimplify.DEFAULT_TOLERANCE_TEXELS))
	assert_true(report["changed"])
	var after := n.subpaths[0].size()
	assert_lt(after, before)

	var reduced_samples := n.subpaths[0].sample(64.0)
	var local_tol := SvgSimplify.DEFAULT_TOLERANCE_TEXELS / 16.0  # tolerance_texels / px_per_cell
	for p in original_samples:
		var best := INF
		for i in range(reduced_samples.size()):
			var q := reduced_samples[i]
			var nxt := reduced_samples[(i + 1) % reduced_samples.size()]
			var c := Geometry2D.get_closest_point_to_segment(p, q, nxt)
			best = minf(best, p.distance_to(c))
		assert_lt(best, local_tol * 1.5, "reduced path strayed too far from the original")


func test_a_collinear_run_collapses_to_two_anchors() -> void:
	var t := _tree()
	var n := t.get_node(t.add(SvgNode.Kind.PATH))
	n.fill_none = true
	n.stroke_none = false
	n.stroke_width = 0.1
	var sp := SvgSubpath.new()
	sp.closed = false
	for x in [0.0, 1.0, 2.0, 3.0, 4.0, 5.0]:
		sp.add_anchor(Vector2(x, 0))
	n.subpaths = [sp]
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, true, false, 0.1))
	assert_eq(n.subpaths[0].size(), 2)


func test_a_closed_subpath_never_drops_below_three_anchors() -> void:
	var t := _tree()
	var n := t.get_node(t.add(SvgNode.Kind.PATH))
	n.fill = Color.RED
	var sp := SvgSubpath.new()
	sp.closed = true
	for x in [0.0, 1.0, 2.0, 3.0]:
		sp.add_anchor(Vector2(x, 0.0001 * sin(x)))  # nearly collinear, but still a real quadrilateral
	sp.add_anchor(Vector2(2.0, 3.0))
	n.subpaths = [sp]
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, true, false, 2.0))
	assert_gt(n.subpaths[0].size(), 2)


func test_a_shape_inside_a_heavily_scaled_group_survives_at_default_tolerance() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	t.get_node(gid).transform = Transform2D.IDENTITY.scaled(Vector2(100, 100))
	var n := _colored_square(t, Vector2(0, 0), Vector2(0.02, 0.02), Color.RED, gid)
	# In WORLD space this is a 2x2 texel square -- degenerate only if the tolerance were applied
	# without dividing by the group's own 100x scale.
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(true, true, false, false, SvgSimplify.DEFAULT_TOLERANCE_TEXELS))
	assert_true(t.has(n.id))
	assert_eq(n.subpaths.size(), 1)


# --- hidden shapes ------------------------------------------------------------------------------

func test_a_fully_covered_shape_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)  # opaque, on top, same footprint
	var report := SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_true(report["changed"])
	assert_false(t.has(under.id))
	assert_true(t.has(over.id))


func test_covered_by_a_translucent_shape_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	over.fill.a = 0.5
	var report := SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_false(report["changed"])
	assert_true(t.has(under.id))


func test_partially_covered_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(2, 4), Color.BLUE)  # only the left half
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_true(t.has(under.id))


## An opaque DONUT on top: its hole is a window, not cover. Regression (2026-09-23): the hole ring came
## back from Clipper as a separate polygon and was used as solid cover, so a holed outline hid every
## fill beneath it -- a traced illustration's black line-art node wiped out all 31 of its colour fills.
func _donut(t: SvgTree, outer_a: Vector2, outer_b: Vector2, hole_a: Vector2, hole_b: Vector2,
		color: Color) -> SvgNode:
	var n := _colored_square(t, outer_a, outer_b, color)
	var hole := _square_subpath(hole_a, hole_b)
	var reversed := SvgSubpath.new()
	reversed.closed = true
	for i in range(hole.anchors.size() - 1, -1, -1):
		reversed.add_anchor(hole.anchors[i])
	n.subpaths.append(reversed)
	return n


func test_a_shape_seen_through_a_coverers_hole_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(3, 3), Vector2(7, 7), Color.RED)  # fills the hole exactly
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_true(t.has(under.id))


func test_a_shape_under_a_donuts_solid_band_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0.5, 0.5), Vector2(2, 2), Color.RED)  # inside the band only
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_false(t.has(under.id))


## Covered JOINTLY: the donut's band hides the rim and a second shape plugs its window -- the part
## seen through the hole must still be subtracted by the later coverer.
func test_a_shape_hidden_by_a_donut_plus_a_plug_in_its_hole_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(1, 1), Vector2(9, 9), Color.RED)
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	_colored_square(t, Vector2(2.5, 2.5), Vector2(7.5, 7.5), Color.BLUE)  # plugs the window
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_false(t.has(under.id))


func test_a_shape_straddling_a_donuts_band_and_window_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(1, 1), Vector2(5, 5), Color.RED)  # band AND window
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_true(t.has(under.id))


func test_a_locked_hidden_shape_is_never_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	under.locked = true
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_true(t.has(under.id))


func test_a_tint_target_hidden_shape_is_never_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	under.tint_target = true
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_true(t.has(under.id))


func test_hidden_pass_is_skipped_when_a_needs_raster_node_exists() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	var raster_id := t.add(SvgNode.Kind.PATH)
	t.get_node(raster_id).needs_raster = true
	var report := SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, true))
	assert_false(report["changed"])
	assert_true(t.has(under.id))
	assert_not_empty(report["warnings"])


# --- preview/run parity, determinism, opt-out --------------------------------------------------

func test_preview_matches_run_and_leaves_the_tree_untouched() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)  # empty -- structure pass will remove it
	var before_json := t.to_json()
	var preview_report := SvgSimplify.preview(t, PackedInt32Array(), 16, _opts())
	assert_eq(t.to_json(), before_json, "preview() must not mutate the live tree")
	assert_true(preview_report["changed"])

	var t2 := _tree()
	t2.from_json(before_json)
	var run_report := SvgSimplify.run(t2, PackedInt32Array(), 16, _opts())
	assert_eq(preview_report["nodes_after"], run_report["nodes_after"])
	assert_eq(preview_report["anchors_after"], run_report["anchors_after"])


## preview_tree() is what the canvas-preview path draws (see .claude/docs/SVG_ASSETS.md "Preview
## state") -- its report must equal preview()'s (same passes, same clone), its returned tree must
## equal what run() itself produces against an equivalent clone, and the SOURCE tree passed in must
## stay untouched either way.
func test_preview_tree_report_matches_preview_and_its_tree_matches_run() -> void:
	var t := _tree()
	t.add(SvgNode.Kind.GROUP)  # empty -- structure pass will remove it
	var before_json := t.to_json()

	var report_only := SvgSimplify.preview(t, PackedInt32Array(), 16, _opts())
	var with_tree := SvgSimplify.preview_tree(t, PackedInt32Array(), 16, _opts())
	assert_eq(t.to_json(), before_json, "preview_tree() must not mutate the source tree")
	assert_eq(with_tree["report"], report_only)
	assert_ne(with_tree["tree"], t)

	var t2 := SvgTree.new()
	t2.from_json(before_json)
	SvgSimplify.run(t2, PackedInt32Array(), 16, _opts())
	assert_eq((with_tree["tree"] as SvgTree).to_json(), t2.to_json())


func test_every_pass_disabled_is_a_no_op() -> void:
	var t := _tree()
	t.add(SvgNode.Kind.GROUP)  # would otherwise be removed by the structure pass
	var report := SvgSimplify.run(t, PackedInt32Array(), 16, _opts(false, false, false, false))
	assert_false(report["changed"])
	assert_eq(t.size(), 1)


func test_options_describe_names_tolerance_and_enabled_passes() -> void:
	var o := SvgSimplify.Options.new()
	o.tolerance_texels = 0.5
	o.degenerate = false
	o.drop_hidden = false
	assert_eq(o.describe(), "tol=0.5 passes=structure,reduce_anchors")
