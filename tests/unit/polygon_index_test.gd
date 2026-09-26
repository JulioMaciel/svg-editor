extends "res://tests/framework/test_case.gd"
## PolygonIndex -- must answer exactly what PolygonSdf's brute-force reference answers
## (`union_signed_distance` clamped to the reach, `nearest_polygon_index`), on the cases that make an
## index hard: a big ring with holes that OVERLAP each other and one that pokes OUTSIDE its outer, a
## self-crossing ring (even-odd containment), small polygons evaluated directly, stacked z-order.


func _circle(c: Vector2, r: float, n: int, phase: float = 0.0) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var a := phase + TAU * float(i) / float(n)
		out.append(c + Vector2(cos(a), sin(a)) * r)
	return out


func _figure_eight(c: Vector2, r: float, n: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in n:
		var t := TAU * float(i) / float(n)
		out.append(c + Vector2(sin(t) * r, sin(t) * cos(t) * r))
	return out


## Index 0: a big 120-point disc with three holes -- two overlapping, one crossing the outer rim.
## Index 1: a small square partly over it. Index 2: a big self-crossing figure-eight.
## Index 3: a small triangle far away.
func _scene() -> Dictionary:
	var polys: Array[PackedVector2Array] = [
		_circle(Vector2(10, 10), 8.0, 120),
		PackedVector2Array([Vector2(14.3, 3.1), Vector2(19.7, 3.1), Vector2(19.7, 8.3), Vector2(14.3, 8.3)]),
		_figure_eight(Vector2(30, 10), 6.0, 90),
		PackedVector2Array([Vector2(40.2, 20.1), Vector2(44.9, 20.1), Vector2(42.3, 24.7)]),
	]
	var holes: Array = [
		[_circle(Vector2(8, 9), 2.5, 40, 0.1), _circle(Vector2(10, 10), 2.2, 40, 0.3),
			_circle(Vector2(17.5, 12), 1.8, 30, 0.2)],
		[], [], [],
	]
	return {"polys": polys, "holes": holes}


func _points() -> Array[Vector2]:
	var out: Array[Vector2] = []
	var y := -3.13
	while y < 28.0:
		var x := -3.07
		while x < 50.0:
			out.append(Vector2(x, y))
			x += 0.371
		y += 0.353
	return out


func _check_distances(reach: float) -> void:
	var s := _scene()
	var polys: Array[PackedVector2Array] = s["polys"]
	var holes: Array = s["holes"]
	var boxes := PolygonSdf._bboxes_of(polys)
	var index := PolygonIndex.new(polys, holes, reach)
	var bad := 0
	for p in _points():
		var want := clampf(PolygonSdf.union_signed_distance(p, polys, boxes, holes), -reach, reach)
		if absf(index.signed_distance(p, reach) - want) > 1e-4:
			bad += 1
	assert_eq(bad, 0)


func test_signed_distance_matches_the_reference_within_one_cell() -> void:
	_check_distances(1.0)


func test_signed_distance_matches_the_reference_within_a_wide_reach() -> void:
	_check_distances(4.0)


func test_winner_matches_the_reference() -> void:
	var s := _scene()
	var polys: Array[PackedVector2Array] = s["polys"]
	var holes: Array = s["holes"]
	var boxes := PolygonSdf._bboxes_of(polys)
	var index := PolygonIndex.new(polys, holes, 1.0)
	var bad := 0
	for p in _points():
		if index.winner(p) != PolygonSdf.nearest_polygon_index(p, polys, boxes, holes):
			bad += 1
	assert_eq(bad, 0)


## The two indexed polygons really are indexed (else this suite would only test the direct path).
func test_the_big_polygons_are_indexed_and_the_small_ones_are_not() -> void:
	var s := _scene()
	var index := PolygonIndex.new(s["polys"], s["holes"], 1.0)
	assert_not_null(index._big[0])
	assert_null(index._big[1])
	assert_not_null(index._big[2])
	assert_null(index._big[3])


func test_no_polygons_reads_as_fully_outside_and_no_winner() -> void:
	var index := PolygonIndex.new([] as Array[PackedVector2Array], [], 1.0)
	assert_eq(index.signed_distance(Vector2(3, 3), 1.0), 1.0)
	assert_eq(index.winner(Vector2(3, 3)), -1)


## The bake itself, texel for texel, against the reference evaluated per texel.
func test_bake_matches_a_reference_bake_byte_for_byte() -> void:
	var s := _scene()
	var polys: Array[PackedVector2Array] = s["polys"]
	var holes: Array = s["holes"]
	var boxes := PolygonSdf._bboxes_of(polys)
	var w := 48
	var h := 26
	var cell := 1.0
	var spread := 1.0
	var img := PolygonSdf.bake(polys, w, h, spread, cell, holes)
	var masks := PolygonSdf.seam_masks(polys, holes)
	var ref := Image.create(w, h, false, PolygonSdf.SDF_FORMAT)
	for y in h:
		for x in w:
			var p := Vector2((x + 0.5) * cell, (y + 0.5) * cell)
			var d := PolygonSdf.union_signed_distance(p, polys, boxes, holes, masks)
			var enc := clampf(d / spread * 0.5 + 0.5, 0.0, 1.0)
			ref.set_pixel(x, y, Color(enc, enc, enc, 1.0))
	assert_eq(img.get_data(), ref.get_data())


## Two half-discs meeting along a diameter (both indexed -- 71 segments each) plus two small squares
## meeting edge to edge: every seam is left out of the inside distance, by the index exactly as by the
## reference given the same masks.
func test_signed_distance_with_seams_matches_the_reference() -> void:
	var circle := _circle(Vector2(10, 10), 8.0, 140)
	var top := PackedVector2Array()
	var bottom := PackedVector2Array()
	for i in 71:
		top.append(circle[i])
		bottom.append(circle[(i + 70) % 140])
	var polys: Array[PackedVector2Array] = [top, bottom,
		PackedVector2Array([Vector2(22, 2), Vector2(25.5, 2), Vector2(25.5, 6), Vector2(22, 6)]),
		PackedVector2Array([Vector2(25.5, 2), Vector2(29, 2), Vector2(29, 6), Vector2(25.5, 6)])]
	var masks := PolygonSdf.seam_masks(polys)
	var flagged := 0
	for ring_masks: Array in masks:
		for m: PackedByteArray in ring_masks:
			for b in m:
				flagged += b
	assert_eq(flagged, 4)  # the diameter on both halves, the shared side on both squares
	var boxes := PolygonSdf._bboxes_of(polys)
	var index := PolygonIndex.new(polys, [], 2.0, masks)
	var bad := 0
	for p in _points():
		var want := clampf(PolygonSdf.union_signed_distance(p, polys, boxes, [], masks), -2.0, 2.0)
		if absf(index.signed_distance(p, 2.0) - want) > 1e-4:
			bad += 1
	assert_eq(bad, 0)
	# On the diameter itself the field is deep inside, not a crack at 0.
	assert_lt(index.signed_distance(Vector2(10, 10), 2.0), -1.9)


## `stack` answers exactly what the reference `color_stack` does, with see-through polygons in the
## scene so a stack genuinely runs past its first entry.
func test_stack_matches_the_reference() -> void:
	var s := _scene()
	var polys: Array[PackedVector2Array] = s["polys"]
	var holes: Array = s["holes"]
	var boxes := PolygonSdf._bboxes_of(polys)
	var index := PolygonIndex.new(polys, holes, 1.0)
	var opaque := PackedByteArray([1, 0, 0, 1])
	var bad := 0
	var deep := 0
	for p in _points():
		var got := index.stack(p, opaque)
		if got != PolygonSdf.color_stack(p, polys, boxes, holes, opaque):
			bad += 1
		if got.size() > 1:
			deep += 1
	assert_eq(bad, 0)
	assert_gt(deep, 0, "the scene must exercise a stack deeper than one")


## `boundary_within` is `boundary_distance < r` over every polygon, holes included -- pruned by each
## polygon's OUTER bbox, like every other reference here (the scene's hole poking out past its disc is
## no visible boundary out there).
func test_boundary_within_matches_the_reference() -> void:
	var s := _scene()
	var polys: Array[PackedVector2Array] = s["polys"]
	var holes: Array = s["holes"]
	var boxes := PolygonSdf._bboxes_of(polys)
	var index := PolygonIndex.new(polys, holes, 1.0)
	var bad := 0
	for p in _points():
		var want := false
		for i in polys.size():
			if PolygonSdf._bbox_distance_lower_bound(p, boxes[i]) >= 0.6:
				continue
			if PolygonSdf.boundary_distance(p, polys[i], PolygonSdf._holes_at(holes, i)) < 0.6:
				want = true
		if index.boundary_within(p, 0.6) != want:
			bad += 1
	assert_eq(bad, 0)
