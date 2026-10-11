class_name RasterContour
extends RefCounted
## Step 2 of Trace Image (.claude/docs/RASTER_TRACE.md): the boundary of a pixel mask as closed lattice rings. Pure.
##
## The image is a STACK: pixel rank 0 is the bottom colour, -1 is transparent, and layer L is the mask
## {rank >= L} -- the colour's own pixels plus everything painted above it. `trace_levels` walks every layer's mask
## boundary in one scan, so an edge between two colours is traced once per layer it separates and nothing can ever
## crack open between two neighbours (the upper layer simply covers the seam).
##
## A ring is every lattice corner the boundary visits (consecutive points exactly 1 apart, closed implicitly), in
## pixel-corner coordinates: pixel (x, y) spans (x, y)..(x+1, y+1). Inside is always on the walker's LEFT (y down), so
## an outer ring winds with negative shoelace area and a hole with positive; callers that fill EVEN-ODD need neither.
## Mask pixels are 4-connected: two pixels touching only at a corner are two rings that meet at that corner.

const DX: Array[int] = [1, 0, -1, 0]  # E, S, W, N
const DY: Array[int] = [0, 1, 0, -1]
## For a walker that just arrived at vertex (x, y) heading d: the pixel ahead-left / ahead-right, as offsets of (x, y).
const LAX: Array[int] = [0, 0, -1, -1]
const LAY: Array[int] = [-1, 0, 0, -1]
const RAX: Array[int] = [0, -1, -1, 0]
const RAY: Array[int] = [0, 0, -1, -1]


## The rings of every layer 0..levels-1: result[L] is Array[PackedVector2Array]. `rank` is w * h, values -1..levels-1.
@warning_ignore("integer_division")
static func trace_levels(rank: PackedInt32Array, w: int, h: int, levels: int) -> Array[Array]:
	var out: Array[Array] = []
	for _l in levels:
		out.append([])
	if levels <= 0 or w <= 0 or h <= 0:
		return out
	var stride: int = w + 1
	var starts: Array[PackedInt32Array] = _start_edges(rank, w, h, levels)
	var used := PackedByteArray()
	used.resize(stride * (h + 1) * 4)
	var step_cap: int = stride * (h + 1) * 4
	for level in levels:
		var keys: PackedInt32Array = starts[level]
		var rings: Array = out[level]
		for key in keys:
			if used[key] == 1:
				continue
			var ring := PackedVector2Array()
			var k: int = key
			var steps: int = 0
			while true:
				used[k] = 1
				var d: int = k & 3
				var v: int = k >> 2
				var x: int = v % stride
				var y: int = v / stride
				ring.append(Vector2(x, y))
				x += DX[d]
				y += DY[d]
				var nd: int = d
				if not _inside(rank, w, h, x + LAX[d], y + LAY[d], level):
					nd = (d + 3) & 3
				elif _inside(rank, w, h, x + RAX[d], y + RAY[d], level):
					nd = (d + 1) & 3
				k = (((y * stride) + x) << 2) | nd
				steps += 1
				if k == key or steps > step_cap or used[k] == 1:
					break
			if ring.size() >= 4:
				rings.append(ring)
		for key in keys:
			used[key] = 0
	return out


## Every directed boundary edge, grouped by the layers it bounds: key = vertex * 4 + direction (E, S, W, N). An edge
## between ranks lo < hi bounds layers lo+1..hi (the higher side is inside), walked with that side on the left.
@warning_ignore("integer_division")
static func _start_edges(rank: PackedInt32Array, w: int, h: int, levels: int) -> Array[PackedInt32Array]:
	var starts: Array[PackedInt32Array] = []
	for _l in levels:
		starts.append(PackedInt32Array())
	var stride: int = w + 1
	# Horizontal lattice edge (x, y)..(x+1, y): pixel above (x, y-1), pixel below (x, y).
	for y in range(h + 1):
		for x in w:
			var a: int = rank[(y - 1) * w + x] if y > 0 else -1
			var b: int = rank[y * w + x] if y < h else -1
			if a == b:
				continue
			if a > b:
				_add_edge(starts, (y * stride + x) * 4, b, a, levels)  # above is inside: heading E
			else:
				_add_edge(starts, (y * stride + x + 1) * 4 + 2, a, b, levels)  # below is inside: heading W
	# Vertical lattice edge (x, y)..(x, y+1): pixel left (x-1, y), pixel right (x, y).
	for y in h:
		for x in range(w + 1):
			var a: int = rank[y * w + x - 1] if x > 0 else -1
			var b: int = rank[y * w + x] if x < w else -1
			if a == b:
				continue
			if b > a:
				_add_edge(starts, (y * stride + x) * 4 + 1, a, b, levels)  # right is inside: heading S
			else:
				_add_edge(starts, ((y + 1) * stride + x) * 4 + 3, b, a, levels)  # left is inside: heading N
	return starts


static func _add_edge(starts: Array[PackedInt32Array], key: int, lo: int, hi: int, levels: int) -> void:
	for l in range(maxi(lo + 1, 0), mini(hi, levels - 1) + 1):
		starts[l].append(key)


static func _inside(rank: PackedInt32Array, w: int, h: int, px: int, py: int, level: int) -> bool:
	return px >= 0 and py >= 0 and px < w and py < h and rank[py * w + px] >= level


## Shoelace area of a ring (negative for an outer ring, see the class doc).
static func signed_area(ring: PackedVector2Array) -> float:
	var s: float = 0.0
	var n: int = ring.size()
	for i in n:
		var a: Vector2 = ring[i]
		var b: Vector2 = ring[(i + 1) % n]
		s += a.x * b.y - b.x * a.y
	return s * 0.5
