class_name ShapeGrow
extends RefCounted
## Grow: the TARGET shape's outline (`fids[0]`, picked on canvas -- .claude/docs/TARGET_PICK.md) becomes the
## union of every other given shape linked to it -- see .claude/docs/TOPOLOGY_OPS.md "Grow". Linked means sharing a vertex id OR a vertex POSITION: a flush
## Subtract neighbour or a Split's other half meets its neighbour on twin vertices (the same position, each
## with its own id), and twins count as one vertex here. A chain counts: C touching only B, B touching the
## first. Exact and topological: a seam (a side one shape walks one way and another the other, over the same
## curve) drops out and the remaining sides splice into one ring, so no vertex moves and every side keeps its
## curve. The keeper keeps its id, name, tags, paint, layer and z-slot.
##
## A SHAPE is what Grow takes, so a compound counts with every outline (`pieces`): a given part stands for
## its primary, and the keeper's own parts are absorbed into its new loop (they always go, whatever the
## mode -- the loop covers them), a compound among the others stays or goes whole.
##
## Not Hull or Bridge: those join shapes that are apart; Grow joins shapes already linked, and never
## fills anything the selected shapes don't already cover.
##
## `plan` is the ONE legality predicate AND the plan (the TargetPickPanel's report and the op both read it,
## through TargetOps.plan); `apply` runs it, leaving the other shapes in place or deleting them. Pure: no UI, no history.

## A shape of no more area than this (cells²) has no winding to orient by, and two shapes overlapping by
## no more than this only share a seam (CompoundMerge.OVERLAP_EPS' own scale).
const AREA_EPS := 1e-6


## What growing `fids[0]` over the rest of `fids` would do, or why it can't. `delete_others` is the mode
## (the op deletes the shapes it grows over): its legality differs, so it is part of the plan.
## `{refusal: String}` alone when refused, else `{refusal: "", keep: int, others: Array[int],
## absorb: Array[int], loop: PackedInt32Array, seams: int, mint: Array[Dictionary], delete_others: bool}`
## (`others` = the other SHAPES, primaries; `absorb` = every outline `apply` deletes: the keeper's own parts
## and, in the delete mode, all of the others'; `seams` = shared sides that drop out; `loop` is in the
## vertices that stand for each position, the keeper's own where it has one; `mint` = the edges the loop
## needs that no shape owns yet, `{src, a, b}`: a copy of edge `src` between those two vertices).
static func plan(doc: AssetDocument, fids: Array[int], delete_others: bool) -> Dictionary:
	if doc == null or doc.is_svg():
		return _refuse("grid assets only")
	if fids.size() < 2:
		return _refuse("select 2+ linked shapes")
	for fid in fids:
		if not doc.faces.has(fid):
			return _refuse("f%d does not exist" % fid)
	var parts := TopologyOps.parts_by_primary(doc)
	var shapes := _shapes(doc, fids)
	if shapes.size() < 2:
		return _refuse("select 2+ linked shapes")
	var keep := shapes[0]
	# Every outline of every shape, the keeper's own first: Grow walks outlines, not shapes.
	var pieces: Array[int] = []
	for shape in shapes:
		pieces.append(shape)
		pieces.append_array(parts.get(shape, [] as Array[int]))
	# The cheap local check first: most refused selections are simply not one linked group, and the
	# eligibility below sweeps the whole face store. Vertices at one position are ONE vertex from here on.
	var canon := _canonical_ids(doc, pieces)
	var unlinked := _unlinked(doc, pieces, canon)
	if unlinked != -1:
		return _refuse("f%d shares no vertex or position with the other selected shapes"
			% TopologyOps.compound_primary(doc, unlinked))
	var layer := doc.faces.get_face(keep).layer
	for fid in pieces:
		var why := TopologyOps.plain_shape_refusal(doc, fid, parts, true)
		if why == "":
			why = TopologyOps.holed_refusal(doc, fid)
		if why != "":
			return _refuse("f%d %s" % [TopologyOps.compound_primary(doc, fid), why])
		# Kept shapes still own their sides, so the keeper's outline would live on their layers.
		if not delete_others and doc.faces.get_face(fid).layer != layer:
			return _refuse("f%d is on another layer (only the delete mode moves its sides over)"
				% TopologyOps.compound_primary(doc, fid))
	# The outlines apply deletes: the keeper's own parts always (its loop covers them), every other
	# shape's in the delete mode.
	var absorb: Array[int] = []
	for fid in pieces:
		if fid != keep and (delete_others or doc.faces.get_face(fid).part_of == keep):
			absorb.append(fid)

	# Every loop walked the way the keeper winds, in the vertices that stand for each position; each
	# directed side remembers its shape and the ids that shape itself walks it by.
	var wind := 0.0
	var keep_loop := PackedInt32Array()
	var polys: Array[PackedVector2Array] = []
	var sides: Dictionary[Vector2i, Vector3i] = {}  # side -> (shape, its own a, its own b)
	for fid in pieces:
		var f := doc.faces.get_face(fid)
		var poly := FaceBoundarySampler.face_polygon(doc, f)
		var area := TopologyOps.signed_area(poly)
		if absf(area) <= AREA_EPS:
			return _refuse("f%d has no area" % TopologyOps.compound_primary(doc, fid))
		polys.append(poly)
		if fid == keep:
			wind = signf(area)
		var walk := f.loop
		if signf(area) != wind:
			walk = walk.duplicate()
			walk.reverse()
		var n := walk.size()
		var held: Dictionary[int, bool] = {}
		var ring := PackedInt32Array()
		for u in walk:
			var c: int = canon[int(u)]
			if held.has(c):
				return _refuse("f%d touches itself at v%d" % [TopologyOps.compound_primary(doc, fid), c])
			held[c] = true
			ring.append(c)
		if fid == keep:
			keep_loop = ring
		for i in n:
			var s := Vector2i(ring[i], ring[(i + 1) % n])
			if sides.has(s):
				return _refuse("f%d and f%d overlap" % [TopologyOps.compound_primary(doc, sides[s].x),
					TopologyOps.compound_primary(doc, fid)])
			sides[s] = Vector3i(fid, int(walk[i]), int(walk[(i + 1) % n]))

	# A side whose reverse is also there is a seam between two of them; the rest is the outline.
	var seams: Array[Vector2i] = []
	var next: Dictionary[int, int] = {}
	for s: Vector2i in sides:
		var back := Vector2i(s.y, s.x)
		if sides.has(back):
			if s.x < s.y:  # each seam is two sides
				var why := _seam_refusal(doc, sides[s], sides[back])
				if why != "":
					return _refuse(why)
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

	# A side its own shape walks between other ids than the loop's (a twin stands in for one end) needs an
	# edge between the loop's two vertices: a copy of the shape's own, curve and all.
	var mint: Array[Dictionary] = []
	var via: Dictionary[Vector2i, Vector2i] = {}
	var copied: Array[Vector3i] = []  # the sides the loop runs along by copy, as their shapes walk them
	var ln := loop.size()
	for i in ln:
		var s := Vector2i(loop[i], loop[(i + 1) % ln])
		var src: Vector3i = sides[s]
		if src.y == s.x and src.z == s.y:
			continue
		var src_eid := doc.edges.find_between(src.y, src.z)
		if src_eid == -1:
			return _refuse("f%d has a side with no edge" % TopologyOps.compound_primary(doc, src.x))
		if doc.edges.find_between(s.x, s.y) != -1:
			return _refuse("an edge already joins v%d and v%d" % [s.x, s.y])
		var e := doc.edges.get_edge(src_eid)
		mint.append({"src": src_eid, "a": int(canon[e.a]), "b": int(canon[e.b])})
		via[s] = Vector2i(src.y, src.z)
		copied.append(src)

	# Deleting an absorbed outline takes its seam edges, and the sides the loop now runs along by copy, with
	# it -- one a Line runs along would leave it gapped. The keeper's own twin seam edge stays with it.
	if not absorb.is_empty():
		var gone: Dictionary[int, bool] = {}
		for fid in absorb:
			gone[fid] = true
		var lost: Array[Vector3i] = copied.duplicate()
		for s in seams:
			lost.append(sides[s])
			lost.append(sides[Vector2i(s.y, s.x)])
		for side in lost:
			var eid := doc.edges.find_between(side.y, side.z)
			if gone.has(side.x) and eid != -1 and TopologyOps.line_owning_edge(doc, eid) != -1:
				return _refuse("a Line runs along v%d-v%d, a side f%d would take with it"
					% [side.y, side.z, TopologyOps.compound_primary(doc, side.x)])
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
				return _refuse("f%d and f%d overlap" % [TopologyOps.compound_primary(doc, pieces[i]),
					TopologyOps.compound_primary(doc, pieces[j])])
	var seen: Dictionary[Vector2, bool] = {}
	for u in loop:
		var p := doc.vertices.get_pos(int(u))
		if seen.has(p):
			return _refuse("the shapes would pinch (two outline corners share a position)")
		seen[p] = true
	if not RingRefit.is_simple_ring(FaceBoundarySampler.loop_polygon(doc, loop, 0.0, via)):
		return _refuse("the union would cross itself")
	var others: Array[int] = []
	others.assign(shapes.slice(1))
	return {"refusal": "", "keep": keep, "others": others, "absorb": absorb, "loop": loop,
		"seams": seams.size(), "mint": mint, "delete_others": delete_others}


## Runs a `plan` (a refused plan is a no-op, -1) and returns the keeper. The keeper's loop becomes the
## union, over the copied edges the plan minted. The plan's `absorb` outlines then go (`delete_parts`:
## every seam edge no face owns any more goes with them, and every vertex left unused) -- the keeper's
## own parts always, the other shapes in the delete mode only, which also moves the whole outline onto
## the keeper's layer; otherwise the others stay exactly as they were, still owning the seams. Either way
## the keeper's own sides the union no longer runs along (twin seam edges only it owned) go too.
static func apply(doc: AssetDocument, p: Dictionary) -> int:
	if String(p.get("refusal", "?")) != "":
		return -1
	var keep: int = p["keep"]
	var loop: PackedInt32Array = p["loop"]
	var layer := doc.faces.get_face(keep).layer
	var old_loop := doc.faces.get_face(keep).loop.duplicate()
	for m: Dictionary in p["mint"]:
		_mint(doc, int(m["src"]), int(m["a"]), int(m["b"]), layer)
	doc.faces.set_loop(keep, loop)
	var absorb: Array[int] = []
	absorb.assign(p["absorb"])
	if not absorb.is_empty():
		TopologyOps.delete_parts(doc, absorb)
	if bool(p["delete_others"]):
		TopologyOps.move_loop_edges_to_layer(doc, loop, layer)
	_drop_strays(doc, old_loop)
	return keep


static func _refuse(reason: String) -> Dictionary:
	return {"refusal": reason}


## `fids` as distinct SHAPES, first-seen order (the keeper first): a part stands for its compound's primary.
static func _shapes(doc: AssetDocument, fids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in fids:
		var shape := TopologyOps.compound_primary(doc, fid)
		if not out.has(shape):
			out.append(shape)
	return out


## Vertex id -> the id standing for its POSITION, over every loop vertex of `fids`. A position holding
## several ids (twins) is stood for by the first one met in `fids` order, so the keeper's own vertex wins
## wherever it has one and its loop keeps its ids. Positions are matched exactly, like every twin in the
## model (a cut is minted once for both sides).
static func _canonical_ids(doc: AssetDocument, fids: Array[int]) -> Dictionary[int, int]:
	var stand: Dictionary[Vector2, int] = {}
	var canon: Dictionary[int, int] = {}
	for fid in fids:
		for u in doc.faces.get_face(fid).loop:
			var id := int(u)
			if canon.has(id):
				continue
			var p := doc.vertices.get_pos(id)
			if not stand.has(p):
				stand[p] = id
			canon[id] = stand[p]
	return canon


## The first of `fids` (selection order) not reachable from `fids[0]` through a vertex they share --
## by id or, through `canon`, by position -- or -1 when they are all one linked group.
static func _unlinked(doc: AssetDocument, fids: Array[int], canon: Dictionary[int, int]) -> int:
	var at: Dictionary[int, Array] = {}  # standing vertex -> the selected shapes that have it
	for fid in fids:
		for u in doc.faces.get_face(fid).loop:
			var c: int = canon[int(u)]
			if not at.has(c):
				at[c] = []
			if not (at[c] as Array).has(fid):
				(at[c] as Array).append(fid)
	var reached: Dictionary[int, bool] = {}
	reached[fids[0]] = true
	var queue: Array[int] = [fids[0]]
	var head := 0
	while head < queue.size():
		var fid := queue[head]
		head += 1
		for u in doc.faces.get_face(fid).loop:
			for other: int in at[canon[int(u)]]:
				if not reached.has(other):
					reached[other] = true
					queue.append(other)
	for fid in fids:
		if not reached.has(fid):
			return fid
	return -1


## "" when the two sides of a seam -- the same two vertices walked opposite ways, each as (shape, its own
## a, its own b) -- are one curve: the very same edge (shapes sharing the vertices), or twin edges over
## the same curve. Anything else leaves a gap or an overlap between the shapes, not a seam.
static func _seam_refusal(doc: AssetDocument, a: Vector3i, b: Vector3i) -> String:
	if doc.edges.find_between(a.y, a.z) == doc.edges.find_between(b.y, b.z):
		return ""
	if SeamTwins.same_curve_reversed(doc, a.y, a.z, b.y, b.z):
		return ""
	return "f%d and f%d meet along different curves" % [TopologyOps.compound_primary(doc, a.x),
		TopologyOps.compound_primary(doc, b.x)]


## A copy of edge `src` between `a` and `b` (the vertices that stand for its two ends, in its own a/b
## order, so its handle offsets copy verbatim), on `layer`.
static func _mint(doc: AssetDocument, src: int, a: int, b: int, layer: int) -> void:
	var s := doc.edges.get_edge(src)
	var e := doc.edges.get_edge(doc.edges.add(a, b, layer))
	e.curve = s.curve
	e.cp1 = s.cp1
	e.cp2 = s.cp2
	e.extra_cp1 = s.extra_cp1.duplicate()
	e.extra_cp2 = s.extra_cp2.duplicate()


## The keeper's old sides that no face or Line runs along any more -- the twin edges of a seam it grew
## across, which only it owned -- with the vertices only they held. A side a neighbour still owns stays.
static func _drop_strays(doc: AssetDocument, old_loop: PackedInt32Array) -> void:
	var n := old_loop.size()
	for i in n:
		var eid := doc.edges.find_between(int(old_loop[i]), int(old_loop[(i + 1) % n]))
		if eid != -1 and TopologyOps.faces_along_edge(doc, eid).is_empty() \
				and TopologyOps.line_owning_edge(doc, eid) == -1:
			TopologyOps.delete_edge(doc, eid)
