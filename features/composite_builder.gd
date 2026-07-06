class_name CompositeBuilder
extends RefCounted
## Pure merge of several DocumentCanvases into one flattened canvas, for ExportOutput's Composite
## case (e.g. a character-base canvas + a sword canvas + a helmet canvas baked into one combined
## equip-state export). Each input is assumed already transform-applied by the caller (composes
## cleanly with CanvasTransform.apply — two small pure functions rather than one that does both).
## Layers append bottom-to-top in the caller's list order, so "base, sword, helmet" z-orders
## correctly. Each source canvas has its own independent id space starting near 1, so vertex/edge/
## face/layer ids are remapped into fresh ones in the merged store — the one genuinely new piece of
## logic here, no existing precedent to lean on. `canvas_cells`/`px_per_cell`/`curved_faces` are
## taken from the first entry; a mismatched later entry logs via DebugLog and merges anyway rather
## than failing the export (matches the codebase's permissive-fallback style elsewhere).

static func build(canvases_in_order: Array[DocumentCanvas]) -> DocumentCanvas:
	var out := DocumentCanvas.new()
	out.layers.clear()  # drop the auto-seeded empty layer — real layers come from sources below
	if canvases_in_order.is_empty():
		out.layers.add()  # keep the "a canvas always has >= 1 layer" invariant even when degenerate
		return out
	out.canvas_cells = canvases_in_order[0].canvas_cells
	out.px_per_cell = canvases_in_order[0].px_per_cell
	out.curved_faces = canvases_in_order[0].curved_faces
	for src in canvases_in_order:
		if src.canvas_cells != out.canvas_cells or src.px_per_cell != out.px_per_cell:
			DebugLog.line("[composite] canvas %d size/scale mismatch (%d@%dpx vs %d@%dpx) — merging anyway" %
				[src.id, src.canvas_cells, src.px_per_cell, out.canvas_cells, out.px_per_cell])
		_merge_canvas(out, src)
	if out.layers.count() == 0:
		out.layers.add()
	return out


static func _merge_canvas(out: DocumentCanvas, src: DocumentCanvas) -> void:
	var vertex_map: Dictionary[int, int] = {}
	for vid in src.vertices.ids():
		vertex_map[vid] = out.vertices.add(src.vertices.get_pos(vid))

	var layer_map: Dictionary[int, int] = {}
	for lid in src.layers.order():
		var l := src.layers.get_layer(lid)
		var new_id := out.layers.add(l.name)
		out.layers.set_visible(new_id, l.visible)
		out.layers.set_locked(new_id, l.locked)
		out.layers.set_opacity(new_id, l.opacity)
		out.layers.set_color_tag(new_id, l.color_tag)
		layer_map[lid] = new_id

	var edge_map: Dictionary[int, int] = {}
	for eid in src.edges.ids():
		var e := src.edges.get_edge(eid)
		var new_id := out.edges.add(vertex_map[e.a], vertex_map[e.b], int(layer_map.get(e.layer, 0)),
			e.stroke, e.width, e.style, e.roughness, e.bowing, e.sketch_passes,
			e.dash_length, e.dash_gap, e.cap, e.join, e.line_count, e.line_gap)
		var ne := out.edges.get_edge(new_id)
		ne.curve = e.curve
		ne.cp1 = e.cp1
		ne.cp2 = e.cp2
		edge_map[eid] = new_id
	# mirror_of remapped in a second pass — an edge may reference one not yet visited above.
	for eid in src.edges.ids():
		var e := src.edges.get_edge(eid)
		if e.mirror_of != -1 and edge_map.has(e.mirror_of):
			out.edges.get_edge(edge_map[eid]).mirror_of = edge_map[e.mirror_of]

	for fid in src.faces.ids():
		var f := src.faces.get_face(fid)
		var new_loop := PackedInt32Array()
		for v in f.loop:
			new_loop.append(vertex_map[int(v)])
		var new_id := out.faces.add(new_loop, int(layer_map.get(f.layer, 0)), f.fill)
		if f.gradient != null:
			out.faces.set_gradient(new_id, f.gradient.clone())
