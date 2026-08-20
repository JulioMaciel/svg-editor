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
## not a strict 0..1 blend right at a sharp concave point).
##
## `build_sampler` below is the generic primitive: colors known only at a fixed set of points, MVC-
## blended everywhere else. Both real consumers (`StrokeBoundarySampler`, `VertexColorBaker` via
## `ui/canvas_view.gd`) actually call `build_boundary_sampler` instead (2026-08-19 (4)) — it feeds
## `build_sampler` a DENSELY curve-sampled set of boundary points (not just the face's few raw loop
## corners), each one's color linearly interpolated along its edge from that edge's start vertex
## color to its end vertex color. This is what makes a whole painted boundary EDGE (not just its 2
## endpoints) read as a continuous colored rim: two adjacent same-color vertices produce a long run
## of same-colored boundary samples between them, which then dominates the MVC blend for any nearby
## interior point (many nearby same-colored boundary points outweigh a few far ones), giving "the
## whole inner curve glows red, fading toward the outer curve" instead of "red only right at the
## two vertices, with the curve between them pulled toward whatever the sparse loop-corner blend
## happens to produce." A straight-edged shape is unaffected either way — a straight edge's own
## sample() call degrades to exactly its 2 endpoints, same input `build_sampler` would've gotten
## directly.


## Builds the sampler for an explicit, caller-supplied set of points/colors (no boundary-density
## logic). `corners`/`colors` must be the same length. Returns `Callable(p: Vector2) -> Color`. Most
## callers want `build_boundary_sampler` instead — this is the pure primitive it's built on, kept
## public for direct use/testing.
static func build_sampler(corners: PackedVector2Array, colors: PackedColorArray) -> Callable:
	return func(p: Vector2) -> Color:
		return _sample(p, corners, colors)


## The real entry point every consumer uses: samples `f`'s true (possibly curved) boundary densely
## (`BOUNDARY_STEPS` segments per edge, same density `FaceBoundarySampler.CURVE_STEPS` renders the
## boundary itself at) rather than just its raw loop corners, so a painted edge's whole curved run
## reads as a colored rim -- see this file's own header comment for why. Each edge's color axis runs
## from its loop-walk start vertex's own color to its end vertex's (painted, else `f.fill` fallback).
static func build_boundary_sampler(doc: AssetDocument, f: FaceData) -> Callable:
	var bc := boundary_corners_and_colors(doc, f)
	return build_sampler(bc["corners"], bc["colors"])


const BOUNDARY_STEPS := 12  # matches FaceBoundarySampler.CURVE_STEPS's own boundary-render density


## The dense (points, colors) pair `build_boundary_sampler` feeds into `build_sampler` -- exposed
## separately so a caller needing the raw arrays too (VertexColorBaker's cache key) doesn't have to
## re-walk the boundary itself.
static func boundary_corners_and_colors(doc: AssetDocument, f: FaceData) -> Dictionary:
	var corners := PackedVector2Array()
	var colors := PackedColorArray()
	var n := f.loop.size()
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var ca: Color = doc.vertices.get_color(va) if doc.vertices.has_color(va) else f.fill
		var cb: Color = doc.vertices.get_color(vb) if doc.vertices.has_color(vb) else f.fill
		var seg := _edge_points(doc, va, vb)
		var m := seg.size()
		for j in m:
			if i > 0 and j == 0:
				continue  # shared with the previous edge's own last point -- avoid a duplicate corner
			var t := float(j) / float(maxi(m - 1, 1))
			corners.append(seg[j])
			colors.append(ca.lerp(cb, t))
	if corners.size() > 1 and corners[0] == corners[corners.size() - 1]:
		corners.resize(corners.size() - 1)  # loop closed back onto its own start -- drop the duplicate
		colors.resize(colors.size() - 1)
	return {"corners": corners, "colors": colors}


## One boundary edge's sampled points, in va -> vb (loop-walk) order -- mirrors
## `FaceBoundarySampler._edge_segment` exactly (kept as a small self-contained copy here rather than
## reaching into that class's own private helper).
static func _edge_points(doc: AssetDocument, va: int, vb: int) -> PackedVector2Array:
	var pa := doc.vertices.get_pos(va)
	var pb := doc.vertices.get_pos(vb)
	var eid := doc.edges.find_between(va, vb)
	if eid == -1:
		return PackedVector2Array([pa, pb])
	var e := doc.edges.get_edge(eid)
	var e_pa := doc.vertices.get_pos(e.a)
	var e_pb := doc.vertices.get_pos(e.b)
	var seg := e.sample(e_pa, e_pb, BOUNDARY_STEPS)
	if va != e.a:
		var rev := PackedVector2Array()
		rev.resize(seg.size())
		var cnt := seg.size()
		for k in cnt:
			rev[k] = seg[cnt - 1 - k]
		seg = rev
	return seg


## Bounding box of a point array -- shared by `VertexColorBaker`/`TexturedVertexColorBaker` (both
## bake against this to size their offline Image), kept here as the one place that knows the shape
## of "corners" this feature passes around.
static func bbox_of(pts: PackedVector2Array) -> Rect2:
	if pts.is_empty():
		return Rect2()
	var r := Rect2(pts[0], Vector2.ZERO)
	for p in pts:
		r = r.expand(p)
	return r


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
