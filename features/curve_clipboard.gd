class_name CurveClipboard
extends RefCounted
## Curve mode's Copy/Paste pair: lifts one edge's bow into a session-scoped buffer, then stamps it
## onto any other edge(s). One instance lives on the shell (never persisted, never per-document --
## a copied curve is portable across assets, since nothing about it is tied to a vertex id).
##
## Unlike CurveMatch (which needs the two edges to be positionally coincident and copies raw
## offsets), Paste retargets: control points are stored in the SOURCE edge's own local frame --
## `u` along its chord, `v` perpendicular, both normalized by chord length -- and rebuilt in the
## target's frame on paste. So the same bow lands on a longer, shorter, or differently-angled edge
## looking proportionally identical rather than comically over/undersized or pointing sideways
## (same "scale by chord-length ratio" reasoning TopologyOps.continue_curve_to_neighbor already
## applies to its tangent).
##
## That frame is direction-sensitive on purpose: an edge stored back-to-front has a flipped `u` AND
## a flipped `v`, so pasting onto the mirrored half of a symmetric shape -- whose loop walks the
## other way round -- reproduces the bow mirrored, which is what "copy this curve onto that edge"
## means there. Copying a STRAIGHT edge is allowed and stamps STRAIGHT (the buffer holds whatever
## the source was); extras ("force" handles) come across in the same frame.

var _kind: int = -1  # EdgeData.CurveKind, or -1 for an empty buffer
var _cp1: Vector2 = Vector2.ZERO  # every stored offset is in the source edge's (u, v) frame, chord-length-normalized
var _cp2: Vector2 = Vector2.ZERO
var _extra_cp1: Array[Vector2] = []
var _extra_cp2: Array[Vector2] = []


## Whether anything has been copied yet (the gate the shell greys Paste on).
func has_curve() -> bool:
	return _kind != -1


## The buffered EdgeData.CurveKind, or -1 when empty -- test/UI seam.
func kind() -> int:
	return _kind


## Lifts `edge_id`'s curve into the buffer, in that edge's own local frame. Returns false (buffer
## untouched) for a missing edge or a degenerate zero-length chord, which has no frame to express
## the offsets in.
func copy_from(doc: AssetDocument, edge_id: int) -> bool:
	var e := doc.edges.get_edge(edge_id)
	if e == null:
		return false
	var frame := _frame(doc, e)
	if frame.is_empty():
		return false
	var u: Vector2 = frame["u"]
	var v: Vector2 = frame["v"]
	var inv_len: float = 1.0 / float(frame["len"])
	_kind = e.curve
	_cp1 = _to_local(e.cp1, u, v, inv_len)
	_cp2 = _to_local(e.cp2, u, v, inv_len)
	_extra_cp1 = _to_locals(e.extra_cp1, u, v, inv_len)
	_extra_cp2 = _to_locals(e.extra_cp2, u, v, inv_len)
	return true


## Stamps the buffered curve onto every edge in `edge_ids`, rebuilt in each target's own frame.
## Returns how many edges actually changed. Pure op: the caller owns begin_change/end_change (see
## `would_change` for the read-only pre-check that keeps a no-op paste from pushing an undo step).
func paste_into(doc: AssetDocument, edge_ids: Array[int]) -> int:
	if not has_curve():
		return 0
	var changed := 0
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var want := _rebuilt_for(doc, e)
		if want.is_empty() or not _differs(e, want):
			continue
		e.curve = _kind
		e.cp1 = want["cp1"]
		e.cp2 = want["cp2"]
		e.extra_cp1 = want["extra_cp1"]
		e.extra_cp2 = want["extra_cp2"]
		e.border_authored = true  # a user gesture authored this curve; harmless on a non-border edge
		changed += 1
	return changed


## Whether pasting would change any edge in `edge_ids` -- the read-only gate the caller uses to skip
## ctx.begin_change(), which snapshots unconditionally.
func would_change(doc: AssetDocument, edge_ids: Array[int]) -> bool:
	if not has_curve():
		return false
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var want := _rebuilt_for(doc, e)
		if not want.is_empty() and _differs(e, want):
			return true
	return false


## The buffered curve expressed in `e`'s own frame: {"cp1", "cp2", "extra_cp1", "extra_cp2"},
## or {} for a degenerate chord.
func _rebuilt_for(doc: AssetDocument, e: EdgeData) -> Dictionary:
	var frame := _frame(doc, e)
	if frame.is_empty():
		return {}
	var u: Vector2 = frame["u"]
	var v: Vector2 = frame["v"]
	var l: float = frame["len"]
	return {
		"cp1": _to_world(_cp1, u, v, l),
		"cp2": _to_world(_cp2, u, v, l),
		"extra_cp1": _to_worlds(_extra_cp1, u, v, l),
		"extra_cp2": _to_worlds(_extra_cp2, u, v, l),
	}


## Approximate throughout: a paste rebuilds offsets through trig, so an exact `!=` would call the
## very curve it just wrote "different" on the next click and push an undo step per repeat.
func _differs(e: EdgeData, want: Dictionary) -> bool:
	return (e.curve != _kind
		or not e.cp1.is_equal_approx(want["cp1"])
		or not e.cp2.is_equal_approx(want["cp2"])
		or not _offsets_equal(e.extra_cp1, want["extra_cp1"])
		or not _offsets_equal(e.extra_cp2, want["extra_cp2"]))


static func _offsets_equal(a: Array[Vector2], b: Array[Vector2]) -> bool:
	if a.size() != b.size():
		return false
	for i in a.size():
		if not a[i].is_equal_approx(b[i]):
			return false
	return true


## An edge's local frame: {"u": chord direction, "v": its perpendicular, "len": chord length}, or
## {} when the chord is degenerate (no direction to build a frame from).
func _frame(doc: AssetDocument, e: EdgeData) -> Dictionary:
	var chord := doc.vertices.get_pos(e.b) - doc.vertices.get_pos(e.a)
	var l := chord.length()
	if l < 0.0001:
		return {}
	var u := chord / l
	return {"u": u, "v": Vector2(-u.y, u.x), "len": l}


static func _to_local(d: Vector2, u: Vector2, v: Vector2, inv_len: float) -> Vector2:
	return Vector2(d.dot(u), d.dot(v)) * inv_len


static func _to_locals(src: Array[Vector2], u: Vector2, v: Vector2, inv_len: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for d in src:
		out.append(_to_local(d, u, v, inv_len))
	return out


static func _to_world(d: Vector2, u: Vector2, v: Vector2, l: float) -> Vector2:
	return (u * d.x + v * d.y) * l


static func _to_worlds(src: Array[Vector2], u: Vector2, v: Vector2, l: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for d in src:
		out.append(_to_world(d, u, v, l))
	return out
