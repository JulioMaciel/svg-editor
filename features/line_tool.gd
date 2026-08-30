class_name LineTool
extends Tool
## Add-Line tool: click-chains points into a closed, width-adjustable RIBBON-SHAPE FACE (fill, not
## a stroke -- see TopologyOps.add_line_shape/ribbon_loop_points), straight from point to point, no
## auto-curves or extension past what was clicked. Each click appends a point (reusing/sharing an
## existing vertex at that cell's offset positions); clicking again on the last-placed point,
## pressing Enter, or switching away commits the chain as one undo step. Esc abandons it instead.
## Right-click pops the last point. Every new line always starts flat black (own fixed default,
## independent of the shared paint color) -- same "no styling until you set one" convention shapes
## already follow; a border can be added afterward via the Layers panel's "Add Border" action, same
## as any other shape.
##
## Before any point is placed (and right after activating), hovering shows a short idle stub
## straddling the cursor -- a live "this is where/how wide an edge would be" preview, same idiom
## AddShapeTool's ghost gives from the moment the tool is picked.
##
## Wheel resizes the ribbon's half-width, same scroll-to-resize convention AddShapeTool's shapes
## use. The View Options decimal-grid toggle (CanvasView.is_pref_decimal_grid) switches point
## placement (and its live preview) to the 0.1 decimal grid, reading the canvas's live fractional
## cursor position instead of the pre-rounded whole cell -- same "read cursor_world() instead of
## the snapped cell" idiom EditTool's decimal-drag path uses, same toggle both tools now share.

const DEFAULT_HALF_WIDTH := 1.0
const MAX_HALF_WIDTH := 32.0  # upper clamp for scroll-resizing

var _cells: Array[Vector2] = []
var _cursor_point := Vector2.ZERO
var _half_width: float = DEFAULT_HALF_WIDTH  # current preview/placement half-width; scroll-adjusted, reset in deactivate()
var _modifier_override = null  # test seam: null = read CanvasView.is_pref_decimal_grid, true/false = forced result


func activate() -> void:
	if ctx.canvas != null:
		_cursor_point = _point_for(ctx.canvas.cursor_cell())
		_refresh_preview()


func deactivate() -> void:
	_finish()
	_half_width = DEFAULT_HALF_WIDTH


## Esc: abandon the in-progress chain without creating anything.
## Returns true when there was a chain to abandon.
func cancel() -> bool:
	var had_chain := not _cells.is_empty()
	_cells.clear()
	if ctx.canvas != null:
		ctx.canvas.clear_line_preview()
	return had_chain


## Enter: commit the in-progress chain.
func confirm() -> void:
	_finish()


func on_hover(cell: Vector2i) -> void:
	_cursor_point = _point_for(cell)
	_refresh_preview()


## Clicking the last-placed point again (incl. a double-click landing on the same cell) finishes
## the chain instead of adding a degenerate zero-length segment.
func on_pressed(cell: Vector2i, _additive: bool) -> void:
	var pt := _point_for(cell)
	if not _cells.is_empty() and pt == _cells[_cells.size() - 1]:
		_finish()
		return
	_cells.append(pt)
	_refresh_preview()


## Right-click: undo the last placed point.
func on_secondary(_cell: Vector2i) -> void:
	if _cells.is_empty():
		return
	_cells.remove_at(_cells.size() - 1)
	_refresh_preview()


## Wheel while previewing: widens/narrows the ribbon by 1 grid unit per notch (clamped to
## [1, MAX_HALF_WIDTH]), same convention as AddShapeTool's shape-size scroll.
func on_scroll(delta: int) -> void:
	_half_width = clampf(_half_width + delta, 1.0, MAX_HALF_WIDTH)
	_refresh_preview()


func _finish() -> void:
	if _cells.size() >= 2:
		ctx.begin_change()
		var fid := TopologyOps.add_line_shape(ctx.doc, _cells, ctx.active_layer, Color.BLACK, _half_width)
		ctx.end_change()
		# Keep the freshly-drawn shape inside the Layers panel's edit-focus scope, if one is active --
		# same reasoning as AddShapeTool: a stale focus snapshot has no way to know about ids that
		# didn't exist before this shape was drawn.
		if ctx.canvas != null and fid != -1:
			for v in ctx.doc.faces.get_face(fid).loop:
				ctx.canvas.add_edit_focus_vertex(int(v))
		DebugLog.line("[line] ribbon shape (%d pts)" % _cells.size())
	_cells.clear()
	if ctx.canvas != null:
		ctx.canvas.clear_line_preview()


## Live ghost: the chain placed so far plus the current cursor point as a provisional last point --
## or, with no points placed yet, a degenerate 2-point ribbon (the cursor point doubled) which
## renders as a short stub straddling it (see CanvasView._draw_line_preview), so the tool always
## shows a preview matching the current width from the moment it's activated/hovered.
func _refresh_preview() -> void:
	if ctx.canvas == null:
		return
	var pts: Array[Vector2] = _cells.duplicate()
	if pts.is_empty():
		pts.append(_cursor_point)
	pts.append(_cursor_point)
	ctx.canvas.set_line_preview(TopologyOps.ribbon_loop_points(pts, _half_width))


## This press/hover's point: whole-cell normally, or the live 0.1-cell fractional cursor position
## while the decimal grid toggle is on -- see _decimal_active.
func _point_for(cell: Vector2i) -> Vector2:
	if _decimal_active() and ctx.canvas != null:
		return (ctx.canvas.cursor_world() * 10.0).round() / 10.0
	return Vector2(cell)


func _decimal_active() -> bool:
	if _modifier_override != null:
		return _modifier_override
	return ctx.canvas != null and ctx.canvas.is_pref_decimal_grid()


## Test seam: forces _decimal_active()'s result instead of depending on the live
## CanvasView.is_pref_decimal_grid() state.
func set_modifier_override_for_test(v) -> void:
	_modifier_override = v
