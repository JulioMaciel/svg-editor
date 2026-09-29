extends "res://tests/framework/test_case.gd"
## CompoundStroke: which faces of a compound shape are stroked together, and at which anchor. See
## .claude/docs/STROKES.md and .claude/docs/COMPOUND_SHAPES.md.


func _rect(doc: AssetDocument, x0: float, y0: float, x1: float, y1: float) -> int:
	var layer: int = doc.layers.order()[0]
	var ids := PackedInt32Array()
	for p in [Vector2(x0, y0), Vector2(x1, y0), Vector2(x1, y1), Vector2(x0, y1)]:
		ids.append(doc.vertices.add(p))
	for i in 4:
		doc.edges.add(ids[i], ids[(i + 1) % 4], layer)
	return doc.faces.add(ids, layer, Color.RED)


func _stroke(doc: AssetDocument, fid: int, width: float = 0.5, color: Color = Color.BLACK) -> void:
	doc.faces.set_stroke(fid, width, color, FaceData.StrokeAlign.CENTER, FaceData.StrokeJoin.MITER)


## A 10x10 square as two halves of one compound, both stroked alike.
func _split_square() -> Dictionary:
	var doc := AssetDocument.new()
	var a := _rect(doc, 0, 0, 5, 10)
	var b := _rect(doc, 5, 0, 10, 10)
	doc.faces.get_face(b).part_of = a
	_stroke(doc, a)
	_stroke(doc, b)
	return {"doc": doc, "a": a, "b": b}


func test_a_document_without_compounds_plans_nothing() -> void:
	var doc := AssetDocument.new()
	_stroke(doc, _rect(doc, 0, 0, 4, 4))
	var plan := CompoundStroke.plan(doc)
	assert_empty(plan["anchor_of"])
	assert_empty(plan["members"])


func test_members_sharing_one_stroke_are_grouped_at_the_frontmost() -> void:
	var s := _split_square()
	var plan := CompoundStroke.plan(s["doc"])
	var b: int = s["b"]
	assert_eq(int(plan["anchor_of"][s["a"]]), b)  # b was added last -- the front of the layer
	assert_eq(int(plan["anchor_of"][b]), b)
	assert_eq(plan["members"][b], [s["a"], b])


func test_the_anchor_follows_paint_order() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	doc.faces.place_behind(s["b"], s["a"])  # now a is in front
	var plan := CompoundStroke.plan(doc)
	assert_eq(int(plan["anchor_of"][s["b"]]), s["a"])
	assert_eq(plan["members"][s["a"]], [s["b"], s["a"]])


func test_a_member_with_a_different_stroke_strokes_itself() -> void:
	var s := _split_square()
	_stroke(s["doc"], s["b"], 0.5, Color.WHITE)
	var plan := CompoundStroke.plan(s["doc"])
	assert_empty(plan["anchor_of"])


func test_a_hidden_or_strokeless_member_is_left_out() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var c := _rect(doc, 10, 0, 15, 10)
	doc.faces.get_face(c).part_of = s["a"]  # a third piece, no stroke
	var plan := CompoundStroke.plan(doc)
	assert_false((plan["anchor_of"] as Dictionary).has(c))
	doc.faces.get_face(s["b"]).hidden = true
	assert_empty(CompoundStroke.plan(doc)["anchor_of"])


func test_an_svg_document_plans_nothing() -> void:
	var doc := AssetDocument.new()
	doc.make_svg()
	assert_empty(CompoundStroke.plan(doc)["anchor_of"])


## group_members groups ONE compound's members (back to front) the way plan() does -- anchor = the
## frontmost -- and, asked to, counts hidden members too (a Layers grid thumbnail shows the shape as
## it looks visible).
func test_group_members_groups_one_unit_and_can_include_hidden() -> void:
	var s := _split_square()
	var doc: AssetDocument = s["doc"]
	var ordered: Array[int] = [s["a"], s["b"]]
	var grouped := CompoundStroke.group_members(doc, ordered, false)
	assert_eq((grouped["anchor_of"] as Dictionary).get(s["a"], -1), s["b"])
	assert_eq(grouped["members"][s["b"]], [s["a"], s["b"]])
	doc.faces.get_face(s["b"]).hidden = true
	assert_empty(CompoundStroke.group_members(doc, ordered, false)["anchor_of"])
	assert_eq((CompoundStroke.group_members(doc, ordered, true)["anchor_of"] as Dictionary).size(), 2)
