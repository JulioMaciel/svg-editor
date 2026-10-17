class_name MirrorSymmetry
extends RefCounted
## Mean distance from each reflected boundary sample to the nearest original one, as a share of the
## width -- 0 for a shape exactly symmetric about the candidate axis.

var samples: PackedVector2Array
var vertical: bool
var width: float
var cell: float
var grid: Dictionary[Vector2i, PackedVector2Array] = {}

func _init(p_samples: PackedVector2Array, p_vertical: bool, p_width: float, extent: float) -> void:
	samples = p_samples
	vertical = p_vertical
	width = p_width
	cell = maxf(extent / 32.0, 0.01)
	for p in samples:
		var key := _key(p)
		var bucket: PackedVector2Array = grid.get(key, PackedVector2Array())
		bucket.append(p)
		grid[key] = bucket

func _key(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / cell), floori(p.y / cell))

## A sample with no match within a quarter of the width counts as that far off -- enough headroom
## over SYM_TOL for the threshold, and the ring search below stops at it.
func asymmetry(coord: float) -> float:
	if samples.is_empty() or width <= 0.0:
		return INF
	var cap := maxf(cell * 2.0, width * 0.25)
	var rings := ceili(cap / cell)
	var total := 0.0
	for p in samples:
		var r := Vector2(2.0 * coord - p.x, p.y) if vertical else Vector2(p.x, 2.0 * coord - p.y)
		var k := _key(r)
		var best := cap
		for ring in rings + 1:
			if float(ring - 1) * cell >= best:
				break  # every point in this ring or beyond is farther than the best already found
			for dx in range(-ring, ring + 1):
				for dy in range(-ring, ring + 1):
					if maxi(absi(dx), absi(dy)) != ring:
						continue
					var bucket: PackedVector2Array = grid.get(k + Vector2i(dx, dy), PackedVector2Array())
					for q in bucket:
						best = minf(best, r.distance_to(q))
		total += best
	return total / float(samples.size()) / width
