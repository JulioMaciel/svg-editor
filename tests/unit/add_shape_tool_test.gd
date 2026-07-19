extends "res://tests/framework/node_test_case.gd"
## AddShapeTool: a click drops a default square + emits shape_added; while active it previews a ghost
## square at the cursor (set on activate/hover, cleared on deactivate). Uses a mounted CanvasView.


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


## New shape edges link the active border style and take its resolved color/width — not a
## darkened shade of the fill (the pre-border-styles behavior).
func test_press_links_active_border_style_to_edges() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	ctx.border_style = 7
	ctx.stroke_color = Color.GREEN
	ctx.width = 5
	add.on_pressed(Vector2i(8, 8), false)
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		assert_eq(e.style, 7)
		assert_eq(e.stroke, Color.GREEN)
		assert_eq(e.width, 5)


func test_set_shape_type_changes_dropped_geometry() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.set_shape_type(ShapeTypes.Type.TRIANGLE)
	add.on_pressed(Vector2i(8, 8), false)
	assert_eq(doc.vertices.size(), 3)
	assert_eq(doc.edges.size(), 3)
	assert_eq(doc.faces.size(), 1)


func test_cycle_shape_type_advances_order_and_emits() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var seen := []
	add.shape_type_changed.connect(func(t: int) -> void: seen.append(t))
	add.cycle_shape_type()
	assert_eq(add.shape_type, ShapeTypes.Type.TRIANGLE)
	add.cycle_shape_type()
	assert_eq(add.shape_type, ShapeTypes.Type.DIAMOND)
	assert_eq(seen, [ShapeTypes.Type.TRIANGLE, ShapeTypes.Type.DIAMOND])


func test_set_shape_type_refreshes_preview() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var canvas: CanvasView = s["canvas"]
	add.activate()  # square preview at the cursor
	add.set_shape_type(ShapeTypes.Type.TRIANGLE)
	assert_true(canvas.has_shape_preview())


func _placed_x_extent(doc: AssetDocument) -> Array:
	var xs: Array = []
	for id in doc.vertices.ids():
		xs.append(doc.vertices.get_pos(id).x)
	xs.sort()
	return [xs[0], xs[xs.size() - 1]]


func test_scroll_resizes_preview_and_placed_shape() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(3)  # DEFAULT_HALF(4) + 3 = half 7
	add.on_pressed(Vector2i(8, 8), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 1)   # 8 - 7
	assert_eq(ext[1], 15)  # 8 + 7


func test_scroll_clamps_to_min_one() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(-100)
	add.on_pressed(Vector2i(8, 8), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 7)  # 8 - 1
	assert_eq(ext[1], 9)  # 8 + 1


func test_scroll_clamps_to_max_half() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(1000)
	add.on_pressed(Vector2i(16, 16), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 0)   # 16 - 64, clamped by tile_period=32 to 0
	assert_eq(ext[1], 32)  # 16 + 64, clamped to 32


func test_deactivate_resets_half_to_default() -> void:
	var s := _setup()
	var add: AddShapeTool = s["add"]
	var doc: AssetDocument = s["doc"]
	add.activate()
	add.on_scroll(10)
	add.deactivate()
	add.activate()
	add.on_pressed(Vector2i(8, 8), false)
	var ext := _placed_x_extent(doc)
	assert_eq(ext[0], 4)   # back to DEFAULT_HALF=4: 8 - 4
	assert_eq(ext[1], 12)  # 8 + 4
