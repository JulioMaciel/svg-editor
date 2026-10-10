class_name RegionBool
extends RefCounted
## Boolean ops over REGIONS -- an outer ring plus the holes inside it -- for callers that need to
## chain several Clipper operations (see LayerOutline, .claude/docs/LAYER_OUTLINES.md). Pure: no
## document access, no UI.
##
## Why it exists: Geometry2D's boolean ops take exactly two single rings, and their OUTPUT can
## contain hole rings that can't be fed back in as an operand. Iterating ring by ring (as
## FaceOutline.difference does) silently treats a hole ring as a standalone polygon the moment a
## result grows one. Here every intermediate region is re-entered as a KEYHOLE
## (SvgFlatten.bridged_polygon -- each hole spliced in through a zero-width bridge). The two bridge
## edges run in opposite directions over identical points, so they cancel under either fill rule:
## a keyhole reads to Clipper as exactly the region it came from, wherever the bridge happens to
## run (the same property ShapeSubtract.cutter_polygon already relies on).
##
## A region is {"outer": PackedVector2Array, "holes": Array[PackedVector2Array]}. Results are
## classified by `classify` -- see there for why a ring's hole-ness comes from its ORIENTATION and a
## hole's owner from a size-gated containment vote, never from a nesting-depth point probe.

## Rings with less absolute area than this (cells^2) are Clipper slivers, not geometry.
const AREA_EPS := 1e-6
## Up to this many of a hole's vertices vote on which outer contains it -- see `_ring_inside`.
const INSIDE_VOTES := 5


static func make(outer: PackedVector2Array, holes: Array[PackedVector2Array] = []) -> Dictionary:
	return {"outer": outer, "holes": holes}


## `r` as ONE ring Clipper can consume -- its holes bridged in (see the class doc).
static func keyhole(r: Dictionary) -> PackedVector2Array:
	var holes: Array = r["holes"]
	return SvgFlatten.bridged_polygon(r["outer"], holes)


## `r` with its keyhole and bbox computed ONCE and carried along (`"key"`, `"box"`), for a region that
## will be a cut against many subjects -- `difference` reuses the key instead of re-bridging per
## subject, and ShapeSubtract culls on the box. Same result either way. The key was the whole point
## while grid faces had holes (maga5.5_grid's 77-hole outline, re-keyholed ~150ms for each of ~170
## shapes behind it, was 27 of a 27.4s Subtract Z plan, 2026-09-24). A hole-free cutter's key is just its
## outer ring; a holed one (HOLES.md) gets the saving.
static func with_key(r: Dictionary) -> Dictionary:
	var out := r.duplicate()
	out["key"] = keyhole(r)
	out["box"] = bbox(r["outer"])
	return out


## Raw Geometry2D output rings -> regions. Every ring is first split at its repeated vertices
## (`split_touching`), since Clipper hands a hole back spliced into its outer ring whenever an input
## bridge ran through the result.
##
## HOLE OR OUTER comes from each ring's ORIENTATION, which Clipper sets on every output ring
## (holes clockwise, `Geometry2D.is_polygon_clockwise` -- the convention SvgFlatten
## .split_outers_and_holes already reads); a sub-loop `split_touching` cuts out keeps the direction
## it was traversed in, so a spliced-in hole still reads as a hole. This used to be nesting-depth
## parity from SvgFlatten.classify_rings, whose containment probe sits a hair (1e-6 of an edge)
## inside a ring's longest edge and is judged by ray parity: next to a small island TOUCHING a hole's
## rim at shared vertices, the probe read as inside the island, the hole came out at depth 2, and a
## whole hole was filled back in -- 55 cells^2 of maga3's line-art outline under one `grow`, which
## LayerOutline, Subtract Z and the canvas's hole carve all build on (2026-09-23).
##
## WHICH OUTER a hole belongs to is still a containment question, asked so that it cannot pick an
## island: only an outer LARGER than the hole qualifies (anything inside a hole is smaller than it),
## the smallest qualifying one wins (a band nested in another band's gap, the case the plain
## "first containing outer" rule gets wrong), and containment is a majority vote over several of the
## hole's own vertices that the outer does not share -- Clipper rings never cross, so any such vertex
## is strictly inside or strictly outside, and one unlucky ray-parity answer is outvoted.
static func classify(rings: Array[PackedVector2Array]) -> Array[Dictionary]:
	var outers: Array[PackedVector2Array] = []
	var holes: Array[PackedVector2Array] = []
	for raw in rings:
		for ring in split_touching(raw):
			if ring.size() < 3 or absf(TopologyOps.signed_area(ring)) <= AREA_EPS:
				continue
			if Geometry2D.is_polygon_clockwise(ring):
				holes.append(ring)
			else:
				outers.append(ring)
	var out: Array[Dictionary] = []
	if outers.is_empty():
		return out
	var outer_area := PackedFloat64Array()
	var outer_box: Array[Rect2] = []
	var outer_verts: Array[Dictionary] = []  # built on first use -- a big outer can own dozens of holes
	var hole_lists: Array[Array] = []
	for o in outers:
		outer_area.append(absf(TopologyOps.signed_area(o)))
		outer_box.append(bbox(o))
		outer_verts.append({})
		hole_lists.append([])
	for h in holes:
		var h_area := absf(TopologyOps.signed_area(h))
		var h_box := bbox(h)
		var owner := -1
		for i in outers.size():
			if outer_area[i] <= h_area or not outer_box[i].grow(1e-4).encloses(h_box):
				continue
			if owner != -1 and outer_area[i] >= outer_area[owner]:
				continue
			if outer_verts[i].is_empty():
				for p in outers[i]:
					outer_verts[i][p] = true
			if _ring_inside(h, outers[i], outer_verts[i]):
				owner = i
		# A hole with no larger outer around it is a Clipper artefact with nothing to cut -- dropped,
		# the same outcome the depth rule gave an orphaned hole.
		if owner != -1:
			hole_lists[owner].append(h)
	for i in outers.size():
		var hs: Array[PackedVector2Array] = []
		for h: PackedVector2Array in hole_lists[i]:
			hs.append(h)
		out.append(make(outers[i], hs))
	return out


## True when non-crossing ring `inner` lies inside `outer`: a majority of up to INSIDE_VOTES of
## `inner`'s vertices that are NOT also vertices of `outer` (`shared`, a set of `outer`'s vertices --
## a shared vertex sits on the boundary and says nothing), spread evenly around `inner`, test inside.
## False when every vertex is shared.
static func _ring_inside(inner: PackedVector2Array, outer: PackedVector2Array, shared: Dictionary) -> bool:
	var n := inner.size()
	var yes := 0
	var no := 0
	for j in INSIDE_VOTES:
		# From an evenly spaced start, the first vertex the outer does not share.
		var start := floori(float(j * n) / float(INSIDE_VOTES))
		for k in n:
			var p := inner[(start + k) % n]
			if shared.has(p):
				continue
			if Geometry2D.is_point_in_polygon(p, outer):
				yes += 1
			else:
				no += 1
			break
	return yes > no


## `ring` cut into simple loops at every vertex it visits twice. Clipper does not promise
## strictly-simple output: a keyhole bridge that crossed what ends up INSIDE the result comes back as
## a zero-width slit, e.g. [A, B, <hole loop from B>, B, A, <outer loop from A>] -- one ring that is
## really an outer plus a hole. Walking the ring and closing off a sub-loop every time a point
## repeats (exact equality -- Clipper's own snapped output repeats a point bit-for-bit) turns that
## into [<hole loop>, [A, B] (a two-point slit, dropped by the caller's size/area gate),
## <outer loop>]. Each sub-loop keeps the direction it was traversed in -- Clipper traces a path with
## its filled side kept consistently on one hand, so a spliced-in hole runs opposite to its outer --
## which is what lets `classify` read hole-ness straight off the winding.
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
## re-classified and re-keyholed before the next cut -- the step FaceOutline.difference skips.
static func difference(subjects: Array[Dictionary], cuts: Array[Dictionary]) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in subjects:
		var pieces: Array[Dictionary] = [s]
		for c in cuts:
			if (c["outer"] as PackedVector2Array).size() < 3:
				continue
			var c_box: Rect2 = c["box"] if c.has("box") else bbox(c["outer"])
			var c_key: PackedVector2Array = c["key"] if c.has("key") else keyhole(c)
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
## TopologyOps.signed_area > 0 first (FaceOutline.resolve's own convention, so +delta always grows).
## Plural: an outer ring whose bay closes up under the offset legitimately gains a hole, and a
## hole can split into several pieces or vanish entirely.
##
## No boolean chain: `r`'s holes are disjoint and inside its outer (every region `classify` builds
## is), so their insets are too, and none can reach the grown outer's rim -- the result is simply
## the grown outer's own rings plus every inset ring wound the other way (a hole), sorted into
## regions by `classify`. This used to be `difference(grown, insets)`, one Clipper cut per hole with
## the ever-holier subject re-keyholed every time: 10-18 s on a 75-hole line-art outline, and one
## misread cut there filled a whole hole back in (see `classify`).
##
## `detail` > 1 refines a ROUND join's arcs -- see `offset_polygon`.
static func grow(r: Dictionary, delta: float, join: int = Geometry2D.JOIN_ROUND, detail: float = 1.0) -> Array[Dictionary]:
	var rings: Array[PackedVector2Array] = []
	for piece in offset_polygon(positive(r["outer"]), delta, join, detail):
		if piece.size() >= 3:
			rings.append(piece)
	for h: PackedVector2Array in (r["holes"] as Array):
		if h.size() < 3:
			continue
		for piece in offset_polygon(positive(h), -delta, join, detail):
			if piece.size() >= 3:
				var as_hole := piece.duplicate()
				as_hole.reverse()  # an inset hole is still a hole; any ring inside it comes out an island
				rings.append(as_hole)
	return classify(rings)


## Ceiling of `arc_detail` -- the scale a ROUND join is offset at (`offset_polygon` / `offset_polyline`).
const MAX_ARC_DETAIL := 1000.0


## How much finer than Geometry2D's own flattening a ROUND join's arcs must be for a rim's corners to
## sag no more than a quarter of the fit tolerance `tol` (Layer Outline's CONTENT_FLATNESS_PER_TOL rule for
## curved content; an outline asks the same of itself, `FaceOutline._detail`). Its Clipper flattens an arc to a
## fixed ~0.25-unit tolerance, so left alone a sharp corner of the art gets a CHAMFER for a rim of half a cell or
## less (2026-10-03) -- see `offset_polygon`, which offsets in a space scaled by this factor: sag = 0.25 / detail.
static func arc_detail(tol: float) -> float:
	return clampf(1.0 / maxf(tol, 0.0001), 1.0, MAX_ARC_DETAIL)


## `Geometry2D.offset_polygon(ring, delta, join)`, with a ROUND join's arcs `detail` times finer.
## Godot's Clipper flattens an arc to a fixed ~0.25-unit tolerance (and never finer than a quarter of the
## offset), so at `detail` 1 a rim of half a cell or less rounds a sharp 90-degree corner off as a single
## CHAMFER 0.29 x the offset inside the true arc -- not the "exact Minkowski sum with a disk" `grow` is
## documented as. Offsetting in a `detail`-times scaled space (ring and offset multiplied, the result
## divided back) divides that tolerance by `detail`: pass about 1 / the sag you can live with x 4. Only a
## round join has arcs, so any other join -- and `detail` <= 1, every caller that does not ask -- is the
## plain call.
static func offset_polygon(ring: PackedVector2Array, delta: float, join: int, detail: float = 1.0) -> Array[PackedVector2Array]:
	if detail <= 1.0 or join != Geometry2D.JOIN_ROUND:
		return Geometry2D.offset_polygon(ring, delta, join)
	var scaled := PackedVector2Array()
	scaled.resize(ring.size())
	for i in ring.size():
		scaled[i] = ring[i] * detail
	var out: Array[PackedVector2Array] = []
	for piece in Geometry2D.offset_polygon(scaled, delta * detail, join):
		var back := PackedVector2Array()
		back.resize(piece.size())
		for i in piece.size():
			back[i] = piece[i] / detail
		out.append(back)
	return out


## `Geometry2D.offset_polyline(pts, delta, join, end)` with the same `detail` refinement as `offset_polygon`: the
## arcs of a ROUND join AND of a ROUND end cap are `detail` times finer (a closed ring uses END_JOINED, so only
## its join can be round). Any other join/end pair, and `detail` <= 1, is the plain call.
static func offset_polyline(pts: PackedVector2Array, delta: float, join: int, end: int, detail: float = 1.0) -> Array[PackedVector2Array]:
	if detail <= 1.0 or (join != Geometry2D.JOIN_ROUND and end != Geometry2D.END_ROUND):
		return Geometry2D.offset_polyline(pts, delta, join, end)
	var scaled := PackedVector2Array()
	scaled.resize(pts.size())
	for i in pts.size():
		scaled[i] = pts[i] * detail
	var out: Array[PackedVector2Array] = []
	for piece in Geometry2D.offset_polyline(scaled, delta * detail, join, end):
		var back := PackedVector2Array()
		back.resize(piece.size())
		for i in piece.size():
			back[i] = piece[i] / detail
		out.append(back)
	return out


## `r` shrunk by `d` (> 0), the inverse of `grow`: its outer offset inward, minus each hole offset
## OUTWARD. Unlike `grow` this needs a real boolean -- grown holes can overlap each other or the shrunk
## outer's rim, which a plain ring list would count twice. Plural: an outer that pinches shrinks into
## several pieces, or vanishes. (FaceOutline's INSIDE / CENTER bands and OutlineContent.close.)
## `detail` > 1 refines a ROUND join's arcs -- see `offset_polygon`.
static func shrink(r: Dictionary, d: float, join: int = Geometry2D.JOIN_ROUND, detail: float = 1.0) -> Array[Dictionary]:
	var outs: Array[Dictionary] = []
	for piece in offset_polygon(positive(r["outer"]), -d, join, detail):
		if piece.size() >= 3:
			outs.append(make(piece))
	if outs.is_empty():
		return outs
	var cuts: Array[Dictionary] = []
	for h: PackedVector2Array in (r["holes"] as Array):
		if h.size() < 3:
			continue
		for piece in offset_polygon(positive(h), d, join, detail):
			if piece.size() >= 3:
				cuts.append(make(piece))
	if cuts.is_empty():
		return outs
	return difference(outs, cuts)


## `ring` wound TopologyOps.signed_area > 0 -- this repo's CW-positive grid convention.
static func positive(ring: PackedVector2Array) -> PackedVector2Array:
	var r := ring.duplicate()
	if TopologyOps.signed_area(r) < 0.0:
		r.reverse()
	return r


## True when `ring` (either winding) is narrower than `w` everywhere -- it can't hold a disk of
## diameter `w` anywhere, so shrinking it by w/2 leaves nothing. Catches a thin-but-long sliver as well
## as a tiny speck, which an area floor alone would not. Shared by LayerOutline (a gap narrower than the
## border fills in) and SvgToGrid (a hole the grid or the bake cannot show fills in). A ring enclosing
## no area (collinear points) is answered up front: with no winding, Clipper grows it instead.
static func narrower_than(ring: PackedVector2Array, w: float) -> bool:
	if absf(TopologyOps.signed_area(ring)) <= AREA_EPS:
		return true
	return Geometry2D.offset_polygon(positive(ring), -w * 0.5).is_empty()


## `narrower_than` for a region WITH holes: its outer shrunk by w/2, less every hole grown by w/2,
## leaves nothing. A thin annulus -- a hole's rim left showing round a cover a hair smaller than it --
## is narrow though its outer alone is not. (`grow` cannot answer this: it assumes a hole stays inside
## the shrunk outer, which is exactly what fails here.)
static func region_narrower_than(r: Dictionary, w: float) -> bool:
	if narrower_than(r["outer"], w):
		return true
	var holes: Array = r["holes"]
	if holes.is_empty():
		return false
	var shrunk: Array[Dictionary] = []
	for piece in Geometry2D.offset_polygon(positive(r["outer"]), -w * 0.5):
		shrunk.append(make(piece))
	var grown: Array[Dictionary] = []
	for h: PackedVector2Array in holes:
		for piece in Geometry2D.offset_polygon(positive(h), w * 0.5):
			grown.append(make(piece))
	return difference(shrunk, grown).is_empty()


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
