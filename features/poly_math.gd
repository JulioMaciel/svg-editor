class_name PolyMath
extends RefCounted
## Plain polygon measures every geometry feature needs (UI-free, no document). One copy each, so the maths cannot drift.


## Shoelace signed area of a polygon (screen Y-down: clockwise loops are positive).
static func signed_area(poly: PackedVector2Array) -> float:
	var s := 0.0
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5


## Axis-aligned bounding box of `poly` (an empty polygon gives an empty Rect2).
static func bounds(poly: PackedVector2Array) -> Rect2:
	if poly.is_empty():
		return Rect2()
	var r := Rect2(poly[0], Vector2.ZERO)
	for i in range(1, poly.size()):
		r = r.expand(poly[i])
	return r
