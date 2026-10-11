class_name RasterRingFit
extends RefCounted
## Step 3 of Trace Image (.claude/docs/RASTER_TRACE.md): a lattice ring (`RasterContour`) -> a smooth closed
## `SvgSubpath`. Pure.
##
## A pixel boundary is a staircase, and `BezierFit` pins every 90-degree anchor as a corner, so fitting it raw would
## return it untouched. The ring is therefore split at its REAL corners -- a turn between two long straight runs
## (a crate's corner, a rectangle) -- and each piece between them is low-pass filtered with its ends held fixed
## ([1 2 1] / 4, a few passes) before `BezierFit.fit_subpath` collapses it to the fewest cubics within `tol`. Anything
## else (a 45-degree edge is all one-pixel runs, a shallow slope is long runs joined by one-pixel jogs) reads as a
## smooth curve, which is what it is. A ring with no real corner (a circle) is filtered cyclically and fitted closed.

## A turn is a corner only when BOTH runs meeting at it are at least this many pixels.
const CORNER_RUN := 4
## Douglas-Peucker slack applied to the filtered ring before fitting, as a share of the fit tolerance.
const DECIMATE_SHARE := 0.2


## `ring`: >= 4 lattice points, closed implicitly. `smooth`: the fit tolerance in px (also scales the filter passes).
## A closed SvgSubpath in the ring's own coordinates, or null for a degenerate ring.
static func fit(ring: PackedVector2Array, smooth: float) -> SvgSubpath:
	var n: int = ring.size()
	if n < 4:
		return null
	var tol: float = maxf(smooth, 0.2)
	var passes: int = 2 + roundi(smooth * 3.0)
	var corners: PackedInt32Array = _corners(ring)
	if corners.is_empty():
		var sp := SvgSubpath.new()
		sp.closed = true
		for p in _decimate_ring(_smooth_cyclic(ring, passes), tol * DECIMATE_SHARE):
			sp.add_anchor(p)
		return BezierFit.fit_subpath(sp, tol)
	var pieces: Array[SvgSubpath] = []
	var m: int = corners.size()
	for j in m:
		var a: int = corners[j]
		var b: int = corners[(j + 1) % m]
		var count: int = (b - a + n) % n
		if count == 0:
			count = n  # the ring's only corner: the piece runs all the way round
		var pts := PackedVector2Array()
		for s in count + 1:
			pts.append(ring[(a + s) % n])
		var open := SvgSubpath.new()
		for p in _decimate(_smooth_open(pts, passes), tol * DECIMATE_SHARE):
			open.add_anchor(p)
		pieces.append(BezierFit.fit_subpath(open, tol))
	return _join(pieces)


## Indices of the ring's real corners, ascending.
static func _corners(ring: PackedVector2Array) -> PackedInt32Array:
	var n: int = ring.size()
	var turns := PackedInt32Array()
	for i in n:
		var prev: Vector2 = ring[(i + n - 1) % n]
		var cur: Vector2 = ring[i]
		var nxt: Vector2 = ring[(i + 1) % n]
		if (cur - prev) != (nxt - cur):
			turns.append(i)
	var out := PackedInt32Array()
	var t: int = turns.size()
	if t < 2:
		return out
	for j in t:
		var before: int = (turns[j] - turns[(j + t - 1) % t] + n) % n
		var after: int = (turns[(j + 1) % t] - turns[j] + n) % n
		if before >= CORNER_RUN and after >= CORNER_RUN:
			out.append(turns[j])
	return out


static func _smooth_open(pts: PackedVector2Array, passes: int) -> PackedVector2Array:
	var m: int = pts.size()
	var a: PackedVector2Array = pts
	if m < 3:
		return a
	for _p in passes:
		var b: PackedVector2Array = a.duplicate()
		for i in range(1, m - 1):
			b[i] = (a[i - 1] + a[i] * 2.0 + a[i + 1]) * 0.25
		a = b
	return a


static func _smooth_cyclic(pts: PackedVector2Array, passes: int) -> PackedVector2Array:
	var m: int = pts.size()
	var a: PackedVector2Array = pts
	for _p in passes:
		var b: PackedVector2Array = a.duplicate()
		for i in m:
			b[i] = (a[(i + m - 1) % m] + a[i] * 2.0 + a[(i + 1) % m]) * 0.25
		a = b
	return a


## Chains fitted open pieces (piece j ends where piece j+1 begins, the last ends where the first begins) into one
## closed subpath. A shared anchor takes its in-handle from the piece that arrives and its out-handle from the one
## that leaves.
static func _join(pieces: Array[SvgSubpath]) -> SvgSubpath:
	var out := SvgSubpath.new()
	out.closed = true
	var arriving := Vector2.ZERO
	for piece in pieces:
		var last: int = piece.size() - 1
		if last < 1:
			return null
		for i in last:
			if i == 0:
				out.add_anchor(piece.anchors[0], arriving, piece.out_handles[0])
			else:
				out.add_anchor(piece.anchors[i], piece.in_handles[i], piece.out_handles[i])
		arriving = piece.in_handles[last]
	out.in_handles[0] = arriving
	return out


## Douglas-Peucker on an OPEN polyline: the endpoints and every point that sticks out more than `eps` from the chord
## being refined. The filtered ring is ~1 px dense; `BezierFit` is ~25x cheaper per ring on what survives, and eps is a
## fraction of the fit tolerance, so it spends none of the tolerance's headroom that matters.
static func _decimate(pts: PackedVector2Array, eps: float) -> PackedVector2Array:
	var n: int = pts.size()
	if n < 3:
		return pts
	var keep := PackedByteArray()
	keep.resize(n)
	keep[0] = 1
	keep[n - 1] = 1
	var eps_sq: float = eps * eps
	var work: Array[Vector2i] = [Vector2i(0, n - 1)]
	while not work.is_empty():
		var seg: Vector2i = work.pop_back()
		var a: Vector2 = pts[seg.x]
		var ab: Vector2 = pts[seg.y] - a
		var len_sq: float = ab.length_squared()
		var worst: float = 0.0
		var at: int = -1
		for i in range(seg.x + 1, seg.y):
			var t: float = clampf((pts[i] - a).dot(ab) / len_sq, 0.0, 1.0) if len_sq > 0.000001 else 0.0
			var d: float = pts[i].distance_squared_to(a + ab * t)
			if d > worst:
				worst = d
				at = i
		if at >= 0 and worst > eps_sq:
			keep[at] = 1
			work.append(Vector2i(seg.x, at))
			work.append(Vector2i(at, seg.y))
	var out := PackedVector2Array()
	for i in n:
		if keep[i] == 1:
			out.append(pts[i])
	return out


## `_decimate` for a closed ring: split at the point farthest from point 0 so both halves are open polylines.
static func _decimate_ring(pts: PackedVector2Array, eps: float) -> PackedVector2Array:
	var n: int = pts.size()
	if n < 8:
		return pts
	var far: int = 0
	var far_d: float = 0.0
	for i in n:
		var d: float = pts[i].distance_squared_to(pts[0])
		if d > far_d:
			far_d = d
			far = i
	var first: PackedVector2Array = _decimate(pts.slice(0, far + 1), eps)
	var tail: PackedVector2Array = pts.slice(far)
	tail.append(pts[0])
	var second: PackedVector2Array = _decimate(tail, eps)
	var out: PackedVector2Array = first
	for i in range(1, second.size() - 1):
		out.append(second[i])
	return out
