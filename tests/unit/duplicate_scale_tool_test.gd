extends "res://tests/framework/node_test_case.gd"
## DuplicateScaleTool: resolves the selected shape's target on activate, previews a scaled/inset
## duplicate live (scroll adjusts shrink, right-click toggles mode), commits on confirm/press as one
## undo step, cancels with no doc mutation. Uses a mounted CanvasView (see add_shape_tool_test.gd).


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
	var doc := AssetDocument.new()
	doc.tile_period = 32
	var layer := doc.layers.order()[0]
	var fid := TopologyOps.add_default_shape(doc, Vector2i(16, 16), 4, layer, Color.RED)
	var sel := SelectionModel.new()
	sel.add(SelectionModel.Kind.FACE, fid)
	canvas.set_document(doc)
	canvas.set_selection(sel)
	var ctx := ToolContext.new()
	ctx.doc = doc
	ctx.selection = sel
	ctx.canvas = canvas
	ctx.history = History.new()
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "fid": fid, "tool": DuplicateScaleTool.new(ctx)}


func test_activate_with_selection_resolves_target_and_shows_preview() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.has_dup_scale_preview())
	tool.activate()
	assert_true(canvas.has_dup_scale_preview())


func test_activate_with_no_selection_shows_no_preview() -> void:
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
	var tool := DuplicateScaleTool.new(ctx)
	tool.activate()
	assert_false(canvas.has_dup_scale_preview())


func test_scroll_adjusts_shrink() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	tool.activate()
	assert_eq(tool.current_shrink(), 1.0)
	tool.on_scroll(1)
	assert_eq(tool.current_shrink(), 2.0)
	tool.on_scroll(-1)
	assert_eq(tool.current_shrink(), 1.0)


func test_scroll_allows_growth_and_clamps_shrink_near_radius() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	tool.activate()
	tool.on_scroll(-5)  # shrink goes negative -- the duplicate grows bigger than the original
	assert_eq(tool.current_shrink(), -4.0)
	for i in 20:
		tool.on_scroll(1)  # shouldn't crash approaching/clamping at the shrink-side radius floor
	assert_lt(tool.current_shrink(), tool.current_radius())
	assert_gt(tool.current_shrink(), tool.current_radius() - 1.0)


## ctx.dup_scale_free is reset false by ToolController.set_active (see tool_controller_test.gd),
## not tool-local state -- the tool just reads it fresh at every preview/commit.
func test_current_free_reflects_ctx_flag() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	tool.activate()
	assert_false(tool.current_free())
	ctx.dup_scale_free = true
	assert_true(tool.current_free())


## set_free() is DupScalePanel's Decimal Grid checkbox entry point -- sets ctx.dup_scale_free AND
## refreshes the already-visible preview, unlike setting ctx.dup_scale_free directly above.
func test_set_free_updates_ctx_and_keeps_preview_live() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var ctx: ToolContext = s["ctx"]
	var canvas: CanvasView = s["canvas"]
	tool.activate()
	tool.set_free(true)
	assert_true(ctx.dup_scale_free)
	assert_true(tool.current_free())
	assert_true(canvas.has_dup_scale_preview())


## Free mode commits genuinely off-grid vertices -- the default shrink (1.0) against a square's
## irrational corner-to-center radius guarantees a fractional scale factor, so at least one new
## vertex must land off the integer grid.
func test_free_commit_places_fractional_vertices() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	ctx.dup_scale_free = true
	tool.activate()
	var emitted: Array = []
	tool.duplicated.connect(func(ids: Dictionary) -> void: emitted.append(ids))
	tool.confirm()
	var new_vertices: Array = (emitted[0] as Dictionary)["vertices"]
	assert_not_empty(new_vertices)
	var any_fractional := false
	for vid in new_vertices:
		var p := doc.vertices.get_pos(int(vid))
		if not is_equal_approx(p.x, roundf(p.x)) or not is_equal_approx(p.y, roundf(p.y)):
			any_fractional = true
	assert_true(any_fractional)


## Snap mode (the default) keeps rounding every new vertex to the integer grid -- same setup as
## the Free test above, just with the flag left at its default.
func test_snap_commit_keeps_whole_integer_vertices() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	tool.activate()
	var emitted: Array = []
	tool.duplicated.connect(func(ids: Dictionary) -> void: emitted.append(ids))
	tool.confirm()
	var new_vertices: Array = (emitted[0] as Dictionary)["vertices"]
	assert_not_empty(new_vertices)
	for vid in new_vertices:
		var p := doc.vertices.get_pos(int(vid))
		assert_true(is_equal_approx(p.x, roundf(p.x)))
		assert_true(is_equal_approx(p.y, roundf(p.y)))


func test_secondary_toggles_scale_mode() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	tool.activate()
	assert_eq(tool.current_mode(), TopologyOps.ScaleMode.UNIFORM)
	tool.on_secondary(Vector2i.ZERO)
	assert_eq(tool.current_mode(), TopologyOps.ScaleMode.INSET)
	tool.on_secondary(Vector2i.ZERO)
	assert_eq(tool.current_mode(), TopologyOps.ScaleMode.UNIFORM)


func test_confirm_commits_exactly_one_undo_step_and_emits() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var ctx: ToolContext = s["ctx"]
	tool.activate()
	var before_faces := doc.faces.size()
	var emitted: Array = []
	tool.duplicated.connect(func(ids: Dictionary) -> void: emitted.append(ids))
	assert_false(ctx.history.can_undo())
	tool.confirm()
	assert_eq(doc.faces.size(), before_faces + 1)
	assert_eq(emitted.size(), 1)
	assert_false(canvas.has_dup_scale_preview())
	assert_true(ctx.history.can_undo())
	var snap: Dictionary = ctx.history.undo(ctx.make_entry())["doc"]
	doc.restore(snap)
	assert_eq(doc.faces.size(), before_faces)
	assert_false(ctx.history.can_undo())  # exactly one step -- nothing left after the single undo


func test_on_pressed_commits_regardless_of_cell() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	tool.activate()
	var before_faces := doc.faces.size()
	tool.on_pressed(Vector2i(999, 999), false)  # click location is irrelevant -- always centered
	assert_eq(doc.faces.size(), before_faces + 1)


func test_second_commit_with_no_target_left_is_noop() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	tool.activate()
	tool.confirm()
	var after_first := doc.faces.size()
	tool.confirm()
	assert_eq(doc.faces.size(), after_first)


func test_cancel_before_commit_leaves_doc_untouched() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	tool.activate()
	var before_verts := doc.vertices.size()
	var before_faces := doc.faces.size()
	assert_true(tool.cancel())
	assert_eq(doc.vertices.size(), before_verts)
	assert_eq(doc.faces.size(), before_faces)
	assert_false(canvas.has_dup_scale_preview())
	assert_false(tool.cancel())  # nothing left to cancel a second time


func test_deactivate_clears_preview() -> void:
	var s := _setup()
	var tool: DuplicateScaleTool = s["tool"]
	var canvas: CanvasView = s["canvas"]
	tool.activate()
	assert_true(canvas.has_dup_scale_preview())
	tool.deactivate()
	assert_false(canvas.has_dup_scale_preview())
