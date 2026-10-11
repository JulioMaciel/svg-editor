class_name BezierFit
extends RefCounted
## Refits one SvgSubpath to the FEWEST cubic-bezier segments that stay within a tolerance of the
## original curve -- Schneider's recursive least-squares curve fit (Graphics Gems I, "An Algorithm
## for Automatically Fitting Digitized Curves"), adapted to a subpath already carrying its own
## bezier segments rather than raw digitized samples. An over-anchored outline (a polyline-traced
## circle, a Clipper result's dense ring) collapses to a handful of anchors and CURVED segments
## instead -- `RingRefit` (Subtract's and Layer Outline's rebuilt rings) relies on it. `SvgToGrid`
## used to refit every imported subpath here too; it no longer does
## (a conversion is faithful, reducing is the grid Simplify panel's job -- see that file), and only
## borrows `pad_lens`. Pure logic -- no doc, no store, no UI.
##
## Two things are preserved exactly, everything else is free to move within `tol`:
## - CORNERS (`_find_corners`): an anchor whose in/out tangent directions differ by more than
##   CORNER_ANGLE_DEG, with both adjacent chords at least `tol` long (so a jagged sub-tolerance
##   wiggle never pins a corner), stays a fixed anchor position with its own original tangent
##   direction feeding the fit on either side. An open subpath's two endpoints are always corners.
## - The FAST PATH: when every anchor is already a corner (the overwhelmingly common case for
##   hand-authored polygons -- every square/triangle/rectangle in the test suite), `fit_subpath`
##   returns `sp.clone()` untouched, with no float round-trip at all. This is what keeps
##   already-sparse artwork converting byte-identically rather than merely "close".
##
## Between two corners (a "run") the ORIGINAL segments are replaced only if the fit needs FEWER of
## them -- a run that doesn't compress stays exactly as authored (`_Seg` built straight from the
## source anchors/handles). A run with only one source segment is never even attempted (nothing to
## compress). This "never worse" rule is what makes the whole pass a pure win: geometry only shrinks.
##
## `_fit_run` is the textbook algorithm: chord-length parameterize the run's dense samples, solve
## the 2x2 least-squares system for handle lengths along the FIXED end tangents (`_generate_bezier`),
## and accept if within `tol`; else Newton-Raphson reparameterize a few times; else split at the
## worst point (tangent estimated by central difference, `_center_tangent`) and recurse on each half.
## Depth-capped (MAX_SPLIT_DEPTH) as a safety net, not a real limit -- a run needing that many splits
## would already have failed the "never worse" check and reverted to verbatim segments upstream.
##
## `_straighten_if_flat` runs once over every final segment: a fit whose control points both land on
## the chord (the common outcome for a run of collinear source points, whose contribution to the
## least-squares system cancels to the chord/3 fallback) emits a genuine STRAIGHT edge, not a
## visually-flat CUBIC that would still pay for per-frame curve sampling.

## Max angle (degrees) between an anchor's in/out tangent directions that still counts as "smooth"
## -- anything sharper is a corner and never gets removed or smoothed over.
const CORNER_ANGLE_DEG := 40.0
## Fitting never claims a deviation larger than this fraction of the whole subpath's bbox diagonal,
## however loose the caller's `tol` -- keeps a tiny detail (an eye, a speck) from flattening away.
const MAX_REL_TOLERANCE := 0.1
const MAX_SPLIT_DEPTH := 12
const MAX_ITERATIONS := 4
## A fitted handle longer than this many chords is a degenerate (near-singular) solve, never a curve: the textbook
## least-squares step only guards the NEGATIVE side, and on sparse, nearly collinear runs it returned handles 150x the
## chord (RasterRingFit, 2026-10-11), ballooning the control polygon. The chord/3 guess takes over, and the error
## check then splits the run if that is not good enough. 2.0 still allows an arc of ~260 degrees (270 needs ~2.3).
const MAX_HANDLE_RATIO := 2.0


## One cubic segment in absolute (not anchor-relative) coordinates -- the currency `_fit_run` and
## the surrounding assembly pass around, converted to SvgSubpath's anchor-relative handle
## convention only once, in `_assemble`.
class _Seg extends RefCounted:
	var p0: Vector2
	var c0: Vector2
	var c1: Vector2
	var p3: Vector2


## One span between two corner anchors (or, for a corner-free closed ring, the whole ring split at
## a single synthetic corner). `segs` are forward segment indices (`a`, with `b = (a+1) % n`).
class _Run extends RefCounted:
	var start: int
	var end: int
	var segs: Array[int] = []


class _FitResult extends RefCounted:
	var max_error: float
	var split_point: int


## Fits `sp` within `tol` (same units as its own anchor coordinates), returning a NEW SvgSubpath --
## `sp` itself is never mutated. See the class doc for the corner/fast-path/never-worse guarantees.
static func fit_subpath(sp: SvgSubpath, tol: float) -> SvgSubpath:
	if sp == null:
		return null
	var n := sp.anchors.size()
	if n < 2:
		return sp.clone()
	if sp.closed and n < 3:
		return pad_lens(sp)
	var eff_tol := _effective_tolerance(sp, tol)
	var corners := _find_corners(sp, eff_tol)
	if corners.size() >= n:
		return sp.clone()  # every anchor pinned -- nothing to fit, keep byte-identical
	var runs := _build_runs(sp, corners)
	if runs.is_empty():
		return sp.clone()

	var all_segs: Array[_Seg] = []
	for run in runs:
		all_segs.append_array(_fit_or_keep_run(sp, run, n, eff_tol))
	for seg in all_segs:
		_straighten_if_flat(seg, eff_tol)

	if sp.closed:
		while all_segs.size() < 3:
			all_segs = _split_longest(all_segs)
	var result := _assemble(all_segs, sp.closed)
	return result if result.anchors.size() >= 2 else sp.clone()


## One run's final segment chain: the fitted (shorter) chain when fitting actually compresses it,
## otherwise the original segments verbatim -- see the class doc's "never worse" rule.
static func _fit_or_keep_run(sp: SvgSubpath, run: _Run, n: int, tol: float) -> Array[_Seg]:
	var src_segs: Array[_Seg] = []
	for a: int in run.segs:
		var b := (a + 1) % n
		var seg := _Seg.new()
		seg.p0 = sp.anchors[a]
		seg.c0 = sp.anchors[a] + sp.out_handles[a]
		seg.c1 = sp.anchors[b] + sp.in_handles[b]
		seg.p3 = sp.anchors[b]
		src_segs.append(seg)
	if src_segs.size() <= 1:
		return src_segs

	var t_hat1 := _out_tangent(sp, run.start, (run.start + 1) % n)
	var t_hat2 := -_in_tangent(sp, run.end, (run.end - 1 + n) % n)
	if t_hat1 == Vector2.ZERO or t_hat2 == Vector2.ZERO:
		return src_segs  # degenerate (coincident anchors) -- nothing safe to fit against

	var dense := _dense_run(src_segs, tol)
	var fitted := _fit_run(dense, t_hat1, t_hat2, tol, 0)
	return fitted if fitted.size() < src_segs.size() else src_segs


# --- corner detection + run splitting ------------------------------------------------------------

## An anchor's incoming tangent direction (unit, pointing FORWARD along the curve, i.e. the
## direction of travel arriving at it) -- from its own in-handle when bowed, else the chord from
## the previous anchor. Vector2.ZERO only when both are degenerate (coincident anchors).
static func _in_tangent(sp: SvgSubpath, i: int, prev_i: int) -> Vector2:
	var h := sp.in_handles[i]
	if h.length_squared() > 1e-12:
		return (-h).normalized()
	var d := sp.anchors[i] - sp.anchors[prev_i]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2.ZERO


## An anchor's outgoing tangent direction (unit, direction of travel leaving it) -- from its own
## out-handle when bowed, else the chord to the next anchor.
static func _out_tangent(sp: SvgSubpath, i: int, next_i: int) -> Vector2:
	var h := sp.out_handles[i]
	if h.length_squared() > 1e-12:
		return h.normalized()
	var d := sp.anchors[next_i] - sp.anchors[i]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2.ZERO


## Anchors whose in/out tangents turn sharper than CORNER_ANGLE_DEG, with both adjacent chords at
## least `tol` long. An open subpath's endpoints are always included (nothing to compare them
## against on the missing side).
static func _find_corners(sp: SvgSubpath, tol: float) -> Dictionary[int, bool]:
	var n := sp.anchors.size()
	var corners: Dictionary[int, bool] = {}
	if not sp.closed:
		corners[0] = true
		corners[n - 1] = true
	var start := 0 if sp.closed else 1
	var stop := n if sp.closed else n - 1
	for i in range(start, stop):
		var prev_i := (i - 1 + n) % n
		var next_i := (i + 1) % n
		if sp.anchors[i].distance_to(sp.anchors[prev_i]) < tol:
			continue
		if sp.anchors[next_i].distance_to(sp.anchors[i]) < tol:
			continue
		var t_in := _in_tangent(sp, i, prev_i)
		var t_out := _out_tangent(sp, i, next_i)
		if t_in == Vector2.ZERO or t_out == Vector2.ZERO:
			continue
		if absf(rad_to_deg(t_in.angle_to(t_out))) > CORNER_ANGLE_DEG:
			corners[i] = true
	return corners


## Splits `sp` into runs between consecutive corners. A closed subpath with NO corners becomes one
## run wrapping the whole ring, synthetically anchored at index 0 (its own tangent is used for both
## ends -- valid since "no corners" means anchor 0's in/out tangents already agree).
static func _build_runs(sp: SvgSubpath, corners: Dictionary[int, bool]) -> Array[_Run]:
	var n := sp.anchors.size()
	var idxs: Array[int] = []
	for i in n:
		if corners.has(i):
			idxs.append(i)
	var runs: Array[_Run] = []
	if not sp.closed:
		for k in range(idxs.size() - 1):
			runs.append(_make_run(idxs[k], idxs[k + 1], n))
		return runs
	if idxs.is_empty():
		idxs = [0]
	for k in idxs.size():
		var s: int = idxs[k]
		var e: int = idxs[(k + 1) % idxs.size()]
		runs.append(_make_run(s, e, n))
	return runs


static func _make_run(s: int, e: int, n: int) -> _Run:
	var run := _Run.new()
	run.start = s
	run.end = e
	var i := s
	while true:
		run.segs.append(i)
		i = (i + 1) % n
		if i == e or run.segs.size() >= n:
			break
	return run


# --- dense sampling of the source (pre-fit) geometry ----------------------------------------------

static func _dense_run(segs: Array[_Seg], tol: float) -> PackedVector2Array:
	var dense := PackedVector2Array()
	for idx in segs.size():
		var s := segs[idx]
		var pts := _dense_segment(s.p0, s.c0, s.c1, s.p3, tol)
		dense.append_array(pts if idx == 0 else pts.slice(1))  # drop the shared boundary point
	return dense


## A straight (zero-handle) segment needs only its two endpoints -- chord-length parameterization
## handles arbitrary spacing fine, and a straight segment's own "cubic with coincident controls"
## form has a non-uniform speed that would otherwise waste samples for no shape benefit. A bowed
## segment samples at flatness `tol * 0.25`, same idiom CanvasView/SvgFlatten use elsewhere, clamped
## to a small range since this is fitting input, not final render output.
static func _dense_segment(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2, tol: float) -> PackedVector2Array:
	if c0 == p0 and c1 == p1:
		return PackedVector2Array([p0, p1])
	var steps := clampi(Bezier.cubic_steps(p0, c0, c1, p1, 1.0, tol * 0.25), 4, 24)
	var pts := PackedVector2Array()
	pts.resize(steps + 1)
	for i in steps + 1:
		pts[i] = Bezier.cubic_point(p0, c0, c1, p1, float(i) / float(steps))
	return pts


# --- the recursive least-squares fit (Schneider / Graphics Gems) ----------------------------------

## Fits `points` (already dense samples of the run's original geometry) with the fewest cubic
## segments that stay within `tol`, holding the tangent direction fixed at `t_hat1` (leaving the
## first point) and `t_hat2` (arriving at the last point, pointing BACKWARD into the curve -- the
## classic Schneider convention, so `_generate_bezier`'s control points read `p0 + t_hat1 * alpha`
## and `p3 + t_hat2 * alpha` symmetrically).
static func _fit_run(points: PackedVector2Array, t_hat1: Vector2, t_hat2: Vector2, tol: float,
		depth: int) -> Array[_Seg]:
	var n := points.size()
	if n < 3 or depth >= MAX_SPLIT_DEPTH:
		return [_fallback_segment(points[0], points[n - 1], t_hat1, t_hat2)]

	var u := _chord_length_parameterize(points)
	var bez := _generate_bezier(points, u, t_hat1, t_hat2)
	var err := _compute_max_error(points, bez, u)
	if err.max_error < tol:
		return [bez]

	for _i in MAX_ITERATIONS:
		u = _reparameterize(points, u, bez)
		bez = _generate_bezier(points, u, t_hat1, t_hat2)
		err = _compute_max_error(points, bez, u)
		if err.max_error < tol:
			return [bez]

	var split_point := err.split_point
	if split_point <= 0 or split_point >= n - 1:
		split_point = n / 2
	var center_tan := _center_tangent(points, split_point)
	var left := _fit_run(points.slice(0, split_point + 1), t_hat1, -center_tan, tol, depth + 1)
	var right := _fit_run(points.slice(split_point, n), center_tan, t_hat2, tol, depth + 1)
	return left + right


static func _fallback_segment(p0: Vector2, p3: Vector2, t_hat1: Vector2, t_hat2: Vector2) -> _Seg:
	var alpha := p0.distance_to(p3) / 3.0
	var seg := _Seg.new()
	seg.p0 = p0
	seg.c0 = p0 + t_hat1 * alpha
	seg.c1 = p3 + t_hat2 * alpha
	seg.p3 = p3
	return seg


static func _chord_length_parameterize(points: PackedVector2Array) -> PackedFloat32Array:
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


## The textbook 2x2 least-squares solve for handle lengths (alpha_l, alpha_r) along the FIXED
## tangent directions that best fit `points` at parameters `u` -- Graphics Gems I's `GenerateBezier`.
## Falls back to the standard chord/3 heuristic when the system is singular or would produce a
## negative/near-zero handle (a self-crossing or reversed fit, worse than the naive guess).
static func _generate_bezier(points: PackedVector2Array, u: PackedFloat32Array, t_hat1: Vector2,
		t_hat2: Vector2) -> _Seg:
	var p0 := points[0]
	var p3 := points[points.size() - 1]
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

	var det_c0_c1 := c00 * c11 - c01 * c01
	var seg_len := p0.distance_to(p3)
	var alpha_l := 0.0
	var alpha_r := 0.0
	if absf(det_c0_c1) > 1e-12:
		var det_c0_x := c00 * x1 - c01 * x0
		var det_x_c1 := x0 * c11 - x1 * c01
		alpha_l = det_x_c1 / det_c0_c1
		alpha_r = det_c0_x / det_c0_c1
	var eps := maxf(seg_len * 1.0e-6, 1e-9)
	var alpha_max := seg_len * MAX_HANDLE_RATIO
	if alpha_l < eps or alpha_r < eps or alpha_l > alpha_max or alpha_r > alpha_max:
		alpha_l = seg_len / 3.0
		alpha_r = seg_len / 3.0

	var seg := _Seg.new()
	seg.p0 = p0
	seg.c0 = p0 + t_hat1 * alpha_l
	seg.c1 = p3 + t_hat2 * alpha_r
	seg.p3 = p3
	return seg


## Max, over every interior sample, of its distance to the fitted curve at its OWN parameter (not
## re-projected -- the same simplification the reference algorithm makes; `_reparameterize` is what
## corrects `u` towards the true closest point over several iterations). Endpoints are excluded --
## the fit pins them exactly by construction.
static func _compute_max_error(points: PackedVector2Array, bez: _Seg, u: PackedFloat32Array) -> _FitResult:
	var res := _FitResult.new()
	res.max_error = 0.0
	res.split_point = points.size() / 2
	var max_sq := 0.0
	for i in range(1, points.size() - 1):
		var p := Bezier.cubic_point(bez.p0, bez.c0, bez.c1, bez.p3, u[i])
		var d := points[i].distance_squared_to(p)
		if d > max_sq:
			max_sq = d
			res.split_point = i
	res.max_error = sqrt(max_sq)
	return res


## One Newton-Raphson step per point, moving each `u[i]` toward the true closest parameter on `bez`
## -- lets a fit that just missed tolerance re-solve `_generate_bezier` against a better
## parameterization instead of immediately splitting.
static func _reparameterize(points: PackedVector2Array, u: PackedFloat32Array, bez: _Seg) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(points.size())
	for i in points.size():
		out[i] = _newton_raphson(bez, points[i], u[i])
	return out


static func _newton_raphson(bez: _Seg, p: Vector2, u: float) -> float:
	var q := Bezier.cubic_point(bez.p0, bez.c0, bez.c1, bez.p3, u)
	var q1 := _cubic_deriv1(bez, u)
	var q2 := _cubic_deriv2(bez, u)
	var diff := q - p
	var num := diff.dot(q1)
	var den := q1.dot(q1) + diff.dot(q2)
	if absf(den) < 1e-12:
		return u
	return clampf(u - num / den, 0.0, 1.0)


static func _cubic_deriv1(bez: _Seg, t: float) -> Vector2:
	var it := 1.0 - t
	return 3.0 * it * it * (bez.c0 - bez.p0) + 6.0 * it * t * (bez.c1 - bez.c0) + 3.0 * t * t * (bez.p3 - bez.c1)


static func _cubic_deriv2(bez: _Seg, t: float) -> Vector2:
	var it := 1.0 - t
	return 6.0 * it * (bez.c1 - 2.0 * bez.c0 + bez.p0) + 6.0 * t * (bez.p3 - 2.0 * bez.c1 + bez.c0)


## Forward tangent at `points[i]` by central difference -- used as the shared tangent direction
## between the two halves of a split (negated for the left half's END tangent, as-is for the right
## half's START tangent, keeping the split point tangent-continuous, G1, across the join).
static func _center_tangent(points: PackedVector2Array, i: int) -> Vector2:
	var d := points[i + 1] - points[i - 1]
	if d.length_squared() < 1e-12:
		d = points[i] - points[i - 1]
	return d.normalized() if d.length_squared() > 1e-12 else Vector2(1.0, 0.0)


## A fitted (or verbatim) segment whose control points both land within `tol * 0.5` of the straight
## chord gets zeroed to a genuine STRAIGHT edge instead of a visually-flat CUBIC -- a collinear
## control point is a common least-squares outcome for a run of collinear source points (their
## contribution to the fit cancels out, leaving only the fallback chord/3 handle length, which still
## lies exactly ON the chord), and emitting it as CUBIC would cost real per-frame sampling
## (CLAUDE.md "Face polygons are tessellated... once") for a curve that draws no bow at all.
static func _straighten_if_flat(seg: _Seg, tol: float) -> void:
	var slack := tol * 0.5
	if _near_chord(seg.p0, seg.p3, seg.c0, slack) and _near_chord(seg.p0, seg.p3, seg.c1, slack):
		seg.c0 = seg.p0
		seg.c1 = seg.p3


static func _near_chord(p0: Vector2, p3: Vector2, p: Vector2, tol: float) -> bool:
	if p0 == p3:
		return p.distance_to(p0) <= tol
	var closest := Geometry2D.get_closest_point_to_segment(p, p0, p3)
	return p.distance_to(closest) <= tol


# --- assembly back into an SvgSubpath ---------------------------------------------------------

## Exact de Casteljau split of `seg` at its midpoint -- used only by the rare safety net that pads a
## closed result back up to 3 anchors (a face needs at least 3 to bound an area). Splits the longest
## segment by chord length, so the pad-out is as visually unobtrusive as possible.
static func _split_segment(seg: _Seg) -> Array[_Seg]:
	var p01 := (seg.p0 + seg.c0) * 0.5
	var p12 := (seg.c0 + seg.c1) * 0.5
	var p23 := (seg.c1 + seg.p3) * 0.5
	var p012 := (p01 + p12) * 0.5
	var p123 := (p12 + p23) * 0.5
	var mid := (p012 + p123) * 0.5
	var left := _Seg.new()
	left.p0 = seg.p0
	left.c0 = p01
	left.c1 = p012
	left.p3 = mid
	var right := _Seg.new()
	right.p0 = mid
	right.c0 = p123
	right.c1 = p23
	right.p3 = seg.p3
	return [left, right]


## A closed TWO-anchor subpath -- a lens/crescent drawn as two bowed segments, a common way to author
## a mouth or an eyelid -- padded to 3 anchors by the same exact midpoint split, its shape untouched.
## It used to be returned as-is, and every grid face needs 3 corners, so `SvgToGrid` dropped it as
## "collapsed": the viking draft lost its mouth and lower lip that way (2026-09-23). Public because
## `SvgToGrid` no longer refits (see its class doc) -- padding a lens is the one piece of the fit its
## conversion still needs, and it is exact.
static func pad_lens(sp: SvgSubpath) -> SvgSubpath:
	if sp.is_straight():
		return sp.clone()  # two straight segments over one chord enclose no area -- nothing to keep
	var segs: Array[_Seg] = []
	for a in sp.anchors.size():
		var b := (a + 1) % sp.anchors.size()
		var seg := _Seg.new()
		seg.p0 = sp.anchors[a]
		seg.c0 = sp.anchors[a] + sp.out_handles[a]
		seg.c1 = sp.anchors[b] + sp.in_handles[b]
		seg.p3 = sp.anchors[b]
		segs.append(seg)
	while segs.size() < 3:
		segs = _split_longest(segs)
	return _assemble(segs, true)


static func _split_longest(segs: Array[_Seg]) -> Array[_Seg]:
	var longest_i := 0
	var longest_len := -1.0
	for i in segs.size():
		var l := segs[i].p0.distance_to(segs[i].p3)
		if l > longest_len:
			longest_len = l
			longest_i = i
	var halves := _split_segment(segs[longest_i])
	var out: Array[_Seg] = []
	for i in segs.size():
		if i == longest_i:
			out.append(halves[0])
			out.append(halves[1])
		else:
			out.append(segs[i])
	return out


## The one place absolute {p0,c0,c1,p3} segments become SvgSubpath's own anchor-relative handles --
## each anchor's out-handle comes from its own segment's `c0`, its in-handle from the PRECEDING
## segment's `c1` (wrapping around for a closed result).
static func _assemble(all_segs: Array[_Seg], closed: bool) -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = closed
	var m := all_segs.size()
	if m == 0:
		return out
	var anchors := PackedVector2Array()
	var in_h := PackedVector2Array()
	var out_h := PackedVector2Array()
	for i in m:
		var seg := all_segs[i]
		anchors.append(seg.p0)
		out_h.append(seg.c0 - seg.p0)
		if i == 0:
			in_h.append((all_segs[m - 1].c1 - seg.p0) if closed else Vector2.ZERO)
		else:
			in_h.append(all_segs[i - 1].c1 - seg.p0)
	if not closed:
		var last := all_segs[m - 1]
		anchors.append(last.p3)
		in_h.append(last.c1 - last.p3)
		out_h.append(Vector2.ZERO)
	out.anchors = anchors
	out.in_handles = in_h
	out.out_handles = out_h
	return out


## Caps `tol` to a fraction of the subpath's own bbox diagonal, so a caller's coarse tolerance can
## never flatten away a shape smaller than the tolerance itself (an eye, a speck).
static func _effective_tolerance(sp: SvgSubpath, tol: float) -> float:
	var bbox := Rect2(sp.anchors[0], Vector2.ZERO)
	for p in sp.anchors:
		bbox = bbox.expand(p)
	return minf(tol, maxf(bbox.size.length() * MAX_REL_TOLERANCE, 0.0001))
