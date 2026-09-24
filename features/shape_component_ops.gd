class_name ShapeComponentOps
extends RefCounted
## Shape Component/Instance: a reusable single FACE ("Shape Component", FaceData.component_master)
## can have one or more live-linked "Instance" copies -- but ALWAYS on the same layer as the
## master (FaceData.instance_of + FaceData.layer, see .claude/docs/COMPONENTS.md's "Shape
## Components" section). This is the one-shape-scoped sibling of ComponentOps (layer/sub-layer
## trees, any layer in the asset) -- same live-sync idea, dropped down to a single face so the
## whole layer-tree reconciliation tier (_sync_layers, the four id maps, the delete-cascade
## dialog) simply doesn't apply: master and every instance always live in the same LayerData, so
## deleting that layer already takes all of them out together.
##
## Self-healing by construction, same as ComponentOps: every mapped instance vertex/edge/the
## instance face's own loop/fill/gradient/pattern_recipe/vertex-paint are OVERWRITTEN
## unconditionally from the master (or an override field) on every resync tick. A LOCKED
## instance is therefore protected with zero gating code anywhere else in the codebase. The only
## state that must persist across ticks beyond the two id maps is the fill-override pair and the
## vertex-color-override dict, written only via record_fill_override/record_vertex_overrides,
## and only while that instance is unlocked -- re-locking (set_shape_instance_unlocked(false))
## clears both outright.


## True if `seed_id` is eligible to become a shape component: it exists, isn't already one,
## isn't itself part of any instance chain, isn't a Border (a Border's geometry is already
## derived from its own parent, see TopologyOps.resync_borders -- layering shape-instance sync on
## top of that would fight it), isn't a Hole (a shape-instance sync would need its own `_sync_hole`
## twin of `_sync_border` to carry a master's holes onto each instance -- not implemented, see
## .claude/docs/HOLES.md's known gaps), and its owning layer isn't part of a layer-level Component
## INSTANCE tree (ComponentOps.resync_instances already fully overwrites that face's geometry
## every tick from a different master -- a second independent derivation on top would fight it
## too). Being inside a layer-level Component MASTER's tree is fine.
static func can_become_shape_component(doc: AssetDocument, seed_id: int) -> bool:
	var f := doc.faces.get_face(seed_id)
	if f == null or f.component_master or f.instance_of != -1 or f.border_of != -1 or f.hole_of != -1:
		return false
	# A compound shape (.claude/docs/COMPOUND_SHAPES.md): an instance syncs ONE face's loop, so it
	# would silently drop every other outline.
	if TopologyOps.is_compound_member(doc, seed_id):
		return false
	return not ComponentOps.is_instance(doc, f.layer)


## Marks/unmarks `seed_id` as a shape component. Marking refuses (false) unless
## can_become_shape_component; unmarking refuses (false) while any instance of it still exists
## (detach or delete those first).
static func set_shape_component_master(doc: AssetDocument, seed_id: int, value: bool) -> bool:
	var f := doc.faces.get_face(seed_id)
	if f == null:
		return false
	if value:
		if not can_become_shape_component(doc, seed_id):
			return false
		f.component_master = true
		return true
	if not find_shape_instances(doc, seed_id).is_empty():
		return false
	f.component_master = false
	return true


static func is_shape_component(doc: AssetDocument, seed_id: int) -> bool:
	var f := doc.faces.get_face(seed_id)
	return f != null and f.component_master


static func is_shape_instance(doc: AssetDocument, seed_id: int) -> bool:
	var f := doc.faces.get_face(seed_id)
	return f != null and f.instance_of != -1


## Every instance face id currently linked to master face `master_fid`.
static func find_shape_instances(doc: AssetDocument, master_fid: int) -> Array[int]:
	var out: Array[int] = []
	for id in doc.faces.ids():
		var f := doc.faces.get_face(id)
		if f != null and f.instance_of == master_fid:
			out.append(id)
	return out


static func set_shape_instance_offset(doc: AssetDocument, instance_fid: int, offset: Vector2) -> void:
	var f := doc.faces.get_face(instance_fid)
	if f != null and f.instance_of != -1:
		f.instance_offset = offset


static func set_shape_instance_flip(doc: AssetDocument, instance_fid: int, flip_h: bool) -> void:
	var f := doc.faces.get_face(instance_fid)
	if f != null and f.instance_of != -1:
		f.instance_flip_h = flip_h


## `unlocked == false` also clears the fill override and every vertex-color override (re-locking
## discards them outright, snapping back to the master's own colors on the next resync).
static func set_shape_instance_unlocked(doc: AssetDocument, instance_fid: int, unlocked: bool) -> void:
	var f := doc.faces.get_face(instance_fid)
	if f == null or f.instance_of == -1:
		return
	f.instance_unlocked = unlocked
	if not unlocked:
		f.instance_fill_override = false
		f.instance_vertex_color_overrides.clear()
		var border_id := TopologyOps.find_border(doc, instance_fid)
		if border_id != -1:
			doc.faces.get_face(border_id).instance_fill_override = false  # the Border's own override snaps back too


## `vertex_id` -> `{"instance_face_id": int, "master_vertex_id": int}` if it's a mapped vertex of
## some shape instance, else `{}`. Linear scan, same idiom as ComponentOps.owning_instance_vertex
## -- a vertex can be shared by several faces' loops, so there's no faster lookup than a scan.
static func owning_instance_vertex(doc: AssetDocument, vertex_id: int) -> Dictionary:
	for id in doc.faces.ids():
		var f := doc.faces.get_face(id)
		if f == null or f.instance_of == -1:
			continue
		for master_vid in f.instance_vertex_map:
			if int(f.instance_vertex_map[master_vid]) == vertex_id:
				return {"instance_face_id": id, "master_vertex_id": int(master_vid)}
	return {}


## True when `vertex_id` belongs to the Border of a shape INSTANCE. Such a Border is derived twice
## over -- `_sync_border` owns whether it exists at all, and TopologyOps.resync_borders re-derives
## every one of its vertices from the instance's own (itself derived) face on every tick -- so a
## Vertex/Edge/Curve grab on it reverts exactly like a grab on the instance face does, and is
## rejected the same way (EditTool._reject_instance_handle / CanvasView._draw_vertices). Its
## vertices are minted fresh by TopologyOps.add_border and never enter `instance_vertex_map`, which
## is why `owning_instance_vertex` alone doesn't catch them.
static func is_instance_border_vertex(doc: AssetDocument, vertex_id: int) -> bool:
	for fid in doc.faces.using_vertex(vertex_id):
		var f := doc.faces.get_face(fid)
		if f != null and f.border_of != -1 and is_shape_instance(doc, f.border_of):
			return true
	return false


## Every vertex no one may hand-edit because it is DERIVED -- the union of what
## ComponentOps.owning_instance_vertex, owning_instance_vertex and is_instance_border_vertex each
## answer for one vertex, built in a single pass over the layers and faces instead.
##
## Exists because the per-vertex predicates are each a linear scan, and CanvasView._draw_vertices
## needs the answer for EVERY vertex on EVERY frame: is_instance_border_vertex alone walks
## faces.using_vertex (itself O(faces x loop)) per vertex, which made a redraw O(vertices x faces x
## loop) and cost ~8.75ms/frame on a 251-vertex asset -- the single biggest per-frame cost in the
## editor. Callers resolving ONE vertex (EditTool's click/hover rejection) should keep using the
## per-vertex predicates; only a whole-document sweep should build this.
static func instance_locked_vertices(doc: AssetDocument) -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for lid in doc.layers.order():
		var l := doc.layers.get_layer(lid)
		if l == null or l.instance_of == -1:
			continue
		for master_vid in l.instance_vertex_map:
			out[int(l.instance_vertex_map[master_vid])] = true
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		if f.instance_of != -1:
			for master_vid in f.instance_vertex_map:
				out[int(f.instance_vertex_map[master_vid])] = true
		# A shape instance's own Border is derived twice over and its vertices never enter
		# instance_vertex_map (add_border mints them fresh), so they're collected off its loop --
		# the batch equivalent of is_instance_border_vertex's using_vertex walk.
		if f.border_of != -1 and is_shape_instance(doc, f.border_of):
			for vid in f.loop:
				out[int(vid)] = true
	return out


## Records a flat-fill override for whichever of `face_ids` are themselves an unlocked instance
## face AND whose master face is flat-filled (gradient == null) -- mirrors
## ComponentOps.record_overrides' own eligibility. No indirection needed (unlike the layer
## version): the override always targets the face itself, since a shape instance IS the mapped
## target, not a root holding overrides for many faces.
static func record_fill_override(doc: AssetDocument, face_ids: Array[int], color: Color) -> void:
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var master_fid := -1
		if f.instance_of != -1:
			if not f.instance_unlocked:
				continue
			master_fid = f.instance_of
		else:
			master_fid = _instance_border_master(doc, f)  # an unlocked instance's Border overrides too (it checks the parent's own unlock flag)
		if master_fid == -1:
			continue
		var master := doc.faces.get_face(master_fid)
		if master == null or master.gradient != null:
			continue
		f.instance_fill_override = true
		f.instance_fill_override_color = color


## The MASTER-side face `f`'s own fill should be resolved against when `f` is the Border of an
## unlocked shape instance -- i.e. the master instance's own Border -- else -1. This is what makes
## the instance-Border override reuse `instance_fill_override`/`_color` on the Border face itself
## even though a Border is never an instance in its own right (`instance_of` stays -1 on it): the
## color axis is the one thing an unlocked instance may diverge on, Border included, exactly like
## the instance's own face (see .claude/docs/COMPONENTS.md's "Shape Components").
static func _instance_border_master(doc: AssetDocument, f: FaceData) -> int:
	if f.border_of == -1:
		return -1
	var parent := doc.faces.get_face(f.border_of)
	if parent == null or parent.instance_of == -1 or not parent.instance_unlocked:
		return -1
	return TopologyOps.find_border(doc, parent.instance_of)


## Records a vertex-paint override for whichever of `vertex_ids` resolve to an unlocked shape
## instance's mapped vertex.
static func record_vertex_overrides(doc: AssetDocument, vertex_ids: Array[int], color: Color) -> void:
	for vid in vertex_ids:
		var info := owning_instance_vertex(doc, vid)
		if info.is_empty():
			continue
		var f := doc.faces.get_face(int(info["instance_face_id"]))
		if f == null or not f.instance_unlocked:
			continue
		f.instance_vertex_color_overrides[int(info["master_vertex_id"])] = color


## Every instance face id whose OWN vertex set (`instance_vertex_map.values()`) shares AT LEAST ONE
## member with `vertex_ids` -- a whole-instance selection matches (one id back), same as a PARTIAL
## one or a MIXED one that also includes ordinary/master vertices. Used by EditTool's drag and
## editor_shell's WASD nudge to redirect each matched instance's share of the gesture's delta into
## its own `instance_offset` instead of raw VertexStore writes, which the next resync would
## otherwise just revert -- see .claude/docs/COMPONENTS.md "Moving an instance".
static func instances_intersecting_vertex_set(doc: AssetDocument, vertex_ids: Array[int]) -> Array[int]:
	if vertex_ids.is_empty():
		return []
	var vset: Dictionary[int, bool] = {}
	for v in vertex_ids:
		vset[int(v)] = true
	var out: Array[int] = []
	for id in doc.faces.ids():
		var f := doc.faces.get_face(id)
		if f == null or f.instance_of == -1:
			continue
		for master_vid in f.instance_vertex_map:
			if vset.has(int(f.instance_vertex_map[master_vid])):
				out.append(id)
				break
	return out


## Erases a vertex-paint override (if any) for whichever of `vertex_ids` resolve to an unlocked
## shape instance's mapped vertex.
static func clear_vertex_overrides(doc: AssetDocument, vertex_ids: Array[int]) -> void:
	for vid in vertex_ids:
		var info := owning_instance_vertex(doc, vid)
		if info.is_empty():
			continue
		var f := doc.faces.get_face(int(info["instance_face_id"]))
		if f == null or not f.instance_unlocked:
			continue
		f.instance_vertex_color_overrides.erase(int(info["master_vertex_id"]))


## Unlinks `instance_fid` from its master: clears every instance_* field back to defaults. No
## geometry/color copying needed -- resync already writes real, resolved values into the
## instance's own FaceData/VertexStore entries every tick (never references), so "freeze as plain
## data" is already true the instant the link is cleared.
static func detach_shape_instance(doc: AssetDocument, instance_fid: int) -> void:
	var f := doc.faces.get_face(instance_fid)
	if f == null or f.instance_of == -1:
		return
	f.instance_of = -1
	f.instance_offset = Vector2.ZERO
	f.instance_flip_h = false
	f.instance_unlocked = false
	f.instance_vertex_map.clear()
	f.instance_edge_map.clear()
	f.instance_fill_override = false
	f.instance_vertex_color_overrides.clear()
	var border_id := TopologyOps.find_border(doc, instance_fid)
	if border_id != -1:
		doc.faces.get_face(border_id).instance_fill_override = false  # its current fill is already frozen in place


## Creates a new instance of shape component `master_fid`: a fresh face ALWAYS on the master's
## own layer (the whole point of this feature -- no target parameter exists), linked and fully
## synced once. Returns the new instance face id, or -1 on refusal (unknown/non-master master, or
## the master is itself an instance).
##
## Naming: same "Directional duplicate naming" convention as ComponentOps.add_instance -- if this
## is the FIRST instance of this master AND the master has any explicit side tag set, the
## instance gets each axis's opposite tag and keeps the master's own name; otherwise, if the
## master's name carries a lone left/right cue, the instance is named with the opposite term
## instead of "<name> instance" (TopologyOps.opposite_directional_name directly -- no need for a
## wider word set here, since nothing at shape scope drives an auto-flip off it the way
## duplicate_layer's own vertical pairing does). A SECOND instance falls back to the plain
## "<name> instance" suffix, same as an untagged master would from the first instance onward.
static func add_shape_instance(doc: AssetDocument, master_fid: int) -> int:
	var master := doc.faces.get_face(master_fid)
	if master == null or not master.component_master or master.instance_of != -1:
		return -1
	var is_first_instance := find_shape_instances(doc, master_fid).is_empty()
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
		var swapped_name := TopologyOps.opposite_directional_name(master.name)
		if swapped_name != "":
			new_name = swapped_name
	var new_id := doc.faces.add(PackedInt32Array(), master.layer, master.fill)
	var f := doc.faces.get_face(new_id)
	f.name = new_name
	f.side = new_side
	f.side_v = new_side_v
	f.side_r = new_side_r
	f.instance_of = master_fid
	f.instance_offset = _default_instance_anchor(doc, master)
	f.instance_flip_h = false
	f.instance_unlocked = false
	_resync_one_shape_instance(doc, new_id)
	return new_id


## Re-derives every shape instance's geometry/colors from its master, live -- the public entry
## point, hooked into ToolContext.end_change()/emit_live_change() BEFORE TopologyOps
## .resync_borders (see that function's own doc comment for why the order matters). Collects the
## current instance face set up front since minting/pruning mutates VertexStore/EdgeStore, not
## the face list itself, but the same "don't iterate while mutating" caution applies.
static func resync_shape_instances(doc: AssetDocument) -> void:
	var instance_ids: Array[int] = []
	for id in doc.faces.ids():
		var f := doc.faces.get_face(id)
		if f != null and f.instance_of != -1:
			instance_ids.append(id)
	for fid in instance_ids:
		_resync_one_shape_instance(doc, fid)


static func _resync_one_shape_instance(doc: AssetDocument, instance_fid: int) -> void:
	var inst := doc.faces.get_face(instance_fid)
	if inst == null or inst.instance_of == -1:
		return
	var master := doc.faces.get_face(inst.instance_of)
	if master == null:
		return  # master is gone -- self-healing: leave the instance frozen as plain data, same idiom TopologyOps.resync_borders uses for a parent-less border

	var master_vertex_ids: Array[int] = []
	for v in master.loop:
		master_vertex_ids.append(int(v))
	var master_edge_ids := TopologyOps.boundary_edge_ids(doc, inst.instance_of)

	_prune_stale(doc, inst, master_vertex_ids, master_edge_ids)

	var bbox := _bbox_of(doc, master_vertex_ids)
	for master_vid in master_vertex_ids:
		var inst_vid := _mint_or_get_vertex(doc, inst, master_vid)
		doc.vertices.set_pos(inst_vid, _transform_point(doc.vertices.get_pos(master_vid), bbox, inst.instance_flip_h, inst.instance_offset))
		if inst.instance_vertex_color_overrides.has(master_vid):
			doc.vertices.set_color(inst_vid, inst.instance_vertex_color_overrides[master_vid])
		elif doc.vertices.has_color(master_vid):
			doc.vertices.set_color(inst_vid, doc.vertices.get_color(master_vid))
		else:
			doc.vertices.clear_color(inst_vid)

	for master_eid in master_edge_ids:
		var me := doc.edges.get_edge(master_eid)
		var inst_eid := _mint_or_get_edge(doc, inst, master_eid, inst.layer)
		var ie := doc.edges.get_edge(inst_eid)
		ie.layer = inst.layer
		ie.curve = me.curve
		ie.cp1 = _mirror_offset_x(me.cp1, inst.instance_flip_h)
		ie.cp2 = _mirror_offset_x(me.cp2, inst.instance_flip_h)
		ie.extra_cp1 = _mirror_offsets_x(me.extra_cp1, inst.instance_flip_h)
		ie.extra_cp2 = _mirror_offsets_x(me.extra_cp2, inst.instance_flip_h)

	var new_loop := PackedInt32Array()
	for v in master.loop:
		new_loop.append(int(inst.instance_vertex_map[int(v)]))
	if inst.instance_flip_h:
		new_loop.reverse()
	doc.faces.set_loop(instance_fid, new_loop)
	inst.pattern_recipe = master.pattern_recipe
	# Stroke is tint-class state, synced unconditionally like pattern_recipe -- no per-instance
	# override exists (unlike fill's instance_fill_override), so a stroke set directly on an
	# instance would just be overwritten here on the next tick; TopologyOps.stroke_candidate_faces
	# refuses an instance up front for exactly that reason. See .claude/docs/STROKES.md.
	inst.stroke_width = master.stroke_width
	inst.stroke_color = master.stroke_color
	inst.stroke_align = master.stroke_align
	inst.stroke_join = master.stroke_join
	if master.gradient != null:
		var g := master.gradient.clone()
		g.p0 = _transform_point(g.p0, bbox, inst.instance_flip_h, inst.instance_offset)
		g.p1 = _transform_point(g.p1, bbox, inst.instance_flip_h, inst.instance_offset)
		doc.faces.set_gradient(instance_fid, g)
	else:
		var color: Color = inst.instance_fill_override_color if inst.instance_fill_override else master.fill
		doc.faces.set_fill(instance_fid, color)
	_sync_border(doc, instance_fid, inst, bbox)


## Mirrors the master's Border onto the instance -- mints one (TopologyOps.add_border, derived from
## the instance's OWN loop, already rebuilt just above) when the master has a Border and the
## instance doesn't, deletes the instance's own when the master's is gone, and leaves both alone
## when they already agree. Presence is the master's call, exactly like every other synced
## attribute here: a Border is a derived face, not the identity-bearing row, so it carries no
## independent override and the Layers panel withholds Add/Remove Border on an instance entirely
## (see LayersPanel._on_shape_context) rather than letting a click get undone on the next tick.
##
## The border's own DERIVED geometry is left to TopologyOps.resync_borders, which runs right after
## this pass and re-derives it from the instance's freshly-transformed parent face for free. What
## does get copied here is tint (fill/gradient/pattern_recipe) plus the master border's HAND EDITS
## -- its per-vertex `border_offsets` and its hand-bent edge curves (`EdgeData.border_authored`,
## see .claude/docs/BORDER_SHAPES.md) -- since an instance's Border is readonly geometry, so those
## can only ever come from the master. The master border's gradient endpoints go through the master
## SHAPE's bbox transform, same as the face's own -- `_transform_point` is affine, so it maps any
## point in the master's space, not just points inside that bbox.
static func _sync_border(doc: AssetDocument, instance_fid: int, inst: FaceData,
		bbox: Dictionary) -> void:
	var master_border := TopologyOps.find_border(doc, inst.instance_of)
	var inst_border := TopologyOps.find_border(doc, instance_fid)
	if master_border == -1:
		if inst_border != -1:
			TopologyOps.delete_shape(doc, inst_border)
		return
	if inst_border == -1:
		inst_border = TopologyOps.add_border(doc, instance_fid)
		if inst_border == -1:
			return
		# Mint-time only: match whatever the instance's own row eye is already set to, the state
		# TopologyOps.set_shape_hidden's cascade would have left. Never synced after that -- the
		# Border's own eye stays independently toggleable, same as any other shape row's.
		TopologyOps.set_shape_hidden(doc, inst_border, inst.hidden)
	var mb := doc.faces.get_face(master_border)
	var ib := doc.faces.get_face(inst_border)
	ib.name = mb.name
	ib.border_width = mb.border_width
	ib.pattern_recipe = mb.pattern_recipe
	if mb.gradient != null:
		var g := mb.gradient.clone()
		g.p0 = _transform_point(g.p0, bbox, inst.instance_flip_h, inst.instance_offset)
		g.p1 = _transform_point(g.p1, bbox, inst.instance_flip_h, inst.instance_offset)
		doc.faces.set_gradient(inst_border, g)
	elif ib.instance_fill_override and inst.instance_unlocked:
		doc.faces.set_fill(inst_border, ib.instance_fill_override_color)
	else:
		doc.faces.set_fill(inst_border, mb.fill)
	_sync_border_edits(doc, mb, ib, inst.instance_flip_h)


## Copies the master Border's hand edits onto the instance's Border. Both borders were built by
## TopologyOps.add_border straight off their own parent's loop, in order, so border index i tracks
## parent-loop index i on each side; the instance's parent loop is the master's REVERSED when
## flipped (see `_resync_one_shape_instance`), which is the whole content of `m` below. Vertex
## offsets X-negate under flip (same rule as a curve control offset); an edge's curve additionally
## swaps cp1/cp2 whenever the two edges disagree on which endpoint they store first, exactly as
## TopologyOps._copy_border_edge_curve handles that same disagreement.
##
## `ib.border_derived` is cleared unconditionally: that dict is the reference resync_borders diffs
## against to spot a HAND edit, and an instance Border must never record one of its own (its handles
## aren't even shown). Clearing it makes the next pass a pure reseed, so the offsets written here
## are the only ones it ever applies.
static func _sync_border_edits(doc: AssetDocument, mb: FaceData, ib: FaceData, flip_h: bool) -> void:
	ib.border_derived.clear()
	ib.border_offsets.clear()
	var n := ib.loop.size()
	if mb.loop.size() != n:
		return
	for i in n:
		var j := (n - 1 - i) if flip_h else i
		var master_vid := int(mb.loop[j])
		if mb.border_offsets.has(master_vid):
			ib.border_offsets[int(ib.loop[i])] = _mirror_offset_x(mb.border_offsets[master_vid], flip_h)
	for i in n:
		var ia := int(ib.loop[i])
		var ib_end := int(ib.loop[(i + 1) % n])
		var ma := int(mb.loop[(n - 1 - i) if flip_h else i])
		var mb_end := int(mb.loop[(n - 1 - (i + 1) % n) if flip_h else (i + 1) % n])
		var inst_eid := doc.edges.find_between(ia, ib_end)
		var master_eid := doc.edges.find_between(ma, mb_end)
		if inst_eid == -1 or master_eid == -1:
			continue
		var me := doc.edges.get_edge(master_eid)
		var ie := doc.edges.get_edge(inst_eid)
		ie.border_authored = me.border_authored
		if not me.border_authored:
			continue  # not hand-bent: TopologyOps._copy_border_edge_curve derives it from the instance's own parent edge instead
		ie.curve = me.curve
		var swap := (me.a != ma) != (ie.a != ia)
		var src1: Vector2 = me.cp2 if swap else me.cp1
		var src2: Vector2 = me.cp1 if swap else me.cp2
		var xs1: Array[Vector2] = me.extra_cp2 if swap else me.extra_cp1
		var xs2: Array[Vector2] = me.extra_cp1 if swap else me.extra_cp2
		ie.cp1 = _mirror_offset_x(src1, flip_h)
		ie.cp2 = _mirror_offset_x(src2, flip_h)
		ie.extra_cp1 = _mirror_offsets_x(xs1, flip_h)
		ie.extra_cp2 = _mirror_offsets_x(xs2, flip_h)


## Removes any instance-owned vertex/edge whose master counterpart no longer exists, pruning the
## matching map entry (and, for vertices, any stale vertex-color-override entry).
static func _prune_stale(doc: AssetDocument, inst: FaceData, master_vertex_ids: Array[int], master_edge_ids: Array[int]) -> void:
	var vertex_set: Dictionary[int, bool] = {}
	for vid in master_vertex_ids:
		vertex_set[vid] = true
	for master_vid in inst.instance_vertex_map.keys():
		if vertex_set.has(master_vid):
			continue
		doc.vertices.remove(int(inst.instance_vertex_map[master_vid]))
		inst.instance_vertex_map.erase(master_vid)
		inst.instance_vertex_color_overrides.erase(master_vid)

	var edge_set: Dictionary[int, bool] = {}
	for eid in master_edge_ids:
		edge_set[eid] = true
	for master_eid in inst.instance_edge_map.keys():
		if edge_set.has(master_eid):
			continue
		doc.edges.remove(int(inst.instance_edge_map[master_eid]))
		inst.instance_edge_map.erase(master_eid)


static func _mint_or_get_vertex(doc: AssetDocument, inst: FaceData, master_vid: int) -> int:
	if inst.instance_vertex_map.has(master_vid) and doc.vertices.has(int(inst.instance_vertex_map[master_vid])):
		return int(inst.instance_vertex_map[master_vid])
	var new_vid := doc.vertices.add(doc.vertices.get_pos(master_vid))
	inst.instance_vertex_map[master_vid] = new_vid
	return new_vid


static func _mint_or_get_edge(doc: AssetDocument, inst: FaceData, master_eid: int, target_layer: int) -> int:
	if inst.instance_edge_map.has(master_eid) and doc.edges.has(int(inst.instance_edge_map[master_eid])):
		return int(inst.instance_edge_map[master_eid])
	var me := doc.edges.get_edge(master_eid)
	var ia := int(inst.instance_vertex_map[me.a])
	var ib := int(inst.instance_vertex_map[me.b])
	var new_eid := doc.edges.add(ia, ib, target_layer)
	inst.instance_edge_map[master_eid] = new_eid
	return new_eid


static func _mirror_offset_x(v: Vector2, flip_h: bool) -> Vector2:
	return Vector2(-v.x, v.y) if flip_h else v


static func _mirror_offsets_x(arr: Array[Vector2], flip_h: bool) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in arr:
		out.append(_mirror_offset_x(v, flip_h))
	return out


## Axis-aligned min/max over a set of vertex ids -- local duplicate of ComponentOps' own
## _bbox_of/TopologyOps' private _bbox (small duplicate beats reaching into another file's
## underscore-prefixed internals, same precedent ComponentOps._bbox_of itself already set).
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
## cancels), but it DOES change when the master's own SHAPE changes. `anchor + (local - bbox.min)`
## is the one transform every instance vertex/gradient-point goes through every resync tick --
## `anchor` (FaceData.instance_offset) only changes when the user explicitly moves/nudges the
## INSTANCE itself, never as a side effect of the master translating.
static func _transform_point(p: Vector2, bbox: Dictionary, flip_h: bool, anchor: Vector2) -> Vector2:
	var min_v: Vector2 = bbox["min"]
	var out := p
	if flip_h:
		var max_v: Vector2 = bbox["max"]
		var axis2 := min_v.x + max_v.x
		out = Vector2(axis2 - p.x, p.y)
	return anchor + (out - min_v)


## Absolute anchor for a freshly created instance: the master's own current bbox top-left corner,
## offset by (1, 1) so a fresh instance sits visible right next to its master by default (mirrors
## ClipboardOps.PASTE_OFFSET) -- see FaceData.instance_offset's own doc comment for why this is an
## ABSOLUTE anchor rather than a delta.
static func _default_instance_anchor(doc: AssetDocument, master: FaceData) -> Vector2:
	var vertex_ids: Array[int] = []
	for v in master.loop:
		vertex_ids.append(int(v))
	return (_bbox_of(doc, vertex_ids)["min"] as Vector2) + Vector2(1, 1)
