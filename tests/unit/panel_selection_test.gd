extends "res://tests/framework/test_case.gd"
## PanelSelection.resolve: a Layers-panel pick selects the live Edit mode's own handles of its rows,
## while the edit focus stays mode-independent (.claude/docs/LAYERS_PANEL.md "Edit focus ≠ selection").


## Layer A: two shapes + a Line; its sub-layer S: one shape; layer B: one shape.
func _fixture() -> Dictionary:
	var doc := AssetDocument.new()
	var a := doc.layers.order()[0]
	var b := doc.layers.add("B")
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, a, Color.RED)
	var fid2 := TopologyOps.add_default_shape(doc, Vector2i(40, 8), 4, a, Color.RED)
	var v1 := doc.vertices.add(Vector2(0, 60))
	var v2 := doc.vertices.add(Vector2(8, 60))
	var line_edge := doc.edges.add(v1, v2, a)
	var line_id := doc.lines.add(PackedInt32Array([v1, v2]), a)
	var s := doc.layers.add_sub_layer(a, "S")
	var sub_fid := TopologyOps.add_default_shape(doc, Vector2i(80, 8), 4, s, Color.BLUE)
	var other_fid := TopologyOps.add_default_shape(doc, Vector2i(120, 8), 4, b, Color.GREEN)
	return {"doc": doc, "a": a, "b": b, "s": s, "fid": fid, "fid2": fid2, "sub_fid": sub_fid,
		"other_fid": other_fid, "line_id": line_id, "line_edge": line_edge, "v1": v1, "v2": v2}


func _sorted(ids: Variant) -> Array[int]:
	var out: Array[int] = []
	for id in ids:
		out.append(int(id))
	out.sort()
	return out


func _loop(doc: AssetDocument, fid: int) -> Array[int]:
	return _sorted(doc.faces.get_face(fid).loop)


func _loops(doc: AssetDocument, fids: Array[int]) -> Array[int]:
	var all: Array[int] = []
	for fid in fids:
		all.append_array(_loop(doc, fid))
	return _sorted(all)


func _edges(doc: AssetDocument, fids: Array[int]) -> Array[int]:
	var all: Array[int] = []
	for fid in fids:
		all.append_array(TopologyQueries.boundary_edge_ids(doc, fid))
	return _sorted(all)


func _resolve(f: Dictionary, row: Dictionary, mode: int) -> Dictionary:
	return PanelSelection.resolve(f["doc"], [row], mode)


# --- shape row -------------------------------------------------------------------------------

func test_vertex_mode_shape_row_selects_only_its_vertices() -> void:
	var f := _fixture()
	var r := _resolve(f, {"seed_id": f["fid"]}, EditTool.Mode.VERTEX)
	assert_eq(_sorted(r["vertices"]), _loop(f["doc"], f["fid"]))
	assert_empty(r["edges"])
	assert_empty(r["faces"])
	assert_empty(r["lines"])


func test_edge_and_curve_mode_shape_row_selects_only_its_edges() -> void:
	var f := _fixture()
	for mode in [EditTool.Mode.EDGE, EditTool.Mode.CURVE]:
		var r := _resolve(f, {"seed_id": f["fid"]}, mode)
		assert_eq(_sorted(r["edges"]), _edges(f["doc"], [f["fid"]] as Array[int]))
		assert_empty(r["vertices"])
		assert_empty(r["faces"])


func test_face_mode_shape_row_selects_only_its_face() -> void:
	var f := _fixture()
	var r := _resolve(f, {"seed_id": f["fid"]}, EditTool.Mode.FACE)
	assert_eq(_sorted(r["faces"]), [f["fid"]] as Array[int])
	assert_empty(r["vertices"])
	assert_empty(r["edges"])


func test_shape_mode_shape_row_selects_the_whole_shape() -> void:
	var f := _fixture()
	var r := _resolve(f, {"seed_id": f["fid"]}, EditTool.Mode.SHAPE)
	assert_eq(_sorted(r["vertices"]), _loop(f["doc"], f["fid"]))
	assert_eq(_sorted(r["edges"]), _edges(f["doc"], [f["fid"]] as Array[int]))
	assert_eq(_sorted(r["faces"]), [f["fid"]] as Array[int])


## Layer mode: the shape's whole layer, exactly a Layer-mode canvas click -- its sibling and the
## layer's Line edges come along, the sub-layer and the other layer do not.
func test_layer_mode_shape_row_selects_its_whole_layer() -> void:
	var f := _fixture()
	var r := _resolve(f, {"seed_id": f["fid"]}, EditTool.Mode.LAYER)
	assert_eq(_sorted(r["faces"]), _sorted([f["fid"], f["fid2"]]))
	assert_true(_sorted(r["edges"]).has(int(f["line_edge"])))
	assert_false(_sorted(r["faces"]).has(int(f["sub_fid"])))
	assert_false(_sorted(r["faces"]).has(int(f["other_fid"])))


func test_layer_mode_shape_row_on_a_sub_layer_selects_only_that_sub_layer() -> void:
	var f := _fixture()
	var r := _resolve(f, {"seed_id": f["sub_fid"]}, EditTool.Mode.LAYER)
	assert_eq(_sorted(r["faces"]), [f["sub_fid"]] as Array[int])


# --- layer row -------------------------------------------------------------------------------

func test_vertex_mode_layer_row_selects_its_and_its_sub_layers_vertices() -> void:
	var f := _fixture()
	var r := _resolve(f, {"layer_id": f["a"]}, EditTool.Mode.VERTEX)
	var want := _loops(f["doc"], [f["fid"], f["fid2"], f["sub_fid"]] as Array[int])
	want.append_array([f["v1"], f["v2"]])
	assert_eq(_sorted(r["vertices"]), _sorted(want))
	assert_empty(r["faces"])
	assert_empty(r["edges"])


func test_edge_mode_layer_row_selects_every_edge_of_its_tree() -> void:
	var f := _fixture()
	var r := _resolve(f, {"layer_id": f["a"]}, EditTool.Mode.EDGE)
	var want := _edges(f["doc"], [f["fid"], f["fid2"], f["sub_fid"]] as Array[int])
	want.append(int(f["line_edge"]))
	assert_eq(_sorted(r["edges"]), _sorted(want))
	assert_empty(r["vertices"])


func test_face_mode_layer_row_selects_its_faces_and_lines() -> void:
	var f := _fixture()
	var r := _resolve(f, {"layer_id": f["a"]}, EditTool.Mode.FACE)
	assert_eq(_sorted(r["faces"]), _sorted([f["fid"], f["fid2"], f["sub_fid"]]))
	assert_eq(_sorted(r["lines"]), [f["line_id"]] as Array[int])
	assert_empty(r["vertices"])


func test_layer_and_shape_mode_layer_row_select_its_whole_tree() -> void:
	var f := _fixture()
	for mode in [EditTool.Mode.LAYER, EditTool.Mode.SHAPE]:
		var r := _resolve(f, {"layer_id": f["a"]}, mode)
		assert_eq(_sorted(r["faces"]), _sorted([f["fid"], f["fid2"], f["sub_fid"]]))
		assert_false(_sorted(r["vertices"]).has(int(f["doc"].faces.get_face(f["other_fid"]).loop[0])))


# --- Line row --------------------------------------------------------------------------------

func test_line_row_selects_the_modes_own_part_of_the_line() -> void:
	var f := _fixture()
	var row := {"line_id": f["line_id"]}
	var rv := _resolve(f, row, EditTool.Mode.VERTEX)
	assert_eq(_sorted(rv["vertices"]), _sorted([f["v1"], f["v2"]]))
	assert_empty(rv["lines"])
	var re := _resolve(f, row, EditTool.Mode.EDGE)
	assert_eq(_sorted(re["edges"]), [f["line_edge"]] as Array[int])
	assert_empty(re["lines"])
	var rf := _resolve(f, row, EditTool.Mode.FACE)
	assert_eq(_sorted(rf["lines"]), [f["line_id"]] as Array[int])
	assert_empty(rf["vertices"])
	var rs := _resolve(f, row, EditTool.Mode.SHAPE)
	assert_eq(_sorted(rs["lines"]), [f["line_id"]] as Array[int])
	assert_eq(_sorted(rs["vertices"]), _sorted([f["v1"], f["v2"]]))
	assert_eq(_sorted(rs["edges"]), [f["line_edge"]] as Array[int])


# --- focus -----------------------------------------------------------------------------------

## Two squares on `layer` meeting at ONE shared vertex (the corner at (4,4)): `[left_face, right_face]`.
func _corner_pair(doc: AssetDocument, layer: int) -> Array[int]:
	var shared := doc.vertices.add(Vector2(4, 4))
	var left := PackedInt32Array([doc.vertices.add(Vector2(0, 0)), doc.vertices.add(Vector2(4, 0)), shared,
		doc.vertices.add(Vector2(0, 4))])
	var right := PackedInt32Array([shared, doc.vertices.add(Vector2(8, 4)), doc.vertices.add(Vector2(8, 8)),
		doc.vertices.add(Vector2(4, 8))])
	var out: Array[int] = []
	for loop in [left, right]:
		for i in loop.size():
			TopologyOps.connect_vertices(doc, loop[i], loop[(i + 1) % loop.size()], layer)
		out.append(doc.faces.add(loop, layer, Color.BROWN))
	return out


## Real bug (2026-10-02): a shape row's focus flooded through shared vertices, so a shape touching the
## picked one at a single corner kept every handle (Vertex mode) and stayed hover/click-able. The focus is
## the shape itself, in every mode.
func test_shape_row_focus_is_the_shape_not_the_cluster_it_is_linked_into() -> void:
	var doc := AssetDocument.new()
	var pair := _corner_pair(doc, doc.layers.order()[0])
	for mode in [EditTool.Mode.VERTEX, EditTool.Mode.EDGE, EditTool.Mode.CURVE, EditTool.Mode.FACE,
			EditTool.Mode.SHAPE, EditTool.Mode.LAYER]:
		var r := PanelSelection.resolve(doc, [{"seed_id": pair[0]}], mode)
		assert_eq(_sorted(r["focus"]), _loop(doc, pair[0]), "mode %d" % mode)
		r = PanelSelection.resolve(doc, [{"seed_id": pair[1]}], mode)
		assert_eq(_sorted(r["focus"]), _loop(doc, pair[1]), "mode %d" % mode)


## The shape is a compound's primary AND its parts (`shape_component`): picking the row scopes to all of them.
func test_compound_row_focus_covers_every_part() -> void:
	var f := _fixture()
	var doc: AssetDocument = f["doc"]
	doc.faces.get_face(f["fid2"]).part_of = f["fid"]
	var r := _resolve(f, {"seed_id": f["fid"]}, EditTool.Mode.VERTEX)
	assert_eq(_sorted(r["focus"]), _loops(doc, [f["fid"], f["fid2"]] as Array[int]))


func test_focus_does_not_depend_on_the_mode() -> void:
	var f := _fixture()
	var rows := [{"seed_id": f["fid"]}, {"layer_id": f["b"]}]
	var want := _sorted(PanelSelection.resolve(f["doc"], rows, EditTool.Mode.SHAPE)["focus"])
	assert_eq(want, _loops(f["doc"], [f["fid"], f["other_fid"]] as Array[int]))
	for mode in [EditTool.Mode.VERTEX, EditTool.Mode.EDGE, EditTool.Mode.FACE, EditTool.Mode.CURVE,
			EditTool.Mode.LAYER]:
		assert_eq(_sorted(PanelSelection.resolve(f["doc"], rows, mode)["focus"]), want)


func test_no_rows_resolve_to_nothing() -> void:
	var f := _fixture()
	var r := PanelSelection.resolve(f["doc"], [], EditTool.Mode.VERTEX)
	assert_empty(r["focus"])
	assert_empty(r["vertices"])
