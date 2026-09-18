class_name RegionBool
extends RefCounted
## Boolean ops over REGIONS -- an outer ring plus the holes inside it -- for callers that need to
## chain several Clipper operations (see LayerBorder, .claude/docs/LAYER_BORDERS.md). Pure: no
## document access, no UI.
##
## Why it exists: Geometry2D's boolean ops take exactly two single rings, and their OUTPUT can
## contain hole rings that can't be fed back in as an operand. FaceStroke.difference/SvgWeld's
## union fixpoint iterate ring by ring, which silently treats a hole ring as a standalone polygon
## the moment a result grows one. Here every intermediate region is re-entered as a KEYHOLE
## (SvgFlatten.bridged_polygon -- each hole spliced in through a zero-width bridge). The two bridge
## edges run in opposite directions over identical points, so they cancel under either fill rule:
## a keyhole reads to Clipper as exactly the region it came from, wherever the bridge happens to
## run (the same property ShapeSubtract.cutter_polygon already relies on).
##
## A region is {"outer": PackedVector2Array, "holes": Array[PackedVector2Array]}. Results are
## classified by nesting DEPTH through SvgFlatten.classify_rings (EVENODD -- Clipper output never
## overlaps itself, so depth parity is exact), not SvgFlatten.split_outers_and_holes: that one
## attaches a hole to the FIRST outer containing it, which is wrong for a band nested inside another
## band's own gap -- exactly the shape a layer border around a ring of shapes produces.

## Rings with less absolute area than this (cells^2) are Clipper slivers, not geometry.
const AREA_EPS := 1e-6


static func make(outer: PackedVector2Array, holes: Array[PackedVector2Array] = []) -> Dictionary:
	return {"outer": outer, "holes": holes}


## `r` as ONE ring Clipper can consume -- its holes bridged in (see the class doc).
static func keyhole(r: Dictionary) -> PackedVector2Array:
	var holes: Array = r["holes"]
	return SvgFlatten.bridged_polygon(r["outer"], holes)


## Raw Geometry2D output rings -> regions, by nesting depth (see the class doc). Every ring is first
## split at its repeated vertices (`split_touching`), since Clipper hands a hole back spliced into
## its outer ring whenever an input bridge ran through the result.
static func classify(rings: Array[PackedVector2Array]) -> Array[Dictionary]:
	var cleaned: Array[PackedVector2Array] = []
	for raw in rings:
		for ring in split_touching(raw):
			if ring.size() >= 3 and absf(TopologyOps.signed_area(ring)) > AREA_EPS:
				cleaned.append(ring)
	var out: Array[Dictionary] = []
	if cleaned.is_empty():
		return out
	var cls := SvgFlatten.classify_rings(cleaned, SvgNode.FillRule.EVENODD)
	var outers: Array[PackedVector2Array] = cls["outers"]
	var hole_lists: Array = cls["holes"]
	for i in outers.size():
		var hs: Array[PackedVector2Array] = []
		for h: PackedVector2Array in (hole_lists[i] as Array):
			hs.append(h)
		out.append(make(outers[i], hs))
	return out


## `ring` cut into simple loops at every vertex it visits twice. Clipper does not promise
## strictly-simple output: a keyhole bridge that crossed what ends up INSIDE the result comes back as
## a zero-width slit, e.g. [A, B, <hole loop from B>, B, A, <outer loop from A>] -- one ring that is
## really an outer plus a hole. Walking the ring and closing off a sub-loop every time a point
## repeats (exact equality -- Clipper's own snapped output repeats a point bit-for-bit) turns that
## into [<hole loop>, [A, B] (a two-point slit, dropped by the caller's size/area gate),
## <outer loop>]; `classify` then sorts outers from holes by depth, so the pieces' winding is
## irrelevant.
static func split_touching(ring: PackedVector2Array) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var path := PackedVector2Array()
	var seen: Dictionary[Vector2, int] = {}
	for p in ring:
		if seen.has(p):
			var start: int = seen[p]
			var sub := path.slice(start)
			for i in range(1, sub.size()):
				seen.erase(sub[i])
			path.resize(start + 1)
			if sub.size() >= 3:
				out.append(sub)
			continue
		seen[p] = path.size()
		path.append(p)
	if path.size() >= 3:
		out.append(path)
	return out


## Union of every region in `regions`. A fixpoint accumulator: each input merges into every
## accumulated region it overlaps (bbox pre-check, then a real `merge_polygons` on both keyholes);
## a merge that comes back as exactly ONE region is taken, anything else (disjoint, merely touching
## at a point, or an island sitting inside the other's hole) leaves the two apart. Repeats until a
## pass merges nothing, since a grown region can reach one it skipped earlier.
static func union(regions: Array[Dictionary]) -> Array[Dictionary]:
	var acc: Array[Dictionary] = []
	var boxes: Array[Rect2] = []  # index-parallel with `acc` -- a bbox is a full ring walk, never redo it per pair
	for r in regions:
		if (r["outer"] as PackedVector2Array).size() < 3:
			continue
		var cur: Dictionary = r
		var cur_box := bbox(cur["outer"])
		var merged := true
		while merged:
			merged = false
			for i in range(acc.size() - 1, -1, -1):
				if not _boxes_touch(boxes[i], cur_box):
					continue
				var got := classify(Geometry2D.merge_polygons(keyhole(acc[i]), keyhole(cur)))
				if got.size() != 1:
					continue
				cur = got[0]
				cur_box = bbox(cur["outer"])
				acc.remove_at(i)
				boxes.remove_at(i)
				merged = true
		acc.append(cur)
		boxes.append(cur_box)
	return acc


## Every region of `subjects` with every region of `cuts` removed. Each intermediate piece is
## re-classified and re-keyholed before the next cut -- the step FaceStroke.difference skips.
static func difference(subjects: Array[Dictionary], cuts: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in subjects:
		var pieces: Array[Dictionary] = [s]
		for c in cuts:
			if (c["outer"] as PackedVector2Array).size() < 3:
				continue
			var c_box := bbox(c["outer"])
			var c_key := keyhole(c)
			var next: Array[Dictionary] = []
			for piece in pieces:
				if not _boxes_touch(bbox(piece["outer"]), c_box):
					next.append(piece)
					continue
				next.append_array(classify(Geometry2D.clip_polygons(keyhole(piece), c_key)))
			pieces = next
		out.append_array(pieces)
	return out


## `r` grown by `delta` (> 0) -- the exact Minkowski sum with a disk: the outer ring offset outward,
## minus each hole offset INWARD (a point inside a hole is within `delta` of the region iff it is
## within `delta` of that hole's own rim). Offsets run on simple rings only, normalized to
## TopologyOps.signed_area > 0 first (FaceStroke.resolve's own convention, so +delta always grows).
## Plural: an outer ring whose bay closes up under the offset legitimately gains a hole, and a
## hole can split into several pieces or vanish entirely.
static func grow(r: Dictionary, delta: float, join: int = Geometry2D.JOIN_ROUND) -> Array[Dictionary]:
	var grown := classify(Geometry2D.offset_polygon(positive(r["outer"]), delta, join))
	var insets: Array[Dictionary] = []
	for h: PackedVector2Array in (r["holes"] as Array):
		if h.size() < 3:
			continue
		for piece in Geometry2D.offset_polygon(positive(h), -delta, join):
			if piece.size() >= 3:
				insets.append(make(piece))
	if insets.is_empty():
		return grown
	return difference(grown, insets)


## `ring` wound TopologyOps.signed_area > 0 -- this repo's CW-positive grid convention.
static func positive(ring: PackedVector2Array) -> PackedVector2Array:
	var r := ring.duplicate()
	if TopologyOps.signed_area(r) < 0.0:
		r.reverse()
	return r


## Outer area minus hole area, cells^2.
static func net_area(r: Dictionary) -> float:
	var a := absf(TopologyOps.signed_area(r["outer"]))
	for h: PackedVector2Array in (r["holes"] as Array):
		a -= absf(TopologyOps.signed_area(h))
	return a


static func bbox(ring: PackedVector2Array) -> Rect2:
	if ring.is_empty():
		return Rect2()
	var r := Rect2(ring[0], Vector2.ZERO)
	for p in ring:
		r = r.expand(p)
	return r


## Inclusive of a shared border, plus a hair -- two shapes that merely share an edge still merge.
static func _boxes_touch(a: Rect2, b: Rect2) -> bool:
	return a.grow(1e-4).intersects(b, true)
