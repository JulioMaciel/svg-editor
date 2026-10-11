class_name RasterQuantize
extends RefCounted
## Step 1 of Trace Image (.claude/docs/RASTER_TRACE.md): a raster -> a small flat palette and one palette label per
## pixel (-1 = transparent / background). Pure logic -- no UI, no document, no autoload.
##
## `prepare` is the image-only half (resize, the interior-colour histogram) so a knob change re-runs only `run`.
##
## The palette is built from INTERIOR pixels only (a pixel whose right/down/left/up neighbours are all nearly the same
## colour), so the anti-aliased blend between two flat colours never becomes a palette entry; it is then bucketed to
## 5 bits per channel and clustered by weighted k-means (deterministic: heaviest bucket first, then the bucket that is
## both far from every centre and heavy). Every pixel -- blends included -- takes its nearest centre. Thin or tiny
## components (a blend that landed on a third colour, an alpha speck) are merged into the neighbour they share the
## longest border with, so the contour step never has to trace a sliver.

const ALPHA_CUTOFF := 128
## |dr|+|dg|+|db| (0..255 each) between two neighbours that still counts as "the same flat colour".
const FLAT_TOL := 12
const MAX_COLORS := 32
## Two palette centres closer than this (RGB, 0..1) are one colour.
const MERGE_DIST := 0.06
const KMEANS_ITERS := 12
## A component narrower than this (2 * area / perimeter, px) is an artefact, not a feature.
const THIN_WIDTH := 1.25
## A background colour must own at least this share of the border pixels.
const BG_BORDER_SHARE := 0.35


## The image half: working-size RGBA8 bytes plus the bucketed interior histogram.
class Prepared extends RefCounted:
	var w: int = 0
	var h: int = 0
	var src_w: int = 0
	var src_h: int = 0
	## Original pixels per working pixel (1.0 unless the image was downscaled to `max_side`).
	var scale: float = 1.0
	var rgba := PackedByteArray()
	## One entry per occupied 5-bit bucket: the mean colour (0..1) and the pixel count.
	var bucket_rgb := PackedVector3Array()
	var bucket_w := PackedFloat32Array()


static func prepare(src: Image, max_side: int) -> Prepared:
	var out := Prepared.new()
	if src == null or src.is_empty():
		return out
	var img: Image = src.duplicate()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	out.src_w = img.get_width()
	out.src_h = img.get_height()
	var longest: int = maxi(out.src_w, out.src_h)
	if max_side > 0 and longest > max_side:
		var f: float = float(max_side) / float(longest)
		img.resize(maxi(1, roundi(out.src_w * f)), maxi(1, roundi(out.src_h * f)), Image.INTERPOLATE_LANCZOS)
	out.w = img.get_width()
	out.h = img.get_height()
	out.scale = float(out.src_w) / float(out.w)
	out.rgba = img.get_data()
	_revive_dead_alpha(out.rgba)
	_build_histogram(out)
	return out


## A clipboard bitmap without an alpha channel can arrive with every alpha byte 0. A fully transparent image has
## nothing to trace, so that reading is never the intended one: it is opaque.
static func _revive_dead_alpha(rgba: PackedByteArray) -> void:
	var n: int = rgba.size()
	var i := 3
	while i < n:
		if rgba[i] != 0:
			return
		i += 4
	i = 3
	while i < n:
		rgba[i] = 255
		i += 4


static func _build_histogram(prep: Prepared) -> void:
	var w: int = prep.w
	var h: int = prep.h
	var rgba: PackedByteArray = prep.rgba
	var n: int = w * h
	var flat := PackedByteArray()
	flat.resize(n)
	for p in n:
		flat[p] = 1 if rgba[p * 4 + 3] >= ALPHA_CUTOFF else 0
	# A pixel is interior unless some neighbour is transparent or visibly a different colour: each pair is tested once
	# (right and down) and spoils both of its pixels.
	for y in h:
		for x in w:
			var p: int = y * w + x
			var i: int = p * 4
			var opaque: bool = rgba[i + 3] >= ALPHA_CUTOFF
			if x + 1 < w:
				var j: int = i + 4
				if not (opaque and rgba[j + 3] >= ALPHA_CUTOFF and _near(rgba, i, j)):
					flat[p] = 0
					flat[p + 1] = 0
			if y + 1 < h:
				var j: int = i + w * 4
				if not (opaque and rgba[j + 3] >= ALPHA_CUTOFF and _near(rgba, i, j)):
					flat[p] = 0
					flat[p + w] = 0
	if not _bucket(prep, flat):
		# Noise or a one-pixel-detail image: no interior at all. Fall back to every opaque pixel.
		for p in n:
			flat[p] = 1 if rgba[p * 4 + 3] >= ALPHA_CUTOFF else 0
		_bucket(prep, flat)


static func _near(rgba: PackedByteArray, i: int, j: int) -> bool:
	return absi(rgba[i] - rgba[j]) + absi(rgba[i + 1] - rgba[j + 1]) + absi(rgba[i + 2] - rgba[j + 2]) <= FLAT_TOL


## Fills `prep`'s bucket arrays from the pixels `mask` selects. False when it selects none.
static func _bucket(prep: Prepared, mask: PackedByteArray) -> bool:
	var rgba: PackedByteArray = prep.rgba
	var index: Dictionary = {}
	var sums := PackedVector3Array()
	var counts := PackedFloat32Array()
	for p in mask.size():
		if mask[p] == 0:
			continue
		var i: int = p * 4
		var r: int = rgba[i]
		var g: int = rgba[i + 1]
		var b: int = rgba[i + 2]
		var key: int = ((r >> 3) << 10) | ((g >> 3) << 5) | (b >> 3)
		var slot: int = -1
		if index.has(key):
			slot = index[key]
		else:
			slot = counts.size()
			index[key] = slot
			sums.append(Vector3.ZERO)
			counts.append(0.0)
		sums[slot] += Vector3(r, g, b)
		counts[slot] += 1.0
	prep.bucket_rgb = PackedVector3Array()
	prep.bucket_w = counts
	for s in counts.size():
		prep.bucket_rgb.append(sums[s] / (counts[s] * 255.0))
	return not counts.is_empty()


## {"labels": PackedInt32Array (w * h, palette index or -1), "palette": PackedColorArray, "w", "h", "merged": int}.
## An image with no opaque pixel returns an empty palette.
static func run(prep: Prepared, colors: int, min_area: int, drop_background: bool) -> Dictionary:
	var palette: PackedColorArray = PackedColorArray()
	var centers: PackedVector3Array = _centers(prep, colors)
	for c in centers:
		palette.append(Color8(roundi(c.x * 255.0), roundi(c.y * 255.0), roundi(c.z * 255.0)))
	var result: Dictionary = {"labels": PackedInt32Array(), "palette": palette, "w": prep.w, "h": prep.h, "merged": 0}
	if centers.is_empty():
		return result
	var labels: PackedInt32Array = _label(prep, centers)
	if drop_background:
		_drop_background(labels, prep.w, prep.h)
	result["merged"] = _merge_small(labels, prep.w, prep.h, min_area)
	result["labels"] = labels
	return result


## Weighted k-means over the interior buckets. Deterministic.
static func _centers(prep: Prepared, colors: int) -> PackedVector3Array:
	var nb: int = prep.bucket_w.size()
	var centers := PackedVector3Array()
	if nb == 0:
		return centers
	var rgb: PackedVector3Array = prep.bucket_rgb
	var wt: PackedFloat32Array = prep.bucket_w
	var k: int = mini(clampi(colors, 2, MAX_COLORS), nb)
	var heaviest: int = 0
	for i in range(1, nb):
		if wt[i] > wt[heaviest]:
			heaviest = i
	centers.append(rgb[heaviest])
	var merge_sq: float = MERGE_DIST * MERGE_DIST
	var nearest := PackedFloat32Array()
	nearest.resize(nb)
	for i in nb:
		nearest[i] = rgb[i].distance_squared_to(centers[0])
	while centers.size() < k:
		var pick: int = -1
		var score: float = 0.0
		for i in nb:
			if nearest[i] <= merge_sq:
				continue
			var s: float = nearest[i] * wt[i]
			if s > score:
				score = s
				pick = i
		if pick < 0:
			break
		centers.append(rgb[pick])
		for i in nb:
			nearest[i] = minf(nearest[i], rgb[i].distance_squared_to(rgb[pick]))
	var m: int = centers.size()
	var assign := PackedInt32Array()
	assign.resize(nb)
	assign.fill(-1)
	for _iter in KMEANS_ITERS:
		var changed: bool = false
		var sums := PackedVector3Array()
		sums.resize(m)
		var weights := PackedFloat32Array()
		weights.resize(m)
		for i in nb:
			var best: int = 0
			var best_d: float = INF
			for c in m:
				var d: float = rgb[i].distance_squared_to(centers[c])
				if d < best_d:
					best_d = d
					best = c
			if assign[i] != best:
				assign[i] = best
				changed = true
			sums[best] += rgb[i] * wt[i]
			weights[best] += wt[i]
		for c in m:
			if weights[c] > 0.0:
				centers[c] = sums[c] / weights[c]
		if not changed:
			break
	return centers


## Nearest centre per pixel; one lookup per distinct colour.
static func _label(prep: Prepared, centers: PackedVector3Array) -> PackedInt32Array:
	var rgba: PackedByteArray = prep.rgba
	var n: int = prep.w * prep.h
	var labels := PackedInt32Array()
	labels.resize(n)
	var cache: Dictionary = {}
	var m: int = centers.size()
	for p in n:
		var i: int = p * 4
		if rgba[i + 3] < ALPHA_CUTOFF:
			labels[p] = -1
			continue
		var key: int = (rgba[i] << 16) | (rgba[i + 1] << 8) | rgba[i + 2]
		if cache.has(key):
			var hit: int = cache[key]
			labels[p] = hit
			continue
		var c: Vector3 = Vector3(rgba[i], rgba[i + 1], rgba[i + 2]) / 255.0
		var best: int = 0
		var best_d: float = INF
		for k in m:
			var d: float = c.distance_squared_to(centers[k])
			if d < best_d:
				best_d = d
				best = k
		cache[key] = best
		labels[p] = best
	return labels


## The label most of the border shares is the background; the pieces of it that touch the border become transparent
## (an interior patch of the same colour -- a white eye -- stays).
@warning_ignore("integer_division")
static func _drop_background(labels: PackedInt32Array, w: int, h: int) -> void:
	var tally: Dictionary = {}
	var border: int = 0
	for p in _border_pixels(w, h):
		border += 1
		var l: int = labels[p]
		tally[l] = int(tally.get(l, 0)) + 1
	var bg: int = -1
	var bg_n: int = 0
	for l: int in tally:
		var c: int = tally[l]
		if c > bg_n or (c == bg_n and l < bg):
			bg = l
			bg_n = c
	if bg < 0 or float(bg_n) < float(border) * BG_BORDER_SHARE:
		return
	var stack := PackedInt32Array()
	stack.resize(w * h)
	var top: int = 0
	for p in _border_pixels(w, h):
		if labels[p] == bg:
			labels[p] = -1
			stack[top] = p
			top += 1
	while top > 0:
		top -= 1
		var p: int = stack[top]
		var x: int = p % w
		var y: int = p / w
		if x > 0 and labels[p - 1] == bg:
			labels[p - 1] = -1
			stack[top] = p - 1
			top += 1
		if x + 1 < w and labels[p + 1] == bg:
			labels[p + 1] = -1
			stack[top] = p + 1
			top += 1
		if y > 0 and labels[p - w] == bg:
			labels[p - w] = -1
			stack[top] = p - w
			top += 1
		if y + 1 < h and labels[p + w] == bg:
			labels[p + w] = -1
			stack[top] = p + w
			top += 1


static func _border_pixels(w: int, h: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for x in w:
		out.append(x)
		if h > 1:
			out.append((h - 1) * w + x)
	for y in range(1, h - 1):
		out.append(y * w)
		if w > 1:
			out.append(y * w + w - 1)
	return out


## Merges every 4-connected component that is under `min_area` pixels or thinner than THIN_WIDTH into the neighbour
## label it shares the longest border with (ties: the lower label), smallest first, one pass. Returns how many.
@warning_ignore("integer_division")
static func _merge_small(labels: PackedInt32Array, w: int, h: int, min_area: int) -> int:
	var n: int = w * h
	var comp := PackedInt32Array()
	comp.resize(n)
	comp.fill(-1)
	var stack := PackedInt32Array()
	stack.resize(n)
	var small: Array[PackedInt32Array] = []
	var next_comp: int = 0
	for start in n:
		if comp[start] >= 0:
			continue
		var lab: int = labels[start]
		var members := PackedInt32Array()
		var perimeter: int = 0
		var top: int = 1
		stack[0] = start
		comp[start] = next_comp
		while top > 0:
			top -= 1
			var p: int = stack[top]
			members.append(p)
			var x: int = p % w
			var y: int = p / w
			if x > 0 and labels[p - 1] == lab:
				if comp[p - 1] < 0:
					comp[p - 1] = next_comp
					stack[top] = p - 1
					top += 1
			else:
				perimeter += 1
			if x + 1 < w and labels[p + 1] == lab:
				if comp[p + 1] < 0:
					comp[p + 1] = next_comp
					stack[top] = p + 1
					top += 1
			else:
				perimeter += 1
			if y > 0 and labels[p - w] == lab:
				if comp[p - w] < 0:
					comp[p - w] = next_comp
					stack[top] = p - w
					top += 1
			else:
				perimeter += 1
			if y + 1 < h and labels[p + w] == lab:
				if comp[p + w] < 0:
					comp[p + w] = next_comp
					stack[top] = p + w
					top += 1
			else:
				perimeter += 1
		next_comp += 1
		var area: int = members.size()
		if area < min_area or (2.0 * float(area)) / float(maxi(perimeter, 1)) < THIN_WIDTH:
			small.append(members)
	small.sort_custom(func(a: PackedInt32Array, b: PackedInt32Array) -> bool: return a.size() < b.size())
	var merged: int = 0
	for members in small:
		var lab: int = labels[members[0]]
		var tally: Dictionary = {}
		for p in members:
			var x: int = p % w
			var y: int = p / w
			if x > 0:
				_tally(tally, labels[p - 1], lab)
			if x + 1 < w:
				_tally(tally, labels[p + 1], lab)
			if y > 0:
				_tally(tally, labels[p - w], lab)
			if y + 1 < h:
				_tally(tally, labels[p + w], lab)
		var best: int = lab
		var best_n: int = 0
		for l: int in tally:
			var c: int = tally[l]
			if c > best_n or (c == best_n and l < best):
				best = l
				best_n = c
		if best == lab:
			continue
		for p in members:
			labels[p] = best
		merged += 1
	return merged


static func _tally(tally: Dictionary, neighbour: int, own: int) -> void:
	if neighbour != own:
		tally[neighbour] = int(tally.get(neighbour, 0)) + 1
