extends "res://tests/framework/test_case.gd"
## CompoundOutline: which faces of a compound shape are outlined together, and at which anchor. See
## .claude/docs/SHAPE_OUTLINES.md and .claude/docs/COMPOUND_SHAPES.md.


func _rect(doc: AssetDocument, x0: float, y0: float, x1: float, y1: float) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _outline(doc: AssetDocument, fid: int, width: float = 0.5, color: Color = Color.BLACK) -> void:
	doc.faces.set_outline(fid, width, color, FaceData.OutlineAlign.CENTER, FaceData.OutlineJoin.MITER)


## A 10x10 square as two halves of one compound, both outlined alike.
func _split_square() -> Dictionary:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	doc.faces.get_face(b).part_of = a
	_outline(doc, a)
	_outline(doc, b)
	return {"doc": doc, "a": a, "b": b}


func test_a_document_without_compounds_plans_nothing() -> void:
	var doc := AssetDocument.new()
	_outline(doc, _rect(doc, 0, 0, 4, 4))
	var plan := CompoundOutline.plan(doc)
	assert_empty(plan["anchor_of"])
	assert_empty(plan["members"])


func test_members_sharing_one_outline_are_grouped_at_the_frontmost() -> void:
	var s := _split_square()
	var plan := CompoundOutline.plan(s["doc"])
	var b: int = s["b"]
	assert_eq(int(plan["anchor_of"][s["a"]]), b)  # b was added last -- the front of the layer
	assert_eq(int(plan["anchor_of"][b]), b)
	assert_eq(plan["members"][b], [s["a"], b])


func test_the_anchor_follows_paint_order() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	doc.faces.place_behind(s["b"], s["a"])  # now a is in front
	var plan := CompoundOutline.plan(doc)
	assert_eq(int(plan["anchor_of"][s["b"]]), s["a"])
	assert_eq(plan["members"][s["a"]], [s["b"], s["a"]])


func test_a_member_with_a_different_outline_outlines_itself() -> void:
	var s := _split_square()
	_outline(s["doc"], s["b"], 0.5, Color.WHITE)
	var plan := CompoundOutline.plan(s["doc"])
	assert_empty(plan["anchor_of"])


func test_a_hidden_or_unoutlined_member_is_left_out() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var c := _rect(doc, 10, 0, 15, 10)
	doc.faces.get_face(c).part_of = s["a"]  # a third piece, no outline
	var plan := CompoundOutline.plan(doc)
	assert_false((plan["anchor_of"] as Dictionary).has(c))
	doc.faces.get_face(s["b"]).hidden = true
	assert_empty(CompoundOutline.plan(doc)["anchor_of"])


func test_an_svg_document_plans_nothing() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_empty(CompoundOutline.plan(doc)["anchor_of"])


## group_members groups ONE compound's members (back to front) the way plan() does -- anchor = the
## frontmost -- and, asked to, counts hidden members too (a Layers grid thumbnail shows the shape as
## it looks visible).
func test_group_members_groups_one_unit_and_can_include_hidden() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var ordered: Array[int] = [s["a"], s["b"]]
	var grouped := CompoundOutline.group_members(doc, ordered, false)
	assert_eq((grouped["anchor_of"] as Dictionary).get(s["a"], -1), s["b"])
	assert_eq(grouped["members"][s["b"]], [s["a"], s["b"]])
	doc.faces.get_face(s["b"]).hidden = true
	assert_empty(CompoundOutline.group_members(doc, ordered, false)["anchor_of"])
	assert_eq((CompoundOutline.group_members(doc, ordered, true)["anchor_of"] as Dictionary).size(), 2)
