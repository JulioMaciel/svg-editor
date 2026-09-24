class_name Bezier
extends RefCounted
## Pure bezier evaluation + flatness-driven sample counts, shared by the canvas draw path
## (CanvasView._curve_steps) and the SVG asset model (SvgSubpath.sample / SvgFlatten). Extracted so
## there is ONE flatness rule in the codebase rather than a third tessellator: this project already
## carries two (CanvasView's adaptive one and FaceBoundarySampler's flat CURVE_STEPS := 12, kept
## deliberately frozen so grid assets keep baking byte-identically), and a third would be one too
## many. See CLAUDE.md "Face polygons are tessellated and triangulated once" for why the sample
## count must be flatness-driven and not chord-length-driven.

## Max deviation, in the caller's own units, a sampled curve may have from the true bezier.
const FLATNESS_PX := 0.2
const STEPS_MIN := 3
const STEPS_MAX := 64


static func cubic_point(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return (u * u * u) * p0 + (3.0 * u * u * t) * c0 + (3.0 * u * t * t) * c1 + (t * t * t) * p1


## The part of cubic p0/c0/c1/p1 between parameters `t0` and `t1` (0 <= t0 < t1 <= 1) as its own
## cubic, [p0', c0', c1', p1'] -- exact, by de Casteljau subdivision, so it traces the very same curve.
## An end at 0 or 1 returns the original endpoint itself rather than a re-evaluated one.
static func cubic_segment(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2, t0: float,
		t1: float) -> PackedVector2Array:
	# Right part of the split at t0 ...
	var right := _split(p0, c0, c1, p1, t0)
	var a0 := p0 if t0 <= 0.0 else right[3]
	var a1 := right[4]
	var a2 := right[5]
	var a3 := right[6]
	# ... then the left part of that at t1 re-parameterized onto it.
	if t1 >= 1.0:
		return PackedVector2Array([a0, a1, a2, p1])
	var u := (t1 - t0) / (1.0 - t0)
	var left := _split(a0, a1, a2, a3, u)
	return PackedVector2Array([a0, left[1], left[2], left[3]])


## de Casteljau at `t`: [p0, l1, l2, m, r1, r2, p1] -- the left half is p0/l1/l2/m, the right m/r1/r2/p1.
static func _split(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2, t: float) -> PackedVector2Array:
	var ab := p0.lerp(c0, t)
	var bc := c0.lerp(c1, t)
	var cd := c1.lerp(p1, t)
	var abc := ab.lerp(bc, t)
	var bcd := bc.lerp(cd, t)
	var m := abc.lerp(bcd, t)
	return PackedVector2Array([p0, ab, abc, m, bcd, cd, p1])


static func quad_point(p0: Vector2, c: Vector2, p1: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return (u * u) * p0 + (2.0 * u * t) * c + (t * t) * p1


## Segment count for a cubic whose sampled polyline stays within `flatness` of the true curve, once
## positions are scaled by `unit` (units per grid cell: screen px per cell while drawing, texels per
## cell while baking). The error of an n-segment approximation is bounded by max|B''| / (8n^2), and
## max|B''| for a cubic is 6x the larger of its two second differences -- so a barely-bowed curve
## needs a handful of segments however long or zoomed-in it is.
static func cubic_steps(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2, unit: float,
		flatness: float = FLATNESS_PX) -> int:
	var accel := 6.0 * maxf((p0 - 2.0 * c0 + c1).length(), (c0 - 2.0 * c1 + p1).length())
	return steps_for_accel(accel * unit, flatness)


## `cubic_steps` for a quadratic, whose max|B''| is 2x its single second difference.
static func quad_steps(p0: Vector2, c: Vector2, p1: Vector2, unit: float,
		flatness: float = FLATNESS_PX) -> int:
	return steps_for_accel(2.0 * (p0 - 2.0 * c + p1).length() * unit, flatness)


## Shared tail of cubic_steps/quad_steps: n = ceil(sqrt(max|B''| / (8 * flatness))), clamped. A
## zero/negative acceleration (a straight or degenerate curve) needs no subdivision beyond the floor.
static func steps_for_accel(scaled_accel: float, flatness: float = FLATNESS_PX) -> int:
	if scaled_accel <= 0.0 or flatness <= 0.0:
		return STEPS_MIN
	return clampi(int(ceil(sqrt(scaled_accel / (8.0 * flatness)))), STEPS_MIN, STEPS_MAX)


## Flattens one cubic to a polyline INCLUDING both endpoints (so it has `steps` + 1 points). A
## caller stitching segments together drops each subsequent segment's first point.
static func flatten_cubic(p0: Vector2, c0: Vector2, c1: Vector2, p1: Vector2, unit: float,
		flatness: float = FLATNESS_PX) -> PackedVector2Array:
	var n := cubic_steps(p0, c0, c1, p1, unit, flatness)
	var pts := PackedVector2Array()
	pts.resize(n + 1)
	for i in n + 1:
		pts[i] = cubic_point(p0, c0, c1, p1, float(i) / float(n))
	return pts
