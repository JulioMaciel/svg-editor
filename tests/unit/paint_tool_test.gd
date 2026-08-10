extends "res://tests/framework/node_test_case.gd"
## PaintTool: flat paint (clears any gradient), gradient brush (always current color -> black, fit
## to the face's bbox, one undo step, same-kind repaint keeps geometry/replaces stops, different-kind
## repaint resets geometry), gradient axis handle grab+drag (lazy undo), non-handle clicks still
## paint, gradient_target_changed emission (drives the floating GradientPanel), a gradient target
## locking in place once shown (only deactivate() clears it, hovering away never does), and edge
## clicks being a no-op while the Gradient brush is active (gradients are faces-only). Also covers
## the style-change hover cursor (CURSOR_CAN_DROP) shared by every paint-family mode. Stop/kind
## editing itself (add/remove/drag-offset/recolor) is the GradientPanel's job now, not PaintTool's
## — see gradient_panel_test.gd.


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


func test_gradient_paint_creates_gradient_from_current_color_and_black() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	ctx.color = Color.RED
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	var g := doc.faces.get_face(f).gradient
	assert_not_null(g)
	assert_eq(g.stops.size(), 2)
	assert_eq(g.stops[0].color, Color.RED)  # current color...
	assert_eq(g.stops[1].color, Color.BLACK)  # ...fading to solid black, never a remembered template
	# geometry fit to the face's own bbox (0,0)-(4,4): LINEAR spans it horizontally through center
	assert_eq(g.p0, Vector2(0, 2))
	assert_eq(g.p1, Vector2(4, 2))


## Regression: a bowed boundary edge can bulge well beyond the straight vertex loop -- the default
## axis must be fit to that true rendered extent (doc.curved_faces on), not the undersized straight
## bbox, or the gradient looks clipped/off-center against the visible curved shape.
func test_gradient_paint_fits_curved_boundary_bulge() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	assert_true(doc.curved_faces)
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	var f := doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)
	var bc := doc.edges.add(b, c, doc.layers.order()[0], Color.BLACK, 0.1)
	doc.edges.get_edge(bc).curve = EdgeData.CurveKind.QUAD
	doc.edges.get_edge(bc).cp1 = Vector2(2, 0)  # quad bezier peak at t=0.5: midpoint (4,2) + half the offset -> x=5
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_pressed(Vector2i(3, 1), false)
	var g := doc.faces.get_face(f).gradient
	assert_gt(g.p1.x, 4.0)  # straight bbox would cap this at x=4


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
	ctx.color = Color.PURPLE  # a different color picked before the repaint
	paint.on_pressed(Vector2i(3, 1), false)  # repaint: same LINEAR kind
	var g2 := doc.faces.get_face(f).gradient
	assert_eq(g2.p0, Vector2(9, 9))  # geometry kept
	assert_eq(g2.stops[0].color, Color.PURPLE)  # stops replaced with the now-current color...
	assert_eq(g2.stops[1].color, Color.BLACK)  # ...fading to black, same as any fresh gradient paint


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
	ctx.gradient_kind = FaceGradient.Kind.RADIAL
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


## Regression for the deactivate()-doesn't-end-change bug: switching tools mid-drag must still
## notify the shell (redraw/autosave-dirty) about the drag's last position, not silently drop it.
func test_deactivate_mid_handle_drag_ends_the_change() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var p0_screen := GridSnapper.world_to_screen(Vector2(0, 2), Vector2(60, 60), 1.0, 24.0)
	canvas.set_cursor_for_test(p0_screen)
	paint.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(p0_screen + Vector2(24, 0))
	paint.on_dragged(Vector2i(1, 2))
	assert_true(ctx.history.can_undo())  # change already open mid-drag
	var model_changed_fired := [false]
	ctx.model_changed.connect(func() -> void: model_changed_fired[0] = true)
	paint.deactivate()
	assert_true(model_changed_fired[0])  # end_change() ran -- shell gets notified


## The "only shapes can be painted with gradient" fix: with the Gradient brush active, clicking an
## edge must be a total no-op (gradients are faces-only) rather than falling through to a flat
## stroke recolor — the old behavior this replaces (see git history) silently flat-recolored an
## edge under a tool literally named "Gradient".
func test_edge_click_is_noop_in_gradient_mode() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var e := doc.edges.add(a, b, doc.layers.order()[0], Color.WHITE, 1)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	var got: Array[Color] = []
	paint.painted.connect(func(c: Color) -> void: got.append(c))
	canvas.set_cursor_for_test(Vector2(108, 62))  # near the edge midpoint, off the vertices
	paint.on_pressed(Vector2i(2, 0), false)
	assert_eq(doc.edges.get_edge(e).stroke, Color.WHITE)  # unchanged
	assert_empty(got)
	assert_false(ctx.history.can_undo())


func test_gradient_target_changed_emits_minus_one_on_deactivate() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	var got: Array[int] = []
	paint.gradient_target_changed.connect(func(fid: int) -> void: got.append(fid))
	paint.deactivate()
	assert_eq(got, [-1])


func test_gradient_target_changed_emits_target_on_activate() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(500, 500))  # cursor nowhere near the face
	var got: Array[int] = []
	paint.gradient_target_changed.connect(func(fid: int) -> void: got.append(fid))
	paint.activate()
	assert_eq(got, [f])


## The new "locked until deactivate" behavior: once a target is showing (here, via activate() on a
## selected gradient face), hovering empty space afterward must NOT hide it -- only deactivate()
## does. Reverses on_hover's old per-tick "target = selection ∪ hovered face, else clear" behavior.
func test_hover_away_after_lock_does_not_hide_handles() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	paint.activate()
	assert_eq(canvas.gradient_handle_face_id(), f)
	ctx.selection.clear()  # no longer selected...
	canvas.set_cursor_for_test(Vector2(1000, 1000))  # ...and hovering empty space, far from anything
	paint.on_hover(Vector2i(50, 50))
	assert_eq(canvas.gradient_handle_face_id(), f)  # still locked -- only deactivate() clears it


func test_deactivate_clears_locked_target() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	paint.activate()
	assert_eq(canvas.gradient_handle_face_id(), f)
	paint.deactivate()
	assert_eq(canvas.gradient_handle_face_id(), -1)


## Hovering a flat face with the Gradient brush active means a click would CHANGE its style (flat
## -> gradient) -- CURSOR_CAN_DROP flags that, distinct from plain CURSOR_ARROW.
func test_hover_flat_face_in_gradient_mode_sets_can_drop_cursor() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_triangle_face(doc)  # plain flat face, no gradient
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_CAN_DROP)


## Hovering a face already carrying a gradient with the Gradient brush active means a click just
## re-edits it in place -- same style, plain cursor.
func test_hover_gradient_face_in_gradient_mode_sets_arrow_cursor() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_ARROW)


## Reverse direction: the flat Paint brush hovering an already-gradient face also flags a style
## change (gradient -> flat) -- same cursor idiom, opposite mode.
func test_hover_gradient_face_in_flat_mode_sets_can_drop_cursor() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.paint_mode = PaintTool.PaintMode.FLAT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_CAN_DROP)


## Same idiom for Texture (Pattern mode): hovering a gradient face with the Pattern brush active
## also flags a style change (gradient -> pattern).
func test_hover_gradient_face_in_pattern_mode_sets_can_drop_cursor() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.paint_mode = PaintTool.PaintMode.PATTERN
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_CAN_DROP)


func test_deactivate_resets_cursor_to_arrow() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.paint_mode = PaintTool.PaintMode.FLAT
	canvas.set_cursor_for_test(Vector2(132, 84))
	paint.on_hover(Vector2i(3, 1))
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_CAN_DROP)
	paint.deactivate()
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_ARROW)


func test_gradient_target_changed_emits_target_on_paint() -> void:
	var s := _setup()
	var paint: PaintTool = s["paint"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	ctx.paint_mode = PaintTool.PaintMode.GRADIENT
	canvas.set_cursor_for_test(Vector2(132, 84))
	var got: Array[int] = []
	paint.gradient_target_changed.connect(func(fid: int) -> void: got.append(fid))
	paint.on_pressed(Vector2i(3, 1), false)
	assert_eq(got, [f])
	assert_eq(canvas.gradient_handle_face_id(), f)
