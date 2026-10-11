class_name RasterTrace
extends RefCounted
## Trace Image's one pure `plan()` (.claude/docs/RASTER_TRACE.md): a prepared raster -> an `SvgTree` of flat, stacked,
## curve-fitted shapes. The Trace page previews it and Apply lands it, so the two cannot drift. Pure -- no UI, no store,
## no history.
##
## Tracing is LOSSY, so it happens here, BEFORE the faithful `SvgGridPipeline` (never inside it): the tree this returns
## is stored as the `<base>_svg` source and converted exactly like a pasted SVG.
##
## Colours are painted largest-area first (rank 0 = bottom), each layer's shape being its colour's pixels PLUS every
## pixel painted above it (`RasterContour`), so the picture is pixel-exact and a visible seam is traced once, by the
## upper layer -- no cracks by construction. Subtract Z trims the hidden overdraw afterwards if it is unwanted.

## The trace's knobs. Defaults suit flat cartoon art.
class Options extends RefCounted:
	var colors: int = 12
	## Fit tolerance in working px; also scales the contour filter. Higher = smoother, rounder.
	var smooth: float = 0.75
	## Components under this many working px (or thinner than ~1 px) merge into a neighbour.
	var min_area: int = 6
	var drop_background: bool = true


const GROUP_NAME := "Traced"


## {"tree": SvgTree (null when refused), "palette": PackedColorArray (bottom first), "report": Dictionary,
## "refusal": String}. `report`: colors, shapes, rings, anchors, merged, w, h (working size), src_w, src_h, ms, content (the
## opaque extent as a Rect2 in SOURCE px -- where a viewer places the traced art over the original).
## `px_per_cell` turns original image px into the tree's grid cells, as an SVG import does.
static func plan(prep: RasterQuantize.Prepared, opts: Options, px_per_cell: int) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var report: Dictionary = {"colors": 0, "shapes": 0, "rings": 0, "anchors": 0, "merged": 0,
		"w": prep.w if prep != null else 0, "h": prep.h if prep != null else 0,
		"src_w": prep.src_w if prep != null else 0, "src_h": prep.src_h if prep != null else 0, "ms": 0}
	var result: Dictionary = {"tree": null, "palette": PackedColorArray(), "report": report, "refusal": ""}
	if prep == null or prep.w <= 0 or prep.h <= 0:
		result["refusal"] = "no image"
		return result
	var q: Dictionary = RasterQuantize.run(prep, opts.colors, opts.min_area, opts.drop_background)
	report["merged"] = q["merged"]
	var labels: PackedInt32Array = q["labels"]
	var palette: PackedColorArray = q["palette"]
	var order: PackedInt32Array = _paint_order(labels, palette.size())
	if order.is_empty():
		result["refusal"] = "nothing opaque to trace"
		return result
	var rank_of := PackedInt32Array()
	rank_of.resize(palette.size())
	rank_of.fill(-1)
	var layer_colors := PackedColorArray()
	for r in order.size():
		rank_of[order[r]] = r
		layer_colors.append(palette[order[r]])
	var rank := PackedInt32Array()
	rank.resize(labels.size())
	for p in labels.size():
		var l: int = labels[p]
		rank[p] = rank_of[l] if l >= 0 else -1
	var layers: Array[Array] = RasterContour.trace_levels(rank, prep.w, prep.h, order.size())
	report["content"] = _content_rect(layers, prep.scale)

	var to_cells: float = prep.scale / float(maxi(1, px_per_cell))
	var tree := SvgTree.new()
	var gid: int = tree.add(SvgNode.Kind.GROUP)
	tree.get_node(gid).name = GROUP_NAME
	for level in layers.size():
		var node_id: int = -1
		for ring: PackedVector2Array in layers[level]:
			var sp: SvgSubpath = RasterRingFit.fit(ring, opts.smooth)
			if sp == null:
				continue
			_scale(sp, to_cells)
			if node_id < 0:
				node_id = tree.add(SvgNode.Kind.PATH, gid)
				var n: SvgNode = tree.get_node(node_id)
				n.name = "c%02d_%s" % [level, layer_colors[level].to_html(false)]
				n.fill = layer_colors[level]
				n.fill_none = false
				n.fill_rule = SvgNode.FillRule.EVENODD
			tree.get_node(node_id).subpaths.append(sp)
			report["rings"] = int(report["rings"]) + 1
			report["anchors"] = int(report["anchors"]) + sp.size()
		if node_id >= 0:
			report["shapes"] = int(report["shapes"]) + 1
	report["colors"] = order.size()
	report["ms"] = Time.get_ticks_msec() - t0
	if int(report["shapes"]) == 0:
		result["refusal"] = "nothing the trace could hold"
		return result
	result["tree"] = tree
	result["palette"] = layer_colors
	return result


## Palette indices that own at least one pixel, largest area first (ties: the lower index) -- the bottom-up paint order.
static func _paint_order(labels: PackedInt32Array, palette_size: int) -> PackedInt32Array:
	var area := PackedInt32Array()
	area.resize(palette_size)
	for l in labels:
		if l >= 0:
			area[l] += 1
	var used: Array[int] = []
	for i in palette_size:
		if area[i] > 0:
			used.append(i)
	used.sort_custom(func(a: int, b: int) -> bool: return area[a] > area[b] or (area[a] == area[b] and a < b))
	return PackedInt32Array(used)


static func _scale(sp: SvgSubpath, k: float) -> void:
	for i in sp.anchors.size():
		sp.anchors[i] *= k
		sp.in_handles[i] *= k
		sp.out_handles[i] *= k


## `plan`'s tree as a throwaway SVG-kind asset at `px_per_cell`, ready for `SvgGridPipeline.run`.
static func as_svg_asset(tree: SvgTree, px_per_cell: int) -> AssetDocument:
	var src := AssetDocument.new()
	src.make_svg()
	src.px_per_cell = px_per_cell
	src.svg = tree
	return src


## The bounding box, in source px, of layer 0's rings: layer 0's mask is every opaque pixel, so its rings ARE the art's extent.
static func _content_rect(layers: Array[Array], scale: float) -> Rect2:
	if layers.is_empty():
		return Rect2()
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for ring: PackedVector2Array in layers[0]:
		for p in ring:
			lo = lo.min(p)
			hi = hi.max(p)
	if lo.x > hi.x:
		return Rect2()
	return Rect2(lo * scale, (hi - lo) * scale)
