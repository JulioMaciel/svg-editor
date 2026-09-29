class_name ShapeBridge
extends RefCounted
## Bridge: joins two shapes into ONE across the gap between them -- the reverse of Split, see
## .claude/docs/TOPOLOGY_OPS.md "Bridge". The user picks the gap's 2 corner vertices on each shape (4 in
## all, Vertex mode); the edges between each shape's two corners that face the gap are deleted, two
## straight bridge edges join the corners across it, and the two loops splice into one. Exact: no vertex
## moves, nothing is minted or refit, every kept edge keeps its curve.
##
## Not Hull: Hull's result is convex, so a gap beside a shape's own concavity flattens the concavity too.
## Bridge fills only the gap polygon (the two facing arcs + the two bridges), never a shape's own dent.
##
## `plan` is the ONE legality predicate AND the plan (toolbar enablement and the op both read it);
## `apply` runs a plan in place: the BACKMOST of the two (true paint order) keeps its id, name, tags,
## paint and z-slot, and absorbs the other. Pure: no UI, no history.

## The merged ring's area must equal the two shapes' plus the gap's within this fraction -- a guard that
## the three really only meet along their boundaries (CompoundMerge.AREA_TOL's own scale).
const AREA_TOL := 1e-4
## A gap polygon of no more area than this (cells²) is no gap.
const GAP_EPS := 1e-6


## What bridging the 4 picked vertices `vids` would do, or why it can't:
## `{refusal: String}` alone when refused, else `{refusal: "", keep, gone, loop: PackedInt32Array,
## bridges: Array[Vector2i], doomed_edges: Array[int], doomed_verts: Array[int], gap_area: float}`.
static func plan(doc: AssetDocument, vids: Array[int]) -> Dictionary:
	if doc == null or doc.is_svg():
		return _refuse("grid assets only")
	if vids.size() != 4:
		return _refuse("select 4 vertices: the gap's 2 corners on each of 2 shapes")
	var picks: Dictionary[int, Array] = {}  # face id -> its picked vertex ids
	for v in vids:
		var fids := doc.faces.using_vertex(v)
		if fids.size() != 1:
			return _refuse("v%d is not on exactly one shape" % v)
		if not picks.has(fids[0]):
			picks[fids[0]] = []
		picks[fids[0]].append(v)
	if picks.size() != 2:
		return _refuse("pick 2 corners on each of 2 shapes")
	for fid: int in picks:
		if picks[fid].size() != 2:
			return _refuse("pick 2 corners on each of 2 shapes")
	var borders := TopologyOps.borders_by_parent(doc)
	for fid: int in picks:
		var why := _ineligible(doc, fid, borders)
		if why != "":
			return _refuse("f%d %s" % [fid, why])

	var pair: Array[int] = []
	pair.assign(picks.keys())
	var keep := pair[0] if _paint_rank(doc, pair[0]) < _paint_rank(doc, pair[1]) else pair[1]
	var gone := pair[1] if keep == pair[0] else pair[0]
	var fk := doc.faces.get_face(keep)
	var fg := doc.faces.get_face(gone)
	var poly_k := FaceBoundarySampler.face_polygon(doc, fk)
	var poly_g := FaceBoundarySampler.face_polygon(doc, fg)
	var overlap := 0.0
	for piece in Geometry2D.intersect_polygons(poly_k, poly_g):
		overlap += absf(TopologyOps.signed_area(piece))
	if overlap > GAP_EPS:
		return _refuse("the shapes overlap")

	var wind := signf(TopologyOps.signed_area(poly_k))
	var la := fk.loop
	var lb := fg.loop
	if signf(TopologyOps.signed_area(poly_g)) != wind:  # walk `gone` the way `keep` winds
		lb = lb.duplicate()
		lb.reverse()
	var area_in := absf(TopologyOps.signed_area(poly_k)) + absf(TopologyOps.signed_area(poly_g))
	var ka: PackedInt32Array = _indices(la, picks[keep])
	var kb: PackedInt32Array = _indices(lb, picks[gone])

	# Each shape gives up one of the two arcs between its corners; the right pair is the one whose
	# splice is a simple ring covering both shapes plus a real gap, and of those the smallest gap.
	var best: Dictionary = {}
	for arc_a: Vector2i in [Vector2i(ka[0], ka[1]), Vector2i(ka[1], ka[0])]:
		for arc_b: Vector2i in [Vector2i(kb[0], kb[1]), Vector2i(kb[1], kb[0])]:
			var c := _combo(doc, la, lb, arc_a, arc_b, wind, area_in)
			if not c.is_empty() and (best.is_empty() or float(c["gap_area"]) < float(best["gap_area"])):
				best = c
	if best.is_empty():
		return _refuse("no gap between those corners (a bridge would cross a shape)")

	var doomed_edges: Array[int] = []
	var doomed_verts: Array[int] = []
	_collect_arc(doc, la, best["arc_a"], doomed_edges, doomed_verts)
	_collect_arc(doc, lb, best["arc_b"], doomed_edges, doomed_verts)
	var why_not := _unsafe(doc, keep, gone, doomed_edges, doomed_verts)
	if why_not != "":
		return _refuse(why_not)
	return {"refusal": "", "keep": keep, "gone": gone, "loop": best["loop"], "bridges": best["bridges"],
		"doomed_edges": doomed_edges, "doomed_verts": doomed_verts, "gap_area": best["gap_area"]}


## Runs a `plan` (refused plans are a no-op, -1): deletes both facing arcs, adds the two straight
## bridges on `keep`'s layer, moves `gone`'s kept sides onto that layer, rewrites `keep`'s loop and
## drops `gone`'s face. Returns `keep`.
static func apply(doc: AssetDocument, p: Dictionary) -> int:
	if String(p.get("refusal", "?")) != "":
		return -1
	var keep: int = p["keep"]
	var gone: int = p["gone"]
	var layer := doc.faces.get_face(keep).layer
	for eid: int in p["doomed_edges"]:
		doc.edges.remove(eid)
	for br: Vector2i in p["bridges"]:
		TopologyOps.connect_vertices(doc, br.x, br.y, layer)
	var loop: PackedInt32Array = p["loop"]
	var n := loop.size()
	for i in n:
		var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
		if eid != -1 and doc.edges.get_edge(eid).layer != layer:
			doc.edges.set_layer(eid, layer)
	doc.faces.set_loop(keep, loop)
	doc.faces.remove(gone)
	for v: int in p["doomed_verts"]:
		if not doc.edges.touches_vertex(v) and not doc.faces.touches_vertex(v) and not doc.lines.touches_vertex(v):
			doc.vertices.remove(v)
	return keep


static func _refuse(reason: String) -> Dictionary:
	return {"refusal": reason}


## "" when `fid` may take part, else why not: a plain shape only -- not a Border or a Border's parent
## (`resync_borders` tracks its loop index for index), not a Shape Component master/instance or in a
## Component layer tree, not a compound member (v1), not on a locked layer.
static func _ineligible(doc: AssetDocument, fid: int, borders: Dictionary) -> String:
	var f := doc.faces.get_face(fid)
	if f.loop.size() < 3:
		return "has no area"
	if f.border_of != -1 or borders.has(fid):
		return "is or has a Border"
	if f.component_master or f.instance_of != -1 or ComponentOps.in_component_tree(doc, f.layer):
		return "is part of a Component"
	if f.part_of != -1 or not TopologyOps.find_parts(doc, fid).is_empty():
		return "is part of a compound shape"
	if doc.layers.is_locked(f.layer):
		return "is on a locked layer"
	return ""


## `fid`'s slot in TRUE paint order (layer by layer, then z-slot), back = smallest.
static func _paint_rank(doc: AssetDocument, fid: int) -> Vector2i:
	var layer := doc.faces.get_face(fid).layer
	return Vector2i(doc.layers.order().find(layer), doc.faces.ids_in_layer(layer).find(fid))


static func _indices(loop: PackedInt32Array, vids: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for v: int in vids:
		out.append(loop.find(v))
	return out


## Loop vertices from index `from` forward to `to`, both included.
static func _walk(loop: PackedInt32Array, from: int, to: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var n := loop.size()
	var i := from
	while true:
		out.append(int(loop[i]))
		if i == to:
			break
		i = (i + 1) % n
	return out


## One arc choice: `arc_a` (start, end) is the run of `la` given up, walked forward, same for `arc_b` on
## `lb` (both loops winding `wind`). The merged loop is `la` from the arc's end round to its start, then
## `lb` likewise; the bridges run arc_a.start -> arc_b.end and arc_b.start -> arc_a.end. Empty when the
## splice isn't a simple ring made of both shapes plus a real gap.
static func _combo(doc: AssetDocument, la: PackedInt32Array, lb: PackedInt32Array, arc_a: Vector2i,
		arc_b: Vector2i, wind: float, area_in: float) -> Dictionary:
	var bridges: Array[Vector2i] = [Vector2i(la[arc_a.x], lb[arc_b.y]), Vector2i(lb[arc_b.x], la[arc_a.y])]
	for br in bridges:
		if doc.edges.find_between(br.x, br.y) != -1:
			return {}
	var loop := _walk(la, arc_a.y, arc_a.x)
	loop.append_array(_walk(lb, arc_b.y, arc_b.x))
	var gap := _walk(la, arc_a.x, arc_a.y)
	gap.append_array(_walk(lb, arc_b.x, arc_b.y))
	var seen: Dictionary[Vector2, bool] = {}
	for v in loop:
		var p := doc.vertices.get_pos(int(v))
		if seen.has(p):
			return {}  # a zero-length bridge or a pinch is not one ring
		seen[p] = true
	var ring := _ring(doc, loop)
	var gap_ring := _ring(doc, gap)
	if not RingRefit.is_simple_ring(ring) or not RingRefit.is_simple_ring(gap_ring):
		return {}
	var merged := TopologyOps.signed_area(ring)
	var gap_area := absf(TopologyOps.signed_area(gap_ring))
	if signf(merged) != wind or gap_area <= GAP_EPS:
		return {}
	if absf(absf(merged) - (area_in + gap_area)) > AREA_TOL * maxf(1.0, absf(merged)):
		return {}
	return {"arc_a": arc_a, "arc_b": arc_b, "loop": loop, "bridges": bridges, "gap_area": gap_area}


## `loop` sampled side by side as the canvas samples a face (`FaceBoundarySampler.side`); a side with no
## edge yet -- a bridge -- is straight, which is what the bridge will be.
static func _ring(doc: AssetDocument, loop: PackedInt32Array) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := loop.size()
	for i in n:
		var seg := FaceBoundarySampler.side(doc, int(loop[i]), int(loop[(i + 1) % n]))
		for j in seg.size():
			if i > 0 and j == 0:
				continue
			pts.append(seg[j])
	if pts.size() > 1 and pts[0] == pts[pts.size() - 1]:
		pts.resize(pts.size() - 1)
	return pts


## The edges along `arc` (start, end) of `loop`, walked forward, and its vertices strictly between.
static func _collect_arc(doc: AssetDocument, loop: PackedInt32Array, arc: Vector2i, edges: Array[int],
		verts: Array[int]) -> void:
	var run := _walk(loop, arc.x, arc.y)
	for i in run.size() - 1:
		edges.append(doc.edges.find_between(int(run[i]), int(run[i + 1])))
		if i > 0:
			verts.append(int(run[i]))


## "" when nothing outside the two shapes rides on what the bridge deletes: every doomed edge exists and
## runs along no Line, every doomed vertex belongs to these two faces alone (no Line, no third edge, no
## per-vertex colour to lose) -- CompoundMerge._safe_to_rewrite's guard.
static func _unsafe(doc: AssetDocument, keep: int, gone: int, doomed_edges: Array[int],
		doomed_verts: Array[int]) -> String:
	for eid in doomed_edges:
		if eid == -1:
			return "a facing side has no edge"
		var e := doc.edges.get_edge(eid)
		for lid in doc.lines.using_vertex(e.a):
			if doc.lines.get_line(lid).chain.has(e.b):
				return "a Line runs along the gap"
	for v in doomed_verts:
		if doc.vertices.has_color(v):
			return "v%d has its own colour" % v
		if not doc.lines.using_vertex(v).is_empty() or doc.edges.using_vertex(v).size() > 2:
			return "v%d is shared with other geometry" % v
		for fid in doc.faces.using_vertex(v):
			if fid != keep and fid != gone:
				return "v%d is shared with f%d" % [v, fid]
	return ""
