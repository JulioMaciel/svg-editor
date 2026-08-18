extends "res://tests/framework/node_test_case.gd"
## LineTool: click-chain creation of a closed ribbon-shape FACE (2 width vertices per clicked
## point, offset ±1 unit perpendicular to the local path direction -- see
## TopologyOps.add_line_shape/ribbon_loop_points), fixed black fill default; right-click undoes a
## point, Esc abandons, Enter/click-on-last-point/deactivate commits.


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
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
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "line": LineTool.new(ctx)}


func test_press_appends_points_without_writing_model() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	assert_eq(doc.vertices.size(), 0)  # nothing committed until finish
	assert_eq(doc.edges.size(), 0)


func test_hover_shows_line_preview_after_first_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.has_line_preview())
	line.on_pressed(Vector2i(0, 0), false)
	assert_true(canvas.has_line_preview())
	line.on_hover(Vector2i(2, 2))
	assert_true(canvas.has_line_preview())


func test_pressing_last_point_again_finishes_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.on_pressed(Vector2i(1, 0), false)  # same cell as last placed point -> finish
	assert_eq(doc.vertices.size(), 4)  # 2 clicked points * 2 width vertices each
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.size(), 1)
	assert_false(canvas.has_line_preview())


func test_confirm_commits_chain_as_one_undo_step() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(2, 0), false)
	line.on_pressed(Vector2i(2, 2), false)
	line.confirm()
	assert_eq(doc.vertices.size(), 6)  # 3 clicked points * 2 width vertices each
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.size(), 1)
	assert_true(ctx.history.can_undo())
	ctx.history.undo(doc.snapshot())
	assert_false(ctx.history.can_undo())  # exactly one entry was pushed for the whole chain


func test_confirm_with_fewer_than_two_points_creates_nothing() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.confirm()
	assert_eq(doc.vertices.size(), 0)


func test_secondary_undoes_last_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.on_secondary(Vector2i(1, 0))
	line.on_pressed(Vector2i(0, 0), false)  # back to the only remaining point -> finish (1 point = no-op)
	assert_eq(doc.vertices.size(), 0)


func test_cancel_abandons_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.cancel()
	assert_false(canvas.has_line_preview())
	line.confirm()  # nothing left to commit
	assert_eq(doc.vertices.size(), 0)


func test_deactivate_commits_in_progress_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.deactivate()
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.size(), 1)


## Regression: drawing a new line while an unrelated shape is focused in the Layers panel used to
## leave the new line's own vertices out of CanvasView's edit-focus scope entirely (a stale snapshot
## from before this chain existed) -- unpickable from the moment it's drawn. Same bug class as
## AddShapeTool's and EditTool's edge-insert fix.
func test_finish_keeps_new_line_in_scope_when_another_shape_focused() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var other_fid := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, other_fid)
	var other_verts: Array[int] = []
	for v in comp["vertices"]:
		other_verts.append(int(v))
	canvas.set_edit_focus(other_verts)  # as if the OTHER shape's row was clicked in the Layers panel
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.confirm()
	for id in doc.vertices.ids():
		if not other_verts.has(id):
			assert_true(canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, id))  # the new line's own vertex


## New lines always fill solid black -- the tool's own fixed default (a Border can be added
## afterward via the Layers panel, same as any other shape).
func test_finish_uses_fixed_black_fill_default() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.confirm()
	assert_eq(doc.faces.size(), 1)
	for fid in doc.faces.ids():
		assert_eq(doc.faces.get_face(fid).fill, Color.BLACK)


## Each clicked point's two width vertices sit exactly ±1 grid unit perpendicular to the segment
## direction -- a horizontal segment's normal is vertical, so a straight 2-point chain along the
## x-axis produces a rectangle 2 units tall.
func test_straight_segment_offsets_perpendicular_by_one_unit() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(4, 0), false)
	line.confirm()
	var ys: Array = []
	for id in doc.vertices.ids():
		ys.append(doc.vertices.get_pos(id).y)
	ys.sort()
	assert_eq(ys[0], -1.0)
	assert_eq(ys[ys.size() - 1], 1.0)
