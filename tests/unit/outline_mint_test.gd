extends "res://tests/framework/test_case.gd"
## OutlineMint: the one loop that turns a planned outline ring into shapes (a compound per gap-split piece, fresh
## vertices, deduped names). See .claude/docs/OUTLINE.md.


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


func _regions(doc: AssetDocument, layer: int) -> Array:
	return LayerBorder.plan(doc, layer, LayerBorderRecipe.new())["regions"]


func test_mint_ring_makes_one_named_shape_per_group() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var regions := _regions(doc, layer)
	assert_eq(regions.size(), 2)
	var out := OutlineMint.mint_ring(doc, layer, regions, Color.GREEN, "outline")
	assert_eq((out["primaries"] as Array).size(), 2)
	assert_eq((out["faces"] as Array).size(), 2)
	var names: Array[String] = []
	for fid: int in out["primaries"]:
		names.append(doc.faces.get_face(fid).name)
		assert_eq(doc.faces.get_face(fid).fill, Color.GREEN)
		assert_false(doc.faces.get_face(fid).layer_border, "flagging is the caller's")
	assert_eq(names, ["outline", "outline_2"] as Array[String])


func test_regions_of_one_group_become_the_parts_of_its_primary() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var first: Dictionary = _regions(doc, layer)[0]
	var second := first.duplicate()
	first["group"] = 0
	second["group"] = 0  # the same group: a gap-split piece
	var out := OutlineMint.mint_ring(doc, layer, [first, second], Color.BLUE, "outline")
	var faces: Array = out["faces"]
	assert_eq(faces.size(), 2)
	assert_eq((out["primaries"] as Array).size(), 1)
	assert_eq(doc.faces.get_face(int(faces[1])).part_of, int(faces[0]))


func test_minted_shapes_share_no_vertex_with_the_art() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	var out := OutlineMint.mint_ring(doc, layer, _regions(doc, layer), Color.RED, "outline")
	var minted := doc.faces.get_face(int((out["faces"] as Array)[0]))
	for v in minted.loop:
		assert_false(doc.faces.get_face(art).has_vertex(int(v)))


func test_a_hidden_ring_mints_hidden() -> void:
	var doc := _doc()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var out := OutlineMint.mint_ring(doc, layer, _regions(doc, layer), Color.RED, "outline", true)
	assert_true(doc.faces.get_face(int((out["faces"] as Array)[0])).hidden)
