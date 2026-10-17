extends "res://tests/framework/node_test_case.gd"
## ReferenceTool: body-drag moves the reference rect, corner-drag rescales it from the opposite
## corner, undo is lazy (one step per actual drag, none for a no-op click), and Esc ends the
## gesture in place. Uses a mounted CanvasView (default pan/zoom, so world == screen / BASE_CELL_PX
## minus the default pan — see `_screen_for`).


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
	# A 32x32 image in a 32-cell canvas aspect-fits to the full canvas: rect = (0,0,32,32).
	var img := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
	img.fill(Color.RED)
	doc.reference.set_from_image(img, doc.tile_period)
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "tool": ReferenceTool.new(ctx)}


## Default-view (pan (60,60), zoom 1.0) world->screen, matching CanvasView's own math.
func _screen_for(world: Vector2) -> Vector2:
	return Vector2(60.0, 60.0) + world * CanvasCamera.BASE_CELL_PX


func test_press_in_body_then_drag_moves_rect() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	canvas.set_cursor_for_test(_screen_for(Vector2(16.0, 16.0)))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(20.0, 18.0)))
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(doc.reference.rect, Rect2(4.0, 2.0, 32.0, 32.0))
	tool.on_released(Vector2i.ZERO)


func test_press_near_corner_then_drag_rescales_from_opposite() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	canvas.set_cursor_for_test(_screen_for(Vector2(32.0, 32.0)))  # bottom-right corner
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(40.0, 40.0)))
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(doc.reference.rect, Rect2(0.0, 0.0, 40.0, 40.0))  # top-left (opposite) stays fixed
	tool.on_released(Vector2i.ZERO)


func test_click_without_drag_costs_no_undo_step() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	canvas.set_cursor_for_test(_screen_for(Vector2(16.0, 16.0)))
	tool.on_pressed(Vector2i.ZERO, false)
	tool.on_released(Vector2i.ZERO)
	assert_false(ctx.history.can_undo())


func test_drag_then_release_pushes_exactly_one_undo_step() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	canvas.set_cursor_for_test(_screen_for(Vector2(16.0, 16.0)))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(20.0, 18.0)))
	tool.on_dragged(Vector2i.ZERO)
	tool.on_released(Vector2i.ZERO)
	assert_true(ctx.history.can_undo())
	ctx.history.undo(ctx.make_entry())
	assert_false(ctx.history.can_undo())  # exactly one entry was pushed for the whole drag


func test_start_crop_seeds_full_rect_and_shows_preview() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var canvas: CanvasView = s["canvas"]
	tool.start_crop()
	assert_true(tool.is_cropping())
	assert_true(canvas.previews.has_crop())


func test_crop_drag_corner_then_confirm_crops_image_and_moves_rect() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.start_crop()
	canvas.set_cursor_for_test(_screen_for(Vector2(32.0, 32.0)))  # bottom-right corner
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(16.0, 16.0)))  # shrink the selection to a quarter
	tool.on_dragged(Vector2i.ZERO)
	tool.on_released(Vector2i.ZERO)
	tool.confirm()
	assert_false(tool.is_cropping())
	assert_false(canvas.previews.has_crop())
	assert_eq(doc.reference.rect, Rect2(0.0, 0.0, 16.0, 16.0))
	assert_eq(doc.reference.texture.get_size(), Vector2(16, 16))
	assert_true(ctx.history.can_undo())


func test_crop_selection_is_clamped_to_current_placement() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var canvas: CanvasView = s["canvas"]
	tool.start_crop()
	canvas.set_cursor_for_test(_screen_for(Vector2(0.0, 0.0)))  # top-left corner
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(-10.0, -10.0)))  # dragged past the image bounds
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(tool._crop_rect.position, Vector2(0.0, 0.0))  # clamped to the placement's own edge


func test_crop_cancel_discards_selection_and_leaves_image_untouched() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var original_rect := doc.reference.rect
	tool.start_crop()
	canvas.set_cursor_for_test(_screen_for(Vector2(32.0, 32.0)))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(16.0, 16.0)))
	tool.on_dragged(Vector2i.ZERO)
	var had := tool.cancel()
	assert_true(had)
	assert_false(tool.is_cropping())
	assert_false(canvas.previews.has_crop())
	assert_eq(doc.reference.rect, original_rect)


func test_cancel_ends_gesture_in_place() -> void:
	var s := _setup()
	var tool: ReferenceTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	canvas.set_cursor_for_test(_screen_for(Vector2(16.0, 16.0)))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(20.0, 18.0)))
	tool.on_dragged(Vector2i.ZERO)
	tool.cancel()
	assert_eq(doc.reference.rect, Rect2(4.0, 2.0, 32.0, 32.0))  # kept, not rolled back
	assert_true(ctx.history.can_undo())  # the gesture still committed one undo step
