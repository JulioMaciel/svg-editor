class_name VertexColorField
extends RefCounted
## Pure math: turns a face's own corner positions + corner colors into a per-point color sampler,
## used identically by ui/canvas_view.gd's editor preview and features/stroke_boundary_sampler.gd's
## atlas-bake `paint` Callable (see CLAUDE.md "Vertex/edge color paint") -- one algorithm, two
## consumers, so the editor and the exported asset always agree.
##
## Algorithm: triangulate the corner polygon once (Geometry2D.triangulate_polygon, the same call
## ui/canvas_view.gd's own gradient-triangle rendering already uses), then for any point find its
## containing triangle and blend that triangle's 3 corner colors via plain barycentric weights.
## Deliberately NOT full mean-value/generalized-barycentric coordinates -- triangle-barycentric is
## cheaper (no per-pixel trig) and is already exactly continuous at every internal seam: two
## triangles sharing an edge always agree there, since barycentric interpolation *along* a triangle
## edge collapses to a plain 2-point linear blend of that edge's own two corner colors. That's also
## what gives "auto-gradient between connected vertices" along a face's own boundary for free, with
## no special-casing of edges vs. interior.


## Builds the sampler for one face's corners. `corners`/`colors` must be the same length (index-
## parallel, same order as the face's own loop). Returns `Callable(p: Vector2) -> Color`.
static func build_sampler(corners: PackedVector2Array, colors: PackedColorArray) -> Callable:
	var tris := Geometry2D.triangulate_polygon(corners)
	return func(p: Vector2) -> Color:
		return _sample(p, corners, colors, tris)


static func _sample(p: Vector2, corners: PackedVector2Array, colors: PackedColorArray, tris: PackedInt32Array) -> Color:
	if corners.is_empty():
		return Color.WHITE
	var best_c := colors[0]
	var best_dist := INF
	var i := 0
	while i < tris.size():
		var ia := tris[i]
		var ib := tris[i + 1]
		var ic := tris[i + 2]
		i += 3
		var w := _barycentric(p, corners[ia], corners[ib], corners[ic])
		if w.x >= -0.0001 and w.y >= -0.0001 and w.z >= -0.0001:
			return _blend3(colors[ia], colors[ib], colors[ic], w)
		# Not inside this triangle -- keep the closest one seen so far as a fallback for a point
		# that lands just outside every triangle (a curved edge's bow can push a sampled boundary
		# point slightly past the straight corner polygon).
		var center := (corners[ia] + corners[ib] + corners[ic]) / 3.0
		var d := p.distance_squared_to(center)
		if d < best_dist:
			best_dist = d
			best_c = _blend3(colors[ia], colors[ib], colors[ic], _clamp_barycentric(w))
	return best_c


## Barycentric weights of `p` in triangle (a, b, c) -- x+y+z == 1.0; all >= 0 iff p is inside.
static func _barycentric(p: Vector2, a: Vector2, b: Vector2, c: Vector2) -> Vector3:
	var v0 := b - a
	var v1 := c - a
	var v2 := p - a
	var den := v0.x * v1.y - v1.x * v0.y
	if absf(den) < 0.0000001:
		return Vector3(1.0, 0.0, 0.0)  # degenerate (zero-area) triangle -- just pin to its first corner
	var v := (v2.x * v1.y - v1.x * v2.y) / den
	var w := (v0.x * v2.y - v2.x * v0.y) / den
	var u := 1.0 - v - w
	return Vector3(u, v, w)


static func _clamp_barycentric(w: Vector3) -> Vector3:
	var c := Vector3(maxf(w.x, 0.0), maxf(w.y, 0.0), maxf(w.z, 0.0))
	var s := c.x + c.y + c.z
	if s < 0.0000001:
		return Vector3(1.0, 0.0, 0.0)
	return c / s


static func _blend3(ca: Color, cb: Color, cc: Color, w: Vector3) -> Color:
	return Color(
		ca.r * w.x + cb.r * w.y + cc.r * w.z,
		ca.g * w.x + cb.g * w.y + cc.g * w.z,
		ca.b * w.x + cb.b * w.y + cc.b * w.z,
		ca.a * w.x + cb.a * w.y + cc.a * w.z,
	)
