extends "res://tests/framework/test_case.gd"
## CompositeBuilder: merges several DocumentCanvases into one — vertex/edge/face/layer ids are
## remapped so same-numbered ids across sources never collide, layers append bottom-to-top in the
## caller's list order (baked equip combos z-order correctly), gradient faces are cloned
## independently per merged copy, a canvas_cells/px_per_cell mismatch merges anyway (no crash), and
## an empty input list still satisfies "a canvas always has >= 1 layer".


func _one_vertex_canvas(p: Vector2i, layer_name: String) -> DocumentCanvas:
	var c := DocumentCanvas.new()
	c.layers.clear()
	c.layers.add(layer_name)
	c.vertices.add(p)  # both sources use vertex id 1 (VertexStore._next_id starts at 1)
	return c


func test_merges_vertex_ids_without_collision() -> void:
	var a := _one_vertex_canvas(Vector2i(1, 1), "A")
	var b := _one_vertex_canvas(Vector2i(2, 2), "B")
	var out := CompositeBuilder.build([a, b])
	assert_eq(out.vertices.size(), 2)
	var positions: Array[Vector2i] = []
	for vid in out.vertices.ids():
		positions.append(out.vertices.get_pos(vid))
	assert_has(positions, Vector2i(1, 1))
	assert_has(positions, Vector2i(2, 2))


func test_layers_appended_bottom_to_top_in_caller_order() -> void:
	var base := _one_vertex_canvas(Vector2i(0, 0), "base")
	var sword := _one_vertex_canvas(Vector2i(1, 0), "sword")
	var helmet := _one_vertex_canvas(Vector2i(2, 0), "helmet")
	var out := CompositeBuilder.build([base, sword, helmet])
	var names: Array[String] = []
	for lid in out.layers.order():
		names.append(out.layers.get_layer(lid).name)
	assert_eq(names, ["base", "sword", "helmet"])


func test_gradient_face_cloned_independently() -> void:
	var a := DocumentCanvas.new()
	a.layers.clear()
	a.layers.add("A")
	var v1 := a.vertices.add(Vector2i(0, 0))
	var v2 := a.vertices.add(Vector2i(4, 0))
	var v3 := a.vertices.add(Vector2i(4, 4))
	var fid := a.faces.add(PackedInt32Array([v1, v2, v3]), a.layers.order()[0], Color.WHITE)
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))
	a.faces.set_gradient(fid, fg)
	var out := CompositeBuilder.build([a])
	var merged_face := out.faces.get_face(out.faces.ids()[0])
	merged_face.gradient.p0 = Vector2(9, 9)
	assert_ne(a.faces.get_face(fid).gradient.p0, Vector2(9, 9))


func test_mismatched_canvas_cells_merges_without_crashing() -> void:
	var a := _one_vertex_canvas(Vector2i(0, 0), "A")
	a.canvas_cells = 16
	var b := _one_vertex_canvas(Vector2i(1, 1), "B")
	b.canvas_cells = 32
	var out := CompositeBuilder.build([a, b])
	assert_eq(out.canvas_cells, 16)  # takes the first entry's size
	assert_eq(out.vertices.size(), 2)


func test_empty_input_returns_canvas_with_one_seeded_layer() -> void:
	var out := CompositeBuilder.build([])
	assert_eq(out.layers.count(), 1)
	assert_eq(out.vertices.size(), 0)
