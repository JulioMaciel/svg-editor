class_name ShapeHighlight
extends RefCounted
## Which Layers-panel shape rows the canvas selection lights -- the geometry half of `LayersPanel._shape_selected`.
## Pure, no UI. See .claude/docs/LAYERS_PANEL.md "Row highlight".
##
## A row is lit when one of its faces is selected or held whole (every vertex, or every edge, of that outline is
## selected), or when it owns a vertex or edge that was picked on its own. A vertex/edge that belongs to a face
## held whole or to a selected Line is NOT a pick of its own: a Shape/Layer-mode selection and every row click carry
## each vertex and edge of what they select, so a neighbour that merely touches one -- a shared corner, a flush
## side -- must not light for it (clicking Shape 1 lit Shapes 4 and 5, 2026-10-02). A lone vertex or edge still lights
## every shape that uses it.

var _doc: AssetDocument
var _faces: Dictionary
var _edges: Dictionary
var _verts: Dictionary
var _lines: Dictionary
var _whole: Dictionary[int, bool] = {}  # face id -> held whole: one answer per face for this selection


## `faces` / `edges` / `verts` / `lines` are the selection's ids as `{id: true}` sets.
func _init(doc: AssetDocument, faces: Dictionary, edges: Dictionary, verts: Dictionary, lines: Dictionary) -> void:
	_doc = doc
	_faces = faces
	_edges = edges
	_verts = verts
	_lines = lines


## Whether the selection lights `shape` -- a `TopologyQueries.layer_shapes` entry (`seed_id`, `member_ids`, `edge_ids`).
func lights(shape: Dictionary) -> bool:
	var seed_id: int = shape["seed_id"]
	var members: Array = shape.get("member_ids", [seed_id])  # every outline of a compound lights its one row
	for member in members:
		if _held_whole(int(member)):
			return true
	if _verts.is_empty() and _edges.is_empty():
		return false
	for member in members:
		var f := _doc.faces.get_face(int(member))
		if f == null:
			continue
		for ring in f.rings():
			for vid in ring:
				if _verts.has(vid) and _vertex_picked(vid):
					return true
	for eid in (shape["edge_ids"] as Array):
		if _edges.has(eid) and _edge_picked(int(eid)):
			return true
	return false


## Whether face `fid` counts as selected whole: it is selected, or every vertex -- or every edge -- of its outline
## is (the shape was picked through its handles: a Vertex/Edge-mode row click, a box select around it).
func _held_whole(fid: int) -> bool:
	if _faces.has(fid):
		return true
	if _verts.is_empty() and _edges.is_empty():
		return false
	if not _whole.has(fid):
		_whole[fid] = _covers_outline(fid)
	return _whole[fid]


func _covers_outline(fid: int) -> bool:
	var f := _doc.faces.get_face(fid)
	if f == null or f.loop.is_empty():
		return false
	if not _verts.is_empty():
		var all_verts := true
		for ring in f.rings():
			for vid in ring:
				if not _verts.has(vid):
					all_verts = false
					break
			if not all_verts:
				break
		if all_verts:
			return true
	if _edges.is_empty():
		return false
	for ring in f.rings():
		var n := ring.size()
		for i in n:
			var eid := _doc.edges.find_between(int(ring[i]), int(ring[(i + 1) % n]))
			if eid == -1 or not _edges.has(eid):
				return false
	return true


## Whether selected vertex `vid` was picked on its own: no face held whole and no selected Line uses it.
func _vertex_picked(vid: int) -> bool:
	for fid in _doc.faces.using_vertex(vid):
		if _held_whole(fid):
			return false
	for lid in _doc.lines.using_vertex(vid):
		if _lines.has(lid):
			return false
	return true


## `_vertex_picked`'s edge twin: no face held whole runs along `eid`, and no selected Line has it in its chain.
func _edge_picked(eid: int) -> bool:
	for fid in TopologyQueries.faces_along_edge(_doc, eid):
		if _held_whole(fid):
			return false
	var e := _doc.edges.get_edge(eid)
	if e != null:
		for lid in _doc.lines.using_vertex(e.a):
			if _lines.has(lid) and TopologyQueries.line_edge_ids(_doc, lid).has(eid):
				return false
	return true
