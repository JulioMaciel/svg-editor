extends "res://tests/framework/test_case.gd"
## CanvasHide: what a canvas middle-click hides -- the hit plus the rest of the selection.


func _doc() -> AssetDocument:
	return AssetDocument.new()  # always has one layer


func _shape(doc: AssetDocument, at: Vector2i) -> int:
	return TopologyOps.add_default_shape(doc, at, 2, doc.layers.order()[0], Color.RED)


func _line(doc: AssetDocument, x: float) -> Dictionary:
	var layer: int = doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2(x, 0))
	var v2 := doc.vertices.add(Vector2(x + 4, 0))
	var eid := doc.edges.add(v1, v2, layer)
	return {"line": doc.lines.add(PackedInt32Array([v1, v2]), layer), "edge": eid}


func _hit(kind: int, id: int) -> Dictionary:
	return {"kind": kind, "id": id}


func test_a_face_hit_names_its_shape() -> void:
	var doc := _doc()
	var fid := _shape(doc, Vector2i(4, 4))
	var t := CanvasHide.targets(doc, SelectionModel.new(), _hit(SelectionModel.Kind.FACE, fid))
	assert_eq(t["shapes"], [fid])
	assert_empty(t["lines"])


func test_a_part_resolves_to_its_compound_primary() -> void:
	var doc := _doc()
	var primary := _shape(doc, Vector2i(4, 4))
	var part := _shape(doc, Vector2i(8, 4))
	doc.faces.get_face(part).part_of = primary
	var t := CanvasHide.targets(doc, SelectionModel.new(), _hit(SelectionModel.Kind.FACE, part))
	assert_eq(t["shapes"], [primary])


func test_the_selection_joins_the_hit_without_repeats() -> void:
	var doc := _doc()
	var a := _shape(doc, Vector2i(4, 4))
	var b := _shape(doc, Vector2i(12, 4))
	var c := _shape(doc, Vector2i(20, 4))
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, b)
	sel.add(SelectionModel.Kind.FACE, a)  # the hit is also selected
	var t := CanvasHide.targets(doc, sel, _hit(SelectionModel.Kind.FACE, a))
	assert_eq(t["shapes"], [a, b])  # the hit first, each once, c untouched
	assert_false(t["shapes"].has(c))


func test_a_miss_still_hides_the_selection() -> void:
	var doc := _doc()
	var a := _shape(doc, Vector2i(4, 4))
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, a)
	var t := CanvasHide.targets(doc, sel, _hit(Picker.NONE, -1))
	assert_eq(t["shapes"], [a])


func test_selected_vertices_and_edges_name_no_shape() -> void:
	var doc := _doc()
	var a := _shape(doc, Vector2i(4, 4))
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.VERTEX, int(doc.faces.get_face(a).loop[0]))
	sel.add(SelectionModel.Kind.EDGE, doc.edges.ids()[0])
	var t := CanvasHide.targets(doc, sel, _hit(Picker.NONE, -1))
	assert_empty(t["shapes"])
	assert_empty(t["lines"])


func test_already_hidden_shapes_and_lines_are_skipped() -> void:
	var doc := _doc()
	var a := _shape(doc, Vector2i(4, 4))
	var ln: int = _line(doc, 12.0)["line"]
	TopologyOps.set_shape_hidden(doc, a, true)
	doc.lines.set_hidden(ln, true)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, a)
	sel.add(SelectionModel.Kind.LINE, ln)
	var t := CanvasHide.targets(doc, sel, _hit(SelectionModel.Kind.FACE, a))
	assert_empty(t["shapes"])
	assert_empty(t["lines"])


func test_a_line_hit_and_a_lines_chain_edge_both_name_the_line() -> void:
	var doc := _doc()
	var made := _line(doc, 0.0)
	var by_line := CanvasHide.targets(doc, SelectionModel.new(), _hit(SelectionModel.Kind.LINE, made["line"]))
	assert_eq(by_line["lines"], [made["line"]])
	var by_edge := CanvasHide.targets(doc, SelectionModel.new(), _hit(SelectionModel.Kind.EDGE, made["edge"]))
	assert_eq(by_edge["lines"], [made["line"]])


func test_a_plain_edge_hit_names_nothing() -> void:
	var doc := _doc()
	_shape(doc, Vector2i(4, 4))
	var t := CanvasHide.targets(doc, SelectionModel.new(), _hit(SelectionModel.Kind.EDGE, doc.edges.ids()[0]))
	assert_empty(t["shapes"])
	assert_empty(t["lines"])


func test_apply_hides_shapes_with_their_border_and_lines() -> void:
	var doc := _doc()
	var a := _shape(doc, Vector2i(4, 4))
	var border := TopologyOps.add_border(doc, a)
	var ln: int = _line(doc, 12.0)["line"]
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.LINE, ln)
	var plan := CanvasHide.targets(doc, sel, _hit(SelectionModel.Kind.FACE, a))
	assert_true(CanvasHide.apply(doc, plan))
	assert_true(doc.faces.get_face(a).hidden)
	assert_true(doc.faces.get_face(border).hidden)
	assert_true(doc.lines.get_line(ln).hidden)


func test_apply_with_nothing_to_hide_reports_false() -> void:
	var doc := _doc()
	var plan := CanvasHide.targets(doc, SelectionModel.new(), _hit(Picker.NONE, -1))
	assert_false(CanvasHide.apply(doc, plan))


func test_an_svg_document_is_left_alone() -> void:
	var doc := _doc()
	doc.make_svg()
	var t := CanvasHide.targets(doc, SelectionModel.new(), _hit(SelectionModel.Kind.FACE, 1))
	assert_empty(t["shapes"])
	assert_empty(t["lines"])
