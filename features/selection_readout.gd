class_name SelectionReadout
extends RefCounted
## The status line's selection text: what is selected by kind plus the size of its bounding box in grid cells,
## e.g. "3 shapes · 2 vtx · 4.2×3.0". Pure; the shell pushes it into `StatusBar.set_selection_text`.

## Past this many ids the bounds walk is skipped (the kind counts alone are shown) so a select-all stays instant.
const BOUNDS_ID_CAP := 20000


static func text(sel: SelectionModel, doc: AssetDocument) -> String:
	var faces: Array[int] = sel.of_kind(SelectionModel.Kind.FACE)
	var edges: Array[int] = sel.of_kind(SelectionModel.Kind.EDGE)
	var verts: Array[int] = sel.of_kind(SelectionModel.Kind.VERTEX)
	var lines: Array[int] = sel.of_kind(SelectionModel.Kind.LINE)
	var parts: PackedStringArray = []
	if not faces.is_empty():
		parts.append("%d shape%s" % [faces.size(), "" if faces.size() == 1 else "s"])
	if not lines.is_empty():
		parts.append("%d line%s" % [lines.size(), "" if lines.size() == 1 else "s"])
	if not edges.is_empty():
		parts.append("%d edge%s" % [edges.size(), "" if edges.size() == 1 else "s"])
	if not verts.is_empty():
		parts.append("%d vtx" % verts.size())
	if parts.is_empty():
		return "0"
	if doc != null and faces.size() + edges.size() + verts.size() <= BOUNDS_ID_CAP:
		var box: Rect2 = _bounds(doc, faces, edges, verts)
		if box.size != Vector2.ZERO:
			parts.append("%.1f×%.1f" % [box.size.x, box.size.y])
	return " · ".join(parts)


static func _bounds(doc: AssetDocument, faces: Array[int], edges: Array[int], verts: Array[int]) -> Rect2:
	var pts: PackedVector2Array = []
	for id in verts:
		if doc.vertices.has(id):
			pts.append(doc.vertices.get_pos(id))
	for id in edges:
		var e: EdgeData = doc.edges.get_edge(id)
		if e != null:
			pts.append(doc.vertices.get_pos(e.a))
			pts.append(doc.vertices.get_pos(e.b))
	for id in faces:
		var f: FaceData = doc.faces.get_face(id)
		if f != null:
			for vid in f.loop:
				pts.append(doc.vertices.get_pos(vid))
	return PolyMath.bounds(pts)
