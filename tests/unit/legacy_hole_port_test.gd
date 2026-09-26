extends "res://tests/framework/test_case.gd"
## LegacyHolePort: an old file's grid-model Holes (`hole_of`, removed at AssetDocument FORMAT_VERSION
## 55) are ported on load -- each holed parent becomes hole-free pieces of ONE compound shape. See
## .claude/docs/COMPOUND_SHAPES.md "Holes become pieces".


## A v54-shaped document: an 8x8 parent "Body" and a 4x4 face in its middle linked to it by the raw
## legacy `hole_of` key, with the hole's own fill `hole_fill`. Returns {"json", "parent", "hole"}.
func _legacy(hole_fill: Color, parent_link: int = -2) -> Dictionary:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var parent := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.BLUE)
	doc.faces.set_name(parent, "Body")
	var hole := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 2, layer, hole_fill)
	var d := doc.to_json()
	var items: Dictionary = d["faces"]["items"]
	(items[str(hole)] as Dictionary)["hole_of"] = parent if parent_link == -2 else parent_link
	return {"json": d, "parent": parent, "hole": hole, "loop": doc.faces.get_face(parent).loop.duplicate()}


func _load(d: Dictionary) -> AssetDocument:
	var doc := AssetDocument.new()
	doc.from_json(d)
	return doc


func _covered(doc: AssetDocument, p: Vector2) -> bool:
	for fid in doc.faces.ids():
		if Geometry2D.is_point_in_polygon(p, FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fid))):
			return true
	return false


func test_a_cutting_hole_ports_to_a_compound_of_hole_free_pieces() -> void:
	var s := _legacy(Color(0, 0, 1, 0))
	var doc := _load(s["json"])
	var parent: int = s["parent"]
	assert_null(doc.faces.get_face(int(s["hole"])))
	assert_not_null(doc.faces.get_face(parent))
	assert_eq(doc.faces.get_face(parent).name, "Body")  # the parent keeps its own id and name
	var parts := TopologyOps.find_parts(doc, parent)
	assert_gt(parts.size(), 0)
	var area := 0.0
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		assert_gt(f.fill.a, 0.0001, "no transparent face survives the port")
		assert_eq(f.fill, Color.BLUE)
		area += absf(TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, f)))
	assert_lt(absf(area - 48.0), 0.5)  # 64 minus the 4x4 hole
	assert_false(_covered(doc, Vector2(0.3, 0.3)), "the hole stays open")
	assert_true(_covered(doc, Vector2(-3.0, 0.3)))
	assert_eq(TopologyOps.layer_shapes(doc, doc.layers.order()[0]).size(), 1)  # ONE shape row
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_a_recoloured_hole_stays_an_ordinary_face() -> void:
	var s := _legacy(Color.GREEN)
	var before: PackedInt32Array = s["loop"]
	var doc := _load(s["json"])
	assert_not_null(doc.faces.get_face(int(s["hole"])))
	assert_eq(doc.faces.get_face(int(s["hole"])).fill, Color.GREEN)
	assert_eq(doc.faces.get_face(int(s["parent"])).loop, before)
	assert_empty(TopologyOps.find_parts(doc, int(s["parent"])))


func test_a_transparent_hole_whose_parent_is_gone_is_dropped() -> void:
	var s := _legacy(Color(0, 0, 1, 0), 999)
	var doc := _load(s["json"])
	assert_null(doc.faces.get_face(int(s["hole"])))
	assert_not_null(doc.faces.get_face(int(s["parent"])))
	assert_true(OrphanScan.is_clean(OrphanScan.scan(doc)))


func test_a_ported_document_writes_no_hole_key_back() -> void:
	var doc := _load(_legacy(Color(0, 0, 1, 0))["json"])
	var items: Dictionary = doc.to_json()["faces"]["items"]
	for k in items:
		assert_false((items[k] as Dictionary).has("hole_of"))


## The port cuts the parent exactly from its own and its holes' curves (ExactSplit), so the pieces
## meet flush.
func test_a_ported_parent_splits_flush() -> void:
	var s := _legacy(Color(0, 0, 1, 0))
	var json: Dictionary = s["json"]
	var doc := AssetDocument.new()
	doc.from_json(json)  # ported once, to learn the parent's pieces
	var parent: int = s["parent"]
	var fids: Array[int] = [parent]
	fids.append_array(TopologyOps.find_parts(doc, parent))
	var overlap := 0.0
	for i in fids.size():
		for j in range(i + 1, fids.size()):
			for p in Geometry2D.intersect_polygons(FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fids[i])),
					FaceBoundarySampler.face_polygon(doc, doc.faces.get_face(fids[j]))):
				overlap += absf(TopologyOps.signed_area(p))
	assert_lt(overlap, 1e-6)
