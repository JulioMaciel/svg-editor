extends "res://tests/framework/test_case.gd"
## LayerBorderGhost: a Layer Border plan as the arrays the canvas draws at the back of the layer -- one
## filled outline per planned region, outermost ring first, the layer's current border as what it replaces.
## See .claude/docs/LAYER_BORDERS.md "The settings panel".


func _doc16() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	return doc


func _rect(doc: AssetDocument, layer: int, x0: float, y0: float, x1: float, y1: float) -> int:
	var corners: Array[Vector2] = [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]
	var ids := PackedInt32Array()
	for c in corners:
		ids.append(doc.vertices.add(c))
	for i in ids.size():
		doc.edges.add(ids[i], ids[(i + 1) % ids.size()], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _two_rings() -> LayerBorderRecipe:
	var r := LayerBorderRecipe.new()
	r.rings[0].width_px = 1.0
	r.rings[0].color = Color.RED
	r.rings.append(LayerBorderRecipe.Ring.new(2.0, Color.BLUE))
	return r


func test_every_planned_region_becomes_a_filled_outline() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	_rect(doc, layer, 10, 0, 12, 2)
	var g := LayerBorderGhost.build(doc, layer, LayerBorder.plan(doc, layer))
	assert_eq((g["rings"] as Array).size(), 2)
	assert_eq((g["indices"] as Array).size(), 2)
	assert_eq((g["colors"] as PackedColorArray).size(), 2)
	for i in 2:
		var idx: PackedInt32Array = g["indices"][i]
		assert_gt(idx.size(), 0)
		assert_eq(idx.size() % 3, 0)  # triangles
		assert_gt((g["rings"][i] as PackedVector2Array).size(), 2)


func test_the_outermost_ring_comes_first_like_apply_stacks_them() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	var g := LayerBorderGhost.build(doc, layer, LayerBorder.plan(doc, layer, _two_rings()))
	var colors: PackedColorArray = g["colors"]
	assert_eq(colors.size(), 2)
	assert_eq(colors[0], Color.BLUE)  # ring 1, the back one
	assert_eq(colors[1], Color.RED)  # ring 0, in front of it
	var back := RegionBool.bbox(g["rings"][0])
	var front := RegionBool.bbox(g["rings"][1])
	assert_true(back.encloses(front))


func test_the_layers_current_border_is_what_the_ghost_replaces() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	assert_empty(LayerBorderGhost.build(doc, layer, LayerBorder.plan(doc, layer))["hidden"])
	LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))
	var current := LayerBorder.border_faces(doc, layer)
	assert_eq(Array(LayerBorderGhost.build(doc, layer, LayerBorder.plan(doc, layer))["hidden"]), Array(current))


func test_a_ring_whose_current_shapes_are_hidden_gets_no_ghost() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer, _two_rings()))
	for fid in LayerBorder.border_faces(doc, layer, 1):
		doc.faces.set_hidden(fid, true)
	var g := LayerBorderGhost.build(doc, layer, LayerBorder.plan(doc, layer))
	var colors: PackedColorArray = g["colors"]
	assert_eq(colors.size(), 1)  # apply keeps ring 1 hidden, so the preview does not show it
	assert_eq(colors[0], Color.RED)


func test_a_refused_plan_builds_nothing_and_hides_nothing() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var g := LayerBorderGhost.build(doc, layer, LayerBorder.plan(doc, layer))  # no art at all
	assert_empty(g["rings"])
	assert_empty(g["hidden"])


func test_a_selection_plan_replaces_no_border_shape_and_hides_nothing() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var a := _rect(doc, layer, 0, 0, 2, 2)
	LayerBorder.apply(doc, layer, LayerBorder.plan(doc, layer))  # the layer has a border of its own
	var plan := OutlineSilhouette.plan(doc, OutlineSource.of_faces(doc, [a] as Array[int]), LayerBorderRecipe.new())
	var g := LayerBorderGhost.build(doc, layer, plan)
	assert_eq((g["rings"] as Array).size(), 1)
	assert_empty(g["hidden"], "an outline of a selection stands in for no existing shape")
