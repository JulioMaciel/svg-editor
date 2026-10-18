extends "res://tests/framework/test_case.gd"
## ShapeMirror (Mirror Shape, .claude/docs/MIRROR.md): the auto axis, the splice / pair / copy rules,
## exact curves across the axis, id-mapped images (no welding), Lines, and preview == commit.

const L2R := TransformOps.MirrorShapeDir.LEFT_TO_RIGHT
const R2L := TransformOps.MirrorShapeDir.RIGHT_TO_LEFT
const T2B := TransformOps.MirrorShapeDir.TOP_TO_BOTTOM


## A face with fresh vertices + one edge per side, on the doc's first layer unless `layer` is given.
func _poly(doc: AssetDocument, pts: Array[Vector2], layer: int = -1, fill: Color = Color.RED) -> int:
	var lid := layer if layer != -1 else doc.layers.order()[0]
	var loop := PackedInt32Array()
	for p in pts:
		loop.append(doc.vertices.add(p))
	for i in loop.size():
		doc.edges.add(loop[i], loop[(i + 1) % loop.size()], lid)
	return doc.faces.add(loop, lid, fill)


func _target(doc: AssetDocument, fids: Array[int]) -> Dictionary:
	var vs: Dictionary[int, bool] = {}
	var es: Dictionary[int, bool] = {}
	var fs: Dictionary[int, bool] = {}
	for fid in fids:
		var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
		for v in comp["vertices"]:
			vs[int(v)] = true
		for e in comp["edges"]:
			es[int(e)] = true
		for f in comp["faces"]:
			fs[int(f)] = true
	return {"vertices": vs.keys(), "edges": es.keys(), "faces": fs.keys()}


func _edge(doc: AssetDocument, a: int, b: int) -> EdgeData:
	return doc.edges.get_edge(doc.edges.find_between(a, b))


func _positions(doc: AssetDocument, fid: int) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in doc.faces.get_face(fid).loop:
		out.append(doc.vertices.get_pos(int(v)))
	return out


func _has_pos(pts: Array[Vector2], p: Vector2) -> bool:
	for q in pts:
		if q.distance_to(p) < 1e-3:
			return true
	return false


## Every sample of `fid`'s drawn boundary has its reflection about the axis on the boundary too.
func _assert_symmetric(doc: AssetDocument, fid: int, coord: float, vertical: bool) -> void:
	var ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var worst := 0.0
	for p in ring:
		var r := Vector2(2.0 * coord - p.x, p.y) if vertical else Vector2(p.x, 2.0 * coord - p.y)
		var best := INF
		for q in ring:
			best = minf(best, r.distance_to(q))
		worst = maxf(worst, best)
	assert_lt(worst, 1e-3, "face %d is not symmetric about %s = %s (worst %s)" % [fid, "x" if vertical else "y", coord, worst])


func _assert_integrity(doc: AssetDocument) -> void:
	for fid in doc.faces.ids():
		for v in doc.faces.get_face(fid).loop:
			assert_true(doc.vertices.has(int(v)), "face %d references dead vertex %d" % [fid, int(v)])
		assert_eq(TopologyQueries.boundary_edge_ids(doc, fid).size(), doc.faces.get_face(fid).loop.size(),
			"face %d has a side with no edge" % fid)
	for lid in doc.lines.ids():
		for v in doc.lines.get_line(lid).chain:
			assert_true(doc.vertices.has(int(v)), "line %d references dead vertex %d" % [lid, int(v)])
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_true(doc.vertices.has(e.a) and doc.vertices.has(e.b), "edge %d has a dead end" % eid)


func _hexagon(doc: AssetDocument, right_x_top: float, right_x_bottom: float, apex_x: float) -> int:
	var pts: Array[Vector2] = [Vector2(apex_x, 0), Vector2(right_x_top, 3), Vector2(right_x_bottom, 7),
		Vector2(apex_x, 10), Vector2(0, 7), Vector2(0, 3)]
	return _poly(doc, pts)


# --- Axis ------------------------------------------------------------------------------------------

## A symmetric hexagon with apexes on x = 5 mirrors onto itself: same vertex ids, same count.
func test_symmetric_hexagon_is_idempotent() -> void:
	var doc := AssetDocument.new()
	var fid := _hexagon(doc, 10, 10, 5)
	var before := doc.faces.get_face(fid).loop.duplicate()
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(int(res["mode"]), ShapeMirror.AxisMode.APEX)
	assert_eq(float(res["coord"]), 5.0)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.get_face(fid).loop, before)
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(doc.vertices.size(), 6)
	assert_eq(doc.edges.size(), 6)


## The apexes (top and bottom on x = 4) define the axis, not the bbox the wrong right side widens
## (0..9 -> 4.5): the right side becomes an exact mirror and the hexagon stays a hexagon.
func test_apex_axis_beats_a_lopsided_bbox() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(4, 0), Vector2(9, 4), Vector2(9, 6), Vector2(4, 10), Vector2(0, 7), Vector2(0, 3)])
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(float(res["coord"]), 4.0)
	var pts := _positions(doc, fid)
	assert_eq(pts.size(), 6)
	assert_true(_has_pos(pts, Vector2(8, 3)))
	assert_true(_has_pos(pts, Vector2(8, 7)))
	assert_false(_has_pos(pts, Vector2(9, 4)))
	assert_eq(doc.vertices.size(), 6)  # the two replaced corners are pruned
	_assert_symmetric(doc, fid, 4.0, true)
	_assert_integrity(doc)


## A rectangle's top and bottom sides run from a corner to its own mirror image (BRIDGES): nothing is
## split, the rectangle keeps its 4 vertex ids.
func test_rectangle_keeps_four_vertices() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 6), Vector2(0, 6)])
	var before := doc.faces.get_face(fid).loop.duplicate()
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(doc.faces.get_face(fid).loop, before)
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)


## A bridge's curve is made symmetric: a QUAD bow's control is pulled onto the axis.
func test_bridge_curve_is_made_symmetric() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 6), Vector2(0, 6)])
	var loop := doc.faces.get_face(fid).loop
	var top := _edge(doc, loop[0], loop[1])
	top.curve = EdgeData.CurveKind.QUAD
	top.cp1 = Vector2(1.5, -2)
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	top = _edge(doc, loop[0], loop[1])
	assert_eq(top.curve, EdgeData.CurveKind.QUAD)
	assert_almost_eq_v(top.cp1, Vector2(0, -2))
	_assert_symmetric(doc, fid, 5.0, true)


## A half-disc drawn with its flat cut on the right is COMPLETED across that cut: the cut side goes,
## the curved half is mirrored onto the other side of it -- a full disc.
func test_half_disc_is_completed_across_its_cut() -> void:
	var doc := AssetDocument.new()
	var fid := _half_disc(doc)
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(int(res["mode"]), ShapeMirror.AxisMode.CUT)
	assert_eq(float(res["coord"]), 5.0)
	var pts := _positions(doc, fid)
	assert_eq(pts.size(), 4)
	assert_true(_has_pos(pts, Vector2(10, 5)))
	assert_eq(doc.edges.size(), 4)  # the cut side is gone
	_assert_symmetric(doc, fid, 5.0, true)
	_assert_integrity(doc)


func _half_disc(doc: AssetDocument) -> int:
	var fid := _poly(doc, [Vector2(5, 0), Vector2(0, 5), Vector2(5, 10)])
	var loop := doc.faces.get_face(fid).loop
	var k := 2.76
	var e1 := _edge(doc, loop[0], loop[1])
	e1.curve = EdgeData.CurveKind.CUBIC
	e1.cp1 = Vector2(-k, 0)
	e1.cp2 = Vector2(0, -k)
	var e2 := _edge(doc, loop[1], loop[2])
	e2.curve = EdgeData.CurveKind.CUBIC
	e2.cp1 = Vector2(0, k)
	e2.cp2 = Vector2(-k, 0)
	return fid


## Top apex at x = 9, bottom apex at x = 5, no flat cut: the best-fit axis is whichever candidate the
## shape is most symmetric about (the bbox middle here), and the result is still a valid shape.
func test_best_fit_axis_when_apexes_disagree() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(1, 2), Vector2(9, 1), Vector2(10, 6), Vector2(5, 10), Vector2(0, 6)])
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(int(res["mode"]), ShapeMirror.AxisMode.BEST_FIT)
	assert_eq(float(res["coord"]), 5.0)
	_assert_symmetric(doc, fid, 5.0, true)
	_assert_integrity(doc)


func test_refuses_a_selection_with_no_width() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(3, 0))
	var b := doc.vertices.add(Vector2(3, 5))
	var e := doc.edges.add(a, b, layer)
	var target := {"vertices": [a, b], "edges": [e], "faces": []}
	assert_ne(ShapeMirror.refusal(doc, target, L2R), "")
	assert_eq(ShapeMirror.refusal(doc, target, T2B), "")


# --- Curves across the axis ------------------------------------------------------------------------

## A curved side running from the keep side across the axis is split EXACTLY on the axis: the new
## vertex sits on x = 5 and on the original curve, the kept half is untouched, and the result is
## symmetric.
func test_curved_side_is_split_exactly_on_the_axis() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(1, 2), Vector2(9, 1), Vector2(10, 6), Vector2(5, 10), Vector2(0, 6)])
	var loop := doc.faces.get_face(fid).loop
	var top := _edge(doc, loop[0], loop[1])
	top.curve = EdgeData.CurveKind.CUBIC
	top.cp1 = Vector2(2, -3)
	top.cp2 = Vector2(-2, -2)
	var original := top.sample(Vector2(1, 2), Vector2(9, 1), 400)
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(float(res["coord"]), 5.0)
	var on_axis := -1
	for v in doc.faces.get_face(fid).loop:
		var p := doc.vertices.get_pos(int(v))
		if p.x == 5.0 and p.y < 5.0:
			on_axis = int(v)
	assert_ne(on_axis, -1, "no vertex on the axis at the top")
	var p := doc.vertices.get_pos(on_axis)
	var best := INF
	for q in original:
		best = minf(best, p.distance_to(q))
	assert_lt(best, 0.05, "the split point is not on the original curve")
	_assert_symmetric(doc, fid, 5.0, true)
	_assert_integrity(doc)


## A CUBIC keep-side side carries onto its image with the slots on the right ends (and its extra
## force handles), even though the image edge runs the other way.
func test_cubic_side_mirrors_with_slots_and_extras() -> void:
	var doc := AssetDocument.new()
	var fid := _hexagon(doc, 11, 9, 5)
	var loop := doc.faces.get_face(fid).loop
	var left := _edge(doc, loop[4], loop[5])  # (0,7) -> (0,3)
	left.curve = EdgeData.CurveKind.CUBIC
	left.cp1 = Vector2(-2, -1)
	left.cp2 = Vector2(-1, 2)
	left.extra_cp1.append(Vector2(-3, 0))
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	_assert_symmetric(doc, fid, 5.0, true)
	var extras := 0
	for eid in TopologyQueries.boundary_edge_ids(doc, fid):
		extras += doc.edges.get_edge(eid).extra_cp1.size() + doc.edges.get_edge(eid).extra_cp2.size()
	assert_eq(extras, 2)


# --- Ids -------------------------------------------------------------------------------------------

## An image landing exactly on an unrelated shape's corner gets its OWN vertex -- the old
## position lookup welded the two shapes into one.
func test_image_never_welds_onto_an_unrelated_shape() -> void:
	var doc := AssetDocument.new()
	var fid := _hexagon(doc, 9, 9, 5)  # right side wrong: its images land at x = 10
	var other := _poly(doc, [Vector2(10, 3), Vector2(14, 3), Vector2(14, 5)])
	var other_loop := doc.faces.get_face(other).loop.duplicate()
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(doc.faces.get_face(other).loop, other_loop)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, other)
	assert_eq((comp["faces"] as Array).size(), 1)
	assert_eq((comp["vertices"] as Array).size(), 3)
	_assert_symmetric(doc, fid, 5.0, true)


## An image vertex takes its source's explicit vertex colour; a reused replace-side vertex loses a
## colour its source does not have.
func test_vertex_colors_follow_the_image() -> void:
	var doc := AssetDocument.new()
	var fid := _hexagon(doc, 10, 10, 5)
	var loop := doc.faces.get_face(fid).loop
	doc.vertices.set_color(loop[5], Color.GREEN)  # (0,3)
	doc.vertices.set_color(loop[2], Color.BLUE)  # (10,7), image of the uncoloured (0,7)
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	var img_ul := -1
	var img_ll := -1
	for v in doc.faces.get_face(fid).loop:
		var p := doc.vertices.get_pos(int(v))
		if p == Vector2(10, 3):
			img_ul = int(v)
		elif p == Vector2(10, 7):
			img_ll = int(v)
	assert_true(doc.vertices.has_color(img_ul))
	assert_eq(doc.vertices.get_color(img_ul), Color.GREEN)
	assert_false(doc.vertices.has_color(img_ll))


# --- Whole parts -----------------------------------------------------------------------------------

## A compound: the right eye is PAIRED with the left eye's image (keeps its id, takes the image's
## outline), a left-only mark is COPIED as a new part of the same compound, and a right-only speck
## with nothing mirrored onto it is removed.
func test_compound_parts_pair_copy_and_remove() -> void:
	var doc := AssetDocument.new()
	var body := _poly(doc, [Vector2(0, 0), Vector2(20, 0), Vector2(20, 20), Vector2(0, 20)])
	var eye_l := _poly(doc, [Vector2(3, 3), Vector2(6, 3), Vector2(6, 6), Vector2(3, 6)])
	var eye_r := _poly(doc, [Vector2(14.5, 3.5), Vector2(17.5, 3.5), Vector2(17.5, 6.5), Vector2(14.5, 6.5)])
	var mark := _poly(doc, [Vector2(2, 12), Vector2(4, 12), Vector2(4, 14), Vector2(2, 14)])
	var speck := _poly(doc, [Vector2(15, 17), Vector2(16, 17), Vector2(16, 18), Vector2(15, 18)])
	for fid: int in [eye_l, eye_r, mark, speck]:
		doc.faces.get_face(fid).part_of = body
	var res := ShapeMirror.mirror(doc, _target(doc, [body]), L2R)
	assert_eq(float(res["coord"]), 10.0)
	assert_true(doc.faces.has(eye_r))
	var eye_pts := _positions(doc, eye_r)
	for p: Vector2 in [Vector2(14, 3), Vector2(17, 3), Vector2(17, 6), Vector2(14, 6)]:
		assert_true(_has_pos(eye_pts, p))
	assert_false(doc.faces.has(speck))
	assert_eq(int(res["paired"]), 1)
	assert_eq(int(res["copied"]), 1)
	assert_eq(int(res["removed"]), 1)
	var copy_source: Dictionary = res["copy_source"]
	assert_eq(copy_source.size(), 1)
	var copy := int(copy_source.keys()[0])
	assert_eq(int(copy_source[copy]), mark)
	assert_eq(doc.faces.get_face(copy).part_of, body)
	var copy_pts := _positions(doc, copy)
	for p: Vector2 in [Vector2(16, 12), Vector2(18, 12), Vector2(18, 14), Vector2(16, 14)]:
		assert_true(_has_pos(copy_pts, p))
	assert_true(PolyMath.signed_area(PackedVector2Array(copy_pts)) > 0.0, "copy lost its winding")
	_assert_integrity(doc)


## A Split's two halves (twin vertices along x = 4, no shared id): the wrong right half is rewritten
## as the left half's image and keeps its id -- and the halves still share no vertex.
func test_split_halves_pair_without_sharing_vertices() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(0, 0), Vector2(4, 0), Vector2(8, 0), Vector2(8, 6), Vector2(4, 6), Vector2(0, 6)])
	var loop := doc.faces.get_face(fid).loop
	VertexEdgeOps.split_face(doc, fid, loop[1], loop[4])
	var right := -1
	for f in doc.faces.ids():
		if f != fid:
			right = f
	var left_face := fid if _has_pos(_positions(doc, fid), Vector2(0, 0)) else right
	var right_face := right if left_face == fid else fid
	for v in doc.faces.get_face(right_face).loop:
		if doc.vertices.get_pos(int(v)) == Vector2(8, 6):
			doc.vertices.set_pos(int(v), Vector2(8, 5))  # wrong
	var res := ShapeMirror.mirror(doc, _target(doc, [left_face, right_face]), L2R)
	assert_eq(float(res["coord"]), 4.0)
	assert_true(doc.faces.has(right_face))
	assert_true(_has_pos(_positions(doc, right_face), Vector2(8, 6)))
	var left_ids: Dictionary[int, bool] = {}
	for v in doc.faces.get_face(left_face).loop:
		left_ids[int(v)] = true
	for v in doc.faces.get_face(right_face).loop:
		assert_false(left_ids.has(int(v)), "the halves share vertex %d" % int(v))
	_assert_integrity(doc)


## Two shapes selected together (eyes): the right one is replaced by the left one's image in place.
func test_separate_shapes_pair_across_the_axis() -> void:
	var doc := AssetDocument.new()
	var left := _poly(doc, [Vector2(0, 0), Vector2(3, 0), Vector2(3, 3), Vector2(0, 3)])
	var right := _poly(doc, [Vector2(7, 0), Vector2(10, 0), Vector2(10, 4), Vector2(7, 4)])
	var res := ShapeMirror.mirror(doc, _target(doc, [left, right]), L2R)
	assert_eq(int(res["paired"]), 1)
	assert_true(doc.faces.has(right))
	var pts := _positions(doc, right)
	assert_true(_has_pos(pts, Vector2(7, 3)))
	assert_false(_has_pos(pts, Vector2(10, 4)))


## An unpaired standalone copy takes the opposite side tag, the way a directional duplicate does.
func test_standalone_copy_swaps_its_side_tag() -> void:
	var doc := AssetDocument.new()
	var body := _body(doc)
	var arm := _poly(doc, [Vector2(0, 8), Vector2(3, 8), Vector2(3, 11), Vector2(0, 11)])
	doc.faces.get_face(arm).name = "arm"
	doc.faces.get_face(arm).side = "left"
	var res := ShapeMirror.mirror(doc, _target(doc, [arm, body]), L2R)
	assert_eq(float(res["coord"]), 10.0)
	assert_eq(int(res["copied"]), 1)
	var copy := int((res["copy_source"] as Dictionary).keys()[0])
	assert_eq(doc.faces.get_face(copy).side, "right")
	assert_eq(doc.faces.get_face(copy).part_of, -1)
	assert_true(_has_pos(_positions(doc, copy), Vector2(20, 11)))


## A body symmetric about x = 10 (apexes agree there), for a separate part to mirror across it.
func _body(doc: AssetDocument) -> int:
	return _poly(doc, [Vector2(4, 0), Vector2(16, 0), Vector2(16, 20), Vector2(4, 20)])


## A shape crossing the axis more than twice is left exactly as it was, and counted.
func test_multi_crossing_face_is_left_untouched() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, [Vector2(0, 0), Vector2(10, 3), Vector2(0, 6), Vector2(10, 9)])
	var loop := doc.faces.get_face(fid).loop.duplicate()
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(int(res["skipped_complex"]), 1)
	assert_eq(doc.faces.get_face(fid).loop, loop)
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)


## A shape on a locked layer is not touched and is reported as left alone.
func test_locked_shape_is_left_alone() -> void:
	var doc := AssetDocument.new()
	var locked_layer := doc.layers.add("locked")
	doc.layers.set_locked(locked_layer, true)
	var fid := _hexagon(doc, 9, 9, 5)
	var locked := _poly(doc, [Vector2(1, 1), Vector2(2, 1), Vector2(2, 2)], locked_layer)
	var target := _target(doc, [fid])
	(target["faces"] as Array).append(locked)
	var res := ShapeMirror.mirror(doc, target, L2R)
	assert_eq(int(res["skipped_ineligible"]), 1)
	assert_true(_has_pos(_positions(doc, locked), Vector2(1, 1)))
	var only_locked := _target(doc, [locked])
	assert_ne(ShapeMirror.refusal(doc, only_locked, L2R), "")


# --- Lines -----------------------------------------------------------------------------------------

## A Line crossing the axis from the keep side is cut on the axis and completed with its image; a
## Line wholly on the keep side is copied. No chain is left pointing at a dead vertex.
func test_lines_splice_and_copy() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var rect := _poly(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	var c1 := PackedInt32Array([doc.vertices.add(Vector2(2, 4)), doc.vertices.add(Vector2(4, 4)), doc.vertices.add(Vector2(8, 6))])
	doc.edges.add(c1[0], c1[1], layer)
	doc.edges.add(c1[1], c1[2], layer)
	var crossing := doc.lines.add(c1, layer)
	var c2 := PackedInt32Array([doc.vertices.add(Vector2(1, 8)), doc.vertices.add(Vector2(3, 9))])
	doc.edges.add(c2[0], c2[1], layer)
	var keep_line := doc.lines.add(c2, layer)
	var target := _target(doc, [rect])
	for v in c1:
		(target["vertices"] as Array).append(int(v))
	for v in c2:
		(target["vertices"] as Array).append(int(v))
	var res := ShapeMirror.mirror(doc, target, L2R)
	assert_eq(float(res["coord"]), 5.0)
	var chain := doc.lines.get_line(crossing).chain
	var pts: Array[Vector2] = []
	for v in chain:
		pts.append(doc.vertices.get_pos(int(v)))
	assert_eq(pts.size(), 5)
	assert_true(_has_pos(pts, Vector2(5, 4.5)))
	assert_true(_has_pos(pts, Vector2(6, 4)))
	assert_true(_has_pos(pts, Vector2(8, 4)))
	assert_eq(doc.lines.count(), 3)
	var copied := -1
	for lid in doc.lines.ids():
		if lid != crossing and lid != keep_line:
			copied = lid
	var cpts: Array[Vector2] = []
	for v in doc.lines.get_line(copied).chain:
		cpts.append(doc.vertices.get_pos(int(v)))
	assert_true(_has_pos(cpts, Vector2(9, 8)))
	assert_true(_has_pos(cpts, Vector2(7, 9)))
	_assert_integrity(doc)


## Deleting a Line's edges must never prune a vertex its chain still uses.
func test_prune_keeps_a_vertex_a_line_still_uses() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	var e := doc.edges.add(a, b, layer)
	doc.lines.add(PackedInt32Array([a, b]), layer)
	TopologyDelete.delete_edge(doc, e)
	assert_true(doc.vertices.has(a))
	assert_true(doc.vertices.has(b))


# --- Preview ---------------------------------------------------------------------------------------

## The preview never touches the document, and its ghost outline IS what the real mirror draws.
func test_preview_matches_the_commit_and_leaves_the_doc_alone() -> void:
	var doc := AssetDocument.new()
	var fid := _hexagon(doc, 9, 8, 5)
	var target := _target(doc, [fid])
	var before := JSON.stringify(doc.snapshot())
	var p := ShapeMirror.preview(doc, target, L2R)
	assert_eq(JSON.stringify(doc.snapshot()), before)
	assert_eq(String(p["refusal"]), "")
	assert_true((p["ring_fids"] as PackedInt32Array).has(fid))
	assert_true((p["hidden"] as PackedInt32Array).has(fid))
	var a: Vector2 = p["axis_a"]
	var b: Vector2 = p["axis_b"]
	assert_eq(a.x, 5.0)
	assert_eq(b.x, 5.0)
	ShapeMirror.mirror(doc, target, L2R)
	var ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var outlines: Array[PackedVector2Array] = p["outlines"]
	assert_eq(outlines.size(), 1)
	assert_eq(outlines[0], ring)


## A copied part has no id in the real document yet: its ghost rides in its source's slot.
func test_preview_puts_a_copy_in_its_source_slot() -> void:
	var doc := AssetDocument.new()
	var body := _body(doc)
	var arm := _poly(doc, [Vector2(0, 8), Vector2(3, 8), Vector2(3, 11), Vector2(0, 11)])
	var p := ShapeMirror.preview(doc, _target(doc, [arm, body]), L2R)
	var fids: PackedInt32Array = p["ring_fids"]
	assert_true(fids.has(arm))
	assert_eq(fids.size(), 2)  # arm (with its copy) + body -- nothing for an id the doc lacks
	var outlines: Array[PackedVector2Array] = p["outlines"]
	assert_eq(outlines.size(), 3)


# --- Helpers ---------------------------------------------------------------------------------------

func assert_almost_eq_v(got: Vector2, want: Vector2) -> void:
	assert_lt(got.distance_to(want), 1e-4, "%s != %s" % [got, want])


## A standalone edge (walked by no face or Line) crossing the axis is cut there: its keep half is
## mirrored, its replace half dropped.
func test_standalone_edge_is_cut_and_mirrored() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var rect := _poly(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)])
	var a := doc.vertices.add(Vector2(2, 5))
	var b := doc.vertices.add(Vector2(8, 6))
	var e := doc.edges.add(a, b, layer)
	var target := _target(doc, [rect])
	(target["vertices"] as Array).append_array([a, b])
	(target["edges"] as Array).append(e)
	ShapeMirror.mirror(doc, target, L2R)
	assert_true(doc.vertices.has(a))
	assert_false(doc.vertices.has(b))
	var ends: Array[Vector2] = []
	for eid in doc.edges.ids():
		var ed := doc.edges.get_edge(eid)
		if not TopologyQueries.boundary_edge_ids(doc, rect).has(eid):
			ends.append(doc.vertices.get_pos(ed.a))
			ends.append(doc.vertices.get_pos(ed.b))
	assert_eq(ends.size(), 4)  # two edges: (2,5)-(5,5.5) and its image (5,5.5)-(8,5)
	assert_true(_has_pos(ends, Vector2(5, 5.5)))
	assert_true(_has_pos(ends, Vector2(8, 5)))
	_assert_integrity(doc)


## A keep part whose image lands on a LOCKED counterpart (already mirrored some other way) is not
## copied on top of it; a locked body spanning the axis blocks nothing.
func test_locked_counterpart_blocks_a_copy_but_a_locked_body_does_not() -> void:
	var doc := AssetDocument.new()
	var locked_layer := doc.layers.add("locked")
	doc.layers.set_locked(locked_layer, true)
	var body := _poly(doc, [Vector2(4, 0), Vector2(16, 0), Vector2(16, 20), Vector2(4, 20)], locked_layer)
	var anchor := _poly(doc, [Vector2(8, 0), Vector2(12, 0), Vector2(12, 24), Vector2(8, 24)])
	var eye := _poly(doc, [Vector2(6, 3), Vector2(8, 3), Vector2(8, 5), Vector2(6, 5)])
	var arm := _poly(doc, [Vector2(0, 8), Vector2(3, 8), Vector2(3, 11), Vector2(0, 11)])
	var arm_r := _poly(doc, [Vector2(17, 8), Vector2(20, 8), Vector2(20, 11), Vector2(17, 11)], locked_layer)
	var target := _target(doc, [anchor, eye, arm])
	for fid: int in [body, arm_r]:
		(target["faces"] as Array).append(fid)
	var res := ShapeMirror.mirror(doc, target, L2R)
	assert_eq(float(res["coord"]), 10.0)
	var sources: Array = (res["copy_source"] as Dictionary).values()
	assert_true(sources.has(eye), "the eye's copy was blocked by the body spanning the axis")
	assert_false(sources.has(arm), "the arm was copied onto its locked counterpart")


# --- Holes (HOLES.md): a holed face is mirrored ring by ring ------------------------------------------

func _rect_pts(x0: float, y0: float, x1: float, y1: float) -> Array[Vector2]:
	return [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]


## A hole ring through `pts` appended to `fid` (vertices + edges); returns its vertex ids.
func _add_hole(doc: AssetDocument, fid: int, pts: Array[Vector2]) -> PackedInt32Array:
	var f := doc.faces.get_face(fid)
	var ring := PackedInt32Array()
	for p in pts:
		ring.append(doc.vertices.add(p))
	for i in ring.size():
		doc.edges.add(ring[i], ring[(i + 1) % ring.size()], f.layer)
	var holes: Array[PackedInt32Array] = []
	holes.append_array(f.holes)
	holes.append(ring)
	doc.faces.set_holes(fid, holes)
	return ring


func _hole_positions(doc: AssetDocument, ring: PackedInt32Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in ring:
		out.append(doc.vertices.get_pos(int(v)))
	return out


## A 10x6 rectangle (axis x = 5) with a 2x2 hole mirrored on each side keeps every vertex id.
func test_a_symmetric_holed_shape_is_idempotent() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, _rect_pts(0, 0, 10, 6))
	_add_hole(doc, fid, _rect_pts(1.5, 2, 3.5, 4))
	_add_hole(doc, fid, _rect_pts(6.5, 2, 8.5, 4))
	var ids := doc.vertices.ids()
	ids.sort()
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(res["refusal"], "")
	assert_eq(float(res["coord"]), 5.0)
	var f := doc.faces.get_face(fid)
	assert_eq(f.holes.size(), 2)
	var after := doc.vertices.ids()
	after.sort()
	assert_eq(after, ids, "the replace-side hole's vertices become the image's: no id minted, none lost")
	assert_eq(doc.edges.size(), 12)
	assert_eq(int(res["self_crossing"]), 0)
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(doc.vertices.size(), 12)


func test_a_hole_on_the_keep_side_is_imaged() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, _rect_pts(0, 0, 10, 6))
	var left := _add_hole(doc, fid, _rect_pts(1.5, 2, 3.5, 4))
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	var f := doc.faces.get_face(fid)
	assert_eq(f.holes.size(), 2)
	assert_eq(f.holes[0], left, "the original hole is untouched")
	var img := _hole_positions(doc, f.holes[1])
	for p in [Vector2(6.5, 2), Vector2(8.5, 2), Vector2(8.5, 4), Vector2(6.5, 4)]:
		assert_true(_has_pos(img, p), "image corner %s" % p)
	assert_eq(doc.vertices.size(), 12)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_a_hole_on_the_replace_side_is_dropped() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, _rect_pts(0, 0, 10, 6))
	_add_hole(doc, fid, _rect_pts(6.5, 2, 8.5, 4))
	ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_false(doc.faces.get_face(fid).has_holes(), "the keep side has no hole to image")
	assert_eq(doc.vertices.size(), 4, "the dropped ring's corners are pruned")
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_a_hole_across_the_axis_is_spliced_symmetric() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, _rect_pts(0, 0, 10, 6))
	_add_hole(doc, fid, _rect_pts(3, 2, 8, 4))  # x = 3..8, the axis cuts it
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(float(res["coord"]), 5.0)
	var f := doc.faces.get_face(fid)
	assert_eq(f.holes.size(), 1)
	var pts := _hole_positions(doc, f.holes[0])
	assert_true(_has_pos(pts, Vector2(3, 2)) and _has_pos(pts, Vector2(7, 2)))
	assert_true(_has_pos(pts, Vector2(3, 4)) and _has_pos(pts, Vector2(7, 4)))
	assert_false(_has_pos(pts, Vector2(8, 2)), "the replace side's corner is gone")
	assert_eq(int(res["self_crossing"]), 0)
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## A C-shaped hole crosses the axis four times: the face is skipped as too complex, untouched.
func test_a_hole_crossing_the_axis_more_than_twice_leaves_the_face_alone() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, _rect_pts(0, 0, 10, 6))
	var c: Array[Vector2] = [Vector2(3, 1), Vector2(7, 1), Vector2(7, 2), Vector2(4, 2), Vector2(4, 4),
		Vector2(7, 4), Vector2(7, 5), Vector2(3, 5)]
	var ring := _add_hole(doc, fid, c)
	var loop := doc.faces.get_face(fid).loop.duplicate()
	var res := ShapeMirror.mirror(doc, _target(doc, [fid]), L2R)
	assert_eq(int(res["skipped_complex"]), 1)
	assert_eq(doc.faces.get_face(fid).loop, loop)
	assert_eq(doc.faces.get_face(fid).holes[0], ring)
	assert_eq(_hole_positions(doc, ring), c)


## A holed part wholly on the keep side is COPIED with its hole's image.
func test_a_whole_holed_part_is_copied_with_its_hole() -> void:
	var doc := AssetDocument.new()
	var body := _poly(doc, _rect_pts(0, 0, 10, 6))
	var donut := _poly(doc, _rect_pts(1, 1, 4, 5))
	_add_hole(doc, donut, _rect_pts(2, 2, 3, 4))
	var res := ShapeMirror.mirror(doc, _target(doc, [body, donut]), L2R)
	assert_eq(int(res["copied"]), 1)
	var copy := -1
	for id in doc.faces.ids():
		if id != body and id != donut:
			copy = id
	assert_ne(copy, -1)
	var f := doc.faces.get_face(copy)
	assert_eq(f.holes.size(), 1)
	var pts := _hole_positions(doc, f.holes[0])
	assert_true(_has_pos(pts, Vector2(7, 2)) and _has_pos(pts, Vector2(8, 4)))
	assert_true(_has_pos(_positions(doc, copy), Vector2(9, 1)))
	assert_eq(doc.faces.get_face(donut).holes.size(), 1, "the source keeps its hole")


## A holed part paired with a plain replace-side part rewrites it: loop AND hole image.
func test_a_holed_part_pairs_onto_a_plain_one() -> void:
	var doc := AssetDocument.new()
	var donut := _poly(doc, _rect_pts(1, 1, 4, 5))
	_add_hole(doc, donut, _rect_pts(2, 2, 3, 4))
	var plain := _poly(doc, _rect_pts(6, 1, 9, 5))
	var res := ShapeMirror.mirror(doc, _target(doc, [donut, plain]), L2R)
	assert_eq(int(res["paired"]), 1)
	var f := doc.faces.get_face(plain)
	assert_eq(f.holes.size(), 1)
	assert_true(_has_pos(_hole_positions(doc, f.holes[0]), Vector2(7, 2)))
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


## The ghost fills AROUND the holes.
func test_the_preview_leaves_the_holes_unfilled() -> void:
	var doc := AssetDocument.new()
	var fid := _poly(doc, _rect_pts(0, 0, 10, 6))
	_add_hole(doc, fid, _rect_pts(1.5, 2, 3.5, 4))
	var pv := ShapeMirror.preview(doc, _target(doc, [fid]), L2R)
	assert_eq(pv["refusal"], "")
	var world: PackedVector2Array = (pv["meshes"] as Array)[0]
	var idx: PackedInt32Array = (pv["indices"] as Array)[0]
	var area := 0.0
	for t in range(0, idx.size(), 3):
		area += absf(PolyMath.signed_area(PackedVector2Array([world[idx[t]], world[idx[t + 1]], world[idx[t + 2]]])))
	assert_true(absf(area - (60.0 - 8.0)) < 1e-3, "60 minus two 2x2 holes, got %s" % area)
	assert_eq(doc.faces.get_face(fid).holes.size(), 1, "the preview never touches the document")
