class_name CompoundOps
extends RefCounted
## Compound shapes: a primary face plus its `FaceData.part_of` parts (never chained). Finding the parts, the primary of
## any member, promoting a new primary, deleting parts, splitting a disconnected compound, and the refusal predicates
## that are part-aware (`plain_shape_refusal`, `holed_refusal`). Pure statics over a document.
## .claude/docs/COMPOUND_SHAPES.md

## Every part face whose `part_of` points at `primary` -- a full face scan.
static func find_parts(doc: AssetDocument, primary: int) -> Array[int]:
	var out: Array[int] = []
	for fid in doc.faces.ids():
		if doc.faces.get_face(fid).part_of == primary:
			out.append(fid)
	return out


## Primary face id -> its part face ids, one linear pass -- `find_parts`' batched form for sweeps
## (the Layers panel, connected_component), same rule as a face-store sweep elsewhere (batched forms for the draw path).
static func parts_by_primary(doc: AssetDocument) -> Dictionary:
	var out: Dictionary = {}
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.part_of != -1:
			if not out.has(f.part_of):
				out[f.part_of] = []
			(out[f.part_of] as Array).append(fid)
	return out


## "" when `fid` is a plain shape a loop-rewriting join (Bridge, Grow) may take part in, else why not:
## not a Shape Component master/instance or in a Component layer tree, not a compound member, not on a
## locked layer. `parts` is the batched `parts_by_primary` map. `allow_compound` lifts the compound-member
## rule for an op that takes a compound's every outline together (Grow).
static func plain_shape_refusal(doc: AssetDocument, fid: int, parts: Dictionary, allow_compound: bool = false) -> String:
	var f := doc.faces.get_face(fid)
	if f == null:
		return "does not exist"
	if f.loop.size() < 3:
		return "has no area"
	if f.component_master or f.instance_of != -1 or ComponentOps.in_component_tree(doc, f.layer):
		return "is part of a Component"
	if not allow_compound and (f.part_of != -1 or parts.has(fid)):
		return "is part of a compound shape"
	if doc.layers.is_locked(f.layer):
		return "is on a locked layer"
	return ""


## Why an op that cannot keep a face's holes refuses it, or "" when it has none. Kept beside
## `plain_shape_refusal` rather than inside it: Make Hole's ENCLOSER may already be holed.
## .claude/docs/HOLES.md "Refusals".
static func holed_refusal(doc: AssetDocument, fid: int) -> String:
	var f := doc.faces.get_face(fid)
	if f != null and f.has_holes():
		return "has holes -- release them first"
	return ""


static func is_part_face(doc: AssetDocument, face_id: int) -> bool:
	var f := doc.faces.get_face(face_id)
	return f != null and f.part_of != -1


## The compound's primary for `face_id` -- its `part_of` when it is a part, else itself.
static func compound_primary(doc: AssetDocument, face_id: int) -> int:
	var f := doc.faces.get_face(face_id)
	if f != null and f.part_of != -1 and doc.faces.has(f.part_of):
		return f.part_of
	return face_id


## Every member of `face_id`'s compound, primary first -- just `[face_id]` for an ordinary face.
static func compound_faces(doc: AssetDocument, face_id: int) -> Array[int]:
	var primary := compound_primary(doc, face_id)
	var out: Array[int] = [primary]
	out.append_array(find_parts(doc, primary))
	return out


## Whether `face_id` belongs to a compound (is a part, or a primary that has parts).
static func is_compound_member(doc: AssetDocument, face_id: int) -> bool:
	var f := doc.faces.get_face(face_id)
	if f == null:
		return false
	return f.part_of != -1 or not find_parts(doc, face_id).is_empty()


## Makes `new_primary` (a part of `old_primary`) the compound's primary: every other part is
## re-pointed at it, and the row's identity -- name, side tags, `use_parent_name`, `layer_outline` (and
## its ring), `layer_outline_excluded` (the user's exclusion lives on the primary) -- moves across, so the
## Layers row reads the same. `old_primary` is left a plain standalone face.
static func promote_compound_primary(doc: AssetDocument, old_primary: int, new_primary: int) -> void:
	var o := doc.faces.get_face(old_primary)
	var n := doc.faces.get_face(new_primary)
	if o == null or n == null or n.part_of != old_primary:
		return
	for pid in find_parts(doc, old_primary):
		if pid != new_primary:
			doc.faces.get_face(pid).part_of = new_primary
	n.part_of = -1
	n.name = o.name
	n.side = o.side
	n.side_v = o.side_v
	n.side_r = o.side_r
	n.use_parent_name = o.use_parent_name
	n.layer_outline = o.layer_outline
	n.layer_outline_ring = o.layer_outline_ring
	n.layer_outline_excluded = o.layer_outline_excluded
	o.name = ""
	o.side = ""
	o.side_v = ""
	o.side_r = ""
	o.use_parent_name = false
	o.layer_outline = false
	o.layer_outline_ring = 0
	o.layer_outline_excluded = false


## Deletes every face in `fids` (each through `TopologyDelete.delete_shape`, so its unshared edges
## ride along) WITHOUT taking the rest of its compound with it -- the per-outline delete Subtract and
## Hull need, since `TopologyDelete.delete_shape` on a primary removes every part. A doomed primary with a surviving
## member first hands the compound to the largest survivor (`promote_compound_primary`); with none,
## the cascade takes only doomed faces anyway.
static func delete_parts(doc: AssetDocument, fids: Array[int]) -> void:
	var doomed: Dictionary[int, bool] = {}
	for fid in fids:
		doomed[fid] = true
	var parts := parts_by_primary(doc)
	for fid in fids:
		if not parts.has(fid):
			continue
		var best := -1
		var best_area := -1.0
		for pid: int in (parts[fid] as Array):
			if doomed.has(pid) or not doc.faces.has(pid):
				continue
			var a := absf(PolyMath.signed_area(_loop_positions(doc, doc.faces.get_face(pid).loop)))
			if a > best_area:
				best_area = a
				best = pid
		if best != -1:
			promote_compound_primary(doc, fid, best)
	for fid in fids:
		TopologyDelete.delete_shape(doc, fid)


## `primary`'s compound split into one shape per CONNECTED group of its outlines -- a shape is one
## connected piece (.claude/docs/COMPOUND_SHAPES.md "What it is"). Two outlines are connected when they
## share a vertex or a vertex POSITION (a compound's pieces meet by position along their cut lines,
## each with its own vertices). The group holding `primary` stays its compound; every other group
## becomes its own shape: its largest outline the primary, named after `primary` (made unique in the
## layer, `dedupe_shape_sibling_name`), the `layer_outline` flag carried over, no side tags (a copy of
## them would collide under the parent-name pattern -- `VertexEdgeOps.split_face`'s rule). Returns every resulting
## primary, `primary` first; a connected compound or a lone face comes back as `[primary]`.
## ShapeSubtract.apply runs this on every compound a cut touched: a cut can leave a compound in islands.
static func split_disconnected_compound(doc: AssetDocument, primary: int) -> Array[int]:
	var out: Array[int] = [primary]
	var members := compound_faces(doc, primary)
	if members.size() < 2:
		return out
	var root: Array[int] = []
	for i in members.size():
		root.append(i)
	var owner: Dictionary = {}  # Vector2 -> member index
	for i in members.size():
		for ring in doc.faces.get_face(members[i]).rings():
			for v in ring:
				var p := doc.vertices.get_pos(int(v))
				if owner.has(p):
					_uf_union(root, i, int(owner[p]))
				else:
					owner[p] = i
	var groups: Dictionary[int, Array] = {}
	for i in members.size():
		var r := _uf_find(root, i)
		if not groups.has(r):
			groups[r] = []
		(groups[r] as Array).append(members[i])
	if groups.size() < 2:
		return out
	var pf := doc.faces.get_face(primary)
	var keep := _uf_find(root, 0)  # members[0] is `primary` (compound_faces lists it first)
	for r in groups:
		if r == keep:
			continue
		var group: Array = groups[r]
		var best := int(group[0])
		var best_area := -1.0
		for fid: int in group:
			var a := absf(PolyMath.signed_area(_loop_positions(doc, doc.faces.get_face(fid).loop)))
			if a > best_area:
				best_area = a
				best = fid
		for fid: int in group:
			doc.faces.get_face(fid).part_of = -1 if fid == best else best
		var nf := doc.faces.get_face(best)
		nf.layer_outline = pf.layer_outline
		nf.layer_outline_ring = pf.layer_outline_ring
		nf.layer_outline_excluded = pf.layer_outline_excluded
		nf.name = ShapeNaming.dedupe_shape_sibling_name(doc, nf.layer, best, pf.name) if not pf.name.is_empty() else ""
		out.append(best)
	return out


static func _uf_find(root: Array[int], i: int) -> int:
	while root[i] != i:
		root[i] = root[root[i]]
		i = root[i]
	return i


static func _uf_union(root: Array[int], a: int, b: int) -> void:
	root[_uf_find(root, a)] = _uf_find(root, b)


static func _loop_positions(doc: AssetDocument, loop: PackedInt32Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for v in loop:
		out.append(doc.vertices.get_pos(int(v)))
	return out
