extends "res://tests/framework/test_case.gd"
## SameColorSelect: the pure rule behind the Same Color button -- solid paint only, visible shapes only, exact
## colour, whole compound shapes, nothing already selected.


func _doc() -> AssetDocument:
	return AssetDocument.new()


func _square(doc: AssetDocument, x: float, color: Color) -> int:
	var layer: int = doc.layers.order()[0]
	var loop := PackedInt32Array()
	for p in [Vector2(x, 0), Vector2(x + 2, 0), Vector2(x + 2, 2), Vector2(x, 2)]:
		loop.append(doc.vertices.add(p))
	return doc.faces.add(loop, layer, color)


func _ids(list: Array) -> Array[int]:
	var out: Array[int] = []
	for id in list:
		out.append(int(id))
	return out


func test_is_solid_rejects_gradient_texture_and_vertex_color() -> void:
	var doc := _doc()
	var plain := _square(doc, 0, Color.RED)
	var grad := _square(doc, 3, Color.RED)
	doc.faces.get_face(grad).gradient = FaceGradient.new()
	var tex := _square(doc, 6, Color.RED)
	doc.faces.get_face(tex).pattern_recipe = 0
	var vc := _square(doc, 9, Color.RED)
	doc.vertices.set_color(int(doc.faces.get_face(vc).loop[0]), Color.BLUE)
	assert_true(SameColorSelect.is_solid(doc, doc.faces.get_face(plain)))
	assert_false(SameColorSelect.is_solid(doc, doc.faces.get_face(grad)))
	assert_false(SameColorSelect.is_solid(doc, doc.faces.get_face(tex)))
	assert_false(SameColorSelect.is_solid(doc, doc.faces.get_face(vc)))


func test_refusal_needs_a_solid_selected_face() -> void:
	var doc := _doc()
	var solid := _square(doc, 0, Color.RED)
	var grad := _square(doc, 3, Color.RED)
	doc.faces.get_face(grad).gradient = FaceGradient.new()
	assert_false(SameColorSelect.refusal(doc, _ids([])).is_empty())
	assert_false(SameColorSelect.refusal(doc, _ids([grad])).is_empty())
	assert_true(SameColorSelect.refusal(doc, _ids([solid])).is_empty())
	assert_true(SameColorSelect.refusal(doc, _ids([grad, solid])).is_empty())


func test_plan_adds_the_other_shapes_of_the_same_color() -> void:
	var doc := _doc()
	var a := _square(doc, 0, Color.RED)
	var b := _square(doc, 3, Color.RED)
	var c := _square(doc, 6, Color.BLUE)
	var d := _square(doc, 9, Color.RED)
	var p := SameColorSelect.plan(doc, _ids([a]))
	assert_eq(p["refusal"], "")
	assert_eq(p["shapes"], _ids([b, d]))
	assert_false((p["shapes"] as Array).has(c))


func test_plan_unions_the_colors_of_every_selected_shape() -> void:
	var doc := _doc()
	var a := _square(doc, 0, Color.RED)
	var b := _square(doc, 3, Color.BLUE)
	var c := _square(doc, 6, Color.RED)
	var d := _square(doc, 9, Color.BLUE)
	var e := _square(doc, 12, Color.GREEN)
	var p := SameColorSelect.plan(doc, _ids([a, b]))
	assert_eq(p["shapes"], _ids([c, d]))
	assert_false((p["shapes"] as Array).has(e))


func test_plan_skips_non_solid_hidden_and_hidden_layer_shapes() -> void:
	var doc := _doc()
	var a := _square(doc, 0, Color.RED)
	var grad := _square(doc, 3, Color.RED)
	doc.faces.get_face(grad).gradient = FaceGradient.new()
	var hidden := _square(doc, 6, Color.RED)
	doc.faces.get_face(hidden).hidden = true
	var other_layer := doc.layers.add()
	var off := _square(doc, 9, Color.RED)
	doc.faces.get_face(off).layer = other_layer
	doc.layers.set_visible(other_layer, false)
	var ok := _square(doc, 12, Color.RED)
	var p := SameColorSelect.plan(doc, _ids([a]))
	assert_eq(p["shapes"], _ids([ok]))


func test_plan_ignores_a_gradient_seed_but_keeps_the_solid_one() -> void:
	var doc := _doc()
	var grad := _square(doc, 0, Color.RED)
	doc.faces.get_face(grad).gradient = FaceGradient.new()
	var blue := _square(doc, 3, Color.BLUE)
	var red := _square(doc, 6, Color.RED)
	var blue2 := _square(doc, 9, Color.BLUE)
	var p := SameColorSelect.plan(doc, _ids([grad, blue]))
	assert_eq(p["shapes"], _ids([blue2]))
	assert_false((p["shapes"] as Array).has(red))


func test_plan_is_empty_when_nothing_else_shares_the_color() -> void:
	var doc := _doc()
	var a := _square(doc, 0, Color.RED)
	_square(doc, 3, Color.BLUE)
	var p := SameColorSelect.plan(doc, _ids([a]))
	assert_eq(p["refusal"], "")
	assert_empty(p["shapes"])


func test_plan_refuses_a_selection_with_no_solid_face() -> void:
	var doc := _doc()
	var grad := _square(doc, 0, Color.RED)
	doc.faces.get_face(grad).gradient = FaceGradient.new()
	_square(doc, 3, Color.RED)
	var p := SameColorSelect.plan(doc, _ids([grad]))
	assert_false(String(p["refusal"]).is_empty())
	assert_empty(p["shapes"])


func test_plan_names_a_compound_by_its_primary_and_skips_a_selected_one() -> void:
	var doc := _doc()
	var a := _square(doc, 0, Color.RED)
	var primary := _square(doc, 3, Color.RED)
	var part := _square(doc, 5, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var p := SameColorSelect.plan(doc, _ids([a]))
	assert_eq(p["shapes"], _ids([primary]))
	# The whole compound is already selected: only the lone shape is new, the compound is not re-added.
	var q := SameColorSelect.plan(doc, _ids([primary, part]))
	assert_eq(q["shapes"], _ids([a]))
