class_name FaceTool
extends Tool
## Face tool — defines a filled polygon. Each click places/reuses a grid vertex (no edges drawn);
## clicking the start vertex (with >= 3 points) creates a filled face from the loop. The whole
## loop is one undo step. Esc / tool-switch abandons the in-progress loop. Use the current paint
## color as the fill. (Outlines/strokes are the Pen tool's job.)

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
		return

	var vid := TopologyOps.vertex_at_or_create(ctx.doc, cell)
	if vid == _last:
		return
	if vid == _start and _chain.size() >= 3:
		var fid := TopologyOps.close_face(ctx.doc, _chain, ctx.active_layer, ctx.color)
		ctx.end_change()
		DebugLog.line("[face] fill f%d (%d verts)" % [fid, _chain.size()])
		_reset()
		return

	_chain.append(vid)
	_last = vid
	ctx.end_change()
	_show_preview()


func _show_preview() -> void:
	if ctx.canvas != null:
		ctx.canvas.set_pen_preview(_last)


func _reset() -> void:
	_last = -1
	_start = -1
	_chain = PackedInt32Array()
	if ctx.canvas != null:
		ctx.canvas.clear_pen_preview()
