class_name CurveReduce
extends RefCounted
## Priority-queue anchor reduction for a closed or open bezier subpath -- the grid kind's own
## reducer, replacing AnchorReduce for that kind (AnchorReduce stays SVG-only, see that file).
## Pure static geometry -- no tree, no document, no UI. See .claude/docs/SIMPLIFY.md.
##
## Three things AnchorReduce's index-order greedy sweep got wrong, fixed here:
##
## 1. KINKS -- AnchorReduce widens each surviving vertex's handle independently, per fold, from
##    whatever direction the ladder happened to accept. Here every anchor's tangent direction is
##    computed ONCE, up front, from the ORIGINAL geometry, and never changes as removal proceeds. A
##    SMOOTH anchor's tangent is shared between its in- and out-side fits (so a survivor is
##    G1-continuous by construction); a CORNER anchor keeps its own one-sided in/out tangents
##    unchanged (so a survivor stays sharp).
## 2. ROUNDED CORNERS -- a corner candidate's cost also includes its own shortest adjacent leg
##    length, so a corner between two legs longer than the tolerance can never be removed however
##    cheaply a cubic could stand in for it. See `_cost`.
## 3. ARBITRARY PLACEMENT -- AnchorReduce removes anchors in INDEX order, so survivors land wherever
##    a run of sub-tolerance vertices happened to end. This removes the globally CHEAPEST candidate
##    first (a binary min-heap over every candidate's fit error), so survivors land at genuine
##    curvature extrema and corners, spread by the shape's own detail rather than its vertex order.
##
## Two-phase API so a strength-slider replay is O(removals so far) instead of O(whole reducer):
## `build()` runs the full greedy reduction once, up to `cap`, recording every removal in order with
## a MONOTONE running-max `level` (`level[k] = max(level[k-1], cost[k])`, so `level` is non-decreasing
## by construction even though the popped candidate `cost` itself is not). `at(seq, tol)` then just
## replays the PREFIX of that recorded order whose `level <= tol` -- deterministic, since the alive
## set at step k during replay is identical to the alive set at step k during build (same removals,
## same order). `reduce()` is the one-shot convenience form.
##
## `forbidden` is a set of anchor-INDEX pairs (ShapeSimplify.pair_key) that must never become
## adjacent survivors -- a foreign edge already exists between them, or a sibling face in the same
## plan already claimed that new side. A candidate whose current (prev, next) pair is forbidden
## costs INF, so it is simply never removed while its neighbours are what they are -- the rest of
## the shape still reduces around it. This replaces AnchorReduce-era whole-face rejection
## (ShapeSimplify's old `_hijacks_a_foreign_edge` + RETRY_FRACTIONS-driven `blocked` skip) with a
## single pinned vertex.
##
## Deliberately NOT BezierFit: BezierFit's fitter is tightly coupled to its own recursive run/corner
## bookkeeping (`_Seg`/`_Run`), built for a totally different traversal (corner-to-corner, not
## cheapest-candidate-first). The 2x2 least-squares handle solve here is a small dedicated copy of
## the same textbook system (Graphics Gems I) -- duplicating ~20 lines of linear algebra is far
## simpler and lower-risk than extracting a shared primitive across two very different structures.

## Turn angle (degrees) between an anchor's raw in/out tangent directions past which it is a CORNER
## (kept sharp, one-sided tangents) rather than SMOOTH (blended, shared tangent, G1 by construction).
const CORNER_ANGLE_DEG := 45.0
## Hard ceiling on one candidate's accumulated evidence, AnchorReduce's own MAX_EVIDENCE precedent
## and for the same reason: evidence grows by concatenation as neighbours fold in, so an uncapped
## span would make cost re-evaluation super-linear in the anchor count.
const MAX_EVIDENCE := 128
## Samples per ORIGINAL segment when building the dense evidence a candidate is measured against.
const DENSE_STEPS := 24
## Extra Newton-Raphson reparameterize + re-solve passes per candidate fit, after the first
## chord-length pass -- lets a fit that just misses tolerance resolve against a better
## parameterization before its cost is accepted, without the expense of AnchorReduce's 6-multiplier
## ladder (this fit is a single 2x2 solve per pass, not six).
const NEWTON_PASSES := 2


## One completed reduction run, up to `cap`. `at()` replays a prefix of this; never mutate it.
class Sequence extends RefCounted:
	var n := 0
	var closed := false
	var cap := 0.0
	## Original handle offsets, kept so `at()` needs nothing but this Sequence to answer "no change".
	var orig_in := PackedVector2Array()
	var orig_out := PackedVector2Array()
	## Every anchor whose raw in/out tangents turned sharper than CORNER_ANGLE_DEG -- fixed at build
	## time, from the ORIGINAL geometry, and never re-derived.
	var corner: Dictionary = {}  # int -> true
	## Removal order and its data, all index-parallel, one entry per removed anchor.
	var order := PackedInt32Array()
	var level := PackedFloat32Array()       ## running max cost, non-decreasing by construction
	var removed_prev := PackedInt32Array()  ## this removal's prev, at the moment it was accepted
	var removed_next := PackedInt32Array()
	## New handle for `removed_prev`/`removed_next`, as an OFFSET from that anchor's own position --
	## already in the same relative convention `at()`'s result and SvgSubpath itself use.
	var removed_c_out := PackedVector2Array()
	var removed_c_in := PackedVector2Array()


## Order-independent key for an anchor-index pair -- ShapeSimplify's own `_pair_key` rule, shared so
## a caller can build `forbidden` in the same currency `build()` reads it in.
static func pair_key(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))


## Runs the full greedy reduction up to `cap` (same units as `sp`'s own coordinates) and records
## every removal. `sp` is never mutated. Pass a loose `cap` (e.g. the strength span's own max) to
## build ONCE and replay many tolerances cheaply via `at()`.
static func build(sp: SvgSubpath, pinned: Dictionary = {}, forbidden: Dictionary = {},
		cap: float = INF) -> Sequence:
	var seq := Sequence.new()
	var n := sp.anchors.size()
	seq.n = n
	seq.closed = sp.closed
	seq.cap = cap
	seq.orig_in = sp.in_handles.duplicate()
	seq.orig_out = sp.out_handles.duplicate()
	var min_n := 3 if sp.closed else 2
	if n <= min_n or cap <= 0.0:
		return seq

	var anchors := sp.anchors
	var in_h := sp.in_handles
	var out_h := sp.out_handles

	# --- fixed per-anchor tangents, computed once from the ORIGINAL geometry ---
	var t_in: Array[Vector2] = []
	var t_out: Array[Vector2] = []
	t_in.resize(n)
	t_out.resize(n)
	var start_i := 0 if sp.closed else 1
	var stop_i := n if sp.closed else n - 1
	for i in n:
		if not sp.closed and (i == 0 or i == n - 1):
			seq.corner[i] = true
			t_in[i] = _raw_in_tangent(anchors, in_h, i, (i - 1 + n) % n)
			t_out[i] = _raw_out_tangent(anchors, out_h, i, (i + 1) % n)
			continue
		var prev_i := (i - 1 + n) % n
		var next_i := (i + 1) % n
		var raw_in := _raw_in_tangent(anchors, in_h, i, prev_i)
		var raw_out := _raw_out_tangent(anchors, out_h, i, next_i)
		var is_corner := true
		if raw_in != Vector2.ZERO and raw_out != Vector2.ZERO:
			is_corner = absf(rad_to_deg(raw_in.angle_to(raw_out))) > CORNER_ANGLE_DEG
		if is_corner:
			seq.corner[i] = true
			t_in[i] = raw_in
			t_out[i] = raw_out
		else:
			var blended := raw_in + raw_out
			var dir := blended.normalized() if blended.length_squared() > 1e-12 else raw_out
			t_in[i] = dir
			t_out[i] = dir

	# --- dense evidence per original forward segment, keyed by its LEFT anchor index ---
	var seg_count := sp.segment_count()
	var evidence: Dictionary = {}  # int -> PackedVector2Array
	for s in seg_count:
		var a := s
		var b := (s + 1) % n
		evidence[a] = _dense_segment(anchors[a], anchors[a] + out_h[a], anchors[b] + in_h[b], anchors[b])

	# --- alive doubly-linked list over anchor indices ---
	var prev := PackedInt32Array()
	var next := PackedInt32Array()
	prev.resize(n)
	next.resize(n)
	for i in n:
		prev[i] = (i - 1 + n) % n
		next[i] = (i + 1) % n
	if not sp.closed:
		prev[0] = -1
		next[n - 1] = -1

	var alive: Array[bool] = []
	alive.resize(n)
	alive.fill(true)
	var alive_count := n

	var removable: Array[bool] = []
	removable.resize(n)
	for i in n:
		removable[i] = not pinned.has(i)
		if not sp.closed and (i == 0 or i == n - 1):
			removable[i] = false

	var pending: Dictionary = {}  # int -> {"cost","c0","c1","span"}
	var stamp := PackedInt32Array()
	stamp.resize(n)
	var heap := _Heap.new()

	for i in n:
		if removable[i]:
			_recost(i, prev, next, evidence, t_out, t_in, anchors, seq.corner, forbidden, pending,
				stamp, heap, cap)

	var running_level := 0.0
	while alive_count > min_n:
		var top: Dictionary = {}
		while true:
			var t = heap.pop_min()
			if t == null:
				break
			var ti := int(t["idx"])
			if int(t["stamp"]) == stamp[ti] and alive[ti]:
				top = t
				break
		if top.is_empty():
			break
		var i: int = top["idx"]
		var cost: float = top["cost"]
		if cost > cap:
			break  # the heap's own min -- nothing cheaper remains, and nothing past cap ever will be
		var p: int = prev[i]
		var q: int = next[i]
		if p == -1 or q == -1 or p == q:
			continue
		var acc: Dictionary = pending[i]
		running_level = maxf(running_level, cost)
		alive[i] = false
		alive_count -= 1
		prev[q] = p
		next[p] = q
		evidence[p] = acc["span"]
		evidence.erase(i)

		seq.order.append(i)
		seq.level.append(running_level)
		seq.removed_prev.append(p)
		seq.removed_next.append(q)
		seq.removed_c_out.append((acc["c0"] as Vector2) - anchors[p])
		seq.removed_c_in.append((acc["c1"] as Vector2) - anchors[q])

		stamp[p] += 1
		stamp[q] += 1
		if removable[p]:
			_recost(p, prev, next, evidence, t_out, t_in, anchors, seq.corner, forbidden, pending,
				stamp, heap, cap)
		if removable[q]:
			_recost(q, prev, next, evidence, t_out, t_in, anchors, seq.corner, forbidden, pending,
				stamp, heap, cap)
	return seq


## Replays the prefix of `seq` whose running-max `level` is at or under `tol` (0 for none). Same
## result shape as the old AnchorReduce.reduce: `{"keep": PackedInt32Array (ascending source anchor
## indices), "in_handles"/"out_handles": PackedVector2Array (parallel to "keep", relative offsets),
## "corners": PackedInt32Array (positions WITHIN "keep" that are corner survivors), "changed": bool}`.
static func at(seq: Sequence, tol: float) -> Dictionary:
	var n := seq.n
	if n == 0:
		return {"keep": PackedInt32Array(), "in_handles": PackedVector2Array(),
			"out_handles": PackedVector2Array(), "corners": PackedInt32Array(), "changed": false}
	var alive: Array[bool] = []
	alive.resize(n)
	alive.fill(true)
	var c_out: Dictionary = {}  # int -> Vector2 (relative offset)
	var c_in: Dictionary = {}
	var k := 0
	var total := seq.order.size()
	while k < total and seq.level[k] <= tol:
		var i := int(seq.order[k])
		alive[i] = false
		c_out[int(seq.removed_prev[k])] = seq.removed_c_out[k]
		c_in[int(seq.removed_next[k])] = seq.removed_c_in[k]
		k += 1
	if k == 0:
		return {
			"keep": _identity(n), "in_handles": seq.orig_in.duplicate(),
			"out_handles": seq.orig_out.duplicate(),
			"corners": _corner_positions(seq, _identity(n)), "changed": false,
		}
	var keep := PackedInt32Array()
	var new_in := PackedVector2Array()
	var new_out := PackedVector2Array()
	for i in n:
		if not alive[i]:
			continue
		keep.append(i)
		new_out.append(c_out[i] if c_out.has(i) else seq.orig_out[i])
		new_in.append(c_in[i] if c_in.has(i) else seq.orig_in[i])
	return {
		"keep": keep, "in_handles": new_in, "out_handles": new_out,
		"corners": _corner_positions(seq, keep), "changed": true,
	}


## One-shot convenience: `at(build(sp, pinned, forbidden, tol), tol)`. A caller that will re-query
## several tolerances against the same subpath should call `build()` once instead.
static func reduce(sp: SvgSubpath, tol: float, pinned: Dictionary = {},
		forbidden: Dictionary = {}) -> Dictionary:
	return at(build(sp, pinned, forbidden, tol), tol)


static func _identity(n: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(n)
	for i in n:
		out[i] = i
	return out


static func _corner_positions(seq: Sequence, keep: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for pos in keep.size():
		if seq.corner.has(int(keep[pos])):
			out.append(pos)
	return out


## Recomputes candidate `i`'s removal cost against its CURRENT neighbours and pushes it onto the
## heap with a fresh stamp -- called once for every removable anchor at the start, and again for
## exactly the two neighbours of every accepted removal (the only candidates whose adjacency
## changed). A stale heap entry (stamp mismatch) is skipped when popped, never recomputed early.
static func _recost(i: int, prev: PackedInt32Array, next: PackedInt32Array, evidence: Dictionary,
		t_out: Array[Vector2], t_in: Array[Vector2], anchors: PackedVector2Array,
		corner: Dictionary, forbidden: Dictionary, pending: Dictionary, stamp: PackedInt32Array,
		heap: _Heap, cap: float) -> void:
	var p: int = prev[i]
	var q: int = next[i]
	if p == -1 or q == -1 or p == q:
		pending.erase(i)
		return
	var span: PackedVector2Array = _join(evidence[p], evidence[i])
	var fit := _fit(anchors[p], t_out[p], t_in[q], anchors[q], span, cap)
	var cost: float = fit["error"]
	if corner.has(i):
		var leg := minf(anchors[p].distance_to(anchors[i]), anchors[i].distance_to(anchors[q]))
		cost = maxf(cost, leg)
	if forbidden.has(pair_key(p, q)):
		cost = INF
	stamp[i] += 1
	pending[i] = {"cost": cost, "c0": fit["c0"], "c1": fit["c1"], "span": span}
	heap.push(cost, i, stamp[i])


## An anchor's incoming tangent direction (unit, forward, arriving) -- from its own in-handle when
## bowed, else the chord from the previous anchor. ZERO only when both are degenerate.
static func _raw_in_tangent(anchors: PackedVector2Array, in_h: PackedVector2Array, i: int,
		prev_i: int) -> Vector2:
	var h: Vector2 = in_h[i]
	if h.length_squared() > 1e-12:
		return (-h).normalized()
	var d: Vector2 = anchors[i] - anchors[prev_i]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2.ZERO


## An anchor's outgoing tangent direction (unit, forward, leaving).
static func _raw_out_tangent(anchors: PackedVector2Array, out_h: PackedVector2Array, i: int,
		next_i: int) -> Vector2:
	var h: Vector2 = out_h[i]
	if h.length_squared() > 1e-12:
		return h.normalized()
	var d: Vector2 = anchors[next_i] - anchors[i]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2.ZERO


static func _dense_segment(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2) -> PackedVector2Array:
	var pts := PackedVector2Array()
	pts.resize(DENSE_STEPS + 1)
	for i in DENSE_STEPS + 1:
		pts[i] = Bezier.cubic_point(p0, c0, c1, p1, float(i) / float(DENSE_STEPS))
	return pts


## Concatenates two evidence spans, decimated back under MAX_EVIDENCE (uniform stride, both
## endpoints kept exact) -- AnchorReduce's own `_join`/`_decimate`, the same reasoning: this is what
## keeps evidence growth bounded across a whole reduction, not just one measurement.
static func _join(a: PackedVector2Array, b: PackedVector2Array) -> PackedVector2Array:
	var out := a.duplicate()
	out.append_array(b)
	return _decimate(out, MAX_EVIDENCE)


static func _decimate(pts: PackedVector2Array, cap: int) -> PackedVector2Array:
	var n := pts.size()
	if n <= cap or cap < 2:
		return pts
	var out := PackedVector2Array()
	out.resize(cap)
	var last := float(n - 1)
	var span := float(cap - 1)
	for i in cap:
		out[i] = pts[int(round(float(i) * last / span))]
	return out


## Fits one cubic from `p0` to `p3` along FIXED tangent directions `t_out_p` (leaving p0, forward)
## and `t_in_q` (arriving at p3, forward) against `evidence` -- a chord-length-parameterized 2x2
## least-squares handle-length solve (Graphics Gems I `GenerateBezier`, the same system BezierFit's
## own `_generate_bezier` solves, a small dedicated copy here -- see the class doc), refined by up to
## NEWTON_PASSES Newton-Raphson reparameterize + re-solve passes that only improve the CHOSEN handle
## lengths, not the reported error. Returns `{"c0": Vector2, "c1": Vector2, "error": float}` -- error
## is the TRUE max deviation (AnchorReduce's own `_max_deviation`: every evidence point's distance to
## its closest point on the fitted curve, densely sampled and walked segment by segment), not a
## parametric approximation -- an approximation measured wrong on exactly the input this feature
## exists for (a many-sided polygon collapsing several original segments into one cubic can have its
## Newton-refined parameter land far from the true closest point, silently under-reporting error by
## an order of magnitude). `bail` early-exits once the running max is already past it, the same
## AnchorReduce shortcut: every caller only compares the result against `cap`, so a candidate already
## past it can never be selected and its exact value is never needed.
static func _fit(p0: Vector2, t_out_p: Vector2, t_in_q: Vector2, p3: Vector2,
		evidence: PackedVector2Array, bail: float = INF) -> Dictionary:
	var m := evidence.size()
	if m < 2:
		return {"c0": p0, "c1": p3, "error": 0.0}
	var chord_len := p0.distance_to(p3)
	var fallback := (p3 - p0)
	var d_out := t_out_p if t_out_p.length_squared() > 1e-12 else fallback
	var d_in := t_in_q if t_in_q.length_squared() > 1e-12 else fallback
	d_out = d_out.normalized() if d_out.length_squared() > 1e-12 else Vector2(1.0, 0.0)
	d_in = d_in.normalized() if d_in.length_squared() > 1e-12 else Vector2(1.0, 0.0)
	var t_hat1 := d_out
	var t_hat2 := -d_in
	var u := _chord_param(evidence)
	var c0 := p0
	var c1 := p3
	for it_pass in 1 + NEWTON_PASSES:
		var sol := _solve_alphas(p0, p3, t_hat1, t_hat2, evidence, u, chord_len)
		c0 = p0 + t_hat1 * sol[0]
		c1 = p3 + t_hat2 * sol[1]
		if it_pass < NEWTON_PASSES:
			u = _newton_u(p0, c0, c1, p3, evidence, u)
	var dense := _dense_segment(p0, c0, c1, p3)
	var err := _max_deviation(evidence, dense, bail)
	return {"c0": c0, "c1": c1, "error": err}


## Max, over every point of `evidence`, of its distance to the closest point on polyline `candidate`
## -- AnchorReduce's own `_max_deviation`, copied verbatim (see the class doc's note on why the
## fitter needs the exact form, not a parametric approximation).
static func _max_deviation(evidence: PackedVector2Array, candidate: PackedVector2Array,
		bail: float = INF) -> float:
	var worst := 0.0
	var segs := candidate.size() - 1
	for p in evidence:
		var best := INF
		if candidate.size() == 1:
			best = p.distance_to(candidate[0])
		for i in segs:
			var c := Geometry2D.get_closest_point_to_segment(p, candidate[i], candidate[i + 1])
			best = minf(best, p.distance_to(c))
		if best > worst:
			worst = best
			if worst > bail:
				return worst
	return worst


static func _chord_param(points: PackedVector2Array) -> PackedFloat32Array:
	var u := PackedFloat32Array()
	u.resize(points.size())
	u[0] = 0.0
	for i in range(1, points.size()):
		u[i] = u[i - 1] + points[i - 1].distance_to(points[i])
	var total := u[u.size() - 1]
	if total > 1e-9:
		for i in u.size():
			u[i] /= total
	return u


## The textbook 2x2 least-squares solve for handle lengths (alpha_l, alpha_r) along fixed tangent
## directions -- falls back to the standard chord/3 heuristic when the system is singular or would
## produce a negative/near-zero handle, and clamps an oversized solve to 2x the chord so a noisy
## evidence span can never fly the handle off to somewhere absurd.
static func _solve_alphas(p0: Vector2, p3: Vector2, t_hat1: Vector2, t_hat2: Vector2,
		points: PackedVector2Array, u: PackedFloat32Array, chord_len: float) -> PackedFloat32Array:
	var c00 := 0.0
	var c01 := 0.0
	var c11 := 0.0
	var x0 := 0.0
	var x1 := 0.0
	for i in points.size():
		var t: float = u[i]
		var it := 1.0 - t
		var b0 := it * it * it
		var b1 := 3.0 * it * it * t
		var b2 := 3.0 * it * t * t
		var b3 := t * t * t
		var a0 := t_hat1 * b1
		var a1 := t_hat2 * b2
		var tmp := points[i] - (p0 * (b0 + b1) + p3 * (b2 + b3))
		c00 += a0.dot(a0)
		c01 += a0.dot(a1)
		c11 += a1.dot(a1)
		x0 += a0.dot(tmp)
		x1 += a1.dot(tmp)
	var det := c00 * c11 - c01 * c01
	var al := chord_len / 3.0
	var ar := chord_len / 3.0
	if absf(det) > 1e-12:
		var det_c0x := c00 * x1 - c01 * x0
		var det_xc1 := x0 * c11 - x1 * c01
		var a_l := det_xc1 / det
		var a_r := det_c0x / det
		var eps := maxf(chord_len * 1.0e-6, 1e-9)
		if a_l >= eps and a_r >= eps:
			al = minf(a_l, chord_len * 2.0)
			ar = minf(a_r, chord_len * 2.0)
	return PackedFloat32Array([al, ar])


static func _newton_u(p0: Vector2, c0: Vector2, c1: Vector2, p3: Vector2,
		points: PackedVector2Array, u: PackedFloat32Array) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(points.size())
	for i in points.size():
		out[i] = _newton_one(p0, c0, c1, p3, points[i], u[i])
	return out


static func _newton_one(p0: Vector2, c0: Vector2, c1: Vector2, p3: Vector2, p: Vector2,
		u: float) -> float:
	var q := Bezier.cubic_point(p0, c0, c1, p3, u)
	var it := 1.0 - u
	var d1 := 3.0 * it * it * (c0 - p0) + 6.0 * it * u * (c1 - c0) + 3.0 * u * u * (p3 - c1)
	var d2 := 6.0 * it * (c1 - 2.0 * c0 + p0) + 6.0 * u * (p3 - 2.0 * c1 + c0)
	var diff := q - p
	var num := diff.dot(d1)
	var den := d1.dot(d1) + diff.dot(d2)
	if absf(den) < 1e-12:
		return u
	return clampf(u - num / den, 0.0, 1.0)


## Minimal binary min-heap over (cost, idx, stamp) triples -- array-backed, no decrease-key: a
## candidate whose cost changes is simply pushed again with a fresh stamp, and a pop whose stamp
## doesn't match the anchor's CURRENT stamp (recorded by the caller) is stale and skipped. Bounded:
## an anchor accumulates at most one live push per recost, and recosts are bounded the same way
## AnchorReduce's `dirty` flag bounds its own sweep.
class _Heap extends RefCounted:
	var _cost := PackedFloat32Array()
	var _idx := PackedInt32Array()
	var _stamp := PackedInt32Array()

	func push(cost: float, idx: int, stamp: int) -> void:
		_cost.append(cost)
		_idx.append(idx)
		_stamp.append(stamp)
		_sift_up(_cost.size() - 1)

	func pop_min() -> Variant:
		if _cost.is_empty():
			return null
		var top := {"cost": _cost[0], "idx": _idx[0], "stamp": _stamp[0]}
		var last := _cost.size() - 1
		_cost[0] = _cost[last]
		_idx[0] = _idx[last]
		_stamp[0] = _stamp[last]
		_cost.resize(last)
		_idx.resize(last)
		_stamp.resize(last)
		if last > 0:
			_sift_down(0)
		return top

	func _sift_up(i: int) -> void:
		while i > 0:
			var parent := (i - 1) / 2
			if _cost[parent] <= _cost[i]:
				break
			_swap(i, parent)
			i = parent

	func _sift_down(i: int) -> void:
		var n := _cost.size()
		while true:
			var l := i * 2 + 1
			var r := i * 2 + 2
			var smallest := i
			if l < n and _cost[l] < _cost[smallest]:
				smallest = l
			if r < n and _cost[r] < _cost[smallest]:
				smallest = r
			if smallest == i:
				break
			_swap(i, smallest)
			i = smallest

	func _swap(a: int, b: int) -> void:
		var tc := _cost[a]
		_cost[a] = _cost[b]
		_cost[b] = tc
		var ti := _idx[a]
		_idx[a] = _idx[b]
		_idx[b] = ti
		var ts := _stamp[a]
		_stamp[a] = _stamp[b]
		_stamp[b] = ts
