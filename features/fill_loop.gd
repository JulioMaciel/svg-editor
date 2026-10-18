class_name FillLoop
extends RefCounted
## Face-mode Fill: the smallest closed loop of existing edges around a point, and whether a face already sits on a
## loop. Pure statics over a document. .claude/docs/TOPOLOGY_OPS.md

## Finds the minimal cycle of edges geometrically enclosing grid-space point `p` and returns its
## vertex-id loop (empty if `p` isn't enclosed by any cycle). Pure planar face-finding over the
## shared-vertex graph: builds directed half-edges (darts), walks each face orbit by turning as far
## clockwise as possible at every vertex, and keeps the smallest-area loop whose polygon contains p.
## The geometric heart of Face-mode bucket-fill — no UI, fully testable. Candidate edges are scoped
## exactly like Picker.nearest_edge (visible+unlocked layer, not per-shape hidden) — without this, a
## click could bucket-fill a loop from a hidden/locked layer or an unrelated shape elsewhere in the
## document that happens to geometrically enclose `p`, landing the new face on `ctx.active_layer`
## regardless of which layer actually owns that loop (a real bug: an empty-looking click filling in
## a completely unrelated shape). A locked Group is now just a locked sub-layer, already covered by
## the layer-lock check above.
static func enclosing_loop(doc: AssetDocument, p: Vector2) -> PackedInt32Array:
	# 1. Darts: each non-degenerate edge -> two directed half-edges at indices 2k / 2k+1, so the
	#    reverse of dart d is d ^ 1.
	var tail := PackedInt32Array()
	var head := PackedInt32Array()
	for eid in doc.edges.ids():
		var e := doc.edges.get_edge(eid)
		if e.a == e.b:
			continue
		if not doc.layers.is_visible(e.layer) or doc.layers.is_locked(e.layer):
			continue
		if e.hidden:
			continue
		tail.append(e.a)
		head.append(e.b)
		tail.append(e.b)
		head.append(e.a)
	var nd := tail.size()
	if nd == 0:
		return PackedInt32Array()
	# 2. Around each vertex, order its outgoing darts by direction angle. next_around[d] = the dart
	#    immediately after d in that cyclic order (used to make the sharpest turn at each corner).
	var out_by_vertex: Dictionary[int, Array] = {}
	for d in nd:
		var t := int(tail[d])
		if not out_by_vertex.has(t):
			out_by_vertex[t] = ([] as Array)
		out_by_vertex[t].append(d)
	var next_around := PackedInt32Array()
	next_around.resize(nd)
	for t in out_by_vertex:
		var darts: Array = out_by_vertex[t]
		var tpos := Vector2(doc.vertices.get_pos(int(t)))
		darts.sort_custom(func(d1: int, d2: int) -> bool:
			var a1 := (Vector2(doc.vertices.get_pos(int(head[d1]))) - tpos).angle()
			var a2 := (Vector2(doc.vertices.get_pos(int(head[d2]))) - tpos).angle()
			return a1 < a2)
		var m := darts.size()
		for i in m:
			next_around[int(darts[i])] = int(darts[(i + 1) % m])
	# 3. Each face orbit = the dart-cycle reached by next_around[reverse(d)]. Walk every orbit once;
	#    keep the smallest-area simple loop whose polygon contains p.
	var visited := PackedInt32Array()
	visited.resize(nd)
	visited.fill(0)
	var best_loop := PackedInt32Array()
	var best_area := INF
	for start in nd:
		if visited[start] == 1:
			continue
		var loop := PackedInt32Array()
		var d := start
		while visited[d] == 0:
			visited[d] = 1
			loop.append(int(tail[d]))
			d = next_around[d ^ 1]
		if loop.size() < 3:
			continue
		var poly := PackedVector2Array()
		for vid in loop:
			poly.append(Vector2(doc.vertices.get_pos(int(vid))))
		var area := absf(PolyMath.signed_area(poly))
		if area <= 0.0:
			continue
		if not Geometry2D.is_point_in_polygon(p, poly):
			continue
		if area < best_area:
			best_area = area
			best_loop = loop
	return best_loop


## True if a face already references the same set of vertices as `loop` (i.e. that region is filled).
static func face_exists_for_loop(doc: AssetDocument, loop: PackedInt32Array) -> bool:
	var want := loop.duplicate()
	want.sort()
	for fid in doc.faces.ids():
		var got := doc.faces.get_face(fid).loop.duplicate()
		if got.size() != want.size():
			continue
		got.sort()
		if got == want:
			return true
	return false
