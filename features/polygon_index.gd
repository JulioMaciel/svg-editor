class_name PolygonIndex
extends RefCounted
## A per-bake spatial index over PolygonSdf's polygon set, answering its two per-texel questions --
## the clamped union signed distance (`PolygonSdf.bake`) and the polygons whose fill shows
## (`PolygonSdf.bake_color`) -- with the SAME answers as the brute-force reference functions
## (`PolygonSdf.union_signed_distance`, `nearest_polygon_index`, `color_stack`), just without walking
## every polygon and every edge per texel. Pure: point arrays in, numbers out; built per bake call, so
## one Atlas Export worker task owns its own index and nothing is shared between threads.
##
## Why: the reference is O(texels x polygons x edges). A converted line-art outline -- one polygon with
## ~8k boundary points and 77 holes whose bbox covers the whole asset -- was evaluated in full at every
## texel: 25s for maga5.5_grid's SDF at its base resolution, and Atlas Export renders the SDF 4x finer
## on both axes (`GamePreviewRenderer.SDF_RENDER_MULTIPLIER`), ~16x that, on every edit (2026-09-24).
##
## Three structures, each exact:
##  - TILES: each tile lists the polygons whose bbox, grown by `reach`, overlaps it (ascending, i.e. in
##    z-order). A polygon missing from a texel's tile is provably more than `reach` away, so it can
##    neither change a distance clamped at `reach` nor contain the texel.
##  - SEGMENT BUCKETS (big polygons only): every boundary segment of every ring filed in the buckets its
##    bbox overlaps, searched outward in Chebyshev rings from the query point and stopped once no
##    unvisited bucket can hold anything closer -- the exact nearest distance, capped.
##  - ROW CROSSINGS (big polygons only): per query row y, the sorted x of every ring edge crossing it
##    (half-open rule), cached per row -- containment is then a binary search, even-odd per ring, the
##    rule `Geometry2D.is_point_in_polygon` applies.
## A polygon under BIG_SEGMENTS segments (holes included) is evaluated with the reference's own
## per-point math, which is already cheap and keeps its exact behavior.
##
## Where it can differ from the reference, the reference is the one that is off: a point within
## ~1e-4 cells of an edge (a tie -- `is_point_in_polygon` counts "approximately on an edge" as
## inside), and `is_point_in_polygon`'s skewed test ray passing exactly through a vertex, which flips
## its parity -- on maga5.5_grid one pixel centre 2.8 cells OUTSIDE a ring read as inside, while the
## same point nudged 1e-4 read outside (1 texel of 37k differed, and 11 of 150k winner samples, all
## such cases; 0 on every other store asset checked, 2026-09-24).

## A polygon with at least this many boundary segments (outer ring plus holes) is indexed.
const BIG_SEGMENTS := 64
## Bucket-grid resolution floor: at most this many buckets along a big polygon's longest side, so a
## tiny `reach` cannot blow the grid up.
const MAX_BUCKETS_PER_SIDE := 128
## Tile-grid resolution floor, the same idea for the whole polygon set.
const MAX_TILES_PER_SIDE := 64


## One indexed polygon: its rings' segments, their buckets, and its row-crossing cache.
class _Big extends RefCounted:
	## a0, b0, a1, b1, ... -- every ring's closed boundary.
	var segs := PackedVector2Array()
	## Per segment: 0 = the outer ring, k >= 1 = hole k-1.
	var ring := PackedInt32Array()
	## Per segment: 1 = a seam (PolygonSdf.seam_masks), left out of an inside distance.
	var seam := PackedByteArray()
	var origin := Vector2.ZERO
	var size := 1.0
	var nx := 0
	var ny := 0
	var buckets: Array[PackedInt32Array] = []
	## Per bucket ROW: every segment whose y-span overlaps it -- what a row-crossing query scans.
	var bands: Array[PackedInt32Array] = []
	## Row y -> [outer crossings (PackedFloat64Array), {hole index -> crossings}].
	var rows: Dictionary = {}

	func _init(outer: PackedVector2Array, holes: Array, bucket: float, masks: Array = []) -> void:
		_add_ring(outer, 0, PolygonSdf._ring_mask(masks, 0))
		var k := 1
		for h: PackedVector2Array in holes:
			if h.size() >= 3:
				_add_ring(h, k, PolygonSdf._ring_mask(masks, k))
			k += 1
		var box := Rect2(segs[0], Vector2.ZERO)
		for p in segs:
			box = box.expand(p)
		size = maxf(bucket, maxf(box.size.x, box.size.y) / float(PolygonIndex.MAX_BUCKETS_PER_SIDE))
		size = maxf(size, 1e-6)
		origin = box.position
		nx = floori(box.size.x / size) + 1
		ny = floori(box.size.y / size) + 1
		buckets.resize(nx * ny)
		bands.resize(ny)
		for s in ring.size():
			var a := segs[2 * s]
			var b := segs[2 * s + 1]
			var x0 := _cell(minf(a.x, b.x) - origin.x, nx)
			var x1 := _cell(maxf(a.x, b.x) - origin.x, nx)
			var y0 := _cell(minf(a.y, b.y) - origin.y, ny)
			var y1 := _cell(maxf(a.y, b.y) - origin.y, ny)
			for by in range(y0, y1 + 1):
				bands[by].append(s)
				for bx in range(x0, x1 + 1):
					buckets[by * nx + bx].append(s)

	func _add_ring(r: PackedVector2Array, k: int, mask: PackedByteArray) -> void:
		var n := r.size()
		if n < 2:
			return
		for i in n:
			segs.append(r[i])
			segs.append(r[(i + 1) % n])
			ring.append(k)
			seam.append(mask[i] if i < mask.size() else 0)

	func _cell(v: float, count: int) -> int:
		return clampi(floori(v / size), 0, count - 1)

	## Nearest distance from `p` to this polygon's boundary, restricted to ring `only` (-1 = every
	## ring), and never more than `cap` -- a Chebyshev-ring search outward from p's bucket, stopped
	## once the next ring's lower bound reaches the best found. `inside`: `p` is in the shape's body,
	## so its seams do not count.
	func dist(p: Vector2, only: int, cap: float, inside: bool = false) -> float:
		var best := cap
		var cx := floori((p.x - origin.x) / size)
		var cy := floori((p.y - origin.y) / size)
		var max_r := maxi(maxi(absi(cx), absi(nx - 1 - cx)), maxi(absi(cy), absi(ny - 1 - cy)))
		var r := 0
		while r <= max_r:
			if maxf(0.0, float(r - 1) * size) >= best:
				break
			for by in range(maxi(cy - r, 0), mini(cy + r, ny - 1) + 1):
				var edge_row := by == cy - r or by == cy + r
				var step := 1 if edge_row else 2 * r
				var bx := cx - r
				while bx <= cx + r:
					if bx >= 0 and bx < nx:
						for s in buckets[by * nx + bx]:
							if only != -1 and ring[s] != only:
								continue
							if inside and seam[s] == 1:
								continue
							var a := segs[2 * s]
							var b := segs[2 * s + 1]
							var d := p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b))
							if d < best:
								best = d
					bx += step
			r += 1
		return best

	## The cached crossings of row `y`: [outer xs, {hole k -> xs}], each sorted.
	func _row(y: float) -> Array:
		if rows.has(y):
			return rows[y]
		var outer := PackedFloat64Array()
		var holes: Dictionary = {}
		var by := floori((y - origin.y) / size)
		if by >= 0 and by < ny:
			for s in bands[by]:
				var a := segs[2 * s]
				var b := segs[2 * s + 1]
				if (a.y > y) == (b.y > y):
					continue
				var x := a.x + (y - a.y) * (b.x - a.x) / (b.y - a.y)
				var k := ring[s]
				if k == 0:
					outer.append(x)
				else:
					if not holes.has(k):
						holes[k] = PackedFloat64Array()
					var xs: PackedFloat64Array = holes[k]
					xs.append(x)
					holes[k] = xs
		outer.sort()
		for k in holes:
			var xs: PackedFloat64Array = holes[k]
			xs.sort()
			holes[k] = xs
		var entry := [outer, holes]
		rows[y] = entry
		return entry

	func in_outer(p: Vector2) -> bool:
		var xs: PackedFloat64Array = _row(p.y)[0]
		return (xs.bsearch(p.x) & 1) == 1

	## Ring numbers (1-based) of every hole containing `p`.
	func holes_at(p: Vector2) -> PackedInt32Array:
		var out := PackedInt32Array()
		var holes: Dictionary = _row(p.y)[1]
		for k in holes:
			var xs: PackedFloat64Array = holes[k]
			if (xs.bsearch(p.x) & 1) == 1:
				out.append(int(k))
		return out


var _polys: Array[PackedVector2Array] = []
var _holes: Array = []
## PolygonSdf.seam_masks' shape, or empty -- the seams left out of each shape's inside distance.
var _masks: Array = []
var _boxes: Array[Rect2] = []
var _big: Array[_Big] = []
var _reach := 1.0
var _tile := 1.0
var _tile_origin := Vector2.ZERO
var _tiles: Dictionary[Vector2i, PackedInt32Array] = {}
var _empty := PackedInt32Array()


## `holes` is index-parallel with `polygons` (short or absent = no holes), PolygonSdf's own
## convention. `reach` is the distance clamp the index is exact within -- the SDF's spread. `masks`
## (optional, PolygonSdf.seam_masks' shape) are the seams `signed_distance` leaves out of each
## shape's inside distance, exactly as the reference does given the same masks.
func _init(polygons: Array[PackedVector2Array], holes: Array = [], reach: float = 1.0,
		masks: Array = []) -> void:
	_polys = polygons
	_holes = holes
	_masks = masks
	_reach = maxf(reach, 1e-6)
	_boxes = PolygonSdf._bboxes_of(polygons)
	var all := Rect2()
	for i in polygons.size():
		var hs := _holes_at(i)
		var n := polygons[i].size()
		for h: PackedVector2Array in hs:
			n += h.size()
		var indexed := n >= BIG_SEGMENTS and polygons[i].size() >= 3
		_big.append(_Big.new(polygons[i], hs, _reach, _masks_of(i)) if indexed else null)
		all = _boxes[i] if i == 0 else all.merge(_boxes[i])
	_tile = maxf(2.0 * _reach, maxf(all.size.x, all.size.y) / float(MAX_TILES_PER_SIDE))
	_tile_origin = all.position
	for i in polygons.size():
		var g := _boxes[i].grow(_reach)
		var t0 := _tile_of(g.position)
		var t1 := _tile_of(g.end)
		for ty in range(t0.y, t1.y + 1):
			for tx in range(t0.x, t1.x + 1):
				var key := Vector2i(tx, ty)
				if not _tiles.has(key):
					_tiles[key] = PackedInt32Array()
				var list: PackedInt32Array = _tiles[key]
				list.append(i)
				_tiles[key] = list


## `clamp(PolygonSdf.union_signed_distance(p, polygons, bboxes, holes), -cap, cap)` for any
## `cap <= reach` -- the only range an SDF bake keeps.
func signed_distance(p: Vector2, cap: float) -> float:
	var best := cap
	for i in _candidates(p):
		var lb := PolygonSdf._bbox_distance_lower_bound(p, _boxes[i])
		if lb > 0.0 and lb >= best:
			continue
		best = minf(best, _shape_distance(i, p, cap))
		if best <= -cap:
			break
	return best


## `PolygonSdf.nearest_polygon_index(p, polygons, bboxes, holes)`: the topmost polygon containing `p`
## (its holes excluded), else the one whose boundary -- holes included -- is nearest (lowest index on
## a tie).
func winner(p: Vector2) -> int:
	var cand := _candidates(p)
	for j in range(cand.size() - 1, -1, -1):
		var i := cand[j]
		if PolygonSdf._bbox_distance_lower_bound(p, _boxes[i]) > 0.0:
			continue
		if _contains(i, p):
			return i
	return _nearest(p, cand)


## `PolygonSdf.color_stack(p, polygons, bboxes, holes, opaque)`: every polygon containing `p`, topmost
## first, down to and including the first `opaque` one; outside every polygon, just the nearest.
func stack(p: Vector2, opaque: PackedByteArray = PackedByteArray()) -> PackedInt32Array:
	var out := PackedInt32Array()
	var cand := _candidates(p)
	for j in range(cand.size() - 1, -1, -1):
		var i := cand[j]
		if PolygonSdf._bbox_distance_lower_bound(p, _boxes[i]) > 0.0:
			continue
		if _contains(i, p):
			out.append(i)
			if PolygonSdf.is_opaque(opaque, i):
				return out
	if out.is_empty():
		var n := _nearest(p, cand)
		if n != -1:
			out.append(n)
	return out


## True when some polygon's boundary (holes included) passes within `r` of `p`. Exact for any
## `r <= reach`, pruned by each polygon's outer bbox like the reference scans -- so a hole reaching out
## past its own outer ring is not seen there, where it bounds nothing visible anyway.
func boundary_within(p: Vector2, r: float) -> bool:
	for i in _candidates(p):
		if PolygonSdf._bbox_distance_lower_bound(p, _boxes[i]) >= r:
			continue
		if _boundary_distance(i, p, r) < r:
			return true
	return false


## The polygon whose boundary is nearest `p` -- the tile's candidates within `reach` first, then, with
## nothing that close, every polygon (the reference's own pruned scan).
func _nearest(p: Vector2, cand: PackedInt32Array) -> int:
	var best := _reach
	var best_idx := -1
	for i in cand:
		if PolygonSdf._bbox_distance_lower_bound(p, _boxes[i]) >= best:
			continue
		var d := _boundary_distance(i, p, best)
		if d < best:
			best = d
			best_idx = i
	if best_idx != -1:
		return best_idx
	best = INF
	for i in _polys.size():
		if PolygonSdf._bbox_distance_lower_bound(p, _boxes[i]) >= best:
			continue
		var d := _boundary_distance(i, p, best)
		if d < best:
			best = d
			best_idx = i
	return best_idx


func _candidates(p: Vector2) -> PackedInt32Array:
	return _tiles.get(_tile_of(p), _empty)


func _tile_of(p: Vector2) -> Vector2i:
	return Vector2i(floori((p.x - _tile_origin.x) / _tile), floori((p.y - _tile_origin.y) / _tile))


func _holes_at(i: int) -> Array:
	return PolygonSdf._holes_at(_holes, i)


func _masks_of(i: int) -> Array:
	return _masks[i] if i < _masks.size() else []


## Polygon i's own signed distance, holes cut out, clamped to +/-cap -- `PolygonSdf
## ._shape_signed_distance`'s `max(d_outer, -d_hole...)`: outside the outer ring and every hole it is
## the outer ring's distance; inside the outer ring and no hole, minus the nearest ring; inside
## holes, the largest of those holes' own distances (and the outer's, if outside it too).
func _shape_distance(i: int, p: Vector2, cap: float) -> float:
	var big := _big[i]
	if big == null:
		return clampf(PolygonSdf._shape_signed_distance(p, _polys[i], _holes_at(i), _masks_of(i)), -cap, cap)
	var in_o := big.in_outer(p)
	var hs := big.holes_at(p)
	if hs.is_empty():
		return -big.dist(p, -1, cap, true) if in_o else big.dist(p, 0, cap)
	var d := -cap if in_o else big.dist(p, 0, cap)
	for k in hs:
		d = maxf(d, big.dist(p, k, cap))
	return d


func _contains(i: int, p: Vector2) -> bool:
	var big := _big[i]
	if big == null:
		return Geometry2D.is_point_in_polygon(p, _polys[i]) and not PolygonSdf._in_any_hole(p, _holes_at(i))
	return big.in_outer(p) and big.holes_at(p).is_empty()


## Unsigned distance to polygon i's whole boundary, holes included, capped at `cap` for an indexed one
## -- `PolygonSdf.boundary_distance`.
func _boundary_distance(i: int, p: Vector2, cap: float) -> float:
	var big := _big[i]
	if big == null:
		return PolygonSdf.boundary_distance(p, _polys[i], _holes_at(i))
	return big.dist(p, -1, cap)
