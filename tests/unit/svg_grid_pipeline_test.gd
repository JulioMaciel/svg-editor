extends "res://tests/framework/test_case.gd"
## Tests for SvgGridPipeline -- the SVG -> grid import pipeline behind Copy as Grid / Paste as Grid:
## the lossless SVG pre-pass, the frame-fitted conversion, and the grid cleanup (specks, sub-texel
## holes, Simplify, orphans).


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


func _hole_count(doc: AssetDocument) -> int:
	var n := 0
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).hole_of != -1:
			n += 1
	return n


func test_rejects_a_grid_document() -> void:
	var res := SvgGridPipeline.run(AssetDocument.new())
	assert_null(res["doc"])
	assert_not_empty(res["warnings"])


func test_source_document_is_never_mutated() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "box")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(10.0, 10.0), 0.02, false))  # a tiny hole the cleanup prunes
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


func test_sub_texel_hole_is_pruned_and_a_real_one_kept() -> void:
	var src := _svg_doc()
	var n := _add_path(src, "ring")
	n.subpaths.append(_square(Vector2.ZERO, 40.0))
	n.subpaths.append(_square(Vector2(5.0, 5.0), 10.0, false))   # real hole
	n.subpaths.append(_square(Vector2(30.0, 30.0), 0.05, false))  # far below one texel
	var res := SvgGridPipeline.run(src)
	var doc: AssetDocument = res["doc"]
	assert_eq(_hole_count(doc), 1)
	assert_eq(int(res["report"]["holes"]), 1)
	# The tiny one either rounded away in the conversion or was pruned -- never a cutting hole.
	assert_true(int(res["report"]["holes_pruned"]) <= 1)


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


func test_prune_holes_removes_only_small_cutting_holes() -> void:
	var doc := AssetDocument.new()
	var parent := _grid_square(doc, Vector2.ZERO, 20.0)
	var big := _grid_square(doc, Vector2(2.0, 2.0), 5.0)
	var small := _grid_square(doc, Vector2(10.0, 10.0), 0.2)
	for hid in [big, small]:
		doc.faces.get_face(hid).hole_of = parent
		doc.faces.set_fill(hid, Color(0.0, 0.0, 0.0, 0.0))
	assert_eq(SvgGridPipeline.prune_holes(doc, 1.0), 1)
	assert_not_null(doc.faces.get_face(big))
	assert_null(doc.faces.get_face(small))
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A recolored (non-cutting) hole is visible paint, not a cutout -- never pruned.
func test_prune_holes_leaves_a_recolored_hole() -> void:
	var doc := AssetDocument.new()
	var parent := _grid_square(doc, Vector2.ZERO, 20.0)
	var small := _grid_square(doc, Vector2(10.0, 10.0), 0.2)
	doc.faces.get_face(small).hole_of = parent
	doc.faces.set_fill(small, Color.RED)
	assert_eq(SvgGridPipeline.prune_holes(doc, 1.0), 0)
	assert_not_null(doc.faces.get_face(small))


func test_drop_specks_takes_the_specks_holes_along() -> void:
	var doc := AssetDocument.new()
	var keep := _grid_square(doc, Vector2.ZERO, 20.0)
	var speck := _grid_square(doc, Vector2(30.0, 30.0), 0.3)
	var speck_hole := _grid_square(doc, Vector2(30.1, 30.1), 0.1)
	doc.faces.get_face(speck_hole).hole_of = speck
	doc.faces.set_fill(speck_hole, Color(0.0, 0.0, 0.0, 0.0))
	assert_eq(SvgGridPipeline.drop_specks(doc, 0.5), 1)
	assert_not_null(doc.faces.get_face(keep))
	assert_null(doc.faces.get_face(speck))
	assert_null(doc.faces.get_face(speck_hole))
