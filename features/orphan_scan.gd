class_name OrphanScan
extends RefCounted
## Finds -- and clears -- geometry nothing draws or owns: edges no face boundary and no Line chain runs
## along, and the vertices left with no live edge, face or Line reference. The classic source was
## `TopologyOps.delete_shape` stranding the freshly-minted edges and vertices of a since-removed derived face (a Hole or per-shape Border) (fixed,
## but assets saved before the fix still carry them).
##
## An edge is USED when a face loop or a Line chain has its two endpoints adjacent -- matched by
## endpoint PAIR, never by edge id, so a same-pair duplicate is kept rather than guessed at. A vertex
## is an orphan when no face or Line touches it and every edge touching it is itself an orphan (so
## an orphan edge's own endpoints are reported together with it).
##
## Pure (scan mutates nothing), so the editor can re-run it on every model change to keep the canvas
## highlight current, and `clear` is the one mutation (the shell's "Clear Up", the SVG -> grid
## pipeline's safety net). SVG-kind documents hold none of these stores and always scan empty.


## {"edges": Array[int], "vertices": Array[int]} -- ids in store order.
static func scan(doc: AssetDocument) -> Dictionary:
	var edges: Array[int] = []
	var vertices: Array[int] = []
	if doc == null or doc.is_svg():
		return {"edges": edges, "vertices": vertices}
	var used: Dictionary[Vector2i, bool] = {}
	var line_vertices: Dictionary[int, bool] = {}
	for fid in doc.faces.ids():
		for loop in doc.faces.get_face(fid).rings():
			var n := loop.size()
			for i in n:
				used[_pair(int(loop[i]), int(loop[(i + 1) % n]))] = true
	for lid in doc.lines.ids():
		var chain := doc.lines.get_line(lid).chain
		for i in chain.size():
			line_vertices[int(chain[i])] = true
			if i + 1 < chain.size():
				used[_pair(int(chain[i]), int(chain[i + 1]))] = true
	var orphan_edges: Dictionary[int, bool] = {}
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if not used.has(_pair(e.a, e.b)):
			orphan_edges[eid] = true
			edges.append(eid)
	for vid in doc.vertices.ids():
		if line_vertices.has(vid) or doc.faces.touches_vertex(vid):
			continue
		var live := false
		for eid in doc.edges.using_vertex(vid):
			if not orphan_edges.has(eid):
				live = true
				break
		if not live:
			vertices.append(vid)
	return {"edges": edges, "vertices": vertices}


## Removes everything `scan` reports and returns that same dictionary (so a caller can drop the dead
## ids from its selection). Edges first, then vertices -- the order the orphan-vertex rule assumes.
static func clear(doc: AssetDocument) -> Dictionary:
	var found := scan(doc)
	for eid in found["edges"]:
		doc.edges.remove(int(eid))
	for vid in found["vertices"]:
		doc.vertices.remove(int(vid))
	return found


static func is_clean(found: Dictionary) -> bool:
	return (found["edges"] as Array).is_empty() and (found["vertices"] as Array).is_empty()


static func _pair(a: int, b: int) -> Vector2i:
	return Vector2i(mini(a, b), maxi(a, b))
