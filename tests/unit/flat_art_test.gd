extends "res://tests/framework/test_case.gd"
## FlatArt: grid art as pre-triangulated coloured rings -- the fill/outline chain Fit Canvas's ghost and
## the Layers panel's grid thumbnails share.

const Fx := preload("res://tests/framework/holes_fixture.gd")


func _rect(doc: AssetDocument, x0: float, y0: float, x1: float, y1: float, fill: Color = Color.RED) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, fill)


func _outline(doc: AssetDocument, fid: int, width: float = 0.5) -> void:
	doc.faces.set_outline(fid, width, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)


func _area(art: FlatArt, i: int) -> float:
	var world: PackedVector2Array = art.rings[i]
	var idx: PackedInt32Array = art.indices[i]
	var area := 0.0
	for k in range(0, idx.size(), 3):
		area += absf((world[idx[k + 1]] - world[idx[k]]).cross(world[idx[k + 2]] - world[idx[k]])) * 0.5
	return area


func test_an_unoutlined_face_is_one_fill_ring_in_its_colour() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 2, Color.BLUE)
	var art := FlatArt.new()
	art.push_face(doc, fid, 1.0, CompoundOutline.plan(doc))
	assert_size(art.rings, 1)
	assert_eq(art.colors[0], Color.BLUE)
	assert_lt(absf(_area(art, 0) - 8.0), 1e-4)


func test_an_outlined_face_adds_its_band_after_the_fill() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	_outline(doc, fid)
	var art := FlatArt.new()
	art.push_face(doc, fid, 1.0, CompoundOutline.plan(doc))
	assert_eq(art.rings.size(), 2)
	assert_eq(art.colors[0], Color.RED)
	assert_eq(art.colors[1], Color.BLACK)


## A compound's two halves outlined alike get ONE band, at the anchor -- never an outlined cut line.
func test_a_compound_shares_one_band_at_its_anchor() -> void:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	doc.faces.get_face(b).part_of = a
	_outline(doc, a)
	_outline(doc, b)
	var plan := CompoundOutline.plan(doc)
	var art := FlatArt.new()
	art.push_face(doc, a, 1.0, plan)
	art.push_face(doc, b, 1.0, plan)
	var bands := 0
	for c in art.colors:
		if c == Color.BLACK:
			bands += 1
	assert_eq(bands, 1)


func test_opacity_fades_every_colour() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var art := FlatArt.new()
	art.push_face(doc, fid, 0.5, CompoundOutline.plan(doc))
	assert_lt(absf(art.colors[0].a - 0.5), 1e-6)


func test_a_gradient_fill_is_its_mid_stop_colour() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var g := FaceGradient.new()
	g.add_stop(0.0, Color.BLACK)
	g.add_stop(1.0, Color.WHITE)
	doc.faces.set_gradient(fid, g)
	assert_eq(FlatArt.fill_color(doc.faces.get_face(fid)), g.to_gradient().sample(0.5))


## The ring is the one the canvas draws: curve-sampled only while curved_faces is on.
func test_face_ring_follows_curved_faces_like_the_canvas() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 0, 0, 4, 4)
	var f := doc.faces.get_face(fid)
	var e := doc.edges.get_edge(doc.edges.find_between(int(f.loop[0]), int(f.loop[1])))
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0.0, -2.0)
	doc.curved_faces = true
	assert_gt(FlatArt.face_ring(doc, f).size(), 4)
	doc.curved_faces = false
	assert_eq(FlatArt.face_ring(doc, f).size(), 4)


func test_bounds_cover_every_ring_and_empty_art_is_zero() -> void:
	var doc := AssetDocument.new()
	var fid := _rect(doc, 2, 3, 6, 5)
	var art := FlatArt.new()
	assert_true(art.is_empty())
	assert_eq(art.bounds(), Rect2())
	art.push_face(doc, fid, 1.0, CompoundOutline.plan(doc))
	assert_eq(art.bounds(), Rect2(2, 3, 4, 2))


func test_coverage_weighs_luminance_by_area_and_alpha() -> void:
	var art := FlatArt.new()
	art.push_fill(PackedVector2Array([Vector2(0, 0), Vector2(3, 0), Vector2(3, 1), Vector2(0, 1)]), Color.BLACK)
	art.push_fill(PackedVector2Array([Vector2(0, 2), Vector2(1, 2), Vector2(1, 3), Vector2(0, 3)]), Color.WHITE)
	var cov := art.coverage()
	assert_lt(absf(float(cov["area"]) - 4.0), 1e-4)
	assert_lt(absf(float(cov["lum"]) - 0.25), 1e-4)
	assert_eq(FlatArt.new().coverage(), {"lum": 1.0, "area": 0.0})


func test_a_holed_face_fills_net_of_its_hole_and_its_band_rims_both_rings() -> void:
	var doc := AssetDocument.new()
	var d := Fx.donut(doc, doc.layers.order()[0], Vector2i(0, 0), 10, 3, Color.RED)
	var art := FlatArt.new()
	art.push_face(doc, int(d["face"]), 1.0, CompoundOutline.plan(doc))
	assert_size(art.rings, 1)
	assert_lt(absf(_area(art, 0) - 84.0), 1e-3)
	doc.faces.set_outline(int(d["face"]), 1.0, Color.BLACK, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)
	var outlined := FlatArt.new()
	outlined.push_face(doc, int(d["face"]), 1.0, CompoundOutline.plan(doc))
	var band := 0.0
	for k in range(1, outlined.rings.size()):
		band += _area(outlined, k)
	# CENTER, width 1: the outer rim (11^2 - 9^2) plus the hole's rim (5^2 - 3^2).
	assert_lt(absf(band - 56.0), 0.1)
