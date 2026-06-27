class_name Picker
extends RefCounted
## Pure screen-space hit-testing over an AssetDocument. Returns the entity near a screen point as
## {"kind": SelectionModel.Kind, "id": int} (or kind == NONE). `pick` uses vertex > edge > face
## priority; `pick_for_mode` narrows targets per edit mode. Only visible layers are considered for
## edges/faces; vertices are shared/layer-agnostic so always pickable. Locked layers are skipped the
## same way hidden ones are — vertices stay pickable since a shared vertex can belong to other,
## unlocked shapes too. View params (pan/zoom/cell_px) are passed in so it stays pure and testable.

const NONE := -1

# Mode values mirror EditTool.Mode (VERTEX=0, EDGE=1, FACE=2, SHAPE=3).
const MODE_VERTEX := 0
const MODE_EDGE := 1
const MODE_FACE := 2
const MODE_SHAPE := 3


static func pick(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> Dictionary:
	var v := nearest_vertex(doc, screen, pan, zoom, cell_px, tol)
	if v != -1:
		return {"kind": SelectionModel.Kind.VERTEX, "id": v}
	var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol)
	if e != -1:
		return {"kind": SelectionModel.Kind.EDGE, "id": e}
	var f := topmost_face(doc, screen, pan, zoom, cell_px)
	if f != -1:
		return {"kind": SelectionModel.Kind.FACE, "id": f}
	return {"kind": NONE, "id": -1}


static func pick_for_mode(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, mode: int) -> Dictionary:
	if mode == MODE_VERTEX:
		var v := nearest_vertex(doc, screen, pan, zoom, cell_px, tol)
		if v != -1:
			return {"kind": SelectionModel.Kind.VERTEX, "id": v}
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol)
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		return {"kind": NONE, "id": -1}
	if mode == MODE_EDGE:
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol)
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		return {"kind": NONE, "id": -1}
	if mode == MODE_FACE:
		var f := topmost_face(doc, screen, pan, zoom, cell_px)
		if f != -1:
			return {"kind": SelectionModel.Kind.FACE, "id": f}
		return {"kind": NONE, "id": -1}
	return pick(doc, screen, pan, zoom, cell_px, tol)  # SHAPE: any


static func nearest_vertex(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> int:
	var best := -1
	var best_d := tol
	for vid in doc.vertices.ids():
		var p := GridSnapper.cell_to_screen(doc.vertices.get_pos(vid), pan, zoom, cell_px)
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = vid
	return best


static func nearest_edge(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> int:
	var best := -1
	var best_d := tol
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for eid in doc.edges.ids_in_layer(layer_id):
			var e := doc.edges.get_edge(eid)
			var a := GridSnapper.cell_to_screen(doc.vertices.get_pos(e.a), pan, zoom, cell_px)
			var b := GridSnapper.cell_to_screen(doc.vertices.get_pos(e.b), pan, zoom, cell_px)
			var d := _dist_to_segment(screen, a, b)
			if d <= best_d:
				best_d = d
				best = eid
	return best


static func topmost_face(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> int:
	var hit := -1
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			if _point_in_face(doc, doc.faces.get_face(fid), screen, pan, zoom, cell_px):
				hit = fid  # later layers are higher z -> topmost wins
	return hit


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
