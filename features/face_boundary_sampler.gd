class_name FaceBoundarySampler
extends RefCounted
## Pure AssetDocument -> closed polygon polylines, grid-cell space, one per visible face across
## every visible layer (walks each loop via doc.edges.find_between + EdgeData.sample), for
## PolygonSdf to run distance math directly against.

const CURVE_STEPS := 12

## One polygon per visible face, in document order. A loop side with no matching edge (shouldn't
## happen for app-authored shapes) falls back to a straight segment.
static func polygons(doc: AssetDocument) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for f in _visible_faces(doc):
		out.append(face_polygon(doc, f))
	return out


## Hand-painted-texture recipe links, same order/indices as polygons() — -1 for a face with no
## link. Lets a caller (AtlasExportCoordinator) know which faces need a real baked pattern instead
## of their flat fill.
static func pattern_recipe_ids(doc: AssetDocument) -> Array[int]:
	var out: Array[int] = []
	for f in _visible_faces(doc):
		out.append(f.pattern_recipe)
	return out


## Shared iteration order behind polygons()/pattern_recipe_ids() — every visible face across every visible
## layer, in document order. Also skips a per-shape-hidden face (`FaceData.hidden`) — see CLAUDE.md
## "Per-shape hide" (2026-08-17: hidden shapes now excluded from export/bake, not just the canvas).
static func _visible_faces(doc: AssetDocument) -> Array[FaceData]:
	var out: Array[FaceData] = []
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			var f := doc.faces.get_face(fid)
			if f != null and not f.hidden:
				out.append(f)
	return out


## `f`'s curved boundary, world (grid-cell) space -- public so callers outside baking (e.g.
## PaintApply's gradient default-axis bbox) can size against the true rendered curve bulge instead
## of the straight vertex loop. `flatness` > 0 (grid cells) samples each curved edge ADAPTIVELY, to
## within that distance of the true curve (Bezier.cubic_steps/quad_steps, the one flatness rule) --
## LayerOutline's 1px rim would otherwise trace CURVE_STEPS' chord sag on a big bow, or pay 4x the
## points everywhere for a fixed higher count. 0 keeps the frozen CURVE_STEPS the bake relies on.
static func face_polygon(doc: AssetDocument, f: FaceData, flatness: float = 0.0) -> PackedVector2Array:
	return loop_polygon(doc, f.loop, flatness)


## Every hole ring of `f`, sampled like `face_polygon` (same flatness rule), in `f.holes` order.
static func hole_polygons(doc: AssetDocument, f: FaceData, flatness: float = 0.0) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for ring in f.holes:
		out.append(loop_polygon(doc, ring, flatness))
	return out


## `face_polygon` for a bare vertex loop -- a loop no face holds yet (a planned merge's ring). A side
## with no edge between its two vertices samples straight, unless `via` names the side it will be a copy
## of (side -> source side, the same two positions): ShapeGrow's ring runs along edges it has yet to mint.
static func loop_polygon(doc: AssetDocument, loop: PackedInt32Array, flatness: float = 0.0,
		via: Dictionary[Vector2i, Vector2i] = {}) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := loop.size()
	for i in n:
		var ends := Vector2i(int(loop[i]), int(loop[(i + 1) % n]))
		var src: Vector2i = via.get(ends, ends)
		var seg := _edge_segment(doc, src.x, src.y, flatness)
		for j in seg.size():
			if i > 0 and j == 0:
				continue  # shared with the previous segment's last point
			pts.append(seg[j])
	# The final segment's last point closes the loop back onto pts[0] — callers (Geometry2D,
	# PolygonSdf) already treat the point list as implicitly closed, so drop the duplicate.
	if pts.size() > 1 and pts[0] == pts[pts.size() - 1]:
		pts.resize(pts.size() - 1)
	return pts


## `f`'s boundary one loop SIDE at a time: element i runs loop[i] -> loop[i + 1], in loop-walk order,
## sharing its endpoints with its neighbours -- `face_polygon` before the sides are joined. For a caller
## that must know WHICH side a crossing is on (FitCanvas's snap repair).
static func face_sides(doc: AssetDocument, f: FaceData, flatness: float = 0.0) -> Array[PackedVector2Array]:
	return ring_sides(doc, f.loop, flatness)


## `face_sides` for any one ring (a hole ring, or a bare loop).
static func ring_sides(doc: AssetDocument, ring: PackedInt32Array, flatness: float = 0.0) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	var n := ring.size()
	for i in n:
		out.append(_edge_segment(doc, int(ring[i]), int(ring[(i + 1) % n]), flatness))
	return out


## One side of a loop, `va` -> `vb` -- a single `face_sides` element, for a caller re-sampling only the
## sides a moved vertex touches.
static func side(doc: AssetDocument, va: int, vb: int, flatness: float = 0.0) -> PackedVector2Array:
	return _edge_segment(doc, va, vb, flatness)


## `l`'s curved OPEN polyline, world (grid-cell) space -- `face_polygon`'s open-chain twin, sharing
## its `_edge_segment` walk. Two differences from `face_polygon`: walks `chain.size() - 1` pairs (no
## wraparound -- a Line is never closed) and KEEPS the final point (`face_polygon` drops it because a
## closed polygon is implicitly closed; an open path's last point is real geometry the caller needs).
static func line_polyline(doc: AssetDocument, l: LineData, flatness: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := l.chain.size()
	for i in n - 1:
		var va := int(l.chain[i])
		var vb := int(l.chain[i + 1])
		var seg := _edge_segment(doc, va, vb, flatness)
		for j in seg.size():
			if i > 0 and j == 0:
				continue  # shared with the previous segment's last point
			pts.append(seg[j])
	return pts


## Sample of the edge between `va`/`vb`, in loop-walk order. EdgeData.sample always expects its
## `pa`/`pb` args in the edge's own canonical a/b order (curve handles are anchored per-endpoint) —
## so this samples canonically and reverses the point list afterward when the loop walks it
## backwards, rather than trying to re-derive a backwards curve (a plain array reversal traces the
## exact same geometry, just listed tail-first, which is all a flat point set needs).
static func _edge_segment(doc: AssetDocument, va: int, vb: int, flatness: float = 0.0) -> PackedVector2Array:
	var pa := Vector2(doc.vertices.get_pos(va))
	var pb := Vector2(doc.vertices.get_pos(vb))
	var eid := doc.edges.find_between(va, vb)
	if eid == -1:
		return PackedVector2Array([pa, pb])
	var e := doc.edges.get_edge(eid)
	var e_pa := Vector2(doc.vertices.get_pos(e.a))
	var e_pb := Vector2(doc.vertices.get_pos(e.b))
	var steps := CURVE_STEPS
	if flatness > 0.0 and e.is_curved():
		var c := e.abs_controls(e_pa, e_pb)
		steps = Bezier.quad_steps(e_pa, c[0], e_pb, 1.0, flatness) if c.size() == 1 \
			else Bezier.cubic_steps(e_pa, c[0], c[1], e_pb, 1.0, flatness)
	var seg := e.sample(e_pa, e_pb, steps)
	if va != e.a:
		seg = _reversed(seg)
	return seg


static func _reversed(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	var n := pts.size()
	for i in n:
		out[i] = pts[n - 1 - i]
	return out
