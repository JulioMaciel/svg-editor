extends "res://tests/framework/test_case.gd"
## SvgPrepass: the SVG -> grid conversion's lossless pre-pass -- degenerate geometry (coincident
## anchors, sub-area subpaths, paths that can never paint) and fully-hidden shapes. Also pins what it
## must NOT do: reduce anchors or restructure groups (a group becomes a named layer).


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


# --- what it leaves alone ------------------------------------------------------------------------

func test_groups_are_never_removed_or_collapsed() -> void:
	var t := _tree()
	var empty_gid := t.add(SvgNode.Kind.GROUP)
	var gid := t.add(SvgNode.Kind.GROUP)
	var child := _colored_square(t, Vector2(0, 0), Vector2(1, 1), Color.RED, gid)
	SvgPrepass.run(t, 16)
	assert_true(t.has(empty_gid))
	assert_true(t.has(gid), "a single-child group is a named layer to be -- never collapsed")
	assert_eq(child.parent_id, gid)


func test_anchors_are_never_reduced() -> void:
	var t := _tree()
	var n := t.get_node(t.add(SvgNode.Kind.PATH))
	n.fill = Color.RED
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in 64:
		var a := TAU * float(i) / 64.0
		sp.add_anchor(Vector2(2.0 * cos(a), 2.0 * sin(a)))
	n.subpaths = [sp]
	SvgPrepass.run(t, 16)
	assert_eq(n.subpaths[0].size(), 64, "reducing anchors is grid Simplify's job, not the pre-pass's")


func test_run_reports_the_node_count_before_and_after() -> void:
	var t := _tree()
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)  # hidden by the next one
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	var report := SvgPrepass.run(t, 16)
	assert_eq(int(report["nodes"]), 2)
	assert_eq(int(report["nodes_after"]), 1)
	assert_empty(report["warnings"])


# --- degenerate geometry -------------------------------------------------------------------------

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
	SvgPrepass.run(t, 16)
	assert_eq(n.subpaths[0].size(), 4)
	assert_true(n.subpaths[0].out_handles[1].is_equal_approx(moved))


func test_a_sub_area_closed_subpath_is_dropped() -> void:
	var t := _tree()
	var n := t.get_node(t.add(SvgNode.Kind.PATH))
	n.fill = Color.RED
	n.subpaths = [_square_subpath(Vector2(0, 0), Vector2(0.001, 0.001))]
	SvgPrepass.run(t, 16)
	assert_true(n.subpaths.is_empty())


func test_a_fill_none_strokeless_path_is_emptied_but_kept() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill_none = true
	n.subpaths = [_square_subpath(Vector2(0, 0), Vector2(4, 4))]
	SvgPrepass.run(t, 16)
	assert_true(t.has(id), "an emptied PATH converts to nothing; removing it is not the pre-pass's job")
	assert_true(n.subpaths.is_empty(), "it can never paint anything")


func test_a_stroked_sub_pixel_subpath_survives() -> void:
	var t := _tree()
	var id := t.add(SvgNode.Kind.PATH)
	var n := t.get_node(id)
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke_width = 0.2
	n.subpaths = [_square_subpath(Vector2(0, 0), Vector2(0.001, 0.001))]
	SvgPrepass.run(t, 16)
	assert_eq(n.subpaths.size(), 1, "a stroked node still paints a visible dot there")


func test_a_shape_inside_a_heavily_scaled_group_survives() -> void:
	var t := _tree()
	var gid := t.add(SvgNode.Kind.GROUP)
	t.get_node(gid).transform = Transform2D.IDENTITY.scaled(Vector2(100, 100))
	var n := _colored_square(t, Vector2(0, 0), Vector2(0.02, 0.02), Color.RED, gid)
	# In WORLD space this is a 2x2-cell square -- degenerate only if the tolerance were applied
	# without dividing by the group's own 100x scale.
	SvgPrepass.run(t, 16)
	assert_true(t.has(n.id))
	assert_eq(n.subpaths.size(), 1)


# --- hidden shapes -------------------------------------------------------------------------------

func test_a_fully_covered_shape_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)  # opaque, on top, same footprint
	SvgPrepass.run(t, 16)
	assert_false(t.has(under.id))
	assert_true(t.has(over.id))


func test_covered_by_a_translucent_shape_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	over.fill.a = 0.5
	SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))


## The coverer's region includes its stroke band, so a half-transparent stroke is a window, not cover:
## the shape under the band still shows through it.
func test_a_shape_seen_through_a_translucent_stroke_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(-0.5, -0.5), Vector2(4.5, 4.5), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)  # opaque fill
	over.stroke_none = false
	over.stroke_width = 2.0  # centred: the band reaches 1 cell past the fill, over `under`'s rim
	over.stroke = Color(0, 0, 0, 0.5)
	SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))


func test_a_shape_under_an_opaque_fill_and_stroke_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(-0.5, -0.5), Vector2(4.5, 4.5), Color.RED)
	var over := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	over.stroke_none = false
	over.stroke_width = 2.0
	over.stroke = Color.BLACK
	SvgPrepass.run(t, 16)
	assert_false(t.has(under.id), "an opaque stroke band is real cover")


func test_partially_covered_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	_colored_square(t, Vector2(0, 0), Vector2(2, 4), Color.BLUE)  # only the left half
	SvgPrepass.run(t, 16)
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
	SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))


func test_a_shape_under_a_donuts_solid_band_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0.5, 0.5), Vector2(2, 2), Color.RED)  # inside the band only
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	SvgPrepass.run(t, 16)
	assert_false(t.has(under.id))


## Covered JOINTLY: the donut's band hides the rim and a second shape plugs its window -- the part
## seen through the hole must still be subtracted by the later coverer.
func test_a_shape_hidden_by_a_donut_plus_a_plug_in_its_hole_is_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(1, 1), Vector2(9, 9), Color.RED)
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	_colored_square(t, Vector2(2.5, 2.5), Vector2(7.5, 7.5), Color.BLUE)  # plugs the window
	SvgPrepass.run(t, 16)
	assert_false(t.has(under.id))


func test_a_shape_straddling_a_donuts_band_and_window_is_not_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(1, 1), Vector2(5, 5), Color.RED)  # band AND window
	_donut(t, Vector2(0, 0), Vector2(10, 10), Vector2(3, 3), Vector2(7, 7), Color.BLACK)
	SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))


func test_a_locked_hidden_shape_is_never_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	under.locked = true
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))


func test_a_tint_target_hidden_shape_is_never_removed() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	under.tint_target = true
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))


func test_hidden_pass_is_skipped_when_a_needs_raster_node_exists() -> void:
	var t := _tree()
	var under := _colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.RED)
	_colored_square(t, Vector2(0, 0), Vector2(4, 4), Color.BLUE)
	var raster_id := t.add(SvgNode.Kind.PATH)
	t.get_node(raster_id).needs_raster = true
	var report := SvgPrepass.run(t, 16)
	assert_true(t.has(under.id))
	assert_not_empty(report["warnings"])
