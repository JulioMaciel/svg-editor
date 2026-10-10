class_name SnapRepair
extends RefCounted
## Gives back the faces a 0.1-grid snap broke. A scale (`TopologyOps.scale_target`) rounds every
## vertex to the 0.1 grid on its own while curve handles scale exactly, so two boundary runs closer
## than the grid can end up crossing, and two corners of one sliver can land on the same point. On a
## real fit (maga5.5_grid, 48x84 -> 19x31 cells) the SAME factor without the snap broke 0 of 294 faces
## and with it 20: 12 slivers collapsed below 3 corners and 8 faces self-crossed, one of which the
## canvas then could not fill at all (2026-09-24).
##
## The repair stays ON the 0.1 grid (CLAUDE.md: never finer than one decimal digit, Layer Outline
## excepted) and never moves a vertex further than the other corners of the 0.1 cell its exact
## position lies in -- at most 0.14 cells, under one baked texel at a fit's 8 texels per cell. Per
## broken face:
##  1. vertex moves, greedy: among the vertices ending a bad side (one that crosses the boundary or
##     sits on a single point), try every other corner of each one's 0.1 cell and take the move that
##     removes the most bad crossings, until the face draws or no move helps;
##  2. then bow shrinking: the bad sides' curve handles scaled toward straight, in steps;
##  3. no success -> every change to that face is undone (the caller's audit reports it).
## A move is refused when it stops any protected face that still draws from drawing, so a repair can
## never trade one broken shape for another. "Draws" is the renderer's own test (ear clipping of the
## sampled ring, `RingRefit.is_simple_ring`), the one FitCanvas audits with. Pure: no UI, no history.

## Accepted vertex moves per face before giving up.
const MAX_MOVES := 12
## Bow scale factors tried, mildest first, against each bad side's handles as the snap left them.
const BOW_STEPS: Array[float] = [0.75, 0.5, 0.25, 0.0]


## Repairs every face of `fids` that does not draw. `exact` maps each MOVABLE vertex to its unrounded
## position (a vertex it lacks is never moved -- the caller leaves derived and Component-addressed
## vertices out); `protect` is the set of face ids whose drawing a move must not break. Returns how
## many faces were brought back.
##
## A vertex is never moved ALONE off a flush seam: every movable vertex that shared its exact position
## (a TWIN -- the pieces of a compound along their cut lines, a Subtract seam, a Split's halves: faces
## that meet at identical positions without sharing vertex ids) and still sits where it sits moves with
## it, and a bent side's twin side is straightened with it -- or the seam opens a sliver gap.
static func repair(doc: AssetDocument, fids: Array[int], exact: Dictionary[int, Vector2],
		protect: Dictionary[int, bool]) -> int:
	var twins := twin_groups(exact)
	var fixed := 0
	for fid in fids:
		var f := doc.faces.get_face(fid)
		if f == null or f.loop.size() < 3 or draws(doc, f):
			continue
		if _repair_face(doc, f, fid, exact, protect, twins):
			fixed += 1
	return fixed


## Exact position -> every movable vertex at it, for positions shared by 2+ vertices only.
static func twin_groups(exact: Dictionary[int, Vector2]) -> Dictionary:
	var by_pos: Dictionary = {}
	for vid in exact:
		var p: Vector2 = exact[vid]
		if not by_pos.has(p):
			by_pos[p] = []
		(by_pos[p] as Array).append(vid)
	var out: Dictionary = {}
	for p in by_pos:
		if (by_pos[p] as Array).size() > 1:
			out[p] = by_pos[p]
	return out


## `vid` plus each of its twins still sitting exactly where it sits now -- what moves as one.
static func movers(doc: AssetDocument, vid: int, exact: Dictionary[int, Vector2], twins: Dictionary) -> Array[int]:
	var out: Array[int] = [vid]
	if not exact.has(vid):
		return out
	var here := doc.vertices.get_pos(vid)
	for t in (twins.get(exact[vid], []) as Array):
		if int(t) != vid and doc.vertices.get_pos(int(t)) == here:
			out.append(int(t))
	return out


static func _set_all(doc: AssetDocument, vids: Array[int], p: Vector2) -> void:
	for v in vids:
		doc.vertices.set_pos(v, p)


## Every protected face other than `fid` using any of `vids` that draws right now.
static func _guard(doc: AssetDocument, vids: Array[int], fid: int, protect: Dictionary[int, bool]) -> Array[FaceData]:
	var out: Array[FaceData] = []
	for v in vids:
		for g in _drawing_neighbours(doc, v, fid, protect):
			if not out.has(g):
				out.append(g)
	return out


## The renderer's own criterion: a real loop, no two consecutive corners on one point, and a sampled
## boundary ear clipping accepts (the ring `FaceBoundarySampler.face_polygon` builds).
static func draws(doc: AssetDocument, f: FaceData) -> bool:
	if f == null or f.loop.size() < 3:
		return false
	if not sides_draw(FaceBoundarySampler.face_sides(doc, f)):
		return false
	for ring in f.holes:
		if ring.size() < 3 or not sides_draw(FaceBoundarySampler.ring_sides(doc, ring)):
			return false
	return true


## `draws` on already-sampled sides -- what lets the repair judge a move after re-sampling only the
## two sides it touched, rather than the whole ring.
static func sides_draw(sides: Array[PackedVector2Array]) -> bool:
	for s in sides:
		if _is_point(s):
			return false
	return RingRefit.is_simple_ring(_joined(sides))


## The sides joined back into `FaceBoundarySampler.face_polygon`'s ring: each side's first point is
## the previous side's last, and the closing point is dropped.
static func _joined(sides: Array[PackedVector2Array]) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in sides.size():
		pts.append_array(sides[i] if i == 0 else sides[i].slice(1))
	if pts.size() > 1 and pts[0] == pts[pts.size() - 1]:
		pts.resize(pts.size() - 1)
	return pts


## The other corners of the 0.1 cell `exact` lies in (every 0.1-grid rounding of it but `here`),
## nearest first.
static func grid_options(exact: Vector2, here: Vector2) -> Array[Vector2]:
	var xs: Array[float] = [floorf(exact.x * 10.0) / 10.0, ceilf(exact.x * 10.0) / 10.0]
	var ys: Array[float] = [floorf(exact.y * 10.0) / 10.0, ceilf(exact.y * 10.0) / 10.0]
	var out: Array[Vector2] = []
	for x: float in xs:
		for y: float in ys:
			var p := TopologyOps.snap_decimal(Vector2(x, y))
			if p != here and not out.has(p):
				out.append(p)
	out.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return a.distance_squared_to(exact) < b.distance_squared_to(exact))
	return out


## Indices of the sides (`FaceBoundarySampler.face_sides`) that are bad: collapsed onto one point,
## crossing themselves, or crossing another side.
static func bad_sides(sides: Array[PackedVector2Array]) -> PackedInt32Array:
	var n := sides.size()
	var boxes := _boxes(sides)
	var bad: Dictionary[int, bool] = {}
	for i in n:
		if _is_point(sides[i]) or _self_crossings(sides[i]) > 0:
			bad[i] = true
		for j in range(i + 1, n):
			if _touch(boxes[i], boxes[j]) and _pair_crossings(sides, i, j) > 0:
				bad[i] = true
				bad[j] = true
	var out := PackedInt32Array()
	for i in n:
		if bad.has(i):
			out.append(i)
	return out


# ---------------------------------------------------------------------------------------------

static func _repair_face(doc: AssetDocument, f: FaceData, fid: int, exact: Dictionary[int, Vector2],
		protect: Dictionary[int, bool], twins: Dictionary) -> bool:
	var moved: Dictionary[int, Vector2] = {}  # vertex -> where the snap had put it
	for _move in MAX_MOVES:
		var sides := FaceBoundarySampler.face_sides(doc, f)
		var bad := bad_sides(sides)
		if bad.is_empty():
			break
		var best_gain := 0
		var best_vid := -1
		var best_pos := Vector2.ZERO
		for vid in _ends(f, bad):
			if not exact.has(vid):
				continue
			var here := doc.vertices.get_pos(vid)
			var group := movers(doc, vid, exact, twins)
			var touched := _sides_at(f, vid)
			var before := _badness(sides, touched)
			var guard := _guard(doc, group, fid, protect)
			for opt in grid_options(exact[vid], here):
				_set_all(doc, group, opt)
				if not _all_draw(doc, guard):
					continue
				var trial: Array[PackedVector2Array] = sides.duplicate()
				for s in touched:
					trial[s] = FaceBoundarySampler.side(doc, int(f.loop[s]), int(f.loop[(s + 1) % f.loop.size()]))
				if sides_draw(trial):
					for m in group:
						_remember(moved, m, here)
					return true
				var gain := before - _badness(trial, touched)
				if gain > best_gain:
					best_gain = gain
					best_vid = vid
					best_pos = opt
			_set_all(doc, group, here)
		if best_vid == -1:
			break
		var best_group := movers(doc, best_vid, exact, twins)
		for m in best_group:
			_remember(moved, m, doc.vertices.get_pos(m))
		_set_all(doc, best_group, best_pos)
	if draws(doc, f) or _shrink_bows(doc, f, fid, exact, protect, twins):
		return true
	for vid in moved:
		doc.vertices.set_pos(vid, moved[vid])
	return false


static func _remember(moved: Dictionary[int, Vector2], vid: int, pos: Vector2) -> void:
	if not moved.has(vid):
		moved[vid] = pos


## Step 2: the bad sides' curve handles scaled toward straight (BOW_STEPS), only on sides whose both
## ends are movable (never a derived or Component-addressed edge). A side scaled all the way down is
## stored STRAIGHT rather than as a curve that merely looks straight. Restores every handle on failure.
static func _shrink_bows(doc: AssetDocument, f: FaceData, fid: int, exact: Dictionary[int, Vector2],
		protect: Dictionary[int, bool], twins: Dictionary = {}) -> bool:
	var n := f.loop.size()
	var edges: Array[EdgeData] = []
	var saved: Array[Dictionary] = []
	var guard: Array[FaceData] = []
	for s in bad_sides(FaceBoundarySampler.face_sides(doc, f)):
		var va := int(f.loop[s])
		var vb := int(f.loop[(s + 1) % n])
		if not exact.has(va) or not exact.has(vb):
			continue
		# The side itself, then its TWIN side on the far side of a flush seam (an edge between twins of
		# both ends) -- straightened together, or the seam's two curves part.
		var group_a := movers(doc, va, exact, twins)
		var group_b := movers(doc, vb, exact, twins)
		for ta in group_a:
			for tb in group_b:
				var eid := doc.edges.find_between(ta, tb)
				var e := doc.edges.get_edge(eid) if eid != -1 else null
				if e == null or not e.is_curved() or edges.has(e):
					continue
				edges.append(e)
				saved.append({"curve": e.curve, "cp1": e.cp1, "cp2": e.cp2,
					"extra_cp1": e.extra_cp1.duplicate(), "extra_cp2": e.extra_cp2.duplicate()})
		for g in _guard(doc, group_a + group_b, fid, protect):
			if not guard.has(g):
				guard.append(g)
	if edges.is_empty():
		return false
	for k in BOW_STEPS:
		for i in edges.size():
			_scale_bow(edges[i], saved[i], k)
		if draws(doc, f) and _all_draw(doc, guard):
			return true
	for i in edges.size():
		_scale_bow(edges[i], saved[i], 1.0)
	return false


static func _scale_bow(e: EdgeData, was: Dictionary, k: float) -> void:
	var extra1: Array[Vector2] = []
	var extra2: Array[Vector2] = []
	if k > 0.0:
		for p: Vector2 in (was["extra_cp1"] as Array):
			extra1.append(p * k)
		for p: Vector2 in (was["extra_cp2"] as Array):
			extra2.append(p * k)
	e.curve = int(was["curve"]) if k > 0.0 else EdgeData.CurveKind.STRAIGHT
	e.cp1 = (was["cp1"] as Vector2) * k
	e.cp2 = (was["cp2"] as Vector2) * k
	e.extra_cp1 = extra1
	e.extra_cp2 = extra2


## Protected faces other than `fid` that use `vid` and draw right now -- a move must keep them drawing.
static func _drawing_neighbours(doc: AssetDocument, vid: int, fid: int,
		protect: Dictionary[int, bool]) -> Array[FaceData]:
	var out: Array[FaceData] = []
	for g in doc.faces.using_vertex(vid):
		if g != fid and protect.has(g):
			var gf := doc.faces.get_face(g)
			if draws(doc, gf):
				out.append(gf)
	return out


static func _all_draw(doc: AssetDocument, faces: Array[FaceData]) -> bool:
	for g in faces:
		if not draws(doc, g):
			return false
	return true


## The vertices at either end of the `bad` sides of `f`, each once.
static func _ends(f: FaceData, bad: PackedInt32Array) -> Array[int]:
	var n := f.loop.size()
	var out: Array[int] = []
	for s in bad:
		var pair: Array[int] = [int(f.loop[s]), int(f.loop[(s + 1) % n])]
		for vid in pair:
			if not out.has(vid):
				out.append(vid)
	return out


## The two sides of `f` that end at `vid`.
static func _sides_at(f: FaceData, vid: int) -> PackedInt32Array:
	var n := f.loop.size()
	for i in n:
		if int(f.loop[i]) == vid:
			return PackedInt32Array([(i - 1 + n) % n, i])
	return PackedInt32Array()


## Bad crossings the `touched` sides take part in (each pair once) plus how many of them collapsed
## onto a point -- moving one vertex changes only the two sides it ends, so comparing this before and
## after a move is the whole ring's change in crossings.
static func _badness(sides: Array[PackedVector2Array], touched: PackedInt32Array) -> int:
	var n := sides.size()
	var boxes := _boxes(sides)
	var bad := 0
	for t in touched:
		if _is_point(sides[t]):
			bad += 1
		bad += _self_crossings(sides[t])
		for j in n:
			if j == t or (touched.has(j) and j < t):
				continue
			if _touch(boxes[t], boxes[j]):
				bad += _pair_crossings(sides, t, j)
	return bad


## Crossings between sides `i` and `j`. The one segment pair that meets at a shared corner only
## counts when it FOLDS BACK over itself (a zero-area spike ear clipping rejects just the same).
static func _pair_crossings(sides: Array[PackedVector2Array], i: int, j: int) -> int:
	var n := sides.size()
	var a := sides[i]
	var b := sides[j]
	var a_then_b := (i + 1) % n == j  # a's last segment meets b's first at their shared corner
	var b_then_a := (j + 1) % n == i
	var count := 0
	for p in a.size() - 1:
		for q in b.size() - 1:
			if (a_then_b and p == a.size() - 2 and q == 0) or (b_then_a and q == b.size() - 2 and p == 0):
				if _collinear_overlap(a[p], a[p + 1], b[q], b[q + 1]):
					count += 1
			elif _segments_hit(a[p], a[p + 1], b[q], b[q + 1]):
				count += 1
	return count


static func _self_crossings(a: PackedVector2Array) -> int:
	var count := 0
	for p in a.size() - 1:
		if p + 2 < a.size() and _collinear_overlap(a[p], a[p + 1], a[p + 1], a[p + 2]):
			count += 1
		for q in range(p + 2, a.size() - 1):
			if _segments_hit(a[p], a[p + 1], a[q], a[q + 1]):
				count += 1
	return count


## True when segments a0-a1 and b0-b1 cross, touch, or run along each other.
static func _segments_hit(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> bool:
	return Geometry2D.segment_intersects_segment(a0, a1, b0, b1) != null or _collinear_overlap(a0, a1, b0, b1)


## True when b0-b1 lies on a0-a1's line and the two share a stretch of positive length --
## `segment_intersects_segment` reports no hit for parallel segments, overlapping or not.
static func _collinear_overlap(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2) -> bool:
	var d := a1 - a0
	var len2 := d.length_squared()
	if len2 <= 0.0:
		return false
	var tol := 1e-9 * len2
	if absf(d.cross(b0 - a0)) > tol or absf(d.cross(b1 - a0)) > tol:
		return false
	var t0 := d.dot(b0 - a0) / len2
	var t1 := d.dot(b1 - a0) / len2
	return minf(maxf(t0, t1), 1.0) - maxf(minf(t0, t1), 0.0) > 1e-9


## A side whose two ends sit on one point: zero-length when straight, a closed loop when curved.
static func _is_point(a: PackedVector2Array) -> bool:
	return a.size() < 2 or a[0] == a[a.size() - 1]


static func _boxes(sides: Array[PackedVector2Array]) -> Array[Rect2]:
	var out: Array[Rect2] = []
	for s in sides:
		out.append(RegionBool.bbox(s))
	return out


static func _touch(a: Rect2, b: Rect2) -> bool:
	return a.grow(1e-6).intersects(b, true)
