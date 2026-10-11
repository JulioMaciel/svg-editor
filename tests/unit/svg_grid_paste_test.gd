extends "res://tests/framework/test_case.gd"
## Tests for SvgGridPaste -- Paste SVG into an OPEN grid asset: the clipboard's SVG converts at the asset's own cell size
## and lands on one layer, holes as rings, with names, the eye, the tint flag and group opacity carried.


func _tree(body: String) -> SvgTree:
	var text := '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 160 160">%s</svg>' % body
	return SvgImport.parse(text, 16)["tree"]


## A grid asset with one blue shape on its first layer.
func _grid_doc() -> AssetDocument:
	var doc := AssetDocument.new()
	doc.px_per_cell = 16
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.BLUE)
	return doc


func _paste(doc: AssetDocument, body: String) -> Dictionary:
	var plan := SvgGridPaste.plan(_tree(body), doc)
	assert_eq(plan["refusal"], "")
	return SvgGridPaste.land(doc, plan["grid"], doc.layers.order()[0])


func _bounds(doc: AssetDocument, f: FaceData) -> Rect2:
	var box := Rect2(doc.vertices.get_pos(f.loop[0]), Vector2.ZERO)
	for v in f.loop:
		box = box.expand(doc.vertices.get_pos(v))
	return box


func test_a_holed_path_lands_as_one_face_with_a_hole_ring_at_the_assets_own_scale() -> void:
	var doc := _grid_doc()
	var old := doc.faces.ids()[0]
	var old_ring := doc.faces.get_face(old).loop.duplicate()
	var ids := _paste(doc, '<path id="ring" fill="#ff0000" fill-rule="evenodd" d="M0 0H160V160H0Z M48 48V112H112V48Z"/>')
	assert_size(ids["faces"], 1)
	assert_size(doc.faces.ids(), 2)
	var f := doc.faces.get_face(int(ids["faces"][0]))
	assert_eq(f.holes.size(), 1)
	assert_eq(f.name, "ring")
	assert_eq(f.layer, doc.layers.order()[0])
	assert_eq(f.part_of, -1)
	assert_eq(f.fill, Color(1.0, 0.0, 0.0, 1.0))
	var box := _bounds(doc, f)
	assert_true(box.position.is_equal_approx(Vector2.ZERO), "authored position")
	assert_true(box.size.is_equal_approx(Vector2(10.0, 10.0)), "160 units at 16 px/cell: no frame fit")
	assert_eq(doc.faces.get_face(old).loop, old_ring)
	assert_true(doc.faces.get_face(old).holes.is_empty())


func test_the_pasted_shapes_vertices_are_fresh() -> void:
	var doc := _grid_doc()
	var before := doc.vertices.size()
	var ids := _paste(doc, '<path fill="#00ff00" d="M0 0H80V80H0Z"/>')
	assert_eq(doc.vertices.size(), before + 4)
	assert_size(ids["vertices"], 4)
	assert_size(ids["edges"], 4)


func test_group_opacity_carries_onto_the_fill_and_the_outline() -> void:
	var doc := _grid_doc()
	var ids := _paste(doc, '<g opacity="0.5"><path fill="#ff0000" stroke="#0000ff" stroke-width="16" d="M0 0H80V80H0Z"/></g>')
	var f := doc.faces.get_face(int(ids["faces"][0]))
	assert_true(is_equal_approx(f.fill.a, 0.5))
	assert_true(is_equal_approx(f.outline_color.a, 0.5))
	assert_gt(f.outline_width, 0.0)
	assert_false(f.hidden)


func test_a_hidden_group_hides_its_shapes() -> void:
	var doc := _grid_doc()
	var tree := _tree('<g opacity="0.5"><path fill="#ff0000" d="M0 0H80V80H0Z"/></g>')
	for id in tree.ids():
		var n := tree.get_node(id)
		if n.is_group() and is_equal_approx(n.opacity, 0.5):
			n.visible = false
	var plan := SvgGridPaste.plan(tree, doc)
	var ids := SvgGridPaste.land(doc, plan["grid"], doc.layers.order()[0])
	assert_true(doc.faces.get_face(int(ids["faces"][0])).hidden)


func test_names_are_made_unique_in_the_layer() -> void:
	var doc := _grid_doc()
	doc.faces.get_face(doc.faces.ids()[0]).name = "ring"
	var ids := _paste(doc, '<path id="ring" fill="#ff0000" d="M0 0H80V80H0Z"/>')
	assert_eq(doc.faces.get_face(int(ids["faces"][0])).name, "ring_2")


func test_an_open_stroke_lands_as_a_line() -> void:
	var doc := _grid_doc()
	var ids := _paste(doc, '<path id="rope" fill="none" stroke="#000000" stroke-width="16" d="M0 0L80 0"/>')
	assert_size(ids["faces"], 0)
	assert_size(ids["lines"], 1)
	assert_eq(doc.lines.get_line(int(ids["lines"][0])).name, "rope")
	assert_eq(doc.lines.get_line(int(ids["lines"][0])).layer, doc.layers.order()[0])


func test_nothing_the_grid_can_hold_is_refused() -> void:
	var doc := _grid_doc()
	var plan := SvgGridPaste.plan(_tree('<path fill="none" d="M0 0H80V80H0Z"/>'), doc)
	assert_ne(plan["refusal"], "")


func test_the_tree_is_not_mutated() -> void:
	var doc := _grid_doc()
	var tree := _tree('<path fill="#ff0000" d="M0 0H80V80H0Z"/>')
	var before := JSON.stringify(tree.to_json())
	SvgGridPaste.plan(tree, doc)
	assert_eq(JSON.stringify(tree.to_json()), before)
