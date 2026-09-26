class_name FaceGradient
extends RefCounted
## A face's gradient fill: an ordered list of color stops plus geometry (two points defining a
## linear axis, a center + edge point defining a radial center+radius, or a center + width point
## defining an INNER_BORDER band whose thickness follows the actual polygon boundary). Points are absolute
## fractional grid-cell coordinates — unlike EdgeData's cp1/cp2 (vertex-relative offsets), a fill
## gradient has no natural anchor vertex, so it behaves like ReferenceImage.rect: a guide placed
## on top of the shape, not vertex-relative art geometry. Reshaping the face (EditTool dragging a
## SUBSET of its vertices) does not re-fit the axis (Illustrator-like) — but EditTool translating
## the WHOLE shape (every loop vertex dragged at once, same as Mirror Shape/flip_shape/duplicate/
## paste already did) carries p0/p1 along by the same delta, so the axis doesn't get left behind.

enum Kind { LINEAR, RADIAL, INNER_BORDER }

class Stop extends RefCounted:
	var offset: float
	var color: Color

	func _init(p_offset: float = 0.0, p_color: Color = Color.WHITE) -> void:
		offset = p_offset
		color = p_color

	func clone() -> Stop:
		return Stop.new(offset, color)

	func to_json() -> Dictionary:
		return {"offset": offset, "color": color.to_html(true)}

	static func from_json(d: Dictionary) -> Stop:
		return Stop.new(float(d.get("offset", 0.0)), Color.html(String(d.get("color", "ffffffff"))))


var kind: int = Kind.LINEAR
var stops: Array[Stop] = []
var p0: Vector2 = Vector2.ZERO  # LINEAR: axis start | RADIAL: center
var p1: Vector2 = Vector2(1, 0)  # LINEAR: axis end   | RADIAL: edge point (radius = p0.distance_to(p1))


## Appends a stop (offset clamped 0..1), re-sorts, and returns its post-sort index.
func add_stop(offset: float, color: Color) -> int:
	var s := Stop.new(clampf(offset, 0.0, 1.0), color)
	stops.append(s)
	_sort_stops()
	return stops.find(s)


## No-op below 2 stops — a gradient always needs at least a start and an end.
func remove_stop(index: int) -> void:
	if stops.size() <= 2:
		return
	if index >= 0 and index < stops.size():
		stops.remove_at(index)


func set_stop(index: int, offset: float, color: Color) -> void:
	if index < 0 or index >= stops.size():
		return
	stops[index].offset = clampf(offset, 0.0, 1.0)
	stops[index].color = color
	_sort_stops()


## Repositions handle `idx` (0 -> p0, 1 -> p1) to an absolute world position.
func move_point(idx: int, world: Vector2) -> void:
	if idx == 0:
		p0 = world
	else:
		p1 = world


func handle_points() -> PackedVector2Array:
	return PackedVector2Array([p0, p1])


## A Godot Gradient built from `stops` (offsets/colors arrays) for GradientTexture2D to sample.
func to_gradient() -> Gradient:
	var g := Gradient.new()
	if stops.size() < 2:
		return g
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for s in stops:
		offs.append(s.offset)
		cols.append(s.color)
	g.offsets = offs
	g.colors = cols
	return g


## Projects a world (grid-cell) position to the gradient's 0..1 parameter t (clamped): for LINEAR,
## the dot-product projection onto the p0->p1 axis; for RADIAL, the distance ratio from p0 towards
## p1; for INNER_BORDER, the ratio of `world`'s distance to the nearest polygon edge over the band
## `width` (= p0.distance_to(p1), same encoding RADIAL uses for its radius) -- 0 at the boundary, 1
## once `width` deep inside, clamped flat beyond. Needs `polygon` (the face's own boundary, world/
## grid-cell space) to know where "the edge" is; every other kind ignores it. Shared by `uv_for`
## (rendering) and on-canvas stop add/drag (GradientHandleTool).
func axis_t(world: Vector2, polygon: PackedVector2Array = PackedVector2Array()) -> float:
	if kind == Kind.RADIAL:
		var radius := maxf(p0.distance_to(p1), 0.0001)
		return clampf(world.distance_to(p0) / radius, 0.0, 1.0)
	if kind == Kind.INNER_BORDER:
		var width := maxf(p0.distance_to(p1), 0.0001)
		var dist := maxf(-_dist_to_boundary(world, polygon), 0.0)
		return clampf(dist / width, 0.0, 1.0)
	return clampf(raw_axis_t(world), 0.0, 1.0)


## Signed distance from `p` to the nearest edge of closed polygon `poly`: negative inside, positive
## outside, magnitude = true distance to the nearest boundary segment. An intentional duplicate of
## PolygonSdf.polygon_signed_distance (features/polygon_sdf.gd) kept local to this class rather than
## reached for cross-folder -- this codebase's documents/ never depends on features/, only the
## reverse, and this is the one place documents/ needs the math. `poly` needs >= 2 points; a
## degenerate polygon contributes no influence (+INF).
static func _dist_to_boundary(p: Vector2, poly: PackedVector2Array) -> float:
	var n := poly.size()
	if n < 2:
		return INF
	var best := INF
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(p, a, b)
		best = minf(best, p.distance_to(closest))
	var sign := -1.0 if Geometry2D.is_point_in_polygon(p, poly) else 1.0
	return best * sign


## LINEAR only: `axis_t`'s own dot-product projection, WITHOUT the 0..1 clamp -- `clip_linear_
## regions` needs the raw (possibly <0 or >1) value to find exactly where a polygon edge crosses
## the t=0/t=1 lines. Meaningless for RADIAL (no single answer beyond the class doc comment's own
## "collapsed to a fixed ray" pitfall already documented on `uv_for`), so callers must gate on kind.
func raw_axis_t(world: Vector2) -> float:
	var axis := p1 - p0
	var len2 := axis.length_squared()
	if len2 < 0.0000001:
		return 0.0
	return (world - p0).dot(axis) / len2


## The world (grid-cell) position along the axis at parameter `t` (0..1) — where a stop at that
## offset sits, for both LINEAR and RADIAL (stops are always drawn along the p0-p1 line).
func point_at(t: float) -> Vector2:
	return p0.lerp(p1, t)


## World-space position of every stop, in `stops` order (not necessarily p0->p1 order — callers
## needing screen positions should already have `stops` sorted by offset via `_sort_stops`).
func stop_points() -> PackedVector2Array:
	var out := PackedVector2Array()
	for s in stops:
		out.append(point_at(s.offset))
	return out


## Projects a world (grid-cell) position to a 0..1 gradient UV, clamped so it never leaves
## [0,1]^2 regardless of CanvasView's tiling-driven TEXTURE_REPEAT_ENABLED setting.
##
## INNER_BORDER never calls this -- its canvas render goes through a dedicated raster bake
## (InnerBorderGradientBaker) instead, since its falloff (distance to an arbitrary polygon's edge)
## isn't affine and can't be reconstructed by per-vertex UV interpolation, the same problem this
## method's own RADIAL branch exists to solve for a circle. Untouched default branch below still
## returns something harmless if ever hit.
##
## RADIAL preserves the full 2D offset direction from p0 (not just axis_t's distance *ratio*) so
## the mapping stays affine in world position within the radius (a pure scale+translate of
## `world`) — CanvasView only computes this at each polygon vertex and lets draw_colored_polygon
## linearly interpolate UVs across triangle interiors, and only an affine function survives that
## interpolation exactly. A first cut collapsed direction to a fixed ray (like axis_t), which is
## NOT affine (distance is a nonlinear function of position) — every vertex farther than the
## radius clamped to the same outer-stop UV, so a typical face (corners farther than the
## bbox-half-width default radius) rendered as a flat outer-color fill with no visible falloff at
## all. The baked GradientTexture2D is already a true 2D radially-symmetric image (see
## GradientBaker), so once the UV genuinely reaches the right point in that image per pixel, the
## GPU's own per-pixel texture sample reconstructs the correct circular gradient.
func uv_for(world: Vector2) -> Vector2:
	if kind == Kind.RADIAL:
		var radius := maxf(p0.distance_to(p1), 0.0001)
		var offset := world - p0
		if offset.length() > radius:
			offset = offset.normalized() * radius
		return Vector2(0.5, 0.5) + offset / radius * 0.5
	return Vector2(axis_t(world), 0.5)


## LINEAR only: splits closed polygon `pts` (world/grid-cell space) into up to three sub-polygons
## along this gradient's t=0/t=1 lines (each perpendicular to the axis, through p0/p1) --
## `before` (t<0), `band` (0<=t<=1), `after` (t>1). A caller draws `before`/`after` as flat
## stops[0]/stops[-1] color and only textures `band` with the real (now genuinely affine, since
## every point in it already lies within [0,1]) gradient UV.
##
## Exists because `uv_for`'s own per-vertex clamp is NOT affine at the t=0/t=1 kink -- a polygon
## edge/triangle straddling one of those lines gets its two endpoints' UVs (one raw, one clamped)
## linearly blended by the GPU rasterizer, which is not the same function as "ramp then flat"; the
## resulting seam is a visible, zoom-dependent faceted band (more sample points along a curved
## boundary -> smaller straddling triangles -> smaller error -- see CLAUDE.md/DEVLOG for the report
## this fixes). Clipping the polygon geometrically at the exact kink lines removes the straddling
## triangles entirely instead of trying to sample around them. RADIAL isn't covered (its clamp
## boundary is a circle, not a line -- Sutherland-Hodgman needs a linear edge function); its
## existing per-vertex clamp stays the only (imperfect, see uv_for's own comment) mitigation.
func clip_linear_regions(pts: PackedVector2Array) -> Dictionary:
	var axis := p1 - p0
	var len2 := axis.length_squared()
	if len2 < 0.0000001 or pts.size() < 3:
		return {"before": PackedVector2Array(), "band": pts, "after": PackedVector2Array()}
	var before := _clip_by_t(pts, p0, axis, len2, 0.0, false)  # keep t <= 0
	var after := _clip_by_t(pts, p0, axis, len2, 1.0, true)    # keep t >= 1
	var band := _clip_by_t(_clip_by_t(pts, p0, axis, len2, 0.0, true), p0, axis, len2, 1.0, false)
	return {"before": before, "band": band, "after": after}


## Sutherland-Hodgman single-edge clip against the line `t(p) == threshold` (t = the same raw
## dot-product projection `raw_axis_t` computes, inlined here to avoid a per-point function-call
## closure over ~100-point curve-sampled polygons). `keep_ge`: keep the t>=threshold side, else
## the t<=threshold side.
static func _clip_by_t(pts: PackedVector2Array, p0_ref: Vector2, axis: Vector2, len2: float,
		threshold: float, keep_ge: bool) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := pts.size()
	if n == 0:
		return out
	var prev: Vector2 = pts[n - 1]
	var t_prev := (prev - p0_ref).dot(axis) / len2
	var prev_in := t_prev >= threshold if keep_ge else t_prev <= threshold
	for cur in pts:
		var t_cur := (cur - p0_ref).dot(axis) / len2
		var cur_in := t_cur >= threshold if keep_ge else t_cur <= threshold
		if cur_in != prev_in:
			var f := (threshold - t_prev) / (t_cur - t_prev)
			out.append(prev.lerp(cur, f))
		if cur_in:
			out.append(cur)
		prev = cur
		t_prev = t_cur
		prev_in = cur_in
	return out


func clone() -> FaceGradient:
	var fg := FaceGradient.new()
	fg.kind = kind
	var out: Array[Stop] = []
	for s in stops:
		out.append(s.clone())
	fg.stops = out
	fg.p0 = p0
	fg.p1 = p1
	return fg


func to_json() -> Dictionary:
	var stop_arr: Array = []
	for s in stops:
		stop_arr.append(s.to_json())
	return {"kind": kind, "stops": stop_arr, "p0": [p0.x, p0.y], "p1": [p1.x, p1.y]}


static func from_json(d: Dictionary) -> FaceGradient:
	var fg := FaceGradient.new()
	fg.kind = int(d.get("kind", Kind.LINEAR))
	var raw: Array = d.get("stops", [])
	var out: Array[Stop] = []
	for item: Dictionary in raw:
		out.append(Stop.from_json(item))
	fg.stops = out
	fg._sort_stops()
	var p0_arr: Array = d.get("p0", [0.0, 0.0])
	var p1_arr: Array = d.get("p1", [1.0, 0.0])
	fg.p0 = Vector2(float(p0_arr[0]), float(p0_arr[1]))
	fg.p1 = Vector2(float(p1_arr[0]), float(p1_arr[1]))
	return fg


## A default gradient for `bbox` (a face's vertex bounding box, in grid cells): LINEAR spans the
## bbox left-to-right through its vertical center; RADIAL centers on the bbox with radius = half
## its width; INNER_BORDER centers on the bbox with a starting band width = 15% of its shorter
## dimension. `template_stops` seeds the stop list (cloned); an empty template falls back to
## white -> transparent white.
static func make_default(kind: int, template_stops: Array[Stop], bbox: Rect2) -> FaceGradient:
	var fg := FaceGradient.new()
	fg.kind = kind
	var out: Array[Stop] = []
	if template_stops.is_empty():
		out.append(Stop.new(0.0, Color.WHITE))
		out.append(Stop.new(1.0, Color(1.0, 1.0, 1.0, 0.0)))
	else:
		for s in template_stops:
			out.append(s.clone())
	fg.stops = out
	fg._sort_stops()
	var has_size := bbox.size.x > 0.0001 and bbox.size.y > 0.0001
	var size := bbox.size if has_size else Vector2(1, 1)
	var center := bbox.position + size * 0.5 if has_size else Vector2(0.5, 0.5)
	match kind:
		Kind.RADIAL:
			fg.p0 = center
			fg.p1 = center + Vector2(size.x * 0.5, 0.0)
		Kind.INNER_BORDER:
			fg.p0 = center
			fg.p1 = center + Vector2(minf(size.x, size.y) * 0.15, 0.0)
		_:
			fg.p0 = center - Vector2(size.x * 0.5, 0.0)
			fg.p1 = center + Vector2(size.x * 0.5, 0.0)
	return fg


## The midpoint of the largest gap between consecutive (already-sorted) stop offsets — a sensible
## default position for a newly-added stop when there's no specific click position to seed from
## (e.g. the panel's "+" button). Falls back to 0.5 below 2 stops, though the class invariant never
## actually allows that. Static body factored out as next_stop_offset_for() so EdgeGradient (no
## shared base class with FaceGradient) can reuse the same "largest-gap midpoint" logic verbatim.
func next_stop_offset() -> float:
	return next_stop_offset_for(stops)


static func next_stop_offset_for(target_stops: Array[Stop]) -> float:
	if target_stops.size() < 2:
		return 0.5
	var best_gap := -1.0
	var best_mid := 0.5
	for i in target_stops.size() - 1:
		var gap := target_stops[i + 1].offset - target_stops[i].offset
		if gap > best_gap:
			best_gap = gap
			best_mid = (target_stops[i].offset + target_stops[i + 1].offset) * 0.5
	return best_mid


## Deep-clones a stop list into a fresh, independently-owned Array[Stop] -- GDScript's Array.map()
## returns a loosely-typed Array even when the lambda declares a return type, which fails a strict
## runtime assignment into an Array[Stop]-typed variable/field (an easy trap; several call sites
## already hit it), so every clone-a-stop-list site should go through this explicit-loop helper
## instead of `.map(func(s): return s.clone())`.
static func clone_stops(stops: Array[Stop]) -> Array[Stop]:
	var out: Array[Stop] = []
	for s in stops:
		out.append(s.clone())
	return out


func _sort_stops() -> void:
	stops.sort_custom(func(a: Stop, b: Stop) -> bool: return a.offset < b.offset)
