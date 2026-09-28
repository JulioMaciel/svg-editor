class_name SvgHoleCover
extends RefCounted
## What of a hole actually SHOWS: the hole minus every opaque fill painted above its node, in
## SvgToGrid's grid space. `SvgToGrid._kept_holes` fills a hole in when all that shows is sub-texel
## specks: no grid tool can fill a hole once it is split into pieces, and every kept hole costs a
## straight seam across its shape. Traced art cuts a hole under most features it then paints on top.
## On the imported maga face, the brows sit in exact brow-shaped holes of the skin, costing a seam
## across the forehead; the eyes are only 84% covered, because the whites below show, so they stay
## (2026-09-27, .claude/docs/SVG_ASSETS.md "Hidden and sub-texel holes are filled"). Pure: an SvgTree
## in, grid-space regions out.
##
## Only a shape that certainly hides what is under it counts as a cover:
## - a visible filled PATH (`SvgTree.draw_list` skips hidden subtrees);
## - a flat opaque fill: no gradient, full fill alpha, full composed opacity;
## - no clip anywhere above it, and no raster fallback.
## Its stroke never counts. Anything else is ignored, so a hole is only filled where the source shows
## none of it.

var _to_grid: Transform2D
var _tree: SvgTree
## Paint order (`SvgTree.draw_list`): node id -> position.
var _position: Dictionary[int, int] = {}
## Per position: the node id, its world transform, and whether it is a cover.
var _ids: PackedInt32Array = PackedInt32Array()
var _xforms: Array[Transform2D] = []
var _covers: Array[bool] = []
## Per position, covers only: the grid-space box of its control polygon. Rect2() otherwise.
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
		_boxes.append(_control_box(n, _to_grid * xf) if cover else Rect2())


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
