class_name EdgeGradientMath
extends RefCounted
## Pure per-point stroke-gradient color math — lifted verbatim out of `CanvasView` (2026-08-16) so
## both the live canvas and the game-atlas bake (`StrokeBoundarySampler`) call the exact same
## implementation instead of two copies drifting apart. No UI/Settings/domain-class access beyond
## `EdgeGradient` itself, same independence as `StrokeRibbon`/`DashSplitter`/`SketchStroke`.
##
## An edge's stroke gradient bands ACROSS the stroke's own width (perpendicular to travel), never
## along its length — and does so LOCALLY, against the nearest point on the actual drawn centerline,
## not a single fixed axis (a fixed axis smears length-wise on a bowed edge; see
## `.claude/docs/GRADIENTS.md`'s "Edge stroke gradients" section for the full history). `cross_track_t`
## is the one formula the whole feature is built on; `cap_gradient_colors` is a separate LOCAL-frame
## formula for cap-fan points specifically, since those sit entirely outside the centerline's own
## span and a whole-centerline search can flip which segment "wins" partway across a tight cap
## (DEVLOG 2026-08-15's "hard-edged wedge" bug). `sample_ribbon_point` (new, no CanvasView
## equivalent — the canvas only ever colors pre-built mesh vertices, never queries an arbitrary
## point) is the single per-point entry point a bake's paint source closes over, dispatching to
## whichever formula actually applies at that point.

## Butt-cap-only tip fade: the fade distance from each sharp corner inward, as a fraction of the
## stroke's own width — half the width matches the SQUARE cap's own extension distance
## (StrokeRibbon), a reasonable "proportional to the stroke" default with no extra authored field.
const TIP_FADE_WIDTH_RATIO := 0.5


## Signed cross-track offset of `p` from the nearest point on polyline `centerline`, mapped to
## 0..1 (0.5 = exactly on the centerline, 0/1 = width_px/2 to either side, clamped beyond that).
static func cross_track_t(p: Vector2, centerline: PackedVector2Array, width_px: float) -> float:
	if centerline.size() < 2 or width_px <= 0.0:
		return 0.5
	var best_d2 := INF
	var best_signed := 0.0
	for i in centerline.size() - 1:
		var seg_a := centerline[i]
		var seg_b := centerline[i + 1]
		var ab := seg_b - seg_a
		var len2 := ab.length_squared()
		if len2 <= 0.0000001:
			continue
		var tt := clampf((p - seg_a).dot(ab) / len2, 0.0, 1.0)
		var closest := seg_a + ab * tt
		var d2 := p.distance_squared_to(closest)
		if d2 < best_d2:
			best_d2 = d2
			var normal := Vector2(-ab.y, ab.x).normalized()
			best_signed = (p - closest).dot(normal)
	return clampf(0.5 + best_signed / width_px, 0.0, 1.0)


## Straight-line distance from `p` to whichever of `centerline`'s own two endpoints is closer --
## backs `eg.tip_fade`, see `edge_gradient_colors`' own doc comment for why this is a Euclidean
## distance-to-vertex, not an arc-length-along-the-path search.
static func dist_to_nearest_corner(p: Vector2, centerline: PackedVector2Array) -> float:
	if centerline.is_empty():
		return 0.0
	return minf(p.distance_to(centerline[0]), p.distance_to(centerline[centerline.size() - 1]))


## Per-point gradient colors for `points`: each point's color follows its own LOCAL cross-track
## offset from the nearest point on `centerline` (the same base polyline/dash-segment the stroke
## geometry was actually built from), not a single fixed axis. `width_px` is the stroke width in
## whatever linear unit `points`/`centerline` already share (screen px for the live canvas,
## cell-space px for the bake). `points === centerline` (a plain/sketchy non-ribbon path, with no
## width-wise point spread at all) degenerates to a constant middle-stop color at every point.
##
## `eg.tip_fade` (Butt-cap-only, see `EdgeGradient`'s own doc comment) blends that cross-track color
## toward the gradient's own first stop the closer a point sits to whichever of `centerline`'s own
## two endpoint VERTICES is nearer, fully faded within `TIP_FADE_WIDTH_RATIO * width_px` of it.
static func edge_gradient_colors(points: PackedVector2Array, eg: EdgeGradient, centerline: PackedVector2Array, width_px: float) -> PackedColorArray:
	var g := eg.to_gradient()
	var out := PackedColorArray()
	out.resize(points.size())
	var fade_len := width_px * TIP_FADE_WIDTH_RATIO if eg.tip_fade else 0.0
	var tip_color := g.sample(0.0)
	for i in points.size():
		var color := g.sample(cross_track_t(points[i], centerline, width_px))
		if fade_len > 0.0:
			var factor := clampf(1.0 - dist_to_nearest_corner(points[i], centerline) / fade_len, 0.0, 1.0)
			if factor > 0.0:
				color = color.lerp(tip_color, factor)
		out[i] = color
	return out


## Per-point gradient color for one CAP's fan, computed directly against the cap's own local frame
## (`anchor` = the centerline's own endpoint the fan is built around, `tangent` = that endpoint's own
## travel direction) instead of `edge_gradient_colors`'s whole-centerline nearest-point search. Every
## cap point sits entirely OUTSIDE the centerline's own span (it's on a semicircle of radius
## `width_px/2` around `anchor`), so "which segment of the polyline is nearest" isn't a meaningful
## length-wise question the way it is for a BODY point — anchoring every cap point to the SAME local
## frame guarantees a continuous fan (see class doc comment).
static func cap_gradient_colors(points: PackedVector2Array, eg: EdgeGradient, anchor: Vector2, tangent: Vector2, width_px: float) -> PackedColorArray:
	var g := eg.to_gradient()
	var out := PackedColorArray()
	out.resize(points.size())
	if width_px <= 0.0 or tangent.length_squared() <= 0.0000001:
		for i in points.size():
			out[i] = g.sample(0.5)
		return out
	var normal := Vector2(-tangent.y, tangent.x).normalized()
	for i in points.size():
		var t := clampf(0.5 + (points[i] - anchor).dot(normal) / width_px, 0.0, 1.0)
		out[i] = g.sample(t)
	return out


## Classifies `p` as inside the start-cap fan, end-cap fan, or the ribbon's body, and colors it
## accordingly — the single per-point entry point a stroke's paint source closes over (no mesh, no
## GPU interpolation involved: a bake evaluates the exact analytic color at any point directly).
## Region test: `p` is past an end iff that end's own cap isn't BUTT (a BUTT end has no cap fan at
## all, see `StrokeRibbon._cap_extra`) AND `p` sits on the far side of that endpoint along its own
## outward tangent (`start_tangent`/`end_tangent`, straight from `StrokeRibbon.build_strip`'s own
## output — the "away from the body" convention both already use, unnegated). `cap_gradient_colors`
## itself needs the START tangent negated (see `CanvasView._build_gradient_ribbon_batch`'s own
## comment on this exact sign convention) — done internally here so a caller can just pass
## `build_strip`'s raw `start_tangent`/`end_tangent` straight through.
static func sample_ribbon_point(p: Vector2, eg: EdgeGradient, centerline: PackedVector2Array,
		width_px: float, start_tangent: Vector2, end_tangent: Vector2, start_cap: int, end_cap: int) -> Color:
	if centerline.is_empty():
		return eg.to_gradient().sample(0.5)
	var start_pt := centerline[0]
	var end_pt := centerline[centerline.size() - 1]
	if end_cap != StrokeRibbon.Cap.BUTT and end_tangent.length_squared() > 0.0000001 \
			and (p - end_pt).dot(end_tangent) > 0.0:
		return cap_gradient_colors(PackedVector2Array([p]), eg, end_pt, end_tangent, width_px)[0]
	if start_cap != StrokeRibbon.Cap.BUTT and start_tangent.length_squared() > 0.0000001 \
			and (p - start_pt).dot(start_tangent) > 0.0:
		return cap_gradient_colors(PackedVector2Array([p]), eg, start_pt, -start_tangent, width_px)[0]
	return edge_gradient_colors(PackedVector2Array([p]), eg, centerline, width_px)[0]
