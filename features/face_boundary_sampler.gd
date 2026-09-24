class_name FaceBoundarySampler
extends RefCounted
## Pure AssetDocument -> closed polygon polylines, grid-cell space, one per visible face across
## every visible layer. Mirrors SvgExporter's loop-walking (same doc.edges.find_between +
## EdgeData.sample idiom used to build the "<path>" boundary for a curved face) but emits raw
## points instead of an SVG string, for PolygonSdf to run distance math directly against.

const CURVE_STEPS := 12

## One polygon per visible face, in document order. A loop side with no matching edge (shouldn't
## happen for app-authored shapes) falls back to a straight segment, mirroring
## SvgExporter._curved_face_svg's own defensive fallback.
static func polygons(doc: AssetDocument) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for f in _visible_faces(doc):
		out.append(face_polygon(doc, f))
	return out


## Fill colors, same order/indices as polygons() — callers zip the two by index (e.g.
## PolygonSdf.bake_color's nearest-face color lookup, which needs "polygon i's color" without
## re-deriving which face i came from).
static func fill_colors(doc: AssetDocument) -> Array[Color]:
	var out: Array[Color] = []
	for f in _visible_faces(doc):
		out.append(f.fill)
	return out


## Hand-painted-texture recipe links, same order/indices as polygons()/fill_colors() — -1 for a
## face with no link. Lets a caller (AtlasExportCoordinator) know which faces need a real baked
## pattern instead of their flat fill_colors() swatch.
static func pattern_recipe_ids(doc: AssetDocument) -> Array[int]:
	var out: Array[int] = []
	for f in _visible_faces(doc):
		out.append(f.pattern_recipe)
	return out


## Shared iteration order behind polygons()/fill_colors() — every visible face across every visible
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
## LayerBorder's 1px rim would otherwise trace CURVE_STEPS' chord sag on a big bow, or pay 4x the
## points everywhere for a fixed higher count. 0 keeps the frozen CURVE_STEPS the bake relies on.
static func face_polygon(doc: AssetDocument, f: FaceData, flatness: float = 0.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := f.loop.size()
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var seg := _edge_segment(doc, va, vb, flatness)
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
	var out: Array[PackedVector2Array] = []
	var n := f.loop.size()
	for i in n:
		out.append(_edge_segment(doc, int(f.loop[i]), int(f.loop[(i + 1) % n]), flatness))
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
