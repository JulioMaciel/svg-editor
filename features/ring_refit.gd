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
