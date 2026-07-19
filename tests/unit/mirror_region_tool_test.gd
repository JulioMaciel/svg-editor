extends "res://tests/framework/node_test_case.gd"
## MirrorRegionTool: draw-drag creates the region + enables Mirror mode as one undo step, a
## degenerate draw (click without drag) is a no-op that never clobbers an existing region,
## corner/edge-midpoint handle drags resize it live with a 1-cell-per-axis floor, a body drag moves
## it, right-click clears it, and Esc ends an in-progress drag in place (not rolled back). Uses a
## mounted CanvasView (default pan/zoom, so world == screen / BASE_CELL_PX minus the default pan —
## see `_screen_for`), same convention as reference_tool_test.gd.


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
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "tool": MirrorRegionTool.new(ctx)}


## Default-view (pan (60,60), zoom 1.0) world->screen, matching CanvasView's own math.
func _screen_for(world: Vector2) -> Vector2:
	return Vector2(60.0, 60.0) + world * CanvasView.BASE_CELL_PX


func test_draw_commits_region_and_enables_mirror_as_one_undo_step() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	tool.on_pressed(Vector2i(4, 4), false)
	tool.on_dragged(Vector2i(10, 8))
	tool.on_released(Vector2i(10, 8))
	assert_eq(doc.mirror_region, Rect2i(4, 4, 6, 4))
	assert_true(doc.mirror_active())
	assert_true(ctx.history.can_undo())
	ctx.history.undo(doc.snapshot())
	assert_false(ctx.history.can_undo())   # exactly one entry for the whole gesture


func test_degenerate_draw_is_no_op() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	tool.on_pressed(Vector2i(4, 4), false)
	tool.on_released(Vector2i(4, 4))   # click without drag
	assert_eq(doc.mirror_region, Rect2i())
	assert_false(doc.mirror_active())
	assert_false(ctx.history.can_undo())


func test_degenerate_draw_elsewhere_does_not_clobber_existing_region() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	doc.mirror_region = Rect2i(0, 0, 10, 10)
	tool.on_pressed(Vector2i(50, 50), false)   # far outside the existing region -> DRAW branch
	tool.on_released(Vector2i(50, 50))         # no drag -> degenerate, rejected
	assert_eq(doc.mirror_region, Rect2i(0, 0, 10, 10))   # untouched
	assert_true(doc.mirror_active())


func test_corner_handle_resize_respects_one_cell_floor() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.0, 0.0)))   # top-left corner handle
	tool.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(20.0, 20.0)))   # dragged past the opposite anchor
	tool.on_dragged(Vector2i(20, 20))
	tool.on_released(Vector2i(20, 20))
	assert_eq(doc.mirror_region, Rect2i(9, 9, 1, 1))   # clamped against the fixed bottom-right anchor


func test_edge_midpoint_handle_resizes_one_axis_only() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(5.0, 0.0)))   # top-edge midpoint handle
	tool.on_pressed(Vector2i(5, 0), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(5.0, -3.0)))
	tool.on_dragged(Vector2i(5, -3))
	tool.on_released(Vector2i(5, -3))
	assert_eq(doc.mirror_region, Rect2i(0, -3, 10, 13))   # only the top edge moved -- x0/x1 untouched


func test_body_drag_moves_region() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(5.0, 5.0)))   # well inside the body, no handle nearby
	tool.on_pressed(Vector2i(5, 5), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.0, 9.0)))
	tool.on_dragged(Vector2i(8, 9))
	tool.on_released(Vector2i(8, 9))
	assert_eq(doc.mirror_region, Rect2i(3, 4, 10, 10))   # translated by (3,4), size unchanged


func test_resize_click_without_drag_costs_no_undo_step() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	doc.mirror_region = Rect2i(0, 0, 10, 10)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.0, 0.0)))   # top-left corner handle
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_released(Vector2i(0, 0))   # no drag in between
	assert_false(ctx.history.can_undo())


func test_secondary_clears_region_as_one_undo_step() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	doc.mirror_region = Rect2i(0, 0, 10, 10)
	tool.on_secondary(Vector2i.ZERO)
	assert_eq(doc.mirror_region, Rect2i())
	assert_false(doc.mirror_active())
	assert_true(ctx.history.can_undo())
	ctx.history.undo(doc.snapshot())
	assert_false(ctx.history.can_undo())


func test_cancel_ends_resize_in_place() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # commit the initial draw
	canvas.set_cursor_for_test(_screen_for(Vector2(10.0, 10.0)))   # bottom-right corner handle
	tool.on_pressed(Vector2i(10, 10), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(14.0, 16.0)))
	tool.on_dragged(Vector2i(14, 16))
	tool.cancel()
	assert_eq(doc.mirror_region, Rect2i(0, 0, 14, 16))   # kept, not rolled back
	assert_true(ctx.history.can_undo())
