class_name CompoundOutline
extends RefCounted
## Which faces are outlined TOGETHER. A compound shape (.claude/docs/COMPOUND_SHAPES.md) is one shape
## made of several faces -- including a shape split around a hole, whose pieces share a cut line. A
## Outline resolved per face would trace that cut, so the members of one compound that share one
## identical outline are outlined as ONE: `FaceOutline.resolve_many` over their rings, drawn/baked once,
## at the group's ANCHOR -- its frontmost member in paint order, so the band paints over every
## member's fill. Every other member of the group draws no outline of its own.
##
## The ONE grouping rule CanvasView, AtlasBoundarySampler and FitCanvas's ghost all read, so the
## canvas, the bake and the preview can never disagree about which bands exist. Pure: document in,
## plan out. One pass over the faces, so it is safe per redraw.
##
## A member that is hidden, unoutlined, or carries a DIFFERENT outline from its siblings is not folded
## in -- it outlines itself (an outline set on one piece alone in Face mode outlines that piece).


## {"anchor_of": Dictionary[int, int] (every grouped face -> its group's anchor, the anchor
## included), "members": Dictionary[int, Array] (anchor -> the group's face ids, back to front)}.
## A face absent from `anchor_of` outlines itself.
static func plan(doc: AssetDocument) -> Dictionary:
	var anchor_of: Dictionary[int, int] = {}
	var members: Dictionary[int, Array] = {}
	var out := {"anchor_of": anchor_of, "members": members}
	if doc == null or doc.is_svg():
		return out
	# Runs on every canvas redraw, so the one pass collects only OUTLINED visible parts -- a group needs
	# at least one -- and a document without any (nearly all of them) is done after it.
	var parts: Dictionary[int, Array] = {}
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.part_of == -1 or f.hidden or not f.has_outline():
			continue
		if not parts.has(f.part_of):
			parts[f.part_of] = []
		parts[f.part_of].append(fid)
	if parts.is_empty():
		return out
	var z_of_layer: Dictionary[int, Dictionary] = {}  # layer -> fid -> z index, built on first use
	for primary: int in parts:
		var fids: Array[int] = [primary]
		for pid in (parts[primary] as Array):
			fids.append(int(pid))
		for group in _groups(doc, fids, false):
			if group.size() < 2:
				continue
			var layer := doc.faces.get_face(int(group[0])).layer
			if not z_of_layer.has(layer):
				var z: Dictionary[int, int] = {}
				var ordered := doc.faces.ids_in_layer(layer)
				for i in ordered.size():
					z[ordered[i]] = i
				z_of_layer[layer] = z
			var zmap: Dictionary = z_of_layer[layer]
			group.sort_custom(func(a: int, b: int) -> bool: return int(zmap.get(a, 0)) < int(zmap.get(b, 0)))
			var anchor: int = group[group.size() - 1]
			members[anchor] = group
			for fid: int in group:
				anchor_of[fid] = anchor
	return out


## `plan`'s grouping for ONE compound's members, `ordered` back to front (so each group comes out in
## paint order and its last face is the anchor), in `plan`'s own shape. `include_hidden` groups hidden
## members too: the Layers grid thumbnail (`ShapeThumbnail`) shows a shape as it looks VISIBLE, so a
## hidden compound must not show its cut line outlined -- the canvas and the bake never pass it.
static func group_members(doc: AssetDocument, ordered: Array[int], include_hidden: bool) -> Dictionary:
	var anchor_of: Dictionary[int, int] = {}
	var members: Dictionary[int, Array] = {}
	for group in _groups(doc, ordered, include_hidden):
		if group.size() < 2:
			continue
		var anchor: int = group[group.size() - 1]
		members[anchor] = group
		for fid: int in group:
			anchor_of[fid] = anchor
	return {"anchor_of": anchor_of, "members": members}


## `fids` split by identical outline (`_key`), each group in `fids`' own order. A unoutlined or
## degenerate face -- and, unless `include_hidden`, a hidden one -- joins no group.
static func _groups(doc: AssetDocument, fids: Array[int], include_hidden: bool) -> Array[Array]:
	var by_key: Dictionary[String, Array] = {}
	for fid in fids:
		var f := doc.faces.get_face(fid)
		if f == null or (f.hidden and not include_hidden) or not f.has_outline() or f.loop.size() < 3:
			continue
		var key := _key(f)
		if not by_key.has(key):
			by_key[key] = []
		by_key[key].append(fid)
	var out: Array[Array] = []
	for key in by_key:
		out.append(by_key[key])
	return out


## Two faces outline together only when every outline field matches, on one layer.
static func _key(f: FaceData) -> String:
	return "%d|%s|%s|%d|%d" % [f.layer, str(f.outline_width), f.outline_color.to_html(true),
		f.outline_align, f.outline_join]
