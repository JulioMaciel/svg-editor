class_name TopologyDelete
extends RefCounted
## The delete cascades: a vertex takes its edges and faces, an edge its faces, a face its now-ownerless edges and
## vertices, a layer its whole subtree, a shape every part. Each prunes what it orphans and nothing a surviving face or
## Line still claims. Pure statics over a document. .claude/docs/TOPOLOGY_OPS.md, COMPOUND_SHAPES.md

## Deletes a vertex and cascades: removes every edge and face that referenced it, then prunes any
## OTHER vertex those removed edges/faces left with no remaining owner (a junction/dead-end vertex's
## neighbors, e.g. a branch's far tip) -- same "no dangling orphan" rule delete_edge already applies
## to its own two endpoints, just extended to every neighbor a multi-edge/face cascade can strand.
static func delete_vertex(doc: AssetDocument, id: int) -> void:
	var neighbors: Dictionary[int, bool] = {}
	for eid in doc.edges.using_vertex(id):
		var e := doc.edges.get_edge(eid)
		var other := e.b if e.a == id else e.a
		if other != id:
			neighbors[other] = true
		doc.edges.remove(eid)
	for fid in doc.faces.using_vertex(id):
		var f := doc.faces.get_face(fid)
		if f.loop.has(id):
			for ring in f.rings():
				for v in ring:
					if int(v) != id:
						neighbors[int(v)] = true
			doc.faces.remove(fid)
			continue
		# The vertex is on a HOLE ring only: that hole goes, the shape stays (its other edges are left as
		# free edges, exactly like a deleted face).
		var kept: Array[PackedInt32Array] = []
		for ring in f.holes:
			if not ring.has(id):
				kept.append(ring)
				continue
			for v in ring:
				if int(v) != id:
					neighbors[int(v)] = true
		doc.faces.set_holes(fid, kept)
	doc.vertices.remove(id)
	for nid in neighbors:
		_prune_if_orphaned(doc, nid)


## Deletes an edge, then prunes each endpoint that's left with no other edge or face using it —
## a shared endpoint stays put. Mirrors industry-standard vector-editor behavior (Figma etc.): an
## orphaned point left dangling after its last edge is gone is noise, not intentional geometry.
static func delete_edge(doc: AssetDocument, id: int) -> void:
	var e := doc.edges.get_edge(id)
	if e == null:
		return
	var a := e.a
	var b := e.b
	doc.edges.remove(id)
	_prune_if_orphaned(doc, a)
	_prune_if_orphaned(doc, b)


## Delete-selection policy for a single edge (Delete/Backspace on an EDGE-kind selection) --
## distinct from `delete_edge` itself, which whole-shape deletion (`delete_shape`) still uses
## unconditionally. A STRAIGHT edge can't be deleted this way (it's topology-only glue for its
## owning face's boundary -- see CLAUDE.md "Lines and Outlines were fully removed"); a curved edge
## instead reverts to STRAIGHT, since "delete the curve" is the intent. Same as Curve mode's own
## right-click straighten, this clears every handle offset outright -- no leftover control data
## should linger to reappear (as a stray far-away handle) if the edge is later re-curved.
## Straightening keeps the edge and its endpoints intact -- no cascade, no orphan pruning.
static func delete_edge_or_straighten(doc: AssetDocument, id: int) -> void:
	var e := doc.edges.get_edge(id)
	if e == null or e.curve == EdgeData.CurveKind.STRAIGHT:
		return
	e.curve = EdgeData.CurveKind.STRAIGHT
	e.cp1 = Vector2.ZERO
	e.cp2 = Vector2.ZERO
	e.extra_cp1.clear()
	e.extra_cp2.clear()


## Removes `vid` once nothing uses it -- no edge, no face loop and no Line chain (a Line chain vertex
## whose edges were removed is still in use: pruning it left the Line pointing at a dead id).
static func _prune_if_orphaned(doc: AssetDocument, vid: int) -> void:
	if not doc.edges.touches_vertex(vid) and not doc.faces.touches_vertex(vid) and not doc.lines.touches_vertex(vid):
		doc.vertices.remove(vid)


static func delete_face(doc: AssetDocument, id: int) -> void:
	doc.faces.remove(id)


## Deletes the faces `ids` AND the boundary edges (holes included) no surviving face or Line still runs along, pruning the
## vertices that leaves unused -- the Delete key's face cascade, so a face-only selection (Grid Filter, Face-mode box)
## strands no stray geometry (OrphanScan). `delete_face` stays the bare removal for callers that keep the edges.
static func delete_faces(doc: AssetDocument, ids: Array[int]) -> void:
	var candidates: Array[int] = []
	for fid in ids:
		candidates.append_array(TopologyQueries.boundary_edge_ids(doc, fid))
	for fid in ids:
		delete_face(doc, fid)
	var seen: Dictionary[int, bool] = {}
	for eid in candidates:
		if seen.has(eid):
			continue
		seen[eid] = true
		if TopologyQueries.edge_owned_by_any_face(doc, eid) or _edge_owned_by_any_line(doc, eid):
			continue
		delete_edge(doc, eid)


## True if some Line chain runs along `eid` (its two endpoints adjacent in the chain).
static func _edge_owned_by_any_line(doc: AssetDocument, eid: int) -> bool:
	var e := doc.edges.get_edge(eid)
	if e == null:
		return false
	for lid in doc.lines.using_vertex(e.a):
		if TopologyQueries.line_edge_ids(doc, lid).has(eid):
			return true
	return false


## Deletes a layer and all edges/faces assigned to it -- cascading first into any sub-layers of
## `layer_id` (one level only, so this never recurses past a single nested call; a sub-layer itself
## has no children of its own, see LayerData.parent_id). Unlike delete_edge/delete_face, the removed
## edges/faces here aren't routed through those per-item ops, so their own vertices are pruned
## directly afterward (via _prune_if_orphaned) -- otherwise a vertex used only by this layer's
## geometry would strand as an edit-mode-only orphan point with no shape left using it.
static func delete_layer(doc: AssetDocument, layer_id: int) -> void:
	for child_id in doc.layers.children_of(layer_id):
		delete_layer(doc, child_id)
	var touched_vertices: Dictionary[int, bool] = {}
	for eid in doc.edges.ids_in_layer(layer_id):
		var e := doc.edges.get_edge(eid)
		touched_vertices[e.a] = true
		touched_vertices[e.b] = true
		doc.edges.remove(eid)
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		for ring in f.rings():
			for v in ring:
				touched_vertices[int(v)] = true
		doc.faces.remove(fid)
	for vid in touched_vertices:
		_prune_if_orphaned(doc, vid)
	doc.layers.remove(layer_id)


## Deletes the Layers-panel-row shape at `seed_id` (see shape_component): the face itself, its own
## plus the boundary edges of ALL of those faces
## EXCEPT one still claimed by another still-existing face's boundary (`TopologyQueries.edge_owned_by_any_face`,
## checked AFTER this shape's own faces are already removed, so it only sees still-existing
## neighbors). Returns the ids actually
## removed ({"vertices","edges","faces"}; vertices via delete_edge/delete_face's own orphan-pruning,
## not deleted directly here) so a caller can reconcile selection state. Empty dict if seed_id
## doesn't resolve to anything.
static func delete_shape(doc: AssetDocument, seed_id: int) -> Dictionary:
	var comp := TopologyQueries.shape_component(doc, seed_id)
	var face_ids: Array = comp["faces"]
	var candidate_edges: Array = (comp["edges"] as Array).duplicate()
	var all_vertices: Array = (comp["vertices"] as Array).duplicate()
	if face_ids.is_empty() and candidate_edges.is_empty():
		return {"vertices": [], "edges": [], "faces": []}
	for fid in face_ids:
		delete_face(doc, int(fid))
	var deleted_edges: Array[int] = []
	var seen: Dictionary[int, bool] = {}
	for eid in candidate_edges:
		if seen.has(int(eid)) or TopologyQueries.edge_owned_by_any_face(doc, int(eid)):
			continue
		seen[int(eid)] = true
		delete_edge(doc, int(eid))
		deleted_edges.append(int(eid))
	return {"vertices": all_vertices, "edges": deleted_edges, "faces": face_ids}


## Deletes Line `line_id`: the LineData entry, plus each chain edge and any vertex left with no
## other owner (ordinary edge/face) afterward -- `delete_edge`'s own per-edge cascade, reused
## verbatim so a vertex shared with another shape/line survives exactly like `delete_shape`'s own
## boundary-edge deletion does. No shape_component-style flood needed: a Line has no
## Component to cascade into.
static func delete_line(doc: AssetDocument, line_id: int) -> void:
	if doc.lines.get_line(line_id) == null:
		return
	var edge_ids := TopologyQueries.line_edge_ids(doc, line_id)
	doc.lines.remove(line_id)
	for eid in edge_ids:
		delete_edge(doc, eid)
