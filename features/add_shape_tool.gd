class_name AddShapeTool
extends Tool
## Creation tool: a click drops a ready-made square centered on the clicked cell (active layer,
## current fill; a darker shade for the outline stroke), then emits `shape_added` so the shell
## hands off to Vertex mode for immediate deforming.

signal shape_added

const DEFAULT_HALF := 4


func on_pressed(cell: Vector2i, _additive: bool) -> void:
	ctx.begin_change()
	var stroke := ctx.color.darkened(0.35)
	var fid := TopologyOps.add_default_shape(ctx.doc, cell, DEFAULT_HALF, ctx.active_layer, ctx.color, stroke, ctx.width)
	ctx.end_change()
	DebugLog.line("[add] shape f%d at %d,%d" % [fid, cell.x, cell.y])
	shape_added.emit()
