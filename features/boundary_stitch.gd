class_name BoundaryStitch
extends RefCounted
## Rebuilds a boolean-op result ring as a curved loop that keeps its SOURCE shapes' own boundary
## EXACTLY wherever the result still runs along it, and only approximates the new stretches the cut
## made. Pure: rings and loop data in, an SvgSubpath out (null when it cannot).
##
## Why: a boolean op runs on sampled rings (Clipper has no curves), and refitting the WHOLE result
## ring back to cubics (`RingRefit.fit_ring`) and snapping it to the 0.1 grid moves every edge the cut
## never touched -- by up to the fit tolerance plus half a grid step. For Subtract Z, whose contract is
## "the art renders identically", that drift was most of the damage: on maga5.5_grid a trim changed
## ~2200 pixels at 16 px per cell even with nothing dropped, the face and hair edges visibly jaggy
## (2026-09-24). Here an untouched stretch keeps the source's own vertex positions and curve
## handles -- split exactly (`Bezier.cubic_segment`) where the cut enters and leaves it -- so nothing
## visible moves.
##
## A result point is recognised as a source sample by position: Clipper hands its output back rounded
## to 1e-5 (Godot's Clipper2 precision), so a sample comes back within ~5e-6 of itself. A run of
## result points matching consecutive samples of one source ring (either direction; a few skipped
## samples tolerated, since Clipper may drop a collinear point) is an ORIGINAL stretch; everything
## else is a CUT stretch. The point just before and after a run is where the cut crosses the source
## boundary -- a junction, placed on the source curve by its position along that sample chord.
##
## Cut stretches and junctions are the caller's to keep invisible: Subtract Z cuts with each front
## shape shrunk by an underlap, so every cut stretch runs under a front shape and its junctions sit
## that far inside it. Cut stretches are simplified (Ramer-Douglas-Peucker at `cut_eps`) and snapped to
## the 0.1 grid; junctions go onto the finer 0.01 grid (JUNCTION_PER_CELL), since moving one tilts the
## kept source segment it ends; original anchors keep their own positions.

## Two points closer than this (cells) are one point -- see the class doc on Clipper's rounding.
const MATCH_EPS := 2e-5
## Hash buckets per cell for the match lookup (a bucket is wider than MATCH_EPS, neighbours checked).
const HASH_PER_CELL := 1e4
## Source samples a run may skip between two matched result points (Clipper dropping a collinear one).
const MAX_GAP := 3
## A result point this close to a source chord lies ON it (a junction), cells.
const ON_CHORD_EPS := 1e-4
## Grid a JUNCTION snaps to, steps per cell: 0.01, LayerBorder's own resolution and Subtract's finer
## fallback grid. Not the 0.1 grid: a junction ends a kept segment of the source, and moving it tilts
## that whole segment -- including the part of it that shows, up to ~1 px at 16 px per cell along a
## grass blade crossing another one (2026-09-24). At 0.01 the tilt is a tenth of that.
const JUNCTION_PER_CELL := 100.0


## One source ring: a face loop sampled EXACTLY as FaceBoundarySampler.face_polygon samples it, with
## each sample's provenance. Returns {"anchors", "c0", "c1" (PackedVector2Array, per side i: the side
## loop[i] -> loop[i + 1] as an absolute cubic, in walk direction), "straight" (PackedByteArray),
## "samples" (PackedVector2Array), "side" (PackedInt32Array), "t" (PackedFloat64Array, along the side
## in walk direction)}.
static func source(doc: AssetDocument, loop: PackedInt32Array) -> Dictionary:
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
	return {"anchors": anchors, "c0": c0, "c1": c1, "straight": straight, "samples": samples,
		"side": side, "t": ts}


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


## `ring` (a Clipper result ring) rebuilt over `sources` -- see the class doc. `per_cell` is the grid
## new anchors snap to (10 = the 0.1 grid), `cut_eps` the simplification tolerance for cut stretches.
## Null when the rebuilt loop has fewer than 3 anchors or does not come back simple
## (`RingRefit.is_simple_ring`, the renderer's own test); the caller then falls back.
static func stitch(ring: PackedVector2Array, sources: Array[Dictionary], per_cell: float,
		cut_eps: float) -> SvgSubpath:
	var m := ring.size()
	if m < 3:
		return null
	var matches := _matches(ring, sources)
	var runs := _runs(matches, sources, m)
	var sp := SvgSubpath.new()
	sp.closed = true
	if runs.is_empty():
		_append_cut(sp, _cyclic(ring, 0, m), cut_eps, per_cell, true)
	elif runs.size() == 1 and (runs[0]["js"] as PackedInt32Array).size() >= m:
		_append_whole(sp, sources[int(runs[0]["s"])], int(runs[0]["dir"]))
	else:
		_assemble(sp, ring, runs, sources, per_cell, cut_eps)
	sp = _dedupe(sp)
	if sp.anchors.size() < 3:
		return null
	if not RingRefit.is_simple_ring(RingRefit.sample_ring(sp)):
		return null
	return sp


# --- matching ------------------------------------------------------------------------------------

## Per result point, every source sample it coincides with, encoded s * 2^24 + k.
static func _matches(ring: PackedVector2Array, sources: Array[Dictionary]) -> Array[PackedInt32Array]:
	var table: Dictionary[Vector2i, PackedInt32Array] = {}
	for s in sources.size():
		var samples: PackedVector2Array = sources[s]["samples"]
		for k in samples.size():
			var key := _key(samples[k])
			if not table.has(key):
				table[key] = PackedInt32Array()
			var list: PackedInt32Array = table[key]
			list.append((s << 24) | k)
			table[key] = list
	var out: Array[PackedInt32Array] = []
	for p in ring:
		var found := PackedInt32Array()
		var base := _key(p)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var bucket: PackedInt32Array = table.get(base + Vector2i(dx, dy), PackedInt32Array())
				for code in bucket:
					var sa: PackedVector2Array = sources[code >> 24]["samples"]
					if sa[code & 0xFFFFFF].distance_to(p) <= MATCH_EPS:
						found.append(code)
		out.append(found)
	return out


static func _key(p: Vector2) -> Vector2i:
	return Vector2i(roundi(p.x * HASH_PER_CELL), roundi(p.y * HASH_PER_CELL))


## Maximal runs of result points that follow one source ring sample by sample:
## [{"s": int, "dir": +1/-1, "js": PackedInt32Array (result indices), "ks": PackedInt32Array}], in
## result order starting after an unmatched point (so no run straddles the wrap). A lone match is no
## run -- a cutter vertex can land on a source sample by coincidence.
static func _runs(matches: Array[PackedInt32Array], sources: Array[Dictionary], m: int) -> Array[Dictionary]:
	var start := -1
	for j in m:
		if matches[j].is_empty():
			start = j
			break
	var runs: Array[Dictionary] = []
	var all_matched := start == -1
	if all_matched:
		# Every point matched: the ring is one source ring intact, or several runs meeting at samples.
		start = 0
	var cur: Dictionary = {}
	for step in m:
		var j := (start + step) % m
		var codes := matches[j]
		if not cur.is_empty() and _extend(cur, codes, sources):
			# Read, append, write back: a packed array out of a Dictionary is a copy.
			var js: PackedInt32Array = cur["js"]
			js.append(j)
			cur["js"] = js
			continue
		if not cur.is_empty() and (cur["js"] as PackedInt32Array).size() >= 2:
			runs.append(cur)
		cur = {}
		if not codes.is_empty():
			cur = {"s": codes[0] >> 24, "dir": 0, "js": PackedInt32Array([j]),
				"ks": PackedInt32Array([codes[0] & 0xFFFFFF])}
	if not cur.is_empty() and (cur["js"] as PackedInt32Array).size() >= 2:
		runs.append(cur)
	if all_matched:
		_merge_wrap(runs, sources)
	return runs


## With every result point matched the scan had to start at index 0, which may fall INSIDE a run --
## an intact source ring would then come back as two runs meeting at the wrap. Rejoins them when the
## last run carries straight on into the first one.
static func _merge_wrap(runs: Array[Dictionary], sources: Array[Dictionary]) -> void:
	if runs.size() < 2:
		return
	var last: Dictionary = runs[runs.size() - 1]
	var first: Dictionary = runs[0]
	if int(last["s"]) != int(first["s"]) or int(last["dir"]) != int(first["dir"]):
		return
	var n := (sources[int(last["s"])]["samples"] as PackedVector2Array).size()
	var lk: PackedInt32Array = last["ks"]
	var fk: PackedInt32Array = first["ks"]
	var dir: int = last["dir"]
	var continues := false
	for g in range(1, MAX_GAP + 2):
		if (int(lk[lk.size() - 1]) + dir * g + n * 2) % n == int(fk[0]):
			continues = true
			break
	if not continues:
		return
	var js: PackedInt32Array = last["js"]
	js.append_array(first["js"])
	lk.append_array(fk)
	runs[0] = {"s": last["s"], "dir": dir, "js": js, "ks": lk}
	runs.remove_at(runs.size() - 1)


## True (and `run` extended) when one of `codes` continues `run` along its source in its direction
## (setting the direction on the run's second point).
static func _extend(run: Dictionary, codes: PackedInt32Array, sources: Array[Dictionary]) -> bool:
	var s: int = run["s"]
	var n: int = (sources[s]["samples"] as PackedVector2Array).size()
	var ks: PackedInt32Array = run["ks"]
	var last := int(ks[ks.size() - 1])
	var dir: int = run["dir"]
	for code in codes:
		if (code >> 24) != s:
			continue
		var k := code & 0xFFFFFF
		var dirs: Array[int] = [dir]
		if dir == 0:
			dirs = [1, -1]
		for g in range(1, MAX_GAP + 2):
			for d in dirs:
				if (last + d * g + n * 2) % n == k:
					run["dir"] = d
					ks.append(k)
					run["ks"] = ks
					return true
	return false


# --- assembly ------------------------------------------------------------------------------------

## The whole loop: every run's source stretch (junction to junction), and between two runs the cut
## stretch of result points that belong to neither.
static func _assemble(sp: SvgSubpath, ring: PackedVector2Array, runs: Array[Dictionary],
		sources: Array[Dictionary], per_cell: float, cut_eps: float) -> void:
	var m := ring.size()
	var ends: Array[Dictionary] = []  # per run: {"in": junction, "out": junction}
	for run in runs:
		ends.append({"in": _junction(ring, run, sources, true), "out": _junction(ring, run, sources, false)})
	for r in runs.size():
		var run := runs[r]
		var src := sources[int(run["s"])]
		var jin: Dictionary = ends[r]["in"]
		var jout: Dictionary = ends[r]["out"]
		_append_stretch(sp, src, int(run["dir"]), jin, jout, per_cell)
		# Cut stretch: the result points strictly between this run's exit and the next run's entry.
		var nxt: Dictionary = ends[(r + 1) % runs.size()]["in"]
		var from := int(jout["j"]) + 1
		var count := ((int(nxt["j"]) - int(jout["j"]) - 1) % m + m) % m
		if int(jout["j"]) == int(nxt["j"]):
			count = 0
		var cut := PackedVector2Array([sp.anchors[sp.anchors.size() - 1]])
		for c in count:
			cut.append(ring[(from + c) % m])
		var next_start := _junction_point(sources[int(runs[(r + 1) % runs.size()]["s"])], nxt, per_cell)
		cut.append(next_start)
		_append_cut(sp, cut, cut_eps, per_cell, false)


## Where `run` enters (`entry`) or leaves the source boundary: the result point just outside the run
## when it lies on the adjacent source chord (the cut crossing it), else the run's own end sample.
## {"j": result index it consumes (the run's end when none), "k": forward chord start, "u": fraction}.
static func _junction(ring: PackedVector2Array, run: Dictionary, sources: Array[Dictionary],
		entry: bool) -> Dictionary:
	var m := ring.size()
	var src := sources[int(run["s"])]
	var samples: PackedVector2Array = src["samples"]
	var n := samples.size()
	var dir: int = run["dir"]
	var js: PackedInt32Array = run["js"]
	var ks: PackedInt32Array = run["ks"]
	var end_j := int(js[0]) if entry else int(js[js.size() - 1])
	var end_k := int(ks[0]) if entry else int(ks[ks.size() - 1])
	# The walk runs a -> b along the chord just outside the run.
	var a := (end_k - dir + n) % n if entry else end_k
	var b := end_k if entry else (end_k + dir + n) % n
	var outside_j := (end_j - 1 + m) % m if entry else (end_j + 1) % m
	var p := ring[outside_j]
	var pa := samples[a]
	var pb := samples[b]
	var ab := pb - pa
	var len2 := ab.length_squared()
	var u := 0.0 if len2 <= 0.0 else clampf((p - pa).dot(ab) / len2, 0.0, 1.0)
	var on_chord := len2 > 0.0 and (pa + ab * u).distance_to(p) <= ON_CHORD_EPS
	var walk_u := u if on_chord else (1.0 if entry else 0.0)
	var j := outside_j if on_chord else end_j
	# Forward coordinates: chord k -> k + 1 at fraction fu.
	var fk := a if dir == 1 else b
	var fu := walk_u if dir == 1 else 1.0 - walk_u
	return {"j": j, "k": fk, "u": fu}


## The junction's position on the source curve, snapped onto the junction grid.
static func _junction_point(src: Dictionary, jn: Dictionary, per_cell: float) -> Vector2:
	var st := _side_t(src, int(jn["k"]), float(jn["u"]))
	return RingRefit.snap_point(_side_point(src, int(st.x), st.y), maxf(per_cell, JUNCTION_PER_CELL))


## Appends the source stretch from junction `jin` to `jout` (forward coordinates) walked in `dir`,
## as exact sub-curves of the source's own sides. The first anchor is `jin`'s snapped point; interior
## anchors are the source's own vertices, untouched. The two junction ends move onto the grid while
## the absolute controls next to them stay put (RingRefit.snap_anchors' rule); a straight piece keeps
## zero handles, so it is written back STRAIGHT.
static func _append_stretch(sp: SvgSubpath, src: Dictionary, dir: int, jin: Dictionary, jout: Dictionary,
		per_cell: float) -> void:
	var fa := jin if dir == 1 else jout
	var fb := jout if dir == 1 else jin
	var curves: Array[PackedVector2Array] = []
	for piece in _pieces(src, int(fa["k"]), float(fa["u"]), int(fb["k"]), float(fb["u"])):
		curves.append(_sub_curve(src, int(piece.x), piece.y, piece.z))
	if dir == -1:
		curves.reverse()
		for i in curves.size():
			var c := curves[i]
			curves[i] = PackedVector2Array([c[3], c[2], c[1], c[0]])
	if curves.is_empty():
		if sp.anchors.is_empty():
			sp.add_anchor(_junction_point(src, jin, per_cell))
		return
	var last_i := curves.size() - 1
	var grid := maxf(per_cell, JUNCTION_PER_CELL)
	var start := RingRefit.snap_point(curves[0][0], grid)
	var end := RingRefit.snap_point(curves[last_i][3], grid)
	if sp.anchors.is_empty():
		sp.add_anchor(start)
	var at := sp.anchors.size() - 1
	sp.out_handles[at] = _out_handle(curves[0], sp.anchors[at])
	for i in curves.size():
		var p3 := end if i == last_i else curves[i][3]
		var next_out := Vector2.ZERO if i == last_i else _out_handle(curves[i + 1], p3)
		sp.add_anchor(p3, _in_handle(curves[i], p3), next_out)


## Handle from anchor `p` to curve `c`'s first control -- zero for a straight piece.
static func _out_handle(c: PackedVector2Array, p: Vector2) -> Vector2:
	return Vector2.ZERO if _is_straight(c) else c[1] - p


## Handle from anchor `p` to curve `c`'s second control -- zero for a straight piece.
static func _in_handle(c: PackedVector2Array, p: Vector2) -> Vector2:
	return Vector2.ZERO if _is_straight(c) else c[2] - p


static func _is_straight(c: PackedVector2Array) -> bool:
	return c[1] == c[0] and c[2] == c[3]


## The forward interval chord ka@ua -> chord kb@ub as [side, t_from, t_to] pieces, one per source side
## it crosses (merged across that side's own chords).
static func _pieces(src: Dictionary, ka: int, ua: float, kb: int, ub: float) -> Array[Vector3]:
	var n := (src["samples"] as PackedVector2Array).size()
	var chords := ((kb - ka) % n + n) % n + 1
	if chords == 1 and ub < ua:
		chords = n + 1  # a full lap
	var out: Array[Vector3] = []
	var k := ka
	for c in chords:
		var info := _chord(src, k)
		var u0 := ua if c == 0 else 0.0
		var u1 := ub if c == chords - 1 else 1.0
		var t0 := lerpf(info.y, info.z, u0)
		var t1 := lerpf(info.y, info.z, u1)
		if not out.is_empty() and int(out[out.size() - 1].x) == int(info.x):
			out[out.size() - 1].z = t1
		else:
			out.append(Vector3(info.x, t0, t1))
		k = (k + 1) % n
	var kept: Array[Vector3] = []
	for piece in out:
		if piece.z > piece.y:
			kept.append(piece)
	return kept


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


static func _side_t(src: Dictionary, k: int, u: float) -> Vector2:
	var info := _chord(src, k)
	return Vector2(info.x, lerpf(info.y, info.z, u))


static func _side_point(src: Dictionary, side: int, t: float) -> Vector2:
	var c := _sub_curve(src, side, 0.0, 1.0)
	if t <= 0.0:
		return c[0]
	if t >= 1.0:
		return c[3]
	if (src["straight"] as PackedByteArray)[side] == 1:
		return c[0].lerp(c[3], t)  # a straight side is sampled linearly, not as a cubic
	return Bezier.cubic_point(c[0], c[1], c[2], c[3], t)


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


## Source ring `src` in full, walked in `dir` -- an intact ring, byte for byte its own geometry.
static func _append_whole(sp: SvgSubpath, src: Dictionary, dir: int) -> void:
	var anchors: PackedVector2Array = src["anchors"]
	var n := anchors.size()
	var curves: Array[PackedVector2Array] = []
	for i in n:
		curves.append(_sub_curve(src, i, 0.0, 1.0))
	if dir == -1:
		curves.reverse()
		for i in n:
			var c := curves[i]
			curves[i] = PackedVector2Array([c[3], c[2], c[1], c[0]])
	for i in n:
		var c := curves[i]
		var prev := curves[(i - 1 + n) % n]
		sp.add_anchor(c[0], prev[2] - c[0], c[1] - c[0])


## Appends a cut stretch: `pts` (first = the anchor already at the end of `sp`, last = the next run's
## start, both kept) simplified at `eps`, every new point snapped onto the grid, all straight. With
## `closed` the whole of `pts` is the ring and nothing is already in `sp`.
static func _append_cut(sp: SvgSubpath, pts: PackedVector2Array, eps: float, per_cell: float,
		closed: bool) -> void:
	if closed:
		var n := pts.size()
		if n < 3:
			return
		# Split the ring at its two farthest-apart points so RDP has two fixed ends.
		var far := 0
		var best := -1.0
		for i in n:
			var d := pts[0].distance_squared_to(pts[i])
			if d > best:
				best = d
				far = i
		var a := _rdp(pts.slice(0, far + 1), eps)
		var b_run := pts.slice(far)
		b_run.append(pts[0])
		var b := _rdp(b_run, eps)
		for i in a.size() - 1:
			sp.add_anchor(RingRefit.snap_point(a[i], per_cell))
		for i in b.size() - 1:
			sp.add_anchor(RingRefit.snap_point(b[i], per_cell))
		return
	var simple := _rdp(pts, eps)
	for i in range(1, simple.size() - 1):
		sp.add_anchor(RingRefit.snap_point(simple[i], per_cell))
	var last := simple[simple.size() - 1]
	# The next stretch opens with its own junction anchor; appended here so the loop is closed in
	# order -- `_append_stretch` then only fixes that anchor's out handle.
	sp.add_anchor(last)


## Ramer-Douglas-Peucker: the fewest of `pts` (both ends kept) within `eps` of the polyline.
static func _rdp(pts: PackedVector2Array, eps: float) -> PackedVector2Array:
	var n := pts.size()
	if n <= 2:
		return pts
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var stack: Array[Vector2i] = [Vector2i(0, n - 1)]
	while not stack.is_empty():
		var seg: Vector2i = stack.pop_back()
		var worst := -1.0
		var at := -1
		for i in range(seg.x + 1, seg.y):
			var d := _point_segment(pts[i], pts[seg.x], pts[seg.y])
			if d > worst:
				worst = d
				at = i
		if at != -1 and worst > eps:
			keep[at] = 1
			stack.append(Vector2i(seg.x, at))
			stack.append(Vector2i(at, seg.y))
	var out := PackedVector2Array()
	for i in n:
		if keep[i] == 1:
			out.append(pts[i])
	return out


static func _point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))


## `sp` without consecutive anchors on one point (the closing pair included); where two merge, the
## survivor keeps the first one's in-handle and the second one's out-handle.
static func _dedupe(sp: SvgSubpath) -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = true
	var n := sp.anchors.size()
	for i in n:
		var p := sp.anchors[i]
		var last := out.anchors.size() - 1
		if last >= 0 and out.anchors[last].distance_to(p) <= 1e-6:
			out.out_handles[last] = sp.out_handles[i]
			continue
		out.add_anchor(p, sp.in_handles[i], sp.out_handles[i])
	while out.anchors.size() > 1 and out.anchors[0].distance_to(out.anchors[out.anchors.size() - 1]) <= 1e-6:
		var last := out.anchors.size() - 1
		out.in_handles[0] = out.in_handles[last]
		out.remove_anchor(last)
	return out


static func _cyclic(ring: PackedVector2Array, from: int, count: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for c in count:
		out.append(ring[(from + c) % ring.size()])
	return out
