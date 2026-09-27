extends "res://tests/framework/test_case.gd"
## BoundaryStitch -- a boolean-op result ring rebuilt ONLY from its sources' own sides: the shape's own
## untouched boundary and, along a cut, the cutting shape's boundary, each exact, split where one
## hands over to the other. See features/boundary_stitch.gd.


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


## A 4x4 square at x0 whose right side bows out to ~x0 + 5.5 as a cubic.
func _bowed_right(doc: AssetDocument, x0: float) -> int:
	var fid := _face(doc, [Vector2(x0, 0), Vector2(x0 + 4, 0), Vector2(x0 + 4, 4), Vector2(x0, 4)] as Array[Vector2])
	var loop := doc.faces.get_face(fid).loop
	var e := doc.edges.get_edge(doc.edges.find_between(int(loop[1]), int(loop[2])))
	e.curve = EdgeData.CurveKind.CUBIC
	var sign := 1.0 if e.a == int(loop[1]) else -1.0
	e.cp1 = Vector2(2, 0.6 * sign)
	e.cp2 = Vector2(2, -0.6 * sign)
	return fid


func _sources(doc: AssetDocument, fids: Array[int]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for fid in fids:
		out.append(BoundaryStitch.source(doc, doc.faces.get_face(fid).loop, fid))
	return out


func _poly(doc: AssetDocument, fid: int) -> PackedVector2Array:
	return FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))


func test_a_source_samples_exactly_like_face_polygon() -> void:
	var doc := AssetDocument.new()
	var fid := _bowed_square(doc)
	var src := BoundaryStitch.source(doc, doc.faces.get_face(fid).loop)
	assert_eq(src["samples"], _poly(doc, fid))


## A ring that is the source ring intact comes back as the source itself -- its own corners and its own
## handles, not a fit. Clipper's output (rounded, possibly re-oriented and started anywhere) is what
## stitch actually receives, hence the round trip through a no-op difference.
func test_an_intact_ring_comes_back_as_the_source_itself() -> void:
	var doc := AssetDocument.new()
	var fid := _bowed_square(doc)
	var far := PackedVector2Array([Vector2(50, 50), Vector2(51, 50), Vector2(51, 51)])
	var out := Geometry2D.clip_polygons(_poly(doc, fid), far)
	assert_size(out, 1)
	var sp := BoundaryStitch.stitch(out[0], _sources(doc, [fid] as Array[int]))
	assert_not_null(sp)
	assert_size(sp.anchors, 4)
	for corner in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		assert_true(sp.anchors.has(corner))
	assert_true(RingRefit.is_curved(sp))


## A square cut by a rectangle: every side is straight, so the LAST side's own end sample is the
## dropped closing duplicate -- the case whose closing chord used to be read off the wrong side
## (and every such shape then failed to stitch at all). The cut runs along the CUTTER's own sides,
## so the rectangle is a source too; the junctions are the exact crossings, never snapped.
func test_a_straight_square_minus_a_notch_keeps_its_corners() -> void:
	var doc := AssetDocument.new()
	var fid := _face(doc, [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4)] as Array[Vector2])
	var cut_fid := _face(doc, [Vector2(-1.75, -3.75), Vector2(5.75, -3.75), Vector2(5.75, 3.75), Vector2(-1.75, 3.75)] as Array[Vector2])
	var out := Geometry2D.clip_polygons(_poly(doc, fid), _poly(doc, cut_fid))
	var sp := BoundaryStitch.stitch(out[0], _sources(doc, [fid, cut_fid] as Array[int]))
	assert_not_null(sp)
	for corner in [Vector2(-4, -4), Vector2(4, -4), Vector2(4, 4), Vector2(-4, 4), Vector2(-1.75, -3.75),
			Vector2(-1.75, 3.75), Vector2(4, 3.75), Vector2(4, -3.75)]:
		assert_true(sp.anchors.has(corner), "missing %s" % corner)
	assert_eq(sp.anchors.size(), 8)


## The part of the bowed side the cut leaves is the SAME curve: its handles reproduce the source's
## absolute controls, not a refit.
func test_a_kept_curved_side_keeps_its_exact_controls() -> void:
	var doc := AssetDocument.new()
	var fid := _bowed_square(doc)
	var f := doc.faces.get_face(fid)
	var left := doc.edges.get_edge(doc.edges.find_between(int(f.loop[3]), int(f.loop[0])))
	var want := left.abs_controls(doc.vertices.get_pos(left.a), doc.vertices.get_pos(left.b))
	var cut_fid := _face(doc, [Vector2(2.6, -1), Vector2(6, -1), Vector2(6, 5), Vector2(2.6, 5)] as Array[Vector2])
	var out := Geometry2D.clip_polygons(_poly(doc, fid), _poly(doc, cut_fid))
	var sp := BoundaryStitch.stitch(out[0], _sources(doc, [fid, cut_fid] as Array[int]))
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


## A result with a stretch no source runs along cannot be rebuilt exactly -- null, never a guess.
func test_a_ring_no_source_runs_along_is_refused() -> void:
	var doc := AssetDocument.new()
	var fid := _face(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 10), Vector2(0, 10)] as Array[Vector2])
	var ring := PackedVector2Array()
	for i in 40:
		var a := TAU * float(i) / 40.0
		ring.append(Vector2(5, 5) + Vector2(cos(a), sin(a)) * 2.0)
	assert_null(BoundaryStitch.stitch(ring, _sources(doc, [fid] as Array[int])))


## Along a cut the result runs on the CUTTER's own curve: the seam comes back as exact sub-curves of
## the cutter's bowed side, junction to junction -- and the cutter's own side, split at the same
## junctions (`side_split`), is the very same piece.
func test_a_seam_along_a_curved_cutter_is_the_cutters_own_curve() -> void:
	var doc := AssetDocument.new()
	var target := _face(doc, [Vector2(2, 1), Vector2(9, 1), Vector2(9, 3), Vector2(2, 3)] as Array[Vector2])
	var cutter := _bowed_right(doc, 0.0)
	var out := Geometry2D.clip_polygons(_poly(doc, target), _poly(doc, cutter))
	assert_size(out, 1)
	var st := BoundaryStitch.Stitcher.new(_sources(doc, [target, cutter] as Array[int]))
	var tr := st.trace(out[0], {0: true, 1: true} as Dictionary[int, bool])
	assert_false(tr.is_empty())
	var sp := st.build(tr)
	assert_not_null(sp)
	var split := st.side_split(1, 1)
	assert_false(split.is_empty())
	var cs: Array[PackedVector2Array] = split["curves"]
	assert_size(cs, 3)
	var mid := cs[1]
	# Both junctions sit on the target's straight sides y = 1 and y = 3 ...
	assert_true(absf(mid[0].y - 1.0) < 1e-5 or absf(mid[0].y - 3.0) < 1e-5)
	assert_true(absf(mid[3].y - 1.0) < 1e-5 or absf(mid[3].y - 3.0) < 1e-5)
	# ... and the stitched seam is that exact piece, walked either way.
	var found := false
	var n := sp.anchors.size()
	for i in n:
		var j := (i + 1) % n
		var here := PackedVector2Array([sp.anchors[i], sp.anchors[i] + sp.out_handles[i],
			sp.anchors[j] + sp.in_handles[j], sp.anchors[j]])
		var back := PackedVector2Array([mid[3], mid[2], mid[1], mid[0]])
		if _same4(here, mid) or _same4(here, back):
			found = true
	assert_true(found)


## Two rings handing over between the same pair of source sides get ONE junction -- the identical
## point -- and a side is split at every junction registered on it, whichever ring registered it.
func test_rings_crossing_one_seam_share_the_junction() -> void:
	var doc := AssetDocument.new()
	var back := _face(doc, [Vector2(0, 0), Vector2(10, 0), Vector2(10, 4), Vector2(0, 4)] as Array[Vector2])
	# mid's bottom side (y = 2) runs into front's bowed right side at ~(6.5, 2): that crossing is on
	# mid's own result AND on back's, where back's seam turns from mid's edge onto front's bow.
	var mid := _face(doc, [Vector2(3, -2), Vector2(7, -2), Vector2(7, 2), Vector2(3, 2)] as Array[Vector2])
	var front := _bowed_right(doc, 1.0)
	var st := BoundaryStitch.Stitcher.new(_sources(doc, [back, mid, front] as Array[int]))
	var all: Dictionary[int, bool] = {0: true, 1: true, 2: true}
	var pm := _poly(doc, mid)
	var pf := _poly(doc, front)
	var mid_rings := Geometry2D.clip_polygons(pm, pf)
	var union := Geometry2D.merge_polygons(pm, pf)
	assert_size(union, 1)
	var back_rings := Geometry2D.clip_polygons(_poly(doc, back), union[0])
	var mid_anchors: Dictionary[Vector2, bool] = {}
	for r in mid_rings:
		var tr := st.trace(r, all)
		assert_false(tr.is_empty())
	for r in back_rings:
		assert_false(st.trace(r, all).is_empty())
	for r in mid_rings:
		var sp := st.build(st.trace(r, all))
		assert_not_null(sp)
		for p in sp.anchors:
			mid_anchors[p] = true
	var corners: Dictionary[Vector2, bool] = {}
	for s in st.sources:
		for p in (s["anchors"] as PackedVector2Array):
			corners[p] = true
	var shared := 0
	for r in back_rings:
		var sp := st.build(st.trace(r, all))
		assert_not_null(sp)
		for p in sp.anchors:
			if not corners.has(p) and mid_anchors.has(p):
				shared += 1
	assert_gt(shared, 0)
	# The front's bowed side carries the junctions both rings put on it.
	assert_false(st.side_split(2, 1).is_empty())


func _same4(a: PackedVector2Array, b: PackedVector2Array) -> bool:
	for i in 4:
		if a[i].distance_to(b[i]) > 1e-5:
			return false
	return true


## A cut line no face runs along (`straight_source`, added after construction with `Stitcher.add`):
## both halves of a square split down x = 2 trace onto that ONE side and rebuild exactly, straight.
func test_a_straight_cut_source_lets_both_halves_of_a_split_rebuild() -> void:
	var doc := AssetDocument.new()
	var fid := _face(doc, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	var st := BoundaryStitch.Stitcher.new(_sources(doc, [fid] as Array[int]))
	var cut := st.add(BoundaryStitch.straight_source(PackedVector2Array([
		Vector2(2, -1), Vector2(6, -1), Vector2(6, 5), Vector2(2, 5)])))
	assert_eq(st.index_of(-1), -1)  # a synthetic source never answers for a face id
	var allowed: Dictionary[int, bool] = {0: true, cut: true}
	var left := PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 4), Vector2(0, 4)])
	var right := PackedVector2Array([Vector2(2, 0), Vector2(4, 0), Vector2(4, 4), Vector2(2, 4)])
	var tl := st.trace(left, allowed)
	var tr := st.trace(right, allowed)
	assert_false(tl.is_empty())
	assert_false(tr.is_empty())
	for t in [tl, tr]:
		var sp := st.build(t)
		assert_not_null(sp)
		assert_eq(sp.anchors.size(), 4)
		assert_false(RingRefit.is_curved(sp))
	# The face's own top and bottom sides are split where the cut meets them.
	assert_eq(st.split_sides(0).size(), 2)


## A subpath source samples like a face source: the anchor first, uniform t per curved side, a
## straight side just its two ends, the closing duplicate dropped.
func test_a_subpath_source_samples_its_own_curves() -> void:
	var sp := SvgSubpath.new()
	sp.closed = true
	sp.add_anchor(Vector2(0, 0))
	sp.add_anchor(Vector2(4, 0), Vector2.ZERO, Vector2(0, 2))
	sp.add_anchor(Vector2(4, 4), Vector2(0, -2), Vector2.ZERO)
	var src := BoundaryStitch.subpath_source(sp)
	var straight: PackedByteArray = src["straight"]
	assert_eq(straight, PackedByteArray([1, 0, 1]))
	var samples: PackedVector2Array = src["samples"]
	assert_eq(samples[0], Vector2(0, 0))
	assert_eq(samples.size(), 1 + 1 + BoundaryStitch.SUBPATH_SIDE_STEPS)  # 0,0 / 4,0 / the curve's own
	assert_eq(samples[samples.size() - 1], Vector2(4, 4))
	assert_eq(int(src["fid"]), -1)


## `build_tagged` names the source every side of the result is a piece of: the target's kept sides
## are its own, the notch's three sides the cutter's -- how Subtract Z's preview finds the edges a
## trim creates (ShapeSubtract `cut_runs`).
func test_build_tagged_names_each_sides_source() -> void:
	var doc := AssetDocument.new()
	var target := _face(doc, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	var cutter := _face(doc, [Vector2(3, 1), Vector2(6, 1), Vector2(6, 3), Vector2(3, 3)] as Array[Vector2])
	var out := Geometry2D.clip_polygons(_poly(doc, target), _poly(doc, cutter))
	assert_size(out, 1)
	var st := BoundaryStitch.Stitcher.new(_sources(doc, [target, cutter] as Array[int]))
	var tr := st.trace(out[0], {0: true, 1: true} as Dictionary[int, bool])
	var built := st.build_tagged(tr)
	var sp: SvgSubpath = built["sp"]
	var src: PackedInt32Array = built["src"]
	assert_not_null(sp)
	assert_eq(src.size(), sp.anchors.size())
	var n := sp.anchors.size()
	var cut := 0
	for i in n:
		var mid := sp.anchors[i].lerp(sp.anchors[(i + 1) % n], 0.5)
		var on_cutter := (absf(mid.x - 3.0) < 1e-4 and mid.y > 1.0 and mid.y < 3.0) \
			or ((absf(mid.y - 1.0) < 1e-4 or absf(mid.y - 3.0) < 1e-4) and mid.x > 3.0)
		assert_eq(src[i], 1 if on_cutter else 0)
		if on_cutter:
			cut += 1
	assert_eq(cut, 3)
	assert_eq(st.build(tr).anchors, sp.anchors)  # `build` is `build_tagged`'s subpath


## Clipper drops collinear points -- including the one where two cutters' straight sides run on in
## line, one handing over to the other. The result's side then spans two sources and follows neither;
## the trace puts the dropped sample back and hands over there (maga56_grid's black line-art pieces,
## 2026-09-27: a shape behind two of them was kept whole).
func test_a_hand_over_between_collinear_sources_clipper_dropped_is_restored() -> void:
	var doc := AssetDocument.new()
	var target := _face(doc, [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)] as Array[Vector2])
	var upper := _face(doc, [Vector2(2, -1), Vector2(5, -1), Vector2(5, 1.5), Vector2(2, 1.5)] as Array[Vector2])
	var lower := _face(doc, [Vector2(2, 1.5), Vector2(5, 1.5), Vector2(5, 5), Vector2(2, 5)] as Array[Vector2])
	var st := BoundaryStitch.Stitcher.new(_sources(doc, [target, upper, lower] as Array[int]))
	var ring := PackedVector2Array([Vector2(0, 0), Vector2(2, 0), Vector2(2, 4), Vector2(0, 4)])
	var tr := st.trace(ring, {0: true, 1: true, 2: true} as Dictionary[int, bool])
	assert_false(tr.is_empty())
	var sp := st.build(tr)
	assert_not_null(sp)
	assert_true(sp.anchors.has(Vector2(2, 1.5)))
	assert_lt(absf(absf(TopologyOps.signed_area(RingRefit.sample_ring(sp))) - 8.0), 1e-5)
