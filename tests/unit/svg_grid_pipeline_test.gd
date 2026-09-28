extends "res://tests/framework/test_case.gd"
## Tests for SvgGridPipeline -- the SVG -> grid import pipeline behind Copy as Grid / Paste as Grid:
## the lossless SVG pre-pass, the frame-fitted conversion, and the orphan sweep. Nothing in it may
## change what the art looks like -- reducing is the grid Simplify panel's job, the user's call.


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


## The pre-pass's hidden-shape removal: a shape entirely under an opaque one never reaches the grid.
func test_fully_hidden_shape_is_dropped_before_conversion() -> void:
	var src := _svg_doc()
	_add_path(src, "under").subpaths.append(_square(Vector2(10.0, 10.0), 10.0))
	_add_path(src, "over").subpaths.append(_square(Vector2.ZERO, 40.0))
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).name, "over")
	assert_eq(int(res["report"]["nodes_before"]), 2)
	assert_eq(int(res["report"]["nodes_after"]), 1)


## A single-child group must still become its own named layer -- the pre-pass's structure pass (which
## would collapse it) is deliberately off.
func test_single_child_group_keeps_its_layer_name() -> void:
	var src := _svg_doc()
	var gid := src.svg.add(SvgNode.Kind.GROUP, -1)
	src.svg.get_node(gid).name = "Hat"
	var pid := src.svg.add(SvgNode.Kind.PATH, gid)
	src.svg.get_node(pid).subpaths.append(_square(Vector2.ZERO, 40.0))
	var doc: AssetDocument = SvgGridPipeline.run(src)["doc"]
	assert_eq(doc.layers.get_layer(doc.layers.order()[0]).name, "Hat")


## Whether any face of `doc` covers grid point `p`.
func _covered(doc: AssetDocument, p: Vector2) -> bool:
	for fid in doc.faces.ids():
		if Geometry2D.is_point_in_polygon(p, FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))):
			return true
	return false


## The grid model has no holes: every hole splits its shape into hole-free pieces of ONE compound --
## a small one too, down to a texel wide -- and only one too small for the pre-pass (under a square
## export pixel), the 0.1 grid, or the bake (a sub-texel speck) is filled in. Nothing transparent is
## ever minted.
func test_every_hole_the_grid_can_hold_splits_into_pieces() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))   # real hole
	# At x2 on an ~82-cell frame a texel is ~0.32 cells: this one is ~2 texels wide, under 4 texels².
	n.subpaths.append(_square(Vector2(20.0, 30.0), 0.3, false))
	n.subpaths.append(_square(Vector2(25.0, 30.0), 0.1, false))  # sub-texel speck: filled
	n.subpaths.append(_square(Vector2(30.0, 30.0), 0.02, false))  # sub-pixel: dropped
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["report"]["scale"])
	assert_eq(int(res["report"]["holes_split"]), 2)
	assert_eq(int(res["report"]["holes_filled"]), 1)
	assert_true(SvgGridPipeline.summary_line(res["report"]).contains("1 hole(s) filled (hidden or sub-texel)"))
	assert_true(_covered(doc, Vector2(25.05, 30.05) * scale), "the sub-texel speck is filled in")
	var parts := 0
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		assert_gt(f.fill.a, 0.0, "no transparent face is ever minted")
		if f.part_of != -1:
			parts += 1
	assert_gt(parts, 0)
	assert_eq(TopologyOps.layer_shapes(doc, doc.layers.order()[0]).size(), 1)  # ONE shape row
	assert_false(_covered(doc, Vector2(10.0, 10.0) * scale), "the real hole stays open")
	assert_false(_covered(doc, Vector2(20.15, 30.15) * scale), "the small hole stays open")
	assert_true(_covered(doc, Vector2(2.0, 2.0) * scale))
	assert_true(_covered(doc, Vector2(30.01, 30.01) * scale), "the sub-pixel hole is filled in")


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


## A hole that shows one opaque shape below is filled and repainted in its colour -- reported, not cut.
func test_a_hole_over_one_shape_is_reported_repainted() -> void:
	var src := _svg_doc()
	_add_path(src, "base").subpaths.append(_square(Vector2(0.0, 0.0), 20.0))
	var n := _add_path(src, "ring")
	n.fill = Color.RED
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))
	var rep: Dictionary = SvgGridPipeline.run(src)["report"]
	assert_eq(int(rep["holes_split"]), 0)
	assert_eq(int(rep["holes_patched"]), 1)
	assert_true(SvgGridPipeline.summary_line(rep).contains("1 hole(s) repainted (one colour below)"))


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
	assert_eq(int(rep["holes_split"]), 1)
	assert_eq(int(rep["holes_filled"]), 0)
	assert_eq(int(rep["holes_patched"]), 0)
	assert_eq(int(rep["collapsed"]), 0)
	assert_false(SvgGridPipeline.summary_line(rep).is_empty())
