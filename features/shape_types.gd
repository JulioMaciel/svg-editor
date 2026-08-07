class_name ShapeTypes
extends RefCounted
## Registry of basic shapes the Add tool can drop: pure unit geometry (centered, radius 1, corners
## CW from top, screen/y-down convention) shared by shape creation (TopologyOps.add_polygon_shape),
## the canvas ghost preview, and the toolbar/picker glyphs — so what's drawn always matches what's
## built. No UI, no document access. Circle shares Diamond's 4 cardinal unit corners but is placed
## with bowed CUBIC boundary edges instead of straight ones — see circle_edge_curves/circle_preview_points.
## Capsule (stadium) is 2 straight sides + 2 semicircular caps (radius = half, straight length = half,
## fixed 2:1 aspect) — each cap reuses circle_edge_curves' own per-quarter-arc kappa offsets directly
## (translation-invariant, since cp1/cp2 are offset vectors) rather than re-deriving the math.

enum Type { SQUARE, TRIANGLE, DIAMOND, HEXAGON, OCTAGON, CIRCLE, CAPSULE }


static func label(t: int) -> String:
	match t:
		Type.SQUARE: return "Square"
		Type.TRIANGLE: return "Triangle"
		Type.DIAMOND: return "Diamond"
		Type.HEXAGON: return "Hexagon"
		Type.OCTAGON: return "Octagon"
		Type.CIRCLE: return "Circle"
		Type.CAPSULE: return "Capsule"
	return "Square"


## Float corners of the unit shape, centered at the origin, CW from the top. Squares/diamonds/
## triangles are named corners; hexagon/octagon are regular N-gons sampled from the top. `vertical`
## only ever affects Capsule (rotates it 90 degrees so its long axis runs top-to-bottom instead of
## left-to-right) -- every other shape ignores it.
static func unit_corners(t: int, vertical: bool = false) -> PackedVector2Array:
	match t:
		Type.SQUARE:
			return PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)])
		Type.TRIANGLE:
			return PackedVector2Array([Vector2(0, -1), Vector2(1, 1), Vector2(-1, 1)])
		Type.DIAMOND:
			return PackedVector2Array([Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)])
		Type.HEXAGON:
			return _regular_ngon(6)
		Type.OCTAGON:
			return _regular_ngon(8)
		Type.CIRCLE:
			# Same 4 cardinal corners as Diamond -- curvature is what differs. Reuses Diamond's exact
			# literal corners rather than re-deriving via _regular_ngon(4)'s cos/sin, which introduces
			# ~1e-16 trig noise (e.g. cos(PI/2) != exactly 0) that fails exact PackedVector2Array equality.
			return unit_corners(Type.DIAMOND)
		Type.CAPSULE:
			# 6 corners CW from top-left: the 4 straight/arc tangent points plus the 2 cap apexes
			# (needed to split each 180 degree cap into two 90 degree quarter-arcs -- a single cubic
			# bezier only approximates a quarter-circle well, not a full semicircle). Cap radius and
			# straight half-length are both 1 in unit space (fixed 2:1 aspect once scaled by `half`).
			var pts := PackedVector2Array([
				Vector2(-1, -1), Vector2(1, -1), Vector2(2, 0), Vector2(1, 1), Vector2(-1, 1), Vector2(-2, 0),
			])
			return _rotate90(pts) if vertical else pts
	return unit_corners(Type.SQUARE)


## Rotates one point/offset vector 90 degrees.
static func _rotate90_vec(v: Vector2) -> Vector2:
	return Vector2(-v.y, v.x)


## Rotates every point 90 degrees (a rigid transform, so it preserves winding order) -- shared by
## unit_corners(CAPSULE, vertical) and capsule_edge_curves(vertical) for the alternate orientation.
static func _rotate90(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(_rotate90_vec(p))
	return out


## Grid-cell corners of `t` centered on `center` with half-extent `half`. `tile_period > 0` clamps
## each corner independently into `[0, tile_period]` (same approach `default_shape_corners` uses for
## the square) — a freeform (infinite) doc passes `tile_period <= 0` and gets unclamped corners.
## `vertical` only ever affects Capsule -- see unit_corners.
static func grid_corners(t: int, tile_period: int, center: Vector2i, half: int, vertical: bool = false) -> Array[Vector2i]:
	half = maxi(1, half)
	var corners: Array[Vector2i] = []
	for u in unit_corners(t, vertical):
		var x := center.x + roundi(u.x * half)
		var y := center.y + roundi(u.y * half)
		if tile_period > 0:
			x = clampi(x, 0, tile_period)
			y = clampi(y, 0, tile_period)
		corners.append(Vector2i(x, y))
	return corners


static func _regular_ngon(n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var ang := -PI * 0.5 + float(i) * (TAU / float(n))
		pts.append(Vector2(cos(ang), sin(ang)))
	return pts


const _CIRCLE_KAPPA := 0.5522847498307936  # 4.0/3.0 * tan(PI/8.0), standard 4-arc bezier circle approx


## Absolute grid-cell-unit CUBIC control-offset dicts ({"curve","cp1","cp2"}) for the Circle shape's
## 4 boundary edges, radius `half` -- iteration order matches add_polygon_shape's own corner loop
## (edge i runs corner i -> corner (i+1)%4). cp1 is the tangent-direction offset at the edge's start
## corner, cp2 the tangent-direction offset (pointing back) at its end corner, scaled to true radius
## so EdgeData.abs_controls's absolute-offset convention (pa + cp1, pb + cp2) lands them on the
## circle's tangent lines -- the standard "magic kappa" construction.
static func circle_edge_curves(half: int) -> Array[Dictionary]:
	var r := float(half)
	var out: Array[Dictionary] = []
	for i in 4:
		var theta_a := -PI * 0.5 + float(i) * (PI * 0.5)
		var theta_b := theta_a + PI * 0.5
		var cp1 := _CIRCLE_KAPPA * r * Vector2(-sin(theta_a), cos(theta_a))
		var cp2 := _CIRCLE_KAPPA * r * Vector2(sin(theta_b), -cos(theta_b))
		out.append({"curve": EdgeData.CurveKind.CUBIC, "cp1": cp1, "cp2": cp2})
	return out


## Absolute grid-cell-unit CUBIC/STRAIGHT control-offset dicts ({"curve","cp1","cp2"}) for the
## Capsule shape's 6 boundary edges, cap radius `half` -- iteration order matches unit_corners
## (CAPSULE)/add_polygon_shape's own corner loop: edge 0 (top straight) and edge 3 (bottom straight)
## stay STRAIGHT; edges 1/2 (right cap's two quarter-arcs) and 4/5 (left cap's two quarter-arcs)
## reuse circle_edge_curves(half)'s own 4 entries directly -- a cap's quarter-arc tangent offsets
## only depend on angle and radius, not on the cap's center position, so Circle's already-computed
## offsets are valid here unchanged (see file header comment). `vertical` rotates cp1/cp2 the same
## 90 degrees as unit_corners(CAPSULE, true) -- cp1/cp2 are offset vectors added to the (already-
## rotated) corner positions elsewhere, so rotating them the same way keeps the curve's tangents
## correct for the rotated shape.
static func capsule_edge_curves(half: int, vertical: bool = false) -> Array[Dictionary]:
	var arcs := circle_edge_curves(half)
	var straight := {"curve": EdgeData.CurveKind.STRAIGHT, "cp1": Vector2.ZERO, "cp2": Vector2.ZERO}
	var out: Array[Dictionary] = [straight, arcs[0], arcs[1], straight, arcs[2], arcs[3]]
	if not vertical:
		return out
	var rotated: Array[Dictionary] = []
	for e in out:
		rotated.append({"curve": e["curve"], "cp1": _rotate90_vec(e["cp1"]), "cp2": _rotate90_vec(e["cp2"])})
	return rotated


## Shared sampler for circle_preview_points/capsule_preview_points: walks `corners`/`edge_curves` in
## lockstep (same convention add_polygon_shape's own corner loop uses) and builds one closed sampled
## polyline via throwaway EdgeData instances + .sample() -- the same curve-sampling machinery real
## curved edges render with, so a ghost preview traces the true arcs the commit will create instead
## of a straight polygon outline.
static func _sample_closed_shape(corners: PackedVector2Array, edge_curves: Array[Dictionary], center: Vector2, half: int, steps_per_edge: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in corners.size():
		var pa := center + corners[i] * float(half)
		var pb := center + corners[(i + 1) % corners.size()] * float(half)
		var tmp := EdgeData.new()
		var ec: Dictionary = edge_curves[i]
		tmp.curve = int(ec["curve"])
		tmp.cp1 = ec["cp1"]
		tmp.cp2 = ec["cp2"]
		var seg := tmp.sample(pa, pb, steps_per_edge)
		pts.append_array(seg if i == 0 else seg.slice(1))
	return pts


## Sampled closed polyline approximating the Circle shape centered at `center` with radius `half`,
## for the Add tool's ghost preview.
static func circle_preview_points(center: Vector2, half: int, steps_per_edge: int = 16) -> PackedVector2Array:
	return _sample_closed_shape(unit_corners(Type.CIRCLE), circle_edge_curves(half), center, half, steps_per_edge)


## Sampled closed polyline approximating the Capsule shape centered at `center`, for the Add tool's
## ghost preview. `vertical` -- see unit_corners.
static func capsule_preview_points(center: Vector2, half: int, steps_per_edge: int = 16, vertical: bool = false) -> PackedVector2Array:
	return _sample_closed_shape(unit_corners(Type.CAPSULE, vertical), capsule_edge_curves(half, vertical), center, half, steps_per_edge)
