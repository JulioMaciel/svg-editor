class_name AnchorReduce
extends RefCounted
## Greedy anchor reduction for a bezier subpath: deletes anchors whose surrounding curve can be
## refit within `tol` of the ORIGINAL artwork, absorbing the detail they carried into the
## neighbouring segments' handles. Pure static geometry -- no tree, no document, no UI.
##
## Factored out of SvgSimplify's own Pass 3 so both asset kinds share ONE implementation: the SVG
## kind drives it through `SvgSimplify._reduce_subpath` (whole-tree cleanup, tolerance in a node's
## local space) and the grid kind through `ShapeSimplify` (one face loop at a time, tolerance in
## grid cells). The RingRefit/SvgWeld._fit_ring precedent -- see .claude/docs/SIMPLIFY.md.
##
## Deliberately NOT BezierFit: that one only ever removes anchors BETWEEN corners it detected
## itself, returns a hand-authored polygon byte-identical through its all-corner fast path, and caps
## the caller's tolerance at 10% of the bbox diagonal. This reducer has none of those -- every
## anchor is a candidate and the tolerance means exactly what it says.

## A handful of candidate handle-length multipliers tried when fitting one cubic over a run of
## removed anchors -- see _best_fit. Not a least-squares refit; a small fixed ladder is enough to
## make the tolerance go several times further than leaving the original handle direction unscaled.
const HANDLE_LADDER_MULT: Array[float] = [1.0, 0.75, 1.25, 1.5, 0.5, 0.25]
const MAX_REDUCE_SWEEPS := 8
## Samples per candidate cubic when measuring deviation. 24 is SvgSimplify's own long-standing
## value; it is a deviation MEASUREMENT density, unrelated to the canvas's own draw sampling.
const DENSE_STEPS := 24


## Greedily removes anchors whose surrounding curve can be refit within `tol` of the ORIGINAL
## artwork -- never against the already-reduced curve, which is what stops error from accumulating
## across repeated removals. Each surviving anchor's "evidence" (the dense original samples the
## segment leaving it now stands in for) grows by concatenation as neighbours fold into it, so a
## later removal is always measured against the full original span it would replace, however many
## anchors that span has already absorbed.
##
## `pinned` holds anchor indices that must survive whatever the tolerance says (the grid kind uses
## it for a vertex shared with another shape, or carrying an explicit vertex colour). Pass an empty
## dictionary to consider every anchor.
##
## `seed_tangents` decides what happens to a STRAIGHT run. Off (the SVG kind, and the historical
## behaviour): a zero handle stays zero at every ladder multiplier, so a straight run can only
## collapse to a straight chord. On (the grid kind): a zero handle is replaced by the evidence's own
## end tangent, so a shape authored entirely out of straight edges -- which every grid polygon is --
## can grow real bows and reduce far further than a chord-only collapse allows. This is the whole
## difference between "Simplify turns a 48-gon into a 12-gon" and "into four cubics".
##
## `sp` is never mutated. Returns
## `{"keep": PackedInt32Array, "in_handles": PackedVector2Array, "out_handles": PackedVector2Array,
##   "changed": bool}` -- `keep` is ascending source anchor indices, and the two handle arrays are
## parallel to `keep` (NOT to `sp.anchors`), already carrying the widened handles. A survivor's
## POSITION is never touched, which is what lets the grid caller keep the vertex it came from.
static func reduce(sp: SvgSubpath, tol: float, pinned: Dictionary[int, bool] = {},
		seed_tangents: bool = false) -> Dictionary:
	var n := sp.anchors.size()
	var min_n := 3 if sp.closed else 2
	var unchanged := _all_of(sp)
	if n <= min_n or tol <= 0.0:
		return unchanged

	var orig_anchors := sp.anchors.duplicate()
	var orig_in := sp.in_handles.duplicate()
	var orig_out := sp.out_handles.duplicate()
	var seg_count := sp.segment_count()

	var alive: Array[bool] = []
	alive.resize(n)
	for i in n:
		alive[i] = true
	var covered: Dictionary[int, PackedVector2Array] = {}
	for s in seg_count:
		var a := s
		var b := (s + 1) % n
		covered[s] = _dense_cubic(orig_anchors[a], orig_anchors[a] + orig_out[a],
			orig_anchors[b] + orig_in[b], orig_anchors[b], DENSE_STEPS)
	var out_ov: Dictionary[int, Vector2] = {}
	var in_ov: Dictionary[int, Vector2] = {}

	var changed := false
	var alive_count := n
	var start := 0 if sp.closed else 1
	var stop := n if sp.closed else n - 1
	for _sweep in MAX_REDUCE_SWEEPS:
		var removed_any := false
		for i in range(start, stop):
			if alive_count <= min_n or not alive[i]:
				continue
			if pinned.has(i):
				continue
			var prev := _prev_alive(alive, i, n, sp.closed)
			var next := _next_alive(alive, i, n, sp.closed)
			if prev == -1 or next == -1 or prev == next:
				continue
			if not covered.has(prev) or not covered.has(i):
				continue
			var p0 := orig_anchors[prev]
			var p3 := orig_anchors[next]
			var out_prev: Vector2 = out_ov.get(prev, orig_out[prev])
			var in_next: Vector2 = in_ov.get(next, orig_in[next])
			var evidence := _join(covered[prev], covered[i])
			var fit := _best_fit(p0, out_prev, in_next, p3, orig_anchors[i], evidence, tol,
				seed_tangents)
			if fit.is_empty():
				continue
			alive[i] = false
			alive_count -= 1
			out_ov[prev] = (fit["c0"] as Vector2) - p0
			in_ov[next] = (fit["c1"] as Vector2) - p3
			covered.erase(i)
			covered[prev] = evidence
			removed_any = true
			changed = true
		if not removed_any:
			break

	if not changed:
		return unchanged
	var keep := PackedInt32Array()
	var new_in := PackedVector2Array()
	var new_out := PackedVector2Array()
	for i in n:
		if alive[i]:
			keep.append(i)
			new_in.append(in_ov.get(i, orig_in[i]))
			new_out.append(out_ov.get(i, orig_out[i]))
	return {"keep": keep, "in_handles": new_in, "out_handles": new_out, "changed": true}


## The "nothing was removed" result: every anchor kept, handles verbatim.
static func _all_of(sp: SvgSubpath) -> Dictionary:
	var keep := PackedInt32Array()
	for i in sp.anchors.size():
		keep.append(i)
	return {
		"keep": keep,
		"in_handles": sp.in_handles.duplicate(),
		"out_handles": sp.out_handles.duplicate(),
		"changed": false,
	}


## Tries a small ladder of handle-length multipliers (scaled by how much longer the merged chord is
## than the sub-segment it replaces, on each side independently) and keeps whichever candidate cubic
## stays closest to `evidence`. Handles of zero stay zero at every multiplier, which is what makes a
## collinear straight run collapse through this exact same path with no separate case.
static func _best_fit(p0: Vector2, out_prev: Vector2, in_next: Vector2, p3: Vector2,
		removed_anchor: Vector2, evidence: PackedVector2Array, tol: float,
		seed_tangents: bool = false) -> Dictionary:
	if evidence.is_empty():
		return {}
	var chord_len := p0.distance_to(p3)
	var d0 := p0.distance_to(removed_anchor)
	var d1 := removed_anchor.distance_to(p3)
	var ratio0 := clampf(chord_len / d0, 0.1, 4.0) if d0 > 1e-6 else 1.0
	var ratio1 := clampf(chord_len / d1, 0.1, 4.0) if d1 > 1e-6 else 1.0
	var dir0 := out_prev
	var dir1 := in_next
	# A straight run has nothing to widen. Seeding each end with the evidence's own tangent, at the
	# classic chord/3 length, gives the ladder below something to scale -- the ratios are dropped to
	# 1.0 on a seeded end because that length is already expressed relative to this chord.
	if seed_tangents and evidence.size() >= 2:
		var last := evidence.size() - 1
		if dir0.length_squared() < 1e-12:
			dir0 = (evidence[1] - evidence[0]).normalized() * (chord_len / 3.0)
			ratio0 = 1.0
		if dir1.length_squared() < 1e-12:
			dir1 = (evidence[last - 1] - evidence[last]).normalized() * (chord_len / 3.0)
			ratio1 = 1.0
	var best_dev := INF
	var best_c0 := p0
	var best_c1 := p3
	var found := false
	for mult in HANDLE_LADDER_MULT:
		var c0 := p0 + dir0 * (ratio0 * mult)
		var c1 := p3 + dir1 * (ratio1 * mult)
		var dense := _dense_cubic(p0, c0, c1, p3, DENSE_STEPS)
		var dev := _max_deviation(evidence, dense)
		if dev < best_dev:
			best_dev = dev
			best_c0 = c0
			best_c1 = c1
			found = true
	if found and best_dev <= tol:
		return {"c0": best_c0, "c1": best_c1}
	return {}


static func _dense_cubic(p0: Vector2, c0: Vector2, c1: Vector2, p3: Vector2, steps: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(steps + 1)
	for i in steps + 1:
		pts[i] = Bezier.cubic_point(p0, c0, c1, p3, float(i) / float(steps))
	return pts


## Max, over every point of `evidence`, of its distance to the closest point on polyline `candidate`.
static func _max_deviation(evidence: PackedVector2Array, candidate: PackedVector2Array) -> float:
	var worst := 0.0
	for p in evidence:
		var best := INF
		if candidate.size() == 1:
			best = p.distance_to(candidate[0])
		for i in range(candidate.size() - 1):
			var c := Geometry2D.get_closest_point_to_segment(p, candidate[i], candidate[i + 1])
			best = minf(best, p.distance_to(c))
		worst = maxf(worst, best)
	return worst


static func _join(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var out := a.duplicate()
	out.append_array(b)
	return out


static func _prev_alive(alive: Array[bool], i: int, n: int, closed: bool) -> int:
	var j := i - 1
	while true:
		if j < 0:
			if not closed:
				return -1
			j = n - 1
		if j == i:
			return -1
		if alive[j]:
			return j
		j -= 1
	return -1  # unreachable -- the loop above only exits via return


static func _next_alive(alive: Array[bool], i: int, n: int, closed: bool) -> int:
	var j := i + 1
	while true:
		if j >= n:
			if not closed:
				return -1
			j = 0
		if j == i:
			return -1
		if alive[j]:
			return j
		j += 1
	return -1  # unreachable -- the loop above only exits via return
