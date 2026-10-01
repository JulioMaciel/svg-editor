extends "res://tests/framework/test_case.gd"
## VisibilitySolo: what a Ctrl+click on a Layers-panel eye changes -- the clicked rows (and their
## multi-select) stay visible, everything else hides at the highest level that does it.


func _doc() -> AssetDocument:
	return AssetDocument.new()  # always has one layer


func _shape(doc: AssetDocument, layer: int, x: int, y: int = 4) -> int:
	return TopologyOps.add_default_shape(doc, Vector2i(x, y), 2, layer, Color.RED)


func _line(doc: AssetDocument, layer: int, x: float) -> int:
	var v1 := doc.vertices.add(Vector2(x, 0))
	var v2 := doc.vertices.add(Vector2(x + 4, 0))
	doc.edges.add(v1, v2, layer)
	return doc.lines.add(PackedInt32Array([v1, v2]), layer)


## Plans AND applies a solo of `layers` / `shapes` / `lines`; returns the plan.
func _solo(doc: AssetDocument, layers: Array, shapes: Array, lines: Array = []) -> Dictionary:
	var changes := VisibilitySolo.plan(doc, {"layers": layers, "shapes": shapes, "lines": lines})
	VisibilitySolo.apply(doc, changes)
	return changes


func _hidden(doc: AssetDocument, fid: int) -> bool:
	return doc.faces.get_face(fid).hidden


func test_a_shapes_siblings_hide_and_it_stays_visible() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	var c := _shape(doc, layer, 20)
	var changes := _solo(doc, [], [a])
	assert_eq(changes["shapes_hide"], [b, c])
	assert_empty(changes["shapes_show"])
	assert_false(_hidden(doc, a))
	assert_true(_hidden(doc, b))
	assert_true(_hidden(doc, c))
	assert_true(doc.layers.get_layer(layer).visible)  # its own layer is the one thing that must stay


func test_a_hidden_target_is_shown() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	TopologyOps.set_shape_hidden(doc, a, true)
	var changes := _solo(doc, [], [a])
	assert_eq(changes["shapes_show"], [a])
	assert_eq(changes["shapes_hide"], [b])
	assert_false(_hidden(doc, a))
	assert_true(_hidden(doc, b))


func test_other_layers_hide_as_layers_and_their_shapes_keep_their_own_flags() -> void:
	var doc := _doc()
	var a_layer: int = doc.layers.order()[0]
	var b_layer := doc.layers.add("B")
	var a := _shape(doc, a_layer, 4)
	var b1 := _shape(doc, b_layer, 12)
	var b2 := _shape(doc, b_layer, 20)
	var changes := _solo(doc, [], [a])
	assert_eq(changes["layers_hide"], [b_layer])
	assert_empty(changes["shapes_hide"])  # the layer takes them off the canvas, no flag of theirs moves
	assert_false(doc.layers.get_layer(b_layer).visible)
	assert_false(_hidden(doc, b1))
	assert_false(_hidden(doc, b2))
	doc.layers.set_visible(b_layer, true)  # one click on the layer's eye restores it as it was
	assert_true(TopologyOps.face_visible(doc, b1))
	assert_true(TopologyOps.face_visible(doc, b2))


func test_the_targets_own_layer_is_forced_visible() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	doc.layers.set_visible(layer, false)
	var changes := _solo(doc, [], [a])
	assert_eq(changes["layers_show"], [layer])
	assert_true(TopologyOps.face_visible(doc, a))


func test_a_multi_selection_all_stays_visible() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	var c := _shape(doc, layer, 20)
	var changes := _solo(doc, [], [a, b])
	assert_eq(changes["shapes_hide"], [c])
	assert_false(_hidden(doc, a))
	assert_false(_hidden(doc, b))
	assert_true(_hidden(doc, c))


func test_a_layer_target_keeps_its_own_contents_as_they_were() -> void:
	var doc := _doc()
	var a_layer: int = doc.layers.order()[0]
	var b_layer := doc.layers.add("B")
	var a1 := _shape(doc, a_layer, 4)
	var a2 := _shape(doc, a_layer, 12)
	var b := _shape(doc, b_layer, 20)
	TopologyOps.set_shape_hidden(doc, a1, true)
	var changes := _solo(doc, [a_layer], [])
	assert_eq(changes["layers_hide"], [b_layer])
	assert_empty(changes["shapes_hide"])
	assert_empty(changes["shapes_show"])
	assert_true(_hidden(doc, a1))  # a layer's eye is the layer's own flag, as a plain click treats it
	assert_false(_hidden(doc, a2))
	assert_false(_hidden(doc, b))


func test_a_hidden_layer_target_is_shown() -> void:
	var doc := _doc()
	var a_layer: int = doc.layers.order()[0]
	var b_layer := doc.layers.add("B")
	doc.layers.set_visible(a_layer, false)
	var changes := _solo(doc, [a_layer], [])
	assert_eq(changes["layers_show"], [a_layer])
	assert_eq(changes["layers_hide"], [b_layer])


func test_a_sub_layer_target_keeps_its_parent_visible_and_hides_what_surrounds_it() -> void:
	var doc := _doc()
	var parent: int = doc.layers.order()[0]
	var s1 := doc.layers.add_sub_layer(parent, "S1")
	var s2 := doc.layers.add_sub_layer(parent, "S2")
	var other := doc.layers.add("Other")
	var direct := _shape(doc, parent, 4)
	var in_s1 := _shape(doc, s1, 12)
	var in_s2 := _shape(doc, s2, 20)
	var changes := _solo(doc, [s1], [])
	assert_true(doc.layers.get_layer(parent).visible)  # the target can only draw while its parent does
	assert_true(doc.layers.get_layer(s1).visible)
	assert_false(doc.layers.get_layer(s2).visible)
	assert_false(doc.layers.get_layer(other).visible)
	assert_true(_hidden(doc, direct))  # a shape sitting directly on the parent is "everything else"
	assert_false(_hidden(doc, in_s1))
	assert_false(_hidden(doc, in_s2))  # its sub-layer hides it, no flag of its own moves
	assert_true(TopologyOps.face_visible(doc, in_s1))
	assert_eq(changes["layers_hide"], [s2, other])


func test_a_shape_in_a_sub_layer_hides_the_sibling_sub_layer_and_the_other_shapes_around_it() -> void:
	var doc := _doc()
	var parent: int = doc.layers.order()[0]
	var s1 := doc.layers.add_sub_layer(parent, "S1")
	var s2 := doc.layers.add_sub_layer(parent, "S2")
	var keep := _shape(doc, s1, 4)
	var sibling := _shape(doc, s1, 12)
	var in_s2 := _shape(doc, s2, 20)
	var direct := _shape(doc, parent, 28)
	_solo(doc, [], [keep])
	assert_true(TopologyOps.face_visible(doc, keep))
	assert_false(TopologyOps.face_visible(doc, sibling))
	assert_false(TopologyOps.face_visible(doc, in_s2))
	assert_false(TopologyOps.face_visible(doc, direct))
	assert_false(doc.layers.get_layer(s2).visible)


func test_a_sub_layer_of_a_layer_that_hides_is_left_alone() -> void:
	var doc := _doc()
	var a_layer: int = doc.layers.order()[0]
	var x := doc.layers.add("X")
	var xs := doc.layers.add_sub_layer(x, "Xs")
	var a := _shape(doc, a_layer, 4)
	var changes := _solo(doc, [], [a])
	assert_eq(changes["layers_hide"], [x])  # Xs rides on X: its own flag is what a restore brings back
	assert_true(doc.layers.get_layer(xs).visible)


func test_a_shapes_border_follows_it() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	var a_border := TopologyOps.add_border(doc, a)
	var b_border := TopologyOps.add_border(doc, b)
	var changes := _solo(doc, [], [a])
	assert_eq(changes["shapes_hide"], [b])  # a Border is never listed -- the cascade takes it
	assert_false(_hidden(doc, a))
	assert_false(_hidden(doc, a_border))
	assert_true(_hidden(doc, b))
	assert_true(_hidden(doc, b_border))


func test_a_target_border_survives_its_parents_hide() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var parent := _shape(doc, layer, 4)
	var border := TopologyOps.add_border(doc, parent)
	var changes := _solo(doc, [], [border])
	assert_eq(changes["shapes_hide"], [parent])
	assert_true(_hidden(doc, parent))
	assert_false(_hidden(doc, border))  # shown again AFTER the parent's cascade hid it


func test_a_stray_visible_border_of_a_hidden_shape_is_hidden_too() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	var b_border := TopologyOps.add_border(doc, b)
	TopologyOps.set_shape_hidden(doc, b, true)
	doc.faces.set_hidden(b_border, false)  # the Border's own eye was toggled back on
	var changes := _solo(doc, [], [a])
	assert_eq(changes["shapes_hide"], [b])
	assert_true(_hidden(doc, b_border))


func test_a_compound_part_resolves_to_its_primary() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var primary := _shape(doc, layer, 4)
	var part := _shape(doc, layer, 8)
	var other := _shape(doc, layer, 20)
	doc.faces.get_face(part).part_of = primary
	TopologyOps.set_shape_hidden(doc, primary, true)
	var changes := _solo(doc, [], [part])
	assert_eq(changes["shapes_show"], [primary])
	assert_eq(changes["shapes_hide"], [other])
	assert_false(_hidden(doc, primary))
	assert_false(_hidden(doc, part))  # the cascade brings the whole compound back
	assert_true(_hidden(doc, other))


func test_lines_hide_and_show_like_shapes() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var l1 := _line(doc, layer, 12.0)
	var l2 := _line(doc, layer, 20.0)
	var changes := _solo(doc, [], [], [l1])
	assert_eq(changes["lines_hide"], [l2])
	assert_eq(changes["shapes_hide"], [a])
	assert_false(doc.lines.get_line(l1).hidden)
	assert_true(doc.lines.get_line(l2).hidden)
	assert_true(_hidden(doc, a))
	doc.lines.set_hidden(l1, true)
	var again := _solo(doc, [], [], [l1])
	assert_eq(again["lines_show"], [l1])
	assert_false(doc.lines.get_line(l1).hidden)


func test_a_shape_and_a_line_kept_together() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	var l1 := _line(doc, layer, 20.0)
	var l2 := _line(doc, layer, 28.0)
	_solo(doc, [], [a], [l1])
	assert_false(_hidden(doc, a))
	assert_false(doc.lines.get_line(l1).hidden)
	assert_true(_hidden(doc, b))
	assert_true(doc.lines.get_line(l2).hidden)


func test_a_solo_that_is_already_in_place_plans_nothing() -> void:
	var doc := _doc()
	var a_layer: int = doc.layers.order()[0]
	var b_layer := doc.layers.add("B")
	var a := _shape(doc, a_layer, 4)
	_shape(doc, a_layer, 12)
	_shape(doc, b_layer, 20)
	_line(doc, a_layer, 28.0)
	_solo(doc, [], [a])
	var again := VisibilitySolo.plan(doc, {"layers": [], "shapes": [a], "lines": []})
	assert_true(VisibilitySolo.is_empty(again))


func test_targets_naming_nothing_alive_plan_nothing() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	assert_true(VisibilitySolo.is_empty(VisibilitySolo.plan(doc, {"layers": [99], "shapes": [999], "lines": [42]})))
	assert_true(VisibilitySolo.is_empty(VisibilitySolo.plan(doc, {})))  # never hide a whole document on a stale click
	assert_false(_hidden(doc, a))


func test_an_svg_document_is_left_alone() -> void:
	var doc := _doc()
	doc.make_svg()
	assert_true(VisibilitySolo.is_empty(VisibilitySolo.plan(doc, {"layers": [doc.layers.order()[0]]})))


func test_a_target_listed_twice_is_one_target() -> void:
	var doc := _doc()
	var layer: int = doc.layers.order()[0]
	var a := _shape(doc, layer, 4)
	var b := _shape(doc, layer, 12)
	var changes := _solo(doc, [], [a, a])
	assert_eq(changes["shapes_hide"], [b])
