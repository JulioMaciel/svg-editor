extends "res://tests/framework/test_case.gd"
## Tests for SvgGridPipeline -- the SVG -> grid import pipeline behind Copy as Grid / Paste as Grid:
## the lossless SVG pre-pass, the frame-fitted conversion, and the grid cleanup (specks,
## Simplify, orphans).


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
	n.subpaths.append(_square(Vector2(10.0, 10.0), 0.02, false))  # a tiny hole the conversion drops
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


## The grid model has no holes: a real one splits its shape into hole-free pieces of ONE compound,
## a sub-texel one is dropped (its shape just solid there), and nothing transparent is minted.
func test_a_real_hole_splits_into_pieces_and_a_sub_texel_one_is_dropped() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))   # real hole
	n.subpaths.append(_square(Vector2(30.0, 30.0), 0.05, false))  # far below one texel
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	var scale := float(res["report"]["scale"])
	assert_eq(int(res["report"]["holes_split"]), 1)
	# The tiny one either vanished in the pre-pass or was dropped in the conversion.
	assert_true(int(res["report"]["holes_pruned"]) <= 1)
	var parts := 0
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		assert_gt(f.fill.a, 0.0, "no transparent face is ever minted")
		if f.part_of != -1:
			parts += 1
	assert_gt(parts, 0)
	assert_eq(TopologyOps.layer_shapes(doc, doc.layers.order()[0]).size(), 1)  # ONE shape row
	assert_false(_covered(doc, Vector2(10.0, 10.0) * scale), "the real hole stays open")
	assert_true(_covered(doc, Vector2(2.0, 2.0) * scale))
	assert_true(_covered(doc, Vector2(30.02, 30.02) * scale), "the tiny hole is filled in")


func test_speck_shape_is_dropped() -> void:
	var src := _svg_doc()
	_add_path(src, "body").subpaths.append(_square(Vector2.ZERO, 40.0))
	# A tenth of a cell a side -- far under a quarter texel of the finished sprite, whichever stage
	# (the SVG pre-pass's degenerate sweep, the 0.1 snap, or the speck drop) gets to it first.
	var speck := SvgSubpath.new()
	speck.closed = true
	speck.add_anchor(Vector2(50.0, 50.0))
	speck.add_anchor(Vector2(50.1, 50.0))
	speck.add_anchor(Vector2(50.0, 50.1))
	_add_path(src, "speck").subpaths.append(speck)
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_size(doc.faces.ids(), 1)
	assert_eq(doc.faces.get_face(doc.faces.ids()[0]).name, "body")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_huge_art_lands_inside_the_target_frame() -> void:
	var src := _svg_doc()
	_add_path(src).subpaths.append(_square(Vector2.ZERO, 1000.0))
	var res := SvgGridPipeline.run(src)
	var frame: Vector2i = res["report"]["frame"]
	assert_true(frame.x <= SvgToGrid.TARGET_FRAME_CELLS and frame.y <= SvgToGrid.TARGET_FRAME_CELLS)
	assert_true(float(res["report"]["scale"]) < 1.0)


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
	assert_true(int(rep["simplify_after"]) <= int(rep["simplify_before"]))
	assert_true(float(rep["texel"]) > 0.0)
	assert_false(SvgGridPipeline.summary_line(rep).is_empty())


# --- the cleanup steps on their own -----------------------------------------------------------


func _grid_square(doc: AssetDocument, at: Vector2, side: float) -> int:
	var pts: Array[Vector2] = [at, at + Vector2(side, 0.0), at + Vector2(side, side), at + Vector2(0.0, side)]
	var loop := PackedInt32Array()
	for p in pts:
		loop.append(doc.vertices.add(p))
	var layer: int = doc.layers.order()[0]
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], layer)
	return doc.faces.add(loop, layer, Color.BLACK)




func test_drop_specks_measures_a_whole_compound() -> void:
	var doc := AssetDocument.new()
	# A sliver primary whose big part carries the shape: kept whole.
	var sliver := _grid_square(doc, Vector2.ZERO, 0.3)
	var big_part := _grid_square(doc, Vector2(0.3, 0.0), 20.0)
	doc.faces.get_face(big_part).part_of = sliver
	# A compound whose every piece is tiny: dropped, parts and all.
	var speck := _grid_square(doc, Vector2(30.0, 30.0), 0.3)
	var speck_part := _grid_square(doc, Vector2(30.3, 30.0), 0.3)
	doc.faces.get_face(speck_part).part_of = speck
	assert_eq(SvgGridPipeline.drop_specks(doc, 0.5), 1)
	assert_not_null(doc.faces.get_face(sliver))
	assert_not_null(doc.faces.get_face(big_part))
	assert_null(doc.faces.get_face(speck))
	assert_null(doc.faces.get_face(speck_part))
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))
