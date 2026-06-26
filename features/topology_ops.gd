class_name TopologyOps
extends RefCounted
## Pure topological mutations over an AssetDocument's stores. No UI, no input handling — the
## testable heart of the editor: vertex reuse, edge/face creation (with dedup), vertex move, and
## the delete-cascade that keeps the shared-vertex graph consistent. Callers emit `changed` and
## push undo snapshots around these.

## Returns the vertex id at `cell`, creating one if none exists (so points are shared/reused).
static func vertex_at_or_create(doc: AssetDocument, cell: Vector2i) -> int:
	var existing := doc.vertices.find_at(cell)
	if existing != -1:
		return existing
	return doc.vertices.add(cell)


## Connects two vertices with an edge on `layer`. Rejects a self-edge (a == b → -1) and reuses an
## existing a–b edge instead of duplicating it. Returns the edge id.
static func connect_vertices(doc: AssetDocument, a: int, b: int, layer: int, stroke: Color, width: int) -> int:
	if a == b:
		return -1
	var existing := doc.edges.find_between(a, b)
	if existing != -1:
		return existing
	return doc.edges.add(a, b, layer, stroke, width)


## Creates a face from an ordered loop of vertex ids (>= 3) on `layer`. Returns the face id, or -1
## if the loop is too short to bound an area.
static func close_face(doc: AssetDocument, loop: PackedInt32Array, layer: int, fill: Color) -> int:
	if loop.size() < 3:
		return -1
	return doc.faces.add(loop, layer, fill)


## Moves a vertex to a new cell. Edges and faces follow automatically — they reference the id.
static func move_vertex(doc: AssetDocument, id: int, to_cell: Vector2i) -> void:
	doc.vertices.set_pos(id, to_cell)


## Deletes a vertex and cascades: removes every edge and face that referenced it.
static func delete_vertex(doc: AssetDocument, id: int) -> void:
	for eid in doc.edges.using_vertex(id):
		doc.edges.remove(eid)
	for fid in doc.faces.using_vertex(id):
		doc.faces.remove(fid)
	doc.vertices.remove(id)


## Deletes an edge only. A shared endpoint vertex may still be used elsewhere, so it stays.
static func delete_edge(doc: AssetDocument, id: int) -> void:
	doc.edges.remove(id)


static func delete_face(doc: AssetDocument, id: int) -> void:
	doc.faces.remove(id)


## Deletes a layer and all edges/faces assigned to it.
static func delete_layer(doc: AssetDocument, layer_id: int) -> void:
	for eid in doc.edges.ids_in_layer(layer_id):
		doc.edges.remove(eid)
	for fid in doc.faces.ids_in_layer(layer_id):
		doc.faces.remove(fid)
	doc.layers.remove(layer_id)


## The 4 corner cells (CW from top-left) of the default square centered on `center`, clamped to the
## canvas. Pure geometry — shared by `add_default_shape` (what's created) and the add-tool ghost
## preview (what's shown), so the preview always matches the real placement.
static func default_shape_corners(canvas_cells: int, center: Vector2i, half: int) -> Array[Vector2i]:
	var n := canvas_cells
	half = maxi(1, half)
	var x0 := clampi(center.x - half, 0, n)
	var y0 := clampi(center.y - half, 0, n)
	var x1 := clampi(center.x + half, 0, n)
	var y1 := clampi(center.y + half, 0, n)
	if x1 <= x0:
		x0 = clampi(x1 - 1, 0, n)
		x1 = mini(x0 + 1, n)
	if y1 <= y0:
		y0 = clampi(y1 - 1, 0, n)
		y1 = mini(y0 + 1, n)
	var corners: Array[Vector2i] = [Vector2i(x0, y0), Vector2i(x1, y0), Vector2i(x1, y1), Vector2i(x0, y1)]
	return corners


## Drops a ready-made square shape centered on `center` (a face + its 4 boundary edges, all sharing
## the 4 corner vertices), clamped to the canvas. The primary creation gesture. Returns the face id.
static func add_default_shape(doc: AssetDocument, center: Vector2i, half: int, layer: int, fill: Color, stroke: Color, width: int) -> int:
	var c := default_shape_corners(doc.canvas_cells, center, half)
	var v0 := doc.vertices.add(c[0])
	var v1 := doc.vertices.add(c[1])
	var v2 := doc.vertices.add(c[2])
	var v3 := doc.vertices.add(c[3])
	doc.edges.add(v0, v1, layer, stroke, width)
	doc.edges.add(v1, v2, layer, stroke, width)
	doc.edges.add(v2, v3, layer, stroke, width)
	doc.edges.add(v3, v0, layer, stroke, width)
	return doc.faces.add(PackedInt32Array([v0, v1, v2, v3]), layer, fill)


## Inserts a new vertex at `cell` onto edge `edge_id`: splits the edge (a,b) into (a,V) and (V,b),
## and inserts V between a and b in every face loop where they're adjacent (so the shape stays
## consistent). Returns the new vertex id, or -1 if the edge is gone. Headline op for click-edge-to-add.
static func insert_vertex_on_edge(doc: AssetDocument, edge_id: int, cell: Vector2i) -> int:
	var e := doc.edges.get_edge(edge_id)
	if e == null:
		return -1
	var a := e.a
	var b := e.b
	var layer := e.layer
	var stroke := e.stroke
	var width := e.width
	var v := doc.vertices.add(cell)
	doc.edges.remove(edge_id)
	doc.edges.add(a, v, layer, stroke, width)
	doc.edges.add(v, b, layer, stroke, width)
	for fid in doc.faces.ids():
		_insert_into_loop(doc.faces.get_face(fid), a, b, v)
	return v


## Removes a vertex while keeping the shape closed: if V has exactly 2 incident edges (a,V),(V,b),
## merge them into (a,b) and drop V from each face loop (deleting a face that would fall below 3
## vertices). Any other configuration falls back to the cascading delete_vertex.
static func dissolve_vertex(doc: AssetDocument, vid: int) -> void:
	var inc := doc.edges.using_vertex(vid)
	if inc.size() != 2:
		delete_vertex(doc, vid)
		return
	var e0 := doc.edges.get_edge(inc[0])
	var e1 := doc.edges.get_edge(inc[1])
	var a := e0.b if e0.a == vid else e0.a
	var b := e1.b if e1.a == vid else e1.a
	var layer := e0.layer
	var stroke := e0.stroke
	var width := e0.width
	doc.edges.remove(inc[0])
	doc.edges.remove(inc[1])
	if a != b and doc.edges.find_between(a, b) == -1:
		doc.edges.add(a, b, layer, stroke, width)
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if not f.loop.has(vid):
			continue
		var new_loop := PackedInt32Array()
		for x in f.loop:
			if int(x) != vid:
				new_loop.append(int(x))
		if new_loop.size() < 3:
			doc.faces.remove(fid)
		else:
			f.loop = new_loop
	doc.vertices.remove(vid)


## Returns the connected "shape" containing the seed: all vertices reachable via shared edges and
## face loops, plus the edges/faces fully inside that vertex set. Used by Shape mode.
static func connected_component(doc: AssetDocument, seed_kind: int, seed_id: int) -> Dictionary:
	var vset: Dictionary[int, bool] = {}
	if seed_kind == SelectionModel.Kind.VERTEX:
		vset[seed_id] = true
	elif seed_kind == SelectionModel.Kind.EDGE:
		var e := doc.edges.get_edge(seed_id)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	elif seed_kind == SelectionModel.Kind.FACE:
		var f := doc.faces.get_face(seed_id)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	var changed := true
	while changed:
		changed = false
		for eid in doc.edges.ids():
			var e := doc.edges.get_edge(eid)
			if vset.has(e.a) or vset.has(e.b):
				if not vset.has(e.a):
					vset[e.a] = true
					changed = true
				if not vset.has(e.b):
					vset[e.b] = true
					changed = true
		for fid in doc.faces.ids():
			var f := doc.faces.get_face(fid)
			var touches := false
			for v in f.loop:
				if vset.has(int(v)):
					touches = true
					break
			if touches:
				for v in f.loop:
					if not vset.has(int(v)):
						vset[int(v)] = true
						changed = true
	var verts: Array[int] = []
	for v in vset:
		verts.append(int(v))
	var edges: Array[int] = []
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if vset.has(e.a) and vset.has(e.b):
			edges.append(eid)
	var faces: Array[int] = []
	for fid in doc.faces.ids():
		var f := doc.faces.get_face(fid)
		if f.loop.is_empty():
			continue
		var allin := true
		for v in f.loop:
			if not vset.has(int(v)):
				allin = false
				break
		if allin:
			faces.append(fid)
	return {"vertices": verts, "edges": edges, "faces": faces}


## Inserts `v` between `a` and `b` in `f`'s loop if they are adjacent (either direction). No-op otherwise.
static func _insert_into_loop(f: FaceData, a: int, b: int, v: int) -> void:
	var loop := f.loop
	var n := loop.size()
	for i in n:
		var p := int(loop[i])
		var q := int(loop[(i + 1) % n])
		if (p == a and q == b) or (p == b and q == a):
			var new_loop := PackedInt32Array()
			for k in n:
				new_loop.append(int(loop[k]))
				if k == i:
					new_loop.append(v)
			f.loop = new_loop
			return
