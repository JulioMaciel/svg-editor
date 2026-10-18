extends "res://tests/framework/node_test_case.gd"
## SvgNodeTool: anchor and handle editing. Driven through a real mounted CanvasView so the tool
## reads a real cursor_world() and world_pick_tol(), the same way it does in the app.


var _ctx: ToolContext
var _tool: SvgNodeTool
var _doc: AssetDocument
var _canvas: CanvasView
var _node_id := -1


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
	_tool = SvgNodeTool.new(_ctx)
	_tool.activate()
	_node_id = _square(Vector2.ZERO, Vector2(10, 10))
	_ctx.svg_selection.select_only(_node_id)


func _square(a: Vector2, b: Vector2) -> int:
	var id := _doc.svg.add(SvgNode.Kind.PATH)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	_doc.svg.get_node(id).subpaths = [sp]
	return id


func _sp() -> SvgSubpath:
	return _doc.svg.get_node(_node_id).subpaths[0]


func _press(world: Vector2, additive: bool = false) -> void:
	_canvas.set_cursor_world_for_test(world)
	_tool.on_pressed(Vector2i(world), additive)


func _drag(world: Vector2) -> void:
	_canvas.set_cursor_world_for_test(world)
	_tool.on_dragged(Vector2i(world))


func _release(world: Vector2) -> void:
	_canvas.set_cursor_world_for_test(world)
	_tool.on_released(Vector2i(world))


# --- anchors -------------------------------------------------------------------------------------

func test_pressing_an_anchor_selects_it() -> void:
	_press(Vector2(10, 0))
	assert_eq(_ctx.svg_selection.anchor_node, _node_id)
	assert_eq(_ctx.svg_selection.anchor_count(), 1)
	assert_true(_ctx.svg_selection.has_anchor(_node_id, SvgSelection.anchor_key(0, 1)))


func test_dragging_an_anchor_moves_it() -> void:
	_press(Vector2(10, 0))
	_drag(Vector2(13, 2))
	_release(Vector2(13, 2))
	assert_eq(_sp().anchors[1], Vector2(13, 2))
	assert_eq(_sp().anchors[0], Vector2.ZERO, "the other anchors must not move")


func test_an_anchor_drag_snaps_to_the_decimal_grid() -> void:
	_press(Vector2(10, 0))
	_drag(Vector2(10.06, 0.0))
	_release(Vector2(10.06, 0.0))
	assert_eq(_sp().anchors[1], Vector2(10.1, 0.0))


func test_a_whole_anchor_drag_is_one_undo_step() -> void:
	_press(Vector2(10, 0))
	_drag(Vector2(11, 0))
	_drag(Vector2(12, 0))
	_release(Vector2(12, 0))
	assert_eq(_ctx.history._undo.size(), 1)


func test_selecting_an_anchor_without_dragging_pushes_no_undo_step() -> void:
	_press(Vector2(10, 0))
	_release(Vector2(10, 0))
	assert_eq(_ctx.history._undo.size(), 0)


func test_several_selected_anchors_drag_together() -> void:
	_press(Vector2(0, 0))
	_release(Vector2(0, 0))
	_press(Vector2(10, 0), true)
	_drag(Vector2(12, 0))
	_release(Vector2(12, 0))
	assert_eq(_sp().anchors[0], Vector2(2, 0))
	assert_eq(_sp().anchors[1], Vector2(12, 0))
	assert_eq(_sp().anchors[2], Vector2(10, 10), "an unselected anchor stays put")


func test_pressing_empty_space_clears_the_selection() -> void:
	_press(Vector2(50, 50))
	assert_true(_ctx.svg_selection.is_empty())


func test_a_locked_node_does_not_move() -> void:
	_doc.svg.get_node(_node_id).locked = true
	_press(Vector2(10, 0))
	_drag(Vector2(14, 0))
	_release(Vector2(14, 0))
	assert_eq(_sp().anchors[1], Vector2(10, 0))


# --- handles -------------------------------------------------------------------------------------

func test_dragging_a_handle_bends_the_segment() -> void:
	_sp().out_handles[0] = Vector2(2, 0)
	_ctx.svg_selection.select_anchor_only(_node_id, SvgSelection.anchor_key(0, 0))
	_press(Vector2(2, 0))          # the handle, drawn at anchor + offset
	_drag(Vector2(3, 4))
	_release(Vector2(3, 4))
	assert_eq(_sp().out_handles[0], Vector2(3, 4))


func test_a_handle_wins_over_the_anchor_beneath_it() -> void:
	# Handles are drawn on top and are the smaller target, so the pick order has to prefer them.
	_sp().out_handles[0] = Vector2(0.05, 0)
	_ctx.svg_selection.select_anchor_only(_node_id, SvgSelection.anchor_key(0, 0))
	_press(Vector2(0.05, 0))
	_drag(Vector2(1, 1))
	_release(Vector2(1, 1))
	assert_eq(_sp().out_handles[0], Vector2(1, 1))
	assert_eq(_sp().anchors[0], Vector2.ZERO)


func test_a_zero_handle_is_not_grabbable() -> void:
	# It sits exactly on its anchor; picking it would make the anchor unreachable.
	_ctx.svg_selection.select_anchor_only(_node_id, SvgSelection.anchor_key(0, 0))
	_press(Vector2(0, 0))
	_drag(Vector2(2, 2))
	_release(Vector2(2, 2))
	assert_eq(_sp().anchors[0], Vector2(2, 2), "the ANCHOR should have moved")
	assert_eq(_sp().out_handles[0], Vector2.ZERO)


func test_handles_are_only_picked_on_selected_anchors() -> void:
	_sp().out_handles[1] = Vector2(2, 0)
	_ctx.svg_selection.select_anchor_only(_node_id, SvgSelection.anchor_key(0, 0))
	_press(Vector2(12, 0))  # anchor 1's handle, but anchor 1 is not selected
	_drag(Vector2(13, 3))
	_release(Vector2(13, 3))
	assert_eq(_sp().out_handles[1], Vector2(2, 0), "an unselected anchor's handle is not grabbable")


# --- add / remove --------------------------------------------------------------------------------

func test_double_clicking_a_segment_inserts_an_anchor() -> void:
	_canvas.set_cursor_world_for_test(Vector2(5, 0))
	_tool.on_double_pressed(Vector2i(5, 0))
	assert_eq(_sp().size(), 5)
	assert_eq(_sp().anchors[1], Vector2(5, 0))
	assert_eq(_ctx.history._undo.size(), 1)


func test_the_inserted_anchor_becomes_the_selection() -> void:
	_canvas.set_cursor_world_for_test(Vector2(5, 0))
	_tool.on_double_pressed(Vector2i(5, 0))
	assert_true(_ctx.svg_selection.has_anchor(_node_id, SvgSelection.anchor_key(0, 1)))


func test_double_clicking_away_from_any_segment_does_nothing() -> void:
	_canvas.set_cursor_world_for_test(Vector2(50, 50))
	_tool.on_double_pressed(Vector2i(50, 50))
	assert_eq(_sp().size(), 4)


func test_right_clicking_an_anchor_removes_it() -> void:
	_canvas.set_cursor_world_for_test(Vector2(10, 0))
	_tool.on_secondary(Vector2i(10, 0))
	assert_eq(_sp().size(), 3)
	assert_eq(_ctx.history._undo.size(), 1)


func test_removing_enough_anchors_removes_the_node() -> void:
	# A subpath below two anchors draws nothing; leaving an invisible husk behind would be worse.
	for target in [Vector2(0, 10), Vector2(10, 10), Vector2(10, 0)]:
		_canvas.set_cursor_world_for_test(target)
		_tool.on_secondary(Vector2i(target))
	assert_false(_doc.svg.has(_node_id))


func test_right_clicking_empty_space_does_nothing() -> void:
	_canvas.set_cursor_world_for_test(Vector2(50, 50))
	_tool.on_secondary(Vector2i(50, 50))
	assert_eq(_sp().size(), 4)


# --- lifecycle -----------------------------------------------------------------------------------

func test_activating_shows_the_anchor_overlay_and_deactivating_hides_it() -> void:
	assert_true(_canvas.svg_paint.show_anchors)
	_tool.deactivate()
	assert_false(_canvas.svg_paint.show_anchors)


func test_cancel_reports_whether_anything_was_in_progress() -> void:
	assert_false(_tool.cancel())
	_press(Vector2(10, 0))
	assert_true(_tool.cancel())


func test_the_tool_is_inert_against_a_grid_document() -> void:
	_ctx.doc = AssetDocument.new()
	_press(Vector2(10, 0))
	_drag(Vector2(14, 0))
	_release(Vector2(14, 0))
	assert_eq(_ctx.history._undo.size(), 0)


## --- Regressions ---------------------------------------------------------------------------------

func test_shift_clicking_an_anchor_out_of_the_selection_does_not_run_away() -> void:
	# Regression: the drag delta was measured from the pressed anchor, which never moves once it has
	# been toggled OUT of the selection -- so the delta never shrank and every motion event
	# re-applied it, flinging the remaining anchors off-canvas.
	_press(Vector2(0, 0))
	_release(Vector2(0, 0))
	_press(Vector2(10, 0), true)      # anchor 1 joins the selection
	_release(Vector2(10, 0))
	_press(Vector2(10, 0), true)      # ...and leaves it again
	_drag(Vector2(11, 0))
	_drag(Vector2(12, 0))
	_drag(Vector2(13, 0))
	_release(Vector2(13, 0))
	assert_eq(_sp().anchors[1], Vector2(10, 0), "the deselected anchor must not move")
	assert_lt(_sp().anchors[0].length(), 4.0, "the remaining anchors must not run away")


func test_cancelling_a_drag_still_marks_the_document_changed() -> void:
	# Regression: cancel cleared its own flag without calling end_change, so a mid-drag Esc left the
	# geometry mutated but never fired model_changed -- the edit was silently never autosaved.
	var changes: Array = []
	_ctx.model_changed.connect(func() -> void: changes.append(1))
	_press(Vector2(10, 0))
	_drag(Vector2(13, 0))
	assert_true(_tool.cancel())
	assert_not_empty(changes, "cancel must close the change it opened")


func test_deactivating_mid_drag_still_marks_the_document_changed() -> void:
	var changes: Array = []
	_ctx.model_changed.connect(func() -> void: changes.append(1))
	_press(Vector2(10, 0))
	_drag(Vector2(13, 0))
	_tool.deactivate()
	assert_not_empty(changes)


# --- Session log (.claude/docs/SESSION_LOG.md "Toolbar coverage") ------------------------------

const LogCapture := preload("res://tests/framework/log_capture.gd")


func test_anchor_drag_and_removal_each_log_one_line() -> void:
	LogCapture.start()
	_press(Vector2(10, 0))
	_drag(Vector2(13, 2))
	_release(Vector2(13, 2))
	_canvas.set_cursor_world_for_test(Vector2(0, 10))
	_tool.on_secondary(Vector2i(0, 10))
	assert_eq(LogCapture.lines("[svg-node]"), PackedStringArray([
		"[svg-node] move n%d anchors=1 d=3,2" % _node_id, "[svg-node] remove n%d s0a3" % _node_id]))
	LogCapture.stop()
