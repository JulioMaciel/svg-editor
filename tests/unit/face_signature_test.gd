extends "res://tests/framework/test_case.gd"
## FaceSignature: the one geometry fingerprint the canvas's tessellation cache and the Layers grid's
## thumbnail cache both key on.


func _square(doc: AssetDocument) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p: Vector2 in [Vector2(0, 0), Vector2(4, 0), Vector2(4, 4), Vector2(0, 4)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _sig(doc: AssetDocument, f: FaceData, curved: bool) -> PackedFloat32Array:
	var sig := PackedFloat32Array()
	sig.resize(FaceSignature.slots(f))
	sig.resize(FaceSignature.write(doc, f, curved, sig, 0))
	return sig


func test_straight_mode_writes_only_corner_positions() -> void:
	var doc := AssetDocument.new()
	var f := doc.faces.get_face(_square(doc))
	assert_eq(_sig(doc, f, false), PackedFloat32Array([0, 0, 4, 0, 4, 4, 0, 4]))


func test_curved_mode_adds_each_sides_edge_and_curve() -> void:
	var doc := AssetDocument.new()
	var fid := _square(doc)
	var f := doc.faces.get_face(fid)
	var before := _sig(doc, f, true)
	assert_eq(before.size(), 4 * 2 + 4 * 6)  # every side has an edge: id + kind + 4 control floats
	var eid := doc.edges.find_between(int(f.loop[0]), int(f.loop[1]))
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.5, -1.0)
	assert_ne(_sig(doc, f, true), before)
	assert_eq(_sig(doc, f, false), PackedFloat32Array([0, 0, 4, 0, 4, 4, 0, 4]))  # straight mode ignores curves


## Writes from the given head, so a caller can prefix its own slots (the canvas's zoom term).
func test_write_starts_at_the_write_head() -> void:
	var doc := AssetDocument.new()
	var f := doc.faces.get_face(_square(doc))
	var sig := PackedFloat32Array([9.0])
	sig.resize(1 + FaceSignature.slots(f))
	var w := FaceSignature.write(doc, f, false, sig, 1)
	assert_eq(w, 9)
	assert_eq(sig[0], 9.0)
	assert_eq(sig[1], 0.0)
	assert_eq(sig[8], 4.0)


## A Line is an OPEN path: no segment after its last point, so no wraparound edge.
func test_an_open_path_has_no_wraparound_segment() -> void:
	var doc := AssetDocument.new()
	var f := doc.faces.get_face(_square(doc))
	var closed := PackedFloat32Array()
	closed.resize(FaceSignature.path_slots(4))
	var wc := FaceSignature.write_path(doc, f.loop, true, true, closed, 0)
	var open := PackedFloat32Array()
	open.resize(FaceSignature.path_slots(4))
	var wo := FaceSignature.write_path(doc, f.loop, false, true, open, 0)
	assert_eq(wc - wo, 6)  # the closing side's edge id + kind + 4 control floats


func test_a_hole_ring_changes_the_fingerprint_and_fits_its_reservation() -> void:
	var doc := AssetDocument.new()
	var layer: int = doc.layers.order()[0]
	var d := preload("res://tests/framework/holes_fixture.gd").donut(doc, layer, Vector2i(0, 0), 10, 3)
	var f := doc.faces.get_face(int(d["face"]))
	var with_hole := _sig(doc, f, false)
	var plain := FaceData.new(f.loop, layer, Color.RED)
	assert_ne(with_hole, _sig(doc, plain, false))
	assert_lt(with_hole.size(), FaceSignature.slots(f) + 1)
	doc.vertices.set_pos(int((d["hole"] as PackedInt32Array)[0]), Vector2(4, 4))  # moving a hole corner shows
	assert_ne(with_hole, _sig(doc, f, false))
