class_name PanelSelection
extends RefCounted
## Resolves the Layers panel's multi-select rows (`LayersPanel.panel_selection_changed`: one
## `{"seed_id"}` / `{"line_id"}` / `{"layer_id"}` dict per picked row) into CanvasView's edit focus
## and the real SelectionModel sets, for the live Edit mode. Pure, no UI -- `editor_shell
## .LayerRowsController.on_panel_selection_changed` applies the result. See .claude/docs/LAYERS_PANEL.md "Edit focus ≠
## selection".
##
## Focus never depends on the mode: a shape row scopes to the shape itself, a Line row to its chain, a
## layer row to its own + its sub-layers' vertices. The selection is the mode's own handles of the
## picked rows -- Vertex: vertices; Edge/Curve: edges; Face: faces + Lines; Shape (also the caller's
## pick when no Edit mode is live): everything; Layer: the whole layer each row lives on
## (`layer_component`, a layer row also its sub-layers), exactly a Layer-mode canvas click.
## A shape row's own geometry is `TopologyQueries.shape_component` (primary + parts) -- for the focus AND
## the selection, never the flood: a flood through a shared vertex dragged neighbours along
## (DEVLOG 2026-08-11 (5)/(6)) and, as the focus, left every shape that merely shares a corner with the
## picked one drawing its handles (2026-10-02, "Only the picked shape draws handles").


## {"focus": Array[int], "vertices"/"edges"/"faces"/"lines": PackedInt32Array}. `mode` is an
## EditTool.Mode.
static func resolve(doc: AssetDocument, rows: Array, mode: int) -> Dictionary:
	var focus: Dictionary[int, bool] = {}
	var verts: Dictionary[int, bool] = {}
	var edges: Dictionary[int, bool] = {}
	var faces: Dictionary[int, bool] = {}
	var lines: Dictionary[int, bool] = {}
	var layers: Dictionary[int, bool] = {}  # every layer a row lives on -- Layer mode's unit
	for row in rows:
		var d: Dictionary = row
		if d.has("layer_id"):
			var layer_id := int(d["layer_id"])
			var tree := TopologyQueries.layer_tree_component(doc, layer_id)
			_add_all(focus, tree["vertices"])
			_add_all(verts, tree["vertices"])
			_add_all(edges, tree["edges"])
			_add_all(faces, tree["faces"])
			var tree_ids: Array[int] = [layer_id]
			tree_ids.append_array(doc.layers.children_of(layer_id))
			for lid in tree_ids:
				layers[lid] = true
				_add_all(lines, doc.lines.ids_in_layer(lid))
			continue
		if d.has("line_id"):
			var line_id := int(d["line_id"])
			var l := doc.lines.get_line(line_id)
			if l == null:
				continue
			for v in l.chain:
				focus[int(v)] = true
				verts[int(v)] = true
			_add_all(edges, TopologyQueries.line_edge_ids(doc, line_id))
			lines[line_id] = true
			layers[l.layer] = true
			continue
		var seed_id := int(d["seed_id"])
		var f := doc.faces.get_face(seed_id)
		if f == null:
			continue
		var own := TopologyQueries.shape_component(doc, seed_id)
		_add_all(focus, own["vertices"])
		_add_all(verts, own["vertices"])
		_add_all(edges, own["edges"])
		_add_all(faces, own["faces"])
		layers[f.layer] = true

	var none := PackedInt32Array()
	var out_verts := none
	var out_edges := none
	var out_faces := none
	var out_lines := none
	match mode:
		EditTool.Mode.VERTEX:
			out_verts = PackedInt32Array(verts.keys())
		EditTool.Mode.EDGE, EditTool.Mode.CURVE:
			out_edges = PackedInt32Array(edges.keys())
		EditTool.Mode.FACE:
			out_faces = PackedInt32Array(faces.keys())
			out_lines = PackedInt32Array(lines.keys())
		EditTool.Mode.LAYER:
			var lv: Dictionary[int, bool] = {}
			var le: Dictionary[int, bool] = {}
			var lf: Dictionary[int, bool] = {}
			for lid in layers:
				var comp := TopologyQueries.layer_component(doc, lid)
				_add_all(lv, comp["vertices"])
				_add_all(le, comp["edges"])
				_add_all(lf, comp["faces"])
			out_verts = PackedInt32Array(lv.keys())
			out_edges = PackedInt32Array(le.keys())
			out_faces = PackedInt32Array(lf.keys())
		_:
			out_verts = PackedInt32Array(verts.keys())
			out_edges = PackedInt32Array(edges.keys())
			out_faces = PackedInt32Array(faces.keys())
			out_lines = PackedInt32Array(lines.keys())
	var focus_arr: Array[int] = []
	focus_arr.assign(focus.keys())
	return {"focus": focus_arr, "vertices": out_verts, "edges": out_edges, "faces": out_faces,
		"lines": out_lines}


static func _add_all(into: Dictionary[int, bool], ids: Array) -> void:
	for id in ids:
		into[int(id)] = true
