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


# --- the grid scale rule ---------------------------------------------------------------------

func test_scale_stays_1_when_anchors_are_already_cells_apart() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_eq(res["scale"], 1)
	assert_eq((res["doc"] as AssetDocument).px_per_cell, 16)


func test_scale_rises_for_sub_cell_anchors() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.25))  # a quarter-cell square
	var res := SvgToGrid.convert(src)
	assert_eq(res["scale"], 4)  # smallest power of two with 0.25 * k >= 1
	# px_per_cell compensates so the exported pixel size is unchanged, as scale_whole_document does.
	assert_eq((res["doc"] as AssetDocument).px_per_cell, 4)


func test_scale_preserves_a_sub_cell_shape() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.25))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	# At scale 1 all four corners would round onto (0,0) and the face would be dropped entirely.
	assert_eq(doc.faces.ids().size(), 1)
	assert_eq(doc.vertices.size(), 4)


func test_scale_is_capped_by_px_per_cell() -> void:
	var src := _svg_doc(2)
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.05))
	var res := SvgToGrid.convert(src)
	assert_eq(res["scale"], 2)  # would want 32, but a grid finer than one texel buys nothing
	assert_eq((res["doc"] as AssetDocument).px_per_cell, 1)


func test_tile_period_scales_with_the_grid() -> void:
	var src := _svg_doc()
	src.tile_period = 8
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 0.25))
	var res := SvgToGrid.convert(src)
	assert_eq((res["doc"] as AssetDocument).tile_period, 8 * int(res["scale"]))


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
	var src := _svg_doc()
	var n := _add_path(src)
	n.transform = Transform2D(0.0, Vector2(100.0, 50.0))  # pure translate
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var seen := false
	for vid in doc.vertices.ids():
		if doc.vertices.get_pos(vid) == Vector2(100.0, 50.0):
			seen = true
	assert_true(seen)


func test_every_vertex_lands_on_the_integer_grid() -> void:
	var src := _svg_doc()
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.37, 1.62))
	sp.add_anchor(Vector2(9.11, 2.04))
	sp.add_anchor(Vector2(4.88, 8.73))
	_add_path(src).subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	for vid in doc.vertices.ids():
		assert_false(TopologyOps.is_off_grid(doc.vertices.get_pos(vid)))


func test_collapsed_subpath_is_skipped_with_a_warning() -> void:
	var src := _svg_doc(1)  # px_per_cell 1 caps the scale at 1, so nothing can rescue this
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(0.1, 0.0))
	sp.add_anchor(Vector2(0.0, 0.1))
	_add_path(src, "speck").subpaths.append(sp)
	var res := SvgToGrid.convert(src)
	assert_empty((res["doc"] as AssetDocument).faces.ids())
	assert_true(_warnings_contain(res["warnings"], "fewer than 3 distinct corners"))


# --- curves ----------------------------------------------------------------------------------

## A bowed segment's ABSOLUTE control points must survive: EdgeData's CUBIC cp1/cp2 are offsets from
## the (rounded) endpoints, so the offsets themselves change but abs_controls must not.
func test_cubic_handles_survive_as_absolute_control_points() -> void:
	var src := _svg_doc()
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

## No warning -- a hole subpath is no longer a lossy conversion (see SvgToGrid's own header comment
## and .claude/docs/HOLES.md): it becomes the grid model's real, first-class hole representation,
## genuinely cut on both the canvas and the export bake, not a degraded approximation.
func test_donut_becomes_two_faces_with_no_warning() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 20.0))
	# An inner ring wound the other way -- the nonzero rule's marker for a hole.
	var inner := SvgSubpath.new()
	inner.closed = true
	inner.add_anchor(Vector2(5.0, 5.0))
	inner.add_anchor(Vector2(5.0, 15.0))
	inner.add_anchor(Vector2(15.0, 15.0))
	inner.add_anchor(Vector2(15.0, 5.0))
	n.subpaths.append(inner)
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 2)
	assert_false(_warnings_contain(res["warnings"], "hole"))
	var named := false
	var outer_fid := -1
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).name != "hole":
			outer_fid = fid
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).name == "hole":
			named = true
			# Transparent, not the parent's own opaque color -- see PolygonSdf.nearest_polygon_index
			# doc comment (topmost-CONTAINING-polygon wins, no blending): an opaque same-color hole
			# face is invisible and the "cutout" silently reads as solid fill.
			assert_eq(doc.faces.get_face(fid).fill.a, 0.0)
			# Linked to its own outer -- what lets CanvasView bridge/cut it on the canvas too, not
			# just at bake time (see CanvasView._holes_by_parent / _draw_bridged_face_fill).
			assert_eq(doc.faces.get_face(fid).hole_of, outer_fid)
	assert_true(named)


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


## No snap-to-1-cell any more: the converted stroke width is the source width times the grid
## scale-up factor exactly, whatever `pick_scale` chose it to be, and no width warning is emitted.
func test_stroke_width_survives_the_grid_scale_up() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.fill = Color.RED
	n.stroke_none = false
	n.stroke_width = 0.5
	# A sub-cell square forces pick_scale to scale the grid up (see SvgToGrid.pick_scale).
	n.subpaths.append(_square(Vector2.ZERO, 0.4))
	var res := SvgToGrid.convert(src)
	assert_gt(int(res["scale"]), 1)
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


## A stroke applies to every subpath of an SVG node -- a donut's inner rim gets stroked too, which
## a Border could never represent (a hole face never got one).
func test_hole_subpath_of_a_stroked_node_gets_its_own_stroke() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.stroke_none = false
	n.stroke = Color.BLUE
	n.stroke_width = 1.0
	n.subpaths.append(_square(Vector2.ZERO, 20.0))
	var inner := SvgSubpath.new()
	inner.closed = true
	inner.add_anchor(Vector2(5.0, 5.0))
	inner.add_anchor(Vector2(5.0, 15.0))
	inner.add_anchor(Vector2(15.0, 15.0))
	inner.add_anchor(Vector2(15.0, 5.0))
	n.subpaths.append(inner)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	var hole_fid := -1
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).name == "hole":
			hole_fid = fid
	assert_ne(hole_fid, -1)
	assert_true(doc.faces.get_face(hole_fid).has_stroke())


## The exported silhouette of an open/unfilled stroke IS the ribbon band -- re-expressing it as a
## transparent face carrying a Stroke property would bake the ribbon's own full disc into
## `polygons` (only a hole_of-linked cutting Hole is ever skipped there), so the ribbon path stays
## untouched: the face itself is the visible geometry, not a property resolved from it.
func test_unfilled_stroke_still_becomes_a_ribbon_not_a_stroke_property() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "line")
	n.fill_none = true
	n.stroke_none = false
	n.stroke = Color.GREEN
	n.stroke_width = 2.0
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_false(f.has_stroke())
	assert_eq(f.fill, Color.GREEN)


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


func test_unfilled_open_stroke_becomes_a_ribbon_face() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "line")
	n.fill_none = true
	n.stroke_none = false
	n.stroke = Color.GREEN
	n.stroke_width = 2.0
	var sp := SvgSubpath.new()
	sp.add_anchor(Vector2(0.0, 0.0))
	sp.add_anchor(Vector2(10.0, 0.0))
	n.subpaths.append(sp)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).fill, Color.GREEN)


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
	var src := _svg_doc()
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


## The second half of the same bug: `_hole_parents` classifies from SAMPLED rings, so an inner
## subpath nested in an OPEN outer was still tagged a hole -- and with that outer never emitted,
## `fid_of_ring` had no entry for it, leaving an alpha-0 face with `hole_of == -1`: invisible and
## parented to nothing. 8 of the real asset's 14 survivors came out like this.
func test_open_donut_links_its_hole_to_its_outer() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	var outer := SvgSubpath.new()  # open, and NOT repeating its start
	outer.add_anchor(Vector2(0.0, 0.0))
	outer.add_anchor(Vector2(20.0, 0.0))
	outer.add_anchor(Vector2(20.0, 20.0))
	outer.add_anchor(Vector2(0.0, 20.0))
	n.subpaths.append(outer)
	var inner := SvgSubpath.new()  # open too, wound the other way -- the nonzero rule's hole marker
	inner.add_anchor(Vector2(5.0, 5.0))
	inner.add_anchor(Vector2(5.0, 15.0))
	inner.add_anchor(Vector2(15.0, 15.0))
	inner.add_anchor(Vector2(15.0, 5.0))
	n.subpaths.append(inner)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 2)
	var outer_fid := -1
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).name != "hole":
			outer_fid = fid
	assert_ne(outer_fid, -1)
	var holes := 0
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).name != "hole":
			continue
		holes += 1
		assert_eq(doc.faces.get_face(fid).fill.a, 0.0)
		assert_eq(doc.faces.get_face(fid).hole_of, outer_fid)
	assert_eq(holes, 1)


## An UNFILLED node's open subpath is a centerline, not a region -- closing it would join its two
## caps into a loop. It must still take the ribbon path and come out painted the STROKE colour.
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
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).fill, Color.GREEN)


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
	n.subpaths.append(_square(Vector2.ZERO, 0.25))  # forces scale 4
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


func test_tint_target_carries_over_for_a_flat_fill() -> void:
	var src := _svg_doc()
	var n := _add_path(src)
	n.tint_target = true
	n.subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_true(doc.faces.get_face(doc.faces.ids()[0]).tint_target)


## Regression: a single-color icon glyph (e.g. an svgrepo-style silhouette) authored as ONE path
## with an outer boundary plus several opposite-wound inner cutouts (eyes, mouth, etc.) under the
## nonzero fill rule -- exactly the shape that made a converted icon come out as one solid blob
## before hole faces were made transparent.
func test_multi_hole_icon_glyph_keeps_its_cutouts_transparent() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "icon")
	n.fill = Color.BLACK
	n.subpaths.append(_square(Vector2.ZERO, 20.0))  # outer silhouette, CCW
	for at in [Vector2(2.0, 2.0), Vector2(10.0, 2.0), Vector2(2.0, 10.0)]:
		# Opposite winding (CW) is the nonzero rule's own marker for "this is a hole".
		var hole := SvgSubpath.new()
		hole.closed = true
		hole.add_anchor(at)
		hole.add_anchor(at + Vector2(0.0, 4.0))
		hole.add_anchor(at + Vector2(4.0, 4.0))
		hole.add_anchor(at + Vector2(4.0, 0.0))
		n.subpaths.append(hole)
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_size(doc.faces.ids(), 4)
	var opaque := 0
	var transparent := 0
	var outer_fid := -1
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).name != "hole":
			outer_fid = fid
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.name == "hole":
			assert_eq(f.fill.a, 0.0)
			assert_eq(f.hole_of, outer_fid)  # all 3 cutouts link back to the SAME single outer
			transparent += 1
		else:
			assert_eq(f.fill.a, 1.0)
			opaque += 1
	assert_eq(opaque, 1)
	assert_eq(transparent, 3)


# --- the refit pass (BezierFit) ----------------------------------------------------------------

func _dense_circle(center: Vector2, radius: float, n: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in n:
		var a := TAU * float(i) / float(n)
		sp.add_anchor(center + Vector2(cos(a), sin(a)) * radius)
	return sp


func _dense_open_arc(center: Vector2, radius: float, n: int) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = false
	for i in n + 1:
		var a := PI * float(i) / float(n)
		sp.add_anchor(center + Vector2(cos(a), sin(a)) * radius)
	return sp


func test_dense_circle_converts_with_far_fewer_vertices_and_cubic_edges() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "circle")
	n.fill = Color.RED
	n.subpaths.append(_dense_circle(Vector2(50.0, 50.0), 50.0, 256))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_lt(doc.vertices.size(), 20)
	var any_curved := false
	for eid in doc.edges.ids():
		if doc.edges.get_edge(eid).is_curved():
			any_curved = true
	assert_true(any_curved)
	assert_lt(int(res["anchors_after"]), int(res["anchors_before"]))
	assert_eq(int(res["anchors_before"]), 256)


## Before the refit pass, this 256-gon's ~0.25-cell consecutive gap forced the grid scale up;
## fitted down to a handful of far-apart anchors, the auto scale no longer needs to rise at all.
func test_dense_circle_no_longer_forces_the_scale_up() -> void:
	var src := _svg_doc()
	_add_path(src, "circle").subpaths.append(_dense_circle(Vector2(50.0, 50.0), 10.0, 256))
	var res := SvgToGrid.convert(src)
	assert_eq(res["scale"], 1)


func test_output_document_has_curved_faces_enabled() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var doc: AssetDocument = SvgToGrid.convert(src)["doc"]
	assert_true(doc.curved_faces)


## A curved (densely-sampled arc) open unfilled stroke now converts to a curved ribbon -- far fewer
## vertices than one-per-sample, real CUBIC edges, and no "straight-edged" warning any more.
func test_curved_open_stroke_becomes_a_curved_ribbon() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "arc")
	n.fill_none = true
	n.stroke_none = false
	n.stroke = Color.GREEN
	n.stroke_width = 2.0
	n.subpaths.append(_dense_open_arc(Vector2(50.0, 50.0), 50.0, 64))
	var res := SvgToGrid.convert(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_lt(doc.vertices.size(), 40)
	var any_curved := false
	for eid in doc.edges.ids():
		if doc.edges.get_edge(eid).is_curved():
			any_curved = true
	assert_true(any_curved)
	assert_false(_warnings_contain(res["warnings"], "straight-edged"))


## A simple polygon (every anchor a real corner) hits BezierFit's fast path -- reported counts
## match exactly, confirming the refit pass is a genuine no-op here, not a silent lossy pass.
func test_anchor_counts_unchanged_for_a_simple_polygon() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 10.0))
	var res := SvgToGrid.convert(src)
	assert_eq(res["anchors_before"], 4)
	assert_eq(res["anchors_after"], 4)
