extends "res://tests/framework/node_test_case.gd"
## LightTool: clicking a POINT light's anchor selects it and starts moving it; clicking a SUN
## light's anchor selects it without starting a drag (it has no position); dragging the selected
## light's inner/outer radius rings or (SUN) direction arrow once selected; clicking empty space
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


func test_click_anchor_selects_and_starts_move_for_point_light() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var id := doc.lights.add(LightData.Kind.POINT)
	var l := doc.lights.get_light(id)
	l.position = Vector2(4, 4)
	canvas.set_cursor_for_test(_screen_for(Vector2(4, 4)))
	tool.on_pressed(Vector2i.ZERO, false)
	assert_eq(canvas.light_selected_id(), id)
	canvas.set_cursor_for_test(_screen_for(Vector2(10, 4)))
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(l.position, Vector2(10, 4))
	tool.on_released(Vector2i.ZERO)
	assert_true(ctx.history.can_undo())


func test_click_anchor_selects_sun_without_starting_a_drag() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add(LightData.Kind.SUN)
	var l := doc.lights.get_light(id)
	var anchor := Picker.light_anchor(doc, l)
	canvas.set_cursor_for_test(_screen_for(anchor))
	tool.on_pressed(Vector2i.ZERO, false)
	assert_eq(canvas.light_selected_id(), id)
	# Dragging afterward must be a no-op -- there was nothing to grab (no MOVE state started).
	canvas.set_cursor_for_test(_screen_for(anchor + Vector2(5, 0)))
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(l.direction, LightData.new().direction)  # unchanged from its default


func test_click_empty_space_deselects() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add(LightData.Kind.POINT)
	doc.lights.get_light(id).position = Vector2(4, 4)
	canvas.set_light_selection(id)
	canvas.set_cursor_for_test(_screen_for(Vector2(50, 50)))  # far from the light
	tool.on_pressed(Vector2i.ZERO, false)
	assert_eq(canvas.light_selected_id(), -1)


func test_drag_outer_ring_resizes_outer_radius() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add(LightData.Kind.POINT)
	var l := doc.lights.get_light(id)
	l.position = Vector2(4, 4)
	l.inner_radius = 1.0
	l.outer_radius = 3.0
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	canvas.set_cursor_for_test(_screen_for(Vector2(7, 4)))  # 3 cells right of anchor -- on the outer ring
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(10, 4)))  # drag out to distance 6
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(l.outer_radius, 6.0)


func test_drag_inner_ring_resizes_inner_radius() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add(LightData.Kind.POINT)
	var l := doc.lights.get_light(id)
	l.position = Vector2(4, 4)
	l.inner_radius = 1.0
	l.outer_radius = 5.0
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	canvas.set_cursor_for_test(_screen_for(Vector2(5, 4)))  # 1 cell right of anchor -- on the inner ring
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(6, 4)))  # drag out to distance 2
	tool.on_dragged(Vector2i.ZERO)
	assert_eq(l.inner_radius, 2.0)


func test_inner_radius_never_exceeds_outer() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add(LightData.Kind.POINT)
	var l := doc.lights.get_light(id)
	l.position = Vector2(4, 4)
	l.inner_radius = 1.0
	l.outer_radius = 3.0
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	canvas.set_cursor_for_test(_screen_for(Vector2(5, 4)))  # on the inner ring (distance 1)
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(10, 4)))  # drag way past outer_radius (distance 6)
	tool.on_dragged(Vector2i.ZERO)
	assert_lt(l.inner_radius, l.outer_radius)


func test_drag_sun_arrow_rotates_direction() -> void:
	var s := _setup()
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var tool: LightTool = s["tool"]
	var id := doc.lights.add(LightData.Kind.SUN)
	var l := doc.lights.get_light(id)
	var anchor := Picker.light_anchor(doc, l)
	canvas.set_light_selection(id)
	canvas.set_light_edit(true)
	var tip := anchor + Vector2.from_angle(l.direction) * Picker.SUN_ARROW_LEN_CELLS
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
	var id := doc.lights.add(LightData.Kind.POINT)
	var l := doc.lights.get_light(id)
	l.position = Vector2(4, 4)
	canvas.set_cursor_for_test(_screen_for(Vector2(4, 4)))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(9, 4)))
	tool.on_dragged(Vector2i.ZERO)
	var had := tool.cancel()
	assert_true(had)
	assert_eq(l.position, Vector2(9, 4))  # kept, not rolled back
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
	var id := doc.lights.add(LightData.Kind.POINT)
	doc.lights.get_light(id).position = Vector2(4, 4)
	canvas.set_cursor_for_test(_screen_for(Vector2(4, 4)))
	tool.on_pressed(Vector2i.ZERO, false)
	canvas.set_cursor_for_test(_screen_for(Vector2(9, 4)))
	tool.on_dragged(Vector2i.ZERO)
	tool.deactivate()
	assert_true(ctx.history.can_undo())
