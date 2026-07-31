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


## reference_tool() must return the same instance set_active(REFERENCE) actually drives —
## editor_shell's Crop button (_on_ref_crop_requested) calls start_crop() through this getter.
func test_reference_tool_getter_returns_active_instance() -> void:
	var ctx := _ctx()
	ctx.doc.reference.set_from_image(Image.create_empty(4, 4, false, Image.FORMAT_RGBA8), 8)
	var tc := ToolController.new(ctx)
	tc.set_active(ToolController.Id.REFERENCE)
	var ref_tool := tc.reference_tool()
	ref_tool.start_crop()
	assert_true(ref_tool.is_cropping())


## DUP_SCALE and DUP_SCALE_FREE share one DuplicateScaleTool instance -- set_active forces
## ctx.dup_scale_free before activating, same as it forces ctx.paint_mode for PAINT/GRADIENT.
func test_set_active_dup_scale_variants_force_ctx_free_flag() -> void:
	var ctx := _ctx()
	var tc := ToolController.new(ctx)
	tc.set_active(ToolController.Id.DUP_SCALE)
	assert_eq(tc.active_id(), ToolController.Id.DUP_SCALE)
	assert_false(ctx.dup_scale_free)
	tc.set_active(ToolController.Id.DUP_SCALE_FREE)
	assert_eq(tc.active_id(), ToolController.Id.DUP_SCALE_FREE)
	assert_true(ctx.dup_scale_free)


func _ctx_with_canvas() -> ToolContext:
	var doc := AssetDocument.new()
	TopologyOps.add_default_shape(doc, Vector2i(4, 4), 2, doc.layers.order()[0], Color.RED, Color.BLACK, 1)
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
	return ctx


## Clicking empty canvas deselects, same as Esc's step 2 — checked regardless of which tool is
## active (here: no tool active at all, the app's default boot state) since it's handled once in
## ToolController, not per-tool.
func test_click_on_empty_canvas_deselects_when_no_tool_active() -> void:
	var ctx := _ctx_with_canvas()
	var tc := ToolController.new(ctx)
	tc.connect_canvas(ctx.canvas)
	tc.deactivate_all()
	ctx.selection.select_only(SelectionModel.Kind.FACE, ctx.doc.faces.ids()[0])
	assert_false(ctx.selection.is_empty())
	ctx.canvas.set_cursor_for_test(ctx.canvas.view_cell_to_screen(Vector2i(-50, -50)))  # far off-shape
	tc._on_pressed(Vector2i(-50, -50), false)
	assert_true(ctx.selection.is_empty())


## Same deselect, but with a real tool (Paint) active and not itself reacting to an empty-canvas
## click — proves the check lives above per-tool logic, not duplicated into every tool.
func test_click_on_empty_canvas_deselects_with_paint_tool_active() -> void:
	var ctx := _ctx_with_canvas()
	var tc := ToolController.new(ctx)
	tc.connect_canvas(ctx.canvas)
	tc.set_active(ToolController.Id.PAINT)
	ctx.selection.select_only(SelectionModel.Kind.FACE, ctx.doc.faces.ids()[0])
	ctx.canvas.set_cursor_for_test(ctx.canvas.view_cell_to_screen(Vector2i(-50, -50)))
	tc._on_pressed(Vector2i(-50, -50), false)
	assert_true(ctx.selection.is_empty())


## A shift-click (additive) on empty canvas must NOT deselect — mirrors EditTool's own
## additive-click behavior.
func test_additive_click_on_empty_canvas_does_not_deselect() -> void:
	var ctx := _ctx_with_canvas()
	var tc := ToolController.new(ctx)
	tc.connect_canvas(ctx.canvas)
	tc.deactivate_all()
	ctx.selection.select_only(SelectionModel.Kind.FACE, ctx.doc.faces.ids()[0])
	ctx.canvas.set_cursor_for_test(ctx.canvas.view_cell_to_screen(Vector2i(-50, -50)))
	tc._on_pressed(Vector2i(-50, -50), true)
	assert_false(ctx.selection.is_empty())


## Shift+left-click on a standalone line's edge never reaches the active tool at all -- it's
## intercepted the same way an empty-canvas click is, and instead surfaces as
## line_whole_edit_requested with the edge's whole chain (here a single-segment chain).
func test_shift_click_on_standalone_line_emits_line_whole_edit_requested_and_skips_tool() -> void:
	var ctx := _ctx_with_canvas()
	TopologyOps.add_open_polyline(ctx.doc, [Vector2i(0, 0), Vector2i(2, 0)], ctx.active_layer, Color.BLACK, 1)
	var eid: int = ctx.doc.edges.ids()[-1]
	var tc := ToolController.new(ctx)
	tc.connect_canvas(ctx.canvas)
	tc.set_edit_mode(EditTool.Mode.EDGE)
	var got: Array = []
	tc.line_whole_edit_requested.connect(func(edge_ids: Array[int]) -> void: got.append(edge_ids))
	ctx.canvas.set_cursor_for_test(ctx.canvas.view_cell_to_screen(Vector2i(1, 0)))  # midpoint, on the chord
	tc._on_pressed(Vector2i(1, 0), true)
	assert_eq(got, [[eid]])
	assert_true(ctx.selection.is_empty())  # never reached EditTool's own additive-click selection


## Shift+left-click on a face's boundary edge (not a standalone line) behaves like a normal
## additive click -- no line_whole_edit_requested, the click still reaches the active tool.
func test_shift_click_on_face_boundary_edge_does_not_emit_line_whole_edit_requested() -> void:
	var ctx := _ctx_with_canvas()
	var fid := ctx.doc.faces.ids()[0]
	var eid: int = TopologyOps.boundary_edge_ids(ctx.doc, fid)[0]
	var tc := ToolController.new(ctx)
	tc.connect_canvas(ctx.canvas)
	tc.set_edit_mode(EditTool.Mode.EDGE)
	var got: Array = []
	tc.line_whole_edit_requested.connect(func(edge_ids: Array[int]) -> void: got.append(edge_ids))
	var e := ctx.doc.edges.get_edge(eid)
	var mid := Vector2i((ctx.doc.vertices.get_pos(e.a) + ctx.doc.vertices.get_pos(e.b)) * 0.5)
	ctx.canvas.set_cursor_for_test(ctx.canvas.view_cell_to_screen(mid))
	tc._on_pressed(mid, true)
	assert_eq(got, [])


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
