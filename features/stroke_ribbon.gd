class_name StrokeRibbon
extends RefCounted
## Turns a centerline polyline into stroke geometry with cap/join control. Pure; no UI/Settings/
## domain-class access, same independence as SketchStroke/DashSplitter. Two entry points:
## - `offset()`: a cheap per-point-normal-translated copy of `base`, no join/cap geometry — used
##   directly for the non-textured multi-line/double-stroke draw path (N parallel copies fed
##   straight into draw_line/draw_polyline, so exact join fidelity doesn't matter there).
## - `build_polygon()`: a fillable closed ribbon polygon (two offset side rails + join geometry at
##   interior bends + cap geometry at both ends) — needed wherever a stroke must go through
##   draw_colored_polygon/`<polygon>` instead of draw_line/`<line>`: today that's only the
##   marker-texture render/export path (a flat line has no polygon to UV-map), reused for both
##   flat-color ribbon drawing where a cap/join look matters and the textured case.
##
## Join geometry is only ever meaningful at an interior point of ONE edge's own base polyline
## (a curved or sketchy edge) — two separate EdgeData records meeting at a shared vertex are never
## fused into one ribbon, so a plain straight 2-point edge produces no join geometry at all
## regardless of the requested `join` (nothing to join). `join_bridge()` (below) is the one
## exception: CanvasView calls it to bridge the gap between two INDEPENDENT standalone edges'
## own rail corners at a shared vertex — same bend math, applied across edges instead of within
## one edge's base array. See CanvasView._draw_joint_bridge.

enum Cap { BUTT, ROUND, SQUARE }
enum Join { MITER, ROUND, BEVEL }

const MITER_LIMIT := 4.0
const _ROUND_STEPS := 8
const _CAP_STEPS_MIN := 8
const _CAP_STEPS_MAX := 64


## Per-point local-normal offset of `base` by `distance` (positive = left/CCW side of travel,
## negative = right side) — interior points average their two adjacent segment normals. No join
## geometry is inserted (cheap, approximate at sharp bends — acceptable for the flat-line multi-
## line path this feeds). `distance == 0.0` (or `base.size() < 2`) returns an unchanged copy.
static func offset(base: PackedVector2Array, distance: float) -> PackedVector2Array:
	var n := base.size()
	if n < 2 or is_zero_approx(distance):
		return base.duplicate()
	var out := PackedVector2Array()
	for i in n:
		var normal: Vector2
		if i == 0:
			normal = _seg_normal(base[0], base[1])
		elif i == n - 1:
			normal = _seg_normal(base[n - 2], base[n - 1])
		else:
			var np := _seg_normal(base[i - 1], base[i])
			var nn := _seg_normal(base[i], base[i + 1])
			var s := np + nn
			normal = s.normalized() if s.length_squared() > 0.00000001 else np
		out.append(base[i] + normal * distance)
	return out


## Closed ribbon polygon of `base` widened to `width`, with `cap` at both ends and `join` at any
## interior bend. Empty for a degenerate `base` (<2 points) or non-positive `width`. Just
## `build_strip()`'s pieces flattened into one closed loop, for the plain flat-color draw path
## (a single flat color makes any triangulation of this loop look identical, so there's no reason
## for that caller to deal with the strip's parts separately). `start_cap_override`/`end_cap_override`
## forward straight to `build_strip` -- see its own doc comment.
static func build_polygon(base: PackedVector2Array, width: float, cap: int, join: int,
		start_cap_override: int = -1, end_cap_override: int = -1) -> PackedVector2Array:
	var strip := build_strip(base, width, cap, join, start_cap_override, end_cap_override)
	var right: PackedVector2Array = strip["right"]
	if right.is_empty():
		return PackedVector2Array()
	var left: PackedVector2Array = strip["left"]
	var poly := PackedVector2Array()
	poly.append_array(right)
	poly.append_array(strip["end_cap"])
	for i in range(left.size() - 1, -1, -1):
		poly.append(left[i])
	poly.append_array(strip["start_cap"])
	return poly


## The same ribbon geometry `build_polygon()` flattens into one loop, kept as separate pieces:
## `right`/`left` offset rails (each same length as `base`) and `start_cap`/`end_cap` fan points
## (empty for BUTT). A per-vertex-colored caller (an edge gradient) needs this structured form to
## triangulate as small LOCAL quads/fans instead of handing one long, thin, possibly-concave
## polygon to a generic triangulator (Godot's `draw_polygon`) -- which can bridge geometrically
## distant vertices with a long diagonal on a strongly curved ribbon, invisible with one flat color
## but a visibly wrong smear once vertices carry different colors. Empty (all 4 arrays) for a
## degenerate `base` (<2 points) or non-positive `width`.
##
## `start_cap_override`/`end_cap_override` (default -1, meaning "use `cap`") let a caller give one
## end a DIFFERENT cap than the other -- needed when `base` is one segment of a longer logical line
## whose two ends aren't symmetric: e.g. a dash sub-segment's true interior ends should stay `cap`
## (a real gap edge), but the whole edge's own true endpoint, when it lands on a vertex another
## standalone edge continues from, should render BUTT there instead of `cap`'s free-end decoration
## (see CanvasView._draw_ribbon_edge) -- two independent edges meeting at a shared vertex are still
## never fused into one ribbon (per this file's own header comment), but each can at least stop
## drawing its own cap fan AT that shared vertex, which is what actually caused the visible bump:
## two independently-colored round fans overlapping is a geometric no-op for a flat color, but not
## for a gradient (see CanvasView._append_gradient_cap's own doc comment).
static func build_strip(base: PackedVector2Array, width: float, cap: int, join: int,
		start_cap_override: int = -1, end_cap_override: int = -1) -> Dictionary:
	var n := base.size()
	if n < 2 or width <= 0.0:
		return {"right": PackedVector2Array(), "left": PackedVector2Array(),
			"start_cap": PackedVector2Array(), "end_cap": PackedVector2Array()}
	var half := width * 0.5
	var right := _rail(base, -half, join)
	var left := _rail(base, half, join)
	var end_tangent := base[n - 1] - base[n - 2]
	if end_tangent.length_squared() > 0.0:
		end_tangent = end_tangent.normalized()
	var start_tangent := base[0] - base[1]
	if start_tangent.length_squared() > 0.0:
		start_tangent = start_tangent.normalized()
	var start_cap := cap if start_cap_override < 0 else start_cap_override
	var end_cap := cap if end_cap_override < 0 else end_cap_override
	return {
		"right": right,
		"left": left,
		# Offset-0 rail, same join topology (so it's guaranteed the same length as right/left) --
		# lets a gradient caller add a middle row instead of interpolating straight from one
		# stroke edge to the other, see _draw_gradient_ribbon.
		"mid": _rail(base, 0.0, join),
		"end_cap": _cap_extra(base[n - 1], right[right.size() - 1], left[left.size() - 1], end_tangent, half, end_cap),
		"start_cap": _cap_extra(base[0], left[0], right[0], start_tangent, half, start_cap),
		# Each cap fan's own local travel direction -- a gradient caller needs this to color a cap
		# point directly against the cap's own local frame instead of searching the whole centerline
		# (which a cap point sits entirely outside the span of), see _draw_gradient_ribbon.
		"end_tangent": end_tangent,
		"start_tangent": start_tangent,
	}


## One offset rail (start to end), with `join` geometry inserted at each interior bend.
static func _rail(base: PackedVector2Array, signed_offset: float, join: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := base.size()
	out.append(base[0] + _seg_normal(base[0], base[1]) * signed_offset)
	for i in range(1, n - 1):
		var normal_prev := _seg_normal(base[i - 1], base[i])
		var normal_next := _seg_normal(base[i], base[i + 1])
		for p in _bend_points(base[i], normal_prev, normal_next, signed_offset, join):
			out.append(p)
	out.append(base[n - 1] + _seg_normal(base[n - 2], base[n - 1]) * signed_offset)
	return out


## Join geometry at one interior bend: one miter point (falling back to bevel past
## `MITER_LIMIT` or on a near-180-degree reversal), two bevel points, or a small round arc fan.
static func _bend_points(p: Vector2, normal_prev: Vector2, normal_next: Vector2, signed_offset: float, join: int) -> Array:
	var sum := normal_prev + normal_next
	if sum.length_squared() < 0.00000001:
		return [p + normal_prev * signed_offset, p + normal_next * signed_offset]
	if join == Join.MITER:
		var miter_dir := sum.normalized()
		var cos_half := miter_dir.dot(normal_prev)
		if absf(cos_half) > 0.0001 and (1.0 / absf(cos_half)) <= MITER_LIMIT:
			return [p + miter_dir * (signed_offset / cos_half)]
		return [p + normal_prev * signed_offset, p + normal_next * signed_offset]
	if join == Join.ROUND:
		var start_dir := normal_prev
		var sweep := start_dir.angle_to(normal_next)
		var pts: Array = []
		for s in range(1, _ROUND_STEPS):
			var t := float(s) / float(_ROUND_STEPS)
			pts.append(p + start_dir.rotated(sweep * t) * signed_offset)
		return pts
	return [p + normal_prev * signed_offset, p + normal_next * signed_offset]  # BEVEL


## Extra points between the two rails' end/start points at one cap: empty for BUTT (the rails'
## own points already form a flat closer), two extended points for SQUARE, or a round arc fan.
## The round arc's step count scales with `half` (`_cap_steps`), unlike a join bend's fixed
## `_ROUND_STEPS` -- see that method's own doc comment for why a flat cap needed this and a join
## didn't.
static func _cap_extra(center: Vector2, from_pt: Vector2, to_pt: Vector2, tangent: Vector2, half: float, cap: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if cap == Cap.SQUARE:
		pts.append(from_pt + tangent * half)
		pts.append(to_pt + tangent * half)
		return pts
	if cap == Cap.ROUND:
		var start_dir := (from_pt - center)
		if start_dir.length_squared() < 0.00000001:
			return pts
		start_dir = start_dir.normalized()
		var sign := 1.0 if start_dir.cross(tangent) >= 0.0 else -1.0
		var steps := _cap_steps(half)
		for s in range(1, steps):
			var t := float(s) / float(steps)
			pts.append(center + start_dir.rotated(PI * t * sign) * half)
		return pts
	return pts  # BUTT


## Round-cap step count, scaled to the cap's own radius (`half`) so a thick stroke's semicircle
## stays visually smooth instead of a fixed 8-step fan -- a flat cap hides the facets under one
## uniform color regardless of step count, but a per-vertex GRADIENT-colored cap Gouraud-interpolates
## between consecutive fan samples, and `_cross_track_t`'s cross-track mapping changes fastest right
## at the fan's own tip (the cap's most "external" point, farthest from the centerline) -- too few
## steps there shows up as a hard-edged flat-shaded wedge cut into an otherwise smoothly curved cap
## (reported bug, screenshot showed a sharp dark triangular notch at a thick gradient stroke's round
## end, not present on a thin one). `half` is already in the caller's own render-space units (screen
## px for `CanvasView`, cell-space px elsewhere), so scaling 1:1 keeps each step's chord length
## roughly constant (~3px) regardless of stroke thickness or zoom. Clamped so a thin stroke still
## gets the original flat `_ROUND_STEPS` (unchanged, doesn't fail existing size assertions) and an
## absurdly thick one doesn't runaway the triangle count.
static func _cap_steps(half: float) -> int:
	return clampi(ceili(half), _CAP_STEPS_MIN, _CAP_STEPS_MAX)


## Public entry point onto `_bend_points` for a caller bridging two INDEPENDENT edges meeting at a
## shared vertex (not a bend within one edge's own `base` polyline) — see CanvasView
## ._draw_joint_bridge, the one caller. `p` is the shared vertex, `normal_prev`/`normal_next` the
## two edges' own rail normals at that vertex (same convention `_rail`'s interior-bend call uses:
## `normal_prev` from the segment arriving at `p`, `normal_next` from the segment leaving it),
## `signed_offset` the rail's offset distance (negative/positive = right/left side, same sign
## convention `build_strip`'s `right`/`left` rails use). Returns only the INTERIOR bridge points
## (excludes the two rail corner points themselves, same as `_bend_points` already does for an
## interior bend) — the caller appends its own two edges' actual rail corners at each end.
static func join_bridge(p: Vector2, normal_prev: Vector2, normal_next: Vector2, signed_offset: float, join: int) -> PackedVector2Array:
	var out := PackedVector2Array()
	for pt in _bend_points(p, normal_prev, normal_next, signed_offset, join):
		out.append(pt)
	return out


static func _seg_normal(a: Vector2, b: Vector2) -> Vector2:
	var dir := b - a
	if dir.length_squared() < 0.00000001:
		return Vector2.ZERO
	return Vector2(-dir.y, dir.x).normalized()
