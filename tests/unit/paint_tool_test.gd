extends "res://tests/framework/node_test_case.gd"
## PaintTool: flat paint (clears any gradient), gradient brush (creates from template+bbox, one
## undo step, same-kind repaint keeps geometry/replaces stops, different-kind repaint resets
## geometry), gradient axis handle grab+drag (lazy undo), non-handle clicks still paint.


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
	var doc := AssetDocument.new()
	var sel := SelectionModel.new()
	canvas.set_document(doc)
	canvas.set_selection(sel)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = sel
	ctx.canvas = canvas
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	ctx.color = Color.GREEN
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "paint": PaintTool.new(ctx)}


## A triangle (0,0)-(4,0)-(4,4); with the canvas's default pan (60,60) and base cell px (24),
## grid point (3,1) -> screen (132,84) sits inside it.
func _triangle_face(doc: AssetDocument) -> int:
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	return doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)


func test_flat_paint_sets_fill() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)


func test_flat_paint_clears_existing_gradient() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_null(doc.faces.get_face(f).gradient)


func test_gradient_paint_creates_gradient_from_template_and_bbox() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	ctx.gradient = FaceGradient.new()
	ctx.gradient.stops.clear()
	ctx.gradient.add_stop(0.0, Color.RED)
	ctx.gradient.add_stop(1.0, Color.BLUE)
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	var g := doc.faces.get_face(f).gradient
	assert_not_null(g)
	assert_eq(g.stops.size(), 2)
	assert_eq(g.stops[0].color, Color.RED)
	assert_eq(g.stops[1].color, Color.BLUE)
	# geometry fit to the face's own bbox (0,0)-(4,4): LINEAR spans it horizontally through center
	assert_eq(g.p0, Vector2(0, 2))
	assert_eq(g.p1, Vector2(4, 2))


func test_gradient_paint_is_one_undo_step() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_true(ctx.history.can_undo())
	var snap := ctx.history.undo(doc.snapshot())
	doc.restore(snap)
	assert_null(doc.faces.get_face(f).gradient)
	assert_false(ctx.history.can_undo())


func test_repaint_same_kind_keeps_geometry_replaces_stops() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)  # first paint: default LINEAR geometry
	var g1 := doc.faces.get_face(f).gradient
	g1.p0 = Vector2(9, 9)  # simulate a manual handle drag after the first paint
	ctx.gradient = FaceGradient.new()
	ctx.gradient.stops.clear()
	ctx.gradient.add_stop(0.0, Color.PURPLE)
	ctx.gradient.add_stop(1.0, Color.ORANGE)
	paint.on_pressed(Vector2i(3, 1), false)  # repaint: same LINEAR kind
	var g2 := doc.faces.get_face(f).gradient
	assert_eq(g2.p0, Vector2(9, 9))  # geometry kept
	assert_eq(g2.stops[0].color, Color.PURPLE)  # stops replaced


func test_repaint_different_kind_resets_geometry() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)  # LINEAR default
	var g1 := doc.faces.get_face(f).gradient
	g1.p0 = Vector2(9, 9)
	ctx.gradient = FaceGradient.make_default(FaceGradient.Kind.RADIAL, [], Rect2())
	paint.on_pressed(Vector2i(3, 1), false)
	var g2 := doc.faces.get_face(f).gradient
	assert_eq(g2.kind, FaceGradient.Kind.RADIAL)
	assert_ne(g2.p0, Vector2(9, 9))  # geometry reset to a fresh bbox-fit default


func test_handle_grab_and_drag_moves_point_lazy_undo() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))
	doc.faces.set_gradient(f, fg)  # p0=(0,2), p1=(4,2)
	canvas.set_cursor_for_test(Vector2(132, 84))  # inside the face
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.gradient_handle_face_id(), f)
	var p0_screen := Vector2(60, 60) + fg.p0 * 24.0  # (60,108)
	canvas.set_cursor_for_test(p0_screen)
	paint.on_pressed(Vector2i(0, 2), false)  # lands on the p0 handle
	assert_false(ctx.history.can_undo())  # grabbing alone (no drag yet) opens nothing
	canvas.set_cursor_for_test(p0_screen + Vector2(48, 0))  # drag 2 cells right -> world (2,2)
	paint.on_dragged(Vector2i(2, 2))
	assert_true(ctx.history.can_undo())
	assert_eq(doc.faces.get_face(f).gradient.p0, Vector2(2, 2))
	paint.on_released(Vector2i(2, 2))
	assert_eq(doc.faces.get_face(f).gradient.p0, Vector2(2, 2))


func test_non_handle_click_falls_through_to_paint() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	canvas.set_gradient_handles(f)  # handles are shown...
	canvas.set_cursor_for_test(Vector2(132, 84))  # ...but the click lands away from either handle
	paint.on_pressed(Vector2i(3, 1), false)
	assert_null(doc.faces.get_face(f).gradient)  # flat paint went through, not swallowed by the handle-grab check
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)


func test_edge_paint_stays_flat_regardless_of_paint_mode() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(108, 62))  # near the edge midpoint, off the vertices
	paint.on_pressed(Vector2i(2, 0), false)
	assert_eq(doc.edges.get_edge(e).stroke, Color.GREEN)
