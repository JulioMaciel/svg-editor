class_name RawStrokeEditSession
extends RefCounted
## Live apply of literal stroke fields (color/width/roughness/bowing/sketch_passes/dash/cap/join/
## line_count/line_gap) to one or more edges, with commit/cancel -- writes the values directly onto
## each target edge, never through a named OutlineStyleLibrary entry (there's no id-link on EdgeData
## at all). Backs the middle-click single-segment editor and the shift+click whole-line editor for
## standalone Lines, AND (since the outline redesign) the whole-shape editor for a FACE's boundary
## edges, all via LineToolController -- one edge id or a whole edge-id set both just go through
## begin(edge_ids).

var _ctx: ToolContext
var _edges: Dictionary[int, Dictionary] = {}  # eid -> {"stroke", "width", "roughness", "bowing", "sketch_passes", "dash_length", "dash_gap", "cap", "join", "line_count", "line_gap"}
var _active := false


func _init(ctx: ToolContext) -> void:
	_ctx = ctx


func active() -> bool:
	return _active


## Snapshots the originals of `edge_ids` and starts a session. Returns true if there is anything to
## edit (a caller should never pass ids that resolve to nothing, but stays defensive).
func begin(edge_ids: Array[int]) -> bool:
	_edges.clear()
	for eid in edge_ids:
		var e := _ctx.doc.edges.get_edge(eid)
		if e != null:
			_edges[eid] = _snapshot(e)
	_active = not _edges.is_empty()
	return _active


## The field values to seed the popup with: the first target edge's current values.
func seed_values() -> Dictionary:
	for eid in _edges:
		return _snapshot(_ctx.doc.edges.get_edge(eid))
	return {}


func preview(fields: Dictionary) -> void:
	if not _active:
		return
	_apply(fields)
	_ctx.doc.emit_changed()  # canvas redraw only; no history, no dirty flag


func commit(fields: Dictionary) -> void:
	if not _active:
		return
	_active = false
	# Rewind to the originals so begin_change snapshots the pre-edit state, then apply once — the
	# live preview already mutated the model, so this collapses the whole drag into one undo step.
	_restore()
	_ctx.begin_change()
	_apply(fields)
	_ctx.end_change()


func cancel() -> void:
	if not _active:
		return
	_active = false
	_restore()
	_ctx.doc.emit_changed()


func _snapshot(e: EdgeData) -> Dictionary:
	return {"stroke": e.stroke, "width": e.width, "roughness": e.roughness, "bowing": e.bowing,
		"sketch_passes": e.sketch_passes, "dash_length": e.dash_length, "dash_gap": e.dash_gap,
		"cap": e.cap, "join": e.join, "line_count": e.line_count, "line_gap": e.line_gap}


func _apply(fields: Dictionary) -> void:
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e == null:
			continue
		e.stroke = fields["stroke"]
		e.width = float(fields["width"])
		e.roughness = float(fields["roughness"])
		e.bowing = float(fields["bowing"])
		e.sketch_passes = int(fields["sketch_passes"])
		e.dash_length = float(fields["dash_length"])
		e.dash_gap = float(fields["dash_gap"])
		e.cap = int(fields["cap"])
		e.join = int(fields["join"])
		e.line_count = int(fields["line_count"])
		e.line_gap = float(fields["line_gap"])


func _restore() -> void:
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e == null:
			continue
		var orig: Dictionary = _edges[eid]
		e.stroke = orig["stroke"]
		e.width = float(orig["width"])
		e.roughness = float(orig["roughness"])
		e.bowing = float(orig["bowing"])
		e.sketch_passes = int(orig["sketch_passes"])
		e.dash_length = float(orig["dash_length"])
		e.dash_gap = float(orig["dash_gap"])
		e.cap = int(orig["cap"])
		e.join = int(orig["join"])
		e.line_count = int(orig["line_count"])
		e.line_gap = float(orig["line_gap"])
