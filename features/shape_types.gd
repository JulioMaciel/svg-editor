class_name ShapeTypes
extends RefCounted
## Registry of basic shapes the Add tool can drop: pure unit geometry (centered, radius 1, corners
## CW from top, screen/y-down convention) shared by shape creation (TopologyOps.add_polygon_shape),
## the canvas ghost preview, and the toolbar/picker glyphs — so what's drawn always matches what's
## built. No UI, no document access.

enum Type { SQUARE, TRIANGLE, DIAMOND, HEXAGON, OCTAGON }

## Cycle order for double-press-A.
const ORDER: Array[int] = [Type.SQUARE, Type.TRIANGLE, Type.DIAMOND, Type.HEXAGON, Type.OCTAGON]


static func label(t: int) -> String:
	match t:
		Type.SQUARE: return "Square"
		Type.TRIANGLE: return "Triangle"
		Type.DIAMOND: return "Diamond"
		Type.HEXAGON: return "Hexagon"
		Type.OCTAGON: return "Octagon"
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


## Next shape in ORDER after `t` (wraps around) — drives double-press-A cycling.
static func next(t: int) -> int:
	var i := ORDER.find(t)
	return ORDER[(i + 1) % ORDER.size()] if i != -1 else ORDER[0]


static func _regular_ngon(n: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var ang := -PI * 0.5 + float(i) * (TAU / float(n))
		pts.append(Vector2(cos(ang), sin(ang)))
	return pts
