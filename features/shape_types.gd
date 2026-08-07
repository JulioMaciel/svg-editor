class_name ShapeTypes
extends RefCounted
## Registry of basic shapes the Add tool can drop: pure unit geometry (centered, radius 1, corners
## CW from top, screen/y-down convention) shared by shape creation (TopologyOps.add_polygon_shape),
## the canvas ghost preview, and the toolbar/picker glyphs — so what's drawn always matches what's
## built. No UI, no document access. Circle shares Diamond's 4 cardinal unit corners but is placed
## with bowed CUBIC boundary edges instead of straight ones — see circle_edge_curves/circle_preview_points.

enum Type { SQUARE, TRIANGLE, DIAMOND, HEXAGON, OCTAGON, CIRCLE }


static func label(t: int) -> String:
	match t:
		Type.SQUARE: return "Square"
		Type.TRIANGLE: return "Triangle"
		Type.DIAMOND: return "Diamond"
		Type.HEXAGON: return "Hexagon"
		Type.OCTAGON: return "Octagon"
		Type.CIRCLE: return "Circle"
	return "Square"


## Float corners of the unit shape, centered at the origin, CW from the top. Squares/diamonds/
## triangles are named corners; hexagon/octagon are regular N-gons sampled from the top.
static func unit_corners(t: int) -> PackedVector2Array:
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
	return unit_corners(Type.SQUARE)


## Grid-cell corners of `t` centered on `center` with half-extent `half`. `tile_period > 0` clamps
## each corner independently into `[0, tile_period]` (same approach `default_shape_corners` uses for
## the square) — a freeform (infinite) doc passes `tile_period <= 0` and gets unclamped corners.
static func grid_corners(t: int, tile_period: int, center: Vector2i, half: int) -> Array[Vector2i]:
	half = maxi(1, half)
	var corners: Array[Vector2i] = []
	for u in unit_corners(t):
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


## Sampled closed polyline approximating the Circle shape centered at `center` with radius `half`,
## for the Add tool's ghost preview -- built via throwaway EdgeData instances + .sample(), the same
## curve-sampling machinery real curved edges render with, so the preview traces the true arcs the
## commit will create instead of a straight diamond outline.
static func circle_preview_points(center: Vector2, half: int, steps_per_edge: int = 16) -> PackedVector2Array:
	var corners := unit_corners(Type.CIRCLE)
	var curves := circle_edge_curves(half)
	var pts := PackedVector2Array()
	for i in corners.size():
		var pa := center + corners[i] * float(half)
		var pb := center + corners[(i + 1) % corners.size()] * float(half)
		var tmp := EdgeData.new()
		tmp.curve = int(curves[i]["curve"])
		tmp.cp1 = curves[i]["cp1"]
		tmp.cp2 = curves[i]["cp2"]
		var seg := tmp.sample(pa, pb, steps_per_edge)
		pts.append_array(seg if i == 0 else seg.slice(1))
	return pts
