extends "res://tests/framework/test_case.gd"
## ZOrderOps (split out of topology_ops_test.gd).


func test_reorder_shape_moves_face_within_layer() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var f1 := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var f2 := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, layer, Color.GREEN)
	var f3 := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.BLUE)
	assert_eq(doc.faces.ids_in_layer(layer), [f1, f2, f3])
	# drag f3 to before f1 -- becomes frontmost-to-backmost order f3, f1, f2
	ZOrderOps.reorder_shape(doc, layer, f3, f1, true)
	assert_eq(doc.faces.ids_in_layer(layer), [f3, f1, f2])


func test_bring_selection_to_front_carries_boundary_edges() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(0, 1))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	var e3 := doc.edges.add(v3, v1, layer)
	var fid := doc.faces.add(PackedInt32Array([v1, v2, v3]), layer, Color.RED)
	var v4 := doc.vertices.add(Vector2i(9, 9))
	var v5 := doc.vertices.add(Vector2i(10, 9))
	var e_other := doc.edges.add(v4, v5, layer)  # unrelated edge, added last -- currently frontmost
	assert_eq(doc.edges.ids_in_layer(layer), [e1, e2, e3, e_other])
	ZOrderOps.bring_selection_to_front(doc, [fid], [])
	assert_eq(doc.faces.ids_in_layer(layer), [fid])
	assert_eq(doc.edges.ids_in_layer(layer), [e_other, e1, e2, e3])  # the shape's own edges came along


func test_send_selection_backward_on_a_raw_edge() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var v3 := doc.vertices.add(Vector2i(2, 0))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	assert_eq(doc.edges.ids_in_layer(layer), [e1, e2])
	ZOrderOps.send_selection_backward(doc, [], [e2])
	assert_eq(doc.edges.ids_in_layer(layer), [e2, e1])


## A degenerate 2-vertex face's boundary_edge_ids returns its one edge twice (both directed loop
## pairs match the same edge) -- and the caller may also select that same edge directly (e.g.
## Shape mode's connected_component selects both). Bringing the selection forward must step that
## edge exactly ONE position, not two or three.
func test_reorder_selection_dedupes_edge_selected_both_ways() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(1, 0))
	var e_shape := doc.edges.add(v1, v2, layer)
	var v3 := doc.vertices.add(Vector2i(9, 9))
	var v4 := doc.vertices.add(Vector2i(10, 9))
	var e_mid := doc.edges.add(v3, v4, layer)
	var v5 := doc.vertices.add(Vector2i(19, 19))
	var v6 := doc.vertices.add(Vector2i(20, 19))
	var e_front := doc.edges.add(v5, v6, layer)
	var fid := doc.faces.add(PackedInt32Array([v1, v2]), layer, Color.RED)
	assert_eq(doc.edges.ids_in_layer(layer), [e_shape, e_mid, e_front])
	ZOrderOps.bring_selection_forward(doc, [fid], [e_shape])
	assert_eq(doc.edges.ids_in_layer(layer), [e_mid, e_shape, e_front])


func test_bring_layer_to_front_and_send_to_back() -> void:
	var doc := AssetDocument.new()
	var bottom := doc.layers.order()[0]
	var mid := doc.layers.add()
	var top := doc.layers.add()
	assert_true(ZOrderOps.bring_layer_to_front(doc, bottom))
	assert_eq(doc.layers.order(), [mid, top, bottom])
	assert_true(ZOrderOps.send_layer_to_back(doc, bottom))
	assert_eq(doc.layers.order(), [bottom, mid, top])


func test_bring_layer_forward_moves_exactly_one_step() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add()
	var c := doc.layers.add()
	assert_true(ZOrderOps.bring_layer_forward(doc, a))
	assert_eq(doc.layers.order(), [b, a, c])
	assert_true(ZOrderOps.send_layer_backward(doc, a))
	assert_eq(doc.layers.order(), [a, b, c])


func test_layer_order_op_at_the_end_reports_no_change() -> void:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add()
	assert_false(ZOrderOps.bring_layer_forward(doc, b))  # already top-most
	assert_false(ZOrderOps.send_layer_backward(doc, a))  # already bottom-most
	assert_false(ZOrderOps.bring_layer_to_front(doc, 999))  # unknown layer
	assert_eq(doc.layers.order(), [a, b])


## LayerStore.reorder is family-aware, so these ops inherit it: a top-level layer carries its
## sub-layer block along, and a sub-layer can never leave its own parent's block.
func test_layer_order_ops_keep_sub_layer_families_intact() -> void:
	var doc := AssetDocument.new()
	var parent := doc.layers.order()[0]
	var sub := doc.layers.add_sub_layer(parent, "Group")
	var other := doc.layers.add()
	assert_eq(doc.layers.order(), [parent, sub, other])
	assert_true(ZOrderOps.bring_layer_to_front(doc, parent))
	assert_eq(doc.layers.order(), [other, parent, sub])  # the family moved as one unit
	assert_false(ZOrderOps.bring_layer_forward(doc, sub))  # can't leave the family block
	assert_eq(doc.layers.order(), [other, parent, sub])


# --- merge_vertices ---------------------------------------------------------
# Previously untested. It is the one place that rewrites an existing edge's endpoints, so it is also
# the one place that can strand EdgeStore's endpoint-pair index behind find_between -- hence the
# set_endpoints routing, pinned here.


func _compound() -> Dictionary:
	var doc := AssetDocument.new()
	var base := doc.layers.order()[0]
	var primary := TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, base, Color.RED)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, base, Color.RED)
	doc.faces.get_face(part).part_of = primary
	var other := TopologyOps.add_default_shape(doc, Vector2i(40, 4), 2, base, Color.RED)
	return {"doc": doc, "base": base, "primary": primary, "part": part, "other": other}


func test_reorder_shape_brings_the_parts_along() -> void:
	var s := _compound()  # z order: primary, part, other
	var doc: AssetDocument = s["doc"]
	ZOrderOps.reorder_shape(doc, s["base"], s["primary"], s["other"], false)  # compound in front of other
	assert_eq(doc.faces.ids_in_layer(s["base"]), [s["other"], s["primary"], s["part"]])


func test_reordering_a_shape_behind_a_compound_passes_the_whole_block() -> void:
	var s := _compound()
	var doc: AssetDocument = s["doc"]
	ZOrderOps.reorder_shape(doc, s["base"], s["other"], s["primary"], true)  # other behind the compound
	assert_eq(doc.faces.ids_in_layer(s["base"]), [s["other"], s["primary"], s["part"]])
	ZOrderOps.reorder_shape(doc, s["base"], s["other"], s["primary"], false)  # ...and back in front
	assert_eq(doc.faces.ids_in_layer(s["base"]), [s["primary"], s["part"], s["other"]])


func test_reorder_shape_lands_exactly_past_a_compound_neighbour() -> void:
	var doc := AssetDocument.new()
	var layer := doc.layers.order()[0]
	var a := TopologyOps.add_default_shape(doc, Vector2i(0, 0), 4, layer, Color.RED)
	var b := TopologyOps.add_default_shape(doc, Vector2i(10, 0), 4, layer, Color.GREEN)
	var part := TopologyOps.add_default_shape(doc, Vector2i(20, 0), 4, layer, Color.GREEN)
	doc.faces.get_face(part).part_of = b  # sits in front of b -- a non-row face between rows
	ZOrderOps.reorder_shape(doc, layer, a, b, false)
	assert_eq(doc.faces.ids_in_layer(layer), [b, part, a])


# --- Layer Outline cascades (.claude/docs/LAYER_OUTLINES.md) ---------------------------
