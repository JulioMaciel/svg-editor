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
## One of the two shapes KEEPS: its id, name, tags, paint and z-slot survive and it absorbs the other. The
## user picks it on the canvas (the TARGET, .claude/docs/TARGET_PICK.md); every geometric refusal below is
## symmetric in the two shapes, so the choice never changes whether a bridge is legal.
##
## `pair` is the cheap structural half (the toolbar's gate), `plan` the ONE legality predicate AND the plan
## (the TargetPickPanel's report and the op both read it); `apply` runs it in place. Pure: no UI, no history.

## The merged ring's area must equal the two shapes' plus the gap's within this fraction -- a guard that
## the three really only meet along their boundaries (CompoundMerge.AREA_TOL's own scale).
const AREA_TOL := 1e-4
## A gap polygon of no more area than this (cells²) is no gap.
const GAP_EPS := 1e-6


## The structural half of `plan`, cheap enough to run on every selection change: are `vids` the gap's 2
## corners on each of 2 shapes? `{refusal: String}` alone when not, else `{refusal: "", picks:
## Dictionary[int, Array] (face id -> its 2 picked vertex ids), pair: Array[int] (the two faces)}`. The
## whole-store checks (plain shapes, overlap, geometry) are `plan`'s.
static func pair(doc: AssetDocument, vids: Array[int]) -> Dictionary:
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
	var shapes: Array[int] = []
	shapes.assign(picks.keys())
	return {"refusal": "", "picks": picks, "pair": shapes}


## What bridging the 4 picked vertices `vids` would do with `keep` as the shape that keeps, or why it
## can't: `{refusal: String}` alone when refused, else `{refusal: "", keep, gone, loop: PackedInt32Array,
## bridges: Array[Vector2i], doomed_edges: Array[int], doomed_verts: Array[int], gap_area: float,
## provisional: bool}`. `keep` must be one of the two shapes. `keep == -1` (no target picked yet) plans with
## the backmost one and comes back `provisional`: it tells the panel whether the geometry is legal before
## the user has chosen, and `apply` refuses it. The refusals run in this order: `pair`'s structure, both
## shapes plain, `keep` is one of them, then the geometry.
static func plan(doc: AssetDocument, vids: Array[int], keep: int) -> Dictionary:
	var pairing := pair(doc, vids)
	if String(pairing["refusal"]) != "":
		return pairing
	var picks: Dictionary[int, Array] = pairing["picks"]
	var parts := TopologyOps.parts_by_primary(doc)
	for fid: int in picks:
		var why := TopologyOps.plain_shape_refusal(doc, fid, parts)
		if why != "":
			return _refuse("f%d %s" % [fid, why])

	var shapes: Array[int] = pairing["pair"]
	var provisional := keep == -1
	if provisional:
		keep = shapes[0] if TopologyOps.paint_rank(doc, shapes[0]) < TopologyOps.paint_rank(doc, shapes[1]) else shapes[1]
	elif not shapes.has(keep):
		return _refuse("f%d is not one of the two shapes being joined" % keep)
	var gone := shapes[1] if keep == shapes[0] else shapes[0]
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
		"doomed_edges": doomed_edges, "doomed_verts": doomed_verts, "gap_area": best["gap_area"],
		"provisional": provisional}


## Runs a `plan` (a refused or provisional plan is a no-op, -1): deletes both facing arcs, adds the two
## straight bridges on `keep`'s layer, moves `gone`'s kept sides onto that layer, rewrites `keep`'s loop and
## drops `gone`'s face. Returns `keep`.
static func apply(doc: AssetDocument, p: Dictionary) -> int:
	if String(p.get("refusal", "?")) != "" or bool(p.get("provisional", true)):
		return -1
	var keep: int = p["keep"]
	var gone: int = p["gone"]
	var layer := doc.faces.get_face(keep).layer
	for eid: int in p["doomed_edges"]:
		doc.edges.remove(eid)
	for br: Vector2i in p["bridges"]:
		TopologyOps.connect_vertices(doc, br.x, br.y, layer)
	var loop: PackedInt32Array = p["loop"]
	TopologyOps.move_loop_edges_to_layer(doc, loop, layer)
	doc.faces.set_loop(keep, loop)
	# Holes lie strictly inside their own shape, clear of the gap and the doomed arcs: they ride along as they are.
	var holes: Array[PackedInt32Array] = []
	holes.append_array(doc.faces.get_face(keep).holes)
	for ring in doc.faces.get_face(gone).holes:
		TopologyOps.move_loop_edges_to_layer(doc, ring, layer)
		holes.append(ring)
	doc.faces.remove(gone)
	if not holes.is_empty():
		doc.faces.set_holes(keep, holes)
	for v: int in p["doomed_verts"]:
		if not doc.edges.touches_vertex(v) and not doc.faces.touches_vertex(v) and not doc.lines.touches_vertex(v):
			doc.vertices.remove(v)
	return keep


static func _refuse(reason: String) -> Dictionary:
	return {"refusal": reason}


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
	# A bridge has no edge yet, so it samples straight -- which is what it will be.
	var ring := FaceBoundarySampler.loop_polygon(doc, loop)
	var gap_ring := FaceBoundarySampler.loop_polygon(doc, gap)
	if not RingRefit.is_simple_ring(ring) or not RingRefit.is_simple_ring(gap_ring):
		return {}
	var merged := TopologyOps.signed_area(ring)
	var gap_area := absf(TopologyOps.signed_area(gap_ring))
	if signf(merged) != wind or gap_area <= GAP_EPS:
		return {}
	if absf(absf(merged) - (area_in + gap_area)) > AREA_TOL * maxf(1.0, absf(merged)):
		return {}
	return {"arc_a": arc_a, "arc_b": arc_b, "loop": loop, "bridges": bridges, "gap_area": gap_area}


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
