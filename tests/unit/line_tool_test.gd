extends "res://tests/framework/node_test_case.gd"
## LineTool: click-chain creation of an open polyline (no face), linking the active border style;
## right-click undoes a point, Esc abandons, Enter/click-on-last-point/deactivate commits.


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
	ctx.stroke_color = Color.WHITE
	ctx.width = 2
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
	assert_eq(doc.vertices.size(), 2)
	assert_eq(doc.edges.size(), 1)
	assert_eq(doc.faces.size(), 0)
	assert_false(canvas.has_line_preview())


func test_confirm_commits_chain_as_one_undo_step() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.on_pressed(Vector2i(1, 1), false)
	line.confirm()
	assert_eq(doc.vertices.size(), 3)
	assert_eq(doc.edges.size(), 2)
	assert_eq(doc.faces.size(), 0)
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
	assert_eq(doc.vertices.size(), 2)
	assert_eq(doc.edges.size(), 1)


## New line edges link the active border style and take its resolved color/width, same as
## AddShapeTool's shapes.
func test_finish_links_active_border_style_to_edges() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	ctx.border_style = 7
	ctx.stroke_color = Color.GREEN
	ctx.width = 5
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.confirm()
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_eq(e.style, 7)
		assert_eq(e.stroke, Color.GREEN)
		assert_eq(e.width, 5)
