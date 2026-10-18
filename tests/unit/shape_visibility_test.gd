extends "res://tests/framework/test_case.gd"
## ShapeVisibility (split out of topology_ops_test.gd).


func test_edge_visible_for_a_faceless_edge_answers_from_its_own_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	assert_true(ShapeVisibility.edge_visible(doc, eid))
	doc.layers.set_visible(base, false)
	assert_false(ShapeVisibility.edge_visible(doc, eid))


## Without line_owning_edge, a Line's chain edge (bounding no face) would fall through to the
## faceless-edge "always visible" answer above regardless of the LINE's own hidden flag -- the
## 2026-09-13 edge_visible bug, one store over. See .claude/docs/LINES.md.
func test_edge_visible_for_a_lines_chain_edge_answers_from_the_lines_own_hidden_flag() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	var lid := doc.lines.add(PackedInt32Array([v1, v2]), base)
	assert_true(ShapeVisibility.edge_visible(doc, eid))
	doc.lines.set_hidden(lid, true)
	assert_false(ShapeVisibility.edge_visible(doc, eid))


func test_edge_visible_for_a_lines_chain_edge_answers_from_the_lines_own_layer() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	doc.lines.add(PackedInt32Array([v1, v2]), base)
	doc.layers.set_visible(base, false)
	assert_false(ShapeVisibility.edge_visible(doc, eid))


func test_line_owning_edge_finds_the_chain_edge_either_direction() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var v3 := doc.vertices.add(Vector2i(4, 4))
	var e12 := doc.edges.add(v1, v2, base)
	var e32 := doc.edges.add(v3, v2, base)  # edge's own a/b reversed relative to chain walk order
	var lid := doc.lines.add(PackedInt32Array([v1, v2, v3]), base)
	assert_eq(ShapeVisibility.line_owning_edge(doc, e12), lid)
	assert_eq(ShapeVisibility.line_owning_edge(doc, e32), lid)


func test_line_owning_edge_returns_minus_one_for_an_unrelated_edge() -> void:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(4, 0))
	var eid := doc.edges.add(v1, v2, base)
	assert_eq(ShapeVisibility.line_owning_edge(doc, eid), -1)


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_hiding_the_primary_hides_every_part() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	ShapeVisibility.set_shape_hidden(doc, s["primary"], true)
	assert_true(doc.faces.get_face(s["part"]).hidden)
	assert_false(doc.faces.get_face(s["other"]).hidden)
