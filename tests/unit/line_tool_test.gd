extends "res://tests/framework/node_test_case.gd"
## LineTool: a press-drag-release commits a straight 2-point Line; click-click-click chains anchors
## into an N-point open path (right-click undoes a point, Esc abandons, Enter/click-on-last-point/
## deactivate commits) -- see .claude/docs/LINES.md. Drag-vs-chain is decided only on the very first
## point (see the tool's own class doc); `_click` below simulates a plain click as press+release at
## the same cell, which always stays under the drag epsilon.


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
	ctx.line_default_width = 1.0  # one cell wide, so the widths below read in cells
	return {"canvas": canvas, "doc": doc, "ctx": ctx, "line": LineTool.new(ctx)}


## A plain click: press then release at the same cell -- for the FIRST point of a fresh Line this
## resolves the drag-vs-chain decision to "chain" (distance 0 never crosses DRAG_EPSILON); for any
## point after the first it's a mid-chain append, which already happens on press alone (the release
## call is then a harmless no-op, since on_released's own `_pressed` guard was never armed for a
## mid-chain press).
func _click(line: LineTool, cell: Vector2i) -> void:
	line.on_pressed(cell, false)
	line.on_released(cell)


func _lone_line(doc: AssetDocument) -> LineData:
	return doc.lines.get_line(doc.lines.ids()[0])


func test_click_appends_points_without_writing_model() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	assert_eq(doc.vertices.size(), 0)  # nothing committed until finish
	assert_eq(doc.edges.size(), 0)
	assert_eq(doc.lines.count(), 0)


func test_hover_shows_line_preview_after_first_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.previews.has_line())
	_click(line, Vector2i(0, 0))
	assert_true(canvas.previews.has_line())
	line.on_hover(Vector2i(2, 2))
	assert_true(canvas.previews.has_line())


func test_pressing_last_point_again_finishes_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	_click(line, Vector2i(1, 0))  # same cell as last placed point -> finish
	assert_eq(doc.vertices.size(), 2)  # one per clicked point, not the old 2N ribbon
	assert_eq(doc.edges.size(), 1)
	assert_eq(doc.lines.count(), 1)
	assert_false(canvas.previews.has_line())


func test_confirm_commits_chain_as_one_undo_step() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(2, 0))
	_click(line, Vector2i(2, 2))
	line.confirm()
	assert_eq(doc.vertices.size(), 3)
	assert_eq(doc.edges.size(), 2)
	assert_eq(doc.lines.count(), 1)
	assert_true(ctx.history.can_undo())
	ctx.history.undo(ctx.make_entry())
	assert_false(ctx.history.can_undo())  # exactly one entry was pushed for the whole chain


func test_confirm_with_fewer_than_two_points_creates_nothing() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	line.confirm()
	assert_eq(doc.vertices.size(), 0)
	assert_eq(doc.lines.count(), 0)


func test_secondary_undoes_last_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	line.on_secondary(Vector2i(1, 0))
	_click(line, Vector2i(0, 0))  # back to the only remaining point -> finish (1 point = no-op)
	assert_eq(doc.vertices.size(), 0)
	assert_eq(doc.lines.count(), 0)


func test_cancel_abandons_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	assert_true(line.cancel())
	assert_false(canvas.previews.has_line())
	line.confirm()  # nothing left to commit
	assert_eq(doc.vertices.size(), 0)


## An armed-but-not-yet-released first press (mid-decision between drag and chain) is also
## something Esc must abandon -- new state this tool's rewrite introduced (see its own class doc).
func test_cancel_abandons_an_armed_but_unreleased_first_press() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	line.on_pressed(Vector2i(0, 0), false)  # no release yet
	assert_true(line.cancel())
	# The press never resolved into a chain point or a drag -- releasing now must do nothing.
	line.on_released(Vector2i(0, 0))
	var doc: AssetDocument = s["doc"]
	assert_eq(doc.lines.count(), 0)


func test_deactivate_commits_in_progress_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	line.deactivate()
	assert_eq(doc.vertices.size(), 2)
	assert_eq(doc.edges.size(), 1)
	assert_eq(doc.lines.count(), 1)


## Regression: drawing a new Line while an unrelated shape is focused in the Layers panel used to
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
	var comp := TopologyQueries.connected_component(doc, SelectionModel.Kind.FACE, other_fid)
	var other_verts: Array[int] = []
	for v in comp["vertices"]:
		other_verts.append(int(v))
	canvas.scope.set_edit_focus(other_verts)  # as if the OTHER shape's row was clicked in the Layers panel
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	line.confirm()
	for id in doc.vertices.ids():
		if not other_verts.has(id):
			assert_true(canvas.scope.is_in_edit_scope(SelectionModel.Kind.VERTEX, id))  # the new line's own vertex


## A fresh Line always starts at ctx.line_default_* -- ToolContext's own field default is
## Color.BLACK/MITER/BUTT/1.0, unchanged by anything else in this test.
func test_finish_uses_ctx_line_defaults() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	line.confirm()
	assert_eq(doc.lines.count(), 1)
	var l := _lone_line(doc)
	assert_eq(l.outline_color, Color.BLACK)
	assert_eq(l.outline_join, FaceData.OutlineJoin.MITER)
	assert_eq(l.outline_cap, LineData.LineCap.BUTT)
	assert_eq(l.outline_width, 1.0)


## A Line's chain vertices sit exactly on the clicked path -- no perpendicular offset vertices at
## all (unlike the old ribbon-shape face this tool used to commit); width lives purely as the
## LineData's own live-resolved outline property.
func test_finish_places_vertices_exactly_on_the_clicked_path() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(4, 0))
	line.confirm()
	var l := _lone_line(doc)
	assert_eq(l.chain.size(), 2)
	assert_eq(doc.vertices.get_pos(int(l.chain[0])), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(int(l.chain[1])), Vector2(4, 0))


## Before any point is placed, hovering still shows a live preview -- a short stub straddling the
## cursor -- same idiom AddShapeTool's ghost gives before the first click.
func test_hover_shows_idle_preview_before_first_point() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	assert_false(canvas.previews.has_line())
	line.on_hover(Vector2i(3, 3))
	assert_true(canvas.previews.has_line())


## Finishing a chain clears the preview outright -- it does not fall back to the idle stub using a
## stale cursor point (only a fresh on_hover brings the idle stub back).
func test_finish_clears_preview_instead_of_showing_stale_idle_stub() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))
	line.confirm()
	assert_false(canvas.previews.has_line())


## Wheel widens/narrows the Line by a fixed 0.05 cells a notch, same scroll-to-resize convention AddShapeTool
## uses; the change is reflected in the next commit's own outline_width (cells).
func test_scroll_changes_width() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_scroll(40)  # 1 cell default + 40 notches x 0.05 -> 3 cells
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(4, 0))
	line.confirm()
	assert_true(is_equal_approx(_lone_line(doc).outline_width, 3.0))


## The sticky default is in cells: a Line starts `line_default_width` wide whatever px_per_cell is, and the
## wheel never narrows it below one notch (0.05 cells).
func test_a_line_starts_at_the_sticky_width_in_cells() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var ctx: ToolContext = s["ctx"]
	ctx.line_default_width = 0.3
	line.deactivate()  # reseeds from the context
	line.on_scroll(-100)
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(4, 0))
	line.confirm()
	assert_eq(_lone_line(doc).outline_width, LineTool.SCROLL_STEP)  # clamped at one notch
	var s2 := _setup()
	var line2: LineTool = s2["line"]
	var doc2: AssetDocument = s2["doc"]
	var ctx2: ToolContext = s2["ctx"]
	ctx2.line_default_width = 0.5
	line2.deactivate()
	_click(line2, Vector2i(0, 0))
	_click(line2, Vector2i(4, 0))
	line2.confirm()
	assert_eq(_lone_line(doc2).outline_width, 0.5)


## Width resets to ctx.line_default_width on deactivate -- transient per-session only, mirroring
## AddShapeTool's own `_half`/DEFAULT_HALF precedent (this tool's own scroll never writes the
## sticky default itself; only the Outline panel's own controls do, once armed on a selected Line).
func test_deactivate_resets_width_to_ctx_default() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_scroll(5)
	line.deactivate()  # commits nothing (no chain), just resets width
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(4, 0))
	line.confirm()
	assert_eq(_lone_line(doc).outline_width, 1.0)


## --- Drag gesture: a press-drag-release makes a straight 2-point Line ---------------------------

func test_drag_past_the_epsilon_commits_a_straight_two_point_line() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_dragged(Vector2i(4, 0))  # world distance 4.0, well past DRAG_EPSILON
	line.on_released(Vector2i(4, 0))
	assert_eq(doc.lines.count(), 1)
	var l := _lone_line(doc)
	assert_eq(l.chain.size(), 2)
	assert_eq(doc.vertices.get_pos(int(l.chain[0])), Vector2(0, 0))
	assert_eq(doc.vertices.get_pos(int(l.chain[1])), Vector2(4, 0))


func test_drag_shows_a_two_point_preview_while_in_progress() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var canvas: CanvasView = s["canvas"]
	line.on_pressed(Vector2i(0, 0), false)
	assert_false(canvas.previews.has_line())  # not yet resolved into drag or click
	line.on_dragged(Vector2i(4, 0))
	assert_true(canvas.previews.has_line())


func test_drag_commit_is_one_undo_step() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var ctx: ToolContext = s["ctx"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_dragged(Vector2i(4, 0))
	line.on_released(Vector2i(4, 0))
	assert_true(ctx.history.can_undo())
	ctx.history.undo(ctx.make_entry())
	assert_false(ctx.history.can_undo())


## Releasing back at (or near) the press point -- never crossing DRAG_EPSILON -- reads as a plain
## click instead: the press point becomes the chain's first anchor, nothing commits yet.
func test_release_without_crossing_the_epsilon_falls_back_to_a_click() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	line.on_pressed(Vector2i(0, 0), false)
	line.on_released(Vector2i(0, 0))
	assert_eq(doc.lines.count(), 0)  # nothing committed -- only the first chain point was placed
	_click(line, Vector2i(4, 0))  # mid-chain now -- finishes a plain 2-point chain instead
	line.confirm()
	assert_eq(doc.lines.count(), 1)
	assert_eq(_lone_line(doc).chain.size(), 2)


## The drag-to-2pt gesture applies ONLY to the very first point of a fresh Line -- once the chain
## already holds a point, on_pressed's own mid-chain branch appends immediately and on_dragged/
## on_released for that press are no-ops (their `_pressed` guard was never armed for a mid-chain
## press), matching Figma's own pen tool (never drag-extends an already-started chain).
func test_drag_does_not_trigger_mid_chain() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(1, 0))  # cells now [(0,0), (1,0)]
	line.on_pressed(Vector2i(5, 5), false)  # mid-chain -- appended immediately on press
	line.on_dragged(Vector2i(9, 9))  # no-op: _pressed was never armed for this press
	line.on_released(Vector2i(9, 9))  # no-op, same reason
	line.confirm()
	assert_eq(doc.lines.count(), 1)
	assert_eq(_lone_line(doc).chain.size(), 3)  # (0,0), (1,0), (5,5) -- the drag/release changed nothing


func _screen_for(world: Vector2) -> Vector2:
	return Vector2(60.0, 60.0) + world * CanvasCamera.BASE_CELL_PX


## Holding Shift places points on the live fractional cursor position (0.1 grid), not the
## pre-snapped whole cell -- forced via the test seam since headless tests can't press real keys.
func test_shift_places_point_on_decimal_grid() -> void:
	var s := _setup()
	var line: LineTool = s["line"]
	var doc: AssetDocument = s["doc"]
	var canvas: CanvasView = s["canvas"]
	line.set_modifier_override_for_test(true)
	canvas.set_cursor_for_test(_screen_for(Vector2(0.34, 0.0)))
	_click(line, Vector2i(0, 0))  # cell arg ignored while forced decimal -- cursor_world() drives it
	canvas.set_cursor_for_test(_screen_for(Vector2(4.0, 0.0)))
	_click(line, Vector2i(4, 0))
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
	_click(line, Vector2i(0, 0))
	_click(line, Vector2i(4, 0))
	line.confirm()
	var xs: Array = []
	for id in doc.vertices.ids():
		xs.append(doc.vertices.get_pos(id).x)
	xs.sort()
	assert_eq(xs[0], 0.0)
