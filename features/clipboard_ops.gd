class_name ClipboardOps
extends RefCounted
## Copy/paste for shape selections and whole layers. Every "copy" produces a fully self-contained,
## doc-independent Dictionary blob (vertex positions + EdgeData/FaceData's own to_json(), with
## "a"/"b"/"loop" remapped from doc ids to a fresh local 0..N-1 index) — never a live reference into
## the source AssetDocument, so a blob captured from one document is equally valid pasted back into
## the SAME one (duplicate-in-place, offset so it doesn't sit exactly under the original) or into a
## completely different one after an asset switch (only one AssetDocument is ever live at a time —
## see CLAUDE.md "Single-file asset store"). `pattern_recipe` is a game-wide TextureLibrary id, so it
## resolves identically in any destination doc with zero remapping — only vertex/edge/face ids
## (document-local) need remapping. A face's `border_of`/`hole_of` are doc-local too (another face in
## the same document) -- when its parent is copied in the SAME operation, each is remapped to a local
## face index (like vertex ids) and re-resolved to the new parent's id on paste; when the parent
## ISN'T part of the copy, the pasted copy comes out unlinked (border_of/hole_of == -1) rather than
## pointing at a face in a different/no-longer-relevant document.

const PASTE_OFFSET := Vector2i(1, 1)  # applied to selection-kind pastes only, not layer-kind


static func copy_selection(doc: AssetDocument, selection: SelectionModel) -> Dictionary:
	var vset := _vertex_closure(doc, selection)
	if vset.is_empty():
		return {}
	var line_ids := selection.of_kind(SelectionModel.Kind.LINE)
	# A selected Line's own chain edges ride along even though Vertex/Edge-mode selection never
	# independently selects them -- without this, a bowed chain edge would survive vertex-wise but
	# lose its EdgeData (and therefore its curve, degrading to a straight fallback segment, see
	# FaceBoundarySampler._edge_segment) on paste.
	var edge_ids := selection.of_kind(SelectionModel.Kind.EDGE)
	for lid in line_ids:
		for eid in TopologyOps.line_edge_ids(doc, lid):
			if not edge_ids.has(eid):
				edge_ids.append(eid)
	return _build_blob(doc, vset.keys(), edge_ids, selection.of_kind(SelectionModel.Kind.FACE), line_ids)


## Same blob shape as copy_selection, but built directly from a TopologyOps.connected_component-
## shaped Dictionary (the whole shape unit -- every vertex/edge/face making it up -- not just
## whatever happens to be directly selected). Backs duplicating a single Layers-panel shape row (or
## a canvas Ctrl+D) regardless of the current SelectionModel state.
static func copy_component(doc: AssetDocument, component: Dictionary) -> Dictionary:
	var vertex_ids: Array = component.get("vertices", [])
	if vertex_ids.is_empty():
		return {}
	return _build_blob(doc, vertex_ids, component.get("edges", []), component.get("faces", []))


## Shared blob-building core for copy_selection/copy_component: remaps `vertex_ids`/`edge_ids`/
## `face_ids`/`line_ids` (doc-local ids) into one self-contained Dictionary with a fresh local
## 0..N-1 vertex index (see this file's own header comment for why the blob never carries live doc
## ids). `line_ids` defaults empty -- copy_component never carries Lines (a shape's own
## connected_component has no line concept), only copy_selection does.
static func _build_blob(doc: AssetDocument, vertex_ids: Array, edge_ids: Array, face_ids: Array, line_ids: Array = []) -> Dictionary:
	var local_id: Dictionary[int, int] = {}
	var verts: Array = []
	for v in vertex_ids:
		var vid := int(v)
		local_id[vid] = verts.size()
		var p := doc.vertices.get_pos(vid)
		verts.append([p.x, p.y])
	var edges: Array = []
	for e_id in edge_ids:
		var e := doc.edges.get_edge(int(e_id))
		if e == null:
			continue
		var d := e.to_json()
		d["a"] = local_id[e.a]
		d["b"] = local_id[e.b]
		edges.append(d)
	var local_face_id: Dictionary[int, int] = {}
	for i in face_ids.size():
		local_face_id[int(face_ids[i])] = i
	var faces: Array = []
	for f_id in face_ids:
		var f := doc.faces.get_face(int(f_id))
		if f == null:
			continue
		var d := f.to_json()
		var loop_local: Array = []
		for v in f.loop:
			loop_local.append(local_id[int(v)])
		d["loop"] = loop_local
		if f.border_of != -1 and local_face_id.has(f.border_of):
			d["border_of"] = local_face_id[f.border_of]
		else:
			d.erase("border_of")
		# Same doc-local remap as border_of above, for the same reason -- a Hole's `hole_of` is
		# another face in the same document, meaningless carried verbatim into a different doc (or
		# even the same doc's own fresh ids after paste). Unlinked (hole_of erased) when its parent
		# isn't part of THIS copy.
		if f.hole_of != -1 and local_face_id.has(f.hole_of):
			d["hole_of"] = local_face_id[f.hole_of]
		else:
			d.erase("hole_of")
		_remap_part_of(f, d, local_face_id)
		faces.append(d)
	# A Line's chain references nothing else (no border_of/hole_of-style cross-reference), so this
	# is just a plain vertex-id remap over LineData.to_json()'s own "chain" array -- a line whose
	# chain reaches a vertex OUTSIDE `vertex_ids` (shouldn't happen: copy_selection's own
	# _vertex_closure always pulls in a selected line's whole chain first) is skipped rather than
	# emitting a dangling remap.
	var lines: Array = []
	for l_id in line_ids:
		var l := doc.lines.get_line(int(l_id))
		if l == null:
			continue
		var all_in_closure := true
		for v in l.chain:
			if not local_id.has(int(v)):
				all_in_closure = false
				break
		if not all_in_closure:
			continue
		var d := l.to_json()
		var chain_local: Array = []
		for v in l.chain:
			chain_local.append(local_id[int(v)])
		d["chain"] = chain_local
		lines.append(d)
	return {"kind": "selection", "vertices": verts, "edges": edges, "faces": faces, "lines": lines}


## A compound part's `part_of` (.claude/docs/COMPOUND_SHAPES.md) remapped to a blob-local face index,
## the `hole_of` idiom above -- erased (the pasted outline comes out a plain standalone shape) when its
## primary isn't part of this copy.
static func _remap_part_of(f: FaceData, d: Dictionary, local_face_id: Dictionary[int, int]) -> void:
	if f.part_of != -1 and local_face_id.has(f.part_of):
		d["part_of"] = local_face_id[f.part_of]
	else:
		d.erase("part_of")


static func copy_layer(doc: AssetDocument, layer_id: int) -> Dictionary:
	if not doc.layers.has(layer_id):
		return {}
	var l := doc.layers.get_layer(layer_id)
	var edge_ids := doc.edges.ids_in_layer(layer_id)
	var face_ids := doc.faces.ids_in_layer(layer_id)
	var vset: Dictionary[int, bool] = {}
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		vset[e.a] = true
		vset[e.b] = true
	for fid in face_ids:
		for v in doc.faces.get_face(fid).loop:
			vset[int(v)] = true
	var local_id: Dictionary[int, int] = {}
	var verts: Array = []
	for vid in vset:
		local_id[vid] = verts.size()
		var p := doc.vertices.get_pos(vid)
		verts.append([p.x, p.y])
	var edges: Array = []
	for eid in edge_ids:
		var e := doc.edges.get_edge(eid)
		var d := e.to_json()
		d["a"] = local_id[e.a]
		d["b"] = local_id[e.b]
		edges.append(d)
	var local_face_id: Dictionary[int, int] = {}
	for i in face_ids.size():
		local_face_id[face_ids[i]] = i
	var faces: Array = []
	for fid in face_ids:
		var f := doc.faces.get_face(fid)
		var d := f.to_json()
		var loop_local: Array = []
		for v in f.loop:
			loop_local.append(local_id[int(v)])
		d["loop"] = loop_local
		if f.border_of != -1 and local_face_id.has(f.border_of):
			d["border_of"] = local_face_id[f.border_of]
		else:
			d.erase("border_of")
		# Same doc-local remap as border_of above, for the same reason -- a Hole's `hole_of` is
		# another face in the same document, meaningless carried verbatim into a different doc (or
		# even the same doc's own fresh ids after paste). Unlinked (hole_of erased) when its parent
		# isn't part of THIS copy.
		if f.hole_of != -1 and local_face_id.has(f.hole_of):
			d["hole_of"] = local_face_id[f.hole_of]
		else:
			d.erase("hole_of")
		_remap_part_of(f, d, local_face_id)
		faces.append(d)
	return {
		"kind": "layer", "name": l.name, "visible": l.visible, "opacity": l.opacity,
		"color_tag": l.color_tag.to_html(true),
		"vertices": verts, "edges": edges, "faces": faces,
	}


## Mints a brand-new copy of `blob` into `dest_doc` on `target_layer`, offset from the blob's
## original positions by `offset` (default PASTE_OFFSET — pass Vector2i.ZERO for layer paste, see
## paste_layer). Returns {"vertices":Array[int],"edges":Array[int],"faces":Array[int]} — same shape
## TopologyOps.commit_duplicate_scaled returns (see editor_shell._on_dup_scale_duplicated).
static func paste_selection(dest_doc: AssetDocument, blob: Dictionary, target_layer: int,
		offset: Vector2i = PASTE_OFFSET) -> Dictionary:
	var vmap: Dictionary[int, int] = {}
	var new_vertices: Array[int] = []
	var verts: Array = blob.get("vertices", [])
	for i in verts.size():
		var p: Array = verts[i]
		var nv := dest_doc.vertices.add(Vector2(float(p[0]), float(p[1])) + Vector2(offset))
		vmap[i] = nv
		new_vertices.append(nv)
	var new_edges: Array[int] = []
	for item: Dictionary in blob.get("edges", []):
		var e := EdgeData.from_json(item)
		var neid := dest_doc.edges.add(vmap[e.a], vmap[e.b], target_layer)
		var ne := dest_doc.edges.get_edge(neid)
		ne.curve = e.curve
		ne.cp1 = e.cp1
		ne.cp2 = e.cp2
		ne.extra_cp1 = e.extra_cp1.duplicate()
		ne.extra_cp2 = e.extra_cp2.duplicate()
		new_edges.append(neid)
	var new_faces: Array[int] = []
	var face_items: Array = blob.get("faces", [])
	for item: Dictionary in face_items:
		var f := FaceData.from_json(item)
		var new_loop := PackedInt32Array()
		for v in f.loop:
			new_loop.append(vmap[int(v)])
		var nfid := dest_doc.faces.add(new_loop, target_layer, f.fill)
		if f.gradient != null:
			# p0/p1 are absolute world positions (see FaceGradient's own header comment) -- must
			# travel with the same offset the pasted vertices just got, or the copy's axis is left
			# pointing at wherever the ORIGINAL face's gradient was, geometrically detached from the
			# new (offset) shape's own curved boundary.
			f.gradient.p0 += Vector2(offset)
			f.gradient.p1 += Vector2(offset)
			dest_doc.faces.set_gradient(nfid, f.gradient)
		if f.pattern_recipe != -1:
			dest_doc.faces.set_pattern(nfid, f.pattern_recipe)
		if f.stroke_width > 0.0:
			# References nothing (unlike border_of/hole_of below), so no remap needed here.
			dest_doc.faces.set_stroke(nfid, f.stroke_width, f.stroke_color, f.stroke_align, f.stroke_join)
		new_faces.append(nfid)
	# `border_of`/`hole_of` in the blob are each a LOCAL face index (see _build_blob), not a doc id
	# yet -- re-resolve against `new_faces` (same order as `face_items`) now that every pasted face
	# has a real id.
	for i in face_items.size():
		var item: Dictionary = face_items[i]
		if item.has("border_of"):
			var local_parent := int(item["border_of"])
			if local_parent >= 0 and local_parent < new_faces.size():
				dest_doc.faces.get_face(new_faces[i]).border_of = new_faces[local_parent]
				dest_doc.faces.get_face(new_faces[i]).border_width = float(item.get("border_width", 1.0))
		if item.has("hole_of"):
			var local_hole_parent := int(item["hole_of"])
			if local_hole_parent >= 0 and local_hole_parent < new_faces.size():
				dest_doc.faces.get_face(new_faces[i]).hole_of = new_faces[local_hole_parent]
		if item.has("part_of"):
			var local_primary := int(item["part_of"])
			if local_primary >= 0 and local_primary < new_faces.size():
				dest_doc.faces.get_face(new_faces[i]).part_of = new_faces[local_primary]
	var new_lines: Array[int] = []
	for item: Dictionary in blob.get("lines", []):
		var l := LineData.from_json(item)
		var new_chain := PackedInt32Array()
		for v in l.chain:
			new_chain.append(vmap[int(v)])
		var nlid := dest_doc.lines.add(new_chain, target_layer)
		dest_doc.lines.set_stroke(nlid, l.stroke_width, l.stroke_color, l.stroke_join, l.stroke_cap)
		dest_doc.lines.set_name(nlid, l.name)
		dest_doc.lines.set_hidden(nlid, l.hidden)
		new_lines.append(nlid)
	return {"vertices": new_vertices, "edges": new_edges, "faces": new_faces, "lines": new_lines}


## Creates a brand-new layer in `dest_doc` from a copy_layer() blob and inserts its entities at
## zero offset (unlike paste_selection's default — a pasted layer is a new layer, not overlapping
## geometry the user needs to visually separate, same as the existing TopologyOps.duplicate_layer
## convention). Returns the new layer id, or -1 if `blob` isn't a layer-kind blob.
static func paste_layer(dest_doc: AssetDocument, blob: Dictionary) -> int:
	if blob.get("kind", "") != "layer":
		return -1
	var new_id := dest_doc.layers.add(String(blob.get("name", "Layer")) + " copy")
	var nl := dest_doc.layers.get_layer(new_id)
	nl.visible = bool(blob.get("visible", true))
	nl.opacity = float(blob.get("opacity", 1.0))
	nl.color_tag = Color.html(String(blob.get("color_tag", "00000000")))
	paste_selection(dest_doc, blob, new_id, Vector2i.ZERO)
	return new_id


## Vertices touched by `selection`: directly-selected vertices, plus both endpoints of every
## selected edge, plus every vertex in every selected face's loop — same closure
## editor_shell._selected_vertex_set() already computes inline (that one drives arrow-key nudge;
## this is a separate copy for clipboard extraction, matching this codebase's existing tolerance for
## the same small closure appearing more than once rather than forcing a shared dependency between
## unrelated features). Skips any selected id `doc` no longer has — a selection can go stale (e.g.
## editor_shell._on_layer_delete cascades a layer's edges/faces without pruning SelectionModel).
static func _vertex_closure(doc: AssetDocument, selection: SelectionModel) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	for vid in selection.of_kind(SelectionModel.Kind.VERTEX):
		if doc.vertices.has(vid):
			vset[vid] = true
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		var e := doc.edges.get_edge(eid)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	for fid in selection.of_kind(SelectionModel.Kind.FACE):
		var f := doc.faces.get_face(fid)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	for lid in selection.of_kind(SelectionModel.Kind.LINE):
		var l := doc.lines.get_line(lid)
		if l != null:
			for v in l.chain:
				vset[int(v)] = true
	return vset
