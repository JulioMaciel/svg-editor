extends "res://tests/framework/test_case.gd"
## BoundaryStitch -- a boolean-op result ring rebuilt so the source shape's own boundary comes back
## EXACTLY wherever the result still runs along it, and only the new cut stretches are approximated.
## See features/boundary_stitch.gd.


func _face(doc: AssetDocument, pts: Array[Vector2]) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p in pts:
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


## A 4x4 square whose left side (vertex 3 -> 0) bows out as a cubic.
func _bowed_square(doc: AssetDocument) -> int:
	var fid := _face(doc, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	var loop := doc.faces.get_face(fid).loop
	var e := doc.edges.get_edge(doc.edges.find_between(int(loop[3]), int(loop[0])))
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(-1.3, -0.7)
	e.cp2 = Vector2(-1.1, 0.9)
	return fid


func _sources(doc: AssetDocument, fid: int) -> Array[Dictionary]:
	return [BoundaryStitch.source(doc, doc.faces.get_face(fid).loop)] as Array[Dictionary]


func test_a_source_samples_exactly_like_face_polygon() -> void:
	var doc := AssetDocument.new()
	var fid := _bowed_square(doc)
	var src := BoundaryStitch.source(doc, doc.faces.get_face(fid).loop)
	assert_eq(src["samples"], FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid)))


## A ring that is the source ring intact comes back as the source itself -- its own corners and its own
## handles, not a fit. Clipper's output (rounded, possibly re-oriented and started anywhere) is what
## stitch actually receives, hence the round trip through a no-op difference.
func test_an_intact_ring_comes_back_as_the_source_itself() -> void:
	var doc := AssetDocument.new()
	var fid := _bowed_square(doc)
	var ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var far := PackedVector2Array([Vector2(50, 50), Vector2(51, 50), Vector2(51, 51)])
	var out := Geometry2D.clip_polygons(ring, far)
	assert_size(out, 1)
	var sp := BoundaryStitch.stitch(out[0], _sources(doc, fid), 10.0, 0.05)
	assert_not_null(sp)
	assert_size(sp.anchors, 4)
	for corner in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		assert_true(sp.anchors.has(corner))
	assert_true(RingRefit.is_curved(sp))


## A square cut by a rectangle: every side is straight, so the LAST side's own end sample is the
## dropped closing duplicate -- the case whose closing chord used to be read off the wrong side
## (and every such shape then failed to stitch at all).
func test_a_straight_square_minus_a_notch_keeps_its_corners() -> void:
	var doc := AssetDocument.new()
	var fid := _face(doc, [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)] as Array[Vector2])
	var ring := FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))
	var cut := PackedVector2Array([Vector2(-1.75, -3.75), Vector2(5.75, -3.75), Vector2(5.75, 3.75), Vector2(-1.75, 3.75)])
	var out := Geometry2D.clip_polygons(ring, cut)
	var sp := BoundaryStitch.stitch(out[0], _sources(doc, fid), 10.0, 0.06)
	assert_not_null(sp)
	for corner in [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)]:
		assert_true(sp.anchors.has(corner))
	# The junctions land on the square's own right side (straight) -- a lerp along it, onto the 0.01
	# junction grid, so the kept part of that side does not tilt. Cut points go onto the 0.1 grid.
	assert_true(sp.anchors.has(Vector2(4, 3.75)))
	assert_true(sp.anchors.has(Vector2(4, -3.75)))
	for p in sp.anchors:
		assert_eq(RingRefit.snap_point(p, BoundaryStitch.JUNCTION_PER_CELL), p)


## The part of the bowed side the cut leaves is the SAME curve: its handles reproduce the source's
## absolute controls, not a refit.
func test_a_kept_curved_side_keeps_its_exact_controls() -> void:
	var doc := AssetDocument.new()
	var fid := _bowed_square(doc)
	var f := doc.faces.get_face(fid)
	var left := doc.edges.get_edge(doc.edges.find_between(int(f.loop[3]), int(f.loop[0])))
	var want := left.abs_controls(doc.vertices.get_pos(left.a), doc.vertices.get_pos(left.b))
	var ring := FaceBoundarySampler.face_polygon(doc, f)
	var cut := PackedVector2Array([Vector2(2.6, -1), Vector2(6, -1), Vector2(6, 5), Vector2(2.6, 5)])
	var out := Geometry2D.clip_polygons(ring, cut)
	var sp := BoundaryStitch.stitch(out[0], _sources(doc, fid), 10.0, 0.06)
	assert_not_null(sp)
	var i0 := sp.anchors.find(Vector2(0, 0))
	var i4 := sp.anchors.find(Vector2(0, 4))
	assert_ne(i0, -1)
	assert_ne(i4, -1)
	# Walking 0,4 -> 0,0 or the reverse, the two absolute controls between them are the edge's own.
	var n := sp.anchors.size()
	var controls: Array[Vector2] = []
	if (i4 + 1) % n == i0:
		controls = [sp.anchors[i4] + sp.out_handles[i4], sp.anchors[i0] + sp.in_handles[i0]]
	else:
		controls = [sp.anchors[i0] + sp.out_handles[i0], sp.anchors[i4] + sp.in_handles[i4]]
	var same := controls[0].is_equal_approx(want[0]) and controls[1].is_equal_approx(want[1])
	var swapped := controls[0].is_equal_approx(want[1]) and controls[1].is_equal_approx(want[0])
	assert_true(same or swapped)


## A result that shares no point with its source (every stretch a cut) is simplified and snapped.
func test_a_ring_with_no_source_stretch_is_simplified_onto_the_grid() -> void:
	var doc := AssetDocument.new()
	var fid := _face(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)] as Array[Vector2])
	var ring := PackedVector2Array()
	for i in 40:
		var a := TAU * float(i) / 40.0
		ring.append(Vector2(5, 5) + Vector2(cos(a), sin(a)) * 2.0)
	var sp := BoundaryStitch.stitch(ring, _sources(doc, fid), 10.0, 0.2)
	assert_not_null(sp)
	assert_lt(sp.anchors.size(), 40)
	for p in sp.anchors:
		assert_eq(TopologyOps.snap_decimal(p), p)
