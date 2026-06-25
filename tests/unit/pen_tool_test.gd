extends "res://tests/framework/test_case.gd"
## PenTool: places points + connects edges; closing the loop adds the closing edge but no fill.
## Runs with ctx.canvas == null (preview calls are null-guarded).


func _ctx() -> ToolContext:
	var ctx := ToolContext.new()
	ctx.doc = AssetDocument.new()
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	ctx.active_layer = ctx.doc.layers.order()[0]
	ctx.color = Color.RED
	ctx.width = 2
	return ctx


func test_pen_creates_points_and_edges() -> void:
	var ctx := _ctx()
	var pen := PenTool.new(ctx)
	pen.on_pressed(Vector2i(0, 0), false)
	pen.on_pressed(Vector2i(2, 0), false)
	pen.on_pressed(Vector2i(2, 2), false)
	assert_eq(ctx.doc.vertices.size(), 3)
	assert_eq(ctx.doc.edges.size(), 2)
	assert_eq(ctx.doc.faces.size(), 0)


func test_pen_closes_outline_without_fill() -> void:
	var ctx := _ctx()
	var pen := PenTool.new(ctx)
	pen.on_pressed(Vector2i(0, 0), false)
	pen.on_pressed(Vector2i(2, 0), false)
	pen.on_pressed(Vector2i(2, 2), false)
	pen.on_pressed(Vector2i(0, 0), false)  # back to start -> closing edge
	assert_eq(ctx.doc.edges.size(), 3)
	assert_eq(ctx.doc.faces.size(), 0)


func test_pen_one_undo_per_stroke() -> void:
	var ctx := _ctx()
	var pen := PenTool.new(ctx)
	pen.on_pressed(Vector2i(0, 0), false)
	pen.on_pressed(Vector2i(2, 0), false)
	pen.on_pressed(Vector2i(2, 2), false)
	var snap := ctx.history.undo(ctx.doc.snapshot())
	ctx.doc.from_json(snap)
	assert_eq(ctx.doc.vertices.size(), 0)  # whole stroke undone at once
	assert_eq(ctx.doc.edges.size(), 0)
