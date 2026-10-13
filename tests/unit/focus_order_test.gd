extends "res://tests/framework/test_case.gd"
## FocusOrder: the Focus Bench rows, similarity clusters, start step and small-shape rule (.claude/docs/FOCUS_BENCH.md).


func _square(doc: AssetDocument, a: Vector2, side: float, color: Color) -> int:
	var b := a + Vector2(side, side)
	var v1 := doc.vertices.add(a)
	var v2 := doc.vertices.add(Vector2(b.x, a.y))
	var v3 := doc.vertices.add(b)
	var v4 := doc.vertices.add(Vector2(a.x, b.y))
	return doc.faces.add(PackedInt32Array([v1, v2, v3, v4]), doc.layers.order()[0], color)


func _ids(cl: Dictionary) -> Array[int]:
	var out: Array[int] = []
	out.assign(cl["ids"])
	out.sort()
	return out


func test_rows_have_one_entry_per_shape_with_area_and_colour() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 4.0, Color.RED)
	var rows := FocusOrder.rows(doc)
	assert_eq(rows.size(), 1)
	assert_eq(int(rows[0]["id"]), a)
	assert_true(is_equal_approx(float(rows[0]["area"]), 16.0))
	assert_eq(rows[0]["color"], Color.RED)


func test_clusters_split_by_colour_when_colour_weighs_most() -> void:
	var doc := AssetDocument.new()
	var r1 := _square(doc, Vector2(0, 0), 4.0, Color.RED)
	var r2 := _square(doc, Vector2(10, 0), 4.0, Color.RED)
	var b1 := _square(doc, Vector2(20, 0), 4.0, Color.BLUE)
	var cl := FocusOrder.clusters(FocusOrder.rows(doc), 1.0)
	assert_eq(cl.size(), 2)
	var sets: Array = [_ids(cl[0]), _ids(cl[1])]
	var reds: Array[int] = [r1, r2]
	reds.sort()
	assert_true(sets.has(reds))
	assert_true(sets.has([b1] as Array[int]))


func test_clusters_split_by_area_when_area_weighs_most() -> void:
	var doc := AssetDocument.new()
	_square(doc, Vector2(0, 0), 1.0, Color.RED)
	_square(doc, Vector2(10, 0), 12.0, Color.RED)
	assert_eq(FocusOrder.clusters(FocusOrder.rows(doc), 0.0).size(), 2)
	assert_eq(FocusOrder.clusters(FocusOrder.rows(doc), 1.0).size(), 1, "same colour = one cluster on colour alone")


func test_clusters_are_deterministic_and_cover_every_shape_once() -> void:
	var doc := AssetDocument.new()
	for i in 6:
		_square(doc, Vector2(i * 6, 0), 1.0 + i, Color.from_hsv(i * 0.15, 0.8, 0.8))
	var rows := FocusOrder.rows(doc)
	var a := FocusOrder.clusters(rows)
	var b := FocusOrder.clusters(rows)
	assert_eq(a, b)
	var seen: Array[int] = []
	for c in a:
		seen.append_array(_ids(c))
	seen.sort()
	assert_eq(seen.size(), 6)
	for i in range(1, seen.size()):
		assert_ne(seen[i], seen[i - 1], "no shape in two clusters")


func test_start_index_is_the_cluster_holding_the_selection() -> void:
	var doc := AssetDocument.new()
	_square(doc, Vector2(0, 0), 4.0, Color.RED)
	var blue := _square(doc, Vector2(10, 0), 4.0, Color.BLUE)
	var cl := FocusOrder.clusters(FocusOrder.rows(doc), 1.0)
	var i := FocusOrder.start_index(doc, cl, [blue] as Array[int])
	assert_true((cl[i]["ids"] as Array).has(blue))
	assert_eq(FocusOrder.start_index(doc, cl, [] as Array[int]), 0)


func test_small_uses_a_share_of_the_median_area() -> void:
	var doc := AssetDocument.new()
	var big1 := _square(doc, Vector2(0, 0), 10.0, Color.RED)
	var big2 := _square(doc, Vector2(20, 0), 10.0, Color.RED)
	var big3 := _square(doc, Vector2(40, 0), 10.0, Color.RED)
	var speck := _square(doc, Vector2(60, 0), 1.0, Color.RED)
	var rows := FocusOrder.rows(doc)
	var focus: Array[int] = [big1, big2, big3, speck]
	assert_eq(FocusOrder.small(rows, focus, 0.1), [speck] as Array[int])
	assert_empty(FocusOrder.small(rows, focus, 0.0))
	assert_empty(FocusOrder.small(rows, [big1] as Array[int], 0.5), "a lone shape is never small")


func test_bbox_unions_the_chosen_rows() -> void:
	var doc := AssetDocument.new()
	var a := _square(doc, Vector2(0, 0), 2.0, Color.RED)
	var b := _square(doc, Vector2(10, 10), 2.0, Color.RED)
	var box := FocusOrder.bbox(FocusOrder.rows(doc), [a, b] as Array[int])
	assert_eq(box.position, Vector2(0, 0))
	assert_eq(box.end, Vector2(12, 12))


func test_has_shapes_ignores_layer_outline_shapes() -> void:
	var doc := AssetDocument.new()
	assert_false(FocusOrder.has_shapes(doc))
	var a := _square(doc, Vector2(0, 0), 4.0, Color.RED)
	assert_true(FocusOrder.has_shapes(doc))
	doc.faces.get_face(a).layer_outline = true
	assert_false(FocusOrder.has_shapes(doc))
	assert_eq(FocusOrder.rows(doc).size(), 0)
