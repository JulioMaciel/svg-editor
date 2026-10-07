class_name RimFit
extends RefCounted
## Fits a Layer Outline rim (a densified ring) so its STRAIGHT sides stay exactly straight and every curve
## between them is fitted on its own. See .claude/docs/LAYER_OUTLINES.md "Refit".
##
## Why it exists: `RingRefit.fit_ring` fits the whole ring to the fewest cubics within the tolerance, and a
## rim round a boxy shape is straight sides joined by round corners -- with no sharp corner for
## BezierFit to break at (`CORNER_ANGLE_DEG`), a cubic happily spans a corner arc AND the straight side
## beside it, bowing that side by up to the fit tolerance (a tenth of the rim width). Round corners made
## that visible: a square's rim came out lopsided, with only six anchors. The old coarse round join
## clipped every corner to a chamfer, which fit as an exact octagon, so nothing ever showed it.
##
## So the ring is cut at the ends of every straight SIDE: a side becomes ONE straight segment and each
## stretch between sides (a corner arc, a curve of the art) is fitted alone by BezierFit as an open chain.
## A rounded square is then exactly its four sides and four arcs; a ring with no side (a circle of art) is
## left to the whole-ring fit (`fit` returns null).
##
## What makes a run of edges a SIDE rather than one facet of a flattened curve: it is long (`RUN_MIN_STEPS`
## rim widths), AND the ring turns by at least `SIDE_MIN_TURN` between it and the next long run on either
## side. A curve flattened into facets turns by a few degrees from facet to facet (a polygon's offset is
## its facets joined by tiny round-join chords); a corner of the art turns by tens, spread over its arc.
## Read as sides, a circle's facets would mint hundreds of anchors where the whole-ring fit needs a handful.

## How far (radians, ~0.6 degrees) a run's edges may drift from its FIRST edge's direction -- measured
## against the first, never edge to edge, so a gentle curve cannot creep along as one run.
const RUN_ANGLE_EPS := 0.01
## A side is at least this many densify steps long (a step is one rim width): anything shorter is left to
## the fit with the curves around it.
const RUN_MIN_STEPS := 2.0
## The ring turns by at least this (radians, 20 degrees) between a side and the next long run on either side.
const SIDE_MIN_TURN := 0.35


## One stretch of the ring: edges `first` .. `first + count - 1` (indices into the cleaned ring, wrapping),
## `length` long in all.
class _Piece extends RefCounted:
	var first: int
	var count: int
	var length: float
	var straight: bool


## `ring` (a densified, simple ring) as straight sides plus fitted chains, within `tol`; `step` is the
## densify step the sides are measured in. Null when there is no side to preserve, when the ring is too
## small or degenerate to cut, or when the result drifts past the fit's own area guard -- the caller then
## fits the whole ring as before.
static func fit(ring: PackedVector2Array, step: float, tol: float) -> SvgSubpath:
	var pts := RingRefit.drop_near_duplicates(ring, tol * RingRefit.DEDUPE_FRACTION)
	var n := pts.size()
	if n < 4:
		return null
	var dirs := PackedVector2Array()
	var lens := PackedFloat32Array()
	for i in n:
		var d := pts[(i + 1) % n] - pts[i]
		var l := d.length()
		if l <= 1e-9:
			return null
		dirs.append(d / l)
		lens.append(l)
	var pieces := _pieces(dirs, lens, step * RUN_MIN_STEPS)
	var any_straight := false
	for piece in pieces:
		any_straight = any_straight or piece.straight
	if not any_straight:
		return null
	var sp := _assemble(pts, pieces, tol)
	if sp == null or sp.anchors.size() < 3 or not RingRefit.within_drift(pts, sp, tol):
		return null
	return sp


## The ring cut into pieces in walk order, starting at the first break in direction so no side wraps past
## the start. Every maximal run of near-parallel edges is a SIDE (`straight`) when `_is_side` says so;
## consecutive runs that are not merge into one free chain (a corner arc, a curve).
static func _pieces(dirs: PackedVector2Array, lens: PackedFloat32Array, min_len: float) -> Array[_Piece]:
	var n := dirs.size()
	var start := -1
	for i in n:
		if absf(dirs[(i + n - 1) % n].angle_to(dirs[i])) > RUN_ANGLE_EPS:
			start = i
			break
	var out: Array[_Piece] = []
	if start == -1:
		return out  # every edge parallel: not a ring
	var runs: Array[_Piece] = []
	var i := 0
	while i < n:
		var run := _Piece.new()
		run.first = (start + i) % n
		run.count = 1
		run.length = lens[run.first]
		while i + run.count < n:
			var nxt := (start + i + run.count) % n
			if absf(dirs[run.first].angle_to(dirs[nxt])) > RUN_ANGLE_EPS:
				break
			run.length += lens[nxt]
			run.count += 1
		runs.append(run)
		i += run.count
	_mark_sides(runs, dirs, min_len)
	for run in runs:
		var last: _Piece = out.back() if not out.is_empty() else null
		if not run.straight and last != null and not last.straight:
			last.count += run.count  # a free chain keeps growing
			last.length += run.length
		else:
			out.append(run)
	# The walk began at a break, not at the start of a curve: a free chain that straddles it came out as two.
	if out.size() > 2 and not out[0].straight and not out.back().straight:
		var tail: _Piece = out.back()
		tail.count += out[0].count
		tail.length += out[0].length
		out.remove_at(0)
	return out


## Sets `straight` on every run that is a side: at least `min_len` long, with the ring turning by at least
## SIDE_MIN_TURN on the way to the next long run AND on the way from the previous one. With a single long
## run the "next" and "previous" are that run itself, round the whole ring.
static func _mark_sides(runs: Array[_Piece], dirs: PackedVector2Array, min_len: float) -> void:
	var m := runs.size()
	var long_runs: Array[int] = []
	for k in m:
		if runs[k].length >= min_len:
			long_runs.append(k)
	if long_runs.is_empty():
		return
	# turn_after[t]: the ring's total turn from long run long_runs[t] to the next long run (a full circuit
	# when it is the only one) -- the sum over consecutive runs of the angle between their directions.
	var turn_after: Array[float] = []
	for t in long_runs.size():
		var from := long_runs[t]
		var to := long_runs[(t + 1) % long_runs.size()]
		var steps := (to - from + m) % m
		if steps == 0:
			steps = m
		var turn := 0.0
		for s in steps:
			var a := dirs[runs[(from + s) % m].first]
			var b := dirs[runs[(from + s + 1) % m].first]
			turn += absf(a.angle_to(b))
		turn_after.append(turn)
	for t in long_runs.size():
		var before := turn_after[(t + long_runs.size() - 1) % long_runs.size()]
		runs[long_runs[t]].straight = turn_after[t] >= SIDE_MIN_TURN and before >= SIDE_MIN_TURN


## The pieces as one closed subpath: a side (or a lone edge) is a straight segment, a chain of two or more
## edges is fitted as an open chain by BezierFit. A junction anchor takes its incoming handle from the
## piece before and its outgoing handle from the piece after.
static func _assemble(pts: PackedVector2Array, pieces: Array[_Piece], tol: float) -> SvgSubpath:
	var n := pts.size()
	var sp := SvgSubpath.new()
	sp.closed = true
	var pending_in := Vector2.ZERO
	for piece in pieces:
		if piece.straight or piece.count == 1:
			sp.add_anchor(pts[piece.first], pending_in, Vector2.ZERO)
			pending_in = Vector2.ZERO
			continue
		var chain := SvgSubpath.new()
		chain.closed = false
		for k in piece.count + 1:
			chain.add_anchor(pts[(piece.first + k) % n])
		var fitted := BezierFit.fit_subpath(chain, tol)
		if fitted == null or fitted.anchors.size() < 2:
			return null
		var m := fitted.anchors.size()
		sp.add_anchor(fitted.anchors[0], pending_in, fitted.out_handles[0])
		for k in range(1, m - 1):
			sp.add_anchor(fitted.anchors[k], fitted.in_handles[k], fitted.out_handles[k])
		pending_in = fitted.in_handles[m - 1]
	if sp.anchors.is_empty():
		return null
	sp.in_handles[0] = pending_in  # the last piece's end is the first anchor
	return sp
