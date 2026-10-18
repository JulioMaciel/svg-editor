class_name TopologyQueries
extends RefCounted
## Read-only questions over the topology: which edges bound a face / belong to a Line, who owns an edge, the connected
## component of a seed, the shape / layer a handle belongs to and every shape on a layer. Pure statics over a document.
## .claude/docs/TOPOLOGY_OPS.md, CANVAS_PERFORMANCE.md

## Returns the connected "shape" containing the seed: all vertices reachable via shared edges and
## face loops, plus the edges/faces fully inside that vertex set. Used by Shape mode.
##
## A compound shape's outlines share no vertex (.claude/docs/COMPOUND_SHAPES.md), so the flood also
## jumps along `part_of` links: any face it reaches pulls in every sibling of its compound. That one
## rule is what makes every Shape-mode path (click, hover, box select, align, Duplicate & Scale,
## Mirror, the panel's edit focus) treat a compound as one shape with no per-caller code.
##
## O(component), not O(document): a breadth-first walk over the stores' own vertex indexes
## (`EdgeStore`/`FaceStore.using_vertex`). It used to re-scan every edge and every face loop until a
## pass changed nothing -- ~3 ms per call on a 139-shape asset, and it runs once per shape on a
## Shift+click (align candidates), a box select and a Layers-panel multi-select, which made those
## scale with shapes x document size. Every edge or face touching a reached vertex is flooded whole,
## so the component's edges/faces are exactly the ones touching its vertices. Edges and faces come
## back in ascending id order (the stores' insertion order, which the old full scans returned).
static func connected_component(doc: AssetDocument, seed_kind: int, seed_id: int) -> Dictionary:
	return connected_component_using(doc, seed_kind, seed_id, CompoundOps.parts_by_primary(doc))


## `connected_component` with the compound map (`CompoundOps.parts_by_primary`) supplied by the caller -- for a
## caller flooding many shapes in one go, so the one whole-store sweep that map costs is paid once.
static func connected_component_using(doc: AssetDocument, seed_kind: int, seed_id: int, parts: Dictionary) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var queue: Array[int] = []
	if seed_kind == SelectionModel.Kind.VERTEX:
		queue.append(seed_id)
	elif seed_kind == SelectionModel.Kind.EDGE:
		var e := doc.edges.get_edge(seed_id)
		if e != null:
			queue.append(e.a)
			queue.append(e.b)
	elif seed_kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(seed_id)
		if f != null:
			for ring in f.rings():
				for v in ring:
					queue.append(int(v))
	for v in queue:
		vset[v] = true
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	var head := 0
	while head < queue.size():
		var v := queue[head]
		head += 1
		for eid in doc.edges.using_vertex(v):
			if eset.has(eid):
				continue
			eset[eid] = true
			var e := doc.edges.get_edge(eid)
			if not vset.has(e.a):
				vset[e.a] = true
				queue.append(e.a)
			if not vset.has(e.b):
				vset[e.b] = true
				queue.append(e.b)
		for fid in doc.faces.using_vertex(v):
			if fset.has(fid):
				continue
			var f := doc.faces.get_face(fid)
			# A reached face pulls in its whole compound: the primary and every part.
			var primary := f.part_of if f.part_of != -1 else fid
			var siblings: Array = [primary]
			siblings.append_array(parts.get(primary, []) as Array)
			if not siblings.has(fid):
				siblings.append(fid)
			for sid in siblings:
				var sf := doc.faces.get_face(int(sid))
				if sf == null or fset.has(int(sid)):
					continue
				fset[int(sid)] = true
				for ring in sf.rings():
					for sv in ring:
						var w := int(sv)
						if not vset.has(w):
							vset[w] = true
							queue.append(w)
	var verts: Array[int] = []
	for v in vset:
		verts.append(v)
	var edges: Array[int] = []
	for eid in eset:
		edges.append(eid)
	edges.sort()
	var faces: Array[int] = []
	for fid in fset:
		if not doc.faces.get_face(fid).loop.is_empty():
			faces.append(fid)
	faces.sort()
	return {"vertices": verts, "edges": edges, "faces": faces}


## Unions `connected_component` reachable from every currently selected vertex/edge/face into one
## combined target -- so a selection spanning several shapes (or, in Face mode, a bare face id with
## no vertices/edges of its own yet selected) resolves to all of their geometry together. Empty
## Dictionary if nothing is selected. Shared by Duplicate & Scale and the Mirror Shape buttons.
static func selection_target(doc: AssetDocument, selection: SelectionModel) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	var parts := CompoundOps.parts_by_primary(doc)
	for kind in [SelectionModel.Kind.VERTEX, SelectionModel.Kind.EDGE, SelectionModel.Kind.FACE]:
		for id in selection.of_kind(kind):
			# Already reached by an earlier flood: same component, nothing new to add.
			var covered: Dictionary[int, bool] = vset if kind == SelectionModel.Kind.VERTEX else (eset if kind == SelectionModel.Kind.EDGE else fset)
			if covered.has(id):
				continue
			var comp := connected_component_using(doc, kind, id, parts)
			for v in comp["vertices"]:
				vset[int(v)] = true
			for e in comp["edges"]:
				eset[int(e)] = true
			for f in comp["faces"]:
				fset[int(f)] = true
	if vset.is_empty():
		return {}
	var vertices: Array[int] = []
	for v in vset:
		vertices.append(int(v))
	var edges: Array[int] = []
	for e in eset:
		edges.append(int(e))
	var faces: Array[int] = []
	for f in fset:
		faces.append(int(f))
	return {"vertices": vertices, "edges": edges, "faces": faces}


## Ids of the edges bounding face `face_id`, one per consecutive pair in its loop (wrapping around).
## Skips any pair with no matching edge (a malformed/partial loop) rather than failing.
static func boundary_edge_ids(doc: AssetDocument, face_id: int) -> Array[int]:
	var f := doc.faces.get_face(face_id)
	var out: Array[int] = []
	if f == null:
		return out
	for loop in f.rings():
		var n := loop.size()
		for i in n:
			var eid := doc.edges.find_between(int(loop[i]), int(loop[(i + 1) % n]))
			if eid != -1:
				out.append(eid)
	return out


## `boundary_edge_ids`' open-chain twin, for a Line (.claude/docs/LINES.md) -- walks `chain.size() -
## 1` consecutive pairs, no wraparound (a Line is never closed).
static func line_edge_ids(doc: AssetDocument, line_id: int) -> Array[int]:
	var l := doc.lines.get_line(line_id)
	var out: Array[int] = []
	if l == null:
		return out
	var chain := l.chain
	for i in chain.size() - 1:
		var eid := doc.edges.find_between(int(chain[i]), int(chain[i + 1]))
		if eid != -1:
			out.append(eid)
	return out


## True if some other still-existing face's boundary also uses `eid` -- two adjacent faces can
## share the literal same edge id (`boundary_edge_ids` dedups via `find_between`), so deleting one
## shape must not also strand the other's boundary. Used by `TopologyDelete.delete_shape` to decide whether a
## candidate boundary edge is actually safe to remove.
static func edge_owned_by_any_face(doc: AssetDocument, eid: int) -> bool:
	# Only a face using `e.a` can have `eid` in its boundary, so this is O(faces at one vertex) rather
	# than `face_owning_edge`'s whole-store scan.
	var e := doc.edges.get_edge(eid)
	if e == null:
		return false
	for fid in doc.faces.using_vertex(e.a):
		if boundary_edge_ids(doc, fid).has(eid):
			return true
	return false


## The first face whose boundary loop uses `eid`, or -1 if none does (an orphan edge -- shouldn't
## happen for app-authored geometry, since every edge is always part of some face's loop by
## construction, but tolerated defensively). Used by EditTool to resolve a bare edge id (e.g. a
## curve handle's own edge) to its owning shape's whole boundary.
static func face_owning_edge(doc: AssetDocument, eid: int) -> int:
	for fid in doc.faces.ids():
		if boundary_edge_ids(doc, fid).has(eid):
			return fid
	return -1


## Every face whose boundary loop runs along `eid` (both endpoints adjacent in the loop, either
## winding). The O(result) counterpart of `face_owning_edge`, which scans the WHOLE face store and
## re-derives each loop's edge ids -- unusable from the hover/draw paths (see CLAUDE.md "The
## per-frame draw path must stay linear"). Candidates come from `FaceStore.using_vertex`, itself
## index-backed, so this only ever looks at the handful of faces that touch one endpoint.
static func faces_along_edge(doc: AssetDocument, eid: int) -> Array[int]:
	var out: Array[int] = []
	var e := doc.edges.get_edge(eid)
	if e == null:
		return out
	for fid in doc.faces.using_vertex(e.a):
		var f := doc.faces.get_face(fid)
		if f == null:
			continue
		var found := false
		for loop in f.rings():
			var n := loop.size()
			for i in n:
				if int(loop[i]) != e.a:
					continue
				if int(loop[(i + 1) % n]) == e.b or int(loop[(i + n - 1) % n]) == e.b:
					found = true
					break
			if found:
				out.append(fid)
				break
	return out


## The Layers-panel-row "shape" for face `seed_id" -- the face plus its own boundary edges. Every
## shape row is a face now (standalone/faceless edges no longer exist -- Add-Line always creates real faces); kept as its own function/dict shape for callers built around it
## (delete/duplicate/move-to-layer). A compound PRIMARY brings every one of its parts along (see
## .claude/docs/COMPOUND_SHAPES.md) -- the row IS the whole compound; a part seed stays just itself,
## so one outline can still be deleted/moved on its own. Primary first in "faces".
static func shape_component(doc: AssetDocument, seed_id: int) -> Dictionary:
	var f := doc.faces.get_face(seed_id)
	if f == null:
		return {"vertices": [], "edges": [], "faces": []}
	var members: Array[int] = [seed_id]
	if f.part_of == -1:
		members.append_array(CompoundOps.find_parts(doc, seed_id))
	var verts: Array[int] = []
	var edges: Array[int] = []
	for fid in members:
		for ring in doc.faces.get_face(fid).rings():
			for v in ring:
				verts.append(int(v))
		edges.append_array(boundary_edge_ids(doc, fid))
	return {"vertices": verts, "edges": edges, "faces": members}


## Which layer/sub-layer directly owns a picked vertex/edge/face -- -1 for VERTEX (vertices are
## shared/layer-agnostic, see Picker's own note) or an unknown id.
static func layer_of(doc: AssetDocument, kind: int, id: int) -> int:
	if kind == SelectionModel.Kind.EDGE:
		var e := doc.edges.get_edge(id)
		return e.layer if e != null else -1
	if kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(id)
		return f.layer if f != null else -1
	return -1


## Every vertex/edge/face directly on `layer_id` (top-level or sub-layer, ids_in_layer already
## treats both the same) -- same {"vertices","edges","faces"} shape as connected_component, but
## membership-based instead of a shared-vertex flood. Used by Layer mode.
static func layer_component(doc: AssetDocument, layer_id: int) -> Dictionary:
	var edges := doc.edges.ids_in_layer(layer_id)
	var faces := doc.faces.ids_in_layer(layer_id)
	var vset: Dictionary[int, bool] = {}
	for eid in edges:
		var e := doc.edges.get_edge(eid)
		vset[e.a] = true
		vset[e.b] = true
	for fid in faces:
		var f := doc.faces.get_face(fid)
		for ring in f.rings():
			for v in ring:
				vset[int(v)] = true
	var vertices: Array[int] = []
	for v in vset:
		vertices.append(int(v))
	return {"vertices": vertices, "edges": edges, "faces": faces}


## One entry per face-shape in `layer_id` (paint order via `ids_in_layer`), each its own boundary
## edges: {"seed_id": int, "edge_ids": Array[int]}. `seed_id` feeds straight into
## `connected_component` to reproduce Shape mode's click-select exactly. Backs the Layers panel's
## expandable shape rows. A "Group" is a sub-layer (see LayerStore.add_sub_layer, CLAUDE.md
## "Groups are sub-layers") -- its
## members are just this same function's result called recursively for that sub-layer's own id,
## nothing special here.
##
## A compound's parts (`part_of`, .claude/docs/COMPOUND_SHAPES.md) are excluded too -- the primary's
## ONE row stands for the whole compound: its entry carries "member_ids" (primary first, then every
## part) and "edge_ids" as the union of every member's boundary edges, so a row-highlight check
## (LayersPanel._shape_selected) lights up whichever outline is selected on the canvas.
static func layer_shapes(doc: AssetDocument, layer_id: int) -> Array[Dictionary]:
	return layer_shapes_using(doc, layer_id, CompoundOps.parts_by_primary(doc))


## `layer_shapes` with the compound map (`CompoundOps.parts_by_primary`) supplied -- for a sweep over every layer
## (the Layers panel's refresh), which would otherwise rebuild that whole-store map once per layer.
static func layer_shapes_using(doc: AssetDocument, layer_id: int, parts: Dictionary) -> Array[Dictionary]:
	var shapes: Array[Dictionary] = []
	for fid in doc.faces.ids_in_layer(layer_id):
		var f := doc.faces.get_face(fid)
		if f.part_of != -1:
			continue
		var members: Array[int] = [fid]
		var edge_ids := boundary_edge_ids(doc, fid)
		for pid in (parts.get(fid, []) as Array):
			members.append(int(pid))
			edge_ids.append_array(boundary_edge_ids(doc, int(pid)))
		shapes.append({"seed_id": fid, "edge_ids": edge_ids, "member_ids": members})
	return shapes


## `layer_component` of `layer_id` unioned with that of each of its direct sub-layers -- picking a
## layer implies the groups nested in it, the same cascade visibility/locking already use
## (LayerStore.is_visible/is_locked); one level deep is all there is, see LayerData.parent_id. Same
## {"vertices","edges","faces"} shape, deduped. Backs a Layers-panel layer row: its vertices are the
## row's edit focus, and PanelSelection.resolve mirrors the mode's slice of it into the selection.
static func layer_tree_component(doc: AssetDocument, layer_id: int) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	var eset: Dictionary[int, bool] = {}
	var fset: Dictionary[int, bool] = {}
	var layer_ids: Array[int] = [layer_id]
	layer_ids.append_array(doc.layers.children_of(layer_id))
	for lid in layer_ids:
		var comp := layer_component(doc, lid)
		for v in comp["vertices"]:
			vset[int(v)] = true
		for e in comp["edges"]:
			eset[int(e)] = true
		for f in comp["faces"]:
			fset[int(f)] = true
	var vertices: Array[int] = []
	vertices.assign(vset.keys())
	var edges: Array[int] = []
	edges.assign(eset.keys())
	var faces: Array[int] = []
	faces.assign(fset.keys())
	return {"vertices": vertices, "edges": edges, "faces": faces}


## Every face on `layer_id` unioned with every face on each of its direct sub-layers, paint order --
## `layer_tree_component`'s faces in paint order, same one-level cascade rule visibility/locking already use
## (LayerStore.is_visible/is_locked). INCLUDES Instance faces; a caller that needs them
## filtered does its own filtering (ShapeSubtract._is_target, hull_candidate_faces). Distinct from `layer_shapes`
## (a Layers-panel ROW enumerator: excludes parts, carries boundary edges) and from
## `layer_component` (one layer only, no sub-layer fold).
static func layer_faces(doc: AssetDocument, layer_id: int) -> Array[int]:
	var out: Array[int] = []
	var layer_ids: Array[int] = [layer_id]
	layer_ids.append_array(doc.layers.children_of(layer_id))
	for lid in layer_ids:
		for fid in doc.faces.ids_in_layer(lid):
			out.append(fid)
	return out
