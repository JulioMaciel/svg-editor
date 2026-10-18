class_name CanvasGridSpan
extends RefCounted
## Pure helpers that keep per-frame grid / guide drawing bounded no matter the zoom: a spacing floor (`step`) and a segment
## clip (`clip_segment`). Nothing here touches a node, so the density rules are unit-testable.
## .claude/docs/CANVAS_PERFORMANCE.md

const MIN_LINE_PX: float = 4.0  ## a grid line closer than this to its neighbour is not drawn
const MAX_STEP: int = 1 << 24


## The stride (in cells, a power of 8 times `base`) at which lines are at least MIN_LINE_PX apart on screen. 8 keeps the
## major-line (`i % 8 == 0`) rhythm. A zero / NaN / negative `unit_px` yields MAX_STEP, i.e. next to nothing is drawn.
static func step(unit_px: float, base: int = 1) -> int:
	var s: int = maxi(base, 1)
	if not (unit_px > 0.0):
		return MAX_STEP
	while unit_px * s < MIN_LINE_PX and s < MAX_STEP:
		s *= 8
	return s


## The part of segment a-b inside `rect` (Liang-Barsky), or an empty array when it misses. A dashed line of a million px
## costs a million dashes however little of it shows, so it is cut to the viewport first.
static func clip_segment(a: Vector2, b: Vector2, rect: Rect2) -> PackedVector2Array:
	var t0 := 0.0
	var t1 := 1.0
	var d := b - a
	var p: Array[float] = [-d.x, d.x, -d.y, d.y]
	var q: Array[float] = [a.x - rect.position.x, rect.end.x - a.x, a.y - rect.position.y, rect.end.y - a.y]
	for i in 4:
		if is_zero_approx(p[i]):
			if q[i] < 0.0:
				return PackedVector2Array()
			continue
		var t: float = q[i] / p[i]
		if p[i] < 0.0:
			t0 = maxf(t0, t)
		else:
			t1 = minf(t1, t)
		if t0 > t1:
			return PackedVector2Array()
	return PackedVector2Array([a + d * t0, a + d * t1])
