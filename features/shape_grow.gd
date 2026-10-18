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
	var parts := CompoundOps.parts_by_primary(doc)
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
			% CompoundOps.compound_primary(doc, unlinked))
	var layer := doc.faces.get_face(keep).layer
	for fid in pieces:
		var why := CompoundOps.plain_shape_refusal(doc, fid, parts, true)
		if why != "":
			return _refuse("f%d %s" % [CompoundOps.compound_primary(doc, fid), why])
		# Kept shapes still own their sides, so the keeper's outline would live on their layers.
		if not delete_others and doc.faces.get_face(fid).layer != layer:
			return _refuse("f%d is on another layer (only the delete mode moves its sides over)"
				% CompoundOps.compound_primary(doc, fid))
	# The outlines apply deletes: the keeper's own parts always (its loop covers them), every other
	# shape's in the delete mode.
	var absorb: Array[int] = []
	for fid in pieces:
		if fid != keep and (delete_others or doc.faces.get_face(fid).part_of == keep):
			absorb.append(fid)

	# Every RING of every shape walked so its solid lies on one side -- the outer the way the keeper winds, every
	# hole the other way (the role is the slot, never the stored winding) -- in the vertices that stand for each
	# position; each directed side remembers its shape and the ids that shape itself walks it by.
	var wind := 0.0
	var keep_rings: Array[PackedInt32Array] = []  # the keeper's rings as walked, outer first
	var polys: Array[PackedVector2Array] = []  # each piece's outer polygon
	var hole_polys: Array[Array] = []  # each piece's hole polygons
	var sides: Dictionary[Vector2i, Vector3i] = {}  # side -> (shape, its own a, its own b)
	for fid in pieces:
		var f := doc.faces.get_face(fid)
		var poly := FaceBoundarySampler.face_polygon(doc, f)
		var area := PolyMath.signed_area(poly)
		if absf(area) <= AREA_EPS:
			return _refuse("f%d has no area" % CompoundOps.compound_primary(doc, fid))
		polys.append(poly)
		var hpolys := FaceBoundarySampler.hole_polygons(doc, f)
		hole_polys.append(hpolys)
		if fid == keep:
			wind = signf(area)
		var held: Dictionary[int, bool] = {}
		var rings := f.rings()
		for slot in rings.size():
			var rarea := area if slot == 0 else PolyMath.signed_area(hpolys[slot - 1])
			if absf(rarea) <= AREA_EPS:
				return _refuse("f%d has a hole with no area" % CompoundOps.compound_primary(doc, fid))
			var walk := rings[slot]
			if signf(rarea) != (wind if slot == 0 else -wind):
				walk = walk.duplicate()
				walk.reverse()
			var n := walk.size()
			var ring := PackedInt32Array()
			for u in walk:
				var c: int = canon[int(u)]
				if held.has(c):
					return _refuse("f%d touches itself at v%d" % [CompoundOps.compound_primary(doc, fid), c])
				held[c] = true
				ring.append(c)
			if fid == keep:
				keep_rings.append(ring)
			for i in n:
				var s := Vector2i(ring[i], ring[(i + 1) % n])
				if sides.has(s):
					return _refuse("f%d and f%d overlap" % [CompoundOps.compound_primary(doc, sides[s].x),
						CompoundOps.compound_primary(doc, fid)])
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
	# The sides left close into one cycle per boundary: the outline and, where the shapes enclose a gap, its hole.
	# Each cycle starts on a keeper ring where it still has one, so the loops keep their start; a keeper wholly
	# inside the others (the middle of a grid) just takes the outline from anywhere.
	var starts: Array[int] = []
	for ring in keep_rings:
		var rn := ring.size()
		for i in rn:
			if int(next.get(int(ring[i]), -1)) == int(ring[(i + 1) % rn]):
				starts.append(int(ring[i]))
				break
	for k: int in next:
		starts.append(k)
	var cycles: Array[PackedInt32Array] = []
	var visited: Dictionary[int, bool] = {}
	for start in starts:
		if visited.has(start):
			continue
		var cyc := PackedInt32Array()
		var v := start
		while true:
			visited[v] = true
			cyc.append(v)
			v = int(next.get(v, -1))
			if v == -1 or (visited.has(v) and v != start):
				return _refuse("the outline does not close")
			if v == start:
				break
		if cyc.size() < 3:
			return _refuse("the union has no area")
		cycles.append(cyc)

	# A side its own shape walks between other ids than a cycle's (a twin stands in for one end) needs an
	# edge between the cycle's two vertices: a copy of the shape's own, curve and all.
	var mint: Array[Dictionary] = []
	var via: Dictionary[Vector2i, Vector2i] = {}
	var copied: Array[Vector3i] = []  # the sides the rings run along by copy, as their shapes walk them
	for cyc in cycles:
		var ln := cyc.size()
		for i in ln:
			var s := Vector2i(cyc[i], cyc[(i + 1) % ln])
			var src: Vector3i = sides[s]
			if src.y == s.x and src.z == s.y:
				continue
			var src_eid := doc.edges.find_between(src.y, src.z)
			if src_eid == -1:
				return _refuse("f%d has a side with no edge" % CompoundOps.compound_primary(doc, src.x))
			if doc.edges.find_between(s.x, s.y) != -1:
				return _refuse("an edge already joins v%d and v%d" % [s.x, s.y])
			var e := doc.edges.get_edge(src_eid)
			mint.append({"src": src_eid, "a": int(canon[e.a]), "b": int(canon[e.b])})
			via[s] = Vector2i(src.y, src.z)
			copied.append(src)

	# The one cycle that winds like the keeper is the outline, every other is a hole. A hole that is still exactly
	# one a shape already stores (walked either way) keeps that ring, so an untouched hole is not rewritten.
	var stored: Array[PackedInt32Array] = []
	for fid in pieces:
		stored.append_array(doc.faces.get_face(fid).holes)
	var loop := PackedInt32Array()
	var outer_poly := PackedVector2Array()
	var holes: Array[PackedInt32Array] = []
	var ring_polys: Array[PackedVector2Array] = []
	var all_polys: Array[PackedVector2Array] = []
	for cyc in cycles:
		var cpoly := FaceBoundarySampler.loop_polygon(doc, cyc, 0.0, via)
		all_polys.append(cpoly)
		if signf(PolyMath.signed_area(cpoly)) == wind:
			if not loop.is_empty():
				return _refuse("the union would fall apart into separate pieces")
			loop = cyc
			outer_poly = cpoly
			continue
		var hole := cyc
		for own in stored:
			if _same_ring(cyc, own):
				hole = own
				break
		holes.append(hole)
		ring_polys.append(cpoly)
	if loop.is_empty():
		return _refuse("the union has no outline")

	# Deleting an absorbed outline takes its seam edges, and the sides the rings now run along by copy, with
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
			if gone.has(side.x) and eid != -1 and ShapeVisibility.line_owning_edge(doc, eid) != -1:
				return _refuse("a Line runs along v%d-v%d, a side f%d would take with it"
					% [side.y, side.z, CompoundOps.compound_primary(doc, side.x)])
	# Sharing a seam says nothing about the rest of two shapes: one may still reach into another. The
	# union's area can't tell (with the seams cancelled it always equals the sum), so test each pair.
	var boxes: Array[Rect2] = []
	for poly in polys:
		boxes.append(RegionBool.bbox(poly))
	for i in polys.size():
		for j in range(i + 1, polys.size()):
			if not boxes[i].intersects(boxes[j]):
				continue
			if _overlap(polys, hole_polys, i, j) > AREA_EPS:
				return _refuse("f%d and f%d overlap" % [CompoundOps.compound_primary(doc, pieces[i]),
					CompoundOps.compound_primary(doc, pieces[j])])
	var seen: Dictionary[Vector2, bool] = {}
	for cyc in cycles:
		for u in cyc:
			var p := doc.vertices.get_pos(int(u))
			if seen.has(p):
				return _refuse("the shapes would pinch (two outline corners share a position)")
			seen[p] = true
	for cpoly in all_polys:
		if not RingRefit.is_simple_ring(cpoly):
			return _refuse("the union would cross itself")
	if not HoleFit.rings_fit(outer_poly, ring_polys):
		return _refuse("a hole of the union would leave its outline or cross another hole")
	var others: Array[int] = []
	others.assign(shapes.slice(1))
	return {"refusal": "", "keep": keep, "others": others, "absorb": absorb, "loop": loop,
		"seams": seams.size(), "mint": mint, "delete_others": delete_others, "holes": holes}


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
	var old_rings := doc.faces.get_face(keep).rings()
	for m: Dictionary in p["mint"]:
		_mint(doc, int(m["src"]), int(m["a"]), int(m["b"]), layer)
	doc.faces.set_loop(keep, loop)
	var holes: Array[PackedInt32Array] = []
	holes.assign(p["holes"])
	doc.faces.set_holes(keep, holes)
	var absorb: Array[int] = []
	absorb.assign(p["absorb"])
	if not absorb.is_empty():
		CompoundOps.delete_parts(doc, absorb)
	if bool(p["delete_others"]):
		TopologyOps.move_loop_edges_to_layer(doc, loop, layer)
		for ring in holes:
			TopologyOps.move_loop_edges_to_layer(doc, ring, layer)
	for ring in old_rings:
		_drop_strays(doc, ring)
	return keep


static func _refuse(reason: String) -> Dictionary:
	return {"refusal": reason}


## `fids` as distinct SHAPES, first-seen order (the keeper first): a part stands for its compound's primary.
static func _shapes(doc: AssetDocument, fids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for fid in fids:
		var shape := CompoundOps.compound_primary(doc, fid)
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
		for ring in doc.faces.get_face(fid).rings():
			for u in ring:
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
		for u in _vertex_ids(doc.faces.get_face(fid)):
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
		for u in _vertex_ids(doc.faces.get_face(fid)):
			for other: int in at[canon[int(u)]]:
				if not reached.has(other):
					reached[other] = true
					queue.append(other)
	for fid in fids:
		if not reached.has(fid):
			return fid
	return -1


## Every vertex id of every ring of `f`.
static func _vertex_ids(f: FaceData) -> PackedInt32Array:
	var out := PackedInt32Array()
	for ring in f.rings():
		out.append_array(ring)
	return out


## True when `a` and `b` are the same ring: the same vertices in the same cyclic order, walked either way.
static func _same_ring(a: PackedInt32Array, b: PackedInt32Array) -> bool:
	var n := a.size()
	if n != b.size():
		return false
	var at := b.find(a[0])
	if at == -1:
		return false
	var fwd := true
	var back := true
	for k in n:
		if a[k] != b[(at + k) % n]:
			fwd = false
		if a[k] != b[((at - k) % n + n) % n]:
			back = false
	return fwd or back


## Cells^2 where pieces `i` and `j` overlap -- their SOLID parts, so a shape sitting in another's hole overlaps nothing.
## Plain outlines take the native fast path; a holed piece goes through the region boolean.
static func _overlap(polys: Array[PackedVector2Array], hole_polys: Array[Array], i: int, j: int) -> float:
	if hole_polys[i].is_empty() and hole_polys[j].is_empty():
		var plain := 0.0
		for piece in Geometry2D.intersect_polygons(polys[i], polys[j]):
			plain += absf(PolyMath.signed_area(piece))
		return plain
	var hi: Array[PackedVector2Array] = []
	hi.assign(hole_polys[i])
	var hj: Array[PackedVector2Array] = []
	hj.assign(hole_polys[j])
	var ri := RegionBool.make(RegionBool.positive(polys[i]), hi)
	var rj := RegionBool.make(RegionBool.positive(polys[j]), hj)
	var left := 0.0
	for r in RegionBool.difference([ri], [rj]):
		left += RegionBool.net_area(r)
	var overlap := RegionBool.net_area(ri) - left
	return overlap if overlap > HoleFit.AREA_EPS else 0.0


## "" when the two sides of a seam -- the same two vertices walked opposite ways, each as (shape, its own
## a, its own b) -- are one curve: the very same edge (shapes sharing the vertices), or twin edges over
## the same curve. Anything else leaves a gap or an overlap between the shapes, not a seam.
static func _seam_refusal(doc: AssetDocument, a: Vector3i, b: Vector3i) -> String:
	if doc.edges.find_between(a.y, a.z) == doc.edges.find_between(b.y, b.z):
		return ""
	if SeamTwins.same_curve_reversed(doc, a.y, a.z, b.y, b.z):
		return ""
	return "f%d and f%d meet along different curves" % [CompoundOps.compound_primary(doc, a.x),
		CompoundOps.compound_primary(doc, b.x)]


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
		if eid != -1 and TopologyQueries.faces_along_edge(doc, eid).is_empty() \
				and ShapeVisibility.line_owning_edge(doc, eid) == -1:
			TopologyDelete.delete_edge(doc, eid)
