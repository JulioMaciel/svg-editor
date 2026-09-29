class_name ShapeGrow
extends RefCounted
## Grow: the FIRST picked shape's outline becomes the union of every selected shape linked to it through
## shared vertex ids -- see .claude/docs/TOPOLOGY_OPS.md "Grow". A chain counts: C touching only B, B
## touching the first. Exact and topological: a seam (a side one shape walks one way and another the
## other way) drops out and the remaining sides splice into one ring, so nothing is minted, no vertex
## moves and every edge keeps its curve. The keeper keeps its id, name, tags, paint, layer and z-slot.
##
## Not Hull or Bridge: those join shapes that are apart; Grow joins shapes already linked, and never
## fills anything the selected shapes don't already cover.
##
## `plan` is the ONE legality predicate AND the plan (toolbar enablement and the op both read it);
## `apply` runs it, leaving the other shapes in place or deleting them. Pure: no UI, no history.

## A shape of no more area than this (cells²) has no winding to orient by, and two shapes overlapping by
## no more than this only share a seam (CompoundMerge.OVERLAP_EPS' own scale).
const AREA_EPS := 1e-6


## What growing `fids[0]` over the rest of `fids` would do, or why it can't. `delete_others` is the mode
## (the op deletes the shapes it grows over): its legality differs, so it is part of the plan.
## `{refusal: String}` alone when refused, else `{refusal: "", keep: int, others: Array[int],
## loop: PackedInt32Array, seams: int, delete_others: bool}` (`seams` = shared sides that drop out).
static func plan(doc: AssetDocument, fids: Array[int], delete_others: bool) -> Dictionary:
	if doc == null or doc.is_svg():
		return _refuse("grid assets only")
	if fids.size() < 2:
		return _refuse("select 2+ linked shapes")
	for fid in fids:
		if not doc.faces.has(fid):
			return _refuse("f%d does not exist" % fid)
	# The cheap local check first: most refused selections are simply not one linked group, and the
	# eligibility below sweeps the whole face store.
	var unlinked := _unlinked(doc, fids)
	if unlinked != -1:
		return _refuse("f%d shares no vertex with the other selected shapes" % unlinked)
	var borders := TopologyOps.borders_by_parent(doc)
	var parts := TopologyOps.parts_by_primary(doc)
	var keep := fids[0]
	var layer := doc.faces.get_face(keep).layer
	for fid in fids:
		var why := TopologyOps.plain_shape_refusal(doc, fid, borders, parts)
		if why != "":
			return _refuse("f%d %s" % [fid, why])
		# Kept shapes still own their sides, so the keeper's outline would live on their layers.
		if not delete_others and doc.faces.get_face(fid).layer != layer:
			return _refuse("f%d is on another layer (only the delete mode moves its sides over)" % fid)

	# Every loop walked the way the keeper winds; each directed side remembers its shape.
	var wind := 0.0
	var keep_loop := PackedInt32Array()
	var polys: Array[PackedVector2Array] = []
	var sides: Dictionary[Vector2i, int] = {}
	for fid in fids:
		var f := doc.faces.get_face(fid)
		var poly := FaceBoundarySampler.face_polygon(doc, f)
		var area := TopologyOps.signed_area(poly)
		if absf(area) <= AREA_EPS:
			return _refuse("f%d has no area" % fid)
		polys.append(poly)
		if fid == keep:
			wind = signf(area)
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
	var seams: Array[Vector2i] = []
	var next: Dictionary[int, int] = {}
	for s: Vector2i in sides:
		if sides.has(Vector2i(s.y, s.x)):
			if s.x < s.y:  # each seam is two sides
				seams.append(s)
			continue
		if next.has(s.x):
			return _refuse("the shapes would pinch at v%d (they only touch at a point)" % s.x)
		next[s.x] = s.y
	if next.is_empty():
		return _refuse("the union has no outline")
	# Start on the keeper's own outline when it has one, so its loop keeps its start; a keeper wholly
	# inside the others (the middle of a grid) just takes the outline from anywhere.
	var start := int(next.keys()[0])
	var kn := keep_loop.size()
	for i in kn:
		if int(next.get(int(keep_loop[i]), -1)) == int(keep_loop[(i + 1) % kn]):
			start = int(keep_loop[i])
			break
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

	# Deleting the others takes every seam edge with them -- one a Line runs along would leave it gapped.
	if delete_others:
		for s in seams:
			var eid := doc.edges.find_between(s.x, s.y)
			if eid != -1 and TopologyOps.line_owning_edge(doc, eid) != -1:
				return _refuse("a Line runs along the seam v%d-v%d" % [s.x, s.y])
	# Sharing a seam says nothing about the rest of two shapes: one may still reach into another. The
	# union's area can't tell (with the seams cancelled it always equals the sum), so test each pair.
	var boxes: Array[Rect2] = []
	for poly in polys:
		boxes.append(RegionBool.bbox(poly))
	for i in polys.size():
		for j in range(i + 1, polys.size()):
			if not boxes[i].intersects(boxes[j]):
				continue
			var overlap := 0.0
			for piece in Geometry2D.intersect_polygons(polys[i], polys[j]):
				overlap += absf(TopologyOps.signed_area(piece))
			if overlap > AREA_EPS:
				return _refuse("f%d and f%d overlap" % [fids[i], fids[j]])
	var seen: Dictionary[Vector2, bool] = {}
	for u in loop:
		var p := doc.vertices.get_pos(int(u))
		if seen.has(p):
			return _refuse("the shapes would pinch (two outline corners share a position)")
		seen[p] = true
	if not RingRefit.is_simple_ring(FaceBoundarySampler.loop_polygon(doc, loop)):
		return _refuse("the union would cross itself")
	var others: Array[int] = []
	others.assign(fids.slice(1))
	return {"refusal": "", "keep": keep, "others": others, "loop": loop, "seams": seams.size(),
		"delete_others": delete_others}


## Runs a `plan` (a refused plan is a no-op, -1) and returns the keeper. The keeper's loop becomes the
## union. In the delete mode the other shapes then go (`delete_outlines`: every seam edge no face owns
## any more goes with them, and every vertex left unused) and the whole outline moves onto the keeper's
## layer; otherwise they stay exactly as they were, still owning the seams.
static func apply(doc: AssetDocument, p: Dictionary) -> int:
	if String(p.get("refusal", "?")) != "":
		return -1
	var keep: int = p["keep"]
	var loop: PackedInt32Array = p["loop"]
	doc.faces.set_loop(keep, loop)
	if not bool(p["delete_others"]):
		return keep
	var others: Array[int] = []
	others.assign(p["others"])
	TopologyOps.delete_outlines(doc, others)
	TopologyOps.move_loop_edges_to_layer(doc, loop, doc.faces.get_face(keep).layer)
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
