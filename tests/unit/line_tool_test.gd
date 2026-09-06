extends "res://tests/framework/node_test_case.gd"
## LineTool: click-chain creation of a closed ribbon-shape FACE (2 width vertices per clicked
## point, offset ±1 unit perpendicular to the local path direction -- see
## TopologyOps.add_line_shape/ribbon_loop_points), fixed black fill default; right-click undoes a
## point, Esc abandons, Enter/click-on-last-point/deactivate commits.


func _setup() -> Dictionary:
	var canvas := CanvasView.new()
	_mount(canvas)
	canvas.set_pref_decimal_grid(false)  # tests assume whole-cell snapping unless they opt in via set_modifier_override_for_test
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
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "line": LineTool.new(ctx)}


func test_press_appends_points_without_writing_model() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	assert_eq(doc.vertices.size(), 0)  # nothing committed until finish
	assert_eq(doc.edges.size(), 0)


func test_hover_shows_line_preview_after_first_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.has_line_preview())
	line.on_pressed(Vector2i(0, 0), false)
	assert_true(canvas.has_line_preview())
	line.on_hover(Vector2i(2, 2))
	assert_true(canvas.has_line_preview())


func test_pressing_last_point_again_finishes_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.on_pressed(Vector2i(1, 0), false)  # same cell as last placed point -> finish
	assert_eq(doc.vertices.size(), 4)  # 2 clicked points * 2 width vertices each
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.size(), 1)
	assert_false(canvas.has_line_preview())


func test_confirm_commits_chain_as_one_undo_step() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(2, 0), false)
	line.on_pressed(Vector2i(2, 2), false)
	line.confirm()
	assert_eq(doc.vertices.size(), 6)  # 3 clicked points * 2 width vertices each
	assert_eq(doc.edges.size(), 6)
	assert_eq(doc.faces.size(), 1)
	assert_true(ctx.history.can_undo())
	ctx.history.undo(ctx.make_entry())
	assert_false(ctx.history.can_undo())  # exactly one entry was pushed for the whole chain


func test_confirm_with_fewer_than_two_points_creates_nothing() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.confirm()
	assert_eq(doc.vertices.size(), 0)


func test_secondary_undoes_last_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.on_secondary(Vector2i(1, 0))
	line.on_pressed(Vector2i(0, 0), false)  # back to the only remaining point -> finish (1 point = no-op)
	assert_eq(doc.vertices.size(), 0)


func test_cancel_abandons_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.cancel()
	assert_false(canvas.has_line_preview())
	line.confirm()  # nothing left to commit
	assert_eq(doc.vertices.size(), 0)


func test_deactivate_commits_in_progress_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.deactivate()
	assert_eq(doc.vertices.size(), 4)
	assert_eq(doc.edges.size(), 4)
	assert_eq(doc.faces.size(), 1)


## Regression: drawing a new line while an unrelated shape is focused in the Layers panel used to
## leave the new line's own vertices out of CanvasView's edit-focus scope entirely (a stale snapshot
## from before this chain existed) -- unpickable from the moment it's drawn. Same bug class as
## AddShapeTool's and EditTool's edge-insert fix.
func test_finish_keeps_new_line_in_scope_when_another_shape_focused() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	var layer := doc.layers.order()[0]
	var other_fid := TopologyOps.add_default_shape(doc, Vector2i(20, 20), 4, layer, Color.RED)
	var comp := TopologyOps.connected_component(doc, SelectionModel.Kind.FACE, other_fid)
	var other_verts: Array[int] = []
	for v in comp["vertices"]:
		other_verts.append(int(v))
	canvas.set_edit_focus(other_verts)  # as if the OTHER shape's row was clicked in the Layers panel
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.confirm()
	for id in doc.vertices.ids():
		if not other_verts.has(id):
			assert_true(canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, id))  # the new line's own vertex


## New lines always fill solid black -- the tool's own fixed default (a Border can be added
## afterward via the Layers panel, same as any other shape).
func test_finish_uses_fixed_black_fill_default() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.confirm()
	assert_eq(doc.faces.size(), 1)
	for fid in doc.faces.ids():
		assert_eq(doc.faces.get_face(fid).fill, Color.BLACK)


## Each clicked point's two width vertices sit exactly ±1 grid unit perpendicular to the segment
## direction -- a horizontal segment's normal is vertical, so a straight 2-point chain along the
## x-axis produces a rectangle 2 units tall.
func test_straight_segment_offsets_perpendicular_by_one_unit() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(4, 0), false)
	line.confirm()
	var ys: Array = []
	for id in doc.vertices.ids():
		ys.append(doc.vertices.get_pos(id).y)
	ys.sort()
	assert_eq(ys[0], -1.0)
	assert_eq(ys[ys.size() - 1], 1.0)


## Before any point is placed, hovering still shows a live preview -- a short stub straddling the
## cursor -- same idiom AddShapeTool's ghost gives before the first click.
func test_hover_shows_idle_preview_before_first_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.has_line_preview())
	line.on_hover(Vector2i(3, 3))
	assert_true(canvas.has_line_preview())


## Finishing a chain clears the preview outright -- it does not fall back to the idle stub using a
## stale cursor point (only a fresh on_hover brings the idle stub back).
func test_finish_clears_preview_instead_of_showing_stale_idle_stub() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(1, 0), false)
	line.confirm()
	assert_false(canvas.has_line_preview())


## Wheel widens/narrows the ribbon, same scroll-to-resize convention AddShapeTool uses; the change
## is reflected in the next commit.
func test_scroll_changes_width() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_scroll(2)  # 1.0 default + 2 -> 3.0
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(4, 0), false)
	line.confirm()
	var ys: Array = []
	for id in doc.vertices.ids():
		ys.append(doc.vertices.get_pos(id).y)
	ys.sort()
	assert_eq(ys[0], -3.0)
	assert_eq(ys[ys.size() - 1], 3.0)


## Width resets to the 1.0 default on deactivate, mirroring AddShapeTool's own _half reset.
func test_deactivate_resets_width() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_scroll(5)
	line.deactivate()  # commits nothing (no chain), just resets width
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(4, 0), false)
	line.confirm()
	var ys: Array = []
	for id in doc.vertices.ids():
		ys.append(doc.vertices.get_pos(id).y)
	ys.sort()
	assert_eq(ys[0], -1.0)


func _screen_for(world: Vector2) -> Vector2:
	return Vector2(60.0, 60.0) + world * CanvasView.BASE_CELL_PX


## Holding Shift places points on the live fractional cursor position (0.1 grid), not the
## pre-snapped whole cell -- forced via the test seam since headless tests can't press real keys.
func test_shift_places_point_on_decimal_grid() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.set_modifier_override_for_test(true)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.34, 0.0)))
	line.on_pressed(Vector2i(0, 0), false)  # cell arg ignored while forced decimal -- cursor_world() drives it
	canvas.set_cursor_for_test(_screen_for(Vector2(4.0, 0.0)))
	line.on_pressed(Vector2i(4, 0), false)
	line.confirm()
	var xs: Array = []
	for id in doc.vertices.ids():
		xs.append(doc.vertices.get_pos(id).x)
	xs.sort()
	assert_true(is_equal_approx(xs[0], 0.3))  # snapped to the nearest 0.1 cell, not rounded to whole cell 0


## Without Shift, the same fractional cursor position is ignored -- the point still lands on the
## whole cell passed in.
func test_no_shift_places_point_on_whole_cell_despite_fractional_cursor() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.set_modifier_override_for_test(false)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.34, 0.0)))
	line.on_pressed(Vector2i(0, 0), false)
	line.on_pressed(Vector2i(4, 0), false)
	line.confirm()
	var xs: Array = []
	for id in doc.vertices.ids():
		xs.append(doc.vertices.get_pos(id).x)
	xs.sort()
	assert_eq(xs[0], 0.0)
