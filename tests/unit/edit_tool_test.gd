extends "res://tests/framework/node_test_case.gd"
## EditTool: vertex drag moves the point; pressing an edge inserts a vertex + drags it as one undo;
## right-click dissolves a vertex. Uses a mounted CanvasView (the test seam positions the cursor so
## mode-aware picking works headlessly).


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
	canvas.set_pref_decimal_grid(false)  # tests assume whole-cell snapping unless they opt in via set_modifier_override_for_test
	var doc := AssetDocument.new()
	doc.tile_period = 32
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
	var edit := EditTool.new(ctx)
	edit.set_mode(EditTool.Mode.VERTEX)
	return {"canvas": canvas, "doc": doc, "sel": sel, "ctx": ctx, "edit": edit}


func test_drag_vertex_moves_it() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var corner := Vector2i(4, 4)  # loop[0] of the square
	var v0 := int(doc.faces.get_face(fid).loop[0])
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_pressed(corner, false)
	edit.on_dragged(Vector2i(10, 10))
	edit.on_released(Vector2i(10, 10))
	assert_eq(doc.vertices.get_pos(v0), Vector2(10, 10))


## Two pieces of one compound meeting along the cut x = 12 (each with its own vertices, as a split
## holed region is minted): A = [8,12] x [8,12], B = [12,16] x [8,12]. Returns [a, b].
func _cut_compound(doc: AssetDocument, compound: bool = true) -> Array[int]:
	var layer: int = doc.layers.order()[0]
	var fids: Array[int] = []
	for x0: float in [8.0, 12.0]:
		var loop := PackedInt32Array()
		for p: Vector2 in [Vector2(x0, 8), Vector2(x0 + 4, 8), Vector2(x0 + 4, 12), Vector2(x0, 12)]:
			loop.append(doc.vertices.add(p))
		for i in 4:
			doc.edges.add(loop[i], loop[(i + 1) % 4], layer)
		fids.append(doc.faces.add(loop, layer, Color.RED))
	if compound:
		doc.faces.get_face(fids[1]).part_of = fids[0]
	return fids


func _vertices_at(doc: AssetDocument, p: Vector2) -> Array[int]:
	var out: Array[int] = []
	for vid in doc.vertices.ids():
		if doc.vertices.get_pos(vid) == p:
			out.append(vid)
	return out


## Dragging a vertex on a compound's cut line drags its twin on the other piece too -- the pieces stay
## joined instead of opening a crack.
func test_dragging_a_cut_vertex_drags_its_twin() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	_cut_compound(doc)
	assert_eq(_vertices_at(doc, Vector2(12, 12)).size(), 2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 12)))
	edit.on_pressed(Vector2i(12, 12), false)
	edit.on_dragged(Vector2i(13, 13))
	edit.on_released(Vector2i(13, 13))
	assert_eq(_vertices_at(doc, Vector2(13, 13)).size(), 2, "both copies moved")
	assert_empty(_vertices_at(doc, Vector2(12, 12)))


## Two separate shapes that merely meet (a Split's halves) are NOT twinned: only the picked corner moves.
func test_dragging_a_corner_shared_by_position_with_another_shape_moves_it_alone() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	_cut_compound(doc, false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 12)))
	edit.on_pressed(Vector2i(12, 12), false)
	edit.on_dragged(Vector2i(13, 13))
	edit.on_released(Vector2i(13, 13))
	assert_eq(_vertices_at(doc, Vector2(13, 13)).size(), 1)
	assert_eq(_vertices_at(doc, Vector2(12, 12)).size(), 1)


## Face mode moving ONE piece detaches it: its neighbour's cut vertices stay put.
func test_face_mode_moving_one_piece_leaves_its_neighbour() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fids := _cut_compound(doc)
	edit.set_mode(EditTool.Mode.FACE)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(10, 10)))
	edit.on_pressed(Vector2i(10, 10), false)
	edit.on_dragged(Vector2i(10, 11))
	edit.on_released(Vector2i(10, 11))
	for v in doc.faces.get_face(fids[1]).loop:
		assert_true(doc.vertices.get_pos(int(v)).y <= 12.0, "the other piece did not move")


## Vertex mode, pressing a cut edge: the vertex is inserted on BOTH pieces' sides and the two drag as
## one, so the cut stays exactly shared.
func test_inserting_on_a_cut_edge_splits_both_pieces_and_drags_both() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fids := _cut_compound(doc)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 10)))
	edit.on_pressed(Vector2i(12, 10), false)
	edit.on_dragged(Vector2i(13, 10))
	edit.on_released(Vector2i(13, 10))
	assert_eq(doc.faces.get_face(fids[0]).loop.size(), 5)
	assert_eq(doc.faces.get_face(fids[1]).loop.size(), 5)
	assert_eq(_vertices_at(doc, Vector2(13, 10)).size(), 2)


## Real bug (DEVLOG 2026-08-11 (7)): _select_target's "already selected, keep it intact" shortcut
## used to check only the ONE picked primitive, not the whole clicked shape. Two shapes sharing a
## vertex, with only shape A narrowly selected (as a Layers-panel row selection now leaves it) --
## pressing on the shared vertex is actually shape B under the cursor, but the old check saw the
## shared vertex was already selected (as part of A) and kept the stale A-only selection, so
## dragging moved just that one shared vertex while the rest of B stayed put -- stretching B into a
## spike. Must reflood to the full A+B connected component instead.
func test_shape_mode_click_on_shared_vertex_reselects_whole_touching_shape() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var sel: SelectionModel = s["sel"]
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var shared := doc.vertices.find_at(Vector2(12, 12))
	var vb1 := doc.vertices.add(Vector2(20, 12))
	var vb2 := doc.vertices.add(Vector2(16, 20))
	TopologyOps.connect_vertices(doc, shared, vb1, layer)
	TopologyOps.connect_vertices(doc, vb1, vb2, layer)
	TopologyOps.connect_vertices(doc, vb2, shared, layer)
	doc.faces.add(PackedInt32Array([shared, vb1, vb2]), layer, Color.BLUE)

	edit.set_mode(EditTool.Mode.SHAPE)
	# Narrow prior selection of shape A only -- e.g. the Layers panel selecting just that row.
	var comp_a := TopologyQueries.shape_component(doc, fid_a)
	for v in comp_a["vertices"]:
		sel.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp_a["edges"]:
		sel.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp_a["faces"]:
		sel.add(SelectionModel.Kind.FACE, int(f))

	# Click-drag on the shared vertex -- shape B is what's actually under the cursor.
	var cell := Vector2i(doc.vertices.get_pos(shared))
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(cell))
	edit.on_pressed(cell, false)
	edit.on_dragged(cell + Vector2i(4, 0))
	edit.on_released(cell + Vector2i(4, 0))

	# Shape B must move as a rigid whole -- vb1/vb2 shift by the same delta as the shared vertex.
	assert_eq(doc.vertices.get_pos(vb1), Vector2(24, 12))
	assert_eq(doc.vertices.get_pos(vb2), Vector2(20, 20))


func test_dragging_whole_gradient_face_moves_its_axis_with_it() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var sel: SelectionModel = s["sel"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var f := doc.faces.get_face(fid)
	f.gradient = FaceGradient.new()
	f.gradient.p0 = Vector2(4, 8)
	f.gradient.p1 = Vector2(12, 8)
	edit.set_mode(EditTool.Mode.SHAPE)
	sel.select_only(SelectionModel.Kind.FACE, fid)
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	edit.on_dragged(Vector2i(10, 9))
	edit.on_released(Vector2i(10, 9))
	assert_eq(f.gradient.p0, Vector2(6, 9))
	assert_eq(f.gradient.p1, Vector2(14, 9))


func test_dragging_single_vertex_of_gradient_face_leaves_axis_in_place() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var f := doc.faces.get_face(fid)
	f.gradient = FaceGradient.new()
	f.gradient.p0 = Vector2(4, 8)
	f.gradient.p1 = Vector2(12, 8)
	var corner := Vector2i(4, 4)  # loop[0] of the square, not the whole shape
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_pressed(corner, false)
	edit.on_dragged(Vector2i(2, 2))
	edit.on_released(Vector2i(2, 2))
	assert_eq(f.gradient.p0, Vector2(4, 8))
	assert_eq(f.gradient.p1, Vector2(12, 8))


func test_edge_press_inserts_and_drags_one_undo() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var v_before := doc.vertices.size()
	var e_before := doc.edges.size()
	var mid := Vector2i(8, 4)  # on the top edge (4,4)-(12,4), away from corners
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_pressed(mid, false)
	assert_eq(doc.vertices.size(), v_before + 1)   # new vertex
	assert_eq(doc.edges.size(), e_before + 1)       # split edge: -1 +2
	edit.on_dragged(Vector2i(8, 1))
	edit.on_released(Vector2i(8, 1))
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.vertices.size(), v_before)         # one undo reverts insert + move
	assert_eq(doc.edges.size(), e_before)


func test_vertex_mode_edge_hover_previews_insert_point() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)  # on the top edge, away from corners
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_true(canvas.previews.has_insert())          # edge under cursor -> ghost shown
	assert_eq(canvas.previews.insert_pos, Vector2(mid))  # at the cell a press would insert
	# Hovering a corner vertex (not an edge) drops the preview.
	var corner := Vector2i(4, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_hover(corner)
	assert_false(canvas.previews.has_insert())
	# Pressing clears it too (the ghost shouldn't linger during the drag).
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_true(canvas.previews.has_insert())
	edit.on_pressed(mid, false)
	assert_false(canvas.previews.has_insert())


func test_modifier_held_hover_previews_fractional_insert_point() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_modifier_override_for_test(true)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.34, 4.0)))  # along the top edge, off-grid
	edit.on_hover(Vector2i(8, 4))
	assert_true(canvas.previews.has_insert())
	assert_eq(canvas.previews.insert_pos, Vector2(8.3, 4.0))


func test_modifier_held_press_inserts_vertex_at_fractional_position() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var sel: SelectionModel = s["sel"]
	edit.set_modifier_override_for_test(true)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.34, 4.0)))
	edit.on_pressed(Vector2i(8, 4), false)
	var new_v: int = sel.of_kind(SelectionModel.Kind.VERTEX)[0]
	assert_eq(doc.vertices.get_pos(new_v), Vector2(8.3, 4.0))


func test_edge_mode_hover_has_no_insert_preview() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_false(canvas.previews.has_insert())  # Edge mode selects the whole edge, no insertion


## --- Layers-panel-driven edit scope (CanvasEditScope.set_edit_focus) --------------------------------

## Regression for the bug where dragging one of a focused shape's own vertices made every other
## handle on that same shape disappear (a non-empty selection used to override the focused-shape
## scope outright instead of adding to it) -- see DEVLOG 2026-08-02 (5).
func test_dragging_one_vertex_of_focused_shape_keeps_siblings_in_scope() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var verts: Array[int] = []
	for v in comp["vertices"]:
		verts.append(int(v))
	canvas.scope.set_edit_focus(verts)  # as if the shape's row was just left-clicked in the Layers panel
	var corner := Vector2i(4, 4)  # loop[0]
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_pressed(corner, false)  # grabs and selects just this one vertex
	edit.on_dragged(Vector2i(10, 10))
	edit.on_released(Vector2i(10, 10))
	for v in verts:
		assert_true(canvas.scope.is_in_edit_scope(SelectionModel.Kind.VERTEX, v))  # every sibling still in scope


## Regression: a vertex freshly inserted (edge split) on a focused shape's own edge used to fall
## right back out of scope the moment the transient selection that briefly covered it cleared --
## `scope.focus` is a snapshot from before the insert, so it never knew about the new id.
## Looked like "the split happened but no new vertex was created" (its handle vanished, unpickable)
## even though the topology was correct all along.
func test_inserted_vertex_on_focused_shape_stays_in_scope_after_deselect() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var sel: SelectionModel = s["sel"]
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	canvas.scope.set_edit_focus(_layer_vertices(doc, fid))  # as if the shape's row was clicked in the Layers panel
	var mid := Vector2i(8, 4)  # on the top edge
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_pressed(mid, false)
	edit.on_released(mid)
	var v: int = sel.of_kind(SelectionModel.Kind.VERTEX)[0]
	sel.clear()  # any action that drops the transient selection (click elsewhere, etc.)
	assert_true(canvas.scope.is_in_edit_scope(SelectionModel.Kind.VERTEX, v))


func _layer_vertices(doc: AssetDocument, fid: int) -> Array[int]:
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	var verts: Array[int] = []
	for v in comp["vertices"]:
		verts.append(int(v))
	return verts


func test_edit_focus_blocks_vertex_mode_insert_preview_on_other_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, layer_a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_b, Color.RED)
	canvas.scope.set_edit_focus(_layer_vertices(doc, fid_a))  # focus is elsewhere
	var mid := Vector2i(8, 4)  # on layer_b's top edge
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_false(canvas.previews.has_insert())  # out-of-scope edge -- no ghost vertex


func test_edit_focus_allows_vertex_mode_insert_preview_on_focused_shape() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	canvas.scope.set_edit_focus(_layer_vertices(doc, fid))
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_true(canvas.previews.has_insert())


func test_edit_focus_blocks_press_selecting_edge_on_other_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(30, 30), 4, layer_a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_b, Color.RED)
	canvas.scope.set_edit_focus(_layer_vertices(doc, fid_a))
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_pressed(mid, false)
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))  # out of scope -- reads as empty space


func test_focused_shape_scope_restricts_press_to_that_shape_only() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 16), 4, layer, Color.RED)
	canvas.scope.set_edit_focus(_layer_vertices(doc, fid_a))  # focus shape A only, same layer as shape B
	var mid_b := Vector2i(20, 12)  # shape B's top edge midpoint
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid_b))
	edit.on_pressed(mid_b, false)
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))  # shape B sits outside the focused shape


## Regression: a focused shape's vertex sitting near/inside another (unfocused) shape used to lose
## the pick outright -- Picker.nearest_vertex has no scope awareness, so it just returned whichever
## vertex was geometrically closer, and _pick() only ever REJECTED an out-of-scope result rather than
## preferring an in-scope one. That made the focused vertex's own handle undraggable (a press there
## fell through to Picker.NONE -> box-select) whenever an unfocused shape's vertex happened to sit
## closer to the click. Layers-panel focus is supposed to win priority over occluding/nearby
## geometry -- see EditTool._pick().
func test_focused_shape_vertex_wins_pick_over_closer_unfocused_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	# Shape B's (unfocused) vertex sits exactly at the press point -- the geometrically closer pick.
	var vb := doc.vertices.add(Vector2(4.0, 4.0))
	# Shape A's (focused) vertex sits slightly off the press point, but still within pick tolerance.
	var va := doc.vertices.add(Vector2(4.2, 4.0))
	canvas.scope.set_edit_focus([va])
	canvas.set_cursor_for_test(_screen_for(Vector2(4.0, 4.0)))
	edit.on_pressed(Vector2i(4, 4), false)
	assert_true(sel.has(SelectionModel.Kind.VERTEX, va))
	assert_false(sel.has(SelectionModel.Kind.VERTEX, vb))


func test_box_select_skips_entities_outside_edit_focus() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, layer_b, Color.RED)
	canvas.scope.set_edit_focus(_layer_vertices(doc, fid_a))
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(40, 40)))
	edit.on_dragged(Vector2i(40, 40))
	edit.on_released(Vector2i(40, 40))
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 4)  # only layer_a's 4 edges -- layer_b excluded


func _add_square_edges(doc: AssetDocument, layer: int) -> void:
	# A closed square of edges with NO face (corners 4,4 .. 12,12), for the bucket-fill tests.
	var v0 := doc.vertices.add(Vector2i(4, 4))
	var v1 := doc.vertices.add(Vector2i(12, 4))
	var v2 := doc.vertices.add(Vector2i(12, 12))
	var v3 := doc.vertices.add(Vector2i(4, 12))
	doc.edges.add(v0, v1, layer)
	doc.edges.add(v1, v2, layer)
	doc.edges.add(v2, v3, layer)
	doc.edges.add(v3, v0, layer)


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


## Shape mode's plain click selects/drags the whole connected component (see _select_target) --
## hovering must preview that same whole shape, not just whichever single edge the picker's
## vertex>edge>face priority happened to land on (real bug: hovering a shape's edge/curve handle in
## Shape mode only highlighted that one edge, not the shape).
func test_shape_mode_hover_previews_whole_component_not_just_picked_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, fid)
	# Hover the top edge's midpoint (8,4) -- picker priority would pick just this edge.
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))
	edit.on_hover(Vector2i(8, 4))
	for e in comp["edges"]:
		assert_true(canvas.highlights.preview_e.has(int(e)))
	assert_true(canvas.highlights.preview_f.has(fid))
	# Plain single-element hover must be cleared -- the preview set is the only hover state now.
	assert_eq(canvas.highlights.hover_kind, Picker.NONE)


func test_face_mode_hover_previews_fill() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.FACE)
	_add_square_edges(doc, doc.layers.order()[0])
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_hover(Vector2i(8, 8))
	assert_true(canvas.previews.has_fill())          # inside an enclosed loop -> ghost shown
	# Outside the loop -> no preview.
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_hover(Vector2i(20, 20))
	assert_false(canvas.previews.has_fill())


## ensure_selected is the public wrapper the shell's right-click arrange menu uses -- in Face mode
## it behaves like a plain click (select_only, just this face).
func test_ensure_selected_in_face_mode_selects_only_the_face() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.FACE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	edit.ensure_selected(SelectionModel.Kind.FACE, fid)
	assert_eq(sel.of_kind(SelectionModel.Kind.FACE), [fid])
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))


## In Shape mode, ensure_selected expands to the whole connected component (vertices + edges +
## face), same as a plain click there -- so the arrange menu operates on the whole shape.
func test_ensure_selected_in_shape_mode_expands_to_connected_component() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.SHAPE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	edit.ensure_selected(SelectionModel.Kind.FACE, fid)
	assert_eq(sel.of_kind(SelectionModel.Kind.FACE), [fid])
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 4)
	assert_size(sel.of_kind(SelectionModel.Kind.VERTEX), 4)


## Pressing empty space clears the real selection AND emits ctx.deselected_empty_click so
## editor_shell can also drop the Layers panel's own persistent selection (see CLAUDE.md
## "left clicking canvas where there is nothing ... deselect any layer or shape on the layers panel").
func test_press_empty_space_emits_deselected_empty_click() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	sel.select_only(SelectionModel.Kind.FACE, fid)
	var fires: Array = []
	ctx.deselected_empty_click.connect(func() -> void: fires.append(true))
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)  # far from the shape -> empty space
	edit.on_released(Vector2i(0, 0))
	assert_true(sel.is_empty())
	assert_size(fires, 1)


## An additive (shift) click on empty space leaves the selection untouched, so it must not fire
## the deselect signal either -- there's nothing for the Layers panel to drop.
func test_press_empty_space_additive_does_not_emit_deselected() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	sel.select_only(SelectionModel.Kind.FACE, fid)
	var fires: Array = []
	ctx.deselected_empty_click.connect(func() -> void: fires.append(true))
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), true)  # shift+click empty space
	edit.on_released(Vector2i(0, 0))
	assert_empty(fires)


func test_edge_mode_box_selects_only_edges() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)        # empty space -> box-select
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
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
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_size(sel.of_kind(SelectionModel.Kind.VERTEX), 4)
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))
	assert_empty(sel.of_kind(SelectionModel.Kind.FACE))


## The box spans the live fractional cursor, not the rounded cell: two vertices inside one cell can
## be told apart, and the drawn box tracks the cursor between whole cells.
func test_vertex_mode_box_uses_free_cursor_position() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var near := doc.vertices.add(Vector2(4.3, 4.3))
	var far := doc.vertices.add(Vector2(4.8, 4.8))
	TopologyOps.connect_vertices(doc, near, far, layer)
	canvas.set_cursor_world_for_test(Vector2(2.2, 2.2))
	edit.on_pressed(Vector2i(2, 2), false)
	canvas.set_cursor_world_for_test(Vector2(4.5, 4.5))
	edit.on_dragged(Vector2i(5, 5))
	assert_true(canvas.guides.box_a.distance_to(Vector2(2.2, 2.2)) < 0.001)
	assert_true(canvas.guides.box_b.distance_to(Vector2(4.5, 4.5)) < 0.001)
	edit.on_released(Vector2i(5, 5))
	assert_true(sel.has(SelectionModel.Kind.VERTEX, near))
	assert_false(sel.has(SelectionModel.Kind.VERTEX, far))


func test_edge_mode_box_select_skips_locked_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	doc.layers.set_locked(layer, true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))   # locked layer's edges are not boxable


## Real bug (the user's `maga4_copy_grid`): a shape's FACE sits on a hidden layer while its own
## boundary edges were left behind on a visible one (Face-mode "Move to Layer" moved only the
## selected faces). The art is invisible -- CanvasView draws fills by the FACE's layer -- but every
## per-primitive visibility check said "visible" for those stray edges, so the shape stayed
## hoverable, clickable and box-selectable, and its vertices then lit its Layers-panel row up as
## selected (LayersPanel._shape_selected treats one selected loop vertex as "this shape is
## selected"). An edge that bounds only invisible faces is not visually present and must not be
## reachable -- see ShapeVisibility.edge_visible.
func _hidden_layer_with_stray_visible_edges(doc: AssetDocument) -> int:
	# Builds exactly that state: shape authored on the visible layer, then ONLY its face moved to a
	# hidden one, leaving its boundary edges on the visible layer. Returns the seed face id.
	var visible_layer := doc.layers.order()[0]
	var hood := doc.layers.add()
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, visible_layer, Color.RED)
	doc.faces.set_layer(fid, hood)
	doc.layers.set_visible(hood, false)
	return fid


func test_shape_mode_cannot_click_shape_whose_face_layer_is_hidden_but_edges_are_not() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	_hidden_layer_with_stray_visible_edges(doc)
	# Click right on the shape's top edge (8,4) -- the stray still-on-a-visible-layer boundary edge.
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))
	edit.on_pressed(Vector2i(8, 4), false)
	edit.on_released(Vector2i(8, 4))
	assert_true(sel.is_empty())


func test_shape_mode_cannot_box_select_shape_whose_face_layer_is_hidden_but_edges_are_not() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	_hidden_layer_with_stray_visible_edges(doc)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_true(sel.is_empty())


func test_shape_mode_hover_ignores_shape_whose_face_layer_is_hidden_but_edges_are_not() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	_hidden_layer_with_stray_visible_edges(doc)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))
	edit.on_hover(Vector2i(8, 4))
	assert_empty(canvas.highlights.preview_e)
	assert_empty(canvas.highlights.preview_f)


## Real bug: box-select boxed a shape hidden via the Layers panel's own eye toggle -- only
## VERTEX mode checked `CanvasEditScope.vertex_visible`, EDGE/FACE/SHAPE modes never checked
## `.hidden` at all. Box select must only pick up on-canvas-visible geometry, same as a click.
func test_edge_mode_box_select_skips_hidden_edges() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	for eid in TopologyQueries.boundary_edge_ids(doc, fid):
		doc.edges.set_hidden(eid, true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))   # hidden shape's edges are not boxable


func test_face_mode_box_select_skips_hidden_faces() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.FACE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	doc.faces.set_hidden(fid, true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_empty(sel.of_kind(SelectionModel.Kind.FACE))   # hidden face is not boxable


func test_shape_mode_box_select_skips_hidden_shapes() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	ShapeVisibility.set_shape_hidden(doc, fid, true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_true(sel.is_empty())   # hidden shape is not boxable


## Shape's own eye is ON, but its (sub-)layer's parent eye is OFF -- LayerStore.is_visible already
## cascades up the parent chain, so a shape on a visible sub-layer whose parent is hidden must be
## just as unboxable as a directly-hidden shape.
func test_shape_mode_box_select_skips_shape_whose_parent_layer_is_hidden() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, child, Color.RED)
	doc.layers.set_visible(parent, false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_true(sel.is_empty())   # child layer's shape inherits the hidden parent, not boxable


func test_edge_mode_box_select_skips_shape_whose_parent_layer_is_hidden() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, child, Color.RED)
	doc.layers.set_visible(parent, false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_empty(sel.of_kind(SelectionModel.Kind.EDGE))


func test_vertex_mode_box_select_skips_shape_whose_parent_layer_is_hidden() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var parent := doc.layers.order()[0]
	var child := doc.layers.add_sub_layer(parent)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, child, Color.RED)
	doc.layers.set_visible(parent, false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))
	assert_empty(sel.of_kind(SelectionModel.Kind.VERTEX))


## Real bug: connected_component floods across shared vertices/edges with no visibility check of
## its own, so Shape-mode box-select pulled in a HIDDEN neighbor shape that only touched the box
## via a shared vertex with a visible shape actually inside the box. Mirrors
## test_shape_mode_click_on_shared_vertex_reselects_whole_touching_shape's A/B setup.
func test_shape_mode_box_select_does_not_flood_into_hidden_neighbor() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var shared := doc.vertices.find_at(Vector2(12, 12))
	var vb1 := doc.vertices.add(Vector2(20, 12))
	var vb2 := doc.vertices.add(Vector2(16, 20))
	TopologyOps.connect_vertices(doc, shared, vb1, layer)
	TopologyOps.connect_vertices(doc, vb1, vb2, layer)
	TopologyOps.connect_vertices(doc, vb2, shared, layer)
	var fid_b := doc.faces.add(PackedInt32Array([shared, vb1, vb2]), layer, Color.BLUE)
	ShapeVisibility.set_shape_hidden(doc, fid_b, true)

	edit.set_mode(EditTool.Mode.SHAPE)
	# Box covers shape A fully (0,0)-(14,14) -- touches the shared vertex but NOT vb1/vb2.
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(14, 14)))
	edit.on_dragged(Vector2i(14, 14))
	edit.on_released(Vector2i(14, 14))
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_a))
	assert_false(sel.has(SelectionModel.Kind.FACE, fid_b))   # hidden neighbor must stay out


## Real bug: a plain click (not box-select) hit the same unfiltered-flood gap -- _select_target's
## connected_component union went straight into ctx.selection with no visibility check, so clicking
## a visible shape whose neighbor sits on a hidden SUB-LAYER (e.g. an invisible "hood" layer) also
## selected that neighbor. Same fix (_visible_only), different call site.
func test_shape_mode_click_does_not_flood_into_shape_on_hidden_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var parent := doc.layers.order()[0]
	var hood := doc.layers.add_sub_layer(parent)
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, parent, Color.RED)
	var shared := doc.vertices.find_at(Vector2(12, 12))
	var vb1 := doc.vertices.add(Vector2(20, 12))
	var vb2 := doc.vertices.add(Vector2(16, 20))
	TopologyOps.connect_vertices(doc, shared, vb1, hood)
	TopologyOps.connect_vertices(doc, vb1, vb2, hood)
	TopologyOps.connect_vertices(doc, vb2, shared, hood)
	var fid_b := doc.faces.add(PackedInt32Array([shared, vb1, vb2]), hood, Color.BLUE)
	doc.layers.set_visible(hood, false)

	edit.set_mode(EditTool.Mode.SHAPE)
	# Click on shape A's own corner (4,4) -- nowhere near hood's own vb1/vb2 -- shape A is the only
	# thing actually under the cursor.
	var corner := Vector2i(4, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_pressed(corner, false)
	edit.on_released(corner)
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_a))
	assert_false(sel.has(SelectionModel.Kind.FACE, fid_b))   # hidden layer's shape must stay out


func test_layer_mode_click_selects_every_shape_on_the_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED)  # disjoint, still in-tile (period 32)
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_a))
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_b))
	assert_size(sel.of_kind(SelectionModel.Kind.FACE), 2)
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 8)
	assert_size(sel.of_kind(SelectionModel.Kind.VERTEX), 8)


func test_layer_mode_click_on_sub_layer_scopes_selection_to_it_only() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)  # sibling on the parent layer
	var sub := doc.layers.add_sub_layer(layer, "Group")
	var sub_fid := TopologyOps.add_default_shape(doc, Vector2i(24, 24), 4, sub, Color.BLUE)  # in-tile (period 32)
	var center := Vector2i(24, 24)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	assert_eq(sel.of_kind(SelectionModel.Kind.FACE), [sub_fid])
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 4)


func test_layer_mode_drag_moves_every_shape_on_the_layer_together() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer := doc.layers.order()[0]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED)  # in-tile (period 32)
	var vb0 := int(doc.faces.get_face(fid_b).loop[0])
	var before := doc.vertices.get_pos(vb0)
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	edit.on_dragged(center + Vector2i(4, 0))
	edit.on_released(center + Vector2i(4, 0))
	assert_eq(doc.vertices.get_pos(vb0), before + Vector2(4, 0))  # shape B rides along, untouched by the cursor


func test_layer_mode_box_select_unions_every_layer_touched() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer_a := doc.layers.order()[0]
	var layer_b := doc.layers.add()
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer_b, Color.BLUE)
	var far_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 26), 4, layer_a, Color.RED)  # same layer as A, outside the box (all coords in-tile, period 32)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)  # empty space -> box-select
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(30, 14)))
	edit.on_dragged(Vector2i(30, 14))       # box covers fid_a and fid_b, not far_fid
	edit.on_released(Vector2i(30, 14))
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_a))
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_b))
	assert_true(sel.has(SelectionModel.Kind.FACE, far_fid))  # same layer as fid_a -> whole layer comes along
	assert_size(sel.of_kind(SelectionModel.Kind.FACE), 3)


func test_layer_mode_hover_previews_every_shape_on_the_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED)  # in-tile (period 32)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_hover(Vector2i(8, 8))
	assert_true(canvas.highlights.preview_f.has(fid_a))
	assert_true(canvas.highlights.preview_f.has(fid_b))


func test_edge_mode_right_click_inserts_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var v_before := doc.vertices.size()
	var e_before := doc.edges.size()
	var mid := Vector2i(8, 4)  # on the top edge (4,4)-(12,4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_secondary(mid)
	assert_eq(doc.vertices.size(), v_before + 1)              # vertex inserted
	assert_eq(doc.edges.size(), e_before + 1)                  # edge split: -1 +2
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 2)      # the two halves selected


func test_edge_mode_hover_shows_no_curve_handle() -> void:
	# Edge mode no longer offers the chord-midpoint quick-bend handle — that's Curve mode's job only.
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)  # top edge (4,4)-(12,4) chord midpoint — where the old handle used to sit
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_eq(canvas.curve_handle_edge_id(), -1)


func test_edge_mode_press_at_former_handle_spot_moves_whole_edge_no_bend() -> void:
	# Pressing the old handle's exact spot now just selects/moves the edge body, same as anywhere
	# else on the chord — there's no handle to grab in Edge mode any more.
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var hit := canvas.pick_at_cursor_mode(EditTool.Mode.EDGE)
	var eid: int = hit["id"]
	var e := doc.edges.get_edge(eid)
	var orig_a := doc.vertices.get_pos(e.a)
	var orig_b := doc.vertices.get_pos(e.b)
	edit.on_pressed(mid, false)
	edit.on_dragged(Vector2i(8, 1))
	edit.on_released(Vector2i(8, 1))
	assert_eq(doc.vertices.get_pos(e.a), orig_a + Vector2(0, -3))
	assert_eq(doc.vertices.get_pos(e.b), orig_b + Vector2(0, -3))
	assert_false(e.is_curved())


## Default-view (pan (60,60), zoom 1.0) world->screen, matching CanvasView's own math — needed to
## position the cursor on a fractional point of a bowed curve (off the integer grid).
func _screen_for(world: Vector2) -> Vector2:
	return Vector2(60.0, 60.0) + world * CanvasCamera.BASE_CELL_PX


func test_curve_mode_press_edge_body_selects_without_moving() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var press_pt := Vector2i(6, 4)  # on the top edge, away from its midpoint handle (8,4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(press_pt))
	edit.on_hover(press_pt)
	var eid := canvas.curve_handle_edge_id()
	assert_ne(eid, -1)
	var orig_a := doc.vertices.get_pos(doc.edges.get_edge(eid).a)
	edit.on_pressed(press_pt, false)
	edit.on_dragged(Vector2i(6, 1))
	edit.on_released(Vector2i(6, 1))
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 1)              # selected...
	assert_eq(doc.vertices.get_pos(doc.edges.get_edge(eid).a), orig_a)  # ...but never moved


func test_cycle_curve_kind_cycles_lone_selected_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	var eid := canvas.curve_handle_edge_id()
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.QUAD)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.CUBIC)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


func test_cycle_curve_kind_noop_outside_curve_mode() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var hit := canvas.pick_at_cursor_mode(EditTool.Mode.EDGE)
	var eid: int = hit["id"]
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


func test_cycle_curve_kind_noop_when_nothing_selected() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	sel.clear()
	edit.curve.cycle_kind()
	for eid in doc.edges.ids():
		assert_false(doc.edges.get_edge(eid).is_curved())


## Alt+press never picks, moves or bends: pressed ON a shape's edge or face it still starts the marquee, and
## the shape stays where it is. Without Alt the same press grabs and moves it.
func test_alt_press_over_a_shape_box_selects_instead_of_moving() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))  # the shape's face centre
	assert_ne(canvas.pick_at_cursor()["kind"], Picker.NONE)
	var verts_before: Dictionary[int, Vector2] = {}
	for vid in doc.vertices.ids():
		verts_before[vid] = doc.vertices.get_pos(vid)
	edit._press(Vector2i(8, 8), false, true)
	assert_eq(edit._state, EditTool.BOX)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(20, 20)))
	edit.on_dragged(Vector2i(20, 20))
	edit.on_released(Vector2i(20, 20))  # the box spans the whole shape -> selects it, moves nothing
	assert_false(sel.is_empty())
	for vid in verts_before:
		assert_eq(doc.vertices.get_pos(vid), verts_before[vid])


## Alt+press in Curve mode on a neighbour of the lone selected curved edge used to bend it (the removed
## continue-the-curve gesture); it is now a marquee that leaves every edge straight.
func test_alt_press_in_curve_mode_does_not_bend_a_neighbor() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))  # top edge midpoint
	var top_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	doc.edges.get_edge(top_eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(top_eid).cp1 = Vector2(0, -3)
	sel.select_only(SelectionModel.Kind.EDGE, top_eid)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 8)))  # right edge midpoint -- shares (12,4) with top
	var right_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	edit._press(Vector2i(12, 8), false, true)
	assert_eq(edit._state, EditTool.BOX)
	assert_eq(doc.edges.get_edge(right_eid).curve, EdgeData.CurveKind.STRAIGHT)
	edit.on_released(Vector2i(12, 8))


## Face mode's click on empty enclosed space fills that loop; with Alt held the same click is only a marquee.
func test_alt_click_in_face_mode_does_not_fill_the_loop() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.FACE)
	_add_square_edges(doc, doc.layers.order()[0])
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit._press(Vector2i(8, 8), false, true)
	edit.on_released(Vector2i(8, 8))
	assert_eq(doc.faces.size(), 0)
	edit._press(Vector2i(8, 8), false, false)
	edit.on_released(Vector2i(8, 8))
	assert_eq(doc.faces.size(), 1)  # control: a plain click fills it


## Curve mode, plain click (no Alt) on a still-straight edge whose one neighbor is already curved:
## auto-bends it to match that neighbor (CurveEdgeOps.auto_fit_curve_from_neighbors) as a side effect
## of the ordinary select gesture, one undo step.
func test_plain_click_auto_fits_curve_from_one_curved_neighbor() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))  # top edge midpoint
	var top_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	var top := doc.edges.get_edge(top_eid)
	top.curve = EdgeData.CurveKind.QUAD
	top.cp1 = Vector2(0, -3)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 8)))  # right edge midpoint -- shares (12,4) with top
	var right_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	edit.on_pressed(Vector2i(12, 8), false)
	var right := doc.edges.get_edge(right_eid)
	assert_eq(right.curve, EdgeData.CurveKind.QUAD)
	assert_eq(right.cp1, Vector2(4, -1))
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [right_eid])  # the plain click still selects it
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_eq(doc.edges.get_edge(right_eid).curve, EdgeData.CurveKind.STRAIGHT)  # one undo reverts it


## Both of the clicked edge's endpoints have a curved neighbor -> promoted straight to CUBIC.
func test_plain_click_auto_fits_curve_from_both_curved_neighbors() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))  # top edge, shares (12,4) with right
	var top_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	doc.edges.get_edge(top_eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(top_eid).cp1 = Vector2(0, -3)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 12)))  # bottom edge, shares (12,12) with right
	var bottom_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	doc.edges.get_edge(bottom_eid).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(bottom_eid).cp1 = Vector2(0, 3)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 8)))  # right edge -- straight, both neighbors curved
	var right_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	edit.on_pressed(Vector2i(12, 8), false)
	assert_eq(doc.edges.get_edge(right_eid).curve, EdgeData.CurveKind.CUBIC)


## No curved neighbor -> the click is an ordinary select with no curve change and no undo step
## opened (Curve mode's "click alone costs no undo step" contract).
func test_plain_click_with_no_curved_neighbor_just_selects() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))
	var top_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	edit.on_pressed(Vector2i(8, 4), false)
	assert_eq(doc.edges.get_edge(top_eid).curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [top_eid])
	assert_false(ctx.history.can_undo())


## Clicking an edge that's already curved just selects it -- no re-fit, no undo step opened.
func test_plain_click_on_already_curved_edge_just_selects() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))
	var top_eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	var top := doc.edges.get_edge(top_eid)
	top.curve = EdgeData.CurveKind.QUAD
	top.cp1 = Vector2(1, 1)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.5, 4.5)))  # the now-bowed curve's actual t=0.5 point
	edit.on_pressed(Vector2i(8, 4), false)
	assert_eq(top.cp1, Vector2(1, 1))
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [top_eid])
	assert_false(ctx.history.can_undo())


func test_curve_mode_can_drag_cubics_second_handle_independently() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	# A standalone edge (not part of a shape) — sharing a vertex with another edge would tie the
	# pick exactly at that vertex, which is where CUBIC's handle starts (cp2 == 0).
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_eq(canvas.curve_handle_edge_id(), eid)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.cycle_kind()  # STRAIGHT -> QUAD
	edit.curve.cycle_kind()  # QUAD -> CUBIC
	var e := doc.edges.get_edge(eid)
	# A freshly-made CUBIC puts its two handles on the 1/3 and 2/3 chord points, not on the
	# vertices themselves (EdgeData.set_kind_converted) -- stacked on a vertex they'd be unpickable.
	var pa := Vector2(4, 4)
	var pb := Vector2(12, 4)
	var third := (pb - pa) / 3.0  # (2.667, 0)
	var pts := e.handle_points(pa, pb)
	assert_lt(pts[0].distance_to(pa + third), 0.0001)
	var h1 := pb - third  # slot 1's handle, at the 2/3 chord point (9.333, 4)
	assert_lt(pts[1].distance_to(h1), 0.0001)
	canvas.set_cursor_for_test(_screen_for(h1))
	edit.on_hover(Vector2i(9, 4))
	edit.on_pressed(Vector2i(9, 4), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(h1.x, h1.y - 3.0)))
	edit.on_dragged(Vector2i(9, 1))
	edit.on_released(Vector2i(9, 1))
	# cp2 is an offset from `b`. Every handle drag snaps to the nearest 0.1 cell unconditionally
	# (CurveHandleGesture.drag), so x lands on 9.3, not the raw 9.333 the handle started at.
	assert_lt(e.cp2.distance_to(Vector2(9.3, 1.0) - pb), 0.0001)
	assert_lt(e.cp1.distance_to(third), 0.0001)  # the other handle (anchored at `a`) is untouched


## Multi-handle curved edges (see CLAUDE.md "Multi-handle curved edges"): Ctrl+click on an
## already-bowed edge's body adds a new extra handle at the click point and immediately makes it
## draggable, one undo. `CurveHandleGesture.try_add_extra` takes the Ctrl state as an explicit param
## (read from the live `Input` singleton only at the real `on_pressed` call site) specifically so
## this is deterministically testable without faking global keyboard state.
func test_try_add_extra_handle_adds_at_click_point_one_undo() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -3)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)  # sets the curve-handle overlay's scope edge (lone-selection fallback)
	var add_pt := Vector2i(6, 3)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(add_pt))
	assert_true(edit.curve.try_add_extra(true))
	assert_size(e.extra_cp1, 1)
	assert_eq(e.extra_cp1[0], Vector2(add_pt) - Vector2(8, 4))  # offset from the chord midpoint
	edit.on_released(add_pt)  # closes the one undo step the add opened
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.from_json(snap)
	assert_empty(doc.edges.get_edge(eid).extra_cp1)  # one undo reverts the add


func test_try_add_extra_handle_noop_without_ctrl_held() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -3)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))
	edit.on_hover(Vector2i(8, 4))
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(6, 3)))
	assert_false(edit.curve.try_add_extra(false))
	assert_empty(e.extra_cp1)


func test_try_add_extra_handle_noop_on_straight_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	assert_false(edit.curve.try_add_extra(true))  # STRAIGHT edge: no curve to add extra force to
	var e := doc.edges.get_edge(eid)
	assert_empty(e.extra_cp1)
	assert_eq(e.curve, EdgeData.CurveKind.STRAIGHT)


## Right-click on an extra handle removes just that handle, leaving the curve's primary bow intact
## -- unlike a right-click anywhere else in Curve mode, which straightens the whole edge.
func test_right_click_extra_handle_removes_just_it() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -3)
	var add_pt := Vector2(6, 3)
	e.add_extra_handle(0, Vector2(4, 4), Vector2(12, 4), add_pt)
	assert_size(e.extra_cp1, 1)
	sel.select_only(SelectionModel.Kind.EDGE, eid)  # lone-selected-edge fallback for the handle overlay
	canvas.set_cursor_for_test(_screen_for(add_pt))
	edit.on_hover(Vector2i(6, 3))  # sets the curve-handle overlay's scope edge (cursor exactly on the extra handle)
	edit.on_secondary(Vector2i.ZERO)
	assert_empty(e.extra_cp1)
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)  # whole-curve straighten did NOT fire
	assert_eq(e.cp1, Vector2(0, -3))


func test_curve_mode_right_click_straightens_bowed_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)  # canvas overlay now knows which edge's handle is grabbable
	var eid := canvas.curve_handle_edge_id()
	assert_ne(eid, -1)
	edit.on_pressed(mid, false)  # presses exactly on the chord-midpoint handle -> bends it
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 1)))
	edit.on_dragged(Vector2i(8, 1))
	edit.on_released(Vector2i(8, 1))
	assert_true(doc.edges.get_edge(eid).is_curved())  # now a QUAD bow, cp1 = (0,-3)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.0, 2.5)))  # the bowed curve's actual t=0.5 point
	edit.on_secondary(Vector2i.ZERO)  # cell unused by the CURVE branch — only the cursor matters
	assert_false(doc.edges.get_edge(eid).is_curved())


func test_right_click_dissolves_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_pressed(mid, false)
	edit.on_released(mid)
	assert_eq(doc.faces.get_face(fid).loop.size(), 5)
	edit.on_secondary(mid)  # inserted vertex still under cursor
	assert_eq(doc.faces.get_face(fid).loop.size(), 4)


## Off-grid geometry (a Free-mode Duplicate & Scale placement, or a prior modifier-held decimal
## drag) is never refused anymore -- drag, insert, dissolve, curve-bend/straighten/cycle-kind all
## succeed unconditionally, whole-cell-snapped without a modifier held. Only the *resolution* of a
## drag/insert depends on the live Alt/Ctrl/Shift hold (see the test_modifier_held_* counterparts
## below). (The old `TopologyOps.is_off_grid` lock predicates are gone entirely.)
func test_drag_moves_off_grid_vertex_snapped_to_whole_cell() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	var v := doc.vertices.add(Vector2(4.5, 4.0))
	canvas.set_cursor_for_test(_screen_for(Vector2(4.5, 4.0)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(10, 10))
	edit.on_released(Vector2i(10, 10))
	assert_eq(doc.vertices.get_pos(v), Vector2(4.5, 4.0) + Vector2(6, 6))   # fractional offset preserved
	assert_true(ctx.history.can_undo())


func test_modifier_held_drag_snaps_to_tenth() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_modifier_override_for_test(true)
	# A standalone vertex, not a shape corner -- a shape's own OTHER corners would be legitimate
	# smart-align candidates (adjacent corners share an x or y by construction), which would snap
	# this small a drag right back onto them and defeat the point of this test (verifying the raw
	# 0.1 rounding math, untouched by alignment when there's nothing else in the document to match).
	var corner := Vector2i(4, 4)
	var v0 := doc.vertices.add(Vector2(corner))
	canvas.set_cursor_for_test(_screen_for(Vector2(corner)))
	edit.on_pressed(corner, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(corner) + Vector2(0.34, -0.12)))
	edit.on_dragged(corner)  # cell arg is ignored while a modifier is held -- cursor_world() drives it
	edit.on_released(corner)
	assert_eq(doc.vertices.get_pos(v0), Vector2(corner) + Vector2(0.3, -0.1))


## Holding a modifier during a drag on an already-off-grid vertex changes only the snap resolution
## (0.1 instead of whole-cell) -- permission to drag it at all is unconditional either way.
func test_modifier_held_drag_on_off_grid_vertex_snaps_to_tenth() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_modifier_override_for_test(true)
	var v := doc.vertices.add(Vector2(4.5, 4.0))
	canvas.set_cursor_for_test(_screen_for(Vector2(4.5, 4.0)))
	edit.on_pressed(Vector2i(4, 4), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(4.7, 4.0)))
	edit.on_dragged(Vector2i(4, 4))
	edit.on_released(Vector2i(4, 4))
	assert_eq(doc.vertices.get_pos(v), Vector2(4.7, 4.0))
	assert_true(ctx.history.can_undo())


## Releasing the modifier mid-gesture reverts subsequent drag deltas to whole-integer snapping --
## _decimal_active() is polled live on every call, same as the existing Shift-lock idiom.
func test_modifier_released_mid_drag_reverts_to_integer_snap() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var corner := Vector2i(4, 4)
	var v0 := doc.vertices.add(Vector2(corner))
	canvas.set_cursor_for_test(_screen_for(Vector2(corner)))
	edit.on_pressed(corner, false)
	edit.set_modifier_override_for_test(true)
	canvas.set_cursor_for_test(_screen_for(Vector2(corner) + Vector2(0.3, 0.0)))
	edit.on_dragged(corner)
	assert_eq(doc.vertices.get_pos(v0), Vector2(corner) + Vector2(0.3, 0.0))
	edit.set_modifier_override_for_test(false)
	edit.on_dragged(corner + Vector2i(2, 0))
	assert_eq(doc.vertices.get_pos(v0), Vector2(corner) + Vector2(2, 0))
	edit.on_released(corner + Vector2i(2, 0))


func test_face_mode_drag_allows_off_grid_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.FACE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var loop := doc.faces.get_face(fid).loop
	doc.vertices.set_pos(loop[0], doc.vertices.get_pos(loop[0]) + Vector2(0.5, 0.0))  # one corner off-grid
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(_screen_for(Vector2(center)))
	edit.on_pressed(center, false)
	edit.on_dragged(center + Vector2i(2, 0))
	edit.on_released(center + Vector2i(2, 0))
	assert_eq(doc.vertices.get_pos(loop[0]), Vector2(4.5, 4.0) + Vector2(2, 0))


func test_shape_mode_drag_allows_off_grid_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var loop := doc.faces.get_face(fid).loop
	doc.vertices.set_pos(loop[0], doc.vertices.get_pos(loop[0]) + Vector2(0.5, 0.0))
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(_screen_for(Vector2(center)))
	edit.on_pressed(center, false)
	edit.on_dragged(center + Vector2i(2, 0))
	edit.on_released(center + Vector2i(2, 0))
	assert_eq(doc.vertices.get_pos(loop[0]), Vector2(4.5, 4.0) + Vector2(2, 0))


## A lone vertex is PLACED by a drag, so it lands on the 0.1 grid even when it starts off it -- the
## maga5.5 v6842 (a Subtract junction, 24.568562,58.369026) stayed off-grid through every drag because
## the move only added a snapped delta to it (.claude/docs/MOVE_LANDING.md).
func test_dragging_a_lone_off_grid_vertex_lands_it_on_the_grid() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var junction := Vector2(24.568562, 58.369026)
	var v := doc.vertices.add(junction)
	canvas.set_cursor_for_test(_screen_for(junction))
	edit.on_pressed(Vector2i(25, 58), false)
	edit.on_dragged(Vector2i(26, 58))  # a whole-cell step right
	edit.on_released(Vector2i(26, 58))
	var p := doc.vertices.get_pos(v)
	assert_true(TopologyOps.on_decimal_grid(p.x), str(p))
	assert_true(TopologyOps.on_decimal_grid(p.y), str(p))
	assert_eq(TopologyOps.snap_decimal(p), TopologyOps.snap_decimal(junction + Vector2(1, 0)))


func test_modifier_held_drag_lands_a_lone_off_grid_vertex_on_the_grid() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_modifier_override_for_test(true)
	var junction := Vector2(24.568562, 58.369026)
	var v := doc.vertices.add(junction)
	canvas.set_cursor_for_test(_screen_for(junction))
	edit.on_pressed(Vector2i(25, 58), false)
	canvas.set_cursor_for_test(_screen_for(junction + Vector2(0.34, -0.12)))
	edit.on_dragged(Vector2i(25, 58))
	edit.on_released(Vector2i(25, 58))
	var p := doc.vertices.get_pos(v)
	assert_true(TopologyOps.on_decimal_grid(p.x), str(p))
	assert_true(TopologyOps.on_decimal_grid(p.y), str(p))


## A press that never drags still changes nothing: grabbing an off-grid vertex is not what repairs it.
func test_a_click_on_an_off_grid_vertex_leaves_it_and_costs_no_undo_step() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	var junction := Vector2(24.568562, 58.369026)
	var v := doc.vertices.add(junction)
	canvas.set_cursor_for_test(_screen_for(junction))
	edit.on_pressed(Vector2i(25, 58), false)
	edit.on_dragged(Vector2i(25, 58))  # same cell: a zero delta, no step
	edit.on_released(Vector2i(25, 58))
	assert_eq(doc.vertices.get_pos(v), junction)
	assert_false(ctx.history.can_undo())


## Smart-align matches only on-grid coordinates: a candidate sitting at an off-grid x (a Subtract
## junction) is not a magnet, or a vertex dragged next to one would be pulled off the grid.
func test_align_ignores_an_off_grid_candidate_coordinate() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	var v := doc.vertices.add(Vector2(4, 4))
	var c1 := doc.vertices.add(Vector2(9.0503, 10))  # off-grid x, 0.05 from where the drag lands
	var c2 := doc.vertices.add(Vector2(30, 30))
	doc.edges.add(c1, c2, ctx.active_layer)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 4))
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_eq(doc.vertices.get_pos(v).x, 9.0)
	edit.on_released(Vector2i(9, 4))


## A rigid drag (an edge) carries an off-grid end along unchanged, and that end is no magnet either: it
## would otherwise shift the on-grid end by a sub-grid offset.
func test_rigid_drag_does_not_let_an_off_grid_end_pull_the_other_off_the_grid() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.EDGE)
	var a := doc.vertices.add(Vector2(4, 4))
	var b := doc.vertices.add(Vector2(12.04, 4))
	doc.edges.add(a, b, ctx.active_layer)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var c1 := doc.vertices.add(Vector2(12.1, -50.0))  # 0.06 from b's landing x -- b used to snap onto it
	var c2 := doc.vertices.add(Vector2(500, 500))
	doc.edges.add(c1, c2, ctx.active_layer)
	edit.on_pressed(mid, false)
	edit.on_dragged(Vector2i(8, 1))
	edit.on_released(Vector2i(8, 1))
	assert_eq(doc.vertices.get_pos(a).x, 4.0)
	assert_true(absf(doc.vertices.get_pos(b).x - 12.04) < 0.0001)


## Layer mode matches bbox anchors against candidate coordinates; an off-grid candidate is no magnet.
func test_layer_drag_ignores_an_off_grid_candidate_coordinate() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer_a := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var v0 := int(doc.faces.get_face(fid).loop[0])
	var layer_b := doc.layers.add()
	doc.edges.add(doc.vertices.add(Vector2(20.25, -50)), doc.vertices.add(Vector2(20.25, 50)), layer_b)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_pressed(Vector2i(8, 8), false)
	edit.on_dragged(Vector2i(16, 8))  # +8 lands the layer's right edge at x=20 -- 0.25 shy of layer B
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_eq(doc.vertices.get_pos(v0).x, 12.0)
	edit.on_released(Vector2i(16, 8))


func test_vertex_mode_press_on_off_grid_edge_inserts_at_whole_cell() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	var before_vertices := doc.vertices.size()
	canvas.set_cursor_for_test(_screen_for(Vector2(6.25, 4.0)))
	edit.on_pressed(Vector2i(6, 4), false)
	edit.on_released(Vector2i(6, 4))
	assert_eq(doc.vertices.size(), before_vertices + 1)   # inserted, not silently falling through to a drag
	assert_eq(doc.vertices.get_pos(a), Vector2(4.5, 4.0))   # original endpoints untouched
	assert_eq(doc.vertices.get_pos(b), Vector2(8, 4))


## Holding a modifier while inserting on an off-grid edge places the new vertex at the live
## fractional cursor position (0.1-snapped) instead of the whole-cell press position.
func test_modifier_held_insert_on_off_grid_edge_snaps_to_tenth() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var sel: SelectionModel = s["sel"]
	edit.set_modifier_override_for_test(true)
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	canvas.set_cursor_for_test(_screen_for(Vector2(6.25, 4.0)))
	edit.on_hover(Vector2i(6, 4))
	assert_true(canvas.previews.has_insert())
	edit.on_pressed(Vector2i(6, 4), false)
	edit.on_released(Vector2i(6, 4))
	var new_v: int = sel.of_kind(SelectionModel.Kind.VERTEX)[0]
	assert_eq(doc.vertices.get_pos(new_v), Vector2(6.3, 4.0))


func test_right_click_dissolves_off_grid_vertex() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var c := doc.vertices.add(Vector2i(8, 8))
	TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	TopologyOps.connect_vertices(doc, b, c, doc.layers.order()[0])
	canvas.set_cursor_for_test(_screen_for(Vector2(4.5, 4.0)))
	edit.on_secondary(Vector2i(4, 4))
	assert_false(doc.vertices.has(a))   # dissolved


func test_edge_mode_right_click_inserts_on_off_grid_edge_at_whole_cell() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var eid := TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	var before_vertices := doc.vertices.size()
	canvas.set_cursor_for_test(_screen_for(Vector2(6.25, 4.0)))
	edit.on_secondary(Vector2i(6, 4))
	assert_eq(doc.vertices.size(), before_vertices + 1)
	assert_false(doc.edges.has(eid))   # original edge split into two halves


func test_modifier_held_edge_mode_right_click_insert_snaps_to_tenth() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_modifier_override_for_test(true)
	edit.set_mode(EditTool.Mode.EDGE)
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var eid := TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	var before: Dictionary[int, bool] = {}
	for vid in doc.vertices.ids():
		before[int(vid)] = true
	canvas.set_cursor_for_test(_screen_for(Vector2(6.25, 4.0)))
	edit.on_secondary(Vector2i(6, 4))
	assert_false(doc.edges.has(eid))
	var new_v := -1
	for vid in doc.vertices.ids():
		if not before.has(int(vid)):
			new_v = int(vid)
	assert_eq(doc.vertices.get_pos(new_v), Vector2(6.3, 4.0))


func test_curve_mode_grabs_handle_on_off_grid_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var eid := TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	canvas.set_cursor_for_test(_screen_for(Vector2(6.25, 4.0)))   # chord midpoint -- the QUAD handle
	edit.on_hover(Vector2i(6, 4))
	edit.on_pressed(Vector2i(6, 4), false)
	edit.on_dragged(Vector2i(6, 1))
	edit.on_released(Vector2i(6, 1))
	assert_true(doc.edges.get_edge(eid).is_curved())


func test_cycle_curve_kind_on_off_grid_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.CURVE)
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var eid := TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.QUAD)


func test_curve_mode_right_click_straightens_off_grid_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var a := doc.vertices.add(Vector2(4.5, 4.0))
	var b := doc.vertices.add(Vector2i(8, 4))
	var eid := TopologyOps.connect_vertices(doc, a, b, doc.layers.order()[0])
	doc.edges.get_edge(eid).curve = EdgeData.CurveKind.QUAD
	canvas.set_cursor_for_test(_screen_for(Vector2(6.25, 4.0)))
	edit.on_secondary(Vector2i(6, 4))
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


## --- Figma-style smart alignment guides (MoveAlign.apply / MoveAlign.gather) -----------

## Magnet snap: a candidate on the active layer (Layers panel focus empty, so the active-layer
## fallback applies) sits just within ALIGN_TOL of the drag's landing x -- the drag snaps exactly
## onto it, the guide overlay reports the match, and both clear once the gesture ends.
func test_drag_snaps_to_candidate_x_and_shows_guide() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	var v := doc.vertices.add(Vector2(4, 4))
	var c1 := doc.vertices.add(Vector2(9.2, 10))
	var c2 := doc.vertices.add(Vector2(30, 30))
	doc.edges.add(c1, c2, ctx.active_layer)  # anchors c1 to the active layer
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 4))  # plain integer drag lands at (9,4) -- 0.2 shy of c1's x
	assert_true(canvas.guides.has_alignment_guide_x())
	assert_true(absf(canvas.guides.alignment_guide_x() - 9.2) < 0.0001)  # float32 Vector2.x vs. a float64 literal -- exact eq is unreliable
	assert_true(absf(doc.vertices.get_pos(v).x - 9.2) < 0.0001)  # snapped past the integer grid onto c1
	edit.on_released(Vector2i(9, 4))
	assert_false(canvas.guides.has_alignment_guide_x())  # guide clears once the gesture ends


## Edge mode drags both endpoints as one rigid translation -- only one endpoint is near a candidate,
## but the snap offset applies uniformly to both, not just the matched one.
func test_edge_drag_snaps_both_endpoints_as_one_rigid_translation() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.EDGE)
	# A standalone edge, not a shape's boundary -- a face's own OTHER corners would be legitimate
	# (and here, exact-diff-zero) alignment candidates of their own, since a rectangle's untouched
	# side always shares a column/row with the dragged side's unchanged axis, which would win out
	# over the deliberately-placed candidate below and defeat the point of this test.
	var a := doc.vertices.add(Vector2(4, 4))
	var b := doc.vertices.add(Vector2(12, 4))
	doc.edges.add(a, b, ctx.active_layer)
	var mid := Vector2i(8, 4)  # chord midpoint
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var c1 := doc.vertices.add(Vector2(4.2, -50.0))  # near a's natural post-drag x (4)
	var c2 := doc.vertices.add(Vector2(500, 500))
	doc.edges.add(c1, c2, ctx.active_layer)
	edit.on_pressed(mid, false)
	edit.on_dragged(Vector2i(8, 1))  # both endpoints would naturally land at y=1, a.x=4, b.x=12
	edit.on_released(Vector2i(8, 1))
	assert_true(absf(doc.vertices.get_pos(a).x - 4.2) < 0.0001)
	assert_true(absf(doc.vertices.get_pos(b).x - 12.2) < 0.0001)  # same +0.2 offset, not independently snapped
	assert_eq(doc.vertices.get_pos(a).y, 1.0)
	assert_eq(doc.vertices.get_pos(b).y, 1.0)


## Several existing vertices sharing the matched x all light up, not just the nearest one. c1/c2 are
## connected to each other but not to the dragged (lone, unconnected) vertex, so they land in the
## "outside" highlight set, not the same-shape one -- see test_align_axis_colors_differ_by_match_shape
## for the same-shape counterpart.
func test_align_highlights_every_candidate_on_matched_line() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	doc.vertices.add(Vector2(4, 4))
	var c1 := doc.vertices.add(Vector2(9, 2))
	var c2 := doc.vertices.add(Vector2(9, 20))
	var c3 := doc.vertices.add(Vector2(30, 30))
	doc.edges.add(c1, c3, ctx.active_layer)
	doc.edges.add(c2, c3, ctx.active_layer)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 4))  # lands exactly on x=9, shared by c1 and c2
	assert_true(canvas.guides.alignment_guide_x_outside())
	var hl: Array[int] = canvas.guides.alignment_highlight_outside_vertices()
	assert_has_all(hl, [c1, c2])
	edit.on_released(Vector2i(9, 4))


## The vertical and horizontal guide lines are colored independently: an x-match against a
## different (unconnected) shape is "outside," while a y-match against the dragged vertex's OWN
## shape (connected via an edge) is not -- same drag, two different match kinds, one per axis.
func test_align_axis_colors_differ_by_match_shape() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	var v_drag := doc.vertices.add(Vector2(4, 4))
	var v_same := doc.vertices.add(Vector2(0, 1))  # connected to v_drag -- matches y, same shape
	doc.edges.add(v_drag, v_same, ctx.active_layer)
	var v_out := doc.vertices.add(Vector2(9, 0))  # unconnected -- matches x, outside shape
	var v_out2 := doc.vertices.add(Vector2(50, 50))
	doc.edges.add(v_out, v_out2, ctx.active_layer)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 1))  # lands exactly on v_out's x (9) and v_same's y (1)
	assert_true(canvas.guides.has_alignment_guide_x())
	assert_true(canvas.guides.alignment_guide_x_outside())
	assert_true(canvas.guides.has_alignment_guide_y())
	assert_false(canvas.guides.alignment_guide_y_outside())
	assert_has(canvas.guides.alignment_highlight_outside_vertices(), v_out)
	assert_has(canvas.guides.alignment_highlight_vertices(), v_same)
	edit.on_released(Vector2i(9, 1))


## A shape dragged alone in an otherwise-empty document never shows a guide -- its own vertices
## (e.g. two same-x corners of a square) must be excluded from their own candidate set, or a rigid
## translation would falsely "match" itself every frame.
func test_align_excludes_dragged_vertices_from_their_own_candidate_set() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var corner := Vector2i(4, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(corner))
	edit.on_pressed(corner, false)
	edit.on_dragged(Vector2i(10, 10))
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_false(canvas.guides.has_alignment_guide_y())
	edit.on_released(Vector2i(10, 10))


## Empty Layers-panel focus falls back to active-layer scoping (not the whole document) -- a
## same-x candidate anchored to a DIFFERENT layer must not trigger a snap even though it'd match
## exactly.
func test_align_fallback_excludes_candidate_on_other_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var other_layer := doc.layers.add("other")
	var v := doc.vertices.add(Vector2(4, 4))
	var c1 := doc.vertices.add(Vector2(9, 10))
	var c2 := doc.vertices.add(Vector2(30, 30))
	doc.edges.add(c1, c2, other_layer)  # candidate lives on a DIFFERENT layer
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 4))  # would land exactly on c1's x if it counted
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_eq(doc.vertices.get_pos(v), Vector2(9, 4))  # plain unsnapped grid move
	edit.on_released(Vector2i(9, 4))


## A non-empty Layers-panel focus restricts candidates to the focused scope, overriding the
## active-layer fallback entirely -- a same-x, same-layer vertex OUTSIDE the focused shape must
## still be excluded, while one inside it counts.
func test_align_focus_restricts_candidates_to_focused_scope() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var v_drag := doc.vertices.add(Vector2(4, 4))
	var v_anchor := doc.vertices.add(Vector2(9.2, 10))  # in-focus candidate
	doc.edges.add(v_drag, v_anchor, layer)
	var v_other := doc.vertices.add(Vector2(9.2, 20))  # same x, NOT focused
	var v_other2 := doc.vertices.add(Vector2(50, 50))
	doc.edges.add(v_other, v_other2, layer)
	canvas.scope.set_edit_focus([v_drag, v_anchor])  # as if only this shape's row were selected in Layers panel
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 4))
	var hl: Array[int] = canvas.guides.alignment_highlight_vertices()
	assert_has(hl, v_anchor)
	assert_false(hl.has(v_other))
	edit.on_released(Vector2i(9, 4))


## Esc mid-drag clears the guide overlay too, not just a plain release.
func test_align_guide_clears_on_cancel() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	var v := doc.vertices.add(Vector2(4, 4))
	var c1 := doc.vertices.add(Vector2(9, 10))
	var c2 := doc.vertices.add(Vector2(30, 30))
	doc.edges.add(c1, c2, ctx.active_layer)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(9, 4))
	assert_true(canvas.guides.has_alignment_guide_x())
	edit.cancel()
	assert_false(canvas.guides.has_alignment_guide_x())


## Curve mode's HANDLE-state drag (bending a curve) never touches alignment -- sanity check the
## MOVE-only call site doesn't leak into the handle-drag path even with a coincidental x match.
func test_curve_mode_handle_drag_never_shows_alignment_guide() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.cycle_kind()  # STRAIGHT -> QUAD
	edit.on_hover(mid)
	edit.on_pressed(mid, false)  # grabs the QUAD handle (HANDLE state, not MOVE)
	edit.on_dragged(Vector2i(8, 1))
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_false(canvas.guides.has_alignment_guide_y())
	edit.on_released(Vector2i(8, 1))


## --- Layer-mode alignment (MoveAlign.gather_layer / MoveAlign.apply_layer) -------------

## Regression: clicking a layer row sets the panel edit focus TO that layer, and Layer mode selects
## the whole layer -- so the general candidate scan (is_in_edit_scope, or the active-layer fallback)
## found only vertices that were themselves being dragged, leaving Layer mode the one mode that
## could never snap to anything. Candidates now come from every other visible layer regardless of
## focus.
func test_layer_drag_snaps_to_another_layers_vertex_despite_panel_focus() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer_a := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)  # (4,4)..(12,12)
	var v0 := int(doc.faces.get_face(fid).loop[0])
	var layer_b := doc.layers.add()
	doc.edges.add(doc.vertices.add(Vector2(20.2, -50)), doc.vertices.add(Vector2(20.2, 50)), layer_b)
	var focus: Array[int] = TopologyQueries.layer_tree_component(doc, layer_a)["vertices"]
	canvas.scope.set_edit_focus(focus)  # as a Layers-panel row click does
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_pressed(Vector2i(8, 8), false)
	edit.on_dragged(Vector2i(16, 8))  # +8 lands the layer's right edge at x=20 -- 0.2 shy of layer B
	assert_true(canvas.guides.has_alignment_guide_x())
	assert_true(absf(canvas.guides.alignment_guide_x() - 20.2) < 0.0001)
	assert_true(absf(doc.vertices.get_pos(v0).x - 12.2) < 0.0001)  # whole layer carried the +0.2
	edit.on_released(Vector2i(16, 8))
	assert_false(canvas.guides.has_alignment_guide_x())


## The dragged layer's bbox anchors match a candidate LAYER's bbox anchors, not just its vertices --
## here center-to-center, with no candidate vertex anywhere near the matched line.
func test_layer_drag_snaps_center_to_another_layers_center() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer_a := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)  # center x = 8
	var v0 := int(doc.faces.get_face(fid).loop[0])
	var layer_b := doc.layers.add()
	doc.edges.add(doc.vertices.add(Vector2(40.4, -50)), doc.vertices.add(Vector2(50.0, 50)), layer_b)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_pressed(Vector2i(8, 8), false)
	edit.on_dragged(Vector2i(45, 8))  # +37 puts A's center at 45.0 -- 0.2 shy of B's center (45.2)
	assert_true(canvas.guides.has_alignment_guide_x())
	assert_true(absf(canvas.guides.alignment_guide_x() - 45.2) < 0.0001)  # no vertex sits there -- it's B's bbox center
	assert_true(absf(doc.vertices.get_pos(v0).x - 41.2) < 0.0001)
	edit.on_released(Vector2i(45, 8))


func test_layer_drag_ignores_a_locked_layers_candidates() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer_a := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var v0 := int(doc.faces.get_face(fid).loop[0])
	var layer_b := doc.layers.add()
	doc.edges.add(doc.vertices.add(Vector2(20.2, -50)), doc.vertices.add(Vector2(20.2, 50)), layer_b)
	doc.layers.set_locked(layer_b, true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_pressed(Vector2i(8, 8), false)
	edit.on_dragged(Vector2i(16, 8))
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_eq(doc.vertices.get_pos(v0).x, 12.0)  # plain integer drag, no magnet
	edit.on_released(Vector2i(16, 8))


## A layer never aligns against itself: its own other shapes are part of the same drag, and its own
## bbox anchors are excluded too (they move with it, so every frame would report a zero-offset match
## and pin a guide to the cursor).
func test_layer_drag_has_no_candidates_from_its_own_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.LAYER)
	var layer_a := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer_a, Color.RED)
	var v0 := int(doc.faces.get_face(fid).loop[0])
	TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer_a, Color.RED)  # sibling on the SAME layer
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 8)))
	edit.on_pressed(Vector2i(8, 8), false)
	edit.on_dragged(Vector2i(15, 8))
	assert_false(canvas.guides.has_alignment_guide_x())
	assert_eq(doc.vertices.get_pos(v0).x, 11.0)
	edit.on_released(Vector2i(15, 8))


## --- Double-click chain-select (Edge/Curve mode) ------------------------------------------------

## A plain square's 4 corners all turn 90° -- above the 45° threshold, so double-clicking one edge
## must not spread to its neighbors.
func test_double_click_edge_on_square_selects_only_that_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)  # top edge
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.EDGE)["id"]
	edit.on_double_pressed(mid)
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [eid])


## A rectangle with an extra collinear vertex on the middle of its top and bottom edges: the two
## halves of each long edge turn 0° at that midpoint (keep chaining) but every real corner still
## turns 90° (stop). Double-clicking one bottom half must pick up only its collinear twin, not the
## side edges past the 90° corners.
func test_double_click_edge_stops_at_sharp_corner_but_crosses_collinear_split() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer := doc.layers.order()[0]
	var corners: Array[Vector2i] = [
		Vector2i(0, 0), Vector2i(10, 0), Vector2i(20, 0),
		Vector2i(20, 10), Vector2i(10, 10), Vector2i(0, 10),
	]
	TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED)
	var v0 := doc.vertices.find_at(Vector2(0, 0))
	var v1 := doc.vertices.find_at(Vector2(10, 0))
	var v2 := doc.vertices.find_at(Vector2(20, 0))
	var e01 := doc.edges.find_between(v0, v1)
	var e12 := doc.edges.find_between(v1, v2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(5, 0)))
	edit.on_double_pressed(Vector2i(5, 0))
	var picked := sel.of_kind(SelectionModel.Kind.EDGE)
	picked.sort()
	var expected := [e01, e12]
	expected.sort()
	assert_eq(picked, expected)


## A 12-gon's corners each turn 30° -- comfortably under the threshold -- so a double-click must
## walk the whole way around the closed loop and select every edge, without hanging on the wrap-
## around back to the starting edge.
func test_double_click_edge_wraps_whole_smooth_polygon_loop() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.EDGE)
	var layer := doc.layers.order()[0]
	var n := 12
	var corners: Array[Vector2i] = []
	for i in n:
		var ang := -PI * 0.5 + float(i) * (TAU / float(n))
		corners.append(Vector2i(100, 100) + Vector2i(roundi(cos(ang) * 100.0), roundi(sin(ang) * 100.0)))
	TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED)
	var mid := (doc.vertices.get_pos(doc.vertices.ids()[0]) + doc.vertices.get_pos(doc.vertices.ids()[1])) * 0.5
	canvas.set_cursor_for_test(_screen_for(mid))
	edit.on_double_pressed(Vector2i(mid))
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), n)


## Curve mode: a Circle shape's 4 CUBIC arcs are tangent-continuous at every cardinal vertex (the
## whole point of the "magic kappa" bezier-circle approximation), so a double-click on one arc must
## chain around the entire circle.
func test_double_click_curved_edge_selects_whole_smooth_circle_loop() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var half := 8
	var corners := ShapeTypes.grid_corners(ShapeTypes.Type.CIRCLE, doc.tile_period, Vector2i(20, 20), half)
	var edge_curves := ShapeTypes.circle_edge_curves(half)
	TopologyOps.add_polygon_shape(doc, corners, layer, Color.RED, edge_curves)
	var eid: int = doc.edges.ids()[0]
	var e := doc.edges.get_edge(eid)
	var pa := doc.vertices.get_pos(e.a)
	var pb := doc.vertices.get_pos(e.b)
	var mid := e.sample(pa, pb, 8)[4]  # t=0.5 point on the true arc, off the straight chord
	canvas.set_cursor_for_test(_screen_for(mid))
	edit.on_double_pressed(Vector2i(mid))
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 4)
	assert_empty(sel.of_kind(SelectionModel.Kind.VERTEX))


## Vertex/Face/Shape mode: double-click is scoped to Edge/Curve mode only, so it must not touch
## selection elsewhere.
func test_double_click_noop_outside_edge_and_curve_mode() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	# mode is VERTEX by default (see _setup)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_double_pressed(mid)
	assert_true(sel.is_empty())


## --- Component Instance movement (see .claude/docs/COMPONENTS.md's "Moving an instance") -------

## Shape mode, dragging a whole shape-instance's own face, redirects into FaceData.instance_offset
## instead of raw VertexStore writes -- ShapeComponentOps.instances_intersecting_vertex_set matches
## because the whole (and only) face is selected.
func test_shape_mode_drag_of_whole_shape_instance_moves_via_offset() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, fid, true)
	var inst := ShapeComponentOps.add_shape_instance(doc, fid)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	edit.set_mode(EditTool.Mode.SHAPE)
	var center := Vector2i(9, 9)  # instance's own center: master center (8,8) + default anchor's (1,1) part
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	edit.on_dragged(Vector2i(12, 11))  # delta (3, 2)
	edit.on_released(Vector2i(12, 11))
	assert_eq(doc.faces.get_face(inst).instance_offset, Vector2(10, 9))


## Layer mode, dragging a whole layer-instance's tree, redirects into LayerData.instance_offset.
func test_layer_mode_drag_of_whole_layer_instance_moves_via_offset() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var master := doc.layers.add("head")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)  # corners (6,6)-(10,10)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	edit.set_mode(EditTool.Mode.LAYER)
	var center := Vector2i(9, 9)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	edit.on_dragged(Vector2i(14, 4))  # delta (5, -5)
	edit.on_released(Vector2i(14, 4))
	assert_eq(doc.layers.get_layer(inst).instance_offset, Vector2(12, 2))


## Dragging only PART of a multi-face layer-instance's tree (its root's own face, not the whole
## tree) still redirects that face's own vertices into instance_offset -- instances_intersecting_
## vertex_set matches on any overlap, not just a whole/exact selection, so this no longer falls
## through to the raw-write path the way an exact-match-only check used to (that used to make the
## instance's own face silently snap back on resync -- see .claude/docs/COMPONENTS.md "Moving an
## instance"). Selection is seeded directly (bypassing on_pressed's Picker hit-test) since the
## instance visually overlaps its own master at the default (1,1) offset -- this isolates the
## intersecting-vertex-set redirect itself from picking ambiguity, same reasoning
## editor_shell_test.gd's own nudge equivalent already applies (nudge never picks at all).
func test_dragging_partial_layer_instance_selection_moves_via_offset() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var master := doc.layers.add("head")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)
	var sub := doc.layers.add_sub_layer(master, "eye")
	TopologyOps.add_default_shape(doc, Vector2i(20, 8), 1, sub, Color.BLUE)
	ComponentOps.set_component_master(doc, master, true)
	var inst := ComponentOps.add_instance(doc, master)  # default anchor = bbox min (6,6) + (1,1) = (7,7)
	var inst_root_fid: int = doc.faces.ids_in_layer(inst)[0]
	edit.set_mode(EditTool.Mode.LAYER)
	var comp := TopologyQueries.layer_component(doc, inst)  # just the root's own face, not the sub
	for v in comp["vertices"]:
		sel.add(SelectionModel.Kind.VERTEX, int(v))
	for e in comp["edges"]:
		sel.add(SelectionModel.Kind.EDGE, int(e))
	for f in comp["faces"]:
		sel.add(SelectionModel.Kind.FACE, int(f))
	edit._press_cell = Vector2i(9, 9)
	edit._begin_move_from_selection()
	edit.on_dragged(Vector2i(15, 15))  # delta (6, 6)
	edit.on_released(Vector2i(15, 15))
	assert_eq(doc.layers.get_layer(inst).instance_offset, Vector2(13, 13))


## Reproduces the reported bug directly: Layer mode dragging a WHOLE layer that holds a plain shape
## and a Shape Component Instance TOGETHER (e.g. a "nose" layer with an L/R pair plus a couple of
## mirrored instance shapes) used to leave the instance shape behind while every other shape in the
## layer moved -- the instance's own vertices were part of the mixed selection's raw VertexStore
## write, same as the plain shape's, but the very next resync (same frame, via emit_live_change)
## silently reverted just the instance's portion back to its old anchor since nothing had told it
## to move. Now the instance's own overlap with the drag is detected and its instance_offset is
## bumped by the same delta, so it translates along with the rest of the layer instead.
func test_layer_mode_drag_of_mixed_layer_moves_shape_instance_too() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var master_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, master_fid, true)
	var inst_fid := ShapeComponentOps.add_shape_instance(doc, master_fid)  # default anchor (7,7)
	TopologyOps.add_default_shape(doc, Vector2i(20, 8), 2, layer, Color.BLUE)  # unrelated plain shape, same layer
	var inst_before := doc.vertices.get_pos(int(doc.faces.get_face(inst_fid).loop[0]))
	edit.set_mode(EditTool.Mode.LAYER)
	var pick := Vector2i(20, 8)  # click the plain shape -- Layer mode selects/drags the WHOLE layer's component
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(pick))
	edit.on_pressed(pick, false)
	edit.on_dragged(Vector2i(23, 11))  # delta (3, 3)
	edit.on_released(Vector2i(23, 11))
	assert_eq(doc.faces.get_face(inst_fid).instance_offset, Vector2(10, 10))
	assert_eq(doc.vertices.get_pos(int(doc.faces.get_face(inst_fid).loop[0])), inst_before + Vector2(3, 3))


## Bug: a Component/Shape-Component instance's geometry is self-healing every resync tick (see
## .claude/docs/COMPONENTS.md) -- any handle a Vertex/Edge/Curve-mode press grabbed on it would just
## get silently reverted next tick, so it must never be pickable there in the first place. Shape
## mode is the sanctioned way to move a whole instance (its offset, not its shape -- see
## test_shape_mode_drag_of_whole_shape_instance_moves_via_offset above) and is deliberately exempt.
func test_vertex_mode_press_on_shape_instance_vertex_falls_through_to_box_select() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var master_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, master_fid, true)
	ShapeComponentOps.add_shape_instance(doc, master_fid)  # default anchor (7,7)
	edit.set_mode(EditTool.Mode.VERTEX)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(7, 7)))  # right on the instance's own corner
	assert_eq(edit._pick()["kind"], Picker.NONE)


## Same bug, Edge mode: pressing on one of the instance's own edges must not select/drag it either.
func test_edge_mode_press_on_shape_instance_edge_falls_through_to_box_select() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var master_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, master_fid, true)
	ShapeComponentOps.add_shape_instance(doc, master_fid)  # default anchor (7,7)
	edit.set_mode(EditTool.Mode.EDGE)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(7, 7)))  # right on the instance's own corner
	assert_eq(edit._pick()["kind"], Picker.NONE)


## Same bug, Curve mode: hovering an instance's own edge must never show a bend handle for it.
func test_curve_mode_hover_shows_no_handle_on_shape_instance_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var master_fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, layer, Color.RED)  # corners (6,6)-(10,10)
	ShapeComponentOps.set_shape_component_master(doc, master_fid, true)
	ShapeComponentOps.add_shape_instance(doc, master_fid)  # default anchor (7,7)
	edit.set_mode(EditTool.Mode.CURVE)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(7, 7)))  # right on the instance's own corner
	edit.on_hover(Vector2i(7, 7))
	assert_eq(canvas.curve_handle_edge_id(), -1)


## Same bug, layer-level instance: a Vertex-mode press on one of its cloned vertices must also fall
## through, not just the shape-level (single-face) version above.
func test_vertex_mode_press_on_layer_instance_vertex_falls_through_to_box_select() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var master := doc.layers.add("head")
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 2, master, Color.RED)  # corners (6,6)-(10,10)
	ComponentOps.set_component_master(doc, master, true)
	ComponentOps.add_instance(doc, master)  # default anchor (7,7)
	edit.set_mode(EditTool.Mode.VERTEX)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(7, 7)))  # right on the instance's own corner
	assert_eq(edit._pick()["kind"], Picker.NONE)


## --- ctx.curve_default_kind (CurveKindPanel's "what does a new bend become") ---------------------

## The drag itself is unchanged either way -- a STRAIGHT edge only ever exposes its one chord-
## midpoint handle -- so the default is applied on release, by degree-elevating the QUAD the drag
## produced. The elevation is exact, so the released curve is the one that was on screen mid-drag.
func test_curve_default_kind_cubic_upgrades_a_fresh_bend_on_release() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	ctx.curve_default_kind = EdgeData.CurveKind.CUBIC
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	var pa := Vector2(4, 4)
	var pb := Vector2(12, 4)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	edit.on_pressed(mid, false)
	var dragged_to := Vector2i(8, 1)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(dragged_to))
	edit.on_dragged(dragged_to)
	# Mid-drag it is still the ordinary one-handle QUAD every bend has always started as.
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)
	var mid_drag := e.sample(pa, pb, 16)
	edit.on_released(dragged_to)
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	var after := e.sample(pa, pb, 16)
	for i in mid_drag.size():
		assert_lt(mid_drag[i].distance_to(after[i]), 0.0001)
	assert_eq(e.handle_points(pa, pb).size(), 2)  # and it now has both endpoint handles
	# Still one undo step: the upgrade rides inside the drag's own already-open change, so a single
	# undo goes all the way back to the straight edge rather than parking on an intermediate QUAD.
	doc.restore(ctx.history.undo(ctx.make_entry())["doc"])
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)
	assert_false(ctx.history.can_undo())


func test_curve_default_kind_quad_leaves_a_fresh_bend_alone() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	assert_eq(ctx.curve_default_kind, EdgeData.CurveKind.QUAD)  # the long-standing behavior is the default
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	edit.on_pressed(mid, false)
	var dragged_to := Vector2i(8, 1)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(dragged_to))
	edit.on_dragged(dragged_to)
	edit.on_released(dragged_to)
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.QUAD)
	assert_eq(doc.edges.get_edge(eid).cp1, Vector2(0, -3))


## The upgrade only ever fires for a bend that started from STRAIGHT -- dragging an existing QUAD's
## handle must leave it a QUAD, whatever the default says.
func test_curve_default_kind_cubic_does_not_retype_an_existing_quad() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	ctx.curve_default_kind = EdgeData.CurveKind.CUBIC
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)
	var handle := Vector2i(8, 2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(handle))
	edit.on_hover(handle)
	edit.on_pressed(handle, false)
	var dragged_to := Vector2i(8, 1)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(dragged_to))
	edit.on_dragged(dragged_to)
	edit.on_released(dragged_to)
	assert_eq(e.curve, EdgeData.CurveKind.QUAD)


## --- cycle_curve_kind now spans a multi-edge selection and converts rather than jumping ----------

func test_cycle_curve_kind_advances_every_selected_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(8, 0))
	var v3 := doc.vertices.add(Vector2i(16, 0))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	sel.select_only(SelectionModel.Kind.EDGE, e1)
	sel.add(SelectionModel.Kind.EDGE, e2)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(e1).curve, EdgeData.CurveKind.QUAD)
	assert_eq(doc.edges.get_edge(e2).curve, EdgeData.CurveKind.QUAD)


## A mixed selection has no "current" kind to advance from, so the cycle restarts at STRAIGHT --
## the one kind that means the same thing for every edge in it.
func test_cycle_curve_kind_restarts_at_straight_for_a_mixed_selection() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(8, 0))
	var v3 := doc.vertices.add(Vector2i(16, 0))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	doc.edges.get_edge(e2).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(e2).cp1 = Vector2(0, 3)
	sel.select_only(SelectionModel.Kind.EDGE, e1)
	sel.add(SelectionModel.Kind.EDGE, e2)
	edit.curve.cycle_kind()
	assert_eq(doc.edges.get_edge(e1).curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(doc.edges.get_edge(e2).curve, EdgeData.CurveKind.STRAIGHT)


## The whole point of routing through set_edges_curve_kind: QUAD -> CUBIC must keep the bow, where
## a raw `curve` flip reinterprets cp1's anchor in place and makes the curve jump.
func test_cycle_curve_kind_converts_control_points_rather_than_jumping() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 5)
	var before := e.sample(Vector2(0, 0), Vector2(10, 0), 16)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.cycle_kind()
	assert_eq(e.curve, EdgeData.CurveKind.CUBIC)
	var after := e.sample(Vector2(0, 0), Vector2(10, 0), 16)
	for i in before.size():
		assert_lt(before[i].distance_to(after[i]), 0.0001)


## --- grabbing a handle selects its edge ---------------------------------------------------------

## Regression: handles are shown for the merely-HOVERED edge too (_curve_handle_target), so bending
## an unselected edge used to leave nothing selected -- the handles vanished the moment the cursor
## left the chord after release, and the edge lost its selection highlight. It read as the bend
## deselecting the curve.
func test_grabbing_a_handle_selects_its_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	sel.clear()
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)  # handles show for the hovered edge even though nothing is selected
	edit.on_pressed(mid, false)
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [eid])
	var dragged_to := Vector2i(8, 1)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(dragged_to))
	edit.on_dragged(dragged_to)
	edit.on_released(dragged_to)
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [eid])  # still selected after the bend


## Grabbing one handle of a multi-edge selection must not collapse it to that one edge -- the user
## selected a run of edges deliberately, and a Mirror Ends / kind change should still hit them all.
func test_grabbing_a_handle_keeps_an_existing_multi_edge_selection() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var v3 := doc.vertices.add(Vector2i(20, 4))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	sel.select_only(SelectionModel.Kind.EDGE, e1)
	sel.add(SelectionModel.Kind.EDGE, e2)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	edit.on_hover(mid)
	edit.on_pressed(mid, false)
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 2)


## --- mirror_curve_to_other_end (the Curve panel's Mirror Ends button) ----------------------------

## Bends the `b`-side handle, then mirrors: the source slot is the one last dragged, so the bow
## travels b -> a, not the default a -> b.
func test_mirror_curve_to_other_end_copies_the_last_dragged_slot() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(2, 0)
	e.cp2 = Vector2(-2, 0)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	# grab and drag slot 1's handle (at pb + cp2 = (10, 4)) up by 3
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(10, 4)))
	edit.on_hover(Vector2i(10, 4))
	edit.on_pressed(Vector2i(10, 4), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(10, 1)))
	edit.on_dragged(Vector2i(10, 1))
	edit.on_released(Vector2i(10, 1))
	assert_eq(e.cp2, Vector2(-2, -3))
	assert_eq(edit.curve.last_bend_slot_for(sel.of_kind(SelectionModel.Kind.EDGE)), 1)
	edit.curve.mirror_to_other_end()
	assert_eq(e.cp1, Vector2(2, -3))  # mirrored back onto the `a` side


## With nothing dragged yet, the direction is the predictable a -> b.
func test_mirror_curve_to_other_end_defaults_to_slot_zero() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, -4)
	e.cp2 = Vector2(9, 9)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.mirror_to_other_end()
	assert_eq(e.cp2, Vector2(-3, -4))


## Nothing to mirror onto: a non-CUBIC selection must not even open an undo step.
func test_mirror_curve_to_other_end_noop_on_a_quad_selection() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, 4)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.mirror_to_other_end()
	assert_eq(e.cp2, Vector2.ZERO)
	assert_false(ctx.history.can_undo())


func test_mirror_curve_to_other_end_noop_outside_curve_mode() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	edit.set_mode(EditTool.Mode.EDGE)
	var v1 := doc.vertices.add(Vector2i(0, 0))
	var v2 := doc.vertices.add(Vector2i(10, 0))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.CUBIC
	e.cp1 = Vector2(3, -4)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.mirror_to_other_end()
	assert_eq(e.cp2, Vector2.ZERO)


## --- ctx.curve_angle_snap (CurveKindPanel's Snap Handle Angle checkbox) --------------------------

## Opt-in: off by default, a bend handle drag still always rounds to the decimal grid (regression
## on every other curve-handle-drag test in this file, which all run with the default).
func test_curve_angle_snap_defaults_off() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	assert_false(ctx.curve_angle_snap)


## When on, a QUAD handle's angle around its own anchor (the chord midpoint) rounds to the nearest
## ctx.handle_angle_snap_deg (15° default), preserving its exact distance from that anchor -- same
## idiom GradientHandleTool's p1 handle uses around p0.
func test_curve_handle_drag_snaps_to_angle_when_curve_angle_snap_on() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	ctx.curve_angle_snap = true
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)  # arbitrary starting bow, just so the handle isn't sitting on its anchor
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var anchor := Vector2(8, 4)  # chord midpoint
	var handle_start := anchor + e.cp1
	canvas.set_cursor_for_test(_screen_for(handle_start))
	edit.on_hover(Vector2i(8, 2))
	edit.on_pressed(Vector2i(8, 2), false)
	# 12° at radius 4 from the anchor -- nearest 15° multiple is 15°.
	var target := anchor + Vector2(cos(deg_to_rad(12.0)), sin(deg_to_rad(12.0))) * 4.0
	canvas.set_cursor_for_test(_screen_for(target))
	edit.on_dragged(Vector2i(12, 4))
	edit.on_released(Vector2i(12, 4))
	assert_true(is_equal_approx(e.cp1.angle(), deg_to_rad(15.0)))
	assert_true(is_equal_approx(e.cp1.length(), 4.0))


## ctx.handle_angle_snap_deg is the shared, adjustable increment -- a different value actually
## changes what the drag rounds to.
func test_curve_handle_drag_snaps_to_the_configured_increment() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	ctx.curve_angle_snap = true
	ctx.handle_angle_snap_deg = 5.0
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	var anchor := Vector2(8, 4)
	canvas.set_cursor_for_test(_screen_for(anchor + e.cp1))
	edit.on_hover(Vector2i(8, 2))
	edit.on_pressed(Vector2i(8, 2), false)
	# 12° at radius 4 -- nearest 5° multiple is 10° (would be 15° at the default 15° increment).
	var target := anchor + Vector2(cos(deg_to_rad(12.0)), sin(deg_to_rad(12.0))) * 4.0
	canvas.set_cursor_for_test(_screen_for(target))
	edit.on_dragged(Vector2i(12, 4))
	edit.on_released(Vector2i(12, 4))
	assert_true(is_equal_approx(e.cp1.angle(), deg_to_rad(10.0)))


## A selected edge's bend handles must stay on screen even while the cursor wanders over some other
## curve -- hovering the neighbour used to swap the overlay's single edge out and blank them.
func test_curve_mode_selected_edge_keeps_handles_while_hovering_another_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var a1 := doc.vertices.add(Vector2i(4, 4))
	var a2 := doc.vertices.add(Vector2i(12, 4))
	var kept := doc.edges.add(a1, a2, layer)
	var b1 := doc.vertices.add(Vector2i(4, 10))
	var b2 := doc.vertices.add(Vector2i(12, 10))
	var other := doc.edges.add(b1, b2, layer)
	sel.select_only(SelectionModel.Kind.EDGE, kept)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 10)))
	edit.on_hover(Vector2i(8, 10))
	assert_eq(canvas.curve_handle_edge_id(), other)  # hovered edge still wins as the primary
	assert_true(canvas.curve_handle_scope_ids().has(kept))  # ...but the selected one is still drawn
	assert_true(canvas.curve_handle_scope_ids().has(other))


## And its handle stays grabbable there too -- a handle you can see is a handle you can drag.
func test_curve_mode_can_grab_selected_edge_handle_while_hovering_another_edge() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var a1 := doc.vertices.add(Vector2i(4, 4))
	var a2 := doc.vertices.add(Vector2i(12, 4))
	var kept := doc.edges.add(a1, a2, layer)
	var b1 := doc.vertices.add(Vector2i(4, 10))
	var b2 := doc.vertices.add(Vector2i(12, 10))
	doc.edges.add(b1, b2, layer)
	sel.select_only(SelectionModel.Kind.EDGE, kept)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 10)))
	edit.on_hover(Vector2i(8, 10))  # hovering the other edge pins `kept`'s handles
	canvas.set_cursor_for_test(_screen_for(Vector2(8, 4)))  # `kept`'s straight-edge handle: its chord midpoint
	edit.on_pressed(Vector2i(8, 4), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(8, 1)))
	edit.on_dragged(Vector2i(8, 1))
	edit.on_released(Vector2i(8, 1))
	var e := doc.edges.get_edge(kept)
	assert_true(e.curve != EdgeData.CurveKind.STRAIGHT)


## Pins follow the selection even with no mouse movement (Layers-panel select, Esc, Select All) --
## editor_shell drives this from _on_selection_changed.
func test_curve_mode_refresh_curve_handles_tracks_selection_without_hover() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, layer)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	edit.curve.refresh_handles()
	assert_true(canvas.curve_handle_scope_ids().has(eid))
	sel.clear()
	edit.curve.refresh_handles()
	assert_eq(canvas.curve_handle_scope_ids(), [] as Array[int])


## --- middle-click cycles the hovered edge's curve kind (CurveHandleGesture.cycle_kind_at_cursor) -----

func test_middle_click_cycles_curve_kind_of_the_edge_under_the_cursor() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	assert_true(edit.curve.cycle_kind_at_cursor())
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.QUAD)
	assert_true(edit.curve.cycle_kind_at_cursor())
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.CUBIC)
	assert_true(edit.curve.cycle_kind_at_cursor())
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)


## The clicked edge is the target regardless of what's selected, and the selection is left intact --
## so retyping a neighbour mid-edit can't collapse a multi-edge selection.
func test_middle_click_cycle_ignores_and_preserves_the_selection() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	var layer := doc.layers.order()[0]
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var v3 := doc.vertices.add(Vector2i(12, 12))
	var e1 := doc.edges.add(v1, v2, layer)
	var e2 := doc.edges.add(v2, v3, layer)
	sel.select_only(SelectionModel.Kind.EDGE, e2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(6, 4)))  # on e1, away from e2
	assert_true(edit.curve.cycle_kind_at_cursor())
	assert_eq(doc.edges.get_edge(e1).curve, EdgeData.CurveKind.QUAD)
	assert_eq(doc.edges.get_edge(e2).curve, EdgeData.CurveKind.STRAIGHT)
	assert_eq(sel.of_kind(SelectionModel.Kind.EDGE), [e2] as Array[int])


## A middle-click that lands on nothing (or in any non-Curve mode) is not consumed, so the shell's
## own hide gesture still gets the click.
func test_middle_click_cycle_noop_off_edge_and_outside_curve_mode() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(40, 40)))  # empty canvas
	assert_false(edit.curve.cycle_kind_at_cursor())
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(8, 4)))    # on the top edge...
	edit.set_mode(EditTool.Mode.EDGE)                                        # ...but not in Curve mode
	assert_false(edit.curve.cycle_kind_at_cursor())
	for eid in doc.edges.ids():
		assert_false(doc.edges.get_edge(eid).is_curved())


## One undo step per middle-click: the whole cycle is a normal begin_change/end_change pair.
func test_middle_click_cycle_is_one_undo_step() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.CURVE)
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var mid := Vector2i(8, 4)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(mid))
	var eid: int = canvas.pick_at_cursor_mode(EditTool.Mode.CURVE)["id"]
	assert_true(edit.curve.cycle_kind_at_cursor())
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.QUAD)
	doc.restore(ctx.history.undo(ctx.make_entry())["doc"])
	assert_eq(doc.edges.get_edge(eid).curve, EdgeData.CurveKind.STRAIGHT)
	assert_false(ctx.history.can_undo())


## --- ctx.curve_handle_decimal_grid (CurveKindPanel's Snap Handle Grid checkbox) -------------------

## On by default: a bend handle drag has always rounded to the nearest 0.1 cell, and the checkbox
## ships reflecting that (every other curve-handle-drag test in this file relies on it).
func test_curve_handle_decimal_grid_defaults_on() -> void:
	var s := _setup()
	var ctx: ToolContext = s["ctx"]
	assert_true(ctx.curve_handle_decimal_grid)


## Off, a handle lands wherever the cursor is -- the only way to place one off the 0.1 grid.
func test_curve_handle_drag_skips_grid_rounding_when_turned_off() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	ctx.curve_handle_decimal_grid = false
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	canvas.set_cursor_for_test(_screen_for(Vector2(8, 2)))  # the handle, at the chord midpoint + cp1
	edit.on_hover(Vector2i(8, 2))
	edit.on_pressed(Vector2i(8, 2), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.0, 1.77)))
	edit.on_dragged(Vector2i(8, 2))
	edit.on_released(Vector2i(8, 2))
	assert_true(is_equal_approx(e.cp1.y, -2.23))


## On (the default), the same drag rounds to the nearest 0.1 cell.
func test_curve_handle_drag_rounds_to_the_decimal_grid_when_on() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.CURVE)
	ctx.curve_handle_decimal_grid = true
	var v1 := doc.vertices.add(Vector2i(4, 4))
	var v2 := doc.vertices.add(Vector2i(12, 4))
	var eid := doc.edges.add(v1, v2, doc.layers.order()[0])
	var e := doc.edges.get_edge(eid)
	e.curve = EdgeData.CurveKind.QUAD
	e.cp1 = Vector2(0, -2)
	sel.select_only(SelectionModel.Kind.EDGE, eid)
	canvas.set_cursor_for_test(_screen_for(Vector2(8, 2)))
	edit.on_hover(Vector2i(8, 2))
	edit.on_pressed(Vector2i(8, 2), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.0, 1.77)))
	edit.on_dragged(Vector2i(8, 2))
	edit.on_released(Vector2i(8, 2))
	assert_true(is_equal_approx(e.cp1.y, -2.2))


## A box select over many shapes commits the whole union with ONE `changed` emission -- a per-id
## add() loop re-ran EditorShell's whole selection-changed cascade once per id, which on a large
## converted asset overflowed Godot's message queue and crashed the app (2026-09-22).
func test_shape_mode_box_select_over_many_shapes_emits_changed_once() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.SHAPE)
	for i in 5:
		TopologyOps.add_default_shape(doc, Vector2i(4 + i * 5, 8), 1, doc.layers.order()[0], Color.RED)
	var emits: Array[bool] = []
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(0, 0)))
	edit.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(31, 31)))
	edit.on_dragged(Vector2i(31, 31))
	sel.changed.connect(func() -> void: emits.append(true))
	edit.on_released(Vector2i(31, 31))
	assert_size(sel.of_kind(SelectionModel.Kind.FACE), 5)
	assert_eq(emits.size(), 1)


## A press arms the move but defers the alignment-candidate scan (it walks the whole scope) until the
## drag actually moves -- a plain Shift+click adding a shape to the selection never pays for it.
func test_press_defers_align_candidates_until_the_drag_moves() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	edit.set_mode(EditTool.Mode.SHAPE)
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, ctx.active_layer, Color.RED)
	TopologyOps.add_default_shape(doc, Vector2i(20, 4), 2, ctx.active_layer, Color.RED)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	assert_true(edit._align.pending)
	assert_empty(edit._align.candidates)
	edit.on_dragged(Vector2i(5, 4))
	assert_false(edit._align.pending)
	assert_eq(edit._align.candidates.size(), 4, "the other square's corners, on the active layer")
	edit.on_released(Vector2i(5, 4))


# --- Session log (.claude/docs/SESSION_LOG.md "Toolbar coverage") ------------------------------

const LogCapture := preload("res://tests/framework/log_capture.gd")


func test_a_committed_drag_logs_one_move_line_and_its_ids_at_verbose() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	var v0 := int(doc.faces.get_face(fid).loop[0])
	LogCapture.start(true)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_dragged(Vector2i(6, 5))
	edit.on_dragged(Vector2i(10, 10))
	edit.on_released(Vector2i(10, 10))
	assert_eq(LogCapture.lines("[edit] move"), PackedStringArray([
		"[edit] move VERTEX v=1 d=6,6", "[edit] move v=v%d" % v0]))
	LogCapture.stop()


func test_a_press_without_a_drag_logs_no_move() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, doc.layers.order()[0], Color.RED)
	LogCapture.start()
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(4, 4)))
	edit.on_pressed(Vector2i(4, 4), false)
	edit.on_released(Vector2i(4, 4))
	assert_empty(LogCapture.lines("[edit] move"))
	LogCapture.stop()


# --- Outline mode: select-only, picking whole shapes or (outline_layers) whole layers ----------------------

func test_outline_mode_resolves_to_shape_or_layer_and_every_other_mode_is_its_own_unit() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	edit.set_mode(EditTool.Mode.OUTLINE)
	assert_eq(edit.unit(), EditTool.Mode.SHAPE)
	edit.outline_layers = true
	assert_eq(edit.unit(), EditTool.Mode.LAYER)
	edit.set_mode(EditTool.Mode.VERTEX)
	assert_eq(edit.unit(), EditTool.Mode.VERTEX, "outline_layers only means something in Outline mode")
	assert_eq(edit.mode, EditTool.Mode.VERTEX)


func test_outline_mode_click_selects_the_whole_shape_and_a_drag_moves_nothing() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.OUTLINE)
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED)
	var v0 := int(doc.faces.get_face(fid_a).loop[0])
	var before := doc.vertices.get_pos(v0)
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	assert_eq(sel.of_kind(SelectionModel.Kind.FACE), [fid_a])
	assert_size(sel.of_kind(SelectionModel.Kind.EDGE), 4)
	edit.on_dragged(Vector2i(14, 14))
	edit.on_released(Vector2i(14, 14))
	assert_eq(doc.vertices.get_pos(v0), before, "Outline mode only selects")
	assert_false(sel.has(SelectionModel.Kind.FACE, fid_b))


func test_outline_mode_with_layers_selects_every_shape_of_the_layer() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.OUTLINE)
	edit.outline_layers = true
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED)
	var center := Vector2i(8, 8)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(center))
	edit.on_pressed(center, false)
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_a))
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_b))
	var v0 := int(doc.faces.get_face(fid_a).loop[0])
	var before := doc.vertices.get_pos(v0)
	edit.on_dragged(Vector2i(14, 14))
	edit.on_released(Vector2i(14, 14))
	assert_eq(doc.vertices.get_pos(v0), before)


func test_outline_mode_box_select_follows_the_unit() -> void:
	var s := _setup()
	var edit: EditTool = s["edit"]
	var doc: AssetDocument = s["doc"]
	var sel: SelectionModel = s["sel"]
	var canvas: CanvasView = s["canvas"]
	edit.set_mode(EditTool.Mode.OUTLINE)
	var layer := doc.layers.order()[0]
	var fid_a := TopologyOps.add_default_shape(doc, Vector2i(8, 8), 4, layer, Color.RED)
	var fid_b := TopologyOps.add_default_shape(doc, Vector2i(24, 8), 4, layer, Color.RED)
	# A marquee over shape A only (empty space press, drag across it): Shape unit picks that shape, never B.
	var start := Vector2i(2, 2)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(start))
	edit.on_pressed(start, false)
	canvas.set_cursor_for_test(canvas.view_cell_to_screen(Vector2i(12, 12)))
	edit.on_dragged(Vector2i(12, 12))
	edit.on_released(Vector2i(12, 12))
	assert_true(sel.has(SelectionModel.Kind.FACE, fid_a))
	assert_false(sel.has(SelectionModel.Kind.FACE, fid_b))
