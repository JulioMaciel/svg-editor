extends "res://tests/framework/node_test_case.gd"
## PaintTool: flat paint (clears any gradient), gradient brush (creates from template+bbox, one
## undo step, same-kind repaint keeps geometry/replaces stops, different-kind repaint resets
## geometry), gradient axis handle grab+drag (lazy undo), non-handle clicks still paint. Also:
## on-canvas stop editing (drag to move offset, click-no-drag to request a color popup, click
## empty line to insert+drag, right-click to remove) and its precedence against the axis handle.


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


func test_flat_paint_emits_painted() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	_triangle_face(doc)
	var got: Array[Color] = []
	paint.painted.connect(func(c: Color) -> void: got.append(c))
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_eq(got, [Color.GREEN])


func test_edge_paint_emits_painted() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	var got: Array[Color] = []
	paint.painted.connect(func(c: Color) -> void: got.append(c))
	canvas.set_cursor_for_test(Vector2(108, 62))
	paint.on_pressed(Vector2i(2, 0), false)
	assert_eq(got, [Color.GREEN])


func test_pattern_paint_emits_painted() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.PATTERN
	ctx.pattern_recipe = 9
	var got: Array[Color] = []
	paint.painted.connect(func(c: Color) -> void: got.append(c))
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_eq(got, [Color.GREEN])


func test_gradient_paint_does_not_emit_painted() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var got: Array[Color] = []
	paint.painted.connect(func(c: Color) -> void: got.append(c))
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_empty(got)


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


func test_pattern_paint_links_recipe_and_tints_with_current_color() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.PATTERN
	ctx.pattern_recipe = 9
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_eq(doc.faces.get_face(f).pattern_recipe, 9)
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)
	assert_true(ctx.history.can_undo())


func test_pattern_paint_noop_when_no_recipe_picked() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.PATTERN
	ctx.pattern_recipe = -1
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_eq(doc.faces.get_face(f).pattern_recipe, -1)
	assert_false(ctx.history.can_undo())


func test_pattern_paint_clears_existing_gradient() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	ctx.paint_mode = PaintTool.PaintMode.PATTERN
	ctx.pattern_recipe = 9
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_null(doc.faces.get_face(f).gradient)
	assert_eq(doc.faces.get_face(f).pattern_recipe, 9)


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


## Regression: without this, a gradient face's axis handle(s) can become permanently ungrabbable
## whenever they sit outside the polygon (any non-rectangular shape, or after a manual drag) --
## _gradient_handle_target's hover-based visibility alone isn't enough since the cursor has to
## leave the polygon to reach a handle sitting outside it; the selection fallback needs a selection.
func test_gradient_paint_selects_the_face() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_true(ctx.selection.has(SelectionModel.Kind.FACE, f))


## Real-usage regression (not the set_gradient_handles(f) test-only shortcut other tests use):
## the default LINEAR axis for this triangle puts p0 at world (0,2), which sits OUTSIDE the
## triangle's own polygon -- hovering there must still reveal the handles via the now-populated
## selection, or the axis handle would be undiscoverable/ungrabbable in the real app.
func test_hover_outside_polygon_still_shows_handles_once_face_selected() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))  # inside the triangle
	paint.on_pressed(Vector2i(3, 1), false)  # paints + selects f; default axis p0=(0,2), p1=(4,2)
	var p0_screen := GridSnapper.world_to_screen(Vector2(0, 2), Vector2(60, 60), 1.0, 24.0)
	canvas.set_cursor_for_test(p0_screen)  # outside the triangle's polygon
	paint.on_hover(Vector2i(0, 2))
	assert_eq(canvas.gradient_handle_face_id(), f)


## Regression: selection must win over hover, not the other way around. A handle/stop routinely
## ends up sitting well outside its own face's polygon (a big radius, a repositioned axis) -- while
## reaching for it the cursor can easily cross another face (or empty space) along the way, and
## that must never drop tracking of the still-selected gradient face.
func test_hovering_other_face_does_not_hide_selected_gradient_handles() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	# a second, flat (non-gradient) face elsewhere on the canvas, same shape as _triangle_face
	# shifted by (10,10) -- grid (13,11) sits inside it, mirroring _triangle_face's own (3,1)
	var v1 := doc.vertices.add(Vector2i(10, 10))
	var v2 := doc.vertices.add(Vector2i(14, 10))
	var v3 := doc.vertices.add(Vector2i(14, 14))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	canvas.set_cursor_for_test(GridSnapper.world_to_screen(Vector2(13, 11), Vector2(60, 60), 1.0, 24.0))
	paint.on_hover(Vector2i(13, 11))
	assert_eq(canvas.gradient_handle_face_id(), f)  # the selected gradient face's handles stay put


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
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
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


## A triangle with a gradient set directly (p0/p1 given explicitly, default stops RED@0/BLUE@1
## unless overridden). With the canvas's default pan (60,60)/zoom(1)/cell_px(24).
func _gradient_triangle_face(doc: AssetDocument, p0: Vector2, p1: Vector2, stops: Array = [[0.0, Color.RED], [1.0, Color.BLUE]]) -> int:
	var f := _triangle_face(doc)
	var fg := FaceGradient.new()
	fg.p0 = p0
	fg.p1 = p1
	fg.stops.clear()
	for pair in stops:
		fg.add_stop(pair[0], pair[1])
	doc.faces.set_gradient(f, fg)
	return f


func test_grab_existing_stop_drag_moves_offset_lazy_undo() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	assert_false(ctx.history.can_undo())  # grab alone opens nothing
	canvas.set_cursor_for_test(stop0_screen + Vector2(48, 0))
	paint.on_dragged(Vector2i(2, 2))
	assert_true(ctx.history.can_undo())
	assert_gt(doc.faces.get_face(f).gradient.stops[0].offset, 0.0)
	paint.on_released(Vector2i(2, 2))
	assert_true(ctx.history.can_undo())


func test_grab_existing_stop_click_no_drag_requests_color_edit() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	var requested: Array = []
	paint.stop_color_edit_requested.connect(func(fid: int, idx: int) -> void: requested.append([fid, idx]))
	paint.on_pressed(Vector2i(0, 2), false)
	paint.on_released(Vector2i(0, 2))  # same cell as press -- on_dragged never fired, a plain click
	assert_eq(requested, [[f, 0]])
	assert_false(ctx.history.can_undo())
	assert_eq(doc.faces.get_face(f).gradient.stops[0].offset, 0.0)


func test_stop_drag_jitter_same_cell_does_not_open_change() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	paint.on_dragged(Vector2i(0, 2))  # same cell -- jitter, not a real drag
	assert_false(ctx.history.can_undo())
	var requested: Array = []
	paint.stop_color_edit_requested.connect(func(fid: int, idx: int) -> void: requested.append([fid, idx]))
	paint.on_released(Vector2i(0, 2))
	assert_eq(requested, [[f, 0]])  # still resolves to a click, not a swallowed drag


func test_click_empty_line_inserts_stop_with_interpolated_color_one_undo() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var mid_screen := GridSnapper.world_to_screen(Vector2(2, 2), Vector2(60, 60), 1.0, 24.0)  # t=0.5 on the chord
	canvas.set_cursor_for_test(mid_screen)
	paint.on_pressed(Vector2i(2, 2), false)
	var g := doc.faces.get_face(f).gradient
	assert_eq(g.stops.size(), 3)
	assert_true(ctx.history.can_undo())  # inserted -- one undo, even before release
	var mid_stop := g.stops[1]
	assert_lt(absf(mid_stop.offset - 0.5), 0.01)
	assert_lt(absf(mid_stop.color.r - 0.5), 0.01)  # halfway RED -> BLUE
	assert_lt(absf(mid_stop.color.b - 0.5), 0.01)
	paint.on_released(Vector2i(2, 2))  # no further drag
	assert_true(ctx.history.can_undo())


func test_right_click_removes_a_stop() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2), [[0.0, Color.RED], [0.5, Color.GREEN], [1.0, Color.BLUE]])
	canvas.set_gradient_handles(f)
	var mid_stop_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[1]
	canvas.set_cursor_for_test(mid_stop_screen)
	paint.on_secondary(Vector2i(2, 2))
	assert_eq(doc.faces.get_face(f).gradient.stops.size(), 2)
	assert_true(ctx.history.can_undo())


func test_right_click_noop_below_two_stops() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))  # exactly 2 stops
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_secondary(Vector2i(0, 2))
	assert_eq(doc.faces.get_face(f).gradient.stops.size(), 2)


func test_right_click_ignored_mid_drag() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2), [[0.0, Color.RED], [0.5, Color.GREEN], [1.0, Color.BLUE]])
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(stop0_screen + Vector2(24, 0))
	paint.on_dragged(Vector2i(1, 2))  # now mid-drag, _state == STOP
	var mid_stop_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[1]
	canvas.set_cursor_for_test(mid_stop_screen)
	paint.on_secondary(Vector2i(2, 2))  # ignored -- still mid-gesture
	assert_eq(doc.faces.get_face(f).gradient.stops.size(), 3)
	paint.on_released(Vector2i(2, 2))


func test_cancel_mid_stop_drag_closes_open_change() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(stop0_screen + Vector2(24, 0))
	paint.on_dragged(Vector2i(1, 2))
	assert_true(ctx.history.can_undo())
	var had_gesture := paint.cancel()
	assert_true(had_gesture)
	assert_true(ctx.history.can_undo())


func test_drag_stop_after_face_deleted_does_not_crash() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	doc.faces.remove(f)  # face deleted mid-gesture
	canvas.set_cursor_for_test(stop0_screen + Vector2(24, 0))
	paint.on_dragged(Vector2i(1, 2))  # must not crash
	paint.on_released(Vector2i(1, 2))
	assert_true(true)


func test_precedence_stop_grab_wins_over_axis_handle_when_stop_at_offset_zero() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))  # stop at offset 0.0 sits at p0
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	var requested: Array = []
	paint.stop_color_edit_requested.connect(func(fid: int, idx: int) -> void: requested.append([fid, idx]))
	paint.on_pressed(Vector2i(0, 2), false)
	paint.on_released(Vector2i(0, 2))
	assert_eq(requested, [[f, 0]])  # resolved as a STOP click, not an axis-handle grab


func test_axis_handle_still_grabbable_at_raw_p0_point() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var raw_p0_screen := GridSnapper.world_to_screen(Vector2(0, 2), Vector2(60, 60), 1.0, 24.0)
	canvas.set_cursor_for_test(raw_p0_screen)  # exactly on p0, NOT the nudged stop marker
	paint.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(raw_p0_screen + Vector2(24, 0))
	paint.on_dragged(Vector2i(1, 2))
	assert_true(ctx.history.can_undo())
	assert_ne(doc.faces.get_face(f).gradient.p0, Vector2(0, 2))  # axis handle actually moved


## Regression for the new "activating the Gradient tool always shows handles" behavior -- must not
## depend on the user moving the mouse first (on_hover firing), since a toolbar click doesn't imply
## any mouse motion afterward.
func test_activate_shows_handles_immediately_for_selected_gradient_face() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(500, 500))  # cursor nowhere near the face
	assert_eq(canvas.gradient_handle_face_id(), -1)  # nothing shown yet -- no hover event has fired
	paint.activate()
	assert_eq(canvas.gradient_handle_face_id(), f)


## Regression for "separated from flat painting": while flat mode is active, gradient handles/stops
## never show on hover, and even a press that lands where a stop marker would be just falls through
## to a flat repaint -- gradient editing is only ever reachable via the dedicated Gradient tool.
func test_flat_mode_never_shows_or_grabs_gradient_handles() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.paint_mode = PaintTool.PaintMode.FLAT
	canvas.set_cursor_for_test(Vector2(132, 84))  # inside the face
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.gradient_handle_face_id(), -1)
	canvas.set_gradient_handles(f)  # simulate a leftover handle display from a prior mode switch
	paint.on_pressed(Vector2i(3, 1), false)  # a normal face click, cursor still inside the face
	assert_null(doc.faces.get_face(f).gradient)  # flat paint replaced it, not swallowed by a grab attempt
	assert_eq(doc.faces.get_face(f).fill, Color.GREEN)


## Regression for the deactivate()-doesn't-end-change bug: switching tools mid-drag (now easy,
## since Paint/Gradient are separate toolbar buttons routing through this same instance) must still
## notify the shell (redraw/autosave-dirty) about the drag's last position, not silently drop it.
func test_deactivate_mid_stop_drag_ends_the_change() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(stop0_screen + Vector2(24, 0))
	paint.on_dragged(Vector2i(1, 2))
	assert_true(ctx.history.can_undo())  # change already open mid-drag
	var model_changed_fired := [false]
	ctx.model_changed.connect(func() -> void: model_changed_fired[0] = true)
	paint.deactivate()
	assert_true(model_changed_fired[0])  # end_change() ran -- shell gets notified


## Regression: the "paint next" gradient template should track whatever stops the user last
## touched on-canvas, so the toolbar preview (and the next painted face) reflects it -- not just
## the coded default forever.
func test_stop_drag_commit_syncs_gradient_template() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var stop0_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[0]
	canvas.set_cursor_for_test(stop0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(stop0_screen + Vector2(48, 0))
	paint.on_dragged(Vector2i(2, 2))
	paint.on_released(Vector2i(2, 2))
	var fg := doc.faces.get_face(f).gradient
	assert_eq(ctx.gradient.stops.size(), fg.stops.size())
	assert_eq(ctx.gradient.stops[0].offset, fg.stops[0].offset)


func test_remove_stop_syncs_gradient_template() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2), [[0.0, Color.RED], [0.5, Color.GREEN], [1.0, Color.BLUE]])
	canvas.set_gradient_handles(f)
	var mid_stop_screen := Picker.gradient_stop_screen_points(doc, Vector2(60, 60), 1.0, 24.0, f)[1]
	canvas.set_cursor_for_test(mid_stop_screen)
	paint.on_secondary(Vector2i(2, 2))
	assert_eq(ctx.gradient.stops.size(), 2)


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
