class_name LineTool
extends Tool
## Pen tool: click-chain creation of a standalone open polyline (edges only, no face — see
## TopologyOps.add_open_polyline). Each click appends a point (reusing/sharing an existing vertex
## at that cell); clicking again on the last-placed point, pressing Enter, or switching away
## commits the chain as one undo step. Esc abandons it instead. Right-click pops the last point.
## Every new line always starts solid black, 1px, unlinked (own fixed default, independent of the
## shared paint color/active outline style) -- per-segment styling is done afterward via
## middle-click (single segment) / shift+click (whole line), see LineToolController.

var _cells: Array[Vector2i] = []
var _cursor := Vector2i.ZERO


func deactivate() -> void:
	_finish()


## Esc: abandon the in-progress chain without creating anything.
## Returns true when there was a chain to abandon.
func cancel() -> bool:
	var had_chain := not _cells.is_empty()
	_cells.clear()
	_refresh_preview()
	return had_chain


## Enter: commit the in-progress chain.
func confirm() -> void:
	_finish()


func on_hover(cell: Vector2i) -> void:
	_cursor = cell
	_refresh_preview()


## Clicking the last-placed point again (incl. a double-click landing on the same cell) finishes
## the chain instead of adding a degenerate zero-length segment.
func on_pressed(cell: Vector2i, _additive: bool) -> void:
	if not _cells.is_empty() and cell == _cells[_cells.size() - 1]:
		_finish()
		return
	_cells.append(cell)
	_refresh_preview()


## Right-click: undo the last placed point.
func on_secondary(_cell: Vector2i) -> void:
	if _cells.is_empty():
		return
	_cells.remove_at(_cells.size() - 1)
	_refresh_preview()


func _finish() -> void:
	if _cells.size() >= 2:
		ctx.begin_change()
		var ids := TopologyOps.add_open_polyline(ctx.doc, _cells, ctx.active_layer, Color.BLACK, 1)
		ctx.end_change()
		# Keep the freshly-drawn chain inside the Layers panel's edit-focus scope, if one is active --
		# same reasoning as AddShapeTool: a stale focus snapshot has no way to know about ids that
		# didn't exist before this line was drawn.
		if ctx.canvas != null:
			for v in ids:
				ctx.canvas.add_edit_focus_vertex(int(v))
		DebugLog.line("[line] open polyline (%d pts)" % _cells.size())
	_cells.clear()
	_refresh_preview()


func _refresh_preview() -> void:
	if ctx.canvas == null:
		return
	if _cells.is_empty():
		ctx.canvas.clear_line_preview()
	else:
		ctx.canvas.set_line_preview(_cells, _cursor)
