extends "res://tests/framework/node_test_case.gd"
## SvgSelectTool: picking, marquee, and moving nodes by their own transform. Driven through a real
## mounted CanvasView so the tool reads a real `cursor_world()`, which is the whole point -- it
## ignores the Vector2i cell the canvas hands it and works in float space.


var _ctx: ToolContext
var _tool: SvgSelectTool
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
	_tool = SvgSelectTool.new(_ctx)
	_tool.activate()


func _square(a: Vector2, b: Vector2, parent: int = -1) -> int:
	var id := _doc.svg.add(SvgNode.Kind.PATH, parent)
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in [a, Vector2(b.x, a.y), b, Vector2(a.x, b.y)]:
		sp.add_anchor(p)
	_doc.svg.get_node(id).subpaths = [sp]
	return id


## Puts the canvas cursor at a world point, which is what the tool actually reads.
func _at(world: Vector2) -> void:
	_canvas.set_cursor_world_for_test(world)


func _press(world: Vector2, additive: bool = false) -> void:
	_at(world)
	_tool.on_pressed(Vector2i(world), additive)


func _drag(world: Vector2) -> void:
	_at(world)
	_tool.on_dragged(Vector2i(world))


func _release(world: Vector2) -> void:
	_at(world)
	_tool.on_released(Vector2i(world))


func _origin(id: int) -> Vector2:
	return _doc.svg.get_node(id).transform.origin


# --- picking -------------------------------------------------------------------------------------

func test_pressing_a_node_selects_it() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_press(Vector2(5, 5))
	_release(Vector2(5, 5))
	assert_true(_ctx.svg_selection.has(id))


func test_pressing_empty_space_clears_the_selection() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_ctx.svg_selection.select_only(id)
	_press(Vector2(50, 50))
	assert_true(_ctx.svg_selection.is_empty())


func test_an_additive_press_adds_to_the_selection() -> void:
	var a := _square(Vector2.ZERO, Vector2(4, 4))
	var b := _square(Vector2(8, 8), Vector2(12, 12))
	_press(Vector2(2, 2))
	_release(Vector2(2, 2))
	_press(Vector2(10, 10), true)
	_release(Vector2(10, 10))
	assert_true(_ctx.svg_selection.has(a))
	assert_true(_ctx.svg_selection.has(b))


func test_pressing_an_already_selected_node_keeps_a_multi_selection() -> void:
	# Otherwise dragging a multi-selection by one of its members would collapse it to that one node.
	var a := _square(Vector2.ZERO, Vector2(4, 4))
	var b := _square(Vector2(8, 8), Vector2(12, 12))
	_ctx.svg_selection.select_many(PackedInt32Array([a, b]))
	_press(Vector2(2, 2))
	assert_eq(_ctx.svg_selection.count(), 2)


func test_an_alt_press_over_a_node_starts_a_marquee_and_never_moves_it() -> void:
	var big := _square(Vector2.ZERO, Vector2(40, 40))
	var small := _square(Vector2(10, 10), Vector2(14, 14))
	_ctx.svg_selection.select_only(big)
	_at(Vector2(5, 5))  # over `big`, which a plain press would grab and drag
	_tool._press(false, true)
	assert_true(_ctx.svg_selection.is_empty())  # a plain press drops the selection, like empty space
	_drag(Vector2(30, 30))
	_release(Vector2(30, 30))
	assert_eq(_origin(big), Vector2.ZERO)  # the press grabbed nothing, so the drag moved nothing
	assert_eq(Array(_ctx.svg_selection.ids()), [small])  # the marquee (5,5)-(30,30) encloses only `small`


# --- moving --------------------------------------------------------------------------------------

func test_dragging_moves_the_selected_node_by_its_transform() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_press(Vector2(5, 5))
	_drag(Vector2(8, 6))
	_release(Vector2(8, 6))
	assert_eq(_origin(id), Vector2(3, 1))
	# The geometry itself is untouched -- that is what makes a move cheap and a group move free.
	assert_eq(_doc.svg.get_node(id).subpaths[0].anchors[0], Vector2.ZERO)


func test_a_move_snaps_to_the_decimal_grid() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_press(Vector2(5, 5))
	_drag(Vector2(5.037, 5.0))
	_release(Vector2(5.037, 5.0))
	assert_eq(_origin(id), Vector2(0.0, 0.0))
	_press(Vector2(5, 5))
	_drag(Vector2(5.06, 5.0))
	_release(Vector2(5.06, 5.0))
	assert_eq(_origin(id), Vector2(0.1, 0.0))


func test_a_whole_drag_is_one_undo_step() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_press(Vector2(5, 5))
	_drag(Vector2(6, 5))
	_drag(Vector2(7, 5))
	_drag(Vector2(8, 5))
	_release(Vector2(8, 5))
	assert_eq(_origin(id), Vector2(3, 0))
	assert_eq(_ctx.history._undo.size(), 1)


func test_a_click_with_no_movement_pushes_no_undo_step() -> void:
	_square(Vector2.ZERO, Vector2(10, 10))
	_press(Vector2(5, 5))
	_release(Vector2(5, 5))
	assert_eq(_ctx.history._undo.size(), 0)


func test_moving_several_nodes_moves_all_of_them() -> void:
	var a := _square(Vector2.ZERO, Vector2(4, 4))
	var b := _square(Vector2(8, 8), Vector2(12, 12))
	_ctx.svg_selection.select_many(PackedInt32Array([a, b]))
	_press(Vector2(2, 2))
	_drag(Vector2(4, 2))
	_release(Vector2(4, 2))
	assert_eq(_origin(a), Vector2(2, 0))
	assert_eq(_origin(b), Vector2(2, 0))


func test_a_child_of_a_selected_group_is_not_moved_twice() -> void:
	var g := _doc.svg.add(SvgNode.Kind.GROUP)
	var kid := _square(Vector2.ZERO, Vector2(4, 4), g)
	_ctx.svg_selection.select_many(PackedInt32Array([g, kid]))
	_press(Vector2(2, 2))
	_drag(Vector2(5, 2))
	_release(Vector2(5, 2))
	assert_eq(_origin(g), Vector2(3, 0))
	assert_eq(_origin(kid), Vector2.ZERO, "the group's transform already carries the child")


func test_a_move_inside_a_scaled_group_tracks_the_cursor() -> void:
	# The world delta has to be converted into the node's PARENT space, or a node inside a scaled
	# group drifts away from the pointer.
	var g := _doc.svg.add(SvgNode.Kind.GROUP)
	_doc.svg.get_node(g).transform = Transform2D.IDENTITY.scaled(Vector2(2, 2))
	var kid := _square(Vector2.ZERO, Vector2(4, 4), g)
	_ctx.svg_selection.select_only(kid)
	_press(Vector2(4, 4))
	_drag(Vector2(6, 4))
	_release(Vector2(6, 4))
	assert_eq(_origin(kid), Vector2(1, 0), "2 world cells inside a 2x group is 1 local unit")


func test_a_locked_node_does_not_move() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_ctx.svg_selection.select_only(id)
	_doc.svg.get_node(id).locked = true
	_press(Vector2(5, 5))
	_drag(Vector2(9, 5))
	_release(Vector2(9, 5))
	assert_eq(_origin(id), Vector2.ZERO)


func test_cancel_puts_a_drag_back() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	_press(Vector2(5, 5))
	_drag(Vector2(9, 5))
	assert_true(_tool.cancel())
	assert_eq(_origin(id), Vector2.ZERO)


func test_cancel_with_nothing_in_progress_reports_false() -> void:
	assert_false(_tool.cancel())


# --- marquee -------------------------------------------------------------------------------------

func test_a_marquee_selects_what_it_encloses() -> void:
	var inside := _square(Vector2(1, 1), Vector2(4, 4))
	_square(Vector2(20, 20), Vector2(30, 30))
	_press(Vector2(0, 0))
	_drag(Vector2(6, 6))
	_release(Vector2(6, 6))
	assert_eq(_ctx.svg_selection.ids(), PackedInt32Array([inside]))


func test_a_marquee_over_nothing_leaves_an_empty_selection() -> void:
	_square(Vector2(20, 20), Vector2(30, 30))
	_press(Vector2(0, 0))
	_drag(Vector2(6, 6))
	_release(Vector2(6, 6))
	assert_true(_ctx.svg_selection.is_empty())


func test_a_marquee_pushes_no_undo_step() -> void:
	_square(Vector2(1, 1), Vector2(4, 4))
	_press(Vector2(0, 0))
	_drag(Vector2(6, 6))
	_release(Vector2(6, 6))
	assert_eq(_ctx.history._undo.size(), 0)


func test_the_tool_is_inert_against_a_grid_document() -> void:
	var grid := AssetDocument.new()
	_ctx.doc = grid
	_press(Vector2(5, 5))
	_drag(Vector2(9, 5))
	_release(Vector2(9, 5))
	assert_eq(_ctx.history._undo.size(), 0)


# --- Session log (.claude/docs/SESSION_LOG.md "Toolbar coverage") ------------------------------

const LogCapture := preload("res://tests/framework/log_capture.gd")


func test_a_committed_move_logs_its_node_count_and_delta() -> void:
	var id := _square(Vector2.ZERO, Vector2(10, 10))
	LogCapture.start(true)
	_press(Vector2(5, 5))
	_drag(Vector2(8, 6))
	_release(Vector2(8, 6))
	assert_eq(LogCapture.lines("[svg-select]"), PackedStringArray([
		"[svg-select] move nodes=1 d=3,1", "[svg-select] move n=n%d" % id]))
	LogCapture.stop()
