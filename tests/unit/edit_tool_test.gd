extends "res://tests/framework/node_test_case.gd"
## EditTool: vertex drag moves the point; pressing an edge inserts a vertex + drags it as one undo;
## right-click dissolves a vertex. Uses a mounted CanvasView (the test seam positions the cursor so
## mode-aware picking works headlessly).


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
	var doc := AssetDocument.new()
	doc.canvas_cells = 32
	var sel := SelectionModel.new()
	canvas.set_document(doc)
	canvas.set_selection(sel)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = sel
	ctx.canvas = canvas
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	ctx.color = Color.RED
	ctx.width = 2
	var edit := EditTool.new(ctx)
	edit.set_mode(EditTool.Mode.VERTEX)
	return {"canvas": canvas, "doc": doc, "sel": sel, "ctx": ctx, "edit": edit}


func test_drag_vertex_moves_it() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var corner := Vector2i(4, 4)  # loop[0] of the square
	var v0 := int(doc.faces.get_face(fid).loop[0])
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_pressed(corner, false)
	edit.on_dragged(Vector2i(10, 10))
	edit.on_released(Vector2i(10, 10))
	assert_eq(doc.vertices.get_pos(v0), Vector2i(10, 10))


func test_edge_press_inserts_and_drags_one_undo() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var v_before := doc.vertices.size()
	var e_before := doc.edges.size()
	var mid := Vector2i(8, 4)  # on the top edge (4,4)-(12,4), away from corners
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_pressed(mid, false)
	assert_eq(doc.vertices.size(), v_before + 1)   # new vertex
	assert_eq(doc.edges.size(), e_before + 1)       # split edge: -1 +2
	edit.on_dragged(Vector2i(8, 1))
	edit.on_released(Vector2i(8, 1))
	var snap := ctx.history.undo(doc.snapshot())
	doc.from_json(snap)
	assert_eq(doc.vertices.size(), v_before)         # one undo reverts insert + move
	assert_eq(doc.edges.size(), e_before)


func test_vertex_mode_edge_hover_previews_insert_point() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var mid := Vector2i(8, 4)  # on the top edge, away from corners
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_true(canvas.has_insert_preview())          # edge under cursor -> ghost shown
	assert_eq(canvas.insert_preview_cell(), mid)        # at the cell a press would insert
	# Hovering a corner vertex (not an edge) drops the preview.
	var corner := Vector2i(4, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_hover(corner)
	assert_false(canvas.has_insert_preview())
	# Pressing clears it too (the ghost shouldn't linger during the drag).
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_true(canvas.has_insert_preview())
	edit.on_pressed(mid, false)
	assert_false(canvas.has_insert_preview())


func test_edge_mode_hover_has_no_insert_preview() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_false(canvas.has_insert_preview())  # Edge mode selects the whole edge, no insertion


func _add_square_edges(doc: AssetDocument, layer: int) -> void:
	# A closed square of edges with NO face (corners 4,4 .. 12,12), for the bucket-fill tests.
	var v0 := doc.vertices.add(Vector2i(4, 4))
	var v1 := doc.vertices.add(Vector2i(12, 4))
	var v2 := doc.vertices.add(Vector2i(12, 12))
	var v3 := doc.vertices.add(Vector2i(4, 12))
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	doc.edges.add(v1, v2, layer, Color.BLACK, 1)
	doc.edges.add(v2, v3, layer, Color.BLACK, 1)
	doc.edges.add(v3, v0, layer, Color.BLACK, 1)


func test_face_mode_click_fills_enclosed_loop() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.FACE)
	_add_square_edges(doc, doc.layers.order()[0])
	assert_eq(doc.faces.size(), 0)
	var inside := Vector2i(8, 8)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(inside))
	# A plain click (press + release on the same cell) inside the loop fills it and selects the face.
	edit.on_pressed(inside, false)
	edit.on_released(inside)
	assert_eq(doc.faces.size(), 1)
	assert_size(sel.of_kind(SelectionModel.Kind.FACE), 1)


func test_face_mode_hover_previews_fill() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.FACE)
	_add_square_edges(doc, doc.layers.order()[0])
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_hover(Vector2i(8, 8))
	assert_true(canvas.has_fill_preview())          # inside an enclosed loop -> ghost shown
	# Outside the loop -> no preview.
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_hover(Vector2i(20, 20))
	assert_false(canvas.has_fill_preview())


func test_edge_mode_box_selects_only_edges() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)        # empty space -> box-select
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 4)     # all four edges boxed
	assert_empty(sel.of_kind(SelectionModel.Kind.VERTEX))      # mode-aware: vertices excluded
	assert_empty(sel.of_kind(SelectionModel.Kind.FACE))        # and faces excluded


func test_vertex_mode_box_selects_only_vertices() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	# mode is VERTEX by default
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_size(sel.of_kind(SelectionModel.Kind.VERTEX), 4)
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))
	assert_empty(sel.of_kind(SelectionModel.Kind.FACE))


func test_edge_mode_box_select_skips_locked_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED, Color.BLACK, 2)
	doc.layers.set_locked(layer, true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))   # locked layer's edges are not boxable


func test_edge_mode_right_click_inserts_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var v_before := doc.vertices.size()
	var e_before := doc.edges.size()
	var mid := Vector2i(8, 4)  # on the top edge (4,4)-(12,4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_secondary(mid)
	assert_eq(doc.vertices.size(), v_before + 1)              # vertex inserted
	assert_eq(doc.edges.size(), e_before + 1)                  # edge split: -1 +2
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 2)      # the two halves selected


func test_right_click_dissolves_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED, Color.BLACK, 2)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_pressed(mid, false)
	edit.on_released(mid)
	assert_eq(doc.faces.get_face(fid).loop.size(), 5)
	edit.on_secondary(mid)  # inserted vertex still under cursor
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)
