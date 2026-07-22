extends "res://tests/framework/node_test_case.gd"
## MirrorRegionTool: draw-drag creates the region + enables Mirror mode as one undo step, a
## degenerate draw (click without drag) is a no-op that never clobbers an existing region,
## corner/edge-midpoint handle drags resize it live with a 1-cell-per-axis floor, a body drag moves
## it, right-click clears it, and Esc ends an in-progress drag in place (not rolled back). Uses a
## mounted CanvasView (default pan/zoom, so world == screen / BASE_CELL_PX minus the default pan —
## see `_screen_for`), same convention as reference_tool_test.gd. The region itself lives on
## ToolContext (transient session state, not the document — see CLAUDE.md "Mirror mode").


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
	assert_eq(ctx.mirror_region, Rect2i(4, 4, 6, 4))
	assert_true(ctx.mirror_active())
	assert_true(ctx.history.can_undo())
	ctx.history.undo(doc.snapshot())
	assert_false(ctx.history.can_undo())   # exactly one entry for the whole gesture


func test_draw_commit_forces_even_width_dragging_right() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(5, 4))
	tool.on_released(Vector2i(5, 4))   # odd width (5) -- extended away from the press anchor
	assert_eq(ctx.mirror_region, Rect2i(0, 0, 6, 4))


func test_draw_commit_forces_even_width_dragging_left() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	tool.on_pressed(Vector2i(10, 4), false)
	tool.on_dragged(Vector2i(5, 0))
	tool.on_released(Vector2i(5, 0))   # odd width (5) -- extended away from the press anchor (right side)
	assert_eq(ctx.mirror_region, Rect2i(4, 0, 6, 4))


func test_right_edge_handle_resize_forces_even_width() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(10.0, 5.0)))   # right-edge midpoint handle
	tool.on_pressed(Vector2i(10, 5), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(15.0, 5.0)))
	tool.on_dragged(Vector2i(15, 5))
	tool.on_released(Vector2i(15, 5))   # width would be 15 (odd) -- left (anchor) edge untouched
	assert_eq(ctx.mirror_region, Rect2i(0, 0, 16, 10))


func test_degenerate_draw_is_no_op() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	tool.on_pressed(Vector2i(4, 4), false)
	tool.on_released(Vector2i(4, 4))   # click without drag
	assert_eq(ctx.mirror_region, Rect2i())
	assert_false(ctx.mirror_active())
	assert_false(ctx.history.can_undo())


func test_degenerate_draw_elsewhere_does_not_clobber_existing_region() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	ctx.mirror_region = Rect2i(0, 0, 10, 10)
	tool.on_pressed(Vector2i(50, 50), false)   # far outside the existing region -> DRAW branch
	tool.on_released(Vector2i(50, 50))         # no drag -> degenerate, rejected
	assert_eq(ctx.mirror_region, Rect2i(0, 0, 10, 10))   # untouched
	assert_true(ctx.mirror_active())


func test_corner_handle_resize_respects_one_cell_floor() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.0, 0.0)))   # top-left corner handle
	tool.on_pressed(Vector2i(0, 0), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(20.0, 20.0)))   # dragged past the opposite anchor
	tool.on_dragged(Vector2i(20, 20))
	tool.on_released(Vector2i(20, 20))
	# Clamped against the fixed bottom-right anchor to (9,9,1,1); even-width enforcement then
	# extends the moving (left) edge by 1 more, to (8,9,2,1) -- height stays odd, only width is forced even.
	assert_eq(ctx.mirror_region, Rect2i(8, 9, 2, 1))


func test_resize_updates_canvas_region_preview_live_before_release() -> void:
	# Regression: the rectangle guide + resize handles are drawn from CanvasView's own cached
	# region, not ctx.mirror_region directly -- a live drag must push to that cache too, or the
	# guide freezes at the pre-drag position for the whole gesture.
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	# In the real app editor_shell._sync_mirror_ui() pushes ctx.mirror_region to the canvas cache
	# on every model_changed -- nothing listens for that signal in this isolated test, so simulate
	# it once here (same pattern other tests use to simulate the shell's post-commit mirror pass).
	canvas.set_mirror_region(true, true, ctx.mirror_region)
	canvas.set_cursor_for_test(_screen_for(Vector2(10.0, 10.0)))   # bottom-right corner handle
	tool.on_pressed(Vector2i(10, 10), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(14.0, 16.0)))
	tool.on_dragged(Vector2i(14, 16))   # mid-drag -- no on_released yet
	assert_eq(ctx.mirror_region, Rect2i(0, 0, 14, 16))
	assert_eq(canvas.view_mirror_region(), Rect2i(0, 0, 14, 16))   # cache already tracks it live


func test_resize_defers_topology_recompute_until_release() -> void:
	# Regression: mirror_across_axis (a full wipe+rebuild, expensive on real documents) must not
	# rerun on every drag tick -- only the rect/handles/dimming preview is live; the document's
	# actual slave geometry is only recomputed once, on release.
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(4, 4))
	tool.on_released(Vector2i(4, 4))   # region (0,0,4,4) -- no geometry inside it yet
	var v0 := doc.vertices.add(Vector2i(2, 8))   # outside the region for now
	var v1 := doc.vertices.add(Vector2i(2, 6))
	doc.edges.add(v0, v1, layer, Color.BLACK, 1)
	var count_before := doc.vertices.size()
	canvas.set_cursor_for_test(_screen_for(Vector2(4.0, 4.0)))   # bottom-right handle
	tool.on_pressed(Vector2i(4, 4), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(10.0, 10.0)))   # grow the region to include v0/v1
	tool.on_dragged(Vector2i(10, 10))
	assert_eq(ctx.mirror_region, Rect2i(0, 0, 10, 10))
	assert_eq(doc.vertices.size(), count_before)   # mid-drag -- no re-mirror ran yet
	tool.on_released(Vector2i(10, 10))
	TopologyOps.mirror_across_axis(doc, true, ctx.mirror_region)   # simulates editor_shell's post-release pass
	assert_gt(doc.vertices.size(), count_before)   # now the grown region actually picks them up


func test_edge_midpoint_handle_resizes_one_axis_only() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(5.0, 0.0)))   # top-edge midpoint handle
	tool.on_pressed(Vector2i(5, 0), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(5.0, -3.0)))
	tool.on_dragged(Vector2i(5, -3))
	tool.on_released(Vector2i(5, -3))
	assert_eq(ctx.mirror_region, Rect2i(0, -3, 10, 13))   # only the top edge moved -- x0/x1 untouched


func test_body_drag_moves_region() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_dragged(Vector2i(10, 10))
	tool.on_released(Vector2i(10, 10))   # region = (0,0,10,10)
	canvas.set_cursor_for_test(_screen_for(Vector2(5.0, 5.0)))   # well inside the body, no handle nearby
	tool.on_pressed(Vector2i(5, 5), false)
	canvas.set_cursor_for_test(_screen_for(Vector2(8.0, 9.0)))
	tool.on_dragged(Vector2i(8, 9))
	tool.on_released(Vector2i(8, 9))
	assert_eq(ctx.mirror_region, Rect2i(3, 4, 10, 10))   # translated by (3,4), size unchanged


func test_resize_click_without_drag_costs_no_undo_step() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	ctx.mirror_region = Rect2i(0, 0, 10, 10)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.0, 0.0)))   # top-left corner handle
	tool.on_pressed(Vector2i(0, 0), false)
	tool.on_released(Vector2i(0, 0))   # no drag in between
	assert_false(ctx.history.can_undo())


func test_secondary_clears_region_as_one_undo_step() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	ctx.mirror_region = Rect2i(0, 0, 10, 10)
	tool.on_secondary(Vector2i.ZERO)
	assert_eq(ctx.mirror_region, Rect2i())
	assert_false(ctx.mirror_active())
	assert_true(ctx.history.can_undo())
	ctx.history.undo(doc.snapshot())
	assert_false(ctx.history.can_undo())


func test_cancel_ends_resize_in_place() -> void:
	var s := _setup()
	var tool: MirrorRegionTool = s["tool"]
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
	assert_eq(ctx.mirror_region, Rect2i(0, 0, 14, 16))   # kept, not rolled back
	assert_true(ctx.history.can_undo())
