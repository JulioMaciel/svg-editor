class_name Picker
extends RefCounted
## Pure screen-space hit-testing over an AssetDocument. Returns the entity near a screen point as
## {"kind": SelectionModel.Kind, "id": int} (or kind == NONE). `pick` uses vertex > edge > face
## priority; `pick_for_mode` narrows targets per edit mode. Only visible layers are considered for
## edges/faces; vertices are shared/layer-agnostic so always pickable. Locked layers are skipped the
## same way hidden ones are — vertices stay pickable since a shared vertex can belong to other,
## unlocked shapes too. View params (pan/zoom/cell_px) are passed in so it stays pure and testable.
## `mirror_region` (default empty: mirror off) skips slave-side entities (see TopologyOps.is_slave_*)
## so the read-only regenerated half of a Mirror-mode document is never hovered/clicked/selected.

const NONE := -1

# Mode values mirror EditTool.Mode (VERTEX=0, EDGE=1, FACE=2, SHAPE=3, CURVE=4).
const MODE_VERTEX := 0
const MODE_EDGE := 1
const MODE_FACE := 2
const MODE_SHAPE := 3
const MODE_CURVE := 4

const CURVE_PICK_STEPS := 24  # polyline resolution used to hit-test a curved edge
const GRADIENT_STOP_OFFSET_PX := 20.0  # perpendicular nudge so a stop at offset 0/1 never
	# coincides on-screen with the p0/p1 axis handle (which would otherwise be ungrabbable) --
	# must stay comfortably bigger than CanvasView.GRADIENT_PICK_TOL (14px) or the nudged stop
	# marker's own hit-test circle would reach back and swallow clicks meant for the raw axis point
const SUN_ARROW_LEN_CELLS := 3.0  # world-space length of a SUN light's direction arrow -- shared
	# by hit-testing (nearest_light_handle) and CanvasView's drawing, so what's drawn is what's hit

enum LightHandle { NONE = -1, MOVE = 0, RESIZE_INNER = 1, RESIZE_OUTER = 2, ROTATE = 3 }


static func pick(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, mirror_region: Rect2i = Rect2i()) -> Dictionary:
	var v := nearest_vertex(doc, screen, pan, zoom, cell_px, tol, mirror_region)
	if v != -1:
		return {"kind": SelectionModel.Kind.VERTEX, "id": v}
	var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, mirror_region)
	if e != -1:
		return {"kind": SelectionModel.Kind.EDGE, "id": e}
	var f := topmost_face(doc, screen, pan, zoom, cell_px, mirror_region)
	if f != -1:
		return {"kind": SelectionModel.Kind.FACE, "id": f}
	return {"kind": NONE, "id": -1}


static func pick_for_mode(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, mode: int, mirror_region: Rect2i = Rect2i()) -> Dictionary:
	if mode == MODE_VERTEX:
		var v := nearest_vertex(doc, screen, pan, zoom, cell_px, tol, mirror_region)
		if v != -1:
			return {"kind": SelectionModel.Kind.VERTEX, "id": v}
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, mirror_region)
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		return {"kind": NONE, "id": -1}
	if mode == MODE_EDGE or mode == MODE_CURVE:
		var e := nearest_edge(doc, screen, pan, zoom, cell_px, tol, mirror_region)
		if e != -1:
			return {"kind": SelectionModel.Kind.EDGE, "id": e}
		return {"kind": NONE, "id": -1}
	if mode == MODE_FACE:
		var f := topmost_face(doc, screen, pan, zoom, cell_px, mirror_region)
		if f != -1:
			return {"kind": SelectionModel.Kind.FACE, "id": f}
		return {"kind": NONE, "id": -1}
	return pick(doc, screen, pan, zoom, cell_px, tol, mirror_region)  # SHAPE: any


static func nearest_vertex(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, mirror_region: Rect2i = Rect2i()) -> int:
	var best := -1
	var best_d := tol
	for vid in doc.vertices.ids():
		if TopologyOps.is_region_valid(mirror_region) and TopologyOps.is_slave_vertex(doc, vid, true, mirror_region):
			continue
		var p := GridSnapper.cell_to_screen(doc.vertices.get_pos(vid), pan, zoom, cell_px)
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = vid
	return best


static func nearest_edge(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, mirror_region: Rect2i = Rect2i()) -> int:
	var best := -1
	var best_d := tol
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for eid in doc.edges.ids_in_layer(layer_id):
			if TopologyOps.is_region_valid(mirror_region) and TopologyOps.is_slave_edge(doc, eid, true, mirror_region):
				continue
			var d := _dist_to_edge(doc, doc.edges.get_edge(eid), screen, pan, zoom, cell_px)
			if d <= best_d:
				best_d = d
				best = eid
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


## Screen position of each of `face_id`'s gradient stops, nudged GRADIENT_STOP_OFFSET_PX along the
## screen-space normal perpendicular to the p0->p1 axis — so a stop sitting at offset 0.0/1.0 (the
## common default) never occupies the exact same screen point as the axis endpoint handle. Shared
## by `nearest_gradient_stop` (hit-test) and CanvasView's drawing, so what's drawn is what's hit.
static func gradient_stop_screen_points(doc: AssetDocument, pan: Vector2, zoom: float, cell_px: float, face_id: int) -> PackedVector2Array:
	var f := doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		return PackedVector2Array()
	var fg := f.gradient
	var a := GridSnapper.world_to_screen(fg.p0, pan, zoom, cell_px)
	var b := GridSnapper.world_to_screen(fg.p1, pan, zoom, cell_px)
	var dir := b - a
	var normal := Vector2(-dir.y, dir.x).normalized() if dir.length_squared() > 0.0001 else Vector2(0, -1)
	var out := PackedVector2Array()
	for world in fg.stop_points():
		out.append(GridSnapper.world_to_screen(world, pan, zoom, cell_px) + normal * GRADIENT_STOP_OFFSET_PX)
	return out


## Nearest gradient stop marker of `face_id` within `tol` screen px, or `{"stop_idx": -1}`. Scoped
## to a single face, like `nearest_gradient_handle`.
static func nearest_gradient_stop(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, face_id: int) -> Dictionary:
	var best_d := tol
	var best := {"stop_idx": -1}
	var pts := gradient_stop_screen_points(doc, pan, zoom, cell_px, face_id)
	for i in pts.size():
		var d := pts[i].distance_to(screen)
		if d <= best_d:
			best_d = d
			best = {"stop_idx": i}
	return best


## Whether `screen` lands within `tol` px of `face_id`'s gradient axis chord (the raw p0-p1
## segment, not the stop markers' nudged positions) — used to add a new stop by clicking empty
## space on the line. Returns `{"hit": bool, "t": float}`; `t` is computed in screen space (valid
## since pan/zoom is a uniform affine map, so screen-space t == world-space t) and is what
## `FaceGradient.add_stop`/`point_at` expect.
static func gradient_axis_hit(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float, face_id: int) -> Dictionary:
	var f := doc.faces.get_face(face_id)
	if f == null or f.gradient == null:
		return {"hit": false, "t": 0.0}
	var fg := f.gradient
	var a := GridSnapper.world_to_screen(fg.p0, pan, zoom, cell_px)
	var b := GridSnapper.world_to_screen(fg.p1, pan, zoom, cell_px)
	if _dist_to_segment(screen, a, b) > tol:
		return {"hit": false, "t": 0.0}
	var ab := b - a
	var len2 := ab.length_squared()
	var t := 0.0 if len2 < 0.0000001 else clampf((screen - a).dot(ab) / len2, 0.0, 1.0)
	return {"hit": true, "t": t}


## World-space position a light's on-canvas anchor sits at: POINT uses its own stored `position`;
## SUN has none (infinite distance) -- its anchor is *derived*, the doc's own content-bbox center,
## purely a "where to draw/grab the direction arrow" concern, never persisted (same "guide, not
## authored data" idiom as FaceGradient's p0/p1).
static func light_anchor(doc: AssetDocument, light: LightData) -> Vector2:
	if light.kind == LightData.Kind.SUN:
		var b := ExportBounds.compute(doc)
		return Vector2(b.position) + Vector2(b.size) * 0.5
	return light.position


## Nearest light (any kind) whose anchor dot is within `tol` screen px, or -1 -- lets a click
## reselect a different light than whichever currently has full handles shown.
static func nearest_light_anchor(doc: AssetDocument, lights: Array[LightData], screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> int:
	var best := -1
	var best_d := tol
	for l in lights:
		var p := GridSnapper.world_to_screen(light_anchor(doc, l), pan, zoom, cell_px)
		var d := p.distance_to(screen)
		if d <= best_d:
			best_d = d
			best = l.id
	return best


## Nearest handle on `light`'s own on-canvas gizmo within `tol` screen px, or LightHandle.NONE.
## Scoped to a single light, like nearest_gradient_handle is scoped to a single face: POINT tests
## its own anchor (MOVE) then its inner/outer radius rings; SUN tests its direction arrow's tip
## (ROTATE) -- it has no anchor of its own to move.
static func nearest_light_handle(doc: AssetDocument, light: LightData, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, tol: float) -> int:
	var anchor := light_anchor(doc, light)
	var anchor_screen := GridSnapper.world_to_screen(anchor, pan, zoom, cell_px)
	if light.kind == LightData.Kind.POINT:
		if anchor_screen.distance_to(screen) <= tol:
			return LightHandle.MOVE
		var unit := cell_px * zoom
		var d := anchor_screen.distance_to(screen)
		if absf(d - light.outer_radius * unit) <= tol:
			return LightHandle.RESIZE_OUTER
		if absf(d - light.inner_radius * unit) <= tol:
			return LightHandle.RESIZE_INNER
		return LightHandle.NONE
	var tip := anchor + Vector2.from_angle(light.direction) * SUN_ARROW_LEN_CELLS
	var tip_screen := GridSnapper.world_to_screen(tip, pan, zoom, cell_px)
	return LightHandle.ROTATE if tip_screen.distance_to(screen) <= tol else LightHandle.NONE


static func topmost_face(doc: AssetDocument, screen: Vector2, pan: Vector2, zoom: float, cell_px: float, mirror_region: Rect2i = Rect2i()) -> int:
	var hit := -1
	for layer_id in doc.layers.order():
		if not doc.layers.is_visible(layer_id) or doc.layers.is_locked(layer_id):
			continue
		for fid in doc.faces.ids_in_layer(layer_id):
			if TopologyOps.is_region_valid(mirror_region) and TopologyOps.is_slave_face(doc, fid, true, mirror_region):
				continue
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
