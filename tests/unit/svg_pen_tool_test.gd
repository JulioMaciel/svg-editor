extends "res://tests/framework/node_test_case.gd"
## SvgPenTool: building a path click by click, drag-for-a-curve, the three ways to finish, and the
## "one undo step for the whole chain" contract.


var _ctx: ToolContext
var _tool: SvgPenTool
var _doc: AssetDocument
var _canvas: CanvasView


func before_test() -> void:
	super.before_test()
	_doc = AssetDocument.new()
	_doc.make_svg()
	_canvas = CanvasView.new()
	_mount(_canvas)
	_canvas.set_document(_doc)
	_ctx = ToolContext.new()
	_ctx.doc = _doc
	_ctx.selection = SelectionModel.new()
	_ctx.svg_selection = SvgSelection.new()
	_ctx.history = History.new()
	_ctx.canvas = _canvas
	_ctx.color = Color("336699")
	_tool = SvgPenTool.new(_ctx)
	_tool.activate()


func _click(world: Vector2) -> void:
	_canvas.set_cursor_world_for_test(world)
	_tool.on_pressed(Vector2i(world), false)
	_tool.on_released(Vector2i(world))


func _click_drag(at: Vector2, to: Vector2) -> void:
	_canvas.set_cursor_world_for_test(at)
	_tool.on_pressed(Vector2i(at), false)
	_canvas.set_cursor_world_for_test(to)
	_tool.on_dragged(Vector2i(to))
	_tool.on_released(Vector2i(to))


func _only_node() -> SvgNode:
	assert_eq(_doc.svg.size(), 1, "expected exactly one node")
	return _doc.svg.get_node(_doc.svg.roots()[0])


func test_the_first_click_creates_a_path() -> void:
	_click(Vector2(1, 1))
	assert_eq(_doc.svg.size(), 1)
	assert_eq(_only_node().subpaths[0].anchors[0], Vector2(1, 1))


func test_further_clicks_append_anchors() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_click(Vector2(4, 4))
	assert_eq(_only_node().subpaths[0].size(), 3)


func test_a_new_path_takes_the_current_paint_colour() -> void:
	_click(Vector2(0, 0))
	assert_eq(_only_node().fill, Color("336699"))


func test_anchors_snap_to_the_decimal_grid() -> void:
	_click(Vector2(1.06, 2.04))
	assert_eq(_only_node().subpaths[0].anchors[0], Vector2(1.1, 2.0))


func test_dragging_after_a_click_bends_that_anchor_symmetrically() -> void:
	_click(Vector2(0, 0))
	_click_drag(Vector2(4, 0), Vector2(4, 2))
	var sp := _only_node().subpaths[0]
	assert_eq(sp.out_handles[1], Vector2(0, 2))
	assert_eq(sp.in_handles[1], Vector2(0, -2), "the incoming side mirrors, so the curve runs smoothly")


func test_a_plain_click_leaves_a_corner() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	var sp := _only_node().subpaths[0]
	assert_eq(sp.out_handles[1], Vector2.ZERO)
	assert_true(sp.is_straight())


# --- finishing -----------------------------------------------------------------------------------

func test_confirm_finishes_the_path_open() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_tool.confirm()
	var sp := _only_node().subpaths[0]
	assert_false(sp.closed)
	assert_eq(sp.size(), 2)


func test_clicking_the_first_anchor_closes_the_path() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_click(Vector2(4, 4))
	_click(Vector2(0, 0))
	var sp := _only_node().subpaths[0]
	assert_true(sp.closed)
	assert_eq(sp.size(), 3, "closing must not stack a duplicate on the first anchor")


func test_closing_needs_at_least_three_anchors() -> void:
	# With two, a click back on the start is just another point, not a loop.
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_click(Vector2(0, 0))
	assert_false(_only_node().subpaths[0].closed)


func test_cancel_discards_the_whole_path() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	assert_true(_tool.cancel())
	assert_eq(_doc.svg.size(), 0)


func test_cancel_with_nothing_in_progress_reports_false() -> void:
	assert_false(_tool.cancel())


func test_a_path_that_never_got_a_second_anchor_is_dropped() -> void:
	# One anchor draws nothing; leaving it would put an invisible row in the dock.
	_click(Vector2(0, 0))
	_tool.confirm()
	assert_eq(_doc.svg.size(), 0)


func test_deactivating_finishes_the_open_chain() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_tool.deactivate()
	assert_eq(_doc.svg.size(), 1)
	# A second confirm must not re-finish something already committed.
	_tool.confirm()
	assert_eq(_doc.svg.size(), 1)


# --- undo ----------------------------------------------------------------------------------------

func test_the_whole_chain_is_one_undo_step() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_click(Vector2(4, 4))
	_tool.confirm()
	assert_eq(_ctx.history._undo.size(), 1, "a five-click shape must not cost five Ctrl+Z")


func test_right_click_removes_the_last_anchor() -> void:
	_click(Vector2(0, 0))
	_click(Vector2(4, 0))
	_click(Vector2(4, 4))
	_tool.on_secondary(Vector2i(4, 4))
	assert_eq(_only_node().subpaths[0].size(), 2)


func test_right_clicking_away_every_anchor_abandons_the_path() -> void:
	_click(Vector2(0, 0))
	_tool.on_secondary(Vector2i(0, 0))
	assert_eq(_doc.svg.size(), 0)


func test_the_tool_is_inert_against_a_grid_document() -> void:
	_ctx.doc = AssetDocument.new()
	_click(Vector2(1, 1))
	assert_eq(_ctx.history._undo.size(), 0)


# --- Session log (.claude/docs/SESSION_LOG.md "Toolbar coverage") ------------------------------

const LogCapture := preload("res://tests/framework/log_capture.gd")


func test_a_finished_path_logs_its_anchor_count() -> void:
	LogCapture.start()
	_click(Vector2(1, 1))
	_click(Vector2(5, 1))
	_tool.confirm()
	assert_eq(LogCapture.lines("[svg-pen]"), PackedStringArray(["[svg-pen] n%d anchors=2 closed=false" % _only_node().id]))
	LogCapture.stop()
