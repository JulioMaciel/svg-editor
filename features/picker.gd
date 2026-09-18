class_name Picker
extends RefCounted
## Pure screen-space hit-testing over an AssetDocument. Returns the entity near a screen point as
## {"kind": SelectionModel.Kind, "id": int} (or kind == NONE). `pick` uses vertex > edge > face
## priority; `pick_for_mode` narrows targets per edit mode. Visibility is answered by
## `TopologyOps.face_visible`/`edge_visible`/`vertex_visible` — the same predicates the selection
## paths use, so what can be clicked and what can be boxed can never drift apart — and this file
## layers only the LOCK checks on top of them. Two consequences worth keeping in mind: an edge that
## bounds faces is pickable only while one of those faces is visible (it draws no stroke of its own,
## so a shape whose face was moved to a hidden layer must not stay clickable through boundary edges
## left behind on a visible one), and a vertex is pickable while any owning edge/face is, since
## vertices are shared/layer-agnostic — a vertex owned ONLY by hidden/locked geometry must never be
## picked, or Shape mode's vertex-first flood (TopologyOps.connected_component) would select a fully
## invisible shape just because it shares a corner with visible geometry nearby (a locked "Group" is
## just a locked sub-layer, see CLAUDE.md "Groups are sub-layers" — covered by the same layer-lock
## check, no separate group check needed). View params (pan/zoom/cell_px) are passed in so it stays
## pure and testable.

const NONE := -1

# Mode values mirror EditTool.Mode (VERTEX=0, EDGE=1, FACE=2, SHAPE=3, CURVE=4, LAYER=5).
const MODE_VERTEX := 0
const MODE_EDGE := 1
const MODE_FACE := 2
const MODE_SHAPE := 3
const MODE_CURVE := 4
const MODE_LAYER := 5

const CURVE_PICK_STEPS := 24  # polyline resolution used to hit-test a curved edge


## `allow` (optional): a `Callable(kind: int, id: int) -> bool` candidate filter, e.g. so a caller
## can restrict picking to a Layers-panel edit-focus scope. Unbound (the default) means no filtering
## — identical to every existing caller's behavior.
static func pick(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, allow: Callable = Callable()) -> Dictionary:
	var v := nearest_vertex(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.VERTEX))
	if v != -1:
		return {"kind": SelectionModel.Kind.VERTEX, "id": v}
	var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.EDGE))
	if e != -1:
		return {"kind": SelectionModel.Kind.EDGE, "id": e}
	# A Line's own band draws ABOVE its layer's faces (.claude/docs/LINES.md) -- checked before
	# topmost_face for the same "what's actually on top wins" reasoning, one tier below the shared
	# vertex/edge geometry a Vertex/Edge-mode click still wants priority on.
	var l := nearest_line(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.LINE))
	if l != -1:
		return {"kind": SelectionModel.Kind.LINE, "id": l}
	var f := topmost_face(doc, screen, pan, zoom, cell_px, _bind_kind(allow, SelectionModel.Kind.FACE))
	if f != -1:
		return {"kind": SelectionModel.Kind.FACE, "id": f}
	return {"kind": NONE, "id": -1}


## Binds `kind` into a `(kind, id) -> bool` filter so per-entity-type helpers below only need a
## plain `(id) -> bool` predicate. Passes an invalid Callable through unchanged (no filtering).
static func _bind_kind(allow: Callable, kind: int) -> Callable:
	if not allow.is_valid():
		return allow
	return func(id: int) -> bool: return allow.call(kind, id)


static func pick_for_mode(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, mode: int, allow: Callable = Callable()) -> Dictionary:
	if mode == MODE_VERTEX:
		var v := nearest_vertex(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.VERTEX))
		if v != -1:
			return {"kind": SelectionModel.Kind.VERTEX, "id": v}
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.EDGE))
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		return {"kind": NONE, "id": -1}
	if mode == MODE_EDGE or mode == MODE_CURVE:
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.EDGE))
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		return {"kind": NONE, "id": -1}
	if mode == MODE_FACE:
		var f := topmost_face(doc, screen, pan, zoom, cell_px, _bind_kind(allow, SelectionModel.Kind.FACE))
		if f != -1:
			return {"kind": SelectionModel.Kind.FACE, "id": f}
		return {"kind": NONE, "id": -1}
	if mode == MODE_LAYER:
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, _bind_kind(allow, SelectionModel.Kind.EDGE))
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		var f := topmost_face(doc, screen, pan, zoom, cell_px, _bind_kind(allow, SelectionModel.Kind.FACE))
		if f != -1:
			return {"kind": SelectionModel.Kind.FACE, "id": f}
		return {"kind": NONE, "id": -1}
	return pick(doc, screen, pan, zoom, cell_px, tol, allow)  # SHAPE: any


## Whether `vid` may ever be picked: true for an orphan vertex (no owning edge/face at all -- same
## "always shown" rule CanvasView._vertex_on_visible_layer uses for rendering), or when at least one
## owning edge/face sits on a visible, unlocked layer and isn't itself hidden. False only when EVERY
## owner is hidden/on a hidden-or-locked layer -- see this file's header comment for why that case
## must never be pickable.
static func _vertex_pickable(doc: AssetDocument, vid: int) -> bool:
	var edges := doc.edges.using_vertex(vid)
	var faces := doc.faces.using_vertex(vid)
	if edges.is_empty() and faces.is_empty():
		return true
	for fid in faces:
		var f := doc.faces.get_face(fid)
		if f != null and TopologyOps.face_visible(doc, fid) and not doc.layers.is_locked(f.layer):
			return true
	for eid in edges:
		var e := doc.edges.get_edge(eid)
		if e != null and TopologyOps.edge_visible(doc, eid) and not doc.layers.is_locked(e.layer):
			return true
	return false


static func nearest_vertex(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, allow: Callable = Callable()) -> int:
	var best := -1
	var best_d := tol
	for vid in doc.vertices.ids():
		if not _vertex_pickable(doc, vid):
			continue
		if allow.is_valid() and not allow.call(vid):
			continue
		var p := GridSnapper.world_to_screen(doc.vertices.get_pos(vid), pan, zoom, cell_px)
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = vid
	return best


static func nearest_edge(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, allow: Callable = Callable()) -> int:
	var best := -1
	var best_d := tol
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for eid in doc.edges.ids_in_layer(layer_id):
			var edge := doc.edges.get_edge(eid)
			if edge.hidden:
				continue
			if allow.is_valid() and not allow.call(eid):
				continue
			var d := _dist_to_edge(doc, edge, screen, pan, zoom, cell_px)
			if d > best_d:
				continue
			# TopologyOps.edge_visible walks the edge's owning faces, so it runs only on a candidate
			# that already beat the current best distance -- a handful of times per hover, never once
			# per edge. An invisible candidate simply never becomes best, leaving the search to fall
			# through to the nearest visible edge behind it.
			if not TopologyOps.edge_visible(doc, eid):
				continue
			best_d = d
			best = eid
	return best


## `nearest_edge`'s own shape, for a whole Line as a unit (.claude/docs/LINES.md) rather than its
## individual chain vertices/edges -- a hit is the cursor's distance to the STROKE BAND, not the bare
## chain, so a wide Line is easier to click than its thin skeleton: `stroke_width * 0.5` (world units,
## converted to screen px the same way GridSnapper.world_to_screen scales any other length) is added
## to the polyline distance tolerance. A hidden Line, or one on a hidden/locked layer, is never a
## candidate at all -- same as nearest_edge's own layer/hidden gates.
static func nearest_line(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, allow: Callable = Callable()) -> int:
	var best := -1
	var best_d := tol  # tracked as distance PAST the band's own edge, so a wider band competes fairly
	var unit := cell_px * zoom
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for lid in doc.lines.ids_in_layer(layer_id):
			var l := doc.lines.get_line(lid)
			if l == null or l.hidden or not l.has_stroke():
				continue
			if allow.is_valid() and not allow.call(lid):
				continue
			var half_width_px := l.stroke_width * 0.5 * unit
			var d := maxf(0.0, _dist_to_line(doc, l, screen, pan, zoom, cell_px) - half_width_px)
			if d > best_d:
				continue
			best_d = d
			best = lid
	return best


## Distance from `screen` to `l`'s sampled polyline -- `_dist_to_edge`'s curved-segment loop, over
## FaceBoundarySampler.line_polyline's own already-chain-walked world points.
static func _dist_to_line(doc: AssetDocument, l: LineData, screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> float:
	var pts := FaceBoundarySampler.line_polyline(doc, l)
	if pts.size() < 2:
		return INF
	var best := INF
	for i in pts.size() - 1:
		var a := GridSnapper.world_to_screen(pts[i], pan, zoom, cell_px)
		var b := GridSnapper.world_to_screen(pts[i + 1], pan, zoom, cell_px)
		best = minf(best, _dist_to_segment(screen, a, b))
	return best


## Distance from `screen` to edge `e`: a straight chord, or — for a curved edge — the nearest
## segment of its sampled polyline (so hover/click hit-tests follow the bow, not the chord).
static func _dist_to_edge(doc: AssetDocument, e: EdgeData, screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> float:
	var pa := Vector2(doc.vertices.get_pos(e.a))
	var pb := Vector2(doc.vertices.get_pos(e.b))
	if not e.is_curved():
		var a := GridSnapper.world_to_screen(pa, pan, zoom, cell_px)
		var b := GridSnapper.world_to_screen(pb, pan, zoom, cell_px)
		return _dist_to_segment(screen, a, b)
	var pts := e.sample(pa, pb, CURVE_PICK_STEPS)
	var best := INF
	for i in pts.size() - 1:
		var a := GridSnapper.world_to_screen(pts[i], pan, zoom, cell_px)
		var b := GridSnapper.world_to_screen(pts[i + 1], pan, zoom, cell_px)
		best = minf(best, _dist_to_segment(screen, a, b))
	return best


## Nearest curve handle among `scope_edge_ids` within `tol` screen px, or
## `{"edge_id": -1, "handle_idx": -1}`. Scoped (not "every edge in the document") because handles
## are only meant to be grabbable on the hovered/selected edge — otherwise a handle from a curve
## elsewhere on the canvas could steal a click meant for something else. Includes straight edges
## (their one "handle" is the chord midpoint) so a quick-bend drag can start one.
static func nearest_curve_handle(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, scope_edge_ids: Array[int]) -> Dictionary:
	var best_d := tol
	var best := {"edge_id": -1, "handle_idx": -1}
	for eid in scope_edge_ids:
		var e := doc.edges.get_edge(eid)
		if e == null:
			continue
		var pa := Vector2(doc.vertices.get_pos(e.a))
		var pb := Vector2(doc.vertices.get_pos(e.b))
		var pts := e.handle_points(pa, pb)
		for i in pts.size():
			var p := GridSnapper.world_to_screen(pts[i], pan, zoom, cell_px)
			var d := p.distance_to(screen)
			if d <= best_d:
				best_d = d
				best = {"edge_id": eid, "handle_idx": i}
	return best


## Nearest gradient axis handle (p0/p1) of `face_id`'s FaceGradient within `tol` screen px, or
## `{"handle_idx": -1}`. Scoped to a single face — the Paint tool only ever shows one face's
## gradient handles at a time, unlike Curve mode's multi-edge scope.
static func nearest_gradient_handle(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, face_id: int) -> Dictionary:
	var f := doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		return {"handle_idx": -1}
	var best_d := tol
	var best := {"handle_idx": -1}
	var pts := f.gradient.handle_points()
	for i in pts.size():
		var p := GridSnapper.world_to_screen(pts[i], pan, zoom, cell_px)
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = {"handle_idx": i}
	return best


## Disambiguation fallback for a normal pick() miss: scans EVERY face/edge in the whole document,
## ignoring hidden/locked-layer filters entirely (ordinary pick() skips those on purpose), and
## returns a hit only if exactly one candidate touches `screen` -- an unambiguous
## single shape is obviously the target regardless of what's currently selected in the Layers panel
## or whether it happens to be locked/hidden. Two or more candidates (genuine ambiguity) or zero
## both return NONE, same as a normal miss.
static func pick_sole_shape(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> Dictionary:
	var hits: Array[Dictionary] = []
	for layer_id in doc.layers.order():
		for fid in doc.faces.ids_in_layer(layer_id):
			var face := doc.faces.get_face(fid)
			if _point_in_face(doc, face, screen, pan, zoom, cell_px):
				hits.append({"kind": SelectionModel.Kind.FACE, "id": fid})
		for eid in doc.edges.ids_in_layer(layer_id):
			var edge := doc.edges.get_edge(eid)
			if _dist_to_edge(doc, edge, screen, pan, zoom, cell_px) <= tol:
				hits.append({"kind": SelectionModel.Kind.EDGE, "id": eid})
	if hits.size() == 1:
		return hits[0]
	return {"kind": NONE, "id": -1}


## Hole-aware (the same `TopologyOps.cutting_holes_by_parent` set the canvas cuts and the bake
## subtracts): a CUTTING hole face is never picked -- it paints nothing -- and a point inside one of
## a face's cutting holes is not a hit on that face, so the click falls through to whatever actually
## shows there. Without it a hole selected itself and swallowed every click on what showed through
## it -- e.g. a Layer Border's enclosed-gap hole sitting over another layer's art
## (.claude/docs/LAYER_BORDERS.md). The hole polygons are only tested for a face already hit.
static func topmost_face(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, allow: Callable = Callable()) -> int:
	var cutting := TopologyOps.cutting_holes_by_parent(doc)
	var cutting_ids: Dictionary[int, bool] = {}
	for parent in cutting:
		for hid in (cutting[parent] as Array):
			cutting_ids[int(hid)] = true
	var hit := -1
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			if cutting_ids.has(fid):
				continue
			var face := doc.faces.get_face(fid)
			if face.hidden:
				continue
			if allow.is_valid() and not allow.call(fid):
				continue
			if not _point_in_face(doc, face, screen, pan, zoom, cell_px):
				continue
			if cutting.has(fid) and _point_in_any_hole(doc, cutting[fid], screen, pan, zoom, cell_px):
				continue
			hit = fid  # later layers are higher z -> topmost wins
	return hit


static func _point_in_any_hole(doc: AssetDocument, hole_ids: Array, screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> bool:
	for hid in hole_ids:
		var hf := doc.faces.get_face(int(hid))
		if hf != null and _point_in_face(doc, hf, screen, pan, zoom, cell_px):
			return true
	return false


static func _dist_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len2 := ab.length_squared()
	if len2 == 0.0:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


static func _point_in_face(doc: AssetDocument, f: FaceData, screen: Vector2, pan: Vector2, zoom: float, cell_px: float) -> bool:
	var poly := _face_screen_points(doc, f, pan, zoom, cell_px)
	if poly.size() < 3:
		return false
	return Geometry2D.is_point_in_polygon(screen, poly)


## Screen-space boundary of face `f`: straight loop corners, or — when `doc.curved_faces` is on,
## same as what's actually rendered — its boundary walked edge-by-edge so a curved side's bulge is
## hit-testable too. Was previously always-straight, missing clicks in a curved side's bulge that
## sits outside the straight loop polygon entirely (mirrors CanvasView._curved_face_points, world-
## space instead of screen-space input).
static func _face_screen_points(doc: AssetDocument, f: FaceData, pan: Vector2, zoom: float, cell_px: float) -> PackedVector2Array:
	if not doc.curved_faces:
		var straight := PackedVector2Array()
		for vid in f.loop:
			straight.append(GridSnapper.world_to_screen(doc.vertices.get_pos(vid), pan, zoom, cell_px))
		return straight
	var n := f.loop.size()
	var out := PackedVector2Array()
	for i in n:
		var va := int(f.loop[i])
		var vb := int(f.loop[(i + 1) % n])
		var pa := Vector2(doc.vertices.get_pos(va))
		var pb := Vector2(doc.vertices.get_pos(vb))
		var eid := doc.edges.find_between(va, vb)
		var seg: PackedVector2Array
		if eid == -1:
			seg = PackedVector2Array([pa, pb])
		else:
			var e := doc.edges.get_edge(eid)
			var e_pa := Vector2(doc.vertices.get_pos(e.a))
			var e_pb := Vector2(doc.vertices.get_pos(e.b))
			seg = e.sample(e_pa, e_pb, CURVE_PICK_STEPS)
			if e.a != va:
				seg.reverse()
		var start_idx := 1 if not out.is_empty() else 0
		var end_idx := seg.size() - 1 if i == n - 1 else seg.size()
		for k in range(start_idx, end_idx):
			out.append(GridSnapper.world_to_screen(seg[k], pan, zoom, cell_px))
	return out
