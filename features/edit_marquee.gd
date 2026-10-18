class_name EditMarquee
extends RefCounted
## EditTool's box-select: each Edit mode boxes only its own kind (Shape mode expands to whole components, Layer mode to
## whole layers), limited to the focused, visible, unlocked art. Candidates are gathered first and `ctx.selection`
## mutated once at the end. Pure of tool state: the tool passes its press point and the live cursor. .claude/docs/CURVES.md

## Box-select is mode-aware (mirrors click-select): each mode boxes only its own kind, so an Edge-mode
## drag yields a clean multi-edge selection. Shape mode expands every boxed entity to its whole
## connected component. Edges/faces are limited to visible, unlocked layers; vertices are layer-agnostic.
static func apply(ctx: ToolContext, unit: int, a: Vector2, end: Vector2) -> void:
	match unit:
		EditTool.Mode.VERTEX:
			_box_vertices(ctx, a, end)
		EditTool.Mode.EDGE, EditTool.Mode.CURVE:
			_box_edges(ctx, a, end)
		EditTool.Mode.FACE:
			_box_faces(ctx, a, end)
		EditTool.Mode.SHAPE:
			_box_shapes(ctx, a, end)
		EditTool.Mode.LAYER:
			_box_layers(ctx, a, end)


## Every _box_* below scope-checks (`CanvasEditScope.is_in_edit_scope`) against candidates gathered
## into a local list first, and only mutates `ctx.selection` once the whole scan is done -- adding
## as it goes would make an already-boxed sibling (sharing a vertex/owner) start passing the
## selection-based scope tier mid-loop, silently widening what the rest of the box picks up.
static func _box_vertices(ctx: ToolContext, a: Vector2, end: Vector2) -> void:
	var hits: Array[int] = []
	for vid in ctx.doc.vertices.ids():
		if ctx.canvas != null and not ctx.canvas.scope.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
			continue
		if ctx.canvas != null and not ctx.canvas.scope.vertex_visible(vid):
			continue
		if in_rect(ctx.doc.vertices.get_pos(vid), a, end):
			hits.append(vid)
	ctx.selection.add_sets(PackedInt32Array(hits), PackedInt32Array(), PackedInt32Array())


static func _box_edges(ctx: ToolContext, a: Vector2, end: Vector2) -> void:
	var hits: Array[int] = []
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for eid in ctx.doc.edges.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.scope.is_in_edit_scope(SelectionModel.Kind.EDGE, eid):
				continue
			var e := ctx.doc.edges.get_edge(eid)
			if not ShapeVisibility.edge_visible(ctx.doc, eid):
				continue
			if in_rect(ctx.doc.vertices.get_pos(e.a), a, end) and in_rect(ctx.doc.vertices.get_pos(e.b), a, end):
				hits.append(eid)
	ctx.selection.add_sets(PackedInt32Array(), PackedInt32Array(hits), PackedInt32Array())


static func _box_faces(ctx: ToolContext, a: Vector2, end: Vector2) -> void:
	var hits: Array[int] = []
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for fid in ctx.doc.faces.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid):
				continue
			if not ShapeVisibility.face_visible(ctx.doc, fid):
				continue
			if loop_in_rect(ctx.doc, ctx.doc.faces.get_face(fid).loop, a, end):
				hits.append(fid)
	ctx.selection.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(hits))


## Shape mode: every vertex inside the box seeds its connected component; the union of those
## components (vertices + edges + faces) is selected, so whole shapes come along.
static func _box_shapes(ctx: ToolContext, a: Vector2, end: Vector2) -> void:
	var parts := CompoundOps.parts_by_primary(ctx.doc)
	var seen: Dictionary[int, bool] = {}
	var hit_v: Dictionary[int, bool] = {}
	var hit_e: Dictionary[int, bool] = {}
	var hit_f: Dictionary[int, bool] = {}
	for vid in ctx.doc.vertices.ids():
		if ctx.canvas != null and not ctx.canvas.scope.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
			continue
		if ctx.canvas != null and not ctx.canvas.scope.vertex_visible(vid):
			continue
		if seen.has(vid) or not in_rect(ctx.doc.vertices.get_pos(vid), a, end):
			continue
		var comp := TopologyQueries.connected_component_using(ctx.doc, SelectionModel.Kind.VERTEX, vid, parts)
		for v in comp["vertices"]:
			seen[int(v)] = true
			hit_v[int(v)] = true
		for e in comp["edges"]:
			hit_e[int(e)] = true
		for f in comp["faces"]:
			hit_f[int(f)] = true
	var filtered := visible_only(ctx.doc, {"vertices": hit_v.keys(), "edges": hit_e.keys(), "faces": hit_f.keys()})
	ctx.selection.add_sets(PackedInt32Array(filtered["vertices"]), PackedInt32Array(filtered["edges"]),
		PackedInt32Array(filtered["faces"]))


## Layer mode: every layer/sub-layer touched by an edge or face inside the box gets its whole
## layer_component unioned into the selection (scan-then-commit-once, same reason as _box_shapes'
## own comment above).
static func _box_layers(ctx: ToolContext, a: Vector2, end: Vector2) -> void:
	var layer_ids: Dictionary[int, bool] = {}
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for eid in ctx.doc.edges.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.scope.is_in_edit_scope(SelectionModel.Kind.EDGE, eid):
				continue
			var e := ctx.doc.edges.get_edge(eid)
			if not ShapeVisibility.edge_visible(ctx.doc, eid):
				continue
			if in_rect(ctx.doc.vertices.get_pos(e.a), a, end) and in_rect(ctx.doc.vertices.get_pos(e.b), a, end):
				layer_ids[layer_id] = true
		for fid in ctx.doc.faces.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.scope.is_in_edit_scope(SelectionModel.Kind.FACE, fid):
				continue
			if not ShapeVisibility.face_visible(ctx.doc, fid):
				continue
			if loop_in_rect(ctx.doc, ctx.doc.faces.get_face(fid).loop, a, end):
				layer_ids[layer_id] = true
	var lv := PackedInt32Array()
	var le := PackedInt32Array()
	var lf := PackedInt32Array()
	for lid in layer_ids:
		var comp := TopologyQueries.layer_component(ctx.doc, int(lid))
		lv.append_array(PackedInt32Array(comp["vertices"]))
		le.append_array(PackedInt32Array(comp["edges"]))
		lf.append_array(PackedInt32Array(comp["faces"]))
	ctx.selection.add_sets(lv, le, lf)


static func loop_in_rect(doc: AssetDocument, loop: PackedInt32Array, a: Vector2, b: Vector2) -> bool:
	for v in loop:
		if not in_rect(doc.vertices.get_pos(int(v)), a, b):
			return false
	return not loop.is_empty()


## TopologyQueries.connected_component floods across shared vertices/edges with no visibility check of
## its own, so a hidden shape (or one on a hidden layer/sub-layer) touching a visible one rides
## along for free -- both Shape mode's box-select and its plain click (_select_target) flood a seed
## into a whole component and must filter the result before it ever reaches ctx.selection. Edges/
## faces are dropped by their own hidden flag + (cascading) layer visibility; vertices keep the
## looser CanvasEditScope.vertex_visible test, since a vertex shared with a still-visible owner must stay
## selectable.
static func visible_only(doc: AssetDocument, comp: Dictionary) -> Dictionary:
	var verts: Array[int] = []
	var edges: Array[int] = []
	var faces: Array[int] = []
	for v in comp["vertices"]:
		if not ShapeVisibility.vertex_visible(doc, int(v)):
			continue
		verts.append(int(v))
	for e in comp["edges"]:
		if not ShapeVisibility.edge_visible(doc, int(e)):
			continue
		edges.append(int(e))
	for f in comp["faces"]:
		if not ShapeVisibility.face_visible(doc, int(f)):
			continue
		faces.append(int(f))
	return {"vertices": verts, "edges": edges, "faces": faces}


static func in_rect(p: Vector2, a: Vector2, b: Vector2) -> bool:
	var lo := a.min(b)
	var hi := a.max(b)
	return p.x >= lo.x and p.x <= hi.x and p.y >= lo.y and p.y <= hi.y
