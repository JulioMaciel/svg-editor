extends "res://tests/framework/test_case.gd"
## LayerBorderText: the words of the Layer Border panel -- what a border wraps and why there is nothing to wrap
## yet. See .claude/docs/LAYER_BORDERS.md "The settings panel".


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


func _line(doc: AssetDocument, layer: int) -> void:
	var a := doc.vertices.add(Vector2(0, 0))
	var b := doc.vertices.add(Vector2(4, 0))
	doc.edges.add(a, b, layer)
	var lid := doc.lines.add(PackedInt32Array([a, b]), layer)
	doc.lines.get_line(lid).stroke_width = 1.0


# --- counts / scope_line ----------------------------------------------------------

func test_counts_pluralises_and_drops_what_is_absent() -> void:
	assert_eq(LayerBorderText.counts({"shapes": 14, "lines": 2, "layers": []}), "14 shapes, 2 Lines")
	assert_eq(LayerBorderText.counts({"shapes": 1, "lines": 0, "layers": []}), "1 shape")
	assert_eq(LayerBorderText.counts({"shapes": 0, "lines": 1, "layers": []}), "1 Line")
	assert_eq(LayerBorderText.counts({"shapes": 0, "lines": 0, "layers": []}), "")


func test_scope_line_names_the_art_and_its_layers() -> void:
	var scope := {"shapes": 3, "lines": 1, "layers": ["robe", "borded"] as Array[String]}
	assert_eq(LayerBorderText.scope_line(scope), "Wraps 3 shapes, 1 Line · robe, borded")


func test_scope_line_is_empty_when_there_is_nothing_to_wrap() -> void:
	assert_eq(LayerBorderText.scope_line({"shapes": 0, "lines": 0, "layers": [] as Array[String]}), "")


# --- empty_hint -------------------------------------------------------------------

func test_empty_hint_is_blank_for_a_layer_with_art() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	_rect(doc, layer, 0, 0, 2, 2)
	assert_eq(LayerBorderText.empty_hint(doc, layer, LayerBorderRecipe.new()), "")
	assert_eq(LayerBorderText.empty_hint(doc, 999, LayerBorderRecipe.new()), "")  # a layer that is gone


func test_empty_hint_for_a_plain_empty_layer_says_what_a_border_wraps() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var hint := LayerBorderText.empty_hint(doc, layer, LayerBorderRecipe.new())
	assert_contains(hint, "'%s' has no shapes or Lines yet" % doc.layers.get_layer(layer).name)
	assert_contains(hint, "sub-layers")
	assert_contains(hint, "Layers panel")


func test_empty_hint_points_a_sub_layer_at_its_parent_that_holds_the_art() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	doc.layers.get_layer(parent).name = "robe"
	var kid := doc.layers.add_sub_layer(parent, "Layer 6")
	_rect(doc, parent, 0, 0, 2, 2)
	_rect(doc, parent, 4, 0, 6, 2)
	var hint := LayerBorderText.empty_hint(doc, kid, LayerBorderRecipe.new())
	assert_contains(hint, "'Layer 6' has no shapes or Lines yet")
	assert_contains(hint, "Its parent 'robe' has 2 shapes")


func test_empty_hint_does_not_point_at_a_parent_that_is_empty_too() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	var hint := LayerBorderText.empty_hint(doc, kid, LayerBorderRecipe.new())
	assert_false(hint.contains("Its parent"))


func test_empty_hint_tells_when_the_art_is_in_sub_layers_but_sub_layers_is_off() -> void:
	var doc := _doc16()
	var parent := doc.layers.order()[0]
	var kid := doc.layers.add_sub_layer(parent, "kid")
	_rect(doc, kid, 0, 0, 2, 2)
	_line(doc, kid)
	var r := LayerBorderRecipe.new()
	r.include_sublayers = false
	var hint := LayerBorderText.empty_hint(doc, parent, r)
	assert_contains(hint, "its sub-layers have 1 shape, 1 Line")
	assert_contains(hint, "Turn on Sub-layers")


func test_empty_hint_tells_when_every_shape_is_excluded() -> void:
	var doc := _doc16()
	var layer := doc.layers.order()[0]
	var art := _rect(doc, layer, 0, 0, 2, 2)
	doc.faces.set_layer_border_excluded(art, true)
	var hint := LayerBorderText.empty_hint(doc, layer, LayerBorderRecipe.new())
	assert_contains(hint, "excluded from its border")
	assert_contains(hint, "Include all")
