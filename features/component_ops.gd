class_name ComponentOps
extends RefCounted
## Component/Instance: a reusable layer/sub-layer tree ("Component", LayerData.component_master)
## can have one or more live-linked "Instance" copies elsewhere in the same asset
## (LayerData.instance_of/instance_root + the four id maps). See .claude/docs/COMPONENTS.md.
##
## Modeled directly on the existing Border precedent (FaceData.border_of + TopologyOps
## .resync_borders, see .claude/docs/BORDER_SHAPES.md): resync_instances is a full re-derive pass,
## not an incremental hook, for the same reason resync_borders is -- there's no single choke point
## for vertex-position mutation in this codebase (EditTool drag, nudge, mirror/flip, grid scale, and
## alignment snap all write straight to VertexStore). Unlike Border (one derived face recomputed
## fresh every tick from pure geometry), an instance's geometry is an arbitrary multi-shape/multi-
## layer clone, so it needs a PERSISTED id map (LayerData.instance_*_map) rather than a stateless
## re-derivation -- the map is what lets resync recognize "this instance element already exists,
## just update it" vs. "the master grew a new one, mint it."
##
## Self-healing by construction: every mapped instance vertex/edge/face's transform-derived
## attributes (position, curve, loop, fill, gradient, pattern_recipe, stroke, vertex-paint) are OVERWRITTEN
## unconditionally from the master (or an override dict) on every resync tick. A LOCKED instance is
## therefore protected with zero gating code anywhere else in the codebase -- any edit attempted on
## it (drag a vertex, repaint a face, etc.) just reverts on the next end_change()/emit_live_change().
## The only state that must persist across ticks beyond the id maps is the two override dicts,
## written only via record_overrides/record_vertex_overrides, and only while that instance is
## unlocked -- re-locking (set_instance_unlocked(false)) clears both outright, snapping the instance
## back to the master's own colors on the very next resync.


## True if `layer_id` is eligible to become a component master: it exists, isn't already one, isn't
## itself part of any instance tree, and doesn't overlap another component's tree (its parent, if
## it's a sub-layer, isn't already a master; if it's top-level, none of its own children already
## are) -- components never nest or overlap.
static func can_become_component(doc: AssetDocument, layer_id: int) -> bool:
	var l := doc.layers.get_layer(layer_id)
	if l == null or l.component_master or l.instance_root != -1:
		return false
	if l.parent_id != -1:
		var parent := doc.layers.get_layer(l.parent_id)
		if parent != null and parent.component_master:
			return false
	else:
		for child_id in doc.layers.children_of(layer_id):
			var child := doc.layers.get_layer(child_id)
			if child != null and child.component_master:
				return false
	return true


## Marks/unmarks `layer_id` as a component master. Marking refuses (false) unless
## can_become_component; unmarking refuses (false) while any instance of it still exists (detach or
## delete those first).
static func set_component_master(doc: AssetDocument, layer_id: int, value: bool) -> bool:
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return false
	if value:
		if not can_become_component(doc, layer_id):
			return false
		l.component_master = true
		return true
	if not find_instances(doc, layer_id).is_empty():
		return false
	l.component_master = false
	return true


static func is_component(doc: AssetDocument, layer_id: int) -> bool:
	var l := doc.layers.get_layer(layer_id)
	return l != null and l.component_master


## Every instance root layer currently linked to master root `master_root_id`.
static func find_instances(doc: AssetDocument, master_root_id: int) -> Array[int]:
	var out: Array[int] = []
	for id in doc.layers.order():
		var l := doc.layers.get_layer(id)
		if l != null and l.instance_of == master_root_id:
			out.append(id)
	return out


## True if `layer_id` belongs to an instance tree at all (its own root, or one of the root's
## cloned member sub-layers) -- see LayerData.instance_root.
static func is_instance(doc: AssetDocument, layer_id: int) -> bool:
	var l := doc.layers.get_layer(layer_id)
	return l != null and l.instance_root != -1


## True when `layer_id` (or its parent) belongs to a Component tree, master or instance. Their
## vertices are addressed by id from `instance_vertex_map`, so a face in one must never have its
## vertices deleted, merged, re-minted or added to -- an instance would resolve a vertex that is gone
## or miss one that is new. The layer-tree counterpart of FaceData's own `component_master`/
## `instance_of` Shape Component flags.
static func in_component_tree(doc: AssetDocument, layer_id: int) -> bool:
	var l := doc.layers.get_layer(layer_id)
	if l == null:
		return false
	if l.component_master or l.instance_root != -1:
		return true
	var parent := doc.layers.get_layer(l.parent_id) if l.parent_id != -1 else null
	return parent != null and (parent.component_master or parent.instance_root != -1)


static func set_instance_offset(doc: AssetDocument, instance_root_id: int, offset: Vector2) -> void:
	var l := doc.layers.get_layer(instance_root_id)
	if l != null and l.instance_of != -1:
		l.instance_offset = offset


static func set_instance_flip(doc: AssetDocument, instance_root_id: int, flip_h: bool) -> void:
	var l := doc.layers.get_layer(instance_root_id)
	if l != null and l.instance_of != -1:
		l.instance_flip_h = flip_h


## `unlocked == false` also clears both override dicts (re-locking discards color overrides,
## snapping back to the master's own colors on the next resync -- not just blocking future edits).
static func set_instance_unlocked(doc: AssetDocument, instance_root_id: int, unlocked: bool) -> void:
	var l := doc.layers.get_layer(instance_root_id)
	if l == null or l.instance_of == -1:
		return
	l.instance_unlocked = unlocked
	if not unlocked:
		l.instance_color_overrides.clear()
		l.instance_vertex_color_overrides.clear()


## `face_id` -> `{"instance_root": int, "master_face_id": int}` if it's a mapped element of some
## instance tree, else `{}`. Linear scan, same idiom as TopologyOps.find_border.
static func owning_instance_face(doc: AssetDocument, face_id: int) -> Dictionary:
	for id in doc.layers.order():
		var l := doc.layers.get_layer(id)
		if l == null or l.instance_of == -1:
			continue
		for master_fid in l.instance_face_map:
			if int(l.instance_face_map[master_fid]) == face_id:
				return {"instance_root": id, "master_face_id": int(master_fid)}
	return {}


## `vertex_id` -> `{"instance_root": int, "master_vertex_id": int}` if it's a mapped element of some
## instance tree, else `{}`.
static func owning_instance_vertex(doc: AssetDocument, vertex_id: int) -> Dictionary:
	for id in doc.layers.order():
		var l := doc.layers.get_layer(id)
		if l == null or l.instance_of == -1:
			continue
		for master_vid in l.instance_vertex_map:
			if int(l.instance_vertex_map[master_vid]) == vertex_id:
				return {"instance_root": id, "master_vertex_id": int(master_vid)}
	return {}


## Every instance ROOT id whose own vertex set (`instance_vertex_map.values()`, spanning its whole
## tree) shares AT LEAST ONE member with `vertex_ids` -- a whole-instance selection matches (one id
## back), same as a PARTIAL one (say, one face out of a multi-face instance's tree) or a MIXED one
## that also includes ordinary/master vertices (e.g. dragging a whole parent layer that holds a
## master and one of its own instances together). Used by EditTool's drag and editor_shell's WASD
## nudge to redirect each matched instance's share of the gesture's delta into its own
## `instance_offset` instead of raw VertexStore writes, which the next resync would otherwise just
## revert -- see .claude/docs/COMPONENTS.md "Moving an instance".
static func instances_intersecting_vertex_set(doc: AssetDocument, vertex_ids: Array[int]) -> Array[int]:
	if vertex_ids.is_empty():
		return []
	var vset: Dictionary[int, bool] = {}
	for v in vertex_ids:
		vset[int(v)] = true
	var out: Array[int] = []
	for id in doc.layers.order():
		var l := doc.layers.get_layer(id)
		if l == null or l.instance_of == -1:
			continue
		for master_vid in l.instance_vertex_map:
			if vset.has(int(l.instance_vertex_map[master_vid])):
				out.append(id)
				break
	return out


## Records a flat-fill color override for whichever of `face_ids` resolve to an unlocked instance's
## mapped face, AND whose master face is itself flat-filled (gradient == null) -- mirrors
## FaceStore.set_tint_target's own flat-fill-only eligibility. Silently ignores everything else
## (locked instance, non-instance face, gradient-filled master) -- same "no-op rather than refuse"
## idiom the rest of this codebase's paint ops use.
static func record_overrides(doc: AssetDocument, face_ids: Array[int], color: Color) -> void:
	for fid in face_ids:
		var info := owning_instance_face(doc, fid)
		if info.is_empty():
			continue
		var l := doc.layers.get_layer(int(info["instance_root"]))
		if l == null or not l.instance_unlocked:
			continue
		var master_fid: int = info["master_face_id"]
		var master := doc.faces.get_face(master_fid)
		if master == null or master.gradient != null:
			continue
		l.instance_color_overrides[master_fid] = color


## Records a vertex-paint override for whichever of `vertex_ids` resolve to an unlocked instance's
## mapped vertex -- no flat-fill restriction (vertex paint is an overlay independent of a face's own
## fill kind, see .claude/docs/VERTEX_COLORS.md).
static func record_vertex_overrides(doc: AssetDocument, vertex_ids: Array[int], color: Color) -> void:
	for vid in vertex_ids:
		var info := owning_instance_vertex(doc, vid)
		if info.is_empty():
			continue
		var l := doc.layers.get_layer(int(info["instance_root"]))
		if l == null or not l.instance_unlocked:
			continue
		l.instance_vertex_color_overrides[int(info["master_vertex_id"])] = color


## Erases a vertex-paint override (if any) for whichever of `vertex_ids` resolve to an unlocked
## instance's mapped vertex -- falls back to mirroring the master's own paint state next resync.
static func clear_vertex_overrides(doc: AssetDocument, vertex_ids: Array[int]) -> void:
	for vid in vertex_ids:
		var info := owning_instance_vertex(doc, vid)
		if info.is_empty():
			continue
		var l := doc.layers.get_layer(int(info["instance_root"]))
		if l == null or not l.instance_unlocked:
			continue
		l.instance_vertex_color_overrides.erase(int(info["master_vertex_id"]))


## Unlinks `instance_root_id` from its master: clears every instance_* field on the root and
## `instance_root` on each of its cloned member sub-layers. No geometry/color copying needed --
## resync already writes real, resolved values into the instance's own FaceData/EdgeData/VertexStore
## entries every tick (never references), so "freeze as plain data" is already true the instant the
## link is cleared.
static func detach_instance(doc: AssetDocument, instance_root_id: int) -> void:
	var l := doc.layers.get_layer(instance_root_id)
	if l == null or l.instance_of == -1:
		return
	for member_id in l.instance_layer_map.values():
		if int(member_id) == instance_root_id:
			continue
		var ml := doc.layers.get_layer(int(member_id))
		if ml != null:
			ml.instance_root = -1
	l.instance_of = -1
	l.instance_root = -1
	l.instance_offset = Vector2.ZERO
	l.instance_flip_h = false
	l.instance_unlocked = false
	l.instance_layer_map.clear()
	l.instance_vertex_map.clear()
	l.instance_edge_map.clear()
	l.instance_face_map.clear()
	l.instance_color_overrides.clear()
	l.instance_vertex_color_overrides.clear()


## `layer_id` plus every one of its direct sub-layers (the set TopologyOps.delete_layer would
## cascade-remove) that currently has at least one instance -- the "which masters would this delete
## destroy" question editor_shell asks before deleting a layer, so it can offer the cascade/detach
## choice instead of silently orphaning instances.
static func masters_removed_by_layer_delete(doc: AssetDocument, layer_id: int) -> Array[int]:
	var candidates: Array[int] = [layer_id]
	candidates.append_array(doc.layers.children_of(layer_id))
	var out: Array[int] = []
	for id in candidates:
		if not find_instances(doc, id).is_empty():
			out.append(id)
	return out


static func instances_of_any(doc: AssetDocument, master_root_ids: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for mid in master_root_ids:
		out.append_array(find_instances(doc, mid))
	return out


## Creates a new instance of component master `master_root_id`: a fresh sibling layer directly
## above it (a sub-layer of the same parent if the master is one, else top-level -- same placement
## TopologyOps.duplicate_layer uses), linked and fully synced once. Returns the new instance root id,
## or -1 on refusal (unknown/non-master master, or the master is itself an instance). Default
## `instance_offset` is the master's own current bbox top-left corner +(1,1) -- see
## LayerData.instance_offset's own doc comment for why that's an ABSOLUTE anchor, not a delta.
##
## Naming: if this is the FIRST instance of this master AND the master has any explicit side tag
## set (horizontal `side`, vertical `side_v`, and/or radial `side_r`), the instance gets each
## axis's opposite tag and keeps the master's own name (the icon carries the distinction, no text
## swap). Otherwise, if the master's name carries a lone directional cue
## (left/right/l/r/up/down/top/bottom), the instance is named with the opposite term instead of
## "<name> instance" -- e.g. "eye L" -> "eye R" (legacy behavior for an untagged master,
## unchanged), matching the same "Directional duplicate naming" convention TopologyOps.duplicate_layer
## already uses (CLAUDE.md), so the flagship symmetric-parts use case (two eyes) reads naturally. A
## SECOND instance of the same master falls back to the plain "<name> instance" suffix -- "opposite"
## only makes sense once. Deliberately does NOT also auto-flip (unlike duplicate_layer's own swap) --
## flip is a separate, manually-set instance transform (see set_instance_flip / "Instance
## Offset/Flip…"), not tied to the name/tag swap here.
static func add_instance(doc: AssetDocument, master_root_id: int) -> int:
	var master := doc.layers.get_layer(master_root_id)
	if master == null or not master.component_master or master.instance_root != -1:
		return -1
	var is_first_instance := find_instances(doc, master_root_id).is_empty()
	var new_side := ""
	var new_side_v := ""
	var new_side_r := ""
	var new_name := master.name + " instance"
	if is_first_instance and (master.side != "" or master.side_v != "" or master.side_r != ""):
		new_side = TopologyOps.opposite_side_h(master.side)
		new_side_v = TopologyOps.opposite_side_v(master.side_v)
		new_side_r = TopologyOps.opposite_side_r(master.side_r)
		new_name = master.name
	elif is_first_instance:
		var swapped_name := _opposite_directional_name(master.name)
		if swapped_name != "":
			new_name = swapped_name
	var new_id: int
	if master.parent_id != -1:
		new_id = doc.layers.add_sub_layer(master.parent_id, new_name)
	else:
		new_id = doc.layers.add(new_name)
	if new_id == -1:
		return -1
	doc.layers.reorder(new_id, doc.layers.index_of(master_root_id) + 1)
	var l := doc.layers.get_layer(new_id)
	l.side = new_side
	l.side_v = new_side_v
	l.side_r = new_side_r
	l.instance_of = master_root_id
	l.instance_root = new_id
	l.instance_offset = _default_instance_anchor(doc, _master_layer_ids(doc, master_root_id))
	l.instance_flip_h = false
	l.instance_unlocked = false
	_resync_one_instance(doc, new_id)
	return new_id


## Re-derives every instance's geometry/colors from its master, live -- the public entry point,
## hooked into ToolContext.end_change()/emit_live_change() right alongside
## TopologyOps.resync_borders. Collects the current instance-root set up front (an instance's own
## sub-layers can be minted/removed mid-pass, so iterating doc.layers.order() directly while mutating
## it would be unsafe).
static func resync_instances(doc: AssetDocument) -> void:
	var roots: Array[int] = []
	for id in doc.layers.order():
		var l := doc.layers.get_layer(id)
		if l != null and l.instance_of != -1:
			roots.append(id)
	for root_id in roots:
		_resync_one_instance(doc, root_id)


static func _master_layer_ids(doc: AssetDocument, master_root_id: int) -> Array[int]:
	var out: Array[int] = [master_root_id]
	out.append_array(doc.layers.children_of(master_root_id))
	return out


## Absolute anchor for a freshly created instance: the master's own current bbox top-left corner,
## offset by (1, 1) so a fresh instance sits visible right next to its master by default (mirrors
## ClipboardOps.PASTE_OFFSET) -- see LayerData.instance_offset's own doc comment for why this is an
## ABSOLUTE anchor rather than a delta: once set, it never moves just because the master
## translates, only because the master's own SHAPE changes or the user explicitly moves/nudges the
## instance. Small duplicate of _resync_one_instance's own vertex-gathering loop rather than a
## shared helper -- add_instance runs once, before any id map exists, so there's nothing to prune/
## reuse here, just a bbox.
static func _default_instance_anchor(doc: AssetDocument, master_layer_ids: Array[int]) -> Vector2:
	var vertex_set: Dictionary[int, bool] = {}
	for mid in master_layer_ids:
		for eid in doc.edges.ids_in_layer(mid):
			var e := doc.edges.get_edge(eid)
			vertex_set[e.a] = true
			vertex_set[e.b] = true
		for fid in doc.faces.ids_in_layer(mid):
			var f := doc.faces.get_face(fid)
			for v in f.loop:
				vertex_set[int(v)] = true
	var vertex_ids: Array[int] = []
	for vid in vertex_set:
		vertex_ids.append(int(vid))
	return (_bbox_of(doc, vertex_ids)["min"] as Vector2) + Vector2(1, 1)


static func _resync_one_instance(doc: AssetDocument, instance_root_id: int) -> void:
	var root := doc.layers.get_layer(instance_root_id)
	if root == null or root.instance_of == -1:
		return
	var master_root_id := root.instance_of
	if not doc.layers.has(master_root_id):
		return  # master is gone -- delete/detach should already have unlinked this instance
	var master_layer_ids := _master_layer_ids(doc, master_root_id)
	_sync_layers(doc, root, instance_root_id, master_layer_ids)

	var master_edge_ids: Array[int] = []
	var master_face_ids: Array[int] = []
	for mid in master_layer_ids:
		master_edge_ids.append_array(doc.edges.ids_in_layer(mid))
		master_face_ids.append_array(doc.faces.ids_in_layer(mid))
	var master_vertex_set: Dictionary[int, bool] = {}
	for eid in master_edge_ids:
		var e := doc.edges.get_edge(eid)
		master_vertex_set[e.a] = true
		master_vertex_set[e.b] = true
	for fid in master_face_ids:
		var f := doc.faces.get_face(fid)
		for v in f.loop:
			master_vertex_set[int(v)] = true

	_prune_stale(doc, root, master_vertex_set, master_edge_ids, master_face_ids)

	var master_vertex_ids: Array[int] = []
	for vid in master_vertex_set:
		master_vertex_ids.append(int(vid))
	var bbox := _bbox_of(doc, master_vertex_ids)

	for master_vid in master_vertex_ids:
		var inst_vid := _mint_or_get_vertex(doc, root, master_vid)
		doc.vertices.set_pos(inst_vid, _transform_point(doc.vertices.get_pos(master_vid), bbox, root.instance_flip_h, root.instance_offset))
		if root.instance_vertex_color_overrides.has(master_vid):
			doc.vertices.set_color(inst_vid, root.instance_vertex_color_overrides[master_vid])
		elif doc.vertices.has_color(master_vid):
			doc.vertices.set_color(inst_vid, doc.vertices.get_color(master_vid))
		else:
			doc.vertices.clear_color(inst_vid)

	for master_eid in master_edge_ids:
		var me := doc.edges.get_edge(master_eid)
		var target_layer := int(root.instance_layer_map.get(me.layer, instance_root_id))
		var inst_eid := _mint_or_get_edge(doc, root, master_eid, target_layer)
		var ie := doc.edges.get_edge(inst_eid)
		ie.layer = target_layer
		ie.curve = me.curve
		ie.cp1 = _mirror_offset_x(me.cp1, root.instance_flip_h)
		ie.cp2 = _mirror_offset_x(me.cp2, root.instance_flip_h)
		ie.extra_cp1 = _mirror_offsets_x(me.extra_cp1, root.instance_flip_h)
		ie.extra_cp2 = _mirror_offsets_x(me.extra_cp2, root.instance_flip_h)

	for master_fid in master_face_ids:
		var mf := doc.faces.get_face(master_fid)
		var target_layer := int(root.instance_layer_map.get(mf.layer, instance_root_id))
		var inst_fid := _mint_or_get_face(doc, root, master_fid, target_layer)
		var inst_f := doc.faces.get_face(inst_fid)
		inst_f.layer = target_layer
		var new_loop := PackedInt32Array()
		for v in mf.loop:
			new_loop.append(int(root.instance_vertex_map[int(v)]))
		if root.instance_flip_h:
			new_loop.reverse()
		doc.faces.set_loop(inst_fid, new_loop)
		inst_f.name = mf.name
		inst_f.pattern_recipe = mf.pattern_recipe
		# Stroke is tint-class paint, synced unconditionally like pattern_recipe (no per-instance override
		# exists), so a master layer's outlines reach its instances and a cleared stroke clears there too.
		# TopologyOps.stroke_candidate_faces refuses a face on an instance layer for exactly this reason.
		inst_f.stroke_width = mf.stroke_width
		inst_f.stroke_color = mf.stroke_color
		inst_f.stroke_align = mf.stroke_align
		inst_f.stroke_join = mf.stroke_join
		if mf.gradient != null:
			var g := mf.gradient.clone()
			g.p0 = _transform_point(g.p0, bbox, root.instance_flip_h, root.instance_offset)
			g.p1 = _transform_point(g.p1, bbox, root.instance_flip_h, root.instance_offset)
			doc.faces.set_gradient(inst_fid, g)
		else:
			var color: Color = root.instance_color_overrides[master_fid] if root.instance_color_overrides.has(master_fid) else mf.fill
			doc.faces.set_fill(inst_fid, color)

	# Second pass, AFTER every face is minted/mapped: `border_of` remap needs the full map, but
	# master_face_ids is z-order (a border sits BEHIND its parent, TopologyOps.add_border), so a
	# border's own parent is often minted only after the border itself in the loop above -- doing
	# this remap inline there would read a not-yet-populated map entry on that first tick.
	for master_fid in master_face_ids:
		var mf := doc.faces.get_face(master_fid)
		var inst_f := doc.faces.get_face(int(root.instance_face_map[master_fid]))
		if mf.border_of != -1 and root.instance_face_map.has(mf.border_of):
			inst_f.border_of = int(root.instance_face_map[mf.border_of])
			inst_f.border_width = mf.border_width
		else:
			inst_f.border_of = -1
		# Same remap for a compound part (.claude/docs/COMPOUND_SHAPES.md), so an instance's copy of a
		# multi-outline shape stays one shape instead of splintering into standalone rows.
		if mf.part_of != -1 and root.instance_face_map.has(mf.part_of):
			inst_f.part_of = int(root.instance_face_map[mf.part_of])
		else:
			inst_f.part_of = -1


## Mints/removes cloned sub-layers so `root.instance_layer_map` covers exactly `master_layer_ids`
## (self-healing: also re-mints if a previously-mapped instance layer was deleted by hand).
static func _sync_layers(doc: AssetDocument, root: LayerData, instance_root_id: int, master_layer_ids: Array[int]) -> void:
	var wanted: Dictionary[int, bool] = {}
	for mid in master_layer_ids:
		wanted[mid] = true
		if root.instance_layer_map.has(mid) and doc.layers.has(int(root.instance_layer_map[mid])):
			continue
		var inst_lid: int
		if mid == root.instance_of:
			inst_lid = instance_root_id
		else:
			var master_sub := doc.layers.get_layer(mid)
			inst_lid = doc.layers.add_sub_layer(instance_root_id, master_sub.name if master_sub != null else "")
			if inst_lid == -1:
				continue
		root.instance_layer_map[mid] = inst_lid
		var inst_l := doc.layers.get_layer(inst_lid)
		if inst_l != null:
			inst_l.instance_root = instance_root_id
	for mid in root.instance_layer_map.keys():
		if wanted.has(mid):
			continue
		var inst_lid := int(root.instance_layer_map[mid])
		if doc.layers.has(inst_lid):
			TopologyOps.delete_layer(doc, inst_lid)
		root.instance_layer_map.erase(mid)


## Removes any instance-side vertex/edge/face whose master counterpart no longer exists, pruning the
## matching map entry (and, for faces/vertices, any stale override entry).
static func _prune_stale(doc: AssetDocument, root: LayerData, master_vertex_set: Dictionary, master_edge_ids: Array[int], master_face_ids: Array[int]) -> void:
	var face_set: Dictionary[int, bool] = {}
	for fid in master_face_ids:
		face_set[fid] = true
	for master_fid in root.instance_face_map.keys():
		if face_set.has(master_fid):
			continue
		doc.faces.remove(int(root.instance_face_map[master_fid]))
		root.instance_face_map.erase(master_fid)
		root.instance_color_overrides.erase(master_fid)

	var edge_set: Dictionary[int, bool] = {}
	for eid in master_edge_ids:
		edge_set[eid] = true
	for master_eid in root.instance_edge_map.keys():
		if edge_set.has(master_eid):
			continue
		doc.edges.remove(int(root.instance_edge_map[master_eid]))
		root.instance_edge_map.erase(master_eid)

	for master_vid in root.instance_vertex_map.keys():
		if master_vertex_set.has(master_vid):
			continue
		doc.vertices.remove(int(root.instance_vertex_map[master_vid]))
		root.instance_vertex_map.erase(master_vid)
		root.instance_vertex_color_overrides.erase(master_vid)


static func _mint_or_get_vertex(doc: AssetDocument, root: LayerData, master_vid: int) -> int:
	if root.instance_vertex_map.has(master_vid) and doc.vertices.has(int(root.instance_vertex_map[master_vid])):
		return int(root.instance_vertex_map[master_vid])
	var new_vid := doc.vertices.add(doc.vertices.get_pos(master_vid))
	root.instance_vertex_map[master_vid] = new_vid
	return new_vid


static func _mint_or_get_edge(doc: AssetDocument, root: LayerData, master_eid: int, target_layer: int) -> int:
	if root.instance_edge_map.has(master_eid) and doc.edges.has(int(root.instance_edge_map[master_eid])):
		return int(root.instance_edge_map[master_eid])
	var me := doc.edges.get_edge(master_eid)
	var ia := int(root.instance_vertex_map[me.a])
	var ib := int(root.instance_vertex_map[me.b])
	var new_eid := doc.edges.add(ia, ib, target_layer)
	root.instance_edge_map[master_eid] = new_eid
	return new_eid


static func _mint_or_get_face(doc: AssetDocument, root: LayerData, master_fid: int, target_layer: int) -> int:
	if root.instance_face_map.has(master_fid) and doc.faces.has(int(root.instance_face_map[master_fid])):
		return int(root.instance_face_map[master_fid])
	var mf := doc.faces.get_face(master_fid)
	var new_fid := doc.faces.add(PackedInt32Array(), target_layer, mf.fill)
	root.instance_face_map[master_fid] = new_fid
	return new_fid


## Case-insensitive isolated-directional-word swap backing add_instance's first-instance naming --
## own copy of TopologyOps.opposite_directional_name's regex/logic (small duplicate beats coupling,
## same precedent this file's own _bbox_of already sets), but with a WIDER word set: that one only
## ever handles left/right/l/r, because it also drives duplicate_layer's automatic horizontal flip on
## a match (a vertical up/down/top/bottom swap there would need a different flip axis, out of scope
## for that call site) -- add_instance never auto-flips (see its own doc comment), so widening the
## word set here doesn't touch duplicate_layer's behavior at all. Returns "" if no such word is found.
static func _opposite_directional_name(name: String) -> String:
	var re := RegEx.new()
	re.compile("(?<![a-z])(left|right|l|r|up|down|top|bottom)(?![a-z])")
	var m := re.search(name.to_lower())
	if m == null:
		return ""
	var opposite_of: Dictionary[String, String] = {
		"left": "right", "right": "left", "l": "r", "r": "l",
		"up": "down", "down": "up", "top": "bottom", "bottom": "top",
	}
	var opposite_lower: String = opposite_of[m.get_string(0)]
	var start := m.get_start()
	var end := m.get_end()
	var original := name.substr(start, end - start)
	var opposite := opposite_lower
	if original == original.to_upper():
		opposite = opposite_lower.to_upper()
	elif original == original.capitalize():
		opposite = opposite_lower.capitalize()
	return name.substr(0, start) + opposite + name.substr(end)


static func _mirror_offset_x(v: Vector2, flip_h: bool) -> Vector2:
	return Vector2(-v.x, v.y) if flip_h else v


static func _mirror_offsets_x(arr: Array[Vector2], flip_h: bool) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in arr:
		out.append(_mirror_offset_x(v, flip_h))
	return out


## Axis-aligned min/max over a set of vertex ids -- local duplicate of TopologyOps' own private
## `_bbox` (small duplicate beats reaching into another file's underscore-prefixed internals, same
## precedent this codebase already sets elsewhere, e.g. layers_panel.gd's _Row/_ShapeRow each keeping
## their own copy of `_draw_eye`).
static func _bbox_of(doc: AssetDocument, vertex_ids: Array[int]) -> Dictionary:
	if vertex_ids.is_empty():
		return {"min": Vector2.ZERO, "max": Vector2.ZERO}
	var first := doc.vertices.get_pos(vertex_ids[0])
	var min_v := first
	var max_v := first
	for vid in vertex_ids:
		var p := doc.vertices.get_pos(vid)
		min_v.x = minf(min_v.x, p.x)
		min_v.y = minf(min_v.y, p.y)
		max_v.x = maxf(max_v.x, p.x)
		max_v.y = maxf(max_v.y, p.y)
	return {"min": min_v, "max": max_v}


## `p` (a live master vertex/gradient-point position), reflected about `bbox`'s own horizontal
## midline first when `flip_h`, then re-expressed relative to `bbox`'s own top-left corner --
## `local - bbox.min` is the shape's own TRANSLATION-INVARIANT local coordinate: unchanged if the
## master moves as a rigid whole (bbox.min moves right along with every vertex, so the difference
## cancels), but it DOES change when the master's own SHAPE changes (a reshape shifts vertices
## relative to each other, and/or the bbox itself). `anchor + (local - bbox.min)` is the one
## transform every instance vertex/gradient-point goes through every resync tick -- `anchor`
## (LayerData.instance_offset) only changes when the user explicitly moves/nudges the INSTANCE
## itself (EditTool drag / editor_shell._nudge), never as a side effect of the master translating.
static func _transform_point(p: Vector2, bbox: Dictionary, flip_h: bool, anchor: Vector2) -> Vector2:
	var min_v: Vector2 = bbox["min"]
	var max_v: Vector2 = bbox["max"]
	var local := p
	if flip_h:
		var axis2 := min_v.x + max_v.x
		local = Vector2(axis2 - p.x, p.y)
	return anchor + (local - min_v)
