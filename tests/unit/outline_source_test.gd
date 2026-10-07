extends "res://tests/framework/test_case.gd"
## OutlineSource: what a generated outline wraps -- a layer family or an explicit set of faces/Lines, held back to
## front with the backmost as the anchor. See .claude/docs/OUTLINE.md.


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


func _line(doc: AssetDocument, layer: int) -> int:
	var a := doc.vertices.add(Vector2(0, 8))
	var b := doc.vertices.add(Vector2(6, 8))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.get_line(lid).outline_width = 0.5
	return lid


func test_a_layer_source_is_the_layer() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var s := OutlineSource.of_layer(layer)
	assert_true(s.is_layer())
	assert_eq(s.host_layer(doc), layer)
	assert_eq(s.anchor, -1)


func test_faces_come_back_to_front_with_the_backmost_as_the_anchor() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var b := _rect(doc, layer, 3, 0, 5, 2)
	var c := _rect(doc, layer, 6, 0, 8, 2)
	var s := OutlineSource.of_faces(doc, [c, a, b] as Array[int])
	assert_eq(s.face_ids, [a, b, c] as Array[int])
	assert_eq(s.anchor, a)
	doc.faces.send_to_back(c)
	assert_eq(OutlineSource.of_faces(doc, [a, b, c] as Array[int]).anchor, c, "paint order, not id order")


func test_ordering_follows_layer_order_before_z() -> void:
	var doc := _doc()
	var low := doc.layers.order()[0]
	var high := doc.layers.add("top")
	var on_high := _rect(doc, high, 0, 0, 2, 2)
	var on_low := _rect(doc, low, 3, 0, 5, 2)
	var s := OutlineSource.of_faces(doc, [on_high, on_low] as Array[int])
	assert_eq(s.face_ids, [on_low, on_high] as Array[int])
	assert_eq(s.host_layer(doc), low, "the backmost face's layer hosts the outline")


func test_hidden_degenerate_and_outline_faces_are_not_art() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var shown := _rect(doc, layer, 0, 0, 2, 2)
	var hidden := _rect(doc, layer, 3, 0, 5, 2)
	doc.faces.get_face(hidden).hidden = true
	var outline := _rect(doc, layer, 6, 0, 8, 2)
	doc.faces.get_face(outline).layer_outline = true
	var s := OutlineSource.of_faces(doc, [shown, hidden, outline, 4242] as Array[int])
	assert_eq(s.face_ids, [shown] as Array[int])


## The per-shape exclusion of the Layer Outline is for a layer's automatic scope; an explicit selection ignores it.
func test_an_explicit_selection_ignores_the_layer_outline_exclusion() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_layer_outline_excluded(fid, true)
	assert_eq(OutlineSource.of_faces(doc, [fid] as Array[int]).face_ids, [fid] as Array[int])


func test_whole_shapes_widens_a_part_to_its_compound() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var primary := _rect(doc, layer, 0, 0, 2, 2)
	var part := _rect(doc, layer, 2, 0, 4, 2)
	doc.faces.get_face(part).part_of = primary
	var other := _rect(doc, layer, 10, 0, 12, 2)
	var narrow := OutlineSource.of_faces(doc, [part] as Array[int])
	assert_eq(narrow.face_ids, [part] as Array[int])
	var wide := OutlineSource.of_faces(doc, [part] as Array[int], [] as Array[int], true)
	assert_eq(wide.face_ids.size(), 2)
	assert_true(wide.face_ids.has(primary) and wide.face_ids.has(part))
	assert_false(wide.face_ids.has(other))


func test_lines_are_kept_only_when_they_paint() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var fid := _rect(doc, layer, 0, 0, 2, 2)
	var painted := _line(doc, layer)
	var bare := _line(doc, layer)
	doc.lines.get_line(bare).outline_width = 0.0
	var s := OutlineSource.of_faces(doc, [fid] as Array[int], [painted, bare, 999] as Array[int])
	assert_eq(s.line_ids, [painted] as Array[int])


func test_a_lines_only_source_hosts_on_the_lines_layer() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var lid := _line(doc, layer)
	var s := OutlineSource.of_faces(doc, [] as Array[int], [lid] as Array[int])
	assert_eq(s.anchor, -1)
	assert_eq(s.host_layer(doc), layer)
	assert_eq(s.refusal(doc), "")


func test_refusals() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	assert_eq(OutlineSource.of_faces(doc, [] as Array[int]).refusal(doc), "Nothing to outline")
	assert_eq(OutlineSource.of_layer(layer).refusal(doc), LayerOutline.refusal(doc, layer), "a layer source defers to the Layer Outline")
	var fid := _rect(doc, layer, 0, 0, 2, 2)
	assert_eq(OutlineSource.of_faces(doc, [fid] as Array[int]).refusal(doc), "")
	doc.layers.get_layer(layer).instance_root = 7
	assert_eq(OutlineSource.of_faces(doc, [fid] as Array[int]).refusal(doc), "Instance layers are read-only")
	var svg := AssetDocument.new()
	svg.make_svg()
	assert_eq(OutlineSource.of_faces(svg, [] as Array[int]).refusal(svg), "Outline needs a grid asset")


func test_collect_scope_and_stats_for_a_face_set() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var b := _rect(doc, layer, 3, 0, 5, 2)
	_rect(doc, layer, 9, 0, 11, 2)  # not selected
	var lid := _line(doc, layer)
	var s := OutlineSource.of_faces(doc, [a, b] as Array[int], [lid] as Array[int])
	var rcp := OutlineRecipe.new()
	var scope := s.scope(doc, rcp)
	assert_eq(scope["shapes"], 2)
	assert_eq(scope["lines"], 1)
	assert_eq(scope["layers"], [doc.layers.get_layer(layer).name] as Array[String])
	var regions := s.collect(doc, rcp, 0.01)
	assert_eq(regions.size(), 3, "two faces and the Line's band")
	var size := s.stats(doc, rcp, 0.01)
	assert_eq(size.x, 3)
	assert_gt(size.y, 8)
	rcp.include_lines = false
	assert_eq(s.collect(doc, rcp, 0.01).size(), 2)
	assert_eq(s.scope(doc, rcp)["lines"], 0)


func test_equals() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	var b := _rect(doc, layer, 3, 0, 5, 2)
	assert_true(OutlineSource.of_layer(layer).equals(OutlineSource.of_layer(layer)))
	assert_false(OutlineSource.of_layer(layer).equals(OutlineSource.of_faces(doc, [a] as Array[int])))
	assert_true(OutlineSource.of_faces(doc, [a, b] as Array[int]).equals(OutlineSource.of_faces(doc, [b, a] as Array[int])))
	assert_false(OutlineSource.of_faces(doc, [a] as Array[int]).equals(OutlineSource.of_faces(doc, [a, b] as Array[int])))
