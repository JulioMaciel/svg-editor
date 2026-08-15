class_name RawStrokeEditSession
extends RefCounted
## Live apply of literal stroke fields (color/width/roughness/bowing/sketch_passes/dash/cap/join/
## line_count/line_gap/gradient) to one or more edges, with commit/cancel -- writes the values
## directly onto each target edge, never through a named OutlineStyleLibrary entry (there's no
## id-link on EdgeData at all). Backs the middle-click single-segment editor and the shift+click
## whole-line editor for standalone Lines, AND (since the outline redesign) the whole-shape editor
## for a FACE's boundary edges, all via LineToolController -- one edge id or a whole edge-id set both
## just go through begin(edge_ids). `fields["gradient_stops"]` (from ColorEditPopup's embedded
## Gradient section) decides flat vs gradient on every apply -- >=2 stops writes a fresh per-edge
## EdgeGradient (own clone each, own axis at render/export time, see EdgeData.gradient_axis), fewer
## than 2 clears any existing gradient back to the literal `stroke` color. Either way this is ONE
## session/ONE undo step covering every field at once, gradient included.

var _ctx: ToolContext
var _edges: Dictionary[int, Dictionary] = {}  # eid -> {"stroke", "width", "roughness", "bowing", "sketch_passes", "dash_length", "dash_gap", "cap", "join", "line_count", "line_gap", "gradient": EdgeGradient or null}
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
		var snap := _snapshot(_ctx.doc.edges.get_edge(eid))
		var g: EdgeGradient = snap["gradient"]
		var stops: Array[FaceGradient.Stop] = []
		if g != null:
			for s in g.stops:
				stops.append(s.clone())
		snap["gradient_stops"] = stops
		snap["gradient_tip_fade"] = g.tip_fade if g != null else false
		return snap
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
		"cap": e.cap, "join": e.join, "line_count": e.line_count, "line_gap": e.line_gap,
		"gradient": e.gradient.clone() if e.gradient != null else null}


func _apply(fields: Dictionary) -> void:
	# Dictionary.get()'s own [] fallback is a loosely-typed Array, which fails a strict runtime
	# assignment into an Array[Stop]-typed var when the key is absent -- start from a genuinely
	# typed empty literal instead and only overwrite it when the key is actually present.
	var gstops: Array[FaceGradient.Stop] = []
	if fields.has("gradient_stops"):
		gstops = fields["gradient_stops"]
	for eid in _edges:
		var e := _ctx.doc.edges.get_edge(eid)
		if e == null:
			continue
		if gstops.size() >= 2:
			var eg := EdgeGradient.new()
			eg.stops = FaceGradient.clone_stops(gstops)
			# tip_fade is Butt-cap-only (see EdgeGradient's own doc comment) -- enforced here, the
			# one choke point every apply goes through, rather than re-checked at render time.
			eg.tip_fade = bool(fields.get("gradient_tip_fade", false)) and int(fields["cap"]) == StrokeRibbon.Cap.BUTT
			_ctx.doc.edges.set_gradient(eid, eg)  # also resyncs e.stroke to the first stop (resolved cache)
		else:
			e.stroke = fields["stroke"]
			_ctx.doc.edges.clear_gradient(eid)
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
		var og: EdgeGradient = orig["gradient"]
		if og != null:
			_ctx.doc.edges.set_gradient(eid, og.clone())
		else:
			_ctx.doc.edges.clear_gradient(eid)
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
