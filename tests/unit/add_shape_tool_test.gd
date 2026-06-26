extends "res://tests/framework/node_test_case.gd"
## AddShapeTool: a click drops a default square + emits shape_added; while active it previews a ghost
## square at the cursor (set on activate/hover, cleared on deactivate). Uses a mounted CanvasView.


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
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "add": AddShapeTool.new(ctx)}


func test_hover_shows_square_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.has_shape_preview())
	add.on_hover(Vector2i(8, 8))
	assert_true(canvas.has_shape_preview())


func test_activate_previews_and_deactivate_clears() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.activate()
	assert_true(canvas.has_shape_preview())  # preview appears at the cursor as soon as the tool is picked
	add.deactivate()
	assert_false(canvas.has_shape_preview())


func test_press_adds_shape_and_emits() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	var emitted := [false]
	add.shape_added.connect(func() -> void: emitted[0] = true)
	add.on_pressed(Vector2i(8, 8), false)
	assert_eq(doc.faces.size(), 1)
	assert_eq(doc.vertices.size(), 4)
	assert_true(emitted[0])
