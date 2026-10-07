class_name BoundaryStitch
extends RefCounted
## Rebuilds a boolean-op result ring as a curved loop made ONLY of its source shapes' own sides --
## the shape's own untouched boundary and, along a cut, the cutting shape's boundary -- each kept
## exactly as the source curve, split where the result switches from one source to another. Pure:
## rings and loop data in, SvgSubpaths out (null when a ring cannot be rebuilt this way).
##
## Why: a boolean op runs on sampled rings (Clipper has no curves). Subtract's contract is that the
## trimmed shape and the shape in front of it share NO area while the art renders exactly as before.
## That needs the new seam to be the front shape's very curve, not a refit of Clipper's polyline
## (which leaves a sliver gap or overlap), and every edge the cut never touched to stay put (a refit
## of the whole ring moved them by up to the fit tolerance -- maga5.5_grid changed ~2200 px, 2026-09-24).
##
## A result point is placed on the sources by position: every point is a source SAMPLE (Clipper hands
## its output back rounded to 1e-5, so within ~5e-6 of itself) or a crossing of two source CHORDS.
## Each result segment then FOLLOWS one source: both its ends sit on that source's sampled boundary
## and every sample it skips (Clipper drops collinear points) lies on the segment. Maximal runs of
## segments following one source in one direction are STRETCHES; where one stretch hands over to the
## next is a JUNCTION, solved once as the true intersection of the two source curves (Newton on the
## two sides, seeded by where Clipper put the crossing).
##
## Junctions are plan-wide (`Stitcher`): every ring of a plan that passes one crossing gets the SAME
## point, and every source side is split at EVERY junction registered on it -- whichever ring
## registered it. That is what makes a seam watertight: the trimmed shape's seam edges and the front
## shape's own edges (split at the same junctions, by `TopologyOps.split_edge_exact` from
## `Stitcher.side_split`) are the same sub-curves, computed by the same call, so the canvas and the
## bake sample both sides of a seam identically. A junction registered by a ring that later fails to
## rebuild stays registered: it lies ON the curves, so splitting there changes no geometry.
##
## Two FACES can already share a seam by position, each with its own vertex ids and its own copy of
## the curve (a compound's pieces, a Split's halves, an earlier flush cut). Such TWIN sides are found
## when a source is added (`ends_key` + `_twin_rel`): a junction on one is registered on every twin,
## and a twin reads its canonical twin's pieces, so the seam stays one set of curves on both sides.

## Two points closer than this (cells) are one point -- see the class doc on Clipper's rounding.
const MATCH_EPS := 2e-5
## A result point this close to a source chord lies ON it, cells.
const ON_CHORD_EPS := 1e-4
## Chord-index bucket size, cells.
const BUCKET := 0.5
## Two junctions on one side closer than this are one junction, and a junction this close to a
## source vertex IS that vertex (no split, no sliver edge), cells. Positions are float32 (Vector2),
## so a solved crossing is good to ~1e-6.
const JOIN_EPS := 1e-5
## Newton on two sides: iterations, and the residual (cells) accepted as a crossing.
const NEWTON_ITERS := 24
const NEWTON_ACCEPT := 1e-4
## `Stitcher.untangle`: how far from a junction (cells) a second crossing of the two curves is looked
## for, the largest loop (cells²) it may cut away -- far below any baked texel -- and how many
## repairs one ring may take.
const UNTANGLE_RADIUS := 0.25
const UNTANGLE_MAX_AREA := 1e-3
const UNTANGLE_PASSES := 6


## One source ring: a face loop sampled EXACTLY as FaceBoundarySampler.face_polygon samples it, with
## each sample's provenance. Returns {"fid", "loop", "anchors", "c0", "c1" (PackedVector2Array, per
## side i: the side loop[i] -> loop[i + 1] as an absolute cubic, in walk direction), "straight"
## (PackedByteArray), "samples" (PackedVector2Array), "side" (PackedInt32Array), "t"
## (PackedFloat64Array, along the side in walk direction)}.
static func source(doc: AssetDocument, loop: PackedInt32Array, fid: int = -1) -> Dictionary:
	var anchors := PackedVector2Array()
	var c0 := PackedVector2Array()
	var c1 := PackedVector2Array()
	var straight := PackedByteArray()
	var samples := PackedVector2Array()
	var side := PackedInt32Array()
	var ts := PackedFloat64Array()
	var n := loop.size()
	for i in n:
		var va := int(loop[i])
		var vb := int(loop[(i + 1) % n])
		var pa := doc.vertices.get_pos(va)
		var pb := doc.vertices.get_pos(vb)
		anchors.append(pa)
		var ctrl := _side_controls(doc, va, vb, pa, pb)
		c0.append(ctrl[0])
		c1.append(ctrl[1])
		straight.append(1 if ctrl.size() > 2 else 0)
		var seg := FaceBoundarySampler.side(doc, va, vb)
		var m := seg.size()
		for j in m:
			if i > 0 and j == 0:
				continue  # shared with the previous side's last point, face_polygon's own rule
			samples.append(seg[j])
			side.append(i)
			ts.append(float(j) / float(m - 1))
	if samples.size() > 1 and samples[0] == samples[samples.size() - 1]:
		samples.resize(samples.size() - 1)
		side.resize(side.size() - 1)
		ts.resize(ts.size() - 1)
	return {"fid": fid, "loop": loop, "anchors": anchors, "c0": c0, "c1": c1, "straight": straight,
		"samples": samples, "side": side, "t": ts}


## Uniform-t samples per curved side of a `subpath_source` -- the same uniform-t convention
## `source` reads off FaceBoundarySampler, at a density whose chord sag is far below a texel.
const SUBPATH_SIDE_STEPS := 24


## A source built from a closed SvgSubpath instead of a face loop (fid -1, an empty loop) -- the same
## dictionary `source` returns, so `ExactSplit` can cut a curve outline that is not a face yet (an SVG
## ring being converted, a Layer Outline ring being minted). Each side is the subpath's own cubic; a
## side whose handles are both zero is straight. Samples are uniform in t, `source`'s own convention.
static func subpath_source(sp: SvgSubpath) -> Dictionary:
	var anchors := sp.anchors.duplicate()
	var c0 := PackedVector2Array()
	var c1 := PackedVector2Array()
	var straight := PackedByteArray()
	var samples := PackedVector2Array()
	var side := PackedInt32Array()
	var ts := PackedFloat64Array()
	var n := anchors.size()
	for i in n:
		var j := (i + 1) % n
		var p0 := anchors[i]
		var p1 := anchors[j]
		var a := p0 + sp.out_handles[i]
		var b := p1 + sp.in_handles[j]
		var is_straight := a == p0 and b == p1
		c0.append(p0 if is_straight else a)
		c1.append(p1 if is_straight else b)
		straight.append(1 if is_straight else 0)
		var steps := 1 if is_straight else SUBPATH_SIDE_STEPS
		for k in steps + 1:
			if i > 0 and k == 0:
				continue  # shared with the previous side's last point, `source`'s own rule
			var t := float(k) / float(steps)
			if k == 0:
				samples.append(p0)
			elif k == steps:
				samples.append(p1)  # the anchor exactly, never a re-evaluated curve end
			else:
				samples.append(p0.lerp(p1, t) if is_straight else Bezier.cubic_point(p0, a, b, p1, t))
			side.append(i)
			ts.append(t)
	if samples.size() > 1 and samples[0].is_equal_approx(samples[samples.size() - 1]):
		samples.resize(samples.size() - 1)
		side.resize(side.size() - 1)
		ts.resize(ts.size() - 1)
	return {"fid": -1, "loop": PackedInt32Array(), "anchors": anchors, "c0": c0, "c1": c1,
		"straight": straight, "samples": samples, "side": side, "t": ts}


## A source that is no face: the all-straight closed ring `ring`, shaped exactly like `source` (fid
## -1, an empty loop). ShapeSubtract feeds it the rectangle one of whose sides is a `RegionBool
## .split_holes` cut line, so the pieces either side of the cut trace onto ONE shared side and get the
## same junctions -- a cut the source faces themselves do not run along.
static func straight_source(ring: PackedVector2Array) -> Dictionary:
	# Sample provenance exactly as `source` records a straight side: vertex 0 starts side 0, every later
	# vertex is the END (t = 1) of the side before it, the closing duplicate dropped.
	var n := ring.size()
	var straight := PackedByteArray()
	var side := PackedInt32Array()
	var ts := PackedFloat64Array()
	for i in n:
		straight.append(1)
		side.append(maxi(i - 1, 0))
		ts.append(0.0 if i == 0 else 1.0)
	return {"fid": -1, "loop": PackedInt32Array(), "anchors": ring, "c0": ring.duplicate(),
		"c1": _shifted(ring), "straight": straight, "samples": ring, "side": side, "t": ts}


## `ring` rotated one to the left -- each side's END point, the "c1" a straight side stores.
static func _shifted(ring: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i in ring.size():
		out.append(ring[(i + 1) % ring.size()])
	return out


## Side va -> vb as an absolute cubic [c0, c1] in walk direction, plus a third entry when it is
## straight. A QUAD is elevated (the same curve), a CUBIC's blended "force" handles are what it
## samples with (`abs_controls`), and a side walked against its edge's own a -> b swaps them.
static func _side_controls(doc: AssetDocument, va: int, vb: int, pa: Vector2, pb: Vector2) -> PackedVector2Array:
	var eid := doc.edges.find_between(va, vb)
	var e := doc.edges.get_edge(eid) if eid != -1 else null
	if e == null or not e.is_curved():
		return PackedVector2Array([pa, pb, Vector2.ZERO])
	var ea := doc.vertices.get_pos(e.a)
	var eb := doc.vertices.get_pos(e.b)
	var c := e.abs_controls(ea, eb)
	var ca: Vector2
	var cb: Vector2
	if c.size() == 1:
		ca = ea + (c[0] - ea) * (2.0 / 3.0)
		cb = eb + (c[0] - eb) * (2.0 / 3.0)
	else:
		ca = c[0]
		cb = c[1]
	return PackedVector2Array([ca, cb]) if va == e.a else PackedVector2Array([cb, ca])


## Side a -> b's end points as an order-free key on a 1e-4 grid (`PolygonSdf.seam_masks`' own
## resolution) -- how the Stitcher, and ShapeSubtract looking for a seam's other half, find sides on
## the same two positions.
static func ends_key(a: Vector2, b: Vector2) -> Vector4i:
	var qa := Vector2i(roundi(a.x * 1e4), roundi(a.y * 1e4))
	var qb := Vector2i(roundi(b.x * 1e4), roundi(b.y * 1e4))
	if qb.x < qa.x or (qb.x == qa.x and qb.y < qa.y):
		return Vector4i(qb.x, qb.y, qa.x, qa.y)
	return Vector4i(qa.x, qa.y, qb.x, qb.y)


## `ring` rebuilt over `sources`, every source eligible -- a one-ring convenience over `Stitcher`.
## Null when it cannot be rebuilt from the sources alone.
static func stitch(ring: PackedVector2Array, sources: Array[Dictionary]) -> SvgSubpath:
	var st := Stitcher.new(sources)
	var allowed: Dictionary[int, bool] = {}
	for s in sources.size():
		allowed[s] = true
	var tr := st.trace(ring, allowed)
	if tr.is_empty():
		return null
	return st.build(tr)


## Forward chord k -> k + 1 as (side, t at k, t at k + 1).
static func _chord(src: Dictionary, k: int) -> Vector3:
	var side: PackedInt32Array = src["side"]
	var ts: PackedFloat64Array = src["t"]
	var n := side.size()
	var k2 := (k + 1) % n
	if k2 == 0:
		# The closing chord, back to vertex 0. Mid-way along the last side, it finishes that side; but
		# when the last sample is a vertex (t = 1: the last side is straight, and its own end sample
		# was dropped as the closing duplicate) the chord IS the whole next -- closing -- side.
		if ts[k] >= 1.0:
			return Vector3(side[k] + 1, 0.0, 1.0)
		return Vector3(side[k], ts[k], 1.0)
	if side[k2] == side[k]:
		return Vector3(side[k], ts[k], ts[k2])
	return Vector3(side[k2], 0.0, ts[k2])


## Side `side` between t0 < t1 as an absolute cubic [p0, c0, c1, p1]; a straight side's sub-segment
## comes back with its controls ON its endpoints, which is how a straight side is written back.
static func _sub_curve(src: Dictionary, side: int, t0: float, t1: float) -> PackedVector2Array:
	var anchors: PackedVector2Array = src["anchors"]
	var n := anchors.size()
	var p0 := anchors[side]
	var p1 := anchors[(side + 1) % n]
	if (src["straight"] as PackedByteArray)[side] == 1:
		var a := p0 if t0 <= 0.0 else p0.lerp(p1, t0)
		var b := p1 if t1 >= 1.0 else p0.lerp(p1, t1)
		return PackedVector2Array([a, a, b, b])
	return Bezier.cubic_segment(p0, (src["c0"] as PackedVector2Array)[side],
		(src["c1"] as PackedVector2Array)[side], p1, t0, t1)


## The point at `t` along side `side`, and the derivative there.
static func _side_eval(src: Dictionary, side: int, t: float) -> Array[Vector2]:
	var anchors: PackedVector2Array = src["anchors"]
	var p0 := anchors[side]
	var p1 := anchors[(side + 1) % anchors.size()]
	if (src["straight"] as PackedByteArray)[side] == 1:
		return [p0.lerp(p1, t), p1 - p0]
	var c0: Vector2 = (src["c0"] as PackedVector2Array)[side]
	var c1: Vector2 = (src["c1"] as PackedVector2Array)[side]
	var u := 1.0 - t
	var d := 3.0 * (u * u * (c0 - p0) + 2.0 * u * t * (c1 - c0) + t * t * (p1 - c1))
	return [Bezier.cubic_point(p0, c0, c1, p1, t), d]


## `ring` without repeated points and zero-width spikes: Clipper can hand back a ring that runs out
## along an edge and straight back along it, a stretch no source follows in one direction.
static func _despiked(ring: PackedVector2Array) -> PackedVector2Array:
	var pts := ring.duplicate()
	var i := 0
	var guard := 0
	while pts.size() >= 3 and i < pts.size() and guard < ring.size() * 4 + 8:
		guard += 1
		var n := pts.size()
		var a := pts[(i - 1 + n) % n]
		var b := pts[i]
		var c := pts[(i + 1) % n]
		var ab := b - a
		var bc := c - b
		var fold := false
		if ab.length() <= MATCH_EPS:
			fold = true
		elif ab.dot(bc) < 0.0 and absf(ab.cross(bc)) / ab.length() <= ON_CHORD_EPS:
			fold = true
		if fold:
			pts.remove_at(i)
			i = maxi(i - 1, 0)
			continue
		i += 1
	return pts


## Where segments p0 -> p1 and q0 -> q1 cross, as a one-point array, or empty (parallel or apart).
static func _crossing(p0: Vector2, p1: Vector2, q0: Vector2, q1: Vector2) -> PackedVector2Array:
	var r := p1 - p0
	var s := q1 - q0
	var den := r.cross(s)
	if absf(den) <= 1e-18:
		return PackedVector2Array()
	var t := (q0 - p0).cross(s) / den
	var u := (q0 - p0).cross(r) / den
	if t < 0.0 or t > 1.0 or u < 0.0 or u > 1.0:
		return PackedVector2Array()
	return PackedVector2Array([p0 + r * t])


## True when `p` is within `eps` of the segment a -> b.
static func _on_segment(p: Vector2, a: Vector2, b: Vector2, eps: float) -> bool:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)) <= eps


## The plan-wide half: every source's chord index, the junction registry and each side's pieces.
## `trace` places one result ring on the sources (registering its junctions); once EVERY ring of the
## plan has been traced, `build` turns each trace into a subpath and `side_split` hands a surviving
## face's own sides back split at the same junctions.
class Stitcher extends RefCounted:
	var sources: Array[Dictionary] = []
	## Chord-index bucket -> chord codes (source << 24 | chord index).
	var _buckets: Dictionary[Vector2i, PackedInt64Array] = {}
	## {"p": Vector2, "on": Dictionary[int (side key), float (t)]}
	var _junctions: Array[Dictionary] = []
	## Side key -> ids of the junctions registered on that side.
	var _by_side: Dictionary[int, PackedInt32Array] = {}
	## Side key -> {"ts": PackedFloat64Array, "curves": Array[PackedVector2Array]}; dropped whenever
	## a junction lands on that side.
	var _tables: Dictionary[int, Dictionary] = {}
	## Face id -> source index.
	var _of_fid: Dictionary[int, int] = {}
	## Side key -> [[twin side key, reversed: bool], ...] -- another FACE's side that is the same curve:
	## a seam two shapes share by position with their own vertex ids (a compound's pieces, a Split's
	## halves, an earlier flush cut). A junction on one side is registered on every twin (`_register`),
	## and a twin's pieces are its canonical twin's, reversed when walked the other way (`_table`) -- so
	## both sides of the seam split at the same points into the same curves. Splitting only one of them
	## broke the exactly shared segment `PolygonSdf.seam_masks` needs and cracked the bake (2026-09-25).
	var _twins: Dictionary[int, Array] = {}
	## `BoundaryStitch.ends_key` -> face side keys, for twin lookup.
	var _by_ends: Dictionary[Vector4i, PackedInt32Array] = {}

	func _init(srcs: Array[Dictionary]) -> void:
		sources = []
		for src in srcs:
			add(src)

	## Appends source `src` (a face's, or a `straight_source`) and indexes its chords. Returns its
	## index. A fid -1 source is never what `index_of` answers, and never anyone's twin.
	func add(src: Dictionary) -> int:
		var s := sources.size()
		sources.append(src)
		var fid := int(src["fid"])
		if fid != -1:
			_of_fid[fid] = s
		var samples: PackedVector2Array = src["samples"]
		var n := samples.size()
		for k in n:
			_index_chord((s << 24) | k, samples[k], samples[(k + 1) % n])
		if fid != -1:
			_index_twins(s)
		return s

	func _index_twins(s: int) -> void:
		var anchors: PackedVector2Array = sources[s]["anchors"]
		var n := anchors.size()
		for side in n:
			var key := _key(s, side)
			var ek := BoundaryStitch.ends_key(anchors[side], anchors[(side + 1) % n])
			var keys: PackedInt32Array = _by_ends.get(ek, PackedInt32Array())
			for other in keys:
				var os := other >> 20
				if os == s:
					continue
				var rel := _twin_rel(s, side, os, other & 0xFFFFF)
				if rel == 0:
					continue
				var mine: Array = _twins.get(key, [])
				mine.append([other, rel == -1])
				_twins[key] = mine
				var theirs: Array = _twins.get(other, [])
				theirs.append([key, rel == -1])
				_twins[other] = theirs
			keys.append(key)
			_by_ends[ek] = keys

	## 1 when side k1 of source s1 is the same curve as side k2 of s2 walked the same way, -1 walked
	## the other way, 0 when they are different curves.
	func _twin_rel(s1: int, k1: int, s2: int, k2: int) -> int:
		var e := BoundaryStitch.MATCH_EPS
		var a := sources[s1]
		var b := sources[s2]
		var an: PackedVector2Array = a["anchors"]
		var bn: PackedVector2Array = b["anchors"]
		var a0 := an[k1]
		var a1 := an[(k1 + 1) % an.size()]
		var b0 := bn[k2]
		var b1 := bn[(k2 + 1) % bn.size()]
		var ac0: Vector2 = (a["c0"] as PackedVector2Array)[k1]
		var ac1: Vector2 = (a["c1"] as PackedVector2Array)[k1]
		var bc0: Vector2 = (b["c0"] as PackedVector2Array)[k2]
		var bc1: Vector2 = (b["c1"] as PackedVector2Array)[k2]
		if a0.distance_to(b0) <= e and a1.distance_to(b1) <= e and ac0.distance_to(bc0) <= e \
				and ac1.distance_to(bc1) <= e:
			return 1
		if a0.distance_to(b1) <= e and a1.distance_to(b0) <= e and ac0.distance_to(bc1) <= e \
				and ac1.distance_to(bc0) <= e:
			return -1
		return 0

	## [canonical twin key, reversed] for a side that has a lower-keyed twin, else [] -- the side whose
	## table every twin's pieces are read from.
	func _canon(key: int) -> Array:
		var best := key
		var rev := false
		for tw: Array in (_twins.get(key, []) as Array):
			if int(tw[0]) < best:
				best = int(tw[0])
				rev = bool(tw[1])
		return [] if best == key else [best, rev]

	## Registers junction `jid` at `t` on side `key` -- and, mirrored, on every twin of it.
	func _register(jid: int, key: int, t: float) -> void:
		_register_one(jid, key, t)
		for tw: Array in (_twins.get(key, []) as Array):
			_register_one(jid, int(tw[0]), 1.0 - t if bool(tw[1]) else t)

	func _register_one(jid: int, key: int, t: float) -> void:
		var on: Dictionary[int, float] = _junctions[jid]["on"]
		if on.has(key):
			return
		on[key] = t
		var ids: PackedInt32Array = _by_side.get(key, PackedInt32Array())
		ids.append(jid)
		_by_side[key] = ids
		_tables.erase(key)

	func _index_chord(code: int, a: Vector2, b: Vector2) -> void:
		var steps := maxi(1, ceili(a.distance_to(b) / (BoundaryStitch.BUCKET * 0.5)))
		var seen: Dictionary[Vector2i, bool] = {}
		for i in steps + 1:
			var key := _bucket(a.lerp(b, float(i) / float(steps)))
			if seen.has(key):
				continue
			seen[key] = true
			if not _buckets.has(key):
				_buckets[key] = PackedInt64Array()
			var list: PackedInt64Array = _buckets[key]
			list.append(code)
			_buckets[key] = list

	func _bucket(p: Vector2) -> Vector2i:
		return Vector2i(floori(p.x / BoundaryStitch.BUCKET), floori(p.y / BoundaryStitch.BUCKET))

	## Index of the source built from face `fid`, or -1.
	func index_of(fid: int) -> int:
		return _of_fid.get(fid, -1)

	# --- trace ---------------------------------------------------------------------------------

	## Where `p` sits on the allowed sources: {source -> PackedFloat64Array of positions q = chord +
	## fraction, in [0, sample count)}. A sample is a whole q.
	func _locate(p: Vector2, allowed: Dictionary[int, bool]) -> Dictionary:
		var out: Dictionary = {}
		var base := _bucket(p)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for code in (_buckets.get(base + Vector2i(dx, dy), PackedInt64Array()) as PackedInt64Array):
					var s := code >> 24
					if not allowed.has(s):
						continue
					var k := code & 0xFFFFFF
					var samples: PackedVector2Array = sources[s]["samples"]
					var n := samples.size()
					var a := samples[k]
					var b := samples[(k + 1) % n]
					var q := -1.0
					if p.distance_to(a) <= BoundaryStitch.MATCH_EPS:
						q = float(k)
					elif p.distance_to(b) <= BoundaryStitch.MATCH_EPS:
						q = float((k + 1) % n)
					else:
						var closest := Geometry2D.get_closest_point_to_segment(p, a, b)
						if p.distance_to(closest) > BoundaryStitch.ON_CHORD_EPS:
							continue
						var ab := b - a
						var len2 := ab.length_squared()
						var u := 0.0 if len2 <= 0.0 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
						q = fposmod(float(k) + u, float(n))
					var list: PackedFloat64Array = out.get(s, PackedFloat64Array())
					var dup := false
					for have in list:
						if _q_dist(have, q, n) <= 1e-9:
							dup = true
							break
					if not dup:
						list.append(q)
						out[s] = list
		return out

	## Every allowed source's SAMPLE lying on segment a -> b strictly between its ends, ordered from
	## `a` -- the points Clipper dropped as collinear, which `trace` puts back where a segment follows
	## no single source.
	func _samples_on(a: Vector2, b: Vector2, allowed: Dictionary[int, bool]) -> PackedVector2Array:
		var found: Array[Vector2] = []
		var seen: Dictionary[Vector2i, bool] = {}
		var steps := maxi(1, ceili(a.distance_to(b) / (BoundaryStitch.BUCKET * 0.5)))
		for i in steps + 1:
			var base := _bucket(a.lerp(b, float(i) / float(steps)))
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var key := base + Vector2i(dx, dy)
					if seen.has(key):
						continue
					seen[key] = true
					for code in (_buckets.get(key, PackedInt64Array()) as PackedInt64Array):
						if not allowed.has(code >> 24):
							continue
						var p := (sources[code >> 24]["samples"] as PackedVector2Array)[code & 0xFFFFFF]
						var e := BoundaryStitch.MATCH_EPS
						if p.distance_to(a) <= e or p.distance_to(b) <= e:
							continue
						if not BoundaryStitch._on_segment(p, a, b, BoundaryStitch.ON_CHORD_EPS):
							continue
						var dup := false
						for q in found:
							if q.distance_to(p) <= BoundaryStitch.MATCH_EPS:
								dup = true
								break
						if not dup:
							found.append(p)
		found.sort_custom(func(x: Vector2, y: Vector2) -> bool: return x.distance_to(a) < y.distance_to(a))
		return PackedVector2Array(found)

	static func _q_dist(a: float, b: float, n: int) -> float:
		var d := fposmod(a - b, float(n))
		return minf(d, float(n) - d)

	## True when every sample strictly between q positions `qa` and `qa + dir * span` of source `s`
	## lies on the result segment a -> b.
	func _skipped_on(s: int, qa: float, span: float, dir: int, a: Vector2, b: Vector2) -> bool:
		var samples: PackedVector2Array = sources[s]["samples"]
		var n := samples.size()
		var lo := qa if dir == 1 else qa - span
		var hi := qa + span if dir == 1 else qa
		for i in range(floori(lo) + 1, ceili(hi)):
			if not BoundaryStitch._on_segment(samples[posmod(i, n)], a, b, BoundaryStitch.ON_CHORD_EPS):
				return false
		return true

	## `ring` placed on the allowed sources: {"whole": s, "dir": d} when it IS one source ring, else
	## {"stretches": [{"s", "dir", "a": [side, t], "b": [side, t], "walk": float}]} in ring order, or
	## {} when some part of it follows no source. Registers every junction it crosses.
	func trace(raw: PackedVector2Array, allowed: Dictionary[int, bool]) -> Dictionary:
		var ring := BoundaryStitch._despiked(raw)
		var m := ring.size()
		if m < 3:
			return {}
		var locs: Array[Dictionary] = []
		for p in ring:
			var at := _locate(p, allowed)
			if at.is_empty():
				return {}
			locs.append(at)
		# One segment at a time: which source it follows, in which direction, from which q to which.
		var segs: Array[Dictionary] = []
		var cur: Dictionary = {}
		var seg_j := 0
		while seg_j < ring.size():
			var nxt := _follow(ring, locs, seg_j, cur)
			if nxt.is_empty():
				# Clipper drops collinear points, including the one where two collinear sources hand
				# over (a straight side running on into another shape's straight side: maga56_grid's
				# black line-art pieces). Put the sources' own samples on the segment back, then retry.
				var mids := _samples_on(ring[seg_j], ring[(seg_j + 1) % ring.size()], allowed)
				if mids.is_empty():
					return {}
				for k in mids.size():
					ring.insert(seg_j + 1 + k, mids[k])
					locs.insert(seg_j + 1 + k, _locate(mids[k], allowed))
				continue
			segs.append(nxt)
			cur = nxt
			seg_j += 1
		m = ring.size()
		# Group into stretches, starting at a segment whose predecessor follows something else.
		var start := -1
		for j in m:
			if not _continues(segs[(j - 1 + m) % m], segs[j]):
				start = j
				break
		if start == -1:
			var s0: int = segs[0]["s"]
			var total := 0.0
			for j in m:
				total += float(segs[j]["span"]) + _gap(segs[j], segs[(j + 1) % m])
			var n0 := (sources[s0]["samples"] as PackedVector2Array).size()
			if absf(total - float(n0)) > 1e-6:
				return {}
			return {"whole": s0, "dir": int(segs[0]["dir"])}
		var groups: Array[Dictionary] = []
		for step in m:
			var sg: Dictionary = segs[(start + step) % m]
			if not groups.is_empty() and _continues(groups[groups.size() - 1]["last"], sg):
				var g: Dictionary = groups[groups.size() - 1]
				g["span"] = float(g["span"]) + _gap(g["last"], sg) + float(sg["span"])
				g["last"] = sg
				continue
			groups.append({"first": sg, "last": sg, "span": float(sg["span"])})
		# Every hand-over from one stretch to the next is a junction on both sources.
		var stretches: Array[Dictionary] = []
		for g in groups:
			stretches.append({"s": g["first"]["s"], "dir": g["first"]["dir"], "walk": _walk(g)})
		var gn := groups.size()
		for i in gn:
			var a: Dictionary = groups[i]["last"]
			var b: Dictionary = groups[(i + 1) % gn]["first"]
			var p := ring[int(b["j"])]
			var jn: Array
			if int(a["s"]) == int(b["s"]):
				# The ring leaves a source and picks it up again at the SAME point, further along: the
				# source pinches or spikes there (stacked or doubled-back corners in converted art).
				jn = _resolve_pinch(int(a["s"]), float(a["qb"]), float(b["qa"]), p)
				if jn.is_empty():
					return {}
			else:
				jn = _resolve(int(a["s"]), float(a["qb"]), int(b["s"]), float(b["qa"]), p)
			stretches[i]["b"] = jn[0]
			stretches[(i + 1) % gn]["a"] = jn[1]
		return {"stretches": stretches}

	## `tr` with every micro-loop at a hand-over cut away, or `tr` itself when its ring is already
	## simple or cannot be repaired (then `build` refuses it, as before). Call it right after `trace`,
	## before any ring is built: it registers junctions, and every side must be split at every junction
	## before the first build or two sides of a seam could split differently.
	##
	## Why: Clipper cuts SAMPLED rings, the rebuild uses the exact curves. Where a target's side and a
	## cutter's run nearly tangent (traced art abutting along almost the same curve), the curves cross
	## again within a hair of the junction Clipper saw -- the sampled chords did not -- and the rebuilt
	## ring loops round a tiny sliver there: not simple, so the whole shape was kept untrimmed (7 of
	## maga56_grid's, 2026-09-27). The true hand-over is the LAST crossing of the two curves near the
	## junction: the stretch before it ends there, the one after starts there, and the loop between
	## (at most UNTANGLE_MAX_AREA) is gone. That crossing is solved and registered like any junction.
	func untangle(tr: Dictionary) -> Dictionary:
		if tr.is_empty() or tr.has("whole"):
			return tr
		var stretches: Array[Dictionary] = []
		for st: Dictionary in (tr["stretches"] as Array[Dictionary]):
			stretches.append(st.duplicate())
		var gn := stretches.size()
		for pass_i in BoundaryStitch.UNTANGLE_PASSES:
			var parts: Array = []
			var all: Array[PackedVector2Array] = []
			for st in stretches:
				var cs := _stretch(int(st["s"]), int(st["dir"]), st["a"], st["b"], float(st["walk"]))
				parts.append(cs)
				all.append_array(cs)
			var sp: SvgSubpath = _subpath(all)["sp"]
			if sp == null:
				return tr
			if RingRefit.is_simple_ring(RingRefit.sample_ring(sp)):
				return tr if pass_i == 0 else {"stretches": stretches}
			var fixed := false
			for i in gn:
				if _untangle_at(stretches, parts, i):
					fixed = true
					break
			if not fixed:
				return tr
		return tr

	## Moves hand-over `i` (stretch i -> i + 1) to the last crossing of the two curves within
	## UNTANGLE_RADIUS of it, when the loop that cuts away is at most UNTANGLE_MAX_AREA. True when moved.
	func _untangle_at(stretches: Array[Dictionary], parts: Array, i: int) -> bool:
		var gn := stretches.size()
		var i2 := (i + 1) % gn
		var tail := _near_end(parts[i] as Array[PackedVector2Array], true)
		var head := _near_end(parts[i2] as Array[PackedVector2Array], false)
		if tail.size() < 2 or head.size() < 2:
			return false
		var j := tail[tail.size() - 1]
		var best_b := -1
		var best_a := -1
		var best_x := Vector2.ZERO
		for b in head.size() - 1:
			for a in tail.size() - 1:
				var x := BoundaryStitch._crossing(tail[a], tail[a + 1], head[b], head[b + 1])
				if x.is_empty() or x[0].distance_to(j) <= BoundaryStitch.JOIN_EPS:
					continue
				if b > best_b or (b == best_b and a < best_a):
					best_b = b
					best_a = a
					best_x = x[0]
		if best_b == -1:
			return false
		var loop := PackedVector2Array([best_x])
		loop.append_array(tail.slice(best_a + 1))
		loop.append_array(head.slice(1, best_b + 1))
		if absf(TopologyOps.signed_area(loop)) > BoundaryStitch.UNTANGLE_MAX_AREA:
			return false
		var sa := int(stretches[i]["s"])
		var sb := int(stretches[i2]["s"])
		var seed_a := _nearest_side_t(sa, best_x)
		var seed_b := _nearest_side_t(sb, best_x)
		if seed_a.is_empty() or seed_b.is_empty():
			return false
		var jn := _junction(sa, seed_a, sb, seed_b, best_x)
		var ra: Array[float] = jn[0]
		var rb: Array[float] = jn[1]
		var p: Vector2 = BoundaryStitch._side_eval(sources[sa], int(ra[0]), ra[1])[0]
		if p.distance_to(best_x) > BoundaryStitch.UNTANGLE_RADIUS * 0.1:
			return false  # Newton went to some other crossing
		var sides_a := float((sources[sa]["anchors"] as PackedVector2Array).size())
		var sides_b := float((sources[sb]["anchors"] as PackedVector2Array).size())
		var old_b: Array[float] = stretches[i]["b"]
		var old_a: Array[float] = stretches[i2]["a"]
		var cut_a := fposmod((old_b[0] + old_b[1] - ra[0] - ra[1]) * float(stretches[i]["dir"]), sides_a)
		var cut_b := fposmod((rb[0] + rb[1] - old_a[0] - old_a[1]) * float(stretches[i2]["dir"]), sides_b)
		if cut_a >= float(stretches[i]["walk"]) or cut_b >= float(stretches[i2]["walk"]):
			return false  # it would eat a whole stretch: not a hair at a junction
		stretches[i]["b"] = ra
		stretches[i]["walk"] = float(stretches[i]["walk"]) - cut_a
		stretches[i2]["a"] = rb
		stretches[i2]["walk"] = float(stretches[i2]["walk"]) - cut_b
		return true

	## A stretch's pieces sampled (`RingRefit.sample_ring`'s density) near one end, in walk order: the
	## last pieces up to its end when `at_end`, else the first ones from its start -- pieces are taken
	## until one reaches UNTANGLE_RADIUS from that end.
	func _near_end(cs: Array[PackedVector2Array], at_end: bool) -> PackedVector2Array:
		var out := PackedVector2Array()
		if cs.is_empty():
			return out
		var end: Vector2 = cs[cs.size() - 1][3] if at_end else cs[0][0]
		for k in cs.size():
			var c: PackedVector2Array = cs[cs.size() - 1 - k] if at_end else cs[k]
			var pts := PackedVector2Array([c[0], c[3]]) if c[1] == c[0] and c[2] == c[3] \
				else Bezier.flatten_cubic(c[0], c[1], c[2], c[3], RingRefit.SAMPLE_UNIT)
			if at_end:
				if not out.is_empty():
					pts.resize(pts.size() - 1)
				pts.append_array(out)
				out = pts
			else:
				if not out.is_empty():
					pts = pts.slice(1)
				out.append_array(pts)
			var far: Vector2 = c[0] if at_end else c[3]
			if far.distance_to(end) > BoundaryStitch.UNTANGLE_RADIUS:
				break
		return out

	## [side, t] of the point on source `s`'s sampled boundary nearest `p` (within a bucket), or [].
	func _nearest_side_t(s: int, p: Vector2) -> Array[float]:
		var samples: PackedVector2Array = sources[s]["samples"]
		var n := samples.size()
		var best := INF
		var best_q := -1.0
		var base := _bucket(p)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				for code in (_buckets.get(base + Vector2i(dx, dy), PackedInt64Array()) as PackedInt64Array):
					if code >> 24 != s:
						continue
					var k := code & 0xFFFFFF
					var a := samples[k]
					var b := samples[(k + 1) % n]
					var ab := b - a
					var len2 := ab.length_squared()
					var u := 0.0 if len2 <= 0.0 else clampf((p - a).dot(ab) / len2, 0.0, 1.0)
					var d := p.distance_to(a + ab * u)
					if d < best:
						best = d
						best_q = fposmod(float(k) + u, float(n))
		if best_q < 0.0:
			return []
		return _side_t(s, best_q)

	## How far, in side-parameter units (side + t), a group of segments walks its source -- so `build`
	## can tell an empty stretch (both junctions resolved onto one point) from a full lap, and a tiny
	## stretch whose two junctions came out in the wrong order from a long way round.
	func _walk(g: Dictionary) -> float:
		var s: int = g["first"]["s"]
		var dir: int = g["first"]["dir"]
		var sides := (sources[s]["anchors"] as PackedVector2Array).size()
		var n := (sources[s]["samples"] as PackedVector2Array).size()
		if float(g["span"]) >= float(n) - 1e-6:
			return float(sides)
		var a := _side_t(s, float(g["first"]["qa"]))
		var b := _side_t(s, float(g["last"]["qb"]))
		return fposmod((b[0] + b[1] - a[0] - a[1]) * float(dir), float(sides))

	## A pinch hand-over on ONE source: its two positions `q1` and `q2` are the same point `p`. Each
	## becomes a junction of its own (a side carries one t per junction). [[side, t] at q1, at q2], or
	## [] when the two positions are not one point after all.
	func _resolve_pinch(s: int, q1: float, q2: float, p: Vector2) -> Array:
		if _q_point(s, q1).distance_to(_q_point(s, q2)) > BoundaryStitch.ON_CHORD_EPS:
			return []
		var out: Array = []
		for q in [q1, q2]:
			var at := _side_t(s, q)
			var side := int(at[0])
			var t := at[1]
			var point: Vector2 = BoundaryStitch._side_eval(sources[s], side, t)[0]
			var v := _vertex_near(s, side, t, point)
			if not v.is_empty():
				out.append(_normalized(s, int(v[0]), float(v[1])))
				continue
			var key := _key(s, side)
			var jid := -1
			for id in (_by_side.get(key, PackedInt32Array()) as PackedInt32Array):
				if (_junctions[id]["p"] as Vector2).distance_to(point) <= BoundaryStitch.JOIN_EPS:
					jid = id
					break
			if jid == -1:
				jid = _junctions.size()
				_junctions.append({"p": point, "on": {} as Dictionary[int, float]})
			var on: Dictionary[int, float] = _junctions[jid]["on"]
			if not on.has(key):
				_register(jid, key, t)
			out.append(_normalized(s, side, on[key]))
		return out

	## The source segment j -> j + 1 follows: {"s", "dir", "qa", "qb", "span", "j"}, or {} when none.
	## A candidate continuing `cur` (same source, same direction, picking up where it left off) wins;
	## otherwise the shortest walk, then the lower source index.
	func _follow(ring: PackedVector2Array, locs: Array[Dictionary], j: int, cur: Dictionary) -> Dictionary:
		var m := ring.size()
		var j2 := (j + 1) % m
		var a := ring[j]
		var b := ring[j2]
		var best: Dictionary = {}
		var here: Dictionary = locs[j]
		var there: Dictionary = locs[j2]
		for s: int in here:
			if not there.has(s):
				continue
			var n := (sources[s]["samples"] as PackedVector2Array).size()
			for qa: float in (here[s] as PackedFloat64Array):
				for qb: float in (there[s] as PackedFloat64Array):
					for dir: int in [1, -1]:
						var span := fposmod((qb - qa) * float(dir), float(n))
						if span <= 1e-9 or span > float(n) * 0.5:
							continue
						if not _skipped_on(s, qa, span, dir, a, b):
							continue
						var cand := {"s": s, "dir": dir, "qa": qa, "qb": qb, "span": span, "j": j}
						if not cur.is_empty() and _continues(cur, cand):
							return cand
						if best.is_empty() or span < float(best["span"]) - 1e-12 \
								or (absf(span - float(best["span"])) <= 1e-12 and s < int(best["s"])):
							best = cand
		return best

	## True when segment `b` carries straight on from segment `a` along one source -- from the very
	## position `a` ended at, or across a run of samples all sitting on that one point (a zero-length
	## side: two loop corners stacked on one spot, which converted art has).
	func _continues(a: Dictionary, b: Dictionary) -> bool:
		if int(a["s"]) != int(b["s"]) or int(a["dir"]) != int(b["dir"]):
			return false
		return _gap(a, b) >= 0.0

	## The q distance from where `a` ends to where `b` starts, walking their direction -- 0 when they
	## meet, the zero-length run's length when only stacked samples lie between, -1 otherwise.
	func _gap(a: Dictionary, b: Dictionary) -> float:
		var s: int = a["s"]
		var dir: int = a["dir"]
		var samples: PackedVector2Array = sources[s]["samples"]
		var n := samples.size()
		var qa := float(a["qb"])
		var gap := fposmod((float(b["qa"]) - qa) * float(dir), float(n))
		if gap <= 1e-9 or gap >= float(n) - 1e-9:
			return 0.0
		if gap > float(n) * 0.5:
			return -1.0
		var p := _q_point(s, qa)
		var lo := qa if dir == 1 else qa - gap
		var hi := qa + gap if dir == 1 else qa
		for i in range(floori(lo) + 1, ceili(hi)):
			if samples[posmod(i, n)].distance_to(p) > BoundaryStitch.MATCH_EPS:
				return -1.0
		if _q_point(s, float(b["qa"])).distance_to(p) > BoundaryStitch.MATCH_EPS:
			return -1.0
		return gap

	## The position on source `s`'s sampled boundary at q.
	func _q_point(s: int, q: float) -> Vector2:
		var samples: PackedVector2Array = sources[s]["samples"]
		var n := samples.size()
		var k := posmod(floori(q), n)
		return samples[k].lerp(samples[(k + 1) % n], q - floorf(q))

	## Source `s`'s position q as [side, t], a vertex always as the START of its side (t = 0).
	func _side_t(s: int, q: float) -> Array[float]:
		var src := sources[s]
		var n := (src["samples"] as PackedVector2Array).size()
		var k := posmod(floori(q), n)
		var u: float = q - floorf(q)
		var side: int
		var t: float
		if u <= 1e-12:
			side = (src["side"] as PackedInt32Array)[k]
			t = (src["t"] as PackedFloat64Array)[k]
		else:
			var info := BoundaryStitch._chord(src, k)
			side = int(info.x)
			t = lerpf(info.y, info.z, u)
		return _normalized(s, side, t)

	func _normalized(s: int, side: int, t: float) -> Array[float]:
		var sides := (sources[s]["anchors"] as PackedVector2Array).size()
		if t >= 1.0:
			return [float((side + 1) % sides), 0.0]
		return [float(side % sides), maxf(t, 0.0)]

	static func _key(s: int, side: int) -> int:
		return (s << 20) | side

	## The one junction where source s1 (at q1) hands over to s2 (at q2) -- registered, or reused when
	## already registered by any ring. Returns [[side, t] on s1, [side, t] on s2].
	func _resolve(s1: int, q1: float, s2: int, q2: float, hint: Vector2) -> Array:
		return _junction(s1, _side_t(s1, q1), s2, _side_t(s2, q2), hint)

	## `_resolve` from [side, t] seeds on each source rather than q positions.
	func _junction(s1: int, at1: Array[float], s2: int, at2: Array[float], hint: Vector2) -> Array:
		# Solve the pair in ONE canonical order, so every ring crossing here gets the same numbers.
		var swap := _key(s2, int(at2[0])) < _key(s1, int(at1[0]))
		var sa := s2 if swap else s1
		var sb := s1 if swap else s2
		var fa := at2 if swap else at1
		var fb := at1 if swap else at2
		var solved := _solve(sa, fa, sb, fb, hint)
		var ra: Array[float] = solved[0]
		var rb: Array[float] = solved[1]
		var p: Vector2 = solved[2]
		var ka := _key(sa, int(ra[0]))
		var kb := _key(sb, int(rb[0]))
		var jid := _find(ka, kb, p)
		if jid == -1:
			jid = _junctions.size()
			_junctions.append({"p": p, "on": {} as Dictionary[int, float]})
		var j := _junctions[jid]
		var on: Dictionary[int, float] = j["on"]
		for pair: Array in [[ka, ra], [kb, rb]]:
			var key: int = pair[0]
			var at: Array[float] = pair[1]
			if on.has(key):
				at[1] = on[key]  # an existing t wins, so every stretch ends on the SAME split
				continue
			_register(jid, key, at[1])
		return [rb if swap else ra, ra if swap else rb]

	func _find(ka: int, kb: int, p: Vector2) -> int:
		for key in [ka, kb]:
			for jid in (_by_side.get(key, PackedInt32Array()) as PackedInt32Array):
				if (_junctions[jid]["p"] as Vector2).distance_to(p) <= BoundaryStitch.JOIN_EPS:
					return jid
		return -1

	## Newton on the two sides from the seeds; a crossing within JOIN_EPS of a vertex IS that vertex.
	## Returns [[side, t] on sa, [side, t] on sb, point].
	func _solve(sa: int, fa: Array[float], sb: int, fb: Array[float], hint: Vector2) -> Array:
		var side_a := int(fa[0])
		var side_b := int(fb[0])
		var ta := fa[1]
		var tb := fb[1]
		var src_a := sources[sa]
		var src_b := sources[sb]
		var ok := false
		for it in BoundaryStitch.NEWTON_ITERS:
			var ea := BoundaryStitch._side_eval(src_a, side_a, ta)
			var eb := BoundaryStitch._side_eval(src_b, side_b, tb)
			var r := ea[0] - eb[0]
			if r.length() <= 1e-7:
				ok = true
				break
			var da := ea[1]
			var db := -eb[1]
			var det := float(da.x) * float(db.y) - float(da.y) * float(db.x)
			if absf(det) <= 1e-14:
				break
			# Solve [da db] [dta dtb]^T = -r.
			var dta := (-float(r.x) * float(db.y) + float(r.y) * float(db.x)) / det
			var dtb := (-float(da.x) * float(r.y) + float(da.y) * float(r.x)) / det
			ta = clampf(ta + dta, 0.0, 1.0)
			tb = clampf(tb + dtb, 0.0, 1.0)
		var pa: Vector2 = BoundaryStitch._side_eval(src_a, side_a, ta)[0]
		var pb: Vector2 = BoundaryStitch._side_eval(src_b, side_b, tb)[0]
		if not ok and pa.distance_to(pb) > BoundaryStitch.NEWTON_ACCEPT:
			# No clean crossing (tangent, or one running off its side): keep Clipper's crossing, placed
			# on each curve by its seed.
			ta = fa[1]
			tb = fb[1]
			pa = BoundaryStitch._side_eval(src_a, side_a, ta)[0]
		var p := pa
		# A vertex stays exactly where it is -- snapping onto it rather than splitting next to it.
		var va := _vertex_near(sa, side_a, ta, p)
		var vb := _vertex_near(sb, side_b, tb, p)
		if not va.is_empty():
			p = va[2]
			side_a = int(va[0])
			ta = va[1]
		elif not vb.is_empty():
			p = vb[2]
		if not vb.is_empty():
			side_b = int(vb[0])
			tb = vb[1]
		return [_normalized(sa, side_a, ta), _normalized(sb, side_b, tb), p]

	## [side, 0.0, vertex position] when `p` (at `t` along `side`) is within JOIN_EPS of that side's
	## start or end vertex, else [].
	func _vertex_near(s: int, side: int, t: float, p: Vector2) -> Array:
		var anchors: PackedVector2Array = sources[s]["anchors"]
		var sides := anchors.size()
		var start := anchors[side]
		var end := anchors[(side + 1) % sides]
		if p.distance_to(start) <= BoundaryStitch.JOIN_EPS or t <= 0.0:
			return [float(side), 0.0, start]
		if p.distance_to(end) <= BoundaryStitch.JOIN_EPS or t >= 1.0:
			return [float((side + 1) % sides), 0.0, end]
		return []

	# --- build ---------------------------------------------------------------------------------

	## A trace as its subpath: every stretch as its source's own pieces, split at every junction
	## registered on the sides it runs along. Null when it does not come back SIMPLE
	## (`RingRefit.is_simple_ring`, the renderer's own test) -- except a whole source ring, which is
	## that face's own loop verbatim and draws exactly as the face already does. A ring of only two
	## pieces (a lens between two curves) has one of them split in half -- preferring a piece of a
	## source in `own`, the shape being rebuilt, so a seam stays one piece on both sides -- since a
	## face needs three corners.
	func build(tr: Dictionary, own: Dictionary = {}) -> SvgSubpath:
		return build_tagged(tr, own)["sp"]

	## `build`, plus which source each side of the result is a piece of: {"sp": SvgSubpath (null
	## exactly when `build` returns null), "src": PackedInt32Array (per side i, anchor i -> i + 1, its
	## index into `sources`)}. ShapeSubtract reads it to outline only the edges a trim CREATES -- the
	## sides a cutter donated -- never the target's own kept sides or a hole split's cut lines.
	func build_tagged(tr: Dictionary, own: Dictionary = {}) -> Dictionary:
		var curves: Array[PackedVector2Array] = []
		var tags := PackedInt32Array()
		var whole := tr.has("whole")
		if whole:
			var s: int = tr["whole"]
			var sides := (sources[s]["anchors"] as PackedVector2Array).size()
			var fwd: Array[PackedVector2Array] = []
			for side in sides:
				fwd.append_array(_table(s, side)["curves"] as Array[PackedVector2Array])
			curves = fwd if int(tr["dir"]) == 1 else _reversed(fwd)
			for c in curves:
				tags.append(s)
		else:
			for st: Dictionary in (tr["stretches"] as Array[Dictionary]):
				var cs := _stretch(int(st["s"]), int(st["dir"]), st["a"], st["b"], float(st["walk"]))
				curves.append_array(cs)
				for c in cs:
					tags.append(int(st["s"]))
		var built := _subpath(curves, tags, own)
		var sp: SvgSubpath = built["sp"]
		if sp == null or sp.anchors.size() < 3:
			return {"sp": null, "src": PackedInt32Array()}
		if not whole and not RingRefit.is_simple_ring(RingRefit.sample_ring(sp)):
			return {"sp": null, "src": PackedInt32Array()}
		return built

	## Source `s` from `a` to `b` ([side, t] each) walking in `dir`, as pieces in walk order. `walk` is
	## how far the trace itself walked (side-parameter units): when the two junctions sit on one point,
	## or noise put them in the wrong order, it decides between nothing and a full lap.
	func _stretch(s: int, dir: int, a: Array[float], b: Array[float], walk: float) -> Array[PackedVector2Array]:
		var sides := float((sources[s]["anchors"] as PackedVector2Array).size())
		var d := fposmod((b[0] + b[1] - a[0] - a[1]) * float(dir), sides)
		var full := false
		if absf(d - walk) > sides * 0.5:
			if walk < sides * 0.5:
				return []  # a tiny stretch whose junctions came out reversed: nothing to walk
			full = true
		elif d <= 1e-9 or d >= sides - 1e-9:
			if walk <= sides * 0.5:
				return []  # both junctions on one point
			full = true
		if dir == -1:
			return _reversed(_forward(s, b, a, full))
		return _forward(s, a, b, full)

	func _forward(s: int, a: Array[float], b: Array[float], full: bool) -> Array[PackedVector2Array]:
		var sides := (sources[s]["anchors"] as PackedVector2Array).size()
		var out: Array[PackedVector2Array] = []
		var side := int(a[0])
		var lo := a[1]
		var end_side := int(b[0])
		var end_t := b[1]
		var first := true
		for guard in sides + 1:
			var last := side == end_side and (not first or (end_t > lo and not full))
			var hi := end_t if last else 1.0
			var tab := _table(s, side)
			var ts: PackedFloat64Array = tab["ts"]
			var cs: Array[PackedVector2Array] = tab["curves"]
			for i in cs.size():
				if ts[i] >= lo - 1e-12 and ts[i + 1] <= hi + 1e-12:
					out.append(cs[i])
			if last:
				break
			side = (side + 1) % sides
			lo = 0.0
			first = false
		return out

	## Side `side` of source `s` split at every junction registered on it: {"ts" (0 first, 1 last),
	## "curves" (one per interval, [p0, c0, c1, p1] in walk direction, ends ON the vertex/junction
	## points exactly)}.
	func _table(s: int, side: int) -> Dictionary:
		var key := _key(s, side)
		if _tables.has(key):
			return _tables[key]
		var src := sources[s]
		var anchors: PackedVector2Array = src["anchors"]
		var canon := _canon(key)
		if not canon.is_empty():
			# A twin: its canonical side's very pieces (reversed when walked the other way), ends pinned
			# to this side's own vertices -- so both sides of the seam are one set of curves.
			var ck: int = canon[0]
			var ct := _table(ck >> 20, ck & 0xFFFFF)
			var cts: PackedFloat64Array = ct["ts"]
			var ccs: Array[PackedVector2Array] = ct["curves"]
			var tts := PackedFloat64Array()
			var tcs: Array[PackedVector2Array] = []
			if bool(canon[1]):
				for i in range(cts.size() - 1, -1, -1):
					tts.append(1.0 - cts[i])
				tcs = _reversed(ccs)
			else:
				tts = cts.duplicate()
				for c in ccs:
					tcs.append(c.duplicate())
			tts[0] = 0.0
			tts[tts.size() - 1] = 1.0
			var first := tcs[0]  # a packed array out of an Array is a copy: write, then store back
			first[0] = anchors[side]
			tcs[0] = first
			var last := tcs[tcs.size() - 1]
			last[3] = anchors[(side + 1) % anchors.size()]
			tcs[tcs.size() - 1] = last
			var twin := {"ts": tts, "curves": tcs}
			_tables[key] = twin
			return twin
		var pairs: Array[Array] = []
		for jid in (_by_side.get(key, PackedInt32Array()) as PackedInt32Array):
			var t: float = (_junctions[jid]["on"] as Dictionary)[key]
			if t > 0.0 and t < 1.0:
				pairs.append([t, _junctions[jid]["p"]])
		pairs.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) < float(y[0]))
		var ts := PackedFloat64Array([0.0])
		var pts := PackedVector2Array([anchors[side]])
		for pr in pairs:
			ts.append(float(pr[0]))
			pts.append(pr[1])
		ts.append(1.0)
		pts.append(anchors[(side + 1) % anchors.size()])
		var curves: Array[PackedVector2Array] = []
		var straight := (src["straight"] as PackedByteArray)[side] == 1
		for i in ts.size() - 1:
			var c := BoundaryStitch._sub_curve(src, side, ts[i], ts[i + 1])
			if straight:
				c = PackedVector2Array([pts[i], pts[i], pts[i + 1], pts[i + 1]])
			else:
				c[0] = pts[i]
				c[3] = pts[i + 1]
			curves.append(c)
		var tab := {"ts": ts, "curves": curves}
		_tables[key] = tab
		return tab

	## A surviving face's side `side` of source `s`, split at its junctions: {"points" (interior, walk
	## order), "curves" (points.size() + 1 pieces)} -- the same numbers `build` uses for any stretch
	## along it -- or {} when nothing is registered inside it.
	func side_split(s: int, side: int) -> Dictionary:
		var tab := _table(s, side)
		var ts: PackedFloat64Array = tab["ts"]
		if ts.size() <= 2:
			return {}
		var cs: Array[PackedVector2Array] = tab["curves"]
		var pts := PackedVector2Array()
		for i in range(1, cs.size()):
			pts.append(cs[i][0])
		return {"points": pts, "curves": cs}

	## Every side of source `s` split at its junctions (`_table`), as one list of pieces [p0, c0, c1,
	## p1] in walk order -- the same pieces `build` uses.
	func pieces(s: int) -> Array[PackedVector2Array]:
		var out: Array[PackedVector2Array] = []
		for side in (sources[s]["anchors"] as PackedVector2Array).size():
			out.append_array(_table(s, side)["curves"] as Array[PackedVector2Array])
		return out

	## The sides of source `s` with at least one junction registered strictly inside them.
	func split_sides(s: int) -> PackedInt32Array:
		var out := PackedInt32Array()
		var sides := (sources[s]["anchors"] as PackedVector2Array).size()
		for side in sides:
			for jid in (_by_side.get(_key(s, side), PackedInt32Array()) as PackedInt32Array):
				var t: float = (_junctions[jid]["on"] as Dictionary)[_key(s, side)]
				if t > 0.0 and t < 1.0:
					out.append(side)
					break
		return out

	static func _reversed(cs: Array[PackedVector2Array]) -> Array[PackedVector2Array]:
		var out: Array[PackedVector2Array] = []
		for i in range(cs.size() - 1, -1, -1):
			var c := cs[i]
			out.append(PackedVector2Array([c[3], c[2], c[1], c[0]]))
		return out

	## Consecutive pieces as one closed subpath -- anchors at each piece's start, handles to its own
	## controls (zero for a straight piece). A piece shorter than JOIN_EPS is dropped; two pieces left
	## become three (see `build`). Returns {"sp": SvgSubpath or null, "src": each kept piece's tag}.
	static func _subpath(cs: Array[PackedVector2Array], tags: PackedInt32Array = PackedInt32Array(),
			own: Dictionary = {}) -> Dictionary:
		var kept: Array[PackedVector2Array] = []
		var kept_tags := PackedInt32Array()
		for i in cs.size():
			var c := cs[i]
			if c[0].distance_to(c[3]) <= BoundaryStitch.JOIN_EPS \
					and c[1].distance_to(c[0]) <= BoundaryStitch.JOIN_EPS \
					and c[2].distance_to(c[3]) <= BoundaryStitch.JOIN_EPS:
				continue
			kept.append(c)
			kept_tags.append(tags[i] if i < tags.size() else -1)
		if kept.size() == 2:
			var at := 1 if own.has(kept_tags[1]) and not own.has(kept_tags[0]) else 0
			var c := kept[at]
			var halves: Array[PackedVector2Array] = []
			if c[1] == c[0] and c[2] == c[3]:
				var mid := c[0].lerp(c[3], 0.5)
				halves = [PackedVector2Array([c[0], c[0], mid, mid]), PackedVector2Array([mid, mid, c[3], c[3]])]
			else:
				halves = [Bezier.cubic_segment(c[0], c[1], c[2], c[3], 0.0, 0.5),
					Bezier.cubic_segment(c[0], c[1], c[2], c[3], 0.5, 1.0)]
			kept.remove_at(at)
			kept.insert(at, halves[1])
			kept.insert(at, halves[0])
			kept_tags.insert(at, kept_tags[at])
		var n := kept.size()
		if n < 3:
			return {"sp": null, "src": PackedInt32Array()}
		var sp := SvgSubpath.new()
		sp.closed = true
		for i in n:
			var c := kept[i]
			var prev := kept[(i - 1 + n) % n]
			sp.add_anchor(c[0], prev[2] - c[0], c[1] - c[0])
		return {"sp": sp, "src": kept_tags}
