extends "res://tests/framework/test_case.gd"
## FaceTool: places points (no edges) and fills a face when the loop closes on the start vertex.


func _ctx() -> ToolContext:
	var ctx := ToolContext.new()
	ctx.doc = AssetDocument.new()
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	ctx.active_layer = ctx.doc.layers.order()[0]
	ctx.color = Color.GREEN
	ctx.width = 2
	return ctx


func test_face_fills_on_close() -> void:
	var ctx := _ctx()
	var ft := FaceTool.new(ctx)
	ft.on_pressed(Vector2i(0, 0), false)
	ft.on_pressed(Vector2i(3, 0), false)
	ft.on_pressed(Vector2i(3, 3), false)
	ft.on_pressed(Vector2i(0, 0), false)  # close
	assert_eq(ctx.doc.faces.size(), 1)
	assert_eq(ctx.doc.edges.size(), 0)
	var fid := ctx.doc.faces.ids()[0]
	assert_eq(ctx.doc.faces.get_face(fid).loop.size(), 3)


func test_face_needs_three_points() -> void:
	var ctx := _ctx()
	var ft := FaceTool.new(ctx)
	ft.on_pressed(Vector2i(0, 0), false)
	ft.on_pressed(Vector2i(2, 0), false)
	ft.on_pressed(Vector2i(0, 0), false)  # only 2 distinct points -> no close
	assert_eq(ctx.doc.faces.size(), 0)
