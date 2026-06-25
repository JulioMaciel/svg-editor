class_name PaintTool
extends Tool
## Paint tool — recolors existing entities with the current paint color. Click a face to set its
## fill; click an edge to set its stroke. (Vertices have no color; clicking one is a no-op.) Each
## paint is its own undo step.


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	var hit := ctx.canvas.pick_at_cursor()
	var kind: int = hit["kind"]
	var id: int = hit["id"]
	if kind == SelectionModel.Kind.FACE:
		ctx.begin_change()
		ctx.doc.faces.set_fill(id, ctx.color)
		ctx.end_change()
		DebugLog.line("[paint] face f%d" % id)
	elif kind == SelectionModel.Kind.EDGE:
		ctx.begin_change()
		var e := ctx.doc.edges.get_edge(id)
		if e != null:
			e.stroke = ctx.color
		ctx.end_change()
		DebugLog.line("[paint] edge e%d" % id)
