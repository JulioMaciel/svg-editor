extends "res://tests/framework/test_case.gd"
## Tests for SvgToGrid — converting an SVG-kind AssetDocument into a grid-kind one. Covers the
## auto grid-scale rule, curve preservation, holes, strokes, layer nesting, and the
## warnings every lossy spot is required to report.


## An SVG document holding one PATH node with `subpath`, at `px_per_cell` (16 = the app default).
func _svg_doc(px_per_cell: int = 16) -> AssetDocument:
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px_per_cell
	return doc


func _add_path(doc: AssetDocument, name: String = "", parent: int = -1) -> SvgNode:
	var id := doc.svg.add(SvgNode.Kind.PATH, parent)
	var n := doc.svg.get_node(id)
	n.name = name
	return n


func _add_group(doc: AssetDocument, name: String = "", parent: int = -1) -> SvgNode:
	var id := doc.svg.add(SvgNode.Kind.GROUP, parent)
	var n := doc.svg.get_node(id)
	n.name = name
	return n


## A closed square of side `side` with its top-left corner at `at`, straight edges.
func _square(at: Vector2, side: float) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(at)
	sp.add_anchor(at + Vector2(side, 0.0))
	sp.add_anchor(at + Vector2(side, side))
	sp.add_anchor(at + Vector2(0.0, side))
	return sp


func _warnings_contain(warnings: Array[String], sub: String) -> bool:
	for w in warnings:
		if w.contains(sub):
			return true
	return false


# --- kind + metadata -------------------------------------------------------------------------

func test_rejects_a_grid_document() -> void:
	var res := SvgToGrid.convert(AssetDocument.new())
	assert_null(res["doc"])
	assert_not_empty(res["warnings"])


func test_output_is_a_grid_document() -> void:
	var src := _svg_doc()
	_add_path(src, "box").subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_false(doc.is_svg())
	assert_null(doc.svg)
	assert_eq(doc.kind, AssetDocument.KIND_GRID)


func test_asset_metadata_carries_over() -> void:
	var src := _svg_doc()
	src.render_category = AssetClassNaming.RENDER_CATEGORY_CREATURE
	src.creature_facing = "south"
	src.color_variant_count = 3
	src.terrain_family = "grass"
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.render_category, AssetClassNaming.RENDER_CATEGORY_CREATURE)
	assert_eq(doc.creature_facing, "south")
	assert_eq(doc.color_variant_count, 3)
	assert_eq(doc.terrain_family, "grass")


# --- the frame scale rule --------------------------------------------------------------------

## Small art is scaled UP into the frame -- at 1x a small sprite's 0.1 snap is most of a baked texel,
## and thin strokes collapse (see SvgToGrid.frame_scale). px_per_cell divides to compensate.
func test_small_art_scales_up_into_the_frame() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 8.0)  # x16 would be 160 cells, past the 128 frame
	assert_eq((res["doc"] as AssetDocument).px_per_cell, 2)


func test_sub_cell_art_scales_up_to_the_px_per_cell_cap() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.25))  # a quarter-cell square
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 16.0)
	assert_eq((res["doc"] as AssetDocument).px_per_cell, 1)


func test_sub_cell_shape_survives_the_decimal_snap() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.25))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.faces.ids().size(), 1)
	assert_eq(doc.vertices.size(), 4)


## Doubled only while it still fits the frame -- and px_per_cell halves to match, so the exported
## pixel size is unchanged.
func test_upscale_stops_inside_the_frame() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 40.0))
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 2.0)  # x4 would be 160 cells, past the 128 frame
	var doc: AssetDocument = res["doc"]
	assert_eq(doc.px_per_cell, 8)
	assert_true(ExportBounds.compute(doc).size.x <= SvgToGrid.TARGET_FRAME_CELLS)


func test_upscale_is_capped_by_px_per_cell() -> void:
	var src := _svg_doc(1)
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 40.0))
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 1.0)  # a px_per_cell under 1 would not be an integer
	assert_eq((res["doc"] as AssetDocument).px_per_cell, 1)


## The real-asset case this rule exists for: a ~1300 px illustration used to become a ~1300-cell grid
## at px_per_cell 1.
func test_huge_art_scales_down_into_the_frame() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 1000.0))
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 0.0625)  # 1000 -> 62.5; one step coarser (125) overshoots
	var doc: AssetDocument = res["doc"]
	assert_eq(doc.px_per_cell, 256)
	var frame := ExportBounds.compute(doc)
	assert_true(frame.size.x <= SvgToGrid.TARGET_FRAME_CELLS and frame.size.y <= SvgToGrid.TARGET_FRAME_CELLS)


func test_frame_scale_uses_the_longest_side() -> void:
	var tree := SvgTree.new()
	var id := tree.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(46.0, 0.0))
	sp.add_anchor(Vector2(46.0, 81.0))
	sp.add_anchor(Vector2(0.0, 81.0))
	tree.get_node(id).subpaths.append(sp)
	assert_eq(SvgToGrid.frame_scale(tree, 16), 1.0)  # maga5's 734x1293 px at 16 px/cell
	assert_eq(SvgToGrid.frame_scale(tree, 16, 0, 64), 0.5)


func test_tile_period_scales_with_the_grid() -> void:
	var src := _svg_doc()
	src.tile_period = 8
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.25))
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 16.0)  # the period IS the frame: 8 x 16 = 128, no slack margin
	assert_eq((res["doc"] as AssetDocument).tile_period, 128)


## A tile's period is an integer cell count, so it only halves while it stays one: 300 -> 150 -> 75.
func test_large_tile_period_halves_while_it_stays_integral() -> void:
	var src := _svg_doc()
	src.tile_period = 300
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 300.0))
	var res := SvgToGrid.convert(src)
	assert_eq(float(res["scale"]), 0.25)
	assert_eq((res["doc"] as AssetDocument).tile_period, 75)


func test_reference_rect_scales_with_the_art() -> void:
	var src := _svg_doc()
	var img := Image.create(4, 2, false, Image.FORMAT_RGBA8)
	src.reference.set_from_image(img, 1000)
	src.reference.rect = Rect2(Vector2(10.0, 20.0), Vector2(1000.0, 500.0))
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 1000.0))
	var res := SvgToGrid.convert(src)
	var s := float(res["scale"])
	var r := (res["doc"] as AssetDocument).reference.rect
	assert_eq(r.position, Vector2(10.0, 20.0) * s)
	assert_eq(r.size, Vector2(1000.0, 500.0) * s)


## Faithful by design: detail far under a baked texel is converted as authored, never smoothed away --
## reducing it is the grid Simplify panel's job, the user's call (the old half-texel refit moved every
## outline of maga5.5 ~0.17 cells, 2026-09-26).
func test_sub_texel_jitter_is_converted_not_smoothed() -> void:
	var src := _svg_doc()
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in 512:
		var a := TAU * float(i) / 512.0
		var r := 100.0 + 0.15 * sin(float(i) * 7.3)
		sp.add_anchor(Vector2(100.0, 100.0) + Vector2(cos(a), sin(a)) * r)
	_add_path(src, "blob").subpaths.append(sp)
	var res := SvgToGrid.convert(src)
	assert_eq(int(res["anchors"]), 512)
	assert_eq((res["doc"] as AssetDocument).vertices.size(), 512)


## Every vertex lands within the 0.1 snap of its own scaled source anchor -- the conversion's only drift.
func test_no_vertex_moves_further_than_the_snap() -> void:
	var src := _svg_doc()
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in 40:
		var a := TAU * float(i) / 40.0
		var r := 20.0 + 3.0 * sin(float(i) * 2.1)
		sp.add_anchor(Vector2(30.0, 30.0) + Vector2(cos(a), sin(a)) * r,
			Vector2(-sin(a), cos(a)) * -0.8, Vector2(-sin(a), cos(a)) * 0.8)
	_add_path(src, "blob").subpaths.append(sp)
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["scale"])
	assert_eq(doc.vertices.size(), 40)
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		var best := INF
		for anchor in sp.anchors:
			best = minf(best, p.distance_to(anchor * scale))
		assert_true(best <= 0.0708, "vertex %s is %.3f from its source anchor" % [p, best])


# --- geometry --------------------------------------------------------------------------------

func test_closed_square_becomes_one_face_four_edges() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.fill = Color.RED
	n.subpaths.append(_square(Vector2(2.0, 3.0), 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.ids().size(), 4)
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.fill, Color.RED)
	assert_eq(f.name, "box")


func test_straight_subpath_leaves_edges_straight() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	for eid in doc.edges.ids():
		assert_false(doc.edges.get_edge(eid).is_curved())


func test_node_transform_is_applied() -> void:
	var src := _svg_doc(1)  # px_per_cell 1 pins the frame scale at 1x, so positions read as authored
	var n := _add_path(src)
	n.transform = Transform2D(0.0, Vector2(100.0, 50.0))  # pure translate
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var seen := false
	for vid in doc.vertices.ids():
		if doc.vertices.get_pos(vid) == Vector2(100.0, 50.0):
			seen = true
	assert_true(seen)


func test_every_vertex_lands_on_the_decimal_grid() -> void:
	var src := _svg_doc(1)  # 1x, so the snapped position below reads as authored
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.37, 1.62))
	sp.add_anchor(Vector2(9.11, 2.04))
	sp.add_anchor(Vector2(4.88, 8.73))
	_add_path(src).subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	for vid in doc.vertices.ids():
		var p := doc.vertices.get_pos(vid)
		assert_eq(p, TopologyOps.snap_decimal(p))
	assert_true(doc.vertices.find_at(Vector2(0.4, 1.6)) != -1)


## A mouth drawn as a closed two-anchor lens converts to a real face (BezierFit pads it to 3 anchors).
func test_two_anchor_lens_converts_to_a_face() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "mouth")
	n.fill = Color.BLACK
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0), Vector2(0.5, -0.4), Vector2(0.5, 0.4))
	sp.add_anchor(Vector2(2.0, 0.0), Vector2(-0.5, 0.4), Vector2(-0.5, -0.4))
	n.subpaths.append(sp)
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).name, "mouth")
	assert_false(_warnings_contain(res["warnings"], "fewer than 3 distinct corners"))


## A run of anchors that snaps onto one corner leaves it along its LAST anchor's segment: a sub-grid
## curved sliver right before a straight side must not bend that side (it cracked converted compounds
## along their cut lines -- the bake cannot seam a bowed side against a straight one, 2026-09-26).
func test_a_collapsed_run_leaves_along_its_last_anchors_segment() -> void:
	var src := _svg_doc(1)  # 1x, so the snap below reads as authored
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(4.96, 0.0), Vector2.ZERO, Vector2(0.01, 0.02))  # a curved sub-grid sliver...
	sp.add_anchor(Vector2(5.0, 0.0))  # ...ending where the straight side begins; both snap to (5, 0)
	sp.add_anchor(Vector2(5.0, 5.0))
	sp.add_anchor(Vector2(0.0, 5.0))
	_add_path(src, "box").subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.vertices.size(), 4)
	for eid in doc.edges.ids():
		assert_false(doc.edges.get_edge(eid).is_curved())


## The wrap run: a tail anchor snapping onto anchor 0 arrives along the TAIL's segment, not the
## sub-grid one it collapsed.
func test_a_collapsed_wrap_run_arrives_along_its_first_anchors_segment() -> void:
	var src := _svg_doc(1)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0), Vector2(0.01, 0.01))  # the sliver's arriving handle
	sp.add_anchor(Vector2(5.0, 0.0))
	sp.add_anchor(Vector2(5.0, 5.0))
	sp.add_anchor(Vector2(0.0, 5.0))
	sp.add_anchor(Vector2(0.03, 0.02))  # snaps onto anchor 0
	_add_path(src, "box").subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.vertices.size(), 4)
	for eid in doc.edges.ids():
		assert_false(doc.edges.get_edge(eid).is_curved())


func test_collapsed_subpaths_are_skipped_with_one_warning() -> void:
	var src := _svg_doc(1)  # px_per_cell 1 caps the scale at 1x, so nothing can rescue these
	for at in [Vector2.ZERO, Vector2(5.0, 5.0)]:
		var sp := SvgSubpath.new()
		sp.closed = true
		sp.add_anchor(at)
		sp.add_anchor(at + Vector2(0.02, 0.0))
		sp.add_anchor(at + Vector2(0.0, 0.02))
		_add_path(src, "speck").subpaths.append(sp)
	var res := SvgToGrid.convert(src)
	assert_empty((res["doc"] as AssetDocument).faces.ids())
	var hits := 0
	for w: String in res["warnings"]:
		if w.contains("fewer than 3 distinct corners"):
			hits += 1
			assert_true(w.begins_with("2 subpath(s)"))
	assert_eq(hits, 1)


# --- curves ----------------------------------------------------------------------------------

## A bowed segment's ABSOLUTE control points must survive: EdgeData's CUBIC cp1/cp2 are offsets from
## the (rounded) endpoints, so the offsets themselves change but abs_controls must not.
func test_cubic_handles_survive_as_absolute_control_points() -> void:
	var src := _svg_doc(1)  # 1x, so the control points read as authored
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0), Vector2.ZERO, Vector2(3.0, -4.0))
	sp.add_anchor(Vector2(10.0, 0.0), Vector2(-3.0, -4.0), Vector2.ZERO)
	sp.add_anchor(Vector2(5.0, 9.0))
	_add_path(src).subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var bowed := -1
	for eid in doc.edges.ids():
		if doc.edges.get_edge(eid).curve == EdgeData.CurveKind.CUBIC:
			bowed = eid
	assert_ne(bowed, -1)
	var e := doc.edges.get_edge(bowed)
	var ctrl := e.abs_controls(doc.vertices.get_pos(e.a), doc.vertices.get_pos(e.b))
	assert_eq(ctrl[0], Vector2(3.0, -4.0))
	assert_eq(ctrl[1], Vector2(7.0, -4.0))


## The one CUBIC edge of `doc`'s conversion, as [its end at `at`'s absolute control, the other end's].
func _controls_at(doc: AssetDocument, at: Vector2) -> PackedVector2Array:
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e.curve != EdgeData.CurveKind.CUBIC:
			continue
		var pa := doc.vertices.get_pos(e.a)
		var ctrl := e.abs_controls(pa, doc.vertices.get_pos(e.b))
		return ctrl if pa == at else PackedVector2Array([ctrl[1], ctrl[0]])
	return PackedVector2Array()


## A corner (zero handles) the 0.1 snap moves stays a corner: its control IS the snapped anchor. Kept
## absolute it pointed back at the anchor's pre-snap spot -- a stray handle that bent maga56's zero-
## handle corners into hairpins and hooks across the next side (2026-09-27). The far end, on the grid
## already, keeps its authored control exactly.
func test_a_snapped_corner_stays_a_corner() -> void:
	var src := _svg_doc(1)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.03, 0.02))
	sp.add_anchor(Vector2(10.0, 0.0), Vector2(-3.0, -4.0), Vector2.ZERO)
	sp.add_anchor(Vector2(5.0, 9.0))
	_add_path(src).subpaths.append(sp)
	var ctrl := _controls_at(SvgToGrid.convert(src)["doc"], Vector2.ZERO)
	assert_eq(ctrl.size(), 2)
	assert_eq(ctrl[0], Vector2.ZERO)
	assert_eq(ctrl[1], Vector2(7.0, -4.0))


## A long handle the snap barely turns keeps its source control point exactly -- only the endpoint
## moves (`test_cubic_handles_survive_as_absolute_control_points`, off the grid).
func test_a_long_handle_keeps_its_control_point_through_the_snap() -> void:
	var src := _svg_doc(1)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.04, 0.0), Vector2.ZERO, Vector2(3.0, -4.0))
	sp.add_anchor(Vector2(10.0, 0.0), Vector2(-3.0, -4.0), Vector2.ZERO)
	sp.add_anchor(Vector2(5.0, 9.0))
	_add_path(src).subpaths.append(sp)
	var ctrl := _controls_at(SvgToGrid.convert(src)["doc"], Vector2.ZERO)
	assert_eq(ctrl.size(), 2)
	assert_true(ctrl[0].is_equal_approx(Vector2(3.04, -4.0)), "got %s" % ctrl[0])


## A short handle the snap would turn round keeps its authored offset instead: here the source's
## control point would sit on the far side of the snapped anchor.
func test_a_short_handle_keeps_its_direction_through_the_snap() -> void:
	var src := _svg_doc(1)
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.04, 0.0), Vector2.ZERO, Vector2(-0.02, 0.01))
	sp.add_anchor(Vector2(10.0, 0.0), Vector2(-3.0, -4.0), Vector2.ZERO)
	sp.add_anchor(Vector2(5.0, 9.0))
	_add_path(src).subpaths.append(sp)
	var ctrl := _controls_at(SvgToGrid.convert(src)["doc"], Vector2.ZERO)
	assert_eq(ctrl.size(), 2)
	assert_true(ctrl[0].is_equal_approx(Vector2(-0.02, 0.01)), "got %s" % ctrl[0])


func test_only_bowed_segments_become_cubic() -> void:
	var src := _svg_doc()
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0), Vector2.ZERO, Vector2(2.0, -2.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	sp.add_anchor(Vector2(5.0, 9.0))
	_add_path(src).subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var curved := 0
	for eid in doc.edges.ids():
		if doc.edges.get_edge(eid).is_curved():
			curved += 1
	assert_eq(curved, 1)


# --- holes -----------------------------------------------------------------------------------
# The grid model has no holes: an outer with holes is split into hole-free pieces joined as ONE
# compound shape (.claude/docs/COMPOUND_SHAPES.md "Holes become pieces").

## Whether any face of `doc` covers grid point `p`.
func _covered(doc: AssetDocument, p: Vector2) -> bool:
	for fid in doc.faces.ids():
		if Geometry2D.is_point_in_polygon(p, FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))):
			return true
	return false


## The one primary among `fids` whose every other face is a part of it, else -1.
func _one_compound(doc: AssetDocument, fids: Array[int]) -> int:
	var primary := -1
	for fid in fids:
		if doc.faces.get_face(fid).part_of == -1:
			if primary != -1:
				return -1
			primary = fid
	for fid in fids:
		if fid != primary and doc.faces.get_face(fid).part_of != primary:
			return -1
	return primary


## A counter-wound inner ring -- the nonzero rule's marker for a hole.
func _hole_ring(at: Vector2, side: float, closed: bool = true) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = closed
	sp.add_anchor(at)
	sp.add_anchor(at + Vector2(0.0, side))
	sp.add_anchor(at + Vector2(side, side))
	sp.add_anchor(at + Vector2(side, 0.0))
	return sp


## A grid shape is one connected piece: an SVG path's separate outlines become SEPARATE shapes, never
## one compound of disjoint parts (a same-day cut joined maga5.5's face and neck into one shape,
## 2026-09-26). Each is named after the path, made unique in the layer.
func test_a_node_with_two_outlines_becomes_two_separate_shapes() -> void:
	var src := _svg_doc(1)
	var n := _add_path(src, "face")
	n.subpaths.append(_square(Vector2(0.0, 0.0), 4.0))
	n.subpaths.append(_square(Vector2(10.0, 0.0), 8.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var fids: Array[int] = doc.faces.ids()
	assert_eq(fids.size(), 2)
	var names: Array[String] = []
	for fid in fids:
		assert_eq(doc.faces.get_face(fid).part_of, -1, "no outline is a part of another")
		names.append(doc.faces.get_face(fid).name)
	names.sort()
	assert_eq(names, ["face", "face_2"] as Array[String])
	assert_eq(TopologyOps.layer_shapes(doc, doc.layers.order()[0]).size(), 2)


## Only an outline split around its holes is a compound, and its pieces touch (they share cut lines):
## a path with one holed outline and one plain outline is two shapes, the first a compound.
func test_only_a_holed_outlines_pieces_form_a_compound() -> void:
	var src := _svg_doc(1)
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2(0.0, 0.0), 20.0))
	n.subpaths.append(_hole_ring(Vector2(5.0, 5.0), 10.0))
	n.subpaths.append(_square(Vector2(30.0, 0.0), 4.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var shapes := TopologyOps.layer_shapes(doc, doc.layers.order()[0])
	assert_eq(shapes.size(), 2)
	var sizes: Array[int] = []
	for s in shapes:
		sizes.append((s["member_ids"] as Array).size())
	sizes.sort()
	assert_eq(sizes[0], 1, "the plain outline stands alone")
	assert_gt(sizes[1], 1, "the holed outline is its pieces' compound")


## A stroke-only node's open subpaths become one Line each, names unique among the layer's Lines.
func test_a_stroke_only_node_with_two_subpaths_becomes_two_named_lines() -> void:
	var src := _svg_doc(1)
	var n := _stroke_only(src, "whiskers", 0.5)
	for y in [0.0, 5.0]:
		var sp := SvgSubpath.new()
		sp.add_anchor(Vector2(0.0, y))
		sp.add_anchor(Vector2(6.0, y))
		n.subpaths.append(sp)
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_empty(doc.faces.ids())
	assert_eq(int(res["lines"]), 2)
	var names: Array[String] = []
	for lid in doc.lines.ids():
		names.append(doc.lines.get_line(lid).name)
	names.sort()
	assert_eq(names, ["whiskers", "whiskers_2"] as Array[String])


## A stroked, UNfilled node -- the SVG spelling of a Line or an outline ring.
func _stroke_only(src: AssetDocument, name: String, width: float) -> SvgNode:
	var n := _add_path(src, name)
	n.fill_none = true
	n.stroke_none = false
	n.stroke = Color.GREEN
	n.stroke_width = width
	return n


## An open stroke is a real Line: its chain on the grid, its exact width, colour, join and cap --
## not a ribbon face with the width baked into offset vertices.
func test_an_open_stroke_becomes_a_line_with_its_exact_stroke() -> void:
	var src := _svg_doc(1)
	var n := _stroke_only(src, "line", 2.0)
	n.stroke_linecap = SvgNode.LineCap.ROUND
	n.stroke_linejoin = SvgNode.LineJoin.BEVEL
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_empty(doc.faces.ids())
	assert_size(doc.lines.ids(), 1)
	var l := doc.lines.get_line(doc.lines.ids()[0])
	assert_eq(l.chain.size(), 2)
	assert_eq(l.stroke_width, 2.0)
	assert_eq(l.stroke_color, Color.GREEN)
	assert_eq(l.stroke_cap, LineData.LineCap.ROUND)
	assert_eq(l.stroke_join, FaceData.StrokeJoin.BEVEL)
	assert_eq(l.name, "line")


## A Line draws above every face of its layer, so a stroke a LATER shape of the same layer overlaps
## stays the ribbon face it was -- converting it would paint it over that shape.
func test_an_open_stroke_under_a_later_shape_stays_a_ribbon_face() -> void:
	var src := _svg_doc(1)
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 5.0))
	sp.add_anchor(Vector2(10.0, 5.0))
	_stroke_only(src, "under", 1.0).subpaths.append(sp)
	_add_path(src, "over").subpaths.append(_square(Vector2(2.0, 2.0), 6.0))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_empty(doc.lines.ids())
	assert_eq(int(res["lines"]), 0)
	assert_size(doc.faces.ids(), 2)
	var bottom := doc.faces.get_face(doc.faces.ids_in_layer(doc.layers.order()[0])[0])
	assert_eq(bottom.fill, Color.GREEN, "the ribbon keeps its slot under the square")


## A hidden node's open stroke stays a (hidden) ribbon face: a hidden Line would still export.
func test_a_hidden_open_stroke_stays_a_hidden_ribbon_face() -> void:
	var src := _svg_doc(1)
	var n := _stroke_only(src, "ghost", 1.0)
	n.visible = false
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_empty(doc.lines.ids())
	assert_size(doc.faces.ids(), 1)
	assert_true(doc.faces.get_face(doc.faces.ids()[0]).hidden)


## A closed stroke-only subpath (an outline ring) is a see-through face carrying the exact Stroke --
## Close Path's own result -- not a band with its width baked in.
func test_a_closed_stroke_only_ring_becomes_a_see_through_stroked_face() -> void:
	var src := _svg_doc(1)
	_stroke_only(src, "ring", 1.5).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_empty(doc.lines.ids())
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.loop.size(), 4)
	assert_eq(f.fill.a, 0.0)
	assert_eq(f.stroke_width, 1.5)
	assert_eq(f.stroke_color, Color.GREEN)
	assert_eq(f.stroke_align, FaceData.StrokeAlign.CENTER)
	assert_eq(f.name, "ring")


## Two paths sharing a name on one layer get unique shape names (.claude/docs/NAME_UNIQUENESS.md).
func test_same_named_nodes_get_unique_shape_names() -> void:
	var src := _svg_doc(1)
	_add_path(src, "path").subpaths.append(_square(Vector2(0.0, 0.0), 4.0))
	_add_path(src, "path").subpaths.append(_square(Vector2(10.0, 0.0), 4.0))
	_add_path(src, "path").subpaths.append(_square(Vector2(20.0, 0.0), 4.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var names: Array[String] = []
	for fid in doc.faces.ids():
		names.append(doc.faces.get_face(fid).name)
	names.sort()
	assert_eq(names, ["path", "path_2", "path_3"] as Array[String])


## A counter-wound `size` rectangle hole at `at`.
func _hole_rect(at: Vector2, size: Vector2) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(at)
	sp.add_anchor(at + Vector2(0.0, size.y))
	sp.add_anchor(at + size)
	sp.add_anchor(at + Vector2(size.x, 0.0))
	return sp


## A 100-cell plate at 1x (px_per_cell 1 caps the scale) with `hole`: an ~102-cell frame, so a bake
## texel is ~0.4 cells and 4 texels² ~0.63 cells². `cover`, when given, is an opaque "patch" path
## painted above the plate; `unders` are [subpath, fill] "base" paths painted below it, bottom first.
func _plate_with_hole(hole: SvgSubpath, stroked: bool = false, cover: SvgSubpath = null,
		unders: Array = []) -> Dictionary:
	var src := _svg_doc(1)
	for u: Array in unders:
		var b := _add_path(src, "base")
		b.fill = u[1]
		b.subpaths.append(u[0])
	var n := _add_path(src, "plate")
	if stroked:
		n.stroke_none = false
		n.stroke = Color.BLUE
		n.stroke_width = 0.1
	n.subpaths.append(_square(Vector2.ZERO, 100.0))
	n.subpaths.append(hole)
	if cover != null:
		_add_path(src, "patch").subpaths.append(cover)
	return SvgToGrid.convert(src)


## A hole hidden under an opaque shape painted above it shows nothing, however big: filled in, so it
## costs no seam (the imported maga face's brow holes sat exactly under its brows, 2026-09-27).
func test_a_hole_hidden_under_a_shape_painted_above_is_filled() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(40.0, 40.0), 10.0), false, _square(Vector2(39.0, 39.0), 12.0))
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 2, "the plate stays one face, under the patch")
	assert_eq(int(res["holes_split"]), 0)
	assert_eq(int(res["holes_filled"]), 1)


## What shows round a cover a hair smaller than its hole is a sub-texel rim: still filled.
func test_a_hole_covered_but_for_a_sub_texel_rim_is_filled() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(40.0, 40.0), 1.0), false, _square(Vector2(40.1, 40.1), 0.8))
	assert_eq(int(res["holes_split"]), 0)
	assert_eq(int(res["holes_filled"]), 1)


## A rim a texel wide still shows: the hole stays open.
func test_a_hole_covered_but_for_a_wide_rim_stays_open() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(40.0, 40.0), 2.0), false, _square(Vector2(40.5, 40.5), 1.0))
	assert_eq(int(res["holes_split"]), 1)
	assert_eq(int(res["holes_filled"]), 0)


## A stroked node keeps every hole, covered or not: its stroke paints a band round each rim, and a
## cover is only checked against the fill.
func test_a_stroked_nodes_hidden_hole_stays_open() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(40.0, 40.0), 10.0), true, _square(Vector2(39.0, 39.0), 12.0))
	assert_eq(int(res["holes_split"]), 1)
	assert_eq(int(res["holes_filled"]), 0)


## A hole through which only ONE opaque shape below shows is filled, and its outline repainted in that
## shape's colour right above the plate: the same picture, one more shape, no seam (user request
## 2026-09-28: the imported maga face's eyes showed only the lighter skin under it, at the cost of a
## seam across the face).
func test_a_hole_showing_one_shape_below_is_repainted_in_its_colour() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(40.0, 40.0), 10.0), false, null,
			[[_square(Vector2(30.0, 30.0), 40.0), Color.RED]])
	var doc: AssetDocument = res["doc"]
	assert_eq(int(res["holes_split"]), 0)
	assert_eq(int(res["holes_patched"]), 1)
	assert_true(_warnings_contain(res["warnings"], "1 hole(s) filled in and repainted as a shape of the one colour they showed"))
	var ids := doc.faces.ids()
	assert_size(ids, 3, "base, the plate whole, the patch")
	var plate := -1
	var patch := -1
	for fid in ids:
		var f := doc.faces.get_face(fid)
		assert_eq(f.part_of, -1, "no compound: the plate is not cut")
		if f.fill == Color.WHITE:
			plate = fid
		elif absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, f))) < 101.0:
			patch = fid
	assert_ne(plate, -1)
	assert_ne(patch, -1)
	assert_eq(doc.faces.get_face(patch).fill, Color.RED)
	assert_gt(patch, plate, "the patch paints over the plate")
	assert_true(Geometry2D.is_point_in_polygon(Vector2(45.0, 45.0),
			FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(patch))))


## The nearest shape below is what shows: a smaller one over a bigger one gives its colour.
func test_a_repainted_hole_takes_the_nearest_shape_below() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(40.0, 40.0), 10.0), false, null,
			[[_square(Vector2(0.0, 0.0), 100.0), Color.BLUE], [_square(Vector2(35.0, 35.0), 20.0), Color.RED]])
	assert_eq(int(res["holes_patched"]), 1)
	var doc: AssetDocument = res["doc"]
	var last := doc.faces.get_face(doc.faces.ids()[-1])
	assert_eq(last.fill, Color.RED)


## Only one flat opaque shape can stand in for what shows. Each of these keeps the hole cut open:
## two shapes below, a translucent one, nothing below at all (a shape below that misses the hole is
## passed over), and a stroked plate (its stroke rings the rim).
func test_a_hole_showing_more_than_one_opaque_shape_stays_open() -> void:
	var hole := func() -> SvgSubpath: return _hole_ring(Vector2(40.0, 40.0), 10.0)
	var cases: Array[Dictionary] = [
		_plate_with_hole(hole.call(), false, null, [[_hole_rect(Vector2(30.0, 30.0), Vector2(15.0, 30.0)), Color.RED],
				[_hole_rect(Vector2(45.0, 30.0), Vector2(15.0, 30.0)), Color.BLUE]]),
		_plate_with_hole(hole.call(), false, null, [[_square(Vector2(30.0, 30.0), 40.0), Color(1, 0, 0, 0.5)]]),
		_plate_with_hole(hole.call(), false, null, [[_square(Vector2(0.0, 0.0), 5.0), Color.RED]]),
		_plate_with_hole(hole.call(), true, null, [[_square(Vector2(30.0, 30.0), 40.0), Color.RED]]),
	]
	for i in cases.size():
		assert_eq(int(cases[i]["holes_patched"]), 0, "case %d" % i)
		assert_eq(int(cases[i]["holes_split"]), 1, "case %d" % i)


## The patch paints over ALL of the plate's node, so a hole that another outline of the same path
## reaches into (an island inside it) stays open: the patch would hide the island.
func test_a_hole_with_an_island_of_its_own_node_stays_open() -> void:
	var src := _svg_doc(1)
	var b := _add_path(src, "base")
	b.fill = Color.RED
	b.subpaths.append(_square(Vector2(30.0, 30.0), 40.0))
	var n := _add_path(src, "plate")
	n.subpaths.append(_square(Vector2.ZERO, 100.0))
	n.subpaths.append(_hole_ring(Vector2(40.0, 40.0), 10.0))
	n.subpaths.append(_square(Vector2(44.0, 44.0), 2.0))
	var res := SvgToGrid.convert(src)
	assert_eq(int(res["holes_patched"]), 0)
	assert_eq(int(res["holes_split"]), 1)
	assert_true(_covered(res["doc"], Vector2(45.0, 45.0)), "the island is still there")


## Every hole costs a straight seam across its outer, so an unstroked speck the bake cannot draw --
## narrower than a texel AND under 4 texels² -- is filled in, counted and warned (user decision
## 2026-09-27: a 13-cell seam down an imported face served only a sliver and a nostril speck).
func test_an_unstroked_sub_texel_speck_hole_is_filled() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(50.0, 50.0), 0.3))
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(int(res["holes_split"]), 0)
	assert_eq(int(res["holes_filled"]), 1)
	assert_eq(int(res["collapsed"]), 0)
	assert_true(_covered(doc, Vector2(50.15, 50.15)), "the speck is filled in")
	assert_true(_warnings_contain(res["warnings"], "1 hole(s) filled in -- hidden under opaque shapes painted above, or narrower than a bake texel"))


## A stroked node paints a ring round every hole rim, however small -- its speck stays open.
func test_a_stroked_nodes_speck_hole_stays_open() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(50.0, 50.0), 0.3), true)
	assert_eq(int(res["holes_split"]), 1)
	assert_eq(int(res["holes_filled"]), 0)
	assert_false(_covered(res["doc"], Vector2(50.15, 50.15)))


## Narrow is not enough: a long sub-texel slit (a gap between two strands of line art) still reads as
## a line, so it stays open.
func test_a_long_sub_texel_slit_stays_open() -> void:
	var res := _plate_with_hole(_hole_rect(Vector2(50.0, 40.0), Vector2(0.3, 10.0)))
	assert_eq(int(res["holes_split"]), 1)
	assert_eq(int(res["holes_filled"]), 0)
	assert_false(_covered(res["doc"], Vector2(50.15, 45.0)))


## Small is not enough: a hole a texel wide still bakes, so it stays open (a texel-AREA floor used to
## erase maga5.5's small holes, 2026-09-26).
func test_a_small_hole_over_a_texel_wide_stays_open() -> void:
	var res := _plate_with_hole(_hole_ring(Vector2(50.0, 50.0), 0.6))  # 0.36 cells², under 4 texels²
	assert_eq(int(res["holes_split"]), 1)
	assert_eq(int(res["holes_filled"]), 0)
	assert_false(_covered(res["doc"], Vector2(50.3, 50.3)))


## The floor is in texels of the converted FRAME: the same 0.3-cell hole a 100-cell plate fills in
## stays open on a 20-cell one, whose bake gives every cell 8 texels.
func test_the_speck_floor_scales_with_the_frames_texel() -> void:
	var src := _svg_doc(1)
	var n := _add_path(src, "plate")
	n.subpaths.append(_square(Vector2.ZERO, 20.0))
	n.subpaths.append(_hole_ring(Vector2(10.0, 10.0), 0.3))
	var res := SvgToGrid.convert(src)
	assert_eq(int(res["holes_split"]), 1)
	assert_eq(int(res["holes_filled"]), 0)


## A hole the snap flattens -- three distinct corners, but all in a row -- is one the grid cannot hold:
## dropped as collapsed rather than cut around, which left a zero-area spike on each side of the cut.
## Big enough (0.9 cells²) that the speck floor alone would keep it.
func test_a_hole_the_snap_flattens_is_dropped() -> void:
	var sliver := SvgSubpath.new()
	sliver.closed = true
	sliver.add_anchor(Vector2(20.0, 50.01))
	sliver.add_anchor(Vector2(50.0, 50.04))
	sliver.add_anchor(Vector2(80.0, 50.01))
	var res := _plate_with_hole(sliver)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(int(res["holes_split"]), 0)
	assert_eq(int(res["holes_filled"]), 0)
	assert_eq(int(res["collapsed"]), 1)


## Only a hole the 0.1 grid cannot hold (under 3 distinct corners once snapped) is dropped -- counted
## with the other collapsed subpaths, its outer left solid there rather than cut around nothing.
func test_a_hole_that_collapses_on_the_grid_is_dropped() -> void:
	var src := _svg_doc(1)
	var n := _add_path(src, "plate")
	n.subpaths.append(_square(Vector2.ZERO, 100.0))
	n.subpaths.append(_hole_ring(Vector2(50.0, 50.0), 0.02))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(int(res["holes_split"]), 0)
	assert_eq(int(res["collapsed"]), 1)
	assert_true(_warnings_contain(res["warnings"], "fewer than 3 distinct corners"))


## No warning -- a hole is not a lossy conversion: the pieces fill exactly the ring, share their cut
## lines exactly, and stay ONE shape.
func test_donut_becomes_one_compound_of_hole_free_pieces_with_no_warning() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 20.0))
	n.subpaths.append(_hole_ring(Vector2(5.0, 5.0), 10.0))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["scale"])
	var fids: Array[int] = doc.faces.ids()
	assert_gt(fids.size(), 1)
	assert_false(_warnings_contain(res["warnings"], "hole"))
	assert_eq(int(res["holes_split"]), 1)
	var primary := _one_compound(doc, fids)
	assert_ne(primary, -1)
	assert_eq(doc.faces.get_face(primary).name, "ring")
	for fid in fids:
		assert_eq(doc.faces.get_face(fid).fill.a, 1.0, "no transparent face is ever minted")
	assert_false(_covered(doc, Vector2(10.0, 10.0) * scale), "the hole stays open")
	assert_true(_covered(doc, Vector2(2.0, 10.0) * scale))
	assert_true(_covered(doc, Vector2(18.0, 10.0) * scale))
	var area := 0.0
	for fid in fids:
		area += absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))))
	assert_lt(absf(area - 300.0 * scale * scale), 0.5 * scale * scale)


## An SVG stroke applies to every subpath of the node, hole rims included. Every piece of a split
## donut carries the node's exact Stroke, and the pieces are stroked as ONE shape (CompoundStroke):
## the baked band runs round the outer and hole rims, never along the cut lines between the pieces.
func test_a_stroked_donut_strokes_its_rims_not_its_cuts() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 1.0
	n.subpaths.append(_square(Vector2.ZERO, 20.0))
	n.subpaths.append(_hole_ring(Vector2(5.0, 5.0), 10.0))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["scale"])
	var fids: Array[int] = doc.faces.ids()
	assert_gt(fids.size(), 1)
	for fid in fids:
		var f := doc.faces.get_face(fid)
		assert_true(f.has_stroke(), "every piece carries the node's Stroke")
		assert_ne(f.fill, Color.BLUE, "no ribbon face is minted")
	var built := StrokeBoundarySampler.build(doc)
	assert_true(_stroke_covers(built, Vector2(5.0, 10.0) * scale), "the hole rim is stroked")
	assert_true(_stroke_covers(built, Vector2(0.0, 10.0) * scale), "the outer rim is stroked")
	# The ring between the outer rim (y = 0) and the hole rim (y = 5) is 5 wide; its middle is 2.5
	# from both rims, far past the 0.5 half-width. Only a stroked cut line could reach it.
	for x in [5.0, 7.5, 10.0, 12.5, 15.0]:
		assert_false(_stroke_covers(built, Vector2(x, 2.5) * scale), "no stroke inside the ring at x=%s" % x)
		assert_false(_stroke_covers(built, Vector2(x, 17.5) * scale), "no stroke inside the ring at x=%s" % x)


## Whether a baked STROKE entry (Color.BLUE) of `built` covers `p` -- inside its outer, outside its holes.
func _stroke_covers(built: Dictionary, p: Vector2) -> bool:
	var polys: Array = built["polygons"]
	var colors: Array = built["colors"]
	var holes: Array = built["holes"]
	for i in polys.size():
		if colors[i] != Color.BLUE or not Geometry2D.is_point_in_polygon(p, polys[i]):
			continue
		var in_hole := false
		if i < holes.size():
			for h: PackedVector2Array in (holes[i] as Array):
				if Geometry2D.is_point_in_polygon(p, h):
					in_hole = true
		if not in_hole:
			return true
	return false


## The second half of the same bug: `_hole_parents` classifies from SAMPLED rings, so an inner
## subpath nested in an OPEN outer was still tagged a hole -- and with that outer never emitted it
## came out as an invisible, unparented face. 8 of the real asset's 14 survivors came out like this.
func test_open_donut_splits_around_its_hole() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	var outer := SvgSubpath.new()  # open, and NOT repeating its start
	outer.add_anchor(Vector2(0.0, 0.0))
	outer.add_anchor(Vector2(20.0, 0.0))
	outer.add_anchor(Vector2(20.0, 20.0))
	outer.add_anchor(Vector2(0.0, 20.0))
	n.subpaths.append(outer)
	n.subpaths.append(_hole_ring(Vector2(5.0, 5.0), 10.0, false))  # open too
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["scale"])
	assert_ne(_one_compound(doc, doc.faces.ids()), -1)
	for fid in doc.faces.ids():
		assert_eq(doc.faces.get_face(fid).fill.a, 1.0)
	assert_false(_covered(doc, Vector2(10.0, 10.0) * scale))
	assert_true(_covered(doc, Vector2(2.0, 2.0) * scale))


## Regression: a single-color icon glyph (e.g. an svgrepo-style silhouette) authored as ONE path
## with an outer boundary plus several opposite-wound inner cutouts (eyes, mouth, etc.) under the
## nonzero fill rule -- exactly the shape that once made a converted icon come out as one solid blob.
func test_multi_hole_icon_glyph_keeps_its_cutouts_open() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "icon")
	n.fill = Color.BLACK
	n.subpaths.append(_square(Vector2.ZERO, 20.0))  # outer silhouette, CCW
	var at_list: Array[Vector2] = [Vector2(2.0, 2.0), Vector2(10.0, 2.0), Vector2(2.0, 10.0)]
	for at in at_list:
		n.subpaths.append(_hole_ring(at, 4.0))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["scale"])
	assert_eq(int(res["holes_split"]), 3)
	assert_ne(_one_compound(doc, doc.faces.ids()), -1)  # still ONE shape
	for fid in doc.faces.ids():
		assert_eq(doc.faces.get_face(fid).fill.a, 1.0)
	for at in at_list:
		assert_false(_covered(doc, (at + Vector2(2.0, 2.0)) * scale), "cutout at %s stays open" % at)
	assert_true(_covered(doc, Vector2(15.0, 15.0) * scale))


# --- strokes ---------------------------------------------------------------------------------

func test_filled_stroked_shape_gains_a_stroke_property() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 2.0
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	# Exactly one face -- no second, derived Border face any more.
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_true(f.has_stroke())
	assert_eq(f.stroke_color, Color.BLUE)
	assert_eq(f.stroke_align, FaceData.StrokeAlign.CENTER)
	assert_eq(f.border_of, -1)
	assert_eq(TopologyOps.find_border(doc, doc.faces.ids()[0]), -1)


## No snap-to-1-cell any more: the converted stroke width is the source width times the frame
## scale factor exactly, whatever `frame_scale` chose it to be, and no width warning is emitted.
func test_stroke_width_survives_the_frame_scale() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke_width = 0.5
	# Big enough to already bake at the texel cap, so frame_scale doubles it (see SvgToGrid.frame_scale).
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	var res := SvgToGrid.convert(src)
	assert_gt(float(res["scale"]), 1.0)
	var doc: AssetDocument = res["doc"]
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.stroke_width, n.stroke_width * float(res["scale"]))
	assert_false(_warnings_contain(res["warnings"], "1 cell wide"))


func test_stroke_linejoin_maps_to_face_stroke_join() -> void:
	for pair in [[SvgNode.LineJoin.ROUND, FaceData.StrokeJoin.ROUND],
			[SvgNode.LineJoin.BEVEL, FaceData.StrokeJoin.BEVEL],
			[SvgNode.LineJoin.MITER, FaceData.StrokeJoin.MITER]]:
		var src := _svg_doc()
		var n := _add_path(src, "box")
		n.stroke_none = false
		n.stroke_width = 1.0
		n.stroke_linejoin = pair[0]
		n.subpaths.append(_square(Vector2.ZERO, 10.0))
		var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
		var f := doc.faces.get_face(doc.faces.ids()[0])
		assert_eq(f.stroke_join, pair[1])


func test_paint_order_stroke_fill_warns() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke_width = 1.0
	n.paint_order = SvgNode.PaintOrder.STROKE_FILL
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_true(_warnings_contain(res["warnings"], "paints its stroke BEHIND the fill"))


## Still nothing -- but for the reason SVG itself gives, not the old `closed`-flag bug below: two
## anchors enclose no area, so `_close_filled_subpaths` leaves it open (under 3 anchors) and the
## ribbon pass drops it for want of a stroke.
func test_unstroked_open_subpath_contributes_nothing() -> void:
	var src := _svg_doc()
	var n := _add_path(src)
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_empty(doc.faces.ids())


# --- open subpaths of a FILLED node (implicitly closed, per SVG) ------------------------------
#
# Regression cluster for the 2026-09-22 bug: an exporter that closes its paths by repeating the
# start coordinate rather than with `Z` leaves every subpath `closed == false` (the only thing
# SvgPathParser sets the flag from). SvgFlatten._append_fill ignores the flag and renders such an
# asset correctly, but this converter keyed its face pass off it, so those subpaths matched neither
# the face pass nor `_emit_ribbon` and converted to NOTHING -- silently, no warning. See
# SvgToGrid._close_filled_subpaths.


func _open_triangle(at: Vector2, side: float) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.add_anchor(at)
	sp.add_anchor(at + Vector2(side, 0.0))
	sp.add_anchor(at + Vector2(side, side))
	return sp


func test_open_filled_subpath_becomes_a_face() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "tri")
	n.fill = Color.RED
	n.subpaths.append(_open_triangle(Vector2.ZERO, 20.0))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_size(f.loop, 3)
	assert_eq(f.fill, Color.RED)
	assert_size(doc.edges.ids(), 3)  # the implicit closing segment is a real edge
	assert_empty(res["warnings"])


## The 162-of-286 case in the real asset: `M ... L <start>` with no `Z`. The repeated anchor must
## collapse the way SvgPathParser._close_subpath collapses it for a real `Z`, or the face carries a
## duplicate corner and a zero-length wrap edge.
func test_open_filled_subpath_that_repeats_its_start_drops_the_duplicate() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(20.0, 0.0))
	sp.add_anchor(Vector2(20.0, 20.0))
	sp.add_anchor(Vector2(0.0, 20.0))
	sp.add_anchor(Vector2(0.0, 0.0))  # back to the start, no Z
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_size(doc.faces.get_face(doc.faces.ids()[0]).loop, 4)
	assert_size(doc.vertices.ids(), 4)
	assert_size(doc.edges.ids(), 4)


## The duplicate anchor carries the closing segment's own arriving handle, so dropping it has to
## move that handle onto the anchor it duplicates -- otherwise the bow on the closing curve is lost
## and the shape flattens along that one side.
func test_open_filled_subpath_keeps_the_closing_segments_bow() -> void:
	var src := _svg_doc(1)  # 1x, so positions and control points read as authored
	var n := _add_path(src, "box")
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(20.0, 0.0))
	sp.add_anchor(Vector2(20.0, 20.0))
	sp.add_anchor(Vector2(0.0, 20.0), Vector2.ZERO, Vector2(-6.0, 0.0))
	sp.add_anchor(Vector2(0.0, 0.0), Vector2(-6.0, 4.0))  # the closing curve's arriving handle
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var loop := doc.faces.get_face(doc.faces.ids()[0]).loop
	assert_size(loop, 4)
	# By POSITION, not loop index: BezierFit's `_assemble` is free to rotate a closed subpath's
	# starting anchor, so the closing segment is not necessarily loop[3] -> loop[0] any more.
	var wrap := doc.edges.find_between(doc.vertices.find_at(Vector2(0.0, 20.0)),
		doc.vertices.find_at(Vector2.ZERO))
	assert_ne(wrap, -1)
	var e := doc.edges.get_edge(wrap)
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	# Compared as ABSOLUTE control points: cp1/cp2 are offsets from endpoints a/b, and find_between
	# canonicalizes the pair, so which end is which depends on the loop's winding.
	var ctrl := [doc.vertices.get_pos(e.a) + e.cp1, doc.vertices.get_pos(e.b) + e.cp2]
	assert_has(ctrl, Vector2(-6.0, 4.0))   # the duplicate anchor's carried in_handle
	assert_has(ctrl, Vector2(-6.0, 20.0))  # anchor 3's own out_handle


## An UNFILLED node's open subpath is a centerline, not a region -- closing it would join its two
## caps into a loop. It becomes an open Line in the STROKE colour, never a filled face.
func test_open_subpath_of_an_unfilled_node_is_not_closed_into_a_fill() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "line")
	n.fill = Color.RED
	n.fill_none = true
	n.stroke_none = false
	n.stroke = Color.GREEN
	n.stroke_width = 2.0
	n.subpaths.append(_open_triangle(Vector2.ZERO, 20.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_empty(doc.faces.ids())
	assert_size(doc.lines.ids(), 1)
	var l := doc.lines.get_line(doc.lines.ids()[0])
	assert_eq(l.chain.size(), 3)
	assert_eq(l.stroke_color, Color.GREEN)


## A filled node's open subpath reaches `_emit_stroke` exactly like a closed one's -- the Stroke is
## a property of the face the implicit close produced, not a separate ribbon.
func test_open_filled_stroked_subpath_gains_a_stroke_property() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "tri")
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 2.0
	n.subpaths.append(_open_triangle(Vector2.ZERO, 20.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_true(f.has_stroke())
	assert_eq(f.stroke_color, Color.BLUE)
	assert_eq(f.fill, Color.RED)


# --- layers ----------------------------------------------------------------------------------

func test_top_level_group_reuses_the_documents_own_layer() -> void:
	var src := _svg_doc()
	var g := _add_group(src, "Arm")
	_add_path(src, "box", g.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 1)  # no stray empty "Layer 1" underneath
	assert_eq(doc.layers.get_layer(doc.layers.order()[0]).name, "Arm")


func test_two_top_level_groups_become_two_layers() -> void:
	var src := _svg_doc()
	var a := _add_group(src, "Head")
	_add_path(src, "", a.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var b := _add_group(src, "Body")
	_add_path(src, "", b.id).subpaths.append(_square(Vector2(20.0, 0.0), 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 2)


## Regression: a real svgrepo.com icon export scatters several loose PATH nodes at the tree root
## (not wrapped in any group) -- before the fix, EACH one minted its own fresh "Layer N", leaving a
## converted icon with a pile of near-empty layers alongside its one real content layer.
func test_multiple_loose_root_paths_share_one_layer() -> void:
	var src := _svg_doc()
	_add_path(src, "a").subpaths.append(_square(Vector2.ZERO, 10.0))
	_add_path(src, "b").subpaths.append(_square(Vector2(20.0, 0.0), 10.0))
	_add_path(src, "c").subpaths.append(_square(Vector2(40.0, 0.0), 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 1)
	assert_eq(doc.faces.ids_in_layer(doc.layers.order()[0]).size(), 3)


## Regression: svgrepo.com routinely wraps its exports in empty "bgCarrier"/"tracerCarrier"
## placeholder groups. Before the fix, each still claimed its own layer and sat there forever with
## nothing in it.
func test_empty_root_groups_are_pruned() -> void:
	var src := _svg_doc()
	_add_group(src, "bgCarrier")  # no children at all
	_add_group(src, "tracerCarrier")
	var real := _add_group(src, "iconCarrier")
	_add_path(src, "", real.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 1)
	assert_eq(doc.layers.get_layer(doc.layers.order()[0]).name, "iconCarrier")


## The loose-path shared layer itself is pruned too, once nothing that landed on it turned out to
## contribute any geometry (an open, unstroked subpath -- see test_unstroked_open_subpath_contributes
## _nothing -- is exactly the shape a real "leftover accent path" export can leave behind).
func test_loose_layer_pruned_when_nothing_lands_on_it() -> void:
	var src := _svg_doc()
	var open_sp := SvgSubpath.new()
	open_sp.add_anchor(Vector2(0.0, 0.0))
	open_sp.add_anchor(Vector2(10.0, 0.0))
	_add_path(src, "stray").subpaths.append(open_sp)  # unfilled, unstroked -- contributes nothing
	var g := _add_group(src, "icon")
	_add_path(src, "", g.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 1)
	assert_eq(doc.layers.get_layer(doc.layers.order()[0]).name, "icon")


## Degenerate case: nothing in the whole document ever produces geometry. Pruning must still respect
## AssetDocument's own invariant of at least one layer, rather than emptying the layer list to zero.
func test_prune_never_removes_the_last_layer_even_when_everything_is_empty() -> void:
	var src := _svg_doc()
	_add_group(src, "empty_a")
	_add_group(src, "empty_b")
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 1)


func test_second_level_group_becomes_a_sub_layer() -> void:
	var src := _svg_doc()
	var outer := _add_group(src, "Head")
	var inner := _add_group(src, "Eye", outer.id)
	_add_path(src, "", inner.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 2)
	var subs := doc.layers.children_of(doc.layers.order()[0])
	assert_size(subs, 1)
	assert_eq(doc.layers.get_layer(subs[0]).name, "Eye")


## An empty second-level group (a sub-layer) is pruned the same as an empty top-level one -- and
## pruning it must NOT also take its (non-empty) parent down with it.
func test_empty_sub_layer_is_pruned_without_touching_its_parent() -> void:
	var src := _svg_doc()
	var outer := _add_group(src, "Head")
	_add_group(src, "EmptyDetail", outer.id)  # no children -- an empty sub-layer
	_add_path(src, "", outer.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_eq(doc.layers.count(), 1)
	assert_eq(doc.layers.get_layer(doc.layers.order()[0]).name, "Head")
	assert_empty(doc.layers.children_of(doc.layers.order()[0]))


func test_third_level_group_is_flattened_with_a_warning() -> void:
	var src := _svg_doc()
	var a := _add_group(src, "Head")
	var b := _add_group(src, "Eye", a.id)
	var c := _add_group(src, "Pupil", b.id)
	_add_path(src, "", c.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_eq((res["doc"] as AssetDocument).layers.count(), 2)  # one level of sub-layers only
	assert_true(_warnings_contain(res["warnings"], "flattened into its nearest layer"))


func test_group_visibility_and_opacity_carry_to_the_layer() -> void:
	var src := _svg_doc()
	var g := _add_group(src, "Arm")
	g.visible = false
	g.locked = true
	g.opacity = 0.5
	_add_path(src, "", g.id).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var l := doc.layers.get_layer(doc.layers.order()[0])
	assert_false(l.visible)
	assert_true(l.locked)
	assert_eq(l.opacity, 0.5)


func test_hidden_node_converts_as_a_hidden_face() -> void:
	var src := _svg_doc()
	var n := _add_path(src)
	n.visible = false
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_true(doc.faces.get_face(doc.faces.ids()[0]).hidden)


# --- what cannot be converted ----------------------------------------------------------------

func test_raster_node_warns_and_contributes_nothing() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "label")
	n.needs_raster = true
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_empty((res["doc"] as AssetDocument).faces.ids())
	assert_true(_warnings_contain(res["warnings"], "needs a raster fallback"))


func test_clipped_node_warns_but_still_converts() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "art")
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	n.clip_subpaths.append(_square(Vector2.ZERO, 4.0))
	var res := SvgToGrid.convert(src)
	assert_size((res["doc"] as AssetDocument).faces.ids(), 1)  # converted uncut, not dropped
	assert_true(_warnings_contain(res["warnings"], "clip-path"))


# --- paint -----------------------------------------------------------------------------------

func test_gradient_carries_over_with_transformed_endpoints() -> void:
	var src := _svg_doc()
	var n := _add_path(src)
	n.subpaths.append(_square(Vector2.ZERO, 40.0))  # frame_scale doubles it
	var g := FaceGradient.new()
	g.p0 = Vector2(0.0, 0.0)
	g.p1 = Vector2(1.0, 0.0)
	n.gradient = g
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_not_null(f.gradient)
	assert_eq(f.gradient.p1, Vector2(float(res["scale"]), 0.0))
	assert_eq(g.p1, Vector2(1.0, 0.0))  # a clone -- the source node's own gradient is untouched


## A path's own `opacity` has no layer to live on, so it multiplies into its paint -- the same
## per-shape multiply SvgFlatten bakes with. It used to be silently dropped.
func test_path_opacity_multiplies_into_fill_and_stroke() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.fill = Color(1.0, 0.0, 0.0, 0.8)
	n.stroke_none = false
	n.stroke = Color(0.0, 0.0, 1.0, 1.0)
	n.stroke_width = 1.0
	n.opacity = 0.5
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_true(is_equal_approx(f.fill.a, 0.4))
	assert_true(is_equal_approx(f.stroke_color.a, 0.5))
	assert_true(is_equal_approx(n.fill.a, 0.8))  # the source node is untouched


func test_path_opacity_multiplies_into_gradient_stops() -> void:
	var src := _svg_doc()
	var n := _add_path(src)
	n.opacity = 0.5
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	n.gradient = FaceGradient.new()
	n.gradient.add_stop(0.0, Color(1.0, 0.0, 0.0, 1.0))
	n.gradient.add_stop(1.0, Color(0.0, 0.0, 1.0, 0.6))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var g := doc.faces.get_face(doc.faces.ids()[0]).gradient
	assert_size(g.stops, 2)
	for i in g.stops.size():
		assert_true(is_equal_approx(g.stops[i].color.a, n.gradient.stops[i].color.a * 0.5))


## A group nested too deep to become a layer is flattened -- its opacity and visibility must still
## reach its children, since the layer it folds into carries neither.
func test_flattened_group_opacity_and_visibility_reach_its_children() -> void:
	var src := _svg_doc()
	var a := _add_group(src, "Head")
	var b := _add_group(src, "Eye", a.id)
	var c := _add_group(src, "Pupil", b.id)
	c.opacity = 0.5
	c.visible = false
	var n := _add_path(src, "dot", c.id)
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_true(is_equal_approx(f.fill.a, 0.5))
	assert_true(f.hidden)


func test_tint_target_carries_over_for_a_flat_fill() -> void:
	var src := _svg_doc()
	var n := _add_path(src)
	n.tint_target = true
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_true(doc.faces.get_face(doc.faces.ids()[0]).tint_target)


# --- no refit: anchors convert as authored ---------------------------------------------------

func _dense_circle(center: Vector2, radius: float, n: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(center + Vector2(cos(a), sin(a)) * radius)
	return sp


## An over-anchored polyline circle keeps every anchor, straight sides and all -- collapsing it into a
## few curved edges is what the grid Simplify panel does, previewed and undoable, when the user asks.
func test_dense_circle_converts_every_anchor_verbatim() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "circle")
	n.fill = Color.RED
	n.subpaths.append(_dense_circle(Vector2(50.0, 50.0), 50.0, 256))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.vertices.size(), 256)
	assert_eq(int(res["anchors"]), 256)
	for eid in doc.edges.ids():
		assert_false(doc.edges.get_edge(eid).is_curved())


## Anchor density never drives the scale any more -- only the art's extent does: a 256-gon scales
## exactly like a plain square of the same size.
func test_anchor_density_does_not_drive_the_scale() -> void:
	var dense := _svg_doc()
	_add_path(dense, "circle").subpaths.append(_dense_circle(Vector2(50.0, 50.0), 10.0, 256))
	var plain := _svg_doc()
	_add_path(plain).subpaths.append(_square(Vector2(40.0, 40.0), 20.0))
	assert_eq(float(SvgToGrid.convert(dense)["scale"]), float(SvgToGrid.convert(plain)["scale"]))


func test_output_document_has_curved_faces_enabled() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_true(doc.curved_faces)


## A curved open unfilled stroke converts to a curved Line -- the centerline's own bows kept as real
## CUBIC edges on its chain, and no "straight-edged" warning.
func test_curved_open_stroke_becomes_a_curved_line() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "arc")
	n.fill_none = true
	n.stroke_none = false
	n.stroke = Color.GREEN
	n.stroke_width = 2.0
	var arc := SvgSubpath.new()
	arc.closed = false
	arc.add_anchor(Vector2(0.0, 50.0), Vector2.ZERO, Vector2(0.0, -27.6))
	arc.add_anchor(Vector2(50.0, 0.0), Vector2(-27.6, 0.0), Vector2(27.6, 0.0))
	arc.add_anchor(Vector2(100.0, 50.0), Vector2(0.0, -27.6), Vector2.ZERO)
	n.subpaths.append(arc)
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_empty(doc.faces.ids())
	assert_size(doc.lines.ids(), 1)
	assert_eq(doc.vertices.size(), 3)
	var any_curved := false
	for eid in doc.edges.ids():
		if doc.edges.get_edge(eid).is_curved():
			any_curved = true
	assert_true(any_curved)
	assert_false(_warnings_contain(res["warnings"], "straight-edged"))


func test_anchor_count_is_reported() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_eq(int(res["anchors"]), 4)
	assert_eq(int(res["collapsed"]), 0)


## Summed area every pair of `fids` shares -- zero when they meet flush.
func _pair_overlap(doc: AssetDocument, fids: Array[int]) -> float:
	var total := 0.0
	for i in fids.size():
		for j in range(i + 1, fids.size()):
			var a := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fids[i]), 0.002)
			var b := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fids[j]), 0.002)
			for p in Geometry2D.intersect_polygons(a, b):
				total += absf(TopologyOps.signed_area(p))
	return total


## Regression (2026-09-25 review): each piece of a split ring used to be refit on its own, bulging it
## across its cuts -- maga5's pieces overlapped by up to ~10% of a shape's area. The pieces are cut
## exactly now (ExactSplit): their rims are the source curves themselves, their cuts shared point for
## point.
func test_a_curved_ring_converts_to_pieces_that_meet_flush() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	var outer := SvgSubpath.new()
	outer.closed = true
	var inner := SvgSubpath.new()
	inner.closed = true
	for i in 6:
		var a := TAU * float(i) / 6.0
		var d := Vector2(cos(a), sin(a))
		var t := Vector2(-sin(a), cos(a))
		outer.add_anchor(Vector2(20, 20) + d * 18.0, -t * 10.0, t * 10.0)
		# Counter-wound (the nonzero hole marker), off-centre.
		inner.add_anchor(Vector2(22, 19) + Vector2(d.x, -d.y) * 7.0, Vector2(-t.x, t.y) * -4.0, Vector2(-t.x, t.y) * 4.0)
	n.subpaths.append(outer)
	n.subpaths.append(inner)
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	var fids: Array[int] = doc.faces.ids()
	assert_gt(fids.size(), 1)
	assert_eq(int(res["holes_split"]), 1)
	assert_false(_warnings_contain(res["warnings"], "could not be cut exactly"))
	assert_lt(_pair_overlap(doc, fids), 1e-3)
