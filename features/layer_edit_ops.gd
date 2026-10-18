class_name LayerEditOps
extends RefCounted
## Layer-level edits over a document: duplicate a layer, merge one down, move shapes / Lines / layers between layers,
## rename a shape and wrap members in a group. Pure statics. .claude/docs/LAYERS_PANEL.md, .claude/docs/NAME_UNIQUENESS.md

## Maps `seed_id` (a `TopologyQueries.shape_component`-shaped `comp`'s own face seed) to its duplicate
## inside `new_ids` -- the `{"vertices","edges","faces"}` Dictionary `ClipboardOps.paste_selection`
## returns. Relies on `comp`/`new_ids` sharing the same index order (paste_selection rebuilds each
## array in exactly the order `ClipboardOps._build_blob` read it from `comp`), so `seed_id`'s
## position in `comp`'s list is `new_ids`' list's position for its copy. Returns -1 if `seed_id`
## isn't found.
static func mapped_new_seed(seed_id: int, comp: Dictionary, new_ids: Dictionary) -> int:
	var src_ids: Array = comp.get("faces", [])
	var idx := src_ids.find(seed_id)
	if idx == -1:
		return -1
	var dst_ids: Array = new_ids.get("faces", [])
	if idx >= dst_ids.size():
		return -1
	return int(dst_ids[idx])


## Duplicates `layer_id` into a new layer directly above it: clones every vertex used by that
## layer's edges/faces (so the copy is fully independent, not sharing points with the original),
## then clones the edges/faces onto the new layer. Returns the new layer id, or -1 if `layer_id`
## doesn't exist. If `layer_id` is itself a sub-layer, the copy is a sub-layer of the same parent
## (never promoted to top-level) -- does NOT duplicate a top-level layer's own sub-layers, only its
## direct shapes, same as before. See "Directional duplicate naming" (CLAUDE.md): if the source
## layer has any explicit side tag set (horizontal `side`, vertical `side_v`, and/or radial
## `side_r`), the copy gets each axis's opposite tag and keeps the same name (the icon carries the
## distinction, no text swap); otherwise, if the name itself carries a lone left/right cue, the
## copy is named with the opposite term instead (legacy behavior for untagged layers, unchanged).
## The duplicated geometry is then flipped in place (`TransformOps.flip_shape`, about its own bounding-box
## center) on whichever axes actually swapped -- horizontally when `side` was left/right, and
## independently vertically when `side_v` was top/bottom (both can fire for a shape tagged on both
## axes, e.g. "top-left" duplicates into a diagonally-mirrored "bottom-right"); `side_r`
## (inner/outer) and "center" swap their tag but never flip -- no mirror axis makes sense for them.
static func duplicate_layer(doc: AssetDocument, layer_id: int) -> int:
	if not doc.layers.has(layer_id):
		return -1
	var src := doc.layers.get_layer(layer_id)
	var new_side := ""
	var new_side_v := ""
	var new_side_r := ""
	var new_name := src.name
	var flip_h := false
	var flip_v := false
	if src.side != "" or src.side_v != "" or src.side_r != "":
		new_side = ShapeNaming.opposite_side_h(src.side)
		new_side_v = ShapeNaming.opposite_side_v(src.side_v)
		new_side_r = ShapeNaming.opposite_side_r(src.side_r)
		flip_h = src.side == "left" or src.side == "right"
		flip_v = src.side_v == "top" or src.side_v == "bottom"
	else:
		var swapped_name := ShapeNaming.opposite_directional_name(src.name)
		new_name = swapped_name if swapped_name != "" else src.name + " copy"
		flip_h = swapped_name != ""
	# Fixes the "duplicate a plain (untagged) layer twice" collision -- e.g. "X copy" -> "X copy_2"
	# on a 2nd duplicate. A no-op for the tagged branch above in the common case, since the NEW
	# layer's own (opposite) tag tuple differs from any sibling sharing src's original tuple.
	new_name = ShapeNaming.dedupe_layer_sibling_name(doc, src.parent_id, -1, new_name, new_side, new_side_v, new_side_r)
	var new_id := doc.layers.add_sub_layer(src.parent_id, new_name) if src.parent_id != -1 \
		else doc.layers.add(new_name)
	doc.layers.reorder(new_id, doc.layers.index_of(layer_id) + 1)
	var nl := doc.layers.get_layer(new_id)
	nl.visible = src.visible
	nl.opacity = src.opacity
	nl.side = new_side
	nl.side_v = new_side_v
	nl.side_r = new_side_r
	nl.outline = src.outline.duplicate()
	var vmap: Dictionary[int, int] = {}
	var new_edge_ids: Array[int] = []
	var new_face_ids: Array[int] = []
	for eid in doc.edges.ids_in_layer(layer_id):
		var e := doc.edges.get_edge(eid)
		var na := _dup_vertex(doc, vmap, e.a)
		var nb := _dup_vertex(doc, vmap, e.b)
		var neid := doc.edges.add(na, nb, new_id)
		var ne := doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1
		ne.cp2 = e.cp2
		ne.extra_cp1 = e.extra_cp1.duplicate()
		ne.extra_cp2 = e.extra_cp2.duplicate()
		ne.name = e.name
		new_edge_ids.append(neid)
	var fmap: Dictionary[int, int] = {}
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		var new_loop := PackedInt32Array()
		for v in f.loop:
			new_loop.append(_dup_vertex(doc, vmap, int(v)))
		var nfid := doc.faces.add(new_loop, new_id, f.fill)
		if f.has_holes():
			var new_holes: Array[PackedInt32Array] = []
			for ring in f.holes:
				var new_ring := PackedInt32Array()
				for v in ring:
					new_ring.append(_dup_vertex(doc, vmap, int(v)))
				new_holes.append(new_ring)
			doc.faces.set_holes(nfid, new_holes)
		if f.gradient != null:
			doc.faces.set_gradient(nfid, f.gradient.clone())
		if f.outline_width > 0.0:
			doc.faces.set_outline(nfid, f.outline_width, f.outline_color, f.outline_align, f.outline_join)
		doc.faces.get_face(nfid).name = f.name
		doc.faces.get_face(nfid).side = f.side
		doc.faces.get_face(nfid).side_v = f.side_v
		doc.faces.get_face(nfid).side_r = f.side_r
		# A Layer Outline primary stays the copy's own outline -- the copy got the recipe above too, and
		# its parts' part_of is remapped below.
		doc.faces.get_face(nfid).layer_outline = f.layer_outline
		doc.faces.get_face(nfid).layer_outline_ring = f.layer_outline_ring
		doc.faces.get_face(nfid).layer_outline_excluded = f.layer_outline_excluded
		fmap[fid] = nfid
		new_face_ids.append(nfid)
	# A part's `part_of` must repoint at its own primary's copy, or the copy's parts would join the ORIGINAL shape.
	for fid in fmap:
		var f := doc.faces.get_face(int(fid))
		if f.part_of != -1 and fmap.has(f.part_of):
			doc.faces.get_face(int(fmap[fid])).part_of = int(fmap[f.part_of])
	if flip_h:
		TransformOps.flip_shape(doc, {"vertices": vmap.values(), "edges": new_edge_ids, "faces": new_face_ids}, TransformOps.FlipDir.HORIZONTAL)
	if flip_v:
		TransformOps.flip_shape(doc, {"vertices": vmap.values(), "edges": new_edge_ids, "faces": new_face_ids}, TransformOps.FlipDir.VERTICAL)
	return new_id


## Vertex clone helper for `duplicate_layer`: returns `vid`'s clone in `map`, creating one (at the
## same position + `offset`) on first use so shared vertices among the duplicated set stay shared
## in the copy too.
static func _dup_vertex(doc: AssetDocument, map: Dictionary, vid: int, offset: Vector2i = Vector2i.ZERO) -> int:
	if map.has(vid):
		return int(map[vid])
	var nv := doc.vertices.add(doc.vertices.get_pos(vid) + Vector2(offset))
	map[vid] = nv
	return nv


## Reassigns every edge/face in `layer_id` to the layer immediately below it, then removes the
## now-empty source layer (plain remove, not TopologyDelete.delete_layer — the entities already moved out).
## Returns false (no-op) if `layer_id` is already bottom-most or unknown.
static func merge_layer_down(doc: AssetDocument, layer_id: int) -> bool:
	var order := doc.layers.order()
	var idx := order.find(layer_id)
	if idx <= 0:
		return false
	var target := order[idx - 1]
	for eid in doc.edges.ids_in_layer(layer_id):
		doc.edges.set_layer(eid, target)
	var moved_faces := doc.faces.ids_in_layer(layer_id)  # snapshot -- ids_in_layer(layer_id) reads empty once reassigned below
	for fid in moved_faces:
		doc.faces.set_layer(fid, target)
	for fid in moved_faces:
		_clear_layer_outline(doc, fid)
		ShapeNaming.dedupe_shape_name_after_layer_change(doc, fid, target)
	doc.layers.remove(layer_id)
	return true


## Reassigns the selection's edges/faces to `target_layer`. Vertices are layer-agnostic and skipped.
## A selected face carries its own boundary edges along even when they aren't themselves selected
## (Face mode selects faces only) -- a face stranded on a different layer from its own outline is a
## broken state, not a lesser move: the art follows the FACE's layer while every pick/selection path
## used to answer per-primitive, so hiding that layer left an invisible shape that was still fully
## clickable through its left-behind edges (a real bug; `ShapeVisibility.edge_visible` now refuses those
## edges too, but the two halves belong together in the first place).
static func move_selection_to_layer(doc: AssetDocument, selection: SelectionModel, target_layer: int) -> void:
	if not doc.layers.has(target_layer):
		return
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		doc.edges.set_layer(eid, target_layer)
	# A compound shape (.claude/docs/COMPOUND_SHAPES.md) moves as one -- a single selected outline
	# carries every sibling along, so no part is ever stranded on a different layer from its primary.
	var face_ids: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for sel_fid in selection.of_kind(SelectionModel.Kind.FACE):
		for member in CompoundOps.compound_faces(doc, sel_fid):
			if not seen.has(member):
				seen[member] = true
				face_ids.append(member)
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		if f != null and f.layer != target_layer:
			_clear_layer_outline(doc, fid)
		doc.faces.set_layer(fid, target_layer)
		for eid in TopologyQueries.boundary_edge_ids(doc, fid):
			doc.edges.set_layer(eid, target_layer)
		ShapeNaming.dedupe_shape_name_after_layer_change(doc, fid, target_layer)


## Renames a Layers-panel shape row -- stored on the seed face.
static func set_shape_name(doc: AssetDocument, seed_id: int, new_name: String) -> void:
	doc.faces.set_name(seed_id, new_name)


## Moves a Layers-panel shape row (see TopologyQueries.shape_component) to a different layer -- the drag-a-shape-row-
## onto-a-different-layer-row counterpart to move_selection_to_layer, scoped to one shape unit instead
## of the raw canvas selection; also how create_group reassigns members onto a "Group"
## sub-layer (see CLAUDE.md "Groups are sub-layers").
## No-op (false) if seed_id doesn't resolve to a shape or it's already on target_layer.
static func move_shape_to_layer(doc: AssetDocument, seed_id: int, target_layer: int) -> bool:
	var f := doc.faces.get_face(seed_id)
	if f == null or f.layer == target_layer:
		return false
	var comp := TopologyQueries.shape_component(doc, seed_id)
	for fid in comp["faces"]:
		doc.faces.set_layer(int(fid), target_layer)
	for eid in comp["edges"]:
		doc.edges.set_layer(int(eid), target_layer)
	for fid in comp["faces"]:
		_clear_layer_outline(doc, int(fid))
		ShapeNaming.dedupe_shape_name_after_layer_change(doc, int(fid), target_layer)
	return true


## A Layer Outline primary that lands on a DIFFERENT layer no longer outlines anything there, so it
## becomes a plain shape -- otherwise the target layer's "Update Outline" would silently delete it.
## Callers invoke this only for a face whose layer actually changed. See .claude/docs/LAYER_OUTLINES.md.
static func _clear_layer_outline(doc: AssetDocument, fid: int) -> void:
	var f := doc.faces.get_face(fid)
	if f != null:
		f.layer_outline = false
		f.layer_outline_ring = 0


## `move_shape_to_layer`'s Line twin -- cascades to the chain edges too, so a Line's own `layer`
## field and its chain edges' `layer` never drift apart (Picker.nearest_line/nearest_edge and
## ShapeVisibility.edge_visible's own layer check all read whichever one THEY look at, so a mismatch would show/hide
## a moved Line inconsistently between its band and its skeleton). See .claude/docs/LINES.md.
static func move_line_to_layer(doc: AssetDocument, line_id: int, target_layer: int) -> bool:
	var l := doc.lines.get_line(line_id)
	if l == null or l.layer == target_layer:
		return false
	doc.lines.set_layer(line_id, target_layer)
	for eid in TopologyQueries.line_edge_ids(doc, line_id):
		doc.edges.set_layer(eid, target_layer)
	return true


## Reparents `layer_id` under `new_parent_id` (-1 = to root, un-nesting a sub-layer) -- the
## Layers-panel "Move" right-click action, scoped to a whole layer instead of one shape (see
## move_shape_to_layer above). Delegates straight to LayerStore.set_parent, whose own doc comment has
## the full refusal list. Re-dedupes the moved layer's own name against its NEW sibling set afterward
## (the top-level layers, for root) -- same reasoning as `ShapeNaming.dedupe_shape_name_after_layer_change`, one
## level up (see .claude/docs/NAME_UNIQUENESS.md).
static func move_layer_to_parent(doc: AssetDocument, layer_id: int, new_parent_id: int) -> bool:
	if not doc.layers.set_parent(layer_id, new_parent_id):
		return false
	var l := doc.layers.get_layer(layer_id)
	var fixed := ShapeNaming.dedupe_layer_sibling_name(doc, new_parent_id, layer_id, l.name, l.side, l.side_v, l.side_r)
	if fixed != l.name:
		doc.layers.rename(layer_id, fixed)
	return true


## Groups `member_ids` (>=2 face ids, per layer_shapes) into one new sub-layer of `layer_id`. A
## "Group" is just a sub-layer whose shapes happen to be the selected members (see CLAUDE.md
## "Groups are sub-layers") -- it inherits opacity/color-tag/delete/rename/reorder/merge-down for
## free, since those already exist for any layer. Refuses (-1, no-op) if fewer than 2 members, a
## member doesn't exist or lives on a different layer, or `layer_id` is already itself a sub-layer
## (one level of nesting only, same cap `add_sub_layer` already enforces). Returns the new
## sub-layer id.
static func create_group(doc: AssetDocument, layer_id: int, member_ids: Array[int], name: String) -> int:
	if member_ids.size() < 2:
		return -1
	for fid in member_ids:
		var f := doc.faces.get_face(fid)
		if f == null or f.layer != layer_id:
			return -1
	var sub_id := doc.layers.add_sub_layer(layer_id, name)
	if sub_id == -1:
		return -1
	for fid in member_ids:
		move_shape_to_layer(doc, fid, sub_id)
	return sub_id
