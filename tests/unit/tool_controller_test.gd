extends "res://tests/framework/node_test_case.gd"
## ToolController: set_active/set_edit_mode routing, and specifically that switching back to an
## edit mode after deactivate_all() (e.g. the app's off-by-default boot state, or Esc's "return to
## no tool" step) doesn't crash on the null _active it leaves behind.


func _ctx() -> ToolContext:
	var doc := AssetDocument.new()
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = SelectionModel.new()
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	return ctx


func test_deactivate_all_clears_active_id() -> void:
	var tc := ToolController.new(_ctx())
	tc.deactivate_all()
	assert_eq(tc.active_id(), -1)


func test_set_edit_mode_after_deactivate_all_does_not_crash() -> void:
	var tc := ToolController.new(_ctx())
	tc.deactivate_all()
	tc.set_edit_mode(EditTool.Mode.FACE)  # _active was null -- must not try to deactivate() it
	assert_eq(tc.active_id(), ToolController.Id.EDIT)
	assert_eq(tc.edit_mode(), EditTool.Mode.FACE)


func test_set_active_switches_between_edit_and_mirror_region() -> void:
	var tc := ToolController.new(_ctx())
	tc.set_edit_mode(EditTool.Mode.VERTEX)
	assert_eq(tc.active_id(), ToolController.Id.EDIT)
	tc.set_active(ToolController.Id.MIRROR_REGION)
	assert_eq(tc.active_id(), ToolController.Id.MIRROR_REGION)
	tc.set_edit_mode(EditTool.Mode.EDGE)  # switching back to a mode leaves Region inactive
	assert_eq(tc.active_id(), ToolController.Id.EDIT)
	assert_eq(tc.edit_mode(), EditTool.Mode.EDGE)


## mirror_region_tool() must return the same instance set_active(MIRROR_REGION) actually drives —
## editor_shell's toolbar toggle-off (clear_region()) goes through this getter.
func test_mirror_region_tool_getter_returns_active_instance() -> void:
	var tc := ToolController.new(_ctx())
	tc.set_active(ToolController.Id.MIRROR_REGION)
	var region_tool := tc.mirror_region_tool()
	region_tool.ctx.mirror_region = Rect2i(0, 0, 4, 4)
	assert_true(region_tool.ctx.mirror_active())
	region_tool.clear_region()
	assert_false(region_tool.ctx.mirror_active())


func test_set_active_switches_to_light_tool() -> void:
	var tc := ToolController.new(_ctx())
	tc.set_active(ToolController.Id.LIGHT)
	assert_eq(tc.active_id(), ToolController.Id.LIGHT)


## light_tool() must return the same instance set_active(LIGHT) actually drives (mirrors
## mirror_region_tool_test's own getter-identity check).
func test_light_tool_getter_returns_active_instance() -> void:
	var tc := ToolController.new(_ctx())
	var before := tc.light_tool()
	tc.set_active(ToolController.Id.LIGHT)
	assert_eq(tc.light_tool(), before)


## DUP_SCALE and DUP_SCALE_FREE share one DuplicateScaleTool instance -- set_active forces
## ctx.dup_scale_best_fit before activating, same as it forces ctx.paint_mode for PAINT/GRADIENT.
func test_set_active_dup_scale_variants_force_ctx_best_fit_flag() -> void:
	var ctx := _ctx()
	var tc := ToolController.new(ctx)
	tc.set_active(ToolController.Id.DUP_SCALE)
	assert_eq(tc.active_id(), ToolController.Id.DUP_SCALE)
	assert_false(ctx.dup_scale_best_fit)
	tc.set_active(ToolController.Id.DUP_SCALE_FREE)
	assert_eq(tc.active_id(), ToolController.Id.DUP_SCALE_FREE)
	assert_true(ctx.dup_scale_best_fit)


## connect_canvas wires CanvasView.pointer_scrolled through to the active tool's on_scroll — here
## AddShapeTool, resizing its preview/placement half-extent (see add_shape_tool_test.gd for the
## unit-level behavior; this proves the signal actually reaches it through the real routing).
func test_pointer_scrolled_routes_to_active_tool_via_connect_canvas() -> void:
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var sel := SelectionModel.new()
	var canvas := CanvasView.new()
	_mount(canvas)
	canvas.set_document(doc)
	canvas.set_selection(sel)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = sel
	ctx.canvas = canvas
	ctx.history = History.new()
	ctx.active_layer = doc.layers.order()[0]
	var tc := ToolController.new(ctx)
	tc.connect_canvas(canvas)
	tc.set_active(ToolController.Id.ADD)
	canvas.pointer_scrolled.emit(3)  # half 4 -> 7, routed through ToolController._on_scrolled
	tc.add_tool().on_pressed(Vector2i(8, 8), false)
	var xs: Array = []
	for id in doc.vertices.ids():
		xs.append(doc.vertices.get_pos(id).x)
	xs.sort()
	assert_eq(xs[0], 1)
	assert_eq(xs[xs.size() - 1], 15)
