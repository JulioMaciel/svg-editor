class_name SvgHoleCover
extends RefCounted
## What of a hole actually SHOWS: the hole minus every opaque fill painted above its node, in
## SvgToGrid's grid space. `SvgToGrid._kept_holes` fills a hole in when all that shows is sub-texel
## specks: no grid tool can fill a hole once it is split into pieces, and every kept hole costs a
## straight seam across its shape. Traced art cuts a hole under most features it then paints on top.
## On the imported maga face, the brows sit in exact brow-shaped holes of the skin, costing a seam
## across the forehead (2026-09-27, .claude/docs/SVG_ASSETS.md "Hidden and sub-texel holes are
## filled"). Pure: an SvgTree in, grid-space regions out.
##
## Only a shape that certainly hides what is under it counts as a cover:
## - a visible filled PATH (`SvgTree.draw_list` skips hidden subtrees);
## - a flat opaque fill: no gradient, full fill alpha, full composed opacity;
## - no clip anywhere above it, and no raster fallback.
## Its stroke never counts. Anything else is ignored, so a hole is only filled where the source shows
## none of it.
##
## `backdrop` looks the other way, down the paint order: the one cover a hole's visible part shows in
## full. `SvgToGrid._kept_holes` fills such a hole and repaints the hole's own outline in that cover's
## colour just above it -- the same picture with no seam. The maga face's eyes are only 84% covered,
## but what shows is all the lighter skin painted under the face (2026-09-28, SVG_ASSETS.md "Holes
## over one colour are repainted").

## A visible part of a hole narrower than one bake texel everywhere AND under this many square texels
## is a speck (`is_speck`). Both, never either: a hole a texel wide still bakes, and a long sub-texel
## slit (a gap between two strands of line art) still reads as a line.
const SPECK_MAX_TEXELS2 := 4.0

var _to_grid: Transform2D
var _tree: SvgTree
## Paint order (`SvgTree.draw_list`): node id -> position.
var _position: Dictionary[int, int] = {}
## Per position: the node id, its world transform, and whether it is a cover.
var _ids: PackedInt32Array = PackedInt32Array()
var _xforms: Array[Transform2D] = []
var _covers: Array[bool] = []
## Per position: the grid-space box of its control polygon, grown by half its stroke; unbounded for a
## raster fallback, which has no geometry to measure.
var _boxes: Array[Rect2] = []
## Cover regions (RegionBool, keyed for reuse as cuts), built on first use, per position.
var _regions: Dictionary[int, Array] = {}


## `tree` already closed and padded (SvgToGrid.convert's working clone), `scale` its grid scale.
func _init(tree: SvgTree, scale: float) -> void:
	_tree = tree
	_to_grid = Transform2D(Vector2(scale, 0.0), Vector2(0.0, scale), Vector2.ZERO)
	for entry in tree.draw_list():
		var id := int(entry["id"])
		var n := tree.get_node(id)
		var xf: Transform2D = entry["xform"]
		_position[id] = _ids.size()
		_ids.append(id)
		_xforms.append(xf)
		var cover := n != null and not n.needs_raster and n.has_fill() and n.gradient == null \
				and n.fill.a >= 1.0 and float(entry["opacity"]) >= 1.0 and not bool(entry["clipped"])
		_covers.append(cover)
		_boxes.append(_paint_box(n, _to_grid * xf))


## What shows of `hole` (a grid-space ring of node `node_id`): the hole less every cover painted above
## that node, as RegionBool regions. The whole hole when nothing covers it, or when the node is not
## drawn at all (hidden).
func visible_parts(node_id: int, hole: PackedVector2Array) -> Array[Dictionary]:
	var shows: Array[Dictionary] = [RegionBool.make(RegionBool.positive(hole))]
	if not _position.has(node_id):
		return shows
	var box := RegionBool.bbox(hole)
	var cuts: Array[Dictionary] = []
	for k in range(_position[node_id] + 1, _ids.size()):
		if _covers[k] and _boxes[k].intersects(box, true):
			cuts.append_array(_cover_regions(k))
	if cuts.is_empty():
		return shows
	return RegionBool.difference(shows, cuts)


## The node that `parts` (what `visible_parts` left of a hole of node `node_id`) show whole: the
## nearest shape painted below that is a cover under all of them, or null. Shapes below that miss the
## parts are passed over; null when one is not a cover, when a cover lies under only some of the parts
## (they show several shapes), or when they show nothing below but the empty backdrop. Specks
## (`only_specks`) count as nothing either way. Null too for a hidden node or a hole hidden whole.
func backdrop(node_id: int, parts: Array[Dictionary], texel: float) -> SvgNode:
	if not _position.has(node_id) or only_specks(parts, texel):
		return null
	var box := RegionBool.bbox(parts[0]["outer"])
	for r in parts:
		box = box.merge(RegionBool.bbox(r["outer"]))
	for k in range(_position[node_id] - 1, -1, -1):
		if not _boxes[k].intersects(box, true):
			continue
		if not _covers[k]:
			return null
		var cover: Array[Dictionary] = []
		cover.assign(_cover_regions(k))
		var rest := RegionBool.difference(parts, cover)
		if only_specks(rest, texel):
			return _tree.get_node(_ids[k])
		var keyed: Array[Dictionary] = []
		for r in rest:
			keyed.append(RegionBool.with_key(r))
		if not only_specks(RegionBool.difference(parts, keyed), texel):
			return null
	return null


## True when every one of `parts` (RegionBool regions) is a speck. Also true with no parts at all, for
## a hole hidden whole.
static func only_specks(parts: Array[Dictionary], texel: float) -> bool:
	for r in parts:
		if not is_speck(r, texel):
			return false
	return true


## True when region `r` is a speck the bake cannot draw: narrower than one `texel` everywhere and
## under SPECK_MAX_TEXELS2 of them in area.
static func is_speck(r: Dictionary, texel: float) -> bool:
	return RegionBool.net_area(r) < SPECK_MAX_TEXELS2 * texel * texel 			and RegionBool.region_narrower_than(r, texel)


func _cover_regions(k: int) -> Array:
	if _regions.has(k):
		return _regions[k]
	var n := _tree.get_node(_ids[k])
	var xf := _to_grid * _xforms[k]
	var rings: Array[PackedVector2Array] = []
	for sp in n.subpaths:
		rings.append(sp.transformed(xf).sample(SvgToGrid.SAMPLE_UNIT))
	var split := SvgFlatten.classify_rings(rings, n.fill_rule)
	var outers: Array = split["outers"]
	var hole_lists: Array = split["holes"]
	var out: Array = []
	for i in outers.size():
		var holes: Array[PackedVector2Array] = []
		for h: PackedVector2Array in (hole_lists[i] as Array):
			holes.append(h)
		out.append(RegionBool.with_key(RegionBool.make(outers[i], holes)))
	_regions[k] = out
	return out


## Where `n` can paint, under `xf`: its control box grown by half its stroke. A raster fallback has
## no geometry, so it may paint anywhere.
static func _paint_box(n: SvgNode, xf: Transform2D) -> Rect2:
	if n == null or n.needs_raster:
		return Rect2(-1e9, -1e9, 2e9, 2e9)
	var box := _control_box(n, xf)
	if n.has_stroke():
		box = box.grow(n.stroke_width * SvgFlatten.transform_scale(xf) * 0.5)
	return box


## Bounds of `n`'s anchors and handle tips under `xf` -- the control polygon bounds the curve.
static func _control_box(n: SvgNode, xf: Transform2D) -> Rect2:
	var box := Rect2()
	var has := false
	for sp in n.subpaths:
		var t := sp.transformed(xf)
		for i in t.anchors.size():
			for p: Vector2 in [t.anchors[i], t.anchors[i] + t.in_handles[i], t.anchors[i] + t.out_handles[i]]:
				if has:
					box = box.expand(p)
				else:
					box = Rect2(p, Vector2.ZERO)
					has = true
	return box
