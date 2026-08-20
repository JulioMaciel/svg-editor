class_name VertexColorField
extends RefCounted
## Pure math: turns a face's own corner positions + corner colors into a per-point color sampler,
## used identically by ui/canvas_view.gd's editor preview (via VertexColorBaker) and
## features/stroke_boundary_sampler.gd's atlas-bake `paint` Callable (see CLAUDE.md "Vertex/edge
## color paint") -- one algorithm, two consumers, so the editor and the exported asset always agree.
##
## Algorithm: mean value coordinates (Hormann & Floater) -- for query point `p`, each corner's
## weight comes from the tangent-half-angles `p` sees it under, no triangulation of any kind
## involved. This replaced a first version (2026-08-19) that triangulated the corner polygon once
## (Geometry2D.triangulate_polygon) and did plain per-triangle barycentric blending -- cheap, but
## WRONG on a concave polygon: ear-clipping a concave shape necessarily invents internal diagonals
## that bridge across the shape (e.g. from a point on one arm of a crescent straight to a point on
## the other), and linearly blending two very different corner colors along one of those arbitrary,
## purely-topological diagonals reads as a hard visible wedge/seam -- reported on a crescent-moon
## test shape (`human_s/test/Shape 2`) painted red on its inner curve fading to pink outward. Mean
## value coordinates have no diagonals to get wrong: every corner contributes to every point based
## purely on geometry (distance + angle), giving a smooth result everywhere inside a SIMPLE polygon,
## convex or concave, with no seams. Two exact properties preserved from the triangulated version:
## a query exactly AT a corner returns that corner's own color, and a query on a straight boundary
## edge is the exact 2-point linear blend of that edge's two endpoint colors (both are provable
## properties of mean value coordinates, not just special-cased approximations) -- the second one is
## what gives "auto-gradient between connected vertices" along a face's own boundary.
##
## Cost is per-pixel trig (`atan`-free tangent-half-angle form, still one division + a few
## multiplies per corner per point) -- irrelevant here since every consumer only ever evaluates this
## while baking a small offline Image (VertexColorBaker, PolygonSdf.bake_color), never per live
## frame; the "cheaper, no per-pixel trig" tradeoff the triangulated version made wasn't worth what
## it broke.
##
## Accepted limitation: weights can go slightly negative near a reflex (concave) corner -- a known,
## harmless property of mean value coordinates (the result stays continuous and well-defined, just
## not a strict 0..1 blend right at a sharp concave point). Also: colors are only ever known at the
## face's straight-line corner positions, never along a bowed boundary edge's own curve, so a
## heavily-bowed edge's true curved boundary isn't specially accounted for -- an inherent limit of a
## per-vertex (not per-curve-point) color model, not something any interpolation scheme fixes.


## Builds the sampler for one face's corners. `corners`/`colors` must be the same length (index-
## parallel, same order as the face's own loop). Returns `Callable(p: Vector2) -> Color`.
static func build_sampler(corners: PackedVector2Array, colors: PackedColorArray) -> Callable:
	return func(p: Vector2) -> Color:
		return _sample(p, corners, colors)


static func _sample(p: Vector2, corners: PackedVector2Array, colors: PackedColorArray) -> Color:
	var n := corners.size()
	if n == 0:
		return Color.WHITE
	if n == 1:
		return colors[0]

	var s := PackedVector2Array()
	var r := PackedFloat64Array()
	s.resize(n)
	r.resize(n)
	for i in n:
		var d: Vector2 = corners[i] - p
		s[i] = d
		r[i] = d.length()
		if r[i] < 0.000001:
			return colors[i]  # p is (numerically) exactly at this corner

	for i in n:
		var j := (i + 1) % n
		var cross_ := s[i].x * s[j].y - s[i].y * s[j].x
		var dot_ := s[i].x * s[j].x + s[i].y * s[j].y
		if absf(cross_) < 0.000001 and dot_ < 0.0:
			# p lies exactly on the straight segment between corners[i] and corners[j] -- the
			# general weight formula below divides by ~0 here, so blend the two endpoints directly.
			var t := r[i] / (r[i] + r[j])
			return colors[i].lerp(colors[j], t)

	var tan_half := PackedFloat64Array()
	tan_half.resize(n)
	for i in n:
		var j := (i + 1) % n
		var cross_ := s[i].x * s[j].y - s[i].y * s[j].x
		var dot_ := s[i].x * s[j].x + s[i].y * s[j].y
		var denom := r[i] * r[j] + dot_
		tan_half[i] = (cross_ / denom) if absf(denom) > 0.000001 else 0.0

	var w := PackedFloat64Array()
	w.resize(n)
	var sum_w := 0.0
	for i in n:
		var prev := (i - 1 + n) % n
		w[i] = (tan_half[prev] + tan_half[i]) / r[i]
		sum_w += w[i]
	if absf(sum_w) < 0.000001:
		return colors[0]

	var out := Color(0.0, 0.0, 0.0, 0.0)
	for i in n:
		var lam := w[i] / sum_w
		out.r += colors[i].r * lam
		out.g += colors[i].g * lam
		out.b += colors[i].b * lam
		out.a += colors[i].a * lam
	return out
