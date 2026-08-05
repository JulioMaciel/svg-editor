class_name OutlineApplySession
extends RefCounted
## Live apply of a outline style to the current selection, with commit/cancel — mirrors
## RecolorSession but for edges' (style, stroke, width) instead of color alone. begin() snapshots
## the target edges (selected edges directly, selected faces expanded to their boundary edges via
## TopologyOps.boundary_edge_ids); preview(style_id) live-links+resolves WITHOUT touching history
## (so dragging a picker doesn't spam undo); commit(style_id) lands the change as a single undo
## step; cancel() restores the originals. Pure logic over the document + history (via ToolContext)
## so it stays unit-testable; the shell drives it from the Outline dock / GG popup signals.

var _ctx: ToolContext
var _edges: Dictionary[int, Dictionary] = {}  # eid -> {"style", "stroke", "width", "roughness", "bowing", "sketch_passes"}
var _library: OutlineStyleLibrary
var _active := false


func _init(ctx: ToolContext) -> void:
	_ctx = ctx


func active() -> bool:
	return _active


## Snapshots the originals of the given face/edge ids and starts a session. Faces expand to their
## boundary edges. Returns true if there is anything to apply to.
func begin(faces: Array[int], edges: Array[int], library: OutlineStyleLibrary) -> bool:
	_library = library
	_edges.clear()
	var eids: Dictionary[int, bool] = {}
	for eid in edges:
		eids[eid] = true
	for fid in faces:
		for eid in TopologyOps.boundary_edge_ids(_ctx.doc, fid):
			eids[eid] = true
	for eid in eids:
		var e := _ctx.doc.edges.get_edge(eid)
		if e != null:
			_edges[eid] = {"style": e.style, "stroke": e.stroke, "width": e.width,
				"roughness": e.roughness, "bowing": e.bowing, "sketch_passes": e.sketch_passes,
				"dash_length": e.dash_length, "dash_gap": e.dash_gap, "cap": e.cap, "join": e.join,
				"line_count": e.line_count, "line_gap": e.line_gap}
	_active = not _edges.is_empty()
	return _active


## The style id to seed a picker with: the first target edge's linked style, or -1.
func seed_style() -> int:
	for eid in _edges:
		return _ctx.doc.edges.get_edge(eid).style
	return -1


func preview(style_id: int) -> void:
	if not _active:
		return
	_apply(style_id)
	_ctx.doc.emit_changed()  # canvas redraw only; no history, no dirty flag


func commit(style_id: int) -> void:
	if not _active:
		return
	_active = false
	# Rewind to the originals so begin_change snapshots the pre-apply state, then apply once — the
	# live preview already mutated the model, so this collapses the whole drag into one undo step.
	_restore()
	_ctx.begin_change()
	_apply(style_id)
	_ctx.end_change()


func cancel() -> void:
	if not _active:
		return
	_active = false
	_restore()
	_ctx.doc.emit_changed()


func _apply(style_id: int) -> void:
	var s := _library.get_style(style_id) if _library != null else null
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e == null:
			continue
		e.style = style_id
		if s != null:
			e.stroke = s.color
			e.width = s.width
			e.roughness = s.roughness
			e.bowing = s.bowing
			e.sketch_passes = s.sketch_passes
			e.dash_length = s.dash_length
			e.dash_gap = s.dash_gap
			e.cap = s.cap
			e.join = s.join
			e.line_count = s.line_count
			e.line_gap = s.line_gap
		elif style_id == -1:
			e.stroke = Color.TRANSPARENT
			e.width = 1
			e.roughness = 0.0
			e.bowing = 0.0
			e.sketch_passes = 1
			e.dash_length = 0.0
			e.dash_gap = 0.0
			e.cap = StrokeRibbon.Cap.ROUND
			e.join = StrokeRibbon.Join.ROUND
			e.line_count = 1
			e.line_gap = 0.0


func _restore() -> void:
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e == null:
			continue
		var orig: Dictionary = _edges[eid]
		e.style = int(orig["style"])
		e.stroke = orig["stroke"]
		e.width = int(orig["width"])
		e.roughness = float(orig["roughness"])
		e.bowing = float(orig["bowing"])
		e.sketch_passes = int(orig["sketch_passes"])
		e.dash_length = float(orig["dash_length"])
		e.dash_gap = float(orig["dash_gap"])
		e.cap = int(orig["cap"])
		e.join = int(orig["join"])
		e.line_count = int(orig["line_count"])
		e.line_gap = float(orig["line_gap"])
