extends "res://tests/framework/test_case.gd"
## OutlineSilhouette: the one-shot outline of an explicit set of shapes -- a pure plan, ordinary solid shapes minted
## directly behind the backmost one, outermost ring furthest back. See .claude/docs/OUTLINE.md.


func _doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var ids := PackedInt32Array()
	for c: Vector2 in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _recipe(width_px: float = 16.0, join: int = FaceData.OutlineJoin.MITER) -> OutlineRecipe:
	var r := OutlineRecipe.new()
	r.rings[0].width_px = width_px  # 16 px = 1 cell at 16 px/cell
	r.rings[0].color = Color.GREEN
	r.join = join
	return r


func _bbox(doc: AssetDocument, fid: int) -> Rect2:
	var pts := PackedVector2Array()
	for v in doc.faces.get_face(fid).loop:
		pts.append(doc.vertices.get_pos(int(v)))
	return RegionBool.bbox(pts)


func test_plan_is_pure_and_names_where_the_shapes_land() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var before := doc.to_json()
	var p := OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a] as Array[int]), _recipe())
	assert_eq(doc.to_json(), before)
	assert_eq(String(p["refusal"]), "")
	assert_eq(int(p["host"]), layer)
	assert_eq(int(p["anchor"]), a)


func test_the_selection_wrap_seals_cracks_when_the_draft_says_so() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p in RegionBool.positive(PackedVector2Array([Vector2(0, 0), Vector2(6, 0), Vector2(6, 4), Vector2(3.8, 4),
			Vector2(3, 1), Vector2(2.2, 4), Vector2(0, 4)])):
		ids.append(doc.vertices.add(p))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	var slab := doc.faces.add(ids, layer, Color.RED)
	var source := OutlineSource.of_faces(doc, [slab] as Array[int])
	var r := _recipe(8.0, FaceData.OutlineJoin.ROUND)
	var off := OutlineSilhouette.plan(doc, source, r)
	r.cracks = OutlineRecipe.Cracks.AUTO
	var auto := OutlineSilhouette.plan(doc, source, r)
	assert_eq(off["cracks"], 0)
	assert_gt(int(auto["cracks"]), 0)
	var area := func(p: Dictionary) -> float:
		var sum := 0.0
		for region: Dictionary in (p["regions"] as Array):
			sum += float(region["area"])
		return sum
	assert_gt(float(area.call(auto)), float(area.call(off)))


func test_a_refused_plan_mints_nothing() -> void:
	var doc := _doc()
	var p := OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [] as Array[int]), _recipe())
	assert_ne(String(p["refusal"]), "")
	var before := doc.to_json()
	assert_empty(OutlineSilhouette.apply(doc, p))
	assert_eq(doc.to_json(), before)


func test_the_shape_is_the_art_grown_by_the_ring_and_sits_directly_behind_the_anchor() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var below := _rect(doc, layer, 10, 0, 12, 2)
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var above := _rect(doc, layer, 5, 0, 7, 2)
	var p := OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a, above] as Array[int]), _recipe())
	var made := OutlineSilhouette.apply(doc, p)
	assert_eq(made.size(), 2, "two pieces that do not touch are two shapes")
	for primary in made:
		assert_eq(doc.faces.get_face(primary).layer, layer)
		assert_false(doc.faces.get_face(primary).layer_outline, "an ordinary shape, nothing remembered")
		assert_eq(doc.faces.get_face(primary).fill, Color.GREEN)
	# the piece around `a`: the art grown one cell on every side (a mitered rectangle)
	var around_a := -1
	for primary in made:
		if _bbox(doc, primary).has_point(Vector2(1, 1)):
			around_a = primary
	assert_ne(around_a, -1)
	var box := _bbox(doc, around_a)
	assert_lt(absf(box.position.x + 1.0), 0.02)
	assert_lt(absf(box.end.x - 3.0), 0.02)
	var order := doc.faces.ids_in_layer(layer)
	var anchor_at := order.find(a)
	assert_true(order.find(around_a) < anchor_at, "behind the backmost selected shape")
	assert_true(order.find(below) < anchor_at, "the unselected shape that was already behind stays behind")
	assert_true(order.has(above))


func test_every_minted_face_is_ordered_ring_by_ring_with_the_outermost_furthest_back() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var r := _recipe()
	r.rings.append(OutlineRecipe.Ring.new(16.0, Color.BLUE))
	var made := OutlineSilhouette.apply(doc, OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a] as Array[int]), r))
	assert_eq(made.size(), 2)
	var by_name: Dictionary[String, int] = {}
	for primary in made:
		by_name[doc.faces.get_face(primary).name] = primary
	assert_true(by_name.has("outline") and by_name.has("outline_ring_2"), str(by_name.keys()))
	var order := doc.faces.ids_in_layer(layer)
	assert_true(order.find(by_name["outline_ring_2"]) < order.find(by_name["outline"]), "ring 2 wraps ring 1, so it sits behind it")
	assert_true(order.find(by_name["outline"]) < order.find(a))
	assert_eq(doc.faces.get_face(by_name["outline"]).fill, Color.GREEN)
	assert_eq(doc.faces.get_face(by_name["outline_ring_2"]).fill, Color.BLUE)


func test_names_are_deduped_per_layer() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var b := _rect(doc, layer, 10, 0, 12, 2)
	OutlineSilhouette.apply(doc, OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a] as Array[int]), _recipe()))
	var second := OutlineSilhouette.apply(doc, OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [b] as Array[int]), _recipe()))
	assert_eq(doc.faces.get_face(second[0]).name, "outline_2")


func test_an_enclosed_gap_is_a_hole_of_the_piece() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	# a hollow frame: four bars around a 6x6 gap -- the silhouette keeps the gap (Keep), so it is one face with a hole
	var bars: Array[int] = [
		_rect(doc, layer, 0, 0, 10, 2), _rect(doc, layer, 0, 8, 10, 10),
		_rect(doc, layer, 0, 2, 2, 8), _rect(doc, layer, 8, 2, 10, 8)]
	var r := _recipe(8.0)
	r.gap_fill = OutlineRecipe.GapFill.KEEP
	var made := OutlineSilhouette.apply(doc, OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, bars), r))
	assert_eq(made.size(), 1, "one connected piece is one shape")
	assert_eq(doc.faces.get_face(made[0]).holes.size(), 1, "the gap is a hole ring")
	assert_eq(TopologyOps.shape_component(doc, made[0])["faces"].size(), 1, "no touching parts")


func test_a_lines_only_source_goes_to_the_back_of_its_layer() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 20, 0, 22, 2)
	var a := doc.vertices.add(Vector2(0, 8))
	var b := doc.vertices.add(Vector2(6, 8))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.get_line(lid).outline_width = 0.5
	var made := OutlineSilhouette.apply(doc, OutlineSilhouette.plan(doc,
		OutlineSource.of_faces(doc, [] as Array[int], [lid] as Array[int]), _recipe(8.0)))
	assert_eq(made.size(), 1)
	assert_eq(doc.faces.ids_in_layer(layer)[0], made[0], "no anchor: the back of the host layer")
	assert_true(doc.faces.has(art))


func test_an_instance_host_layer_is_refused() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	doc.layers.get_layer(layer).instance_root = 3
	var p := OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a] as Array[int]), _recipe())
	assert_eq(String(p["refusal"]), "Instance layers are read-only")


func test_result_sets_cover_every_outline_of_each_shape() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var made := OutlineSilhouette.apply(doc, OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a] as Array[int]), _recipe()))
	var sets := OutlineSilhouette.result_sets(doc, made)
	assert_eq((sets["faces"] as PackedInt32Array).size(), 1)
	assert_gt((sets["vertices"] as PackedInt32Array).size(), 2)
	assert_gt((sets["edges"] as PackedInt32Array).size(), 2)


func test_the_ring_name_rule() -> void:
	assert_eq(OutlineSilhouette.ring_name(0), "outline")
	assert_eq(OutlineSilhouette.ring_name(1), "outline_ring_2")
	assert_eq(OutlineSilhouette.ring_name(2), "outline_ring_3")
