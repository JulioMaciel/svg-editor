class_name RingRefit
extends RefCounted
## Flat ring -> curved grid loop. The ONE shared primitive behind "a boolean result keeps its
## curves": `fit_ring` refits a polyline ring to the FEWEST cubic segments that stay within
## tolerance (BezierFit, Schneider's least-squares fit), and `mint_loop` turns the resulting subpath
## into fresh grid vertices plus one edge per side carrying EdgeData's own CUBIC cp1/cp2.
##
## Factored out of the two places that each already did half of it: SvgWeld._fit_ring (ring ->
## fitted subpath, plus the area-drift verification of SvgWeld._fit_and_check -- that one now
## delegates here, so there is exactly ONE fitter entry point) and SvgToGrid._emit_loop (fitted
## subpath -> grid loop with handles absorbed into rounded endpoints). SvgToGrid keeps its own copy
## of the mint: it rounds onto the INTEGER grid, labels SVG nodes and collects warnings, none of
## which a boolean result has.
##
## Why a fit at all: a boolean op runs on flattened geometry (Clipper has no bezier), so a bowed
## 8-gon comes out of Geometry2D as ~96 collinear-ish points. Minting that verbatim loses the curve
## AND explodes the vertex count. Refitting recovers both -- and costs nothing when there is nothing
## to recover, since BezierFit's fast path returns an all-corner subpath (every rectangle, triangle
## and grid-authored polygon) byte-identical.

## Fit tolerance in grid cells -- half a decimal cell, the same scale as the 0.1 vertex grid every
## result anchor snaps onto anyway.
const DEFAULT_TOL := 0.05
## A fit may move the ring's boundary by at most `tol * AREA_DRIFT_SLACK` per unit of perimeter --
## SvgWeld.AREA_DRIFT_SLACK's own gate, so a BezierFit blowup falls back to the flat ring instead of
## committing a distorted one.
const AREA_DRIFT_SLACK := 2.0
## `untangle`'s repair passes. Each straightens every segment still crossing something, so a handful
## always converges -- the worst case, every segment straight, is the (simple) flat ring itself.
const UNTANGLE_PASSES := 6
## Fraction of `tol` used to strip exact/near duplicate points BEFORE fitting. Deliberately far
## tighter than `tol` itself: stripping real curvature samples here would starve the fit of the
## evidence it needs to recover a curve (SvgWeld._fit_ring's own reasoning).
const DEDUPE_FRACTION := 0.05
## Units-per-cell for `sample()` -- grid space is cells, so this is "px per cell" for the flatness
## rule. High enough that a sampled ring is a faithful stand-in for the curve it came from.
const SAMPLE_UNIT := 64.0
## A segment whose control points sit within this perpendicular distance (grid cells) of its own
## chord is stored STRAIGHT, not as a CUBIC that merely looks straight -- a collinear run that
## BezierFit legitimately compressed into one cubic.
const STRAIGHT_EPS := 0.02
## ...and only while both controls also project INSIDE the chord (plus this slack), so a degenerate
## cubic that folds back along its own chord is not mistaken for a straight edge.
const STRAIGHT_T_SLACK := 0.25


## `ring` refit to the fewest cubic segments within `tol`, or null when it cannot be trusted:
## fewer than 3 points, a degenerate fit, or an area drift past AREA_DRIFT_SLACK. A null return is
## not an error -- the caller mints the flat ring instead, exactly as before this existed.
##
## `check_drift = false` skips the area gate for a caller that runs its own (SvgWeld, which measures
## in its target's local space and has to reject the whole weld GROUP rather than one ring).
static func fit_ring(ring: PackedVector2Array, tol: float = DEFAULT_TOL,
		check_drift: bool = true) -> SvgSubpath:
	if ring.size() < 3:
		return null
	var cleaned := drop_near_duplicates(ring, tol * DEDUPE_FRACTION)
	if cleaned.size() < 3:
		return null
	var raw := SvgSubpath.new()
	raw.closed = true
	for p in cleaned:
		raw.add_anchor(p)
	var fitted := BezierFit.fit_subpath(raw, tol)
	if fitted == null or fitted.anchors.size() < 3:
		return null
	if check_drift and not within_drift(ring, fitted, tol):
		return null
	return fitted


## A closed, all-straight subpath tracing `ring` verbatim -- the flat fallback, so a caller can hold
## ONE representation (SvgSubpath) whether the fit succeeded or not.
static func straight_subpath(ring: PackedVector2Array) -> SvgSubpath:
	var sp := SvgSubpath.new()
	sp.closed = true
	for p in ring:
		sp.add_anchor(p)
	return sp


## True while `sp`'s sampled area stays within `tol * AREA_DRIFT_SLACK` per unit of `ring`'s own
## perimeter of `ring`'s own area -- SvgWeld._fit_and_check's verification, verbatim.
static func within_drift(ring: PackedVector2Array, sp: SvgSubpath, tol: float) -> bool:
	var sampled := sp.sample(SAMPLE_UNIT)
	var area_before := absf(TopologyOps.signed_area(ring))
	var area_after := absf(TopologyOps.signed_area(sampled))
	var perim := perimeter(ring)
	return absf(area_after - area_before) <= perim * tol * AREA_DRIFT_SLACK + 1e-6


## Every anchor moved onto TopologyOps.snap_decimal's 0.1-cell grid, with the rounding absorbed into
## the handles so the ABSOLUTE control points survive exactly and only the endpoints move, by under
## half a decimal cell (SvgToGrid._emit_loop's trick). Two anchors that snap onto the same point
## collapse into one, which keeps the OUTgoing handle of the later and the INcoming handle of the
## earlier -- the curve through the collapsed pair, minus its zero-length side. Returns null when
## fewer than 3 distinct anchors survive.
##
## `per_cell` is the snap resolution in steps per grid cell. The default 10.0 IS snap_decimal (and
## routes through it, so every existing caller stays byte-identical); LayerBorder passes 100.0 --
## a 1px band is only 1/8..1/16 of a cell, which the 0.1 grid would crush (.claude/docs/LAYER_BORDERS.md).
static func snap_anchors(sp: SvgSubpath, per_cell: float = 10.0) -> SvgSubpath:
	if sp == null or sp.anchors.size() < 3:
		return null
	var out := SvgSubpath.new()
	out.closed = sp.closed
	for i in sp.anchors.size():
		var a := sp.anchors[i]
		var p := snap_point(a, per_cell)
		var abs_in := a + sp.in_handles[i]
		var abs_out := a + sp.out_handles[i]
		var last := out.anchors.size() - 1
		if last >= 0 and out.anchors[last] == p:
			out.out_handles[last] = abs_out - p
			continue
		out.add_anchor(p, abs_in - p, abs_out - p)
	var n := out.anchors.size()
	if n > 1 and out.anchors[n - 1] == out.anchors[0]:
		out.remove_anchor(n - 1)
	if out.anchors.size() < 3:
		return null
	return out


## `p` rounded to the nearest 1/`per_cell` of a cell -- TopologyOps.snap_decimal itself at the
## default 10.0, so the ordinary 0.1 grid never goes through a second rounding formula.
static func snap_point(p: Vector2, per_cell: float = 10.0) -> Vector2:
	if per_cell == 10.0:
		return TopologyOps.snap_decimal(p)
	return Vector2(roundf(p.x * per_cell) / per_cell, roundf(p.y * per_cell) / per_cell)


## `sp` (a fit of `ring`) with every segment that takes part in a self-crossing replaced by `ring`'s
## own straight run between the same two anchors -- every OTHER segment keeps its curve. Repeats
## until no segment crosses anything (`UNTANGLE_PASSES` at most; the worst case, everything
## straightened, IS `ring`, which the caller already knows is simple). Returns null when the anchors are
## not an in-order subsequence of `ring`'s own points (`_ring_indices`) -- nothing to straighten back
## onto -- so the caller falls back.
##
## Why not just refit tighter: real case, 2026-09-19 -- a trimmed hood arch's main body (~60k cells²)
## self-crossed at EVERY tolerance tried, because its rims run a fraction of a cell apart at the tips
## and any cubic there overshoots the neighbouring rim. Flattening the whole ring to fix a couple of
## segments turned a ~165-anchor curved outline into ~350 straight vertices; straightening just the
## offenders keeps the rest of the curve. The caller still validates the result with
## `is_simple_ring`, since a crossing test and ear clipping can disagree on degenerate touches.
static func untangle(sp: SvgSubpath, ring: PackedVector2Array, unit: float = SAMPLE_UNIT) -> SvgSubpath:
	if sp == null or sp.anchors.size() < 3:
		return null
	var positions: Dictionary[Vector2, PackedInt32Array] = {}
	for i in ring.size():
		if not positions.has(ring[i]):
			positions[ring[i]] = PackedInt32Array()
		var at: PackedInt32Array = positions[ring[i]]
		at.append(i)
		positions[ring[i]] = at
	var cur := sp
	for _pass in UNTANGLE_PASSES:
		var idx := _ring_indices(cur, positions, ring.size())
		if idx.is_empty():
			return null
		var bad := crossing_segments(cur, unit)
		if bad.is_empty():
			return cur
		cur = _straighten(cur, bad, ring, idx)
	return cur


## Indices of every segment of `sp` whose sampled path crosses another segment's (or its own) --
## `untangle`'s detector. Pairs are bbox-rejected first, so a big ring pays only for segments that
## actually come near each other; two neighbours are never flagged for merely sharing their anchor.
## `unit` is the sampling density (px per cell): a loop smaller than the sample's chord sag hides from
## a coarse one, and the canvas samples as fine as the zoom asks (`LayerBorder` checks at its own).
static func crossing_segments(sp: SvgSubpath, unit: float = SAMPLE_UNIT) -> Dictionary[int, bool]:
	var n := sp.anchors.size()
	var segs: Array[PackedVector2Array] = []
	var boxes: Array[Rect2] = []
	for s in sp.segment_count():
		var b := (s + 1) % n
		var p0 := sp.anchors[s]
		var p1 := sp.anchors[b]
		var c0 := p0 + sp.out_handles[s]
		var c1 := p1 + sp.in_handles[b]
		var pts := PackedVector2Array([p0, p1]) if c0 == p0 and c1 == p1 \
			else Bezier.flatten_cubic(p0, c0, c1, p1, unit)
		segs.append(pts)
		var box := Rect2(pts[0], Vector2.ZERO)
		for p in pts:
			box = box.expand(p)
		boxes.append(box)
	var m := segs.size()
	var bad: Dictionary[int, bool] = {}
	for i in m:
		if _polyline_self_crosses(segs[i]):
			bad[i] = true
		for j in range(i + 1, m):
			if not boxes[i].grow(1e-6).intersects(boxes[j], true):
				continue
			var next_of_i := j == i + 1
			var wraps := sp.closed and i == 0 and j == m - 1
			if _polylines_cross(segs[i], segs[j], next_of_i, wraps):
				bad[i] = true
				bad[j] = true
	return bad


## True when two sub-segments of `a` that are not neighbours intersect -- a cubic that loops.
static func _polyline_self_crosses(a: PackedVector2Array) -> bool:
	for k in a.size() - 1:
		for l in range(k + 2, a.size() - 1):
			if Geometry2D.segment_intersects_segment(a[k], a[k + 1], a[l], a[l + 1]) != null:
				return true
	return false


## True when polylines `a` and `b` intersect anywhere except at the anchor they legitimately share:
## `b` follows `a` (a's last point is b's first) when `b_follows_a`, or `a` follows `b` around the
## closing seam when `a_follows_b`.
static func _polylines_cross(a: PackedVector2Array, b: PackedVector2Array, b_follows_a: bool,
		a_follows_b: bool) -> bool:
	var last_a := a.size() - 2
	var last_b := b.size() - 2
	for k in a.size() - 1:
		for l in b.size() - 1:
			if b_follows_a and k == last_a and l == 0:
				continue
			if a_follows_b and k == 0 and l == last_b:
				continue
			if Geometry2D.segment_intersects_segment(a[k], a[k + 1], b[l], b[l + 1]) != null:
				return true
	return false


## Where each anchor of `sp` sits in `ring`, walking forward: anchor 0 at its first occurrence, every
## later one at the NEAREST occurrence after the previous anchor (a self-touching ring visits one
## position twice, so "the first occurrence" alone can point backwards). Empty when an anchor is not
## one of `ring`'s points, or when the anchors are not an in-order subsequence of it -- walking them
## round the ring would lap it more than once. That lap is exactly what `_straighten` must never
## meet: with first-occurrence lookups it walked almost the whole ring for every bad segment, each
## pass multiplying the anchor count, and a 0.69-cell hole of maga5.5_grid's outline grew towards a
## million anchors under `crossing_segments`' quadratic scan -- Subtract Z never returned
## (2026-09-24).
static func _ring_indices(sp: SvgSubpath, positions: Dictionary[Vector2, PackedInt32Array],
		rn: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	var prev := -1
	var travelled := 0
	for a in sp.anchors:
		if not positions.has(a):
			return PackedInt32Array()
		var at: PackedInt32Array = positions[a]
		var pick := int(at[0])
		if prev != -1:
			var best := rn + 1
			pick = -1
			for c in at:
				var d := (int(c) - prev + rn) % rn
				if d > 0 and d < best:
					best = d
					pick = int(c)
			if pick == -1:
				return PackedInt32Array()  # the same position twice in a row
			travelled += best
		out.append(pick)
		prev = pick
	if sp.closed:
		var back := (int(out[0]) - prev + rn) % rn
		travelled += back if back > 0 else rn
	if travelled > rn:
		return PackedInt32Array()
	return out


## `sp` with every segment in `bad` swapped for `ring`'s own points between its two anchors, all
## straight (zero handles on both sides of each straightened run). `idx` is `_ring_indices(sp, ...)`.
static func _straighten(sp: SvgSubpath, bad: Dictionary[int, bool], ring: PackedVector2Array,
		idx: PackedInt32Array) -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = sp.closed
	var n := sp.anchors.size()
	var rn := ring.size()
	for s in n:
		var prev_bad := bad.has((s - 1 + n) % n) if (sp.closed or s > 0) else false
		var seg_bad := bad.has(s) and (sp.closed or s < n - 1)
		out.add_anchor(sp.anchors[s],
			Vector2.ZERO if prev_bad else sp.in_handles[s],
			Vector2.ZERO if seg_bad else sp.out_handles[s])
		if not seg_bad:
			continue
		var k := (int(idx[s]) + 1) % rn
		var stop := int(idx[(s + 1) % n])
		var guard := 0
		while k != stop and guard < rn:
			out.add_anchor(ring[k])
			k = (k + 1) % rn
			guard += 1
	return out


## True when `ring` is a simple polygon by the renderer's own criterion: `Geometry2D.triangulate_polygon`
## (ear clipping) accepts it -- the exact call CanvasView's fill cache makes, so "simple" here means
## "will actually draw", not a separate geometric test that could disagree with it. Native, so
## cheap enough to run per result region. A self-crossing, pinched or self-overlapping ring fails.
static func is_simple_ring(ring: PackedVector2Array) -> bool:
	return ring.size() >= 3 and not Geometry2D.triangulate_polygon(ring).is_empty()


## `sp` flattened back to a point ring -- what a preview draws and what an area/bbox test measures,
## ALWAYS derived from the subpath that will actually be minted, never gathered separately, so a
## preview and its commit cannot describe different geometry.
static func sample_ring(sp: SvgSubpath) -> PackedVector2Array:
	return sp.sample(SAMPLE_UNIT)


## Fresh vertices at `sp`'s anchors (never vertex_at_or_create -- a boolean result's corner can land
## on a cell some other shape already occupies) plus one edge per side. A side whose controls lie on
## its own chord stays STRAIGHT; every other side becomes CUBIC with EdgeData's anchor-relative
## cp1/cp2, which IS SvgSubpath's own handle frame. Anchors are used verbatim, so pass them through
## `snap_anchors` first. `straight_eps` is `is_flat_segment`'s chord distance -- a caller minting
## geometry thinner than STRAIGHT_EPS itself (LayerBorder's 1px band) passes its own fit tolerance.
static func mint_loop(doc: AssetDocument, sp: SvgSubpath, layer: int,
		straight_eps: float = STRAIGHT_EPS) -> PackedInt32Array:
	var loop := PackedInt32Array()
	if sp == null or sp.anchors.size() < 3:
		return loop
	for p in sp.anchors:
		loop.append(doc.vertices.add(p))
	var m := loop.size()
	for i in m:
		var j := (i + 1) % m
		var eid := doc.edges.add(int(loop[i]), int(loop[j]), layer)
		var p0 := sp.anchors[i]
		var p1 := sp.anchors[j]
		var c0 := p0 + sp.out_handles[i]
		var c1 := p1 + sp.in_handles[j]
		if is_flat_segment(p0, c0, c1, p1, straight_eps):
			continue
		var e := doc.edges.get_edge(eid)
		# A direct field write, the route SvgToGrid._emit_loop and TopologyOps.add_polygon_shape both
		# take -- NOT set_kind_converted, which re-derives handles from a chord we already know.
		e.curve = EdgeData.CurveKind.CUBIC
		e.cp1 = c0 - p0
		e.cp2 = c1 - p1
	return loop


## True when the cubic p0/c0/c1/p1 traces its own chord closely enough to store as a STRAIGHT edge.
static func is_flat_segment(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2,
		straight_eps: float = STRAIGHT_EPS) -> bool:
	var chord := p1 - p0
	var len_sq := chord.length_squared()
	if len_sq <= 0.0:
		return c0 == p0 and c1 == p1
	var controls: Array[Vector2] = [c0, c1]
	for c in controls:
		var d := c - p0
		var t := d.dot(chord) / len_sq
		if t < -STRAIGHT_T_SLACK or t > 1.0 + STRAIGHT_T_SLACK:
			return false
		if (d - chord * t).length() > straight_eps:
			return false
	return true


## True while `sp` carries at least one side that mints as a CURVED edge.
static func is_curved(sp: SvgSubpath) -> bool:
	if sp == null:
		return false
	var n := sp.anchors.size()
	for i in n:
		var j := (i + 1) % n
		var p0 := sp.anchors[i]
		var p1 := sp.anchors[j]
		if not is_flat_segment(p0, p0 + sp.out_handles[i], p1 + sp.in_handles[j], p1):
			return true
	return false


## `ring` with extra points inserted along every side longer than `step`, so no side exceeds it.
## BezierFit samples a STRAIGHT source segment at its two endpoints only (right for an SVG path,
## where a straight segment really is straight) -- so fitting a flattened ring whose long chords are
## only an approximation leaves the fit unconstrained mid-chord, free to bulge well past `tol`
## between two vertices it does pass near. Densifying first gives the max-error check evidence along
## the whole ring. Collinear inserts never create corners, so corner pinning is unaffected.
static func densify(ring: PackedVector2Array, step: float) -> PackedVector2Array:
	if step <= 0.0 or ring.size() < 2:
		return ring
	var out := PackedVector2Array()
	var n := ring.size()
	for i in n:
		var a := ring[i]
		var b := ring[(i + 1) % n]
		out.append(a)
		var pieces := int(ceilf(a.distance_to(b) / step))
		for k in range(1, pieces):
			out.append(a.lerp(b, float(k) / float(pieces)))
	return out


## Consecutive (and wrap-around) points closer than `eps` collapsed -- SvgWeld._drop_near_duplicates,
## promoted here so both callers share one copy.
static func drop_near_duplicates(ring: PackedVector2Array, eps: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in ring:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > eps:
			out.append(p)
	if out.size() > 1 and out[0].distance_to(out[out.size() - 1]) <= eps:
		out.remove_at(out.size() - 1)
	return out


static func perimeter(ring: PackedVector2Array) -> float:
	var total := 0.0
	var n := ring.size()
	for i in n:
		total += ring[i].distance_to(ring[(i + 1) % n])
	return total
