class_name Picker
extends RefCounted
## Pure screen-space hit-testing over an AssetDocument. Returns the topmost entity near a screen
## point, prioritizing vertices, then edges, then faces (only on visible layers; vertices are
## shared/layer-agnostic so always pickable). View params (pan/zoom/cell_px) are passed in so it
## stays pure and testable. Result: {"kind": SelectionModel.Kind, "id": int}, or kind == NONE.

const NONE := -1


static func pick(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> Dictionary:
	var best_v := -1
	var best_vd := tol
	for vid in doc.vertices.ids():
		var p := GridSnapper.cell_to_screen(doc.vertices.get_pos(vid), pan, zoom, cell_px)
		var d := p.distance_to(screen)
		if d <= best_vd:
			best_vd = d
			best_v = vid
	if best_v != -1:
		return {"kind": SelectionModel.Kind.VERTEX, "id": best_v}

	var best_e := -1
	var best_ed := tol
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for eid in doc.edges.ids_in_layer(layer_id):
			var e := doc.edges.get_edge(eid)
			var a := GridSnapper.cell_to_screen(doc.vertices.get_pos(e.a), pan, zoom, cell_px)
			var b := GridSnapper.cell_to_screen(doc.vertices.get_pos(e.b), pan, zoom, cell_px)
			var d := _dist_to_segment(screen, a, b)
			if d <= best_ed:
				best_ed = d
				best_e = eid
	if best_e != -1:
		return {"kind": SelectionModel.Kind.EDGE, "id": best_e}

	var hit_face := -1
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			if _point_in_face(doc, doc.faces.get_face(fid), screen, pan, zoom, cell_px):
				hit_face = fid  # later layers are higher z -> topmost wins
	if hit_face != -1:
		return {"kind": SelectionModel.Kind.FACE, "id": hit_face}

	return {"kind": NONE, "id": -1}


static func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 == 0.0:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _point_in_face(doc: AssetDocument, f: FaceData, screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> bool:
	var poly := PackedVector2Array()
	for vid in f.loop:
		poly.append(GridSnapper.cell_to_screen(doc.vertices.get_pos(vid), pan, zoom, cell_px))
	if poly.size() < 3:
		return false
	return Geometry2D.is_point_in_polygon(screen, poly)
