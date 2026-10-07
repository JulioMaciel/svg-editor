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
## `split_holes`' guard: each cut opens at least one hole for good, so this only stops a pathological
## Clipper result from looping. A piece still holding a hole past it is kept with the hole filled.
const SPLIT_MAX_CUTS := 4096
## The cut-line directions `split_holes` tries, as the lines' NORMALS: vertical, horizontal, the two
## diagonals, then the four in between. Integer vectors, so a cut at a 0.1-grid offset runs through
## 0.1-grid points. The axis pair comes first: it wins ties, and it is all a many-hole piece tries.
const CUT_NORMALS: Array[Vector2] = [Vector2(1, 0), Vector2(0, 1), Vector2(1, 1), Vector2(1, -1),
	Vector2(2, 1), Vector2(1, 2), Vector2(2, -1), Vector2(1, -2)]
## A non-axis cut's seam is scored this much longer, so a near tie goes to a vertical/horizontal line.
const OBLIQUE_PENALTY := 1.2
## A cut's seam is divided by (holes it opens)^this -- more than linear, since every hole opened now
## saves a whole later cut that must run out to the piece's rim too. At 1.0 the face of maga5.5 had
## each eye cut by its own diagonal (6.4 cells apiece) rather than both by one horizontal line (13.9),
## which then left the nose's cut running all the way up to the eyebrows' (2026-09-26).
const CUT_HOLES_EXPONENT := 1.5
## At most this many holes (the largest) seed a candidate cut line per piece -- see `_pick_cut`.
const CUT_CANDIDATE_HOLES := 16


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
## shapes behind it, was 27 of a 27.4s Subtract Z plan, 2026-09-24); a grid cutter is hole-free now,
## so its key is just its outer ring, but a region with holes still gets the saving.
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


## `r` cut into HOLE-FREE pieces. The grid model has no holes (.claude/docs/COMPOUND_SHAPES.md "Holes
## become pieces"): a region with holes is minted as several simple faces joined into ONE compound
## shape. Each piece still holding a hole is cut along a straight line through one of its holes
## (`_pick_cut`: the line, in one of CUT_NORMALS' directions, that opens the most holes for the least
## seam), each side rebuilt by `_cut_region`. The line crosses its own hole's interior, so that hole
## is opened on both sides for good: every cut strictly lowers the hole count. Both sides are built
## on the same cut segment (`cut_half`), so the seam is SHARED exactly -- what
## `PolygonSdf.seam_masks` needs to bake it without a crack.
##
## The cuts used to be vertical only, through the LEFT-most hole: on a face with eyes, eyebrows and a
## nose that ran three full-height seams through it, where one horizontal line opens both eyebrows
## and another both eyes (maga5.5, 2026-09-26). See `_pick_cut`.
## Returns {"pieces": Array[PackedVector2Array] (largest first), "cuts": Array[Dictionary] (every cut
## line, in cut order, as {"n": Vector2 (an integer normal), "c": float} -- the points p with
## n.dot(p) == c)}. A hole-free region comes back as its own outer, no cuts.
static func split_holes(r: Dictionary) -> Dictionary:
	var pieces: Array[PackedVector2Array] = []
	var cuts: Array[Dictionary] = []
	var work: Array[Dictionary] = [r]
	while not work.is_empty():
		var p: Dictionary = work.pop_back()
		var outer: PackedVector2Array = p["outer"]
		var holes: Array = p["holes"]
		if outer.size() < 3:
			continue
		if holes.is_empty() or cuts.size() >= SPLIT_MAX_CUTS:
			pieces.append(outer)
			continue
		var cut := _pick_cut(outer, holes)
		cuts.append(cut)
		work.append_array(_cut_region(outer, holes, cut))
	pieces = _merge_while_hole_free(pieces)
	pieces.sort_custom(func(a: PackedVector2Array, b: PackedVector2Array) -> bool:
		return absf(TopologyOps.signed_area(a)) > absf(TopologyOps.signed_area(b)))
	return {"pieces": pieces, "cuts": cuts}


## `pieces` with every pair of neighbours whose union is still ONE hole-free ring merged back, until
## none is. A cut runs across the whole piece it splits, so on thin line art it also severs strands
## far from its own hole -- maga5's 94 holes came back as 504 faces before this pass. A merged ring
## still runs only along the outline, the holes and the cuts that remain, so the exact rebuild
## (ExactSplit) traces it the same way.
static func _merge_while_hole_free(pieces: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
	var acc: Array[PackedVector2Array] = pieces.duplicate()
	var boxes: Array[Rect2] = []
	for p in acc:
		boxes.append(bbox(p))
	var merged := true
	while merged:
		merged = false
		var i := 0
		while i < acc.size():
			var j := i + 1
			while j < acc.size():
				if _boxes_touch(boxes[i], boxes[j]):
					var got := classify(Geometry2D.merge_polygons(acc[i], acc[j]))
					if got.size() == 1 and (got[0]["holes"] as Array).is_empty():
						acc[i] = got[0]["outer"]
						boxes[i] = bbox(acc[i])
						acc.remove_at(j)
						boxes.remove_at(j)
						merged = true
						continue  # re-scan from i's next neighbour with the grown ring
				j += 1
			i += 1
	return acc


## The line `split_holes` cuts a piece (`outer` + `holes`) along: through one hole's middle, in one of
## CUT_NORMALS' directions, chosen to open the most holes for the least seam -- the length of the line
## inside the piece minus its chords through the holes it crosses, divided by the holes crossed raised
## to CUT_HOLES_EXPONENT. A near tie goes to a vertical/horizontal line (OBLIQUE_PENALTY), then to the
## larger hole. Only the
## CUT_CANDIDATE_HOLES largest holes seed a line, and only the two axis directions are tried past that
## many, so a many-hole line-art outline stays cheap; any hole a line crosses is opened, seed or not.
##
## Free to pick any hole and any direction because `_cut_region` never cuts a KEYHOLE: the previous,
## vertical-only cut intersected the piece's keyhole with each side, and a cut crossing a keyhole
## bridge left a stub of it in the result, so it could only ever cut through the LEFT-most hole.
static func _pick_cut(outer: PackedVector2Array, holes: Array) -> Dictionary:
	var box := bbox(outer).grow(1.0)
	var areas := PackedFloat64Array()
	var seeds: Array[int] = []
	for i in holes.size():
		areas.append(absf(TopologyOps.signed_area(holes[i])))
		seeds.append(i)
	seeds.sort_custom(func(a: int, b: int) -> bool: return areas[a] > areas[b])
	var normals: Array[Vector2] = CUT_NORMALS
	if seeds.size() > CUT_CANDIDATE_HOLES:
		seeds.resize(CUT_CANDIDATE_HOLES)
		normals = CUT_NORMALS.slice(0, 2)
	var best := {}
	var best_score := INF
	for n in normals:
		var ranges := PackedVector2Array()
		for h: PackedVector2Array in holes:
			ranges.append(_projection_range(h, n))
		var penalty := 1.0 if n.x == 0.0 or n.y == 0.0 else OBLIQUE_PENALTY
		for i in seeds:
			var c := _cut_offset(ranges[i])
			var seg := cut_segment({"n": n, "c": c}, box)
			var seam := _chord_length(seg, outer)
			var crossed := 0
			for j in holes.size():
				if ranges[j].x < c and c < ranges[j].y:
					crossed += 1
					seam -= _chord_length(seg, holes[j])
			var score := maxf(seam, 0.0) * penalty / pow(float(maxi(crossed, 1)), CUT_HOLES_EXPONENT)
			if score < best_score - 1e-9:
				best_score = score
				best = {"n": n, "c": c}
	return best


## Where a cut through a hole whose projection onto the cut's normal spans `span` (x = min, y = max)
## goes: its middle, moved onto the 0.1 grid when that stays strictly inside the span (every
## CUT_NORMALS entry is an integer vector, so the line then runs through 0.1-grid points and a cut
## vertex can land on one).
static func _cut_offset(span: Vector2) -> float:
	var c := (span.x + span.y) * 0.5
	var snapped := roundf(c * 10.0) / 10.0
	if snapped > span.x + 1e-4 and snapped < span.y - 1e-4:
		return snapped
	return c


## `ring`'s extent along `n`: x = min, y = max of n.dot(p).
static func _projection_range(ring: PackedVector2Array, n: Vector2) -> Vector2:
	var lo := INF
	var hi := -INF
	for p in ring:
		var d := n.dot(p)
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return Vector2(lo, hi)


## Total length of segment `seg` inside `ring`.
static func _chord_length(seg: PackedVector2Array, ring: PackedVector2Array) -> float:
	var total := 0.0
	for part in Geometry2D.intersect_polyline_with_polygon(seg, ring):
		for i in range(1, part.size()):
			total += part[i - 1].distance_to(part[i])
	return total


## `cut`'s line ({"n", "c"}, see `split_holes`) as a segment reaching past `box` at both ends -- the
## one both sides of a cut are built on (`cut_half`), so they share its two end points exactly. An
## axis-aligned cut keeps its constant coordinate exact.
static func cut_segment(cut: Dictionary, box: Rect2) -> PackedVector2Array:
	var n: Vector2 = cut["n"]
	var c: float = cut["c"]
	var half := box.size.length() + 1.0
	var center := box.get_center()
	if n.y == 0.0:
		var x := c / n.x
		return PackedVector2Array([Vector2(x, center.y - half), Vector2(x, center.y + half)])
	if n.x == 0.0:
		var y := c / n.y
		return PackedVector2Array([Vector2(center.x + half, y), Vector2(center.x - half, y)])
	var d := Vector2(-n.y, n.x).normalized()
	var base := n * (c / n.length_squared())
	var mid := base + d * d.dot(center - base)
	return PackedVector2Array([mid - d * half, mid + d * half])


## The rectangle on side `side` of `cut` (+1: where n.dot(p) > c, -1: below it), one of its sides the
## cut line itself (`cut_segment` over `box`), reaching far enough past `box` that no other side comes
## near anything inside it.
static func cut_half(cut: Dictionary, box: Rect2, side: int) -> PackedVector2Array:
	var seg := cut_segment(cut, box)
	var n: Vector2 = cut["n"]
	var reach := n.normalized() * float(side) * (box.size.length() * 2.0 + 2.0)
	return PackedVector2Array([seg[0], seg[1], seg[1] + reach, seg[0] + reach])


## `outer` + `holes` cut along `cut`, as regions (their holes still to be cut). Each side is built
## WITHOUT a keyhole: the side's rectangle minus every hole the line crosses (each such hole touches
## the line, so it only notches the rectangle), then intersected with `outer` -- two simply connected
## polygons, so every result is hole-free. A hole the line misses lies wholly on one side and is
## handed back to the piece holding it.
static func _cut_region(outer: PackedVector2Array, holes: Array, cut: Dictionary) -> Array[Dictionary]:
	var box := bbox(outer).grow(1.0)
	var n: Vector2 = cut["n"]
	var c: float = cut["c"]
	var crossed: Array[PackedVector2Array] = []
	var missed: Array[PackedVector2Array] = []
	var missed_side := PackedInt32Array()
	for h: PackedVector2Array in holes:
		var span := _projection_range(h, n)
		if span.x < c and c < span.y:
			crossed.append(h)
		else:
			missed.append(h)
			missed_side.append(1 if span.x + span.y > 2.0 * c else -1)
	var out: Array[Dictionary] = []
	for side: int in [-1, 1]:
		var halves: Array[PackedVector2Array] = [cut_half(cut, box, side)]
		for h in crossed:
			var h_box := bbox(h)
			var next: Array[PackedVector2Array] = []
			for q in halves:
				if not _boxes_touch(bbox(q), h_box):
					next.append(q)
					continue
				for got in classify(Geometry2D.clip_polygons(q, h)):
					next.append(got["outer"])
			halves = next
		var side_regions: Array[Dictionary] = []
		for q in halves:
			side_regions.append_array(classify(Geometry2D.intersect_polygons(outer, q)))
		for k in missed.size():
			if missed_side[k] != side:
				continue
			for region in side_regions:
				if _ring_inside(missed[k], region["outer"], {}):
					(region["holes"] as Array).append(missed[k])
					break
		out.append_array(side_regions)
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
