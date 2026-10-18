class_name MoveAlign
extends RefCounted
## EditTool's MOVE-gesture smart align (Figma-style guides): the candidates gathered on the first real drag step, the per-vertex
## magnet for Vertex/Edge/Face/Shape mode, and Layer mode's bounding-box match (`BboxAlign`). A friend of the tool: it
## reads the gesture's `_move_vertices` / `_orig_pos` and draws guides through `ctx.canvas`. .claude/docs/CURVES.md

var candidates: Array[int] = []
var own_shape: Dictionary[int, bool] = {}  # vertex ids TopologyQueries.connected_component floods
# to from any dragged vertex -- "same shape as what's being dragged" for the guide-color split
var cand_xs := PackedFloat64Array()  # Layer mode only: the candidate x/y coordinates
var cand_ys := PackedFloat64Array()  # BboxAlign matches against -- every candidate vertex's
# own x/y PLUS every candidate layer's bbox anchors (left/center/right, top/middle/bottom), deduped.
# Built alongside candidates (which stays vertex ids, for the guide highlight rings).
var bbox_min := Vector2.ZERO  # Layer mode only: bbox of _orig_pos, snapshotted at gesture
var bbox_max := Vector2.ZERO  # start -- the dragged side of the match (see apply_layer)
var layers: Dictionary[int, bool] = {}  # layer ids owning this drag's selected edges/faces --
# their own bbox anchors are never candidates (a layer can't align against itself)
## A MOVE gesture's alignment candidates are gathered on its first real drag step, not on the press
## (see `ensure_candidates`): the scan walks every vertex in the document, and most presses
## -- a Shift+click adding a shape to the selection -- never move anything.
var pending := false

var _tool: EditTool


func _init(tool: EditTool) -> void:
	_tool = tool


## A new MOVE gesture: drop the previous candidates; `defer` = the scan runs on the first real drag step (a press that never
## moves costs nothing).
func reset(defer: bool) -> void:
	candidates.clear()
	own_shape.clear()
	cand_xs = PackedFloat64Array()
	cand_ys = PackedFloat64Array()
	pending = defer


## Figma-style smart-align magnet: given this frame's raw drag `delta` (already grid/shift-
## constrained by _drag_delta), finds the single best x-match and single best y-match across every
## (dragged vertex x candidate vertex) pair -- not per-vertex independent snapping, so a multi-vertex
## drag (an edge's two endpoints, a face/shape's whole loop) still moves as one rigid translation. x
## and y are matched independently: a drag can land on two different candidates' x and y, the same
## one's, just one axis, or neither -- and each axis's match is independently flagged "outside" when
## its candidate isn't part of own_shape (the dragged shape's own other vertices), so the
## canvas can render the vertical/horizontal guide in different colors. "Best" = smallest on-screen
## offset, within ctx.canvas.world_align_tol(). Feeds the matched line(s) + every in-scope candidate
## lying on them (not just the nearest, split same-shape/outside) to the canvas guide overlay on
## every call, clearing it when nothing qualifies.
func apply(delta: Vector2) -> Vector2:
	if _tool.ctx.canvas == null:
		return delta
	ensure_candidates()
	if _tool.unit() == EditTool.Mode.LAYER:
		return apply_layer(delta)
	if candidates.is_empty():
		_tool.ctx.canvas.guides.clear_alignment_guides()
		return delta
	var tol := _tool.ctx.canvas.world_align_tol()
	if tol <= 0.0:
		_tool.ctx.canvas.guides.clear_alignment_guides()
		return delta

	var best_dx := INF
	var offset_x := 0.0
	var target_x := 0.0
	var best_cid_x := -1
	var best_dy := INF
	var offset_y := 0.0
	var target_y := 0.0
	var best_cid_y := -1
	# A match is between two coordinates ON the 0.1 grid: an off-grid candidate (a Subtract junction) would
	# pull the dragged vertices off it, and an off-grid dragged vertex (the rigid drag of a shape holding
	# one) would shift every other vertex by a sub-grid offset. Both checks run only on a near hit, or
	# once per dragged vertex, so the per-frame pair loop stays as cheap as before.
	for vid in _tool._move_vertices:
		var orig: Vector2 = _tool._orig_pos[vid]
		var live_x := orig.x + delta.x
		var live_y := orig.y + delta.y
		var x_live_ok := TopologyOps.on_decimal_grid(live_x)
		var y_live_ok := TopologyOps.on_decimal_grid(live_y)
		for cid in candidates:
			var cp := _tool.ctx.doc.vertices.get_pos(cid)
			var dx := absf(live_x - cp.x)
			if x_live_ok and dx <= tol and dx < best_dx and TopologyOps.on_decimal_grid(cp.x):
				best_dx = dx
				offset_x = cp.x - live_x
				target_x = cp.x
				best_cid_x = cid
			var dy := absf(live_y - cp.y)
			if y_live_ok and dy <= tol and dy < best_dy and TopologyOps.on_decimal_grid(cp.y):
				best_dy = dy
				offset_y = cp.y - live_y
				target_y = cp.y
				best_cid_y = cid

	var has_x := best_dx < INF
	var has_y := best_dy < INF
	if not has_x and not has_y:
		_tool.ctx.canvas.guides.clear_alignment_guides()
		return delta

	var snapped := delta
	if has_x:
		snapped.x += offset_x
	if has_y:
		snapped.y += offset_y

	var x_outside := has_x and not own_shape.has(best_cid_x)
	var y_outside := has_y and not own_shape.has(best_cid_y)

	var highlighted: Array[int] = []
	var highlighted_outside: Array[int] = []
	for cid in candidates:
		var cp := _tool.ctx.doc.vertices.get_pos(cid)
		if (has_x and absf(cp.x - target_x) <= tol) or (has_y and absf(cp.y - target_y) <= tol):
			if own_shape.has(cid):
				highlighted.append(cid)
			else:
				highlighted_outside.append(cid)
	_tool.ctx.canvas.guides.set_alignment_guides(has_x, target_x, x_outside, has_y, target_y, y_outside, highlighted, highlighted_outside)
	return snapped


## Layer mode's own smart-align magnet, replacing apply's per-vertex pair loop above.
## The dragged side is the whole selection's BOUNDING BOX -- its left/center/right and
## top/middle/bottom anchors (BboxAlign.anchors), moved by this frame's `delta` -- instead of every
## dragged vertex: a whole-layer drag carries hundreds of vertices, so the pair loop would be
## millions of comparisons per frame, and "line this layer up by its edge or its center" is what
## the gesture actually means anyway. The candidate side (cand_xs/cand_ys, snapshotted
## by gather) is flat coordinates -- other layers' vertices AND their own bbox
## anchors -- so a layer can equally snap to a neighbor's edge, center, or one lone corner point.
## Guides render in the "outside" color on both axes: a Layer-mode match is by construction never
## the dragged layer's own geometry.
func apply_layer(delta: Vector2) -> Vector2:
	var tol := _tool.ctx.canvas.world_align_tol()
	if tol <= 0.0 or (cand_xs.is_empty() and cand_ys.is_empty()):
		_tool.ctx.canvas.guides.clear_alignment_guides()
		return delta
	var box := BboxAlign.anchors(bbox_min + delta, bbox_max + delta)
	var m := BboxAlign.snap(BboxAlign.on_grid_only(box["xs"]), BboxAlign.on_grid_only(box["ys"]),
			cand_xs, cand_ys, tol)
	var has_x: bool = m["has_x"]
	var has_y: bool = m["has_y"]
	if not has_x and not has_y:
		_tool.ctx.canvas.guides.clear_alignment_guides()
		return delta

	var snapped := delta
	var target_x: float = m["x"]
	var target_y: float = m["y"]
	if has_x:
		snapped.x += m["offset_x"]
	if has_y:
		snapped.y += m["offset_y"]

	# Ring-highlight every candidate VERTEX sitting on a matched line (a match against a layer's
	# bbox anchor may have no vertex there at all -- the dashed guide line still draws, see
	# CanvasView.guides.paint_alignment).
	var highlighted: Array[int] = []
	var highlighted_outside: Array[int] = []
	for cid in candidates:
		var cp := _tool.ctx.doc.vertices.get_pos(cid)
		if (has_x and absf(cp.x - target_x) <= tol) or (has_y and absf(cp.y - target_y) <= tol):
			highlighted_outside.append(cid)
	_tool.ctx.canvas.guides.set_alignment_guides(has_x, target_x, true, has_y, target_y, true, highlighted, highlighted_outside)
	return snapped


## Layer mode's dragged side (see apply_layer): the bounding box of everything this drag
## moves, plus which layers own it -- both snapshotted once at gesture start, mirroring _orig_pos's
## own convention. Cheap enough to always compute; only Layer mode reads it back.
func snapshot_box() -> void:
	layers.clear()
	bbox_min = Vector2.ZERO
	bbox_max = Vector2.ZERO
	var first := true
	for vid in _tool._move_vertices:
		var p: Vector2 = _tool._orig_pos[vid]
		if first:
			bbox_min = p
			bbox_max = p
			first = false
		else:
			bbox_min = bbox_min.min(p)
			bbox_max = bbox_max.max(p)
	for eid in _tool.ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var lid := TopologyQueries.layer_of(_tool.ctx.doc, SelectionModel.Kind.EDGE, eid)
		if lid != -1:
			layers[lid] = true
	for fid in _tool.ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var lid := TopologyQueries.layer_of(_tool.ctx.doc, SelectionModel.Kind.FACE, fid)
		if lid != -1:
			layers[lid] = true


## Candidate vertices this MOVE gesture's alignment snapping can match against: every vertex NOT in
## this drag's own _move_vertices, scoped like EditMarquee._box_vertices (CanvasEditScope.is_in_edit_scope) --
## EXCEPT when the Layers panel has no selection (has_edit_focus() is
## false): is_in_edit_scope's normal "empty focus = everywhere in scope" would make alignment snap
## against the WHOLE document, which this feature deliberately narrows to just the active layer
## instead (layer_vertex_ids) -- a one-off deviation from every other is_in_edit_scope caller's
## semantics, scoped only to this feature. Snapshotted once at MOVE-gesture start, mirroring
## _move_vertices/_orig_pos's own snapshot convention. Also snapshots own_shape -- every
## vertex TopologyQueries.connected_component floods to from a dragged vertex (shared edges/faces, same
## "shape" flood Shape mode itself selects with) -- so a match can be told apart as "the dragged
## shape's own other geometry" vs. "a different shape entirely" for the guide-color split.
## Gathers this MOVE gesture's candidates if the press deferred them (`pending`).
func ensure_candidates() -> void:
	if pending:
		gather()


func gather() -> void:
	pending = false
	candidates.clear()
	own_shape.clear()
	cand_xs = PackedFloat64Array()
	cand_ys = PackedFloat64Array()
	if _tool.ctx.canvas == null:
		return
	var moving: Dictionary[int, bool] = {}
	for vid in _tool._move_vertices:
		moving[vid] = true
	if _tool.unit() == EditTool.Mode.LAYER:
		gather_layer(moving)  # different scope AND different match unit -- see below
		return
	var parts := CompoundOps.parts_by_primary(_tool.ctx.doc)
	for vid in _tool._move_vertices:
		if own_shape.has(vid):
			continue
		var comp := TopologyQueries.connected_component_using(_tool.ctx.doc, SelectionModel.Kind.VERTEX, vid, parts)
		for v in comp["vertices"]:
			own_shape[int(v)] = true
	# Only the scope's own vertices are walked, never the whole document: with a Layers-panel focus
	# that is the focus set itself (is_in_edit_scope's other half -- "touched by the selection" --
	# is exactly the vertices being dragged, which are excluded anyway), else the active layer's.
	var pool: Array[int] = _tool.ctx.canvas.scope.edit_focus_ids() if _tool.ctx.canvas.scope.has_edit_focus() \
		else layer_vertex_ids(_tool.ctx.active_layer)
	pool.sort()  # document (id) order, as the whole-store walk this replaced produced
	for vid in pool:
		if moving.has(vid) or not _tool.ctx.doc.vertices.has(vid):
			continue
		if not _tool.ctx.canvas.scope.vertex_visible(vid):
			continue
		candidates.append(vid)


## Every vertex on `layer_id` -- VertexStore carries no layer field itself, so this is inferred from
## the layer-tagged edges and faces using it: the endpoints of the layer's edges and the loops of its
## faces. A vertex touching neither belongs to no layer and is never an active-layer candidate.
func layer_vertex_ids(layer_id: int) -> Array[int]:
	var seen: Dictionary[int, bool] = {}
	for eid in _tool.ctx.doc.edges.ids_in_layer(layer_id):
		var e := _tool.ctx.doc.edges.get_edge(eid)
		seen[e.a] = true
		seen[e.b] = true
	for fid in _tool.ctx.doc.faces.ids_in_layer(layer_id):
		for ring in _tool.ctx.doc.faces.get_face(fid).rings():
			for v in ring:
				seen[int(v)] = true
	var out: Array[int] = []
	for vid in seen:
		out.append(vid)
	return out


## Layer mode's own candidate scan (see apply_layer for the match itself). Two deliberate
## differences from the general version above:
##
## * SCOPE -- the Layers-panel edit focus is ignored entirely. Every other caller of
##   is_in_edit_scope narrows to the focused layer/shape, but in Layer mode that focus IS the layer
##   being dragged (clicking a layer row sets both the focus and the selection), so scoping down
##   left the candidate list empty and no guide could ever appear -- a layer was the one thing that
##   could never be lined up against anything. Candidates here are every OTHER visible, unlocked
##   layer (layers holds the dragged ones). This is the second one-off deviation from
##   is_in_edit_scope's semantics, alongside the active-layer fallback documented above.
## * UNIT -- besides each candidate vertex's own x/y, every candidate layer contributes its bbox
##   anchors (left/center/right, top/middle/bottom), so a dragged layer can snap edge-to-edge or
##   center-to-center with a neighbor, not just onto some individual point of it. Coordinates are
##   deduped (whole-grid geometry repeats the same few values constantly) to keep the per-frame
##   BboxAlign scan short.
func gather_layer(moving: Dictionary[int, bool]) -> void:
	var xs: Dictionary[float, bool] = {}
	var ys: Dictionary[float, bool] = {}
	var seen: Dictionary[int, bool] = {}
	for lid in _tool.ctx.doc.layers.order():
		if layers.has(lid):
			continue
		if not _tool.ctx.doc.layers.is_visible(lid) or _tool.ctx.doc.layers.is_locked(lid):
			continue
		var lo := Vector2.ZERO
		var hi := Vector2.ZERO
		var any := false
		for v in TopologyQueries.layer_component(_tool.ctx.doc, lid)["vertices"]:
			var vid := int(v)
			if moving.has(vid) or seen.has(vid) or not _tool.ctx.canvas.scope.vertex_visible(vid):
				continue
			seen[vid] = true
			var p := _tool.ctx.doc.vertices.get_pos(vid)
			candidates.append(vid)
			xs[p.x] = true
			ys[p.y] = true
			lo = p if not any else lo.min(p)
			hi = p if not any else hi.max(p)
			any = true
		if not any:
			continue
		var box := BboxAlign.anchors(lo, hi)
		for x in box["xs"]:
			xs[x] = true
		for y in box["ys"]:
			ys[y] = true
	cand_xs = BboxAlign.on_grid_only(PackedFloat64Array(xs.keys()))
	cand_ys = BboxAlign.on_grid_only(PackedFloat64Array(ys.keys()))
