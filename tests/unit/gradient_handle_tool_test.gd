extends "res://tests/framework/node_test_case.gd"
## GradientHandleTool: gradient axis handle grab+drag (lazy undo), a press that doesn't land on a
## handle being a total no-op (no more click-to-paint fallback -- see paint_apply_test.gd for how a
## face actually becomes a gradient now), gradient_target_changed emission (drives the embedded
## GradientPanel), and a gradient target locking in place once shown (only deactivate() clears it,
## hovering away never does). Stop/kind editing itself (add/remove/drag-offset/recolor) is the
## GradientPanel's job — see gradient_panel_test.gd.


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
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "tool": GradientHandleTool.new(ctx)}


## A triangle (0,0)-(4,0)-(4,4); with the canvas's default pan (60,60) and base cell px (24),
## grid point (3,1) -> screen (132,84) sits inside it.
func _triangle_face(doc: AssetDocument) -> int:
	var a := doc.vertices.add(Vector2i(0, 0))
	var b := doc.vertices.add(Vector2i(4, 0))
	var c := doc.vertices.add(Vector2i(4, 4))
	return doc.faces.add(PackedInt32Array([a, b, c]), doc.layers.order()[0], Color.WHITE)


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


## No more click-to-paint fallback -- a press that lands away from either handle, even with handles
## already shown for a gradient face, does nothing at all.
func test_non_handle_click_is_noop() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	doc.faces.set_gradient(f, FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4))))
	canvas.set_gradient_handles(f)  # handles are shown...
	canvas.set_cursor_for_test(Vector2(132, 84))  # ...but the click lands away from either handle
	tool.on_pressed(Vector2i(3, 1), false)
	assert_not_null(doc.faces.get_face(f).gradient)  # untouched
	assert_false(ctx.history.can_undo())


func test_handle_grab_and_drag_moves_point_lazy_undo() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _triangle_face(doc)
	var fg := FaceGradient.make_default(FaceGradient.Kind.LINEAR, [], Rect2(Vector2.ZERO, Vector2(4, 4)))
	doc.faces.set_gradient(f, fg)  # p0=(0,2), p1=(4,2)
	canvas.set_cursor_for_test(Vector2(132, 84))  # inside the face
	tool.on_hover(Vector2i(3, 1))
	assert_eq(canvas.gradient_handle_face_id(), f)
	var p0_screen := Vector2(60, 60) + fg.p0 * 24.0  # (60,108)
	canvas.set_cursor_for_test(p0_screen)
	tool.on_pressed(Vector2i(0, 2), false)  # lands on the p0 handle
	assert_false(ctx.history.can_undo())  # grabbing alone (no drag yet) opens nothing
	canvas.set_cursor_for_test(p0_screen + Vector2(48, 0))  # drag 2 cells right -> world (2,2)
	tool.on_dragged(Vector2i(2, 2))
	assert_true(ctx.history.can_undo())
	assert_eq(doc.faces.get_face(f).gradient.p0, Vector2(2, 2))
	tool.on_released(Vector2i(2, 2))
	assert_eq(doc.faces.get_face(f).gradient.p0, Vector2(2, 2))


func test_axis_handle_still_grabbable_at_raw_p0_point() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var raw_p0_screen := GridSnapper.world_to_screen(Vector2(0, 2), Vector2(60, 60), 1.0, 24.0)
	canvas.set_cursor_for_test(raw_p0_screen)  # exactly on p0, NOT the nudged stop marker
	tool.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(raw_p0_screen + Vector2(24, 0))
	tool.on_dragged(Vector2i(1, 2))
	assert_true(ctx.history.can_undo())
	assert_ne(doc.faces.get_face(f).gradient.p0, Vector2(0, 2))  # axis handle actually moved


## Regression: without this, a gradient face's axis handle(s) can become permanently ungrabbable
## whenever they sit outside the polygon (any non-rectangular shape, or after a manual drag) --
## _gradient_handle_target's hover-based visibility alone isn't enough since the cursor has to
## leave the polygon to reach a handle sitting outside it; the selection fallback needs a selection.
func test_hover_outside_polygon_still_shows_handles_once_face_selected() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	canvas.set_cursor_for_test(Vector2(132, 84))  # inside the triangle
	tool.on_hover(Vector2i(3, 1))
	assert_eq(canvas.gradient_handle_face_id(), f)
	var p0_screen := GridSnapper.world_to_screen(Vector2(0, 2), Vector2(60, 60), 1.0, 24.0)
	canvas.set_cursor_for_test(p0_screen)  # outside the triangle's polygon
	tool.on_hover(Vector2i(0, 2))
	assert_eq(canvas.gradient_handle_face_id(), f)


## Regression: selection must win over hover, not the other way around. A handle/stop routinely
## ends up sitting well outside its own face's polygon (a big radius, a repositioned axis) -- while
## reaching for it the cursor can easily cross another face (or empty space) along the way, and
## that must never drop tracking of the still-selected gradient face.
func test_hovering_other_face_does_not_hide_selected_gradient_handles() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	# a second, flat (non-gradient) face elsewhere on the canvas, same shape as _triangle_face
	# shifted by (10,10) -- grid (13,11) sits inside it, mirroring _triangle_face's own (3,1)
	var v1 := doc.vertices.add(Vector2i(10, 10))
	var v2 := doc.vertices.add(Vector2i(14, 10))
	var v3 := doc.vertices.add(Vector2i(14, 14))
	doc.faces.add(PackedInt32Array([v1, v2, v3]), doc.layers.order()[0], Color.WHITE)
	canvas.set_cursor_for_test(GridSnapper.world_to_screen(Vector2(13, 11), Vector2(60, 60), 1.0, 24.0))
	tool.on_hover(Vector2i(13, 11))
	assert_eq(canvas.gradient_handle_face_id(), f)  # the selected gradient face's handles stay put


## Regression for the new "activating the Gradient tool always shows handles" behavior -- must not
## depend on the user moving the mouse first (on_hover firing), since a toolbar/selection-driven
## activation doesn't imply any mouse motion afterward.
func test_activate_shows_handles_immediately_for_selected_gradient_face() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	canvas.set_cursor_for_test(Vector2(500, 500))  # cursor nowhere near the face
	assert_eq(canvas.gradient_handle_face_id(), -1)  # nothing shown yet -- no hover event has fired
	tool.activate()
	assert_eq(canvas.gradient_handle_face_id(), f)


## Regression for the deactivate()-doesn't-end-change bug: switching tools mid-drag must still
## notify the shell (redraw/autosave-dirty) about the drag's last position, not silently drop it.
func test_deactivate_mid_handle_drag_ends_the_change() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	var p0_screen := GridSnapper.world_to_screen(Vector2(0, 2), Vector2(60, 60), 1.0, 24.0)
	canvas.set_cursor_for_test(p0_screen)
	tool.on_pressed(Vector2i(0, 2), false)
	canvas.set_cursor_for_test(p0_screen + Vector2(24, 0))
	tool.on_dragged(Vector2i(1, 2))
	assert_true(ctx.history.can_undo())  # change already open mid-drag
	var model_changed_fired := [false]
	ctx.model_changed.connect(func() -> void: model_changed_fired[0] = true)
	tool.deactivate()
	assert_true(model_changed_fired[0])  # end_change() ran -- shell gets notified


func test_gradient_target_changed_emits_minus_one_on_deactivate() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	var got: Array[int] = []
	tool.gradient_target_changed.connect(func(fid: int) -> void: got.append(fid))
	tool.deactivate()
	assert_eq(got, [-1])


func test_gradient_target_changed_emits_target_on_activate() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	canvas.set_cursor_for_test(Vector2(500, 500))  # cursor nowhere near the face
	var got: Array[int] = []
	tool.gradient_target_changed.connect(func(fid: int) -> void: got.append(fid))
	tool.activate()
	assert_eq(got, [f])


## The "locked until deactivate" behavior: once a target is showing (here, via activate() on a
## selected gradient face), hovering empty space afterward must NOT hide it -- only deactivate()
## does.
func test_hover_away_after_lock_does_not_hide_handles() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	tool.activate()
	assert_eq(canvas.gradient_handle_face_id(), f)
	ctx.selection.clear()  # no longer selected...
	canvas.set_cursor_for_test(Vector2(1000, 1000))  # ...and hovering empty space, far from anything
	tool.on_hover(Vector2i(50, 50))
	assert_eq(canvas.gradient_handle_face_id(), f)  # still locked -- only deactivate() clears it


func test_deactivate_clears_locked_target() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	ctx.selection.select_only(SelectionModel.Kind.FACE, f)
	tool.activate()
	assert_eq(canvas.gradient_handle_face_id(), f)
	tool.deactivate()
	assert_eq(canvas.gradient_handle_face_id(), -1)


## ctx.gradient_angle_snap defaults true -- dragging the p1 (direction/radius) handle to an angle
## that isn't a multiple of 15° around p0 rounds to the nearest one, preserving the exact radius.
func test_p1_handle_drag_snaps_to_15_degrees_by_default() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	assert_true(ctx.gradient_angle_snap)
	var p1_screen := Vector2(60, 60) + Vector2(4, 2) * 24.0
	canvas.set_cursor_for_test(p1_screen)
	tool.on_pressed(Vector2i(4, 2), false)  # lands on the p1 handle
	# 10° at radius 5 from p0 -- nearest 15° multiple is 15°.
	var target := Vector2(0, 2) + Vector2(cos(deg_to_rad(10.0)), sin(deg_to_rad(10.0))) * 5.0
	canvas.set_cursor_for_test(Vector2(60, 60) + target * 24.0)
	tool.on_dragged(Vector2i(5, 3))
	var p1: Vector2 = doc.faces.get_face(f).gradient.p1
	var delta := p1 - Vector2(0, 2)
	assert_true(is_equal_approx(delta.angle(), deg_to_rad(15.0)))
	assert_true(is_equal_approx(delta.length(), 5.0))


## ctx.handle_angle_snap_deg is the shared, adjustable increment (previously a hardcoded 15° in
## this tool) -- a different value actually changes what the drag rounds to.
func test_p1_handle_drag_snaps_to_the_configured_increment() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	ctx.handle_angle_snap_deg = 5.0
	var p1_screen := Vector2(60, 60) + Vector2(4, 2) * 24.0
	canvas.set_cursor_for_test(p1_screen)
	tool.on_pressed(Vector2i(4, 2), false)
	# 12° at radius 5 from p0 -- nearest 5° multiple is 10° (would be 15° at the old hardcoded step).
	var target := Vector2(0, 2) + Vector2(cos(deg_to_rad(12.0)), sin(deg_to_rad(12.0))) * 5.0
	canvas.set_cursor_for_test(Vector2(60, 60) + target * 24.0)
	tool.on_dragged(Vector2i(5, 3))
	var p1: Vector2 = doc.faces.get_face(f).gradient.p1
	assert_true(is_equal_approx((p1 - Vector2(0, 2)).angle(), deg_to_rad(10.0)))


## Same drag with the toggle off -- no angle constraint, but the handle still always rounds to the
## nearest 0.1-cell (decimal grid), same unconditional resolution every gradient/curve handle drag
## uses now -- see _drag_handle.
func test_p1_handle_drag_rounds_to_decimal_grid_when_angle_snap_disabled() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	ctx.gradient_angle_snap = false
	var p1_screen := Vector2(60, 60) + Vector2(4, 2) * 24.0
	canvas.set_cursor_for_test(p1_screen)
	tool.on_pressed(Vector2i(4, 2), false)
	canvas.set_cursor_for_test(Vector2(60, 60) + Vector2(4.34, 2.57) * 24.0)
	tool.on_dragged(Vector2i(4, 3))
	assert_eq(doc.faces.get_face(f).gradient.p1, Vector2(4.3, 2.6))  # rounded, angle unconstrained


## p0 (idx 0, the pivot) has no direction -- angle snap never applies to it even with the toggle on.
func test_p0_handle_drag_never_angle_snapped() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var f := _gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.set_gradient_handles(f)
	assert_true(ctx.gradient_angle_snap)
	var p0_screen := Vector2(60, 60) + Vector2(0, 2) * 24.0
	canvas.set_cursor_for_test(p0_screen)
	tool.on_pressed(Vector2i(0, 2), false)
	var target := Vector2(1.0, 2.4)  # not on any 15° ray from the origin
	canvas.set_cursor_for_test(Vector2(60, 60) + target * 24.0)
	tool.on_dragged(Vector2i(1, 2))
	var p0: Vector2 = doc.faces.get_face(f).gradient.p0
	assert_true(p0.is_equal_approx(target))


func test_deactivate_resets_cursor_to_arrow() -> void:
	var s := _setup()
	var tool: GradientHandleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	_gradient_triangle_face(doc, Vector2(0, 2), Vector2(4, 2))
	canvas.mouse_default_cursor_shape = Control.CURSOR_CAN_DROP  # simulate a leftover cursor from elsewhere
	tool.deactivate()
	assert_eq(canvas.mouse_default_cursor_shape, Control.CURSOR_ARROW)
