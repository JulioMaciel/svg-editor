class_name ViewCurveSampler
extends RefCounted
## The world-space (grid cell) polylines the canvas draws a face / hole / Line / edge boundary with: the
## corners straight, or every side walked edge by edge with curves sampled at a screen `unit` (px per
## cell). Pure statics -- `CanvasView` owns the sticky quantized unit these are sampled against
## (`_quantized_unit`) and the caches keyed on it. .claude/docs/CANVAS_PERFORMANCE.md

const FLATNESS_PX := 0.2  # max screen-px deviation a sampled curve may have from the true bezier -- see steps()
const STEPS_MIN := 3
const STEPS_MAX := 64


## One ring of a face (its outer `loop` or a hole): the corners straight, or the boundary walked edge by edge.
## Walks the ring's sides, sampling each side's boundary edge (straight chord if none is found) in the
## ring's own direction, and concatenates them into one OPEN polyline -- N corner-equivalent points, no
## closing duplicate (`_draw_faces` closes it when drawing an outline, and the fill's triangulation
## auto-closes it). Consecutive sides share their joining vertex, so each side after the first skips its
## first sampled point; the last side additionally skips its last (which is ring[0], already emitted).
static func ring_points(doc: AssetDocument, ring: PackedInt32Array, unit: float) -> PackedVector2Array:
	if not doc.curved_faces:
		var pts := PackedVector2Array()
		for vid in ring:
			pts.append(Vector2(doc.vertices.get_pos(vid)))
		return pts
	var n := ring.size()
	var out := PackedVector2Array()
	for i in n:
		var va := int(ring[i])
		var vb := int(ring[(i + 1) % n])
		var eid := doc.edges.find_between(va, vb)
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([Vector2(doc.vertices.get_pos(va)), Vector2(doc.vertices.get_pos(vb))])
		else:
			var e := doc.edges.get_edge(eid)
			seg = edge_points(doc, e, unit)
			if e.a != va:
				seg.reverse()
		var start_idx := 1 if not out.is_empty() else 0
		var end_idx := seg.size() - 1 if i == n - 1 else seg.size()
		for k in range(start_idx, end_idx):
			out.append(seg[k])
	return out


## `ring_points` for every hole ring of `f` (HOLES.md), in `f.holes` order -- empty for a hole-free face.
static func hole_points(doc: AssetDocument, f: FaceData, unit: float) -> Array[PackedVector2Array]:
	var out: Array[PackedVector2Array] = []
	for hole in f.holes:
		out.append(ring_points(doc, hole, unit))
	return out


## `ring_points`' open-chain twin, for a Line (.claude/docs/LINES.md): `chain.size() - 1` pairs, no wraparound.
static func line_points(doc: AssetDocument, l: LineData, unit: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	if not doc.curved_faces:
		for vid in l.chain:
			out.append(Vector2(doc.vertices.get_pos(vid)))
		return out
	var n := l.chain.size()
	for i in n - 1:
		var va := int(l.chain[i])
		var vb := int(l.chain[i + 1])
		var eid := doc.edges.find_between(va, vb)
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([Vector2(doc.vertices.get_pos(va)), Vector2(doc.vertices.get_pos(vb))])
		else:
			var e := doc.edges.get_edge(eid)
			seg = edge_points(doc, e, unit)
			if e.a != va:
				seg.reverse()
		var start_idx := 1 if not out.is_empty() else 0
		for k in range(start_idx, seg.size()):
			out.append(seg[k])
	return out


## World/grid-cell-space points approximating edge `e`'s path -- `[pa, pb]` for STRAIGHT, an
## adaptively-sampled curve otherwise (see `steps`). An edge has no outline of its own to draw with these
## points; they are the curved-face-boundary samples.
static func edge_points(doc: AssetDocument, e: EdgeData, unit: float) -> PackedVector2Array:
	var pa := Vector2(doc.vertices.get_pos(e.a))
	var pb := Vector2(doc.vertices.get_pos(e.b))
	if not e.is_curved():
		return PackedVector2Array([pa, pb])
	return e.sample(pa, pb, steps(e, pa, pb, unit))


## How many segments `e`'s bezier needs to look smooth at `unit` px per cell. Driven by the curve's own
## FLATNESS, not by its chord length: the error of an n-segment polyline approximation of a bezier is
## bounded by max|B''| / (8n^2), and max|B''| is constant (2*|pa - 2c + pb|) for a QUAD and 6*max of the
## two second differences for a CUBIC -- so a barely-bowed edge needs a handful of segments no matter how
## long or how zoomed-in it is. Sampled against the quantized unit rather than live zoom so an ordinary
## wheel notch doesn't change the answer and invalidate every cached face polygon.
static func steps(e: EdgeData, pa: Vector2, pb: Vector2, unit: float) -> int:
	var c := e.abs_controls(pa, pb)
	var accel := 0.0
	if e.curve == EdgeData.CurveKind.QUAD and c.size() == 1:
		accel = 2.0 * (pa - 2.0 * c[0] + pb).length()
	elif c.size() == 2:
		accel = 6.0 * maxf((pa - 2.0 * c[0] + c[1]).length(), (c[0] - 2.0 * c[1] + pb).length())
	else:
		return STEPS_MIN
	accel *= unit
	return clampi(int(ceil(sqrt(accel / (8.0 * FLATNESS_PX)))), STEPS_MIN, STEPS_MAX)
