class_name CrackSeal
extends RefCounted
## Seals the CRACKS of a Layer Outline's rim: the thin V that stays where two shapes of the art meet on the
## silhouette (the grown rim keeps the art's sharp concave corner there, so a sliver of background cuts into
## it). A crack is bridged by one straight chord across its opening, the points of the V dropped -- what a
## hand edit of the outline did by dissolving vertices. See .claude/docs/LAYER_OUTLINES.md "Crack seal".
##
## Pure geometry on one ring at a time (`seal`) or on a RegionBool region (`seal_region`). The recipe's
## `cracks` setting and the ring's width decide `mouth` / `min_depth` (`LayerOutline.crack_mouth`).
##
## Why a bridge and not a morphological close (`OutlineContent.close`) or the Merge distance: a close that is
## wide enough to seal the V also fills the art's own narrow notches, and Merge acts on the art, so it leaves the
## crease where two shapes meet. A bridge only touches a concave run whose opening is under `mouth`.

## A concave run is only bridged when it dips at least this far (of the ring's own width) below its chord, so a
## gentle concave curve is never flattened -- only a real V is.
const MIN_DEPTH_PER_WIDTH := 0.25
## AUTO bridges every crack whose opening is under this many ring widths.
const AUTO_MOUTH_PER_WIDTH := 3.0
## A crack is a run with a SHARP concave corner (at least this much turned at one vertex): two shapes meeting make the
## rim's sides cross at an apex, while the smooth bottom of a notch of the art itself (a neckline, a gap between fingers)
## turns the same way over many small steps. Measured on a robe: its six cracks turn 85-173 degrees at the apex, its two
## notch bottoms 21 at most. An inner corner of the art (an L) is a crack too, once it is narrower than `mouth`.
const SHARP_TURN := deg_to_rad(60.0)
## A bridged run's own length stays under this many mouths (a bound on the work, not on the shape: a thin V's two sides
## are several mouths long).
const MAX_PATH_PER_MOUTH := 8.0
## A crack does not flare: no point of the run lies further past either end of its chord than this fraction of the
## chord. A bay with a narrow neck (a bottle) does, and bridging its neck would fill the whole bay.
const FLARE_TOL := 0.25
## Sealing a crack can expose the next one (a double crease), so the ring is swept again up to this often.
const MAX_PASSES := 6
const ANGLE_EPS := 1e-9
## Consecutive points closer than this (cells) are one point -- Clipper leaves such duplicates, and a zero-length
## side has no direction to measure a turn by.
const DEDUPE_EPS := 0.001


## `ring` (wound `TopologyOps.signed_area` > 0, material on the left of every directed side) with every concave
## run whose chord is at most `mouth` long, whose dip is at least `min_depth` and whose sharpest corner turns at least
## `min_turn` replaced by that chord. `ring` itself when nothing qualifies.
static func seal(ring: PackedVector2Array, mouth: float, min_depth: float,
		min_turn: float = SHARP_TURN) -> PackedVector2Array:
	var res := seal_counted(ring, mouth, min_depth, min_turn)
	var out: PackedVector2Array = res["ring"]
	return out


## `seal`, with how many cracks were bridged: {"ring": PackedVector2Array, "bridges": int}.
static func seal_counted(ring: PackedVector2Array, mouth: float, min_depth: float,
		min_turn: float = SHARP_TURN) -> Dictionary:
	var pts := ring
	var made := 0
	for _pass in MAX_PASSES:
		var n := pts.size()
		if n < 5:
			break
		var cands: Array[Vector2i] = []  # (start, span)
		for i in n:
			var span := _best_span(pts, i, mouth)
			if span >= 2 and _depth(pts, i, span) >= min_depth and sharpest_turn(pts, i, span) >= min_turn:
				cands.append(Vector2i(i, span))
		if cands.is_empty():
			break
		cands.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.y > b.y)  # the longest run first
		var taken := PackedByteArray()
		taken.resize(n)
		var drop := PackedByteArray()
		drop.resize(n)
		var accepted := 0
		for c in cands:
			if _overlaps(taken, c.x, c.y, n) or _crosses(pts, c.x, c.y):
				continue
			for k in range(0, c.y + 1):
				taken[(c.x + k) % n] = 1
			for k in range(1, c.y):
				drop[(c.x + k) % n] = 1
			accepted += 1
		if accepted == 0:
			break
		var out := PackedVector2Array()
		for k in n:
			if drop[k] == 0:
				out.append(pts[k])
		pts = out
		made += accepted
	return {"ring": pts, "bridges": made}


## `r` (a RegionBool region) with its outer ring and every hole sealed. A hole is sealed reversed: a crack that
## reaches a hole is a thin spike of the hole, a protrusion of that ring, and the reversed ring sees it as the
## concave run it is. Returns {"region": Dictionary, "bridges": int}; the region is `r` itself when nothing changed.
## `densify` is the step to insert extra points at first (0 = none): a V between two long straight sides has no
## vertex near its apex for a chord to land on.
static func seal_region(r: Dictionary, mouth: float, min_depth: float, densify: float = 0.0,
		min_turn: float = SHARP_TURN) -> Dictionary:
	var count: Array[int] = [0]
	var outer := _sealed(r["outer"], true, mouth, min_depth, densify, min_turn, count)
	var holes: Array[PackedVector2Array] = []
	for h: PackedVector2Array in (r["holes"] as Array):
		holes.append(_sealed(h, false, mouth, min_depth, densify, min_turn, count))
	if count[0] == 0:
		return {"region": r, "bridges": 0}
	return {"region": RegionBool.make(outer, holes), "bridges": count[0]}


## `ring` sealed with the material on its left (`material_left`: an outer ring; a hole has it on the right), in the
## winding it came in; `ring` itself when nothing was bridged. `count[0]` adds the bridges made.
static func _sealed(ring: PackedVector2Array, material_left: bool, mouth: float, min_depth: float, densify: float,
		min_turn: float, count: Array[int]) -> PackedVector2Array:
	var was_positive := TopologyOps.signed_area(ring) > 0.0
	var work := RingRefit.drop_near_duplicates(_wound(ring, material_left), DEDUPE_EPS)
	if densify > 0.0:
		work = RingRefit.densify(work, densify)
	var res := seal_counted(work, mouth, min_depth, min_turn)
	if int(res["bridges"]) == 0:
		return ring
	count[0] += int(res["bridges"])
	var sealed: PackedVector2Array = res["ring"]
	return _wound(sealed, was_positive)


## `ring` wound so its signed area is positive (`positive`) or negative.
static func _wound(ring: PackedVector2Array, positive: bool) -> PackedVector2Array:
	if (TopologyOps.signed_area(ring) > 0.0) == positive:
		return ring
	var rev := ring.duplicate()
	rev.reverse()
	return rev


## The farthest j (as a span from `i`, 2 or more) such that the chord i -> j is at most `mouth` long, the path
## between them is at most MAX_PATH_PER_MOUTH x `mouth`, and every point of that path lies on the material side
## of the chord. The turning angle of `p_k - p_i` is unwrapped as k advances: the chord is one-sided exactly while
## the angle keeps inside a half-turn window below its running minimum. 0 when there is none.
static func _best_span(pts: PackedVector2Array, i: int, mouth: float) -> int:
	var n := pts.size()
	var o := pts[i]
	var max_path := mouth * MAX_PATH_PER_MOUTH
	var v1 := pts[(i + 1) % n] - o
	var ang := atan2(v1.y, v1.x)
	var prev_raw := ang
	var amin := ang
	var amax := ang
	var plen := o.distance_to(pts[(i + 1) % n])
	var valid: Array[int] = []  # the spans whose chord keeps the run on one side, shortest first
	for s in range(2, n - 1):
		var j := (i + s) % n
		plen += pts[(i + s - 1) % n].distance_to(pts[j])
		if plen > max_path:
			break
		var v := pts[j] - o
		var raw := atan2(v.y, v.x)
		ang += wrapf(raw - prev_raw, -PI, PI)
		prev_raw = raw
		if ang <= amin + ANGLE_EPS and ang >= amax - PI - ANGLE_EPS and v.length() <= mouth:
			valid.append(s)
		amin = minf(amin, ang)
		amax = maxf(amax, ang)
		if amax - amin > PI:
			break  # no later chord can keep every point so far on one side
	for k in range(valid.size() - 1, -1, -1):  # the farthest chord that does not flare
		if not _flares(pts, i, valid[k]):
			return valid[k]
	return 0


## Whether some point of the run i..i+span lies past an end of the chord (measured along it) by more than FLARE_TOL of
## the chord's length: the run opens out below its mouth.
static func _flares(pts: PackedVector2Array, i: int, span: int) -> bool:
	var n := pts.size()
	var o := pts[i]
	var c := pts[(i + span) % n] - o
	var len2 := c.length_squared()
	if len2 <= 0.0:
		return true
	for k in range(1, span):
		var t := c.dot(pts[(i + k) % n] - o) / len2
		if t < -FLARE_TOL or t > 1.0 + FLARE_TOL:
			return true
	return false


## The sharpest concave corner (radians turned, 0 when none) among the vertices strictly inside the run i..i+span.
## A rim that wraps two shapes meeting at an angle has its sides cross at a sharp apex; a smooth notch bottom turns the
## same way over many small steps, so no single vertex of it turns much.
static func sharpest_turn(pts: PackedVector2Array, i: int, span: int) -> float:
	var n := pts.size()
	var best := 0.0
	for k in range(1, span):
		var a := pts[(i + k - 1) % n]
		var b := pts[(i + k) % n]
		var c := pts[(i + k + 1) % n]
		var d1 := b - a
		var d2 := c - b
		best = maxf(best, -atan2(d1.cross(d2), d1.dot(d2)))  # concave turns are negative on a signed_area > 0 ring
	return best


## How far the path i..i+span dips below its chord.
static func _depth(pts: PackedVector2Array, i: int, span: int) -> float:
	var n := pts.size()
	var o := pts[i]
	var c := pts[(i + span) % n] - o
	var clen := c.length()
	if clen <= 0.0:
		return 0.0
	var depth := 0.0
	for k in range(1, span):
		depth = maxf(depth, c.cross(pts[(i + k) % n] - o) / clen)
	return depth


static func _overlaps(taken: PackedByteArray, i: int, span: int, n: int) -> bool:
	for k in range(0, span + 1):
		if taken[(i + k) % n] == 1:
			return true
	return false


## Whether the chord i -> i+span meets any side of the ring outside the run it replaces (the run's own sides and
## the two sides at its ends are skipped).
static func _crosses(pts: PackedVector2Array, i: int, span: int) -> bool:
	var n := pts.size()
	var a := pts[i]
	var b := pts[(i + span) % n]
	var box := Rect2(a, Vector2.ZERO).expand(b)
	for k in range(span + 1, n - 1):
		var p := pts[(i + k) % n]
		var q := pts[(i + k + 1) % n]
		if not box.intersects(Rect2(p, Vector2.ZERO).expand(q), true):
			continue
		if Geometry2D.segment_intersects_segment(a, b, p, q) != null:
			return true
	return false
