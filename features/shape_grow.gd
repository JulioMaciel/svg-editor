class_name ShapeGrow
extends RefCounted
## Grow: the FIRST selected shape's outline becomes the union of every selected shape linked to it
## through shared vertex ids -- see .claude/docs/TOPOLOGY_OPS.md "Grow". A chain counts: C touching only
## B, B touching the first. Exact and topological: a seam (a side one shape walks one way and another
## the other way) drops out and the remaining sides splice into one ring, so nothing is minted, no vertex
## moves and every edge keeps its curve. The keeper keeps its id, name, tags, paint, layer and z-slot.
##
## Not Hull or Bridge: those join shapes that are apart; Grow joins shapes already linked, and never
## fills anything the selected shapes don't already cover.
##
## `plan` is the ONE legality predicate AND the plan (toolbar enablement and the op both read it);
## `apply` runs it, leaving the other shapes in place or deleting them. Pure: no UI, no history.

## The union ring's area must equal the shapes' summed areas within this fraction -- the guard that
## they only meet along their seams (ShapeBridge.AREA_TOL's own scale).
const AREA_TOL := 1e-4
## A shape of no more area than this (cells²) has no winding to orient by.
const AREA_EPS := 1e-6


## What growing `fids[0]` over the rest of `fids` would do, or why it can't: `{refusal: String}` alone
## when refused, else `{refusal: "", keep: int, others: Array[int], loop: PackedInt32Array, seams: int}`
## (`seams` = shared sides that drop out).
static func plan(doc: AssetDocument, fids: Array[int]) -> Dictionary:
	if doc == null or doc.is_svg():
		return _refuse("grid assets only")
	if fids.size() < 2:
		return _refuse("select 2+ linked shapes")
	var borders := TopologyOps.borders_by_parent(doc)
	var parts := TopologyOps.parts_by_primary(doc)
	for fid in fids:
		var why := TopologyOps.plain_shape_refusal(doc, fid, borders, parts)
		if why != "":
			return _refuse("f%d %s" % [fid, why])
	var unlinked := _unlinked(doc, fids)
	if unlinked != -1:
		return _refuse("f%d shares no vertex with the other selected shapes" % unlinked)

	# Every loop walked the way the keeper winds; each directed side remembers its shape.
	var keep := fids[0]
	var wind := 0.0
	var area_in := 0.0
	var keep_loop := PackedInt32Array()
	var sides: Dictionary[Vector2i, int] = {}
	for fid in fids:
		var f := doc.faces.get_face(fid)
		var area := TopologyOps.signed_area(FaceBoundarySampler.face_polygon(doc, f))
		if absf(area) <= AREA_EPS:
			return _refuse("f%d has no area" % fid)
		if fid == keep:
			wind = signf(area)
		area_in += absf(area)
		var loop := f.loop
		if signf(area) != wind:
			loop = loop.duplicate()
			loop.reverse()
		if fid == keep:
			keep_loop = loop
		var n := loop.size()
		for i in n:
			var s := Vector2i(int(loop[i]), int(loop[(i + 1) % n]))
			if sides.has(s):
				return _refuse("f%d and f%d overlap" % [sides[s], fid])
			sides[s] = fid

	# A side whose reverse is also there is a seam between two of them; the rest is the outline.
	var seams := 0
	var next: Dictionary[int, int] = {}
	for s: Vector2i in sides:
		if sides.has(Vector2i(s.y, s.x)):
			if s.x < s.y:  # each seam is two sides
				seams += 1
			continue
		if next.has(s.x):
			return _refuse("the shapes would pinch at v%d (they only touch at a point)" % s.x)
		next[s.x] = s.y
	var start := -1
	var kn := keep_loop.size()
	for i in kn:
		if int(next.get(int(keep_loop[i]), -1)) == int(keep_loop[(i + 1) % kn]):
			start = int(keep_loop[i])
			break
	if start == -1:
		return _refuse("f%d would vanish inside the others" % keep)
	var loop := PackedInt32Array()
	var v := start
	while true:
		loop.append(v)
		v = int(next.get(v, -1))
		if v == -1 or loop.size() > next.size():
			return _refuse("the outline does not close")
		if v == start:
			break
	if loop.size() != next.size():
		return _refuse("the union would hold a hole")
	if loop.size() < 3:
		return _refuse("the union has no area")

	var seen: Dictionary[Vector2, bool] = {}
	for u in loop:
		var p := doc.vertices.get_pos(int(u))
		if seen.has(p):
			return _refuse("the shapes would pinch (two outline corners share a position)")
		seen[p] = true
	var ring := FaceBoundarySampler.loop_polygon(doc, loop)
	if not RingRefit.is_simple_ring(ring):
		return _refuse("the union would cross itself")
	var merged := TopologyOps.signed_area(ring)
	if signf(merged) != wind or absf(absf(merged) - area_in) > AREA_TOL * maxf(1.0, area_in):
		return _refuse("the shapes overlap")
	var others: Array[int] = []
	others.assign(fids.slice(1))
	return {"refusal": "", "keep": keep, "others": others, "loop": loop, "seams": seams}


## Runs a `plan` (a refused plan is a no-op, -1) and returns the keeper. The keeper's loop becomes the
## union. `delete_others` then deletes the other shapes (`delete_outlines`: every seam edge no face owns
## any more goes with them, and every vertex left unused) and moves the whole outline onto the keeper's
## layer; otherwise they stay exactly as they were, still owning the seams.
static func apply(doc: AssetDocument, p: Dictionary, delete_others: bool) -> int:
	if String(p.get("refusal", "?")) != "":
		return -1
	var keep: int = p["keep"]
	var loop: PackedInt32Array = p["loop"]
	doc.faces.set_loop(keep, loop)
	if not delete_others:
		return keep
	var others: Array[int] = []
	others.assign(p["others"])
	TopologyOps.delete_outlines(doc, others)
	var layer := doc.faces.get_face(keep).layer
	var n := loop.size()
	for i in n:
		var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
		if eid != -1 and doc.edges.get_edge(eid).layer != layer:
			doc.edges.set_layer(eid, layer)
	return keep


static func _refuse(reason: String) -> Dictionary:
	return {"refusal": reason}


## The first of `fids` (selection order) not reachable from `fids[0]` through vertex ids shared between
## selected shapes, or -1 when they are all one linked group.
static func _unlinked(doc: AssetDocument, fids: Array[int]) -> int:
	var selected: Dictionary[int, bool] = {}
	for fid in fids:
		selected[fid] = true
	var reached: Dictionary[int, bool] = {}
	reached[fids[0]] = true
	var queue: Array[int] = [fids[0]]
	var head := 0
	while head < queue.size():
		var fid := queue[head]
		head += 1
		for u in doc.faces.get_face(fid).loop:
			for other in doc.faces.using_vertex(int(u)):
				if selected.has(other) and not reached.has(other):
					reached[other] = true
					queue.append(other)
	for fid in fids:
		if not reached.has(fid):
			return fid
	return -1
