class_name PenTool
extends Tool
## Pen tool — draws continuous straight lines (edges). Each click places/reuses a grid vertex and
## connects it to the previous one. Clicking the start vertex (with >= 3 points) adds the closing
## edge and ends the chain (an outline; it does NOT fill — use the Face tool for fills). The whole
## chain is one undo step (snapshot pushed on the first click). Esc / tool-switch ends the chain.

var _last := -1
var _start := -1
var _chain := PackedInt32Array()


func deactivate() -> void:
	_reset()


func cancel() -> void:
	_reset()


func on_pressed(cell: Vector2i, _additive: bool) -> void:
	if _last == -1:
		ctx.begin_change()
		var sv := TopologyOps.vertex_at_or_create(ctx.doc, cell)
		_start = sv
		_last = sv
		_chain = PackedInt32Array([sv])
		ctx.end_change()
		_show_preview()
		DebugLog.line("[pen] start v%d at %d,%d" % [sv, cell.x, cell.y])
		return

	var vid := TopologyOps.vertex_at_or_create(ctx.doc, cell)
	if vid == _last:
		return
	if vid == _start and _chain.size() >= 3:
		TopologyOps.connect_vertices(ctx.doc, _last, _start, ctx.active_layer, ctx.color, ctx.width)
		ctx.end_change()
		DebugLog.line("[pen] close outline (%d edges)" % _chain.size())
		_reset()
		return

	TopologyOps.connect_vertices(ctx.doc, _last, vid, ctx.active_layer, ctx.color, ctx.width)
	_chain.append(vid)
	_last = vid
	ctx.end_change()
	_show_preview()
	DebugLog.line("[pen] edge to v%d (chain %d)" % [vid, _chain.size()])


func _show_preview() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_pen_preview(_last)


func _reset() -> void:
	_last = -1
	_start = -1
	_chain = PackedInt32Array()
	if ctx.canvas != null:
		ctx.canvas.clear_pen_preview()
