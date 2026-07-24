extends "res://tests/framework/node_test_case.gd"
## LightTool: clicking a light's anchor selects it without starting a drag (a directional light has
## no position); dragging its direction arrow rotates it once selected; clicking empty space
## deselects; Esc ends an in-progress drag in place (not rolled back); switching tools mid-drag
## closes the open change. Uses a mounted CanvasView (default pan/zoom — see `_screen_for`), same
## convention as mirror_region_tool_test.gd.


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
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "tool": LightTool.new(ctx)}


## Default-view (pan (60,60), zoom 1.0) world->screen, matching CanvasView's own math.
func _screen_for(world: Vector2) -> Vector2:
	return Vector2(60.0, 60.0) + world * CanvasView.BASE_CELL_PX


func test_click_anchor_selects_without_starting_a_drag() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add()
	var l := doc.lights.get_light(id)
	var anchor := Picker.light_anchor(doc, l)
	canvas.set_cursor_for_test(_screen_for(anchor))
	tool.on_pressed(Vector2i.ZERO, false)
	assert_eq(canvas.light_selected_id(), id)
	# Dragging afterward must be a no-op -- there was nothing to grab (no ROTATE state started).
	canvas.set_cursor_for_test(_screen_for(anchor + Vector2(5, 0)))
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(l.direction, LightData.new().direction)  # unchanged from its default


func test_click_empty_space_deselects() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add()
	canvas.set_light_selection(id)
	canvas.set_cursor_for_test(_screen_for(Vector2(500, 500)))  # far from the light's anchor
	tool.on_pressed(Vector2i.ZERO, false)
	assert_eq(canvas.light_selected_id(), -1)


func test_drag_direction_arrow_rotates_direction() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add()
	var l := doc.lights.get_light(id)
	var anchor := Picker.light_anchor(doc, l)
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	var tip := anchor + Vector2.from_angle(l.direction) * Picker.LIGHT_ARROW_LEN_CELLS
	canvas.set_cursor_for_test(_screen_for(tip))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(anchor + Vector2(0, 5)))  # straight down -- angle PI/2
	tool.on_dragged(Vector2i.ZERO)
	assert_true(is_equal_approx(l.direction, PI * 0.5))  # Vector2 components are 32-bit float


func test_cancel_ends_drag_in_place_not_rolled_back() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var id := doc.lights.add()
	var l := doc.lights.get_light(id)
	var anchor := Picker.light_anchor(doc, l)
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	var tip := anchor + Vector2.from_angle(l.direction) * Picker.LIGHT_ARROW_LEN_CELLS
	canvas.set_cursor_for_test(_screen_for(tip))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(anchor + Vector2(0, 5)))
	tool.on_dragged(Vector2i.ZERO)
	var had := tool.cancel()
	assert_true(had)
	assert_true(is_equal_approx(l.direction, PI * 0.5))  # kept, not rolled back
	assert_true(ctx.history.can_undo())


func test_cancel_with_no_gesture_returns_false() -> void:
	var s := _setup()
	var tool: LightTool = s["tool"]
	assert_false(tool.cancel())


func test_deactivate_mid_drag_closes_open_change() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var id := doc.lights.add()
	var l := doc.lights.get_light(id)
	var anchor := Picker.light_anchor(doc, l)
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	var tip := anchor + Vector2.from_angle(l.direction) * Picker.LIGHT_ARROW_LEN_CELLS
	canvas.set_cursor_for_test(_screen_for(tip))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(anchor + Vector2(0, 5)))
	tool.on_dragged(Vector2i.ZERO)
	tool.deactivate()
	assert_true(ctx.history.can_undo())
