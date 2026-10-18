class_name SvgHoles
extends RefCounted
## Make Hole / Release Hole on an SVG document (.claude/docs/HOLES.md "SVG counterpart"). Pure ops, UI-free.
##
## An SVG node's holes are IMPLICIT: a subpath nested an odd number deep (EVENODD), or an odd-depth one winding
## against its container (NONZERO) -- `SvgFlatten.ring_nesting` is the one classifier, the same one the bake uses.
## MAKE appends the picked path's single subpath to the shape directly beneath it that fully encloses it
## (`encloser`), reversed when the fill rule would not read it as a hole, and removes the picked node. RELEASE
## is the inverse: each hole subpath (with whatever is nested inside it) becomes its own filled node right above
## its former encloser. One pure `plan_make` drives the gate AND the commit, all-or-nothing (CLAUDE.md "One pure
## plan()"); a refused call mutates nothing. All geometry is compared in document space (`tree.world_transform`).

const UNIT := SvgFlatten.DEFAULT_UNIT


## How many holes `n` carries. Free for the common single-subpath node.
static func count(n: SvgNode) -> int:
	return hole_indices(n).size()


## Indices into `n.subpaths` of every hole subpath (ascending), nested ones included.
static func hole_indices(n: SvgNode) -> Array[int]:
	var out: Array[int] = []
	if n == null or n.kind != SvgNode.Kind.PATH or n.needs_raster or n.subpaths.size() < 2 or not n.has_fill():
		return out
	var hole: Array = SvgFlatten.ring_nesting(_rings(n.subpaths, Transform2D.IDENTITY), n.fill_rule)["hole"]
	for i in hole.size():
		if hole[i]:
			out.append(i)
	return out


## `{"pairs": Array[{"inner": int, "encloser": int, "ring": SvgSubpath}], "refusal": String}` for making each of
## `ids` a hole. `ring` is the inner's subpath already in the encloser's space and wound so the encloser reads it
## as a hole. `refusal` is "" when every pick has a legal encloser, else the first reason (and `pairs` is empty).
static func plan_make(tree: SvgTree, ids: PackedInt32Array) -> Dictionary:
	var out := {"pairs": [] as Array[Dictionary], "refusal": ""}
	var picks: Array[int] = []
	for id in ids:
		if not picks.has(id):
			picks.append(id)
	if tree == null or picks.is_empty():
		out["refusal"] = "Select the path to cut as a hole"
		return out
	var list := tree.draw_list()
	var pairs: Array[Dictionary] = []
	for id in picks:
		var why := inner_refusal(tree, id)
		if why == "":
			var found := encloser(tree, id, list)
			why = String(found["refusal"])
			if why == "":
				var enc_id := int(found["node"])
				var ring := _wound_as_hole(tree, id, enc_id)
				if ring == null:
					why = "cannot be wound as a hole of %s" % _label(tree, enc_id)
				else:
					pairs.append({"inner": id, "encloser": enc_id, "ring": ring})
		if why != "":
			out["refusal"] = "%s %s" % [_label(tree, id), why]
			return out
	for p in pairs:
		if picks.has(int(p["encloser"])):
			out["refusal"] = "%s is itself being made a hole" % _label(tree, int(p["encloser"]))
			return out
	for i in pairs.size():
		for j in range(i + 1, pairs.size()):
			if int(pairs[i]["encloser"]) != int(pairs[j]["encloser"]):
				continue
			var a := int(pairs[i]["inner"])
			var b := int(pairs[j]["inner"])
			if HoleFit.overlap_area(_polygon(tree, a), _polygon(tree, b)) > HoleFit.AREA_EPS:
				out["refusal"] = "%s and %s overlap" % [_label(tree, a), _label(tree, b)]
				return out
	out["pairs"] = pairs
	return out


## Why `id` cannot be cut out as a hole by itself ("" when it can).
static func inner_refusal(tree: SvgTree, id: int) -> String:
	var n := tree.get_node(id)
	if n == null or n.is_group() or n.needs_raster:
		return "is not a path"
	if n.locked:
		return "is locked"
	if n.has_clip():
		return "is clipped"
	if not n.has_fill():
		return "has no fill"
	if n.subpaths.size() != 1:
		return "has holes -- release them first" if count(n) > 0 else "has several subpaths"
	var sp := n.subpaths[0]
	if not sp.closed or sp.size() < 3:
		return "is an open path"
	return ""


## `{"node": int, "refusal": String}`: the filled path directly beneath `id` in paint order (topmost first) that
## fully encloses it. A path beneath that only partly covers it is skipped; one with a hole under it or running
## along its rim stops the search with that reason; nothing found is a refusal too. `list` = `tree.draw_list()`.
static func encloser(tree: SvgTree, id: int, list: Array[Dictionary] = []) -> Dictionary:
	if list.is_empty():
		list = tree.draw_list()
	var at := -1
	for i in list.size():
		if int(list[i]["id"]) == id:
			at = i
			break
	if at == -1:
		return {"node": -1, "refusal": "is hidden"}
	var inner := _polygon(tree, id, list[at]["xform"])
	var box := RegionBool.bbox(inner)
	for i in range(at - 1, -1, -1):
		var entry: Dictionary = list[i]
		var c := tree.get_node(int(entry["id"]))
		if c == null or c.needs_raster or not c.has_fill() or bool(entry["clipped"]):
			continue
		var region := SvgFlatten.classify_rings(_rings(c.subpaths, entry["xform"]), c.fill_rule)
		var outers: Array = region["outers"]
		var hole_lists: Array = region["holes"]
		for k in outers.size():
			var outer: PackedVector2Array = outers[k]
			if not RegionBool.bbox(outer).grow(HoleFit.AREA_EPS).encloses(box):
				continue
			var holes: Array[PackedVector2Array] = []
			for h in hole_lists[k]:
				holes.append(h)
			match HoleFit.classify(inner, RegionBool.make(outer, holes)):
				HoleFit.Fit.ENCLOSED:
					if c.locked:
						return {"node": -1, "refusal": "cannot become a hole of %s (it is locked)" % _label(tree, c.id)}
					return {"node": c.id, "refusal": ""}
				HoleFit.Fit.OVERLAPS_HOLE:
					return {"node": -1, "refusal": "overlaps a hole of %s" % _label(tree, c.id)}
				HoleFit.Fit.TOUCHES:
					return {"node": -1, "refusal": "runs along the edge of %s" % _label(tree, c.id)}
	return {"node": -1, "refusal": "has no shape beneath it that fully encloses it"}


## Applies `plan_make`'s pairs. Returns the ENCLOSER ids (the paths that grew a hole). Call only with a plan whose
## `refusal` is "".
static func make(tree: SvgTree, pairs: Array[Dictionary]) -> Array[int]:
	var out: Array[int] = []
	for p in pairs:
		var enc_id := int(p["encloser"])
		tree.get_node(enc_id).subpaths.append(p["ring"] as SvgSubpath)
		tree.remove(int(p["inner"]))
		if not out.has(enc_id):
			out.append(enc_id)
	return out


## "" when every hole of `id` can be released, else why not.
static func release_refusal(tree: SvgTree, id: int) -> String:
	var n := tree.get_node(id)
	if n == null or n.is_group() or n.needs_raster:
		return "is not a path"
	if n.locked:
		return "is locked"
	if count(n) == 0:
		return "has no holes"
	return ""


## Turns each hole of `id` into a node of its own (the hole subpath plus everything nested inside it), right above
## `id`, in the encloser's space with its fill, fill rule, gradient and opacity and no stroke. Returns the new ids.
## Call only after `release_refusal` returned "".
static func release(tree: SvgTree, id: int) -> Array[int]:
	var n := tree.get_node(id)
	var rings := _rings(n.subpaths, Transform2D.IDENTITY)
	var nest := SvgFlatten.ring_nesting(rings, n.fill_rule)
	var hole: Array = nest["hole"]
	var depth: PackedInt32Array = nest["depth"]
	var container: PackedInt32Array = nest["container"]
	var members: Dictionary[int, Array] = {}
	for i in rings.size():
		var owner := _owner(i, hole, depth, container)
		if owner != -1:
			if not members.has(owner):
				members[owner] = []
			(members[owner] as Array).append(i)
	var siblings := tree.roots() if n.parent_id == -1 else tree.children_of(n.parent_id)
	var at := siblings.find(id)
	var owners: Array[int] = []
	for key in members:
		owners.append(key)
	owners.sort()
	var out: Array[int] = []
	var gone: Array[int] = []
	for k in owners.size():
		var m := tree.get_node(tree.add(SvgNode.Kind.PATH, n.parent_id, at + 1 + k))
		m.name = ("%s hole" % n.name) if n.name != "" else "Hole"
		m.transform = n.transform
		m.opacity = n.opacity
		m.fill = n.fill
		m.fill_rule = n.fill_rule
		m.gradient = n.gradient.clone() if n.gradient != null else null
		m.tint_target = n.tint_target
		var subs: Array[SvgSubpath] = []
		for i in members[owners[k]]:
			subs.append(n.subpaths[i].clone())
			gone.append(i)
		m.subpaths = _wound_nested(subs, n.fill_rule)
		out.append(m.id)
	gone.sort()
	gone.reverse()
	for i in gone:
		n.subpaths.remove_at(i)
	return out


## The top-level hole (odd depth 1) ring `i` belongs to: itself, or the first one on its container chain.
static func _owner(i: int, hole: Array, depth: PackedInt32Array, container: PackedInt32Array) -> int:
	var j := i
	var steps := container.size() + 1  # identical overlapping rings can list each other as container: a cycle must end the walk
	while j != -1 and steps > 0:
		if depth[j] == 1 and hole[j]:
			return j
		j = container[j]
		steps -= 1
	return -1


## `sub_list` (one released hole's rings, the hole first) with every odd-depth nested ring reversed when the
## NONZERO rule would not read it as a hole: an island in the old encloser is solid whatever its winding, but
## inside the released shape it is that shape's own hole.
static func _wound_nested(sub_list: Array[SvgSubpath], fill_rule: int) -> Array[SvgSubpath]:
	if fill_rule != SvgNode.FillRule.NONZERO or sub_list.size() < 2:
		return sub_list
	var nest := SvgFlatten.ring_nesting(_rings(sub_list, Transform2D.IDENTITY), fill_rule)
	var hole: Array = nest["hole"]
	var depth: PackedInt32Array = nest["depth"]
	var out: Array[SvgSubpath] = []
	for i in sub_list.size():
		out.append(sub_list[i].reversed() if depth[i] % 2 == 1 and not hole[i] else sub_list[i])
	return out


## `id`'s only subpath, transformed into `enc_id`'s space, wound so `enc_id` reads it as a hole -- null when
## neither direction does (a degenerate nesting; `plan_make` turns it into a refusal).
static func _wound_as_hole(tree: SvgTree, id: int, enc_id: int) -> SvgSubpath:
	var inner := tree.get_node(id)
	var enc := tree.get_node(enc_id)
	var to_enc := tree.world_transform(enc_id).affine_inverse() * tree.world_transform(id)
	var ring := inner.subpaths[0].transformed(to_enc)
	var trial: Array[SvgSubpath] = enc.subpaths.duplicate()
	trial.append(ring)
	if _last_is_hole(trial, enc.fill_rule):
		return ring
	trial[trial.size() - 1] = ring.reversed()
	if _last_is_hole(trial, enc.fill_rule):
		return trial[trial.size() - 1]
	return null


static func _last_is_hole(sub_list: Array[SvgSubpath], fill_rule: int) -> bool:
	var hole: Array = SvgFlatten.ring_nesting(_rings(sub_list, Transform2D.IDENTITY), fill_rule)["hole"]
	return bool(hole[hole.size() - 1])


static func _rings(sub_list: Array[SvgSubpath], xf: Transform2D) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for sp in sub_list:
		out.append(sp.transformed(xf).sample(UNIT))
	return out


## `id`'s only subpath flattened in document space (`xf` = its world transform when the caller has it).
static func _polygon(tree: SvgTree, id: int, xf: Variant = null) -> PackedVector2Array:
	var world: Transform2D = xf if xf != null else tree.world_transform(id)
	return tree.get_node(id).subpaths[0].transformed(world).sample(UNIT)


static func _label(tree: SvgTree, id: int) -> String:
	var n := tree.get_node(id)
	if n != null and n.name != "":
		return "'%s'" % n.name
	return "Path %d" % id
