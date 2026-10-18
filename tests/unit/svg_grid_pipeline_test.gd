extends "res://tests/framework/test_case.gd"
## Tests for SvgGridPipeline -- the SVG -> grid import pipeline behind Copy as Grid / Paste as Grid:
## the frame-fitted conversion and the orphan sweep -- nothing runs before the conversion (no pre-pass since
## 2026-10-11). Nothing in it may change what the art looks like -- reducing is the grid Simplify panel's
## job, the user's call.


func _svg_doc(px_per_cell: int = 16) -> AssetDocument:
	var doc := AssetDocument.new()
	doc.make_svg()
	doc.px_per_cell = px_per_cell
	return doc


func _add_path(doc: AssetDocument, name: String = "") -> SvgNode:
	var id := doc.svg.add(SvgNode.Kind.PATH, -1)
	var n := doc.svg.get_node(id)
	n.name = name
	n.fill = Color.BLACK
	return n


func _square(at: Vector2, side: float, clockwise: bool = true) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	var pts := [at, at + Vector2(side, 0.0), at + Vector2(side, side), at + Vector2(0.0, side)]
	if not clockwise:
		pts.reverse()
	for p: Vector2 in pts:
		sp.add_anchor(p)
	return sp


func test_rejects_a_grid_document() -> void:
	var res := SvgGridPipeline.run(AssetDocument.new())
	assert_null(res["doc"])
	assert_not_empty(res["warnings"])


func test_source_document_is_never_mutated() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(10.0, 10.0), 0.02, false))  # a sub-grid hole the pipeline drops
	var before := JSON.stringify(src.to_json())
	var res := SvgGridPipeline.run(src)
	assert_not_null(res["doc"])
	assert_eq(JSON.stringify(src.to_json()), before)


## A shape entirely under an opaque one still converts: hiding it is the user's call (Subtract Z), never
## the import's. The report no longer counts SVG nodes before and after.
func test_a_fully_hidden_shape_still_converts() -> void:
	var src := _svg_doc()
	_add_path(src, "under").subpaths.append(_square(Vector2(10.0, 10.0), 10.0))
	_add_path(src, "over").subpaths.append(_square(Vector2.ZERO, 40.0))
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 2)
	assert_false((res["report"] as Dictionary).has("nodes_before"))
	assert_false((res["report"] as Dictionary).has("nodes_after"))
	assert_false((res["report"]["ms"] as Dictionary).has("prepass"))


## A node that can never paint (no fill, no stroke) converts to nothing without any pre-step.
func test_a_node_with_no_fill_and_no_stroke_converts_to_nothing() -> void:
	var src := _svg_doc()
	var ghost := _add_path(src, "ghost")
	ghost.fill_none = true
	ghost.subpaths.append(_square(Vector2.ZERO, 40.0))
	var doc: AssetDocument = SvgGridPipeline.run(src)["doc"]
	assert_size(doc.faces.ids(), 0)
	assert_size(doc.lines.ids(), 0)


## An anchor repeated within the snap step collapses on the grid: no zero-length edge is minted.
func test_coincident_anchors_make_no_zero_length_edge() -> void:
	var src := _svg_doc()
	var sp := SvgSubpath.new()
	sp.closed = true
	for p: Vector2 in [Vector2.ZERO, Vector2(20.0, 0.0), Vector2(20.01, 0.01), Vector2(20.0, 20.0), Vector2(0.0, 20.0)]:
		sp.add_anchor(p)
	_add_path(src, "box").subpaths.append(sp)
	var doc: AssetDocument = SvgGridPipeline.run(src)["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).loop.size(), 4)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_ne(e.a, e.b)
		assert_gt(doc.vertices.get_pos(e.a).distance_to(doc.vertices.get_pos(e.b)), 0.05)


## A single-child group must still become its own named layer -- there is no structure pass to collapse it.
func test_single_child_group_keeps_its_layer_name() -> void:
	var src := _svg_doc()
	var gid := src.svg.add(SvgNode.Kind.GROUP, -1)
	src.svg.get_node(gid).name = "Hat"
	var pid := src.svg.add(SvgNode.Kind.PATH, gid)
	src.svg.get_node(pid).subpaths.append(_square(Vector2.ZERO, 40.0))
	var doc: AssetDocument = SvgGridPipeline.run(src)["doc"]
	assert_eq(doc.layers.get_layer(doc.layers.order()[0]).name, "Hat")


## Whether any face of `doc` covers grid point `p`: inside its outer ring and in none of its holes.
func _covered(doc: AssetDocument, p: Vector2) -> bool:
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if not Geometry2D.is_point_in_polygon(p, FaceBoundarySampler.face_polygon(doc, f)):
			continue
		var in_hole := false
		for h in FaceBoundarySampler.hole_polygons(doc, f):
			if Geometry2D.is_point_in_polygon(p, h):
				in_hole = true
		if not in_hole:
			return true
	return false


## Every hole the grid can hold stays a ring of ONE face -- a small one too, down to a sub-texel speck --
## and only one the 0.1 grid cannot hold (here one that snaps to under 3 corners) goes. Nothing
## transparent is ever minted, no compound is made.
func test_every_hole_the_grid_can_hold_stays_a_ring() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))   # real hole
	n.subpaths.append(_square(Vector2(20.0, 30.0), 0.3, false))  # small hole
	n.subpaths.append(_square(Vector2(25.0, 30.0), 0.1, false))  # sub-texel speck: kept, it is a ring
	n.subpaths.append(_square(Vector2(30.0, 30.0), 0.02, false))  # sub-pixel: dropped
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["report"]["scale"])
	assert_eq(int(res["report"]["holes"]), 3)
	assert_true(SvgGridPipeline.summary_line(res["report"]).contains("3 hole(s)"))
	assert_size(doc.faces.ids(), 1)
	var f := doc.faces.get_face(doc.faces.ids()[0])
	assert_eq(f.holes.size(), 3)
	assert_eq(f.part_of, -1)
	assert_gt(f.fill.a, 0.0, "no transparent face is ever minted")
	assert_eq(TopologyQueries.layer_shapes(doc, doc.layers.order()[0]).size(), 1)  # ONE shape row
	assert_false(_covered(doc, Vector2(10.0, 10.0) * scale), "the real hole stays open")
	assert_false(_covered(doc, Vector2(20.15, 30.15) * scale), "the small hole stays open")
	assert_false(_covered(doc, Vector2(25.05, 30.05) * scale), "the speck stays open")
	assert_true(_covered(doc, Vector2(2.0, 2.0) * scale))
	assert_true(_covered(doc, Vector2(30.01, 30.01) * scale), "the sub-pixel hole is dropped")


## A hole under one export pixel² is kept when the 0.1 grid can hold it -- the old pre-pass dropped it first.
func test_a_sub_pixel_hole_the_grid_can_hold_is_kept() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(20.0, 30.0), 0.06, false))  # 0.0036 cells², under one 16 px pixel²
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_eq(int(res["report"]["holes"]), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).holes.size(), 1)


## A small shape is kept -- dropping specks is the user's call (Filter panel's area range + Delete),
## the pipeline used to do it silently at a quarter texel.
func test_small_shape_is_kept() -> void:
	var src := _svg_doc()
	_add_path(src, "body").subpaths.append(_square(Vector2.ZERO, 40.0))
	# A tenth of a cell a side: far under a quarter texel, but over a square export pixel.
	var speck := SvgSubpath.new()
	speck.closed = true
	speck.add_anchor(Vector2(50.0, 50.0))
	speck.add_anchor(Vector2(50.1, 50.0))
	speck.add_anchor(Vector2(50.0, 50.1))
	_add_path(src, "speck").subpaths.append(speck)
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 2)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A smooth many-anchor outline comes through vertex for vertex -- the pipeline used to Simplify every
## face at a fixed 0.35 texel, moving shapes the user never asked to change (maga5.5, 2026-09-26).
func test_pipeline_does_not_reduce_vertices() -> void:
	var src := _svg_doc()
	var sp := SvgSubpath.new()
	sp.closed = true
	for i in 64:
		var a := TAU * float(i) / 64.0
		var t := Vector2(-sin(a), cos(a))
		sp.add_anchor(Vector2(20.0, 20.0) + Vector2(cos(a), sin(a)) * 18.0, -t * 0.6, t * 0.6)
	_add_path(src, "disc").subpaths.append(sp)
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_eq(doc.vertices.size(), 64)
	assert_eq(int(res["report"]["anchors_source"]), 64)


func test_huge_art_lands_inside_the_target_frame() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 1000.0))
	var res := SvgGridPipeline.run(src)
	var frame: Vector2i = res["report"]["frame"]
	assert_true(frame.x <= SvgToGrid.TARGET_FRAME_CELLS and frame.y <= SvgToGrid.TARGET_FRAME_CELLS)
	assert_true(float(res["report"]["scale"]) < 1.0)


## A hole over one shape below is a plain ring too -- reported as a hole, never repainted or filled.
func test_a_hole_over_one_shape_is_kept_and_reported() -> void:
	var src := _svg_doc()
	_add_path(src, "base").subpaths.append(_square(Vector2(0.0, 0.0), 20.0))
	var n := _add_path(src, "ring")
	n.fill = Color.RED
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))
	var res := SvgGridPipeline.run(src)
	var rep: Dictionary = res["report"]
	assert_eq(int(rep["holes"]), 1)
	assert_eq(int(rep["faces"]), 2, "the base and the ring, no patch")
	assert_true(SvgGridPipeline.summary_line(rep).contains("1 hole(s)"))


func test_report_matches_the_resulting_document() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	var rep: Dictionary = res["report"]
	assert_eq(int(rep["vertices"]), doc.vertices.size())
	assert_eq(int(rep["faces"]), doc.faces.ids().size())
	assert_eq(rep["frame"], ExportBounds.compute(doc).size)
	assert_eq(int(rep["anchors_source"]), 8)
	assert_eq(int(rep["holes"]), 1)
	assert_eq(int(rep["collapsed"]), 0)
	assert_false(SvgGridPipeline.summary_line(rep).is_empty())
