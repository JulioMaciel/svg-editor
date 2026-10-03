class_name EditTool
extends Tool
## Polygon2D-style direct manipulation with six sub-modes (Vertex/Edge/Face/Shape/Curve/Layer). Grab-on-press:
## pressing a target drags it; a click that doesn't move just selects (Shift = add/toggle); pressing
## empty space starts a box-select. In Vertex mode, pressing an EDGE inserts a vertex there and
## immediately drags it (one undo); right-click dissolves a vertex. Edges/faces follow their
## vertices, so dragging deforms the shape.
##
## Every hit-test (`_pick()`, box-select) is scoped to the Layers panel's current focus via
## `CanvasView.is_in_edit_scope` -- hover-preview, click, drag, and right-click all treat a vertex/
## edge/face outside the focused layer or shape as if nothing were there at all, same as
## `_draw_vertices`'s handle-visibility gating (see CLAUDE.md "Layers panel drives handle
## visibility, not selection").

enum Mode { VERTEX, EDGE, FACE, SHAPE, CURVE, LAYER }
enum { IDLE, MOVE, BOX, HANDLE }

var mode: int = Mode.VERTEX

var _state := IDLE
var _press_cell := Vector2i.ZERO
var _press_world := Vector2.ZERO  # fractional cursor pos at press time -- a decimal drag's origin and the box-select's corner
var _change_open := false
var _move_delta := Vector2.ZERO  # the MOVE gesture's latest applied (snapped/aligned) delta -- logged on commit
var _move_vertices: Array[int] = []
var _orig_pos: Dictionary[int, Vector2] = {}
var _move_one_point := false  # every dragged vertex starts on ONE position (a lone vertex + stacked twins): its landing is snapped to the 0.1 grid, see MoveLanding
var _orig_gradient: Dictionary[int, Dictionary] = {}  # face id -> {p0, p1} for faces fully inside
# _move_vertices (a whole-shape drag), so a gradient face's axis rides along with the shape instead
# of staying pinned at its old world position -- see CLAUDE.md "Gradient fills" / FaceGradient's own
# header comment: p0/p1 are ABSOLUTE positions, unlike a vertex-relative curve cp1/cp2 offset.
var _move_shape_instances: Dictionary[int, Vector2] = {}  # instance face id -> instance_offset
# snapshot at press time, for every Shape Component Instance whose own vertex set overlaps this
# drag's _move_vertices at all -- whole, partial, or mixed with ordinary/master vertices (see
# ShapeComponentOps.instances_intersecting_vertex_set), mirrors _orig_pos's per-vertex role.
# on_dragged redirects each one's own delta into instance_offset in addition to the raw VertexStore
# writes below (harmless there -- the same-frame resync overwrites an instance's own vertices from
# the new offset anyway).
var _move_layer_instances: Dictionary[int, Vector2] = {}  # same, for layer-level Component Instances
var _align_candidates: Array[int] = []
var _align_own_shape: Dictionary[int, bool] = {}  # vertex ids TopologyOps.connected_component floods
# to from any dragged vertex -- "same shape as what's being dragged" for the guide-color split
var _align_cand_xs := PackedFloat64Array()  # Layer mode only: the candidate x/y coordinates
var _align_cand_ys := PackedFloat64Array()  # BboxAlign matches against -- every candidate vertex's
# own x/y PLUS every candidate layer's bbox anchors (left/center/right, top/middle/bottom), deduped.
# Built alongside _align_candidates (which stays vertex ids, for the guide highlight rings).
var _move_bbox_min := Vector2.ZERO  # Layer mode only: bbox of _orig_pos, snapshotted at gesture
var _move_bbox_max := Vector2.ZERO  # start -- the dragged side of the match (see _apply_alignment_layer)
var _move_layers: Dictionary[int, bool] = {}  # layer ids owning this drag's selected edges/faces --
# their own bbox anchors are never candidates (a layer can't align against itself)
## A MOVE gesture's alignment candidates are gathered on its first real drag step, not on the press
## (see `_ensure_align_candidates`): the scan walks every vertex in the document, and most presses
## -- a Shift+click adding a shape to the selection -- never move anything.
var _align_pending := false
var _handle_edge_id := -1
var _handle_idx := -1
var _handle_promote_cubic := false  # this HANDLE drag started on a STRAIGHT edge while ctx.curve_default_kind is CUBIC -- upgrade it on release, see on_released
var _last_bend_edge_id := -1  # edge whose handle was grabbed most recently, and which slot (0 = `a`-side, 1 = `b`-side) -- the source CurveKindPanel's Mirror button copies FROM, see mirror_curve_to_other_end
var _last_bend_slot := 0
var _modifier_override = null  # test seam: null = poll live Input; true/false = forced result


func set_mode(m: int) -> void:
	mode = m
	if ctx.canvas != null:
		ctx.canvas.clear_hover()
		ctx.canvas.clear_curve_handles()


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.clear_select_box()
		ctx.canvas.clear_hover()
		ctx.canvas.clear_curve_handles()
		ctx.canvas.clear_alignment_guides()
		ctx.canvas.clear_handle_alignment_guides()
	_state = IDLE
	_handle_promote_cubic = false


## Esc — end the current gesture in place (commit what's there; stop the box-select).
## Returns true when there was an in-progress gesture to cancel.
func cancel() -> bool:
	var had_gesture := _state != IDLE
	if ctx.canvas != null:
		ctx.canvas.clear_select_box()
		ctx.canvas.clear_hover()
		ctx.canvas.clear_alignment_guides()
		ctx.canvas.clear_handle_alignment_guides()
	if (_state == MOVE or _state == HANDLE) and _change_open:
		if _state == HANDLE:
			_apply_curve_default_kind()  # Esc commits the bend in place, so it gets the same upgrade a release would
		_log_gesture_commit()
		ctx.end_change()
	_state = IDLE
	_change_open = false
	_handle_promote_cubic = false
	return had_gesture


func on_hover(cell: Vector2i) -> void:
	if ctx.canvas == null or _state != IDLE:
		return
	var hit := _pick()
	# Shape mode selects/drags the whole connected component on click (see _select_target) — hover
	# must preview that same whole shape, not just whichever single vertex/edge/face the picker's
	# vertex>edge>face priority happened to land on (e.g. an edge/curve handle sitting on top of the
	# shape's face), or hovering near an edge would preview just that edge while Face/Vertex mode
	# hovers over the same spot preview correctly.
	if (mode == Mode.SHAPE or mode == Mode.LAYER) and hit["kind"] != Picker.NONE:
		ctx.canvas.clear_hover()
		var hover_comp := _visible_only(TopologyOps.connected_component(ctx.doc, hit["kind"], hit["id"])) if mode == Mode.SHAPE \
			else TopologyOps.layer_component(ctx.doc, TopologyOps.layer_of(ctx.doc, hit["kind"], hit["id"]))
		ctx.canvas.set_hover_preview(hover_comp)
	else:
		ctx.canvas.clear_hover_preview()
		ctx.canvas.set_hover(hit["kind"], hit["id"])
	# Vertex mode over an edge: a press inserts a vertex at `_insert_point(cell)` — preview that
	# point.
	if mode == Mode.VERTEX and hit["kind"] == SelectionModel.Kind.EDGE:
		ctx.canvas.set_insert_preview(_insert_point(cell))
	else:
		ctx.canvas.clear_insert_preview()
	# Face mode over empty enclosed space: a click fills that loop — preview the region.
	if mode == Mode.FACE and hit["kind"] == Picker.NONE:
		var loop := TopologyOps.enclosing_loop(ctx.doc, ctx.canvas.cursor_world())
		if loop.size() >= 3 and not TopologyOps.face_exists_for_loop(ctx.doc, loop):
			ctx.canvas.set_fill_preview(_loop_cells(loop))
		else:
			ctx.canvas.clear_fill_preview()
	else:
		ctx.canvas.clear_fill_preview()
	# Curve mode only: show the hovered (or, failing that, the lone selected) edge's bend handle(s)
	# — a quick-bend press grabs one to bow the edge. Keeps showing the selected edge's handle while
	# the cursor travels off the chord toward the handle itself, which sits away from the edge, AND
	# while it travels over some other curve entirely (the pins, see _curve_handle_pins). Edge
	# mode never shows this — curving an edge is the dedicated Curve tool's job only.
	if mode == Mode.CURVE:
		_push_curve_handles(hit)
	else:
		ctx.canvas.clear_curve_handles()


func on_pressed(cell: Vector2i, additive: bool) -> void:
	_press_cell = cell
	_press_world = ctx.canvas.cursor_world() if ctx.canvas != null else Vector2(cell)
	_change_open = false
	_move_delta = Vector2.ZERO
	if ctx.canvas != null:
		ctx.canvas.clear_insert_preview()  # the press commits it; drop the ghost during the gesture
		ctx.canvas.clear_fill_preview()
	# Curve mode, Alt+click: instead of selecting the clicked neighbor edge outright, bend it to
	# continue the lone selected edge's own curve angle across their shared vertex — checked first,
	# ahead of _try_grab_handle, since the neighbor's own handle (a straight edge's sits mid-chord)
	# would otherwise often sit right where the click lands.
	if mode == Mode.CURVE and _try_continue_curve_to_neighbor(Input.is_key_pressed(KEY_ALT)):
		return
	# Curve mode only: pressing exactly on the shown handle bends the curve instead of
	# selecting/moving the edge — checked first since a straight edge's handle sits ON the chord
	# (its midpoint). Edge mode has no handle to grab, so a press there always selects/moves.
	if mode == Mode.CURVE and _try_grab_handle():
		return
	if mode == Mode.CURVE and _try_add_extra_handle(Input.is_key_pressed(KEY_CTRL)):
		return
	var hit := _pick()
	var kind: int = hit["kind"]
	var id: int = hit["id"]

	if kind == Picker.NONE:
		if not additive:
			ctx.selection.clear()
			ctx.deselected_empty_click.emit()
		_state = BOX
		ctx.canvas.set_select_box_world(_press_world, _press_world)
		return

	# Vertex mode: pressing an edge inserts a vertex and immediately drags it (one undo). A Border
	# edge is exempt -- its loop size is locked to its parent's (TopologyOps.is_border_edge).
	if mode == Mode.VERTEX and kind == SelectionModel.Kind.EDGE and not TopologyOps.is_border_edge(ctx.doc, id):
		ctx.begin_change()
		_change_open = true
		var at := _insert_point(cell)
		# An edge on a compound's cut line is split on BOTH pieces, and the two new vertices drag as
		# one (SeamTwins) -- splitting only one side would leave the cut no longer exactly shared.
		var twin_edge := SeamTwins.edge_twin(ctx.doc, id)
		var v := TopologyOps.insert_vertex_on_edge(ctx.doc, id, at)
		if twin_edge != -1:
			TopologyOps.insert_vertex_on_edge(ctx.doc, twin_edge, at)
		ctx.canvas.add_edit_focus_vertex(v)
		ctx.selection.select_only(SelectionModel.Kind.VERTEX, v)
		_move_vertices = [v]
		_move_vertices.append_array(SeamTwins.of(ctx.doc, [v] as Array[int]))
		_orig_pos = {}
		for mv in _move_vertices:
			_orig_pos[mv] = ctx.doc.vertices.get_pos(mv)
			ctx.canvas.add_edit_focus_vertex(mv)
		_move_one_point = MoveLanding.is_one_point(_orig_pos.values())
		_orig_gradient.clear()
		_move_shape_instances.clear()  # a freshly minted vertex is never instance-owned
		_move_layer_instances.clear()
		_state = MOVE
		_gather_align_candidates()
		ctx.emit_live_change()
		DebugLog.line("[edit] insert v%d on e%d" % [v, id])
		return

	# Curve mode, plain click on a still-straight edge next to an already-bowed neighbor: auto-bend
	# it to continue that neighbor's tangent (both neighbors, if both curved) before selecting --
	# same math as the explicit Alt+click gesture above, just triggered by an ordinary click instead
	# of needing a pre-selected curved edge. Gated on has_curved_neighbor (read-only) so begin_change
	# only opens on the few clicks that actually mutate something -- otherwise every plain edge click
	# in Curve mode would push a wasted undo snapshot, breaking the "click alone costs no undo step"
	# contract the handle-drag path (below) also relies on.
	if mode == Mode.CURVE and kind == SelectionModel.Kind.EDGE \
			and TopologyOps.has_curved_neighbor(ctx.doc, id):
		ctx.begin_change()
		TopologyOps.auto_fit_curve_from_neighbors(ctx.doc, id)
		ctx.end_change()
		DebugLog.line("[edit] auto-fit e%d" % id)

	# Selecting a lone gradient-tinted face synchronously auto-switches the active tool to GRADIENT
	# (editor_shell._sync_paint_target_from_selection) -- suppressed for this instant so a plain
	# canvas click/drag select can never trigger it: it would otherwise hand this very gesture's
	# on_dragged/on_released to GradientHandleTool instead (silently cancelling the move), or yank
	# the user out of Shape/Vertex/etc. mode the moment they drop it (see ToolContext
	# .selecting_for_move) -- deliberately NOT re-synced after the gesture ends either.
	ctx.selecting_for_move = true
	_select_target(kind, id, additive)
	# Curve mode only selects — it never drags the edge body, just its handle(s) (above).
	if mode != Mode.CURVE:
		_begin_move_from_selection()
	ctx.selecting_for_move = false


func on_dragged(cell: Vector2i) -> void:
	if _state == MOVE:
		var delta := _drag_delta(cell)
		if delta == Vector2.ZERO:
			return
		if _move_one_point:
			delta = MoveLanding.landing_delta(_orig_pos[_move_vertices[0]], delta)
		delta = _apply_alignment(delta)
		_move_delta = delta
		if not _change_open:
			ctx.begin_change()
			_change_open = true
		for fid in _move_shape_instances:
			ShapeComponentOps.set_shape_instance_offset(ctx.doc, int(fid), _move_shape_instances[fid] + delta)
		for lid in _move_layer_instances:
			ComponentOps.set_instance_offset(ctx.doc, int(lid), _move_layer_instances[lid] + delta)
		for vid in _move_vertices:
			ctx.doc.vertices.set_pos(vid, _orig_pos[vid] + delta)
		for fid in _orig_gradient:
			var f := ctx.doc.faces.get_face(int(fid))
			if f != null and f.gradient != null:
				var orig: Dictionary = _orig_gradient[fid]
				f.gradient.p0 = orig["p0"] + delta
				f.gradient.p1 = orig["p1"] + delta
		ctx.emit_live_change()
	elif _state == BOX:
		ctx.canvas.set_select_box_world(_press_world, _box_corner(cell))
	elif _state == HANDLE:
		_drag_handle()


## This frame's move delta: whole-cell (grid-snapped) normally, or 0.1-cell fractional while
## the decimal grid toggle is on (see _decimal_active) -- reads the live fractional cursor position instead
## of the pre-rounded integer `cell` param in that case, so a drag can land between whole cells. Shift
## still locks to the nearest cardinal/45° direction either way.
func _drag_delta(cell: Vector2i) -> Vector2:
	if _decimal_active() and ctx.canvas != null:
		var raw := ctx.canvas.cursor_world() - _press_world
		var snapped := (raw * 10.0).round() / 10.0
		if Input.is_key_pressed(KEY_SHIFT):
			snapped = _constrain_fractional(snapped)
		return snapped
	var delta := cell - _press_cell
	if Input.is_key_pressed(KEY_SHIFT):
		delta = _constrain(delta)  # cardinal / 45° lock
	return Vector2(delta)


## Figma-style smart-align magnet: given this frame's raw drag `delta` (already grid/shift-
## constrained by _drag_delta), finds the single best x-match and single best y-match across every
## (dragged vertex x candidate vertex) pair -- not per-vertex independent snapping, so a multi-vertex
## drag (an edge's two endpoints, a face/shape's whole loop) still moves as one rigid translation. x
## and y are matched independently: a drag can land on two different candidates' x and y, the same
## one's, just one axis, or neither -- and each axis's match is independently flagged "outside" when
## its candidate isn't part of _align_own_shape (the dragged shape's own other vertices), so the
## canvas can render the vertical/horizontal guide in different colors. "Best" = smallest on-screen
## offset, within ctx.canvas.world_align_tol(). Feeds the matched line(s) + every in-scope candidate
## lying on them (not just the nearest, split same-shape/outside) to the canvas guide overlay on
## every call, clearing it when nothing qualifies.
func _apply_alignment(delta: Vector2) -> Vector2:
	if ctx.canvas == null:
		return delta
	_ensure_align_candidates()
	if mode == Mode.LAYER:
		return _apply_alignment_layer(delta)
	if _align_candidates.is_empty():
		ctx.canvas.clear_alignment_guides()
		return delta
	var tol := ctx.canvas.world_align_tol()
	if tol <= 0.0:
		ctx.canvas.clear_alignment_guides()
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
	for vid in _move_vertices:
		var orig: Vector2 = _orig_pos[vid]
		var live_x := orig.x + delta.x
		var live_y := orig.y + delta.y
		var x_live_ok := TopologyOps.on_decimal_grid(live_x)
		var y_live_ok := TopologyOps.on_decimal_grid(live_y)
		for cid in _align_candidates:
			var cp := ctx.doc.vertices.get_pos(cid)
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
		ctx.canvas.clear_alignment_guides()
		return delta

	var snapped := delta
	if has_x:
		snapped.x += offset_x
	if has_y:
		snapped.y += offset_y

	var x_outside := has_x and not _align_own_shape.has(best_cid_x)
	var y_outside := has_y and not _align_own_shape.has(best_cid_y)

	var highlighted: Array[int] = []
	var highlighted_outside: Array[int] = []
	for cid in _align_candidates:
		var cp := ctx.doc.vertices.get_pos(cid)
		if (has_x and absf(cp.x - target_x) <= tol) or (has_y and absf(cp.y - target_y) <= tol):
			if _align_own_shape.has(cid):
				highlighted.append(cid)
			else:
				highlighted_outside.append(cid)
	ctx.canvas.set_alignment_guides(has_x, target_x, x_outside, has_y, target_y, y_outside, highlighted, highlighted_outside)
	return snapped


## Layer mode's own smart-align magnet, replacing _apply_alignment's per-vertex pair loop above.
## The dragged side is the whole selection's BOUNDING BOX -- its left/center/right and
## top/middle/bottom anchors (BboxAlign.anchors), moved by this frame's `delta` -- instead of every
## dragged vertex: a whole-layer drag carries hundreds of vertices, so the pair loop would be
## millions of comparisons per frame, and "line this layer up by its edge or its center" is what
## the gesture actually means anyway. The candidate side (_align_cand_xs/_align_cand_ys, snapshotted
## by _gather_align_candidates) is flat coordinates -- other layers' vertices AND their own bbox
## anchors -- so a layer can equally snap to a neighbor's edge, center, or one lone corner point.
## Guides render in the "outside" color on both axes: a Layer-mode match is by construction never
## the dragged layer's own geometry.
func _apply_alignment_layer(delta: Vector2) -> Vector2:
	var tol := ctx.canvas.world_align_tol()
	if tol <= 0.0 or (_align_cand_xs.is_empty() and _align_cand_ys.is_empty()):
		ctx.canvas.clear_alignment_guides()
		return delta
	var box := BboxAlign.anchors(_move_bbox_min + delta, _move_bbox_max + delta)
	var m := BboxAlign.snap(BboxAlign.on_grid_only(box["xs"]), BboxAlign.on_grid_only(box["ys"]),
			_align_cand_xs, _align_cand_ys, tol)
	var has_x: bool = m["has_x"]
	var has_y: bool = m["has_y"]
	if not has_x and not has_y:
		ctx.canvas.clear_alignment_guides()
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
	# CanvasView._draw_alignment_guides).
	var highlighted: Array[int] = []
	var highlighted_outside: Array[int] = []
	for cid in _align_candidates:
		var cp := ctx.doc.vertices.get_pos(cid)
		if (has_x and absf(cp.x - target_x) <= tol) or (has_y and absf(cp.y - target_y) <= tol):
			highlighted_outside.append(cid)
	ctx.canvas.set_alignment_guides(has_x, target_x, true, has_y, target_y, true, highlighted, highlighted_outside)
	return snapped


## Where a Vertex-mode press-on-edge / Edge-mode right-click-insert actually places the new vertex:
## the raw integer `cell` normally, or the live cursor position snapped to the nearest 0.1 while
## the decimal grid toggle is on (see _decimal_active) -- same "read cursor_world() instead of the
## pre-rounded cell" idiom as _drag_delta, so the insert preview ghost and the actual insert always
## agree.
func _insert_point(cell: Vector2i) -> Vector2:
	if _decimal_active() and ctx.canvas != null:
		return (ctx.canvas.cursor_world() * 10.0).round() / 10.0
	return Vector2(cell)


func on_released(_cell: Vector2i) -> void:
	if _state == MOVE or _state == HANDLE:
		if _state == HANDLE and _change_open:
			_apply_curve_default_kind()
		if _change_open:
			_log_gesture_commit()
			ctx.end_change()
		if ctx.canvas != null:
			ctx.canvas.clear_alignment_guides()
			ctx.canvas.clear_handle_alignment_guides()
	elif _state == BOX:
		# Face mode, a plain click (no drag) on empty enclosed space fills that loop instead of
		# box-selecting; otherwise apply the box.
		if not (mode == Mode.FACE and _cell == _press_cell and _try_fill()):
			_apply_box(_box_corner(_cell))
		ctx.canvas.clear_select_box()
	_state = IDLE
	_change_open = false
	_handle_promote_cubic = false


## One session-log line per committed drag (= one undo step), release or Esc alike: a MOVE names
## how many vertices moved and by how much (ids at verbose), a HANDLE drag the edge it bent and the
## curve it ended as. See .claude/docs/SESSION_LOG.md "Line style".
func _log_gesture_commit() -> void:
	if _state == MOVE:
		var extra := ""
		if not _move_shape_instances.is_empty():
			extra += " shape_instances=%d" % _move_shape_instances.size()
		if not _move_layer_instances.is_empty():
			extra += " layer_instances=%d" % _move_layer_instances.size()
		DebugLog.line("[edit] move %s v=%d d=%s%s" % [DebugLog.enum_name(Mode.keys(), mode), _move_vertices.size(),
			DebugLog.vec(_move_delta), extra])
		DebugLog.verbose_line("[edit] move v=%s" % DebugLog.ids("v", _move_vertices))
	elif _state == HANDLE:
		var e := ctx.doc.edges.get_edge(_handle_edge_id)
		if e == null:
			return
		DebugLog.line("[edit] bend e%d handle=%d kind=%s" % [_handle_edge_id, _handle_idx,
			DebugLog.enum_name(EdgeData.CurveKind.keys(), e.curve)])
		DebugLog.verbose_line("[edit] bend e%d cp1=%s cp2=%s extras=%d,%d" % [_handle_edge_id, DebugLog.vec(e.cp1),
			DebugLog.vec(e.cp2), e.extra_cp1.size(), e.extra_cp2.size()])


## Right-click topology tweak, per mode: Vertex mode dissolves the point under the cursor; Edge mode
## inserts a vertex on the edge under the cursor (splitting it) — the Edge-mode counterpart to the
## Vertex-mode insert-on-press, since pressing an edge in Edge mode selects/moves it instead.
func on_secondary(cell: Vector2i) -> void:
	if ctx.canvas == null:
		return
	if mode == Mode.VERTEX:
		var hit := _pick()
		# A Border vertex is exempt: its loop is index-locked to its parent's (TopologyOps.is_border_vertex).
		if hit["kind"] == SelectionModel.Kind.VERTEX and not TopologyOps.is_border_vertex(ctx.doc, hit["id"]):
			ctx.begin_change()
			TopologyOps.dissolve_vertex(ctx.doc, hit["id"])
			ctx.selection.clear()
			ctx.end_change()
			DebugLog.line("[edit] dissolve v%d" % hit["id"])
	elif mode == Mode.EDGE:
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.EDGE and not TopologyOps.is_border_edge(ctx.doc, hit["id"]):
			ctx.begin_change()
			var v := TopologyOps.insert_vertex_on_edge(ctx.doc, hit["id"], _insert_point(cell))
			ctx.canvas.add_edit_focus_vertex(v)
			ctx.selection.clear()
			for eid in ctx.doc.edges.using_vertex(v):  # select the two halves for follow-up
				ctx.selection.add(SelectionModel.Kind.EDGE, eid)
			ctx.end_change()
			DebugLog.line("[edit] insert v%d on e%d" % [v, hit["id"]])
	elif mode == Mode.CURVE:
		if _try_remove_extra_handle():
			return
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.EDGE:
			ctx.begin_change()
			var se := ctx.doc.edges.get_edge(hit["id"])
			se.curve = EdgeData.CurveKind.STRAIGHT
			se.cp1 = Vector2.ZERO
			se.cp2 = Vector2.ZERO
			se.extra_cp1.clear()
			se.extra_cp2.clear()
			ctx.selection.select_only(SelectionModel.Kind.EDGE, hit["id"])
			ctx.end_change()
			DebugLog.line("[edit] straighten e%d" % hit["id"])


## Edge/Curve mode, double-click an edge: selects it plus every edge reachable by walking its
## shape's boundary loop outward in both directions through "smooth" corners only (turn angle
## below `ctx.chain_select_angle_deg` at the shared vertex, user-adjustable via the canvas's
## bottom-right ChainSelectAnglePanel -- see CLAUDE.md "Double-click chain-select") -- so double-
## clicking one segment of a rounded boundary selects the whole rounded run, stopping at the
## shape's actual sharp corners. No-op outside Edge/Curve mode or off an edge.
func on_double_pressed(_cell: Vector2i) -> void:
	if mode != Mode.EDGE and mode != Mode.CURVE:
		return
	var hit := _pick()
	if hit["kind"] != SelectionModel.Kind.EDGE:
		return
	_select_edge_chain(hit["id"])


func _select_edge_chain(start_id: int) -> void:
	var scope: Dictionary[int, bool] = {}
	for eid in _shape_edges_for(start_id):
		scope[eid] = true
	var selected: Dictionary[int, bool] = {start_id: true}
	var start_edge := ctx.doc.edges.get_edge(start_id)
	_walk_chain(start_id, start_edge.a, scope, selected)
	_walk_chain(start_id, start_edge.b, scope, selected)
	ctx.selection.clear()
	for eid in selected:
		ctx.selection.add(SelectionModel.Kind.EDGE, eid)
	DebugLog.line("[edit] chain from=e%d edges=%d" % [start_id, selected.size()])


## Walks outward from `cur_id` across shared vertex `v`, adding each next edge to `selected` as
## long as its corner turn at the shared vertex stays under the threshold -- stops at a sharp
## corner, a branch (the vertex touches anything other than exactly one other in-scope edge), or
## a next edge already selected (closed loop wrapped all the way around).
func _walk_chain(cur_id: int, v: int, scope: Dictionary[int, bool], selected: Dictionary[int, bool]) -> void:
	while true:
		var candidates: Array[int] = []
		for eid in ctx.doc.edges.using_vertex(v):
			if eid != cur_id and scope.has(eid):
				candidates.append(eid)
		if candidates.size() != 1:
			return
		var next_id: int = candidates[0]
		if selected.has(next_id):
			return
		if _corner_angle_deg(cur_id, next_id, v) >= ctx.chain_select_angle_deg:
			return
		selected[next_id] = true
		var next_edge := ctx.doc.edges.get_edge(next_id)
		cur_id = next_id
		v = next_edge.a if next_edge.b == v else next_edge.b


## The turn angle (degrees, 0..180) between edges `id_a` and `id_b` at their shared vertex `v`:
## how far the path bends there, not the raw angle between the two rays -- 0 means the two edges
## continue in a straight line through `v`.
func _corner_angle_deg(id_a: int, id_b: int, v: int) -> float:
	var dir_a := _edge_tangent_away(id_a, v)
	var dir_b := _edge_tangent_away(id_b, v)
	if dir_a == Vector2.ZERO or dir_b == Vector2.ZERO:
		return 0.0
	return rad_to_deg(PI - absf(dir_a.angle_to(dir_b)))


## Unit direction this edge heads at endpoint `v`, pointing away from `v` into the edge -- read
## from `sample()` (the one place all curve math lives, see EdgeData's header) so a curved edge's
## true tangent is used, not its straight chord.
func _edge_tangent_away(edge_id: int, v: int) -> Vector2:
	var e := ctx.doc.edges.get_edge(edge_id)
	var pa := Vector2(ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(ctx.doc.vertices.get_pos(e.b))
	var pts := e.sample(pa, pb, 8)
	if v == e.a:
		return (pts[1] - pts[0]).normalized()
	return (pts[pts.size() - 2] - pts[pts.size() - 1]).normalized()


## Face-mode bucket-fill: if the cursor sits inside an enclosed (unfilled) edge loop, create a face
## filling it on the active layer with the current color (one undo) and select it. Returns true if a
## fill happened (so the caller skips box-select). The region is known empty here — the press hit
## nothing — so detection + close in one step; no dedup needed.
func _try_fill() -> bool:
	if ctx.canvas == null:
		return false
	var loop := TopologyOps.enclosing_loop(ctx.doc, ctx.canvas.cursor_world())
	if loop.size() < 3:
		return false
	ctx.begin_change()
	var fid := TopologyOps.close_face(ctx.doc, loop, ctx.active_layer, ctx.color)
	ctx.selection.select_only(SelectionModel.Kind.FACE, fid)
	ctx.end_change()
	DebugLog.line("[edit] fill f%d" % fid)
	return true


func _loop_cells(loop: PackedInt32Array) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for v in loop:
		out.append(ctx.doc.vertices.get_pos(int(v)))
	return out


## Scoped to the Layers panel's current focus (see CanvasView.is_in_edit_scope) -- a hit outside it
## reads as nothing under the cursor, same as empty space, so hover-preview/click/drag/right-click
## can't touch a layer or shape that isn't the focused one. The focused shape's own geometry also
## gets picking PRIORITY over anything out of scope: a plain nearest/topmost pick would otherwise
## just find whichever entity is geometrically closest/on top regardless of focus (e.g. a focused
## shape's vertex sitting inside another shape's face would lose to that face, or to some other
## shape's closer vertex) and then get rejected outright below, so the focused vertex/edge/face
## never becomes reachable at all. Trying the scoped pick first fixes that without changing anything
## when there's no active focus/selection (pick_at_cursor_mode_scoped returns NONE immediately then).
func _pick() -> Dictionary:
	if ctx.canvas == null:
		return {"kind": Picker.NONE, "id": -1}
	var scoped := _reject_instance_handle(ctx.canvas.pick_at_cursor_mode_scoped(mode))
	if scoped["kind"] != Picker.NONE:
		return scoped
	var hit := _reject_instance_handle(ctx.canvas.pick_at_cursor_mode(mode))
	if hit["kind"] != Picker.NONE and not ctx.canvas.is_in_edit_scope(hit["kind"], hit["id"]):
		return {"kind": Picker.NONE, "id": -1}
	return hit


## Component/Shape-Component instance geometry is self-healing every resync tick (see
## .claude/docs/COMPONENTS.md) -- a Vertex/Edge/Curve-mode grab on it would just get silently
## reverted next tick, so it's never a valid pick in those 3 modes; Shape mode is the sanctioned
## way to move a whole instance (its offset, not its shape) and is deliberately left untouched.
func _reject_instance_handle(hit: Dictionary) -> Dictionary:
	if mode != Mode.VERTEX and mode != Mode.EDGE and mode != Mode.CURVE:
		return hit
	if hit["kind"] == SelectionModel.Kind.VERTEX and _vertex_is_instance_locked(hit["id"]):
		return {"kind": Picker.NONE, "id": -1}
	if hit["kind"] == SelectionModel.Kind.EDGE and _edge_is_instance_locked(hit["id"]):
		return {"kind": Picker.NONE, "id": -1}
	return hit


## True when `vid` belongs to some Component or Shape Component instance's own cloned geometry
## (`ComponentOps.owning_instance_vertex`/`ShapeComponentOps.owning_instance_vertex`), or to the
## Border derived from a shape instance (`is_instance_border_vertex` -- its vertices are minted by
## add_border, so they're in no instance map, but they're just as derived).
func _vertex_is_instance_locked(vid: int) -> bool:
	return not ComponentOps.owning_instance_vertex(ctx.doc, vid).is_empty() \
		or not ShapeComponentOps.owning_instance_vertex(ctx.doc, vid).is_empty() \
		or ShapeComponentOps.is_instance_border_vertex(ctx.doc, vid)


func _edge_is_instance_locked(eid: int) -> bool:
	var e := ctx.doc.edges.get_edge(eid)
	return e != null and _vertex_is_instance_locked(e.a)


## The edge (if any) whose handle(s) Edge mode should show right now: the directly-hovered edge,
## or — so handles don't vanish as the cursor leaves the chord to reach the handle — the lone
## selected edge. `hit` already comes from `_pick()`, which filters instance-locked edges out of
## the hovered case; the selected-edge fallback needs its own check since a stale selection can
## outlive a mode switch (e.g. selected whole in Shape mode, then switched to Curve).
func _curve_handle_target(hit: Dictionary) -> int:
	if hit["kind"] == SelectionModel.Kind.EDGE:
		return hit["id"]
	var sel := _curve_handle_pins()
	if sel.size() == 1:
		return sel[0]
	return -1


## The selected edges whose handles stay pinned on screen no matter where the cursor is (see
## CanvasView.set_curve_handle_pins). Without this, hovering some *other* curve replaced the
## selected edge as `_curve_handle_target`'s answer and its handles blinked out mid-edit -- a
## selected edge is exactly the thing the user is working on, so its handles must survive the
## cursor wandering over a neighbour. Instance-locked edges are filtered out for the same reason
## the hovered case is (`_pick()` drops them): their geometry isn't editable here, and a stale
## selection can outlive a mode switch (e.g. selected whole in Shape mode, then switched to Curve).
func _curve_handle_pins() -> Array[int]:
	var out: Array[int] = []
	for eid in ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		if not _edge_is_instance_locked(eid):
			out.append(eid)
	return out


## Pushes the Curve-mode handle overlay (hovered edge + pinned selection) to the canvas. Called on
## every hover and, via `refresh_curve_handles`, whenever the selection changes without the mouse
## having moved.
func _push_curve_handles(hit: Dictionary) -> void:
	ctx.canvas.set_curve_handles(_curve_handle_target(hit))
	ctx.canvas.set_curve_handle_pins(_curve_handle_pins())


## Re-pushes the pinned handles after a selection change that no hover followed (e.g. selecting an
## edge from the Layers panel, or Esc clearing the selection) -- editor_shell calls this from
## _on_selection_changed while Curve mode is active. Leaves the hovered edge alone: the cursor
## hasn't moved, so `on_hover`'s answer for it still stands.
func refresh_curve_handles() -> void:
	if ctx.canvas == null or mode != Mode.CURVE:
		return
	ctx.canvas.set_curve_handle_pins(_curve_handle_pins())


## Tries to start a HANDLE drag on the edge currently shown by the canvas overlay. Returns true
## (and switches state) if the press landed on its handle.
##
## A still-STRAIGHT edge exposes exactly one handle (its chord midpoint), and dragging it always
## bends into QUAD -- CUBIC has no slot-1 handle to grab until it already IS cubic. So an intended
## default of CUBIC can't be honored at grab time without changing what the user is dragging
## mid-gesture; it's recorded here and applied on release instead (`on_released`), by which point
## the QUAD -> CUBIC degree elevation is exact and the drag felt identical.
func _try_grab_handle() -> bool:
	if ctx.canvas == null:
		return false
	var scope := ctx.canvas.curve_handle_scope_ids()
	if scope.is_empty():
		return false
	var hit := ctx.canvas.pick_curve_handle_at_cursor(scope)
	if hit["edge_id"] == -1:
		return false
	_handle_edge_id = hit["edge_id"]
	_handle_idx = hit["handle_idx"]
	var e := ctx.doc.edges.get_edge(_handle_edge_id)
	_handle_promote_cubic = e != null and e.curve == EdgeData.CurveKind.STRAIGHT \
			and ctx.curve_default_kind == EdgeData.CurveKind.CUBIC
	# Grabbing a handle selects its edge. Handles are shown for the merely-HOVERED edge too
	# (_curve_handle_target), so without this, bending an unselected edge left nothing selected: the
	# handles vanished the moment the cursor left the chord after release, the CurveKindPanel fell
	# back to showing the default, and the edge lost its selection highlight -- it read as the bend
	# deselecting the curve. Only replaces the selection when the grabbed edge isn't already in it,
	# so grabbing one handle of a multi-edge selection doesn't collapse it to that one edge.
	if not ctx.selection.has(SelectionModel.Kind.EDGE, _handle_edge_id):
		ctx.selection.select_only(SelectionModel.Kind.EDGE, _handle_edge_id)
	_last_bend_edge_id = _handle_edge_id
	_last_bend_slot = e.handle_slot(_handle_idx) if e != null else 0
	_state = HANDLE
	return true


## Curve mode, Alt+click on a neighbor of the lone selected curved edge: bends the clicked edge
## (TopologyOps.continue_curve_to_neighbor) so its own curve continues the selected edge's tangent
## across their shared vertex, then selects it (replacing the old selection) so it's immediately
## draggable/cyclable like any other freshly-picked curve. A no-op (falls through to the normal
## grab-handle/select path) unless Alt is held, exactly one curved edge is selected, and the click
## actually lands on a different edge.
## `alt_held` is read from the live `Input` state at the `on_pressed` call site (not polled here
## directly) so a test can drive this deterministically instead of faking global key state -- same
## seam idiom `_try_add_extra_handle`'s `ctrl_held` uses.
func _try_continue_curve_to_neighbor(alt_held: bool) -> bool:
	if ctx.canvas == null or not alt_held:
		return false
	var sel := ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.size() != 1:
		return false
	var hit := _pick()
	if hit["kind"] != SelectionModel.Kind.EDGE or hit["id"] == sel[0]:
		return false
	var target_id: int = hit["id"]
	ctx.begin_change()
	if not TopologyOps.continue_curve_to_neighbor(ctx.doc, sel[0], target_id):
		ctx.end_change()
		return false
	ctx.selection.select_only(SelectionModel.Kind.EDGE, target_id)
	ctx.end_change()
	DebugLog.line("[edit] continue-curve e%d -> e%d" % [sel[0], target_id])
	return true


## Curve mode, Ctrl+click on an already-curved (QUAD/CUBIC) edge's body: adds a new extra "force"
## handle at the slot nearest the click (always slot 0 for QUAD; whichever end of the curve the
## click is nearer to for CUBIC) and immediately starts dragging it, one undo -- same "press-on-body
## commits + drags in one gesture" idiom Vertex mode's insert-on-edge uses. Only reachable when
## `_try_grab_handle` didn't already grab an existing handle first, so this never fires on top of one.
## `ctrl_held` is read from the live `Input` state at the `on_pressed` call site (not polled here
## directly) so a test can drive this deterministically instead of faking global key state.
func _try_add_extra_handle(ctrl_held: bool) -> bool:
	if ctx.canvas == null or not ctrl_held:
		return false
	var eid := ctx.canvas.curve_handle_edge_id()
	if eid == -1:
		return false
	var e := ctx.doc.edges.get_edge(eid)
	if e == null or e.curve == EdgeData.CurveKind.STRAIGHT:
		return false
	var pa := Vector2(ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(ctx.doc.vertices.get_pos(e.b))
	var world := ctx.canvas.cursor_world()
	var slot := 0
	if e.curve == EdgeData.CurveKind.CUBIC:
		slot = 0 if e.nearest_t(pa, pb, world) < 0.5 else 1
	ctx.begin_change()
	var idx := e.add_extra_handle(slot, pa, pb, world)
	if idx == -1:
		ctx.end_change()
		return false
	_change_open = true
	_handle_edge_id = eid
	_handle_idx = idx
	_last_bend_edge_id = eid
	_last_bend_slot = slot
	_state = HANDLE
	ctx.emit_live_change()
	DebugLog.line("[edit] extra-handle add e%d slot=%d idx=%d" % [eid, slot, idx])
	return true


## Curve mode right-click on an extra handle removes just that handle (one undo), instead of the
## whole-curve straighten a right-click elsewhere in Curve mode still does. Returns false (falling
## through to that straighten) for a right-click anywhere else, including on the primary handle.
func _try_remove_extra_handle() -> bool:
	if ctx.canvas == null:
		return false
	var scope := ctx.canvas.curve_handle_scope_ids()
	if scope.is_empty():
		return false
	var hit := ctx.canvas.pick_curve_handle_at_cursor(scope)
	if hit["edge_id"] == -1:
		return false
	var eid: int = hit["edge_id"]
	var e := ctx.doc.edges.get_edge(eid)
	if e == null or not e.handle_is_extra(hit["handle_idx"]):
		return false
	ctx.begin_change()
	e.remove_extra_handle(hit["handle_idx"])
	ctx.end_change()
	DebugLog.line("[edit] extra-handle remove e%d idx=%d" % [eid, hit["handle_idx"]])
	return true


## Applies ctx.curve_default_kind to an edge the user just finished bending out of STRAIGHT (the
## grab-time decision recorded in _try_grab_handle). Only ever upgrades the QUAD the drag itself
## produced into CUBIC, and only via the exact degree elevation, so the released curve is pixel-
## identical to what was on screen mid-drag -- it just gains the two endpoint handles. Runs inside
## the drag's own still-open undo step, so it costs no extra step of its own.
func _apply_curve_default_kind() -> void:
	if not _handle_promote_cubic:
		return
	var e := ctx.doc.edges.get_edge(_handle_edge_id)
	if e == null or e.curve != EdgeData.CurveKind.QUAD:
		return
	var pa := Vector2(ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(ctx.doc.vertices.get_pos(e.b))
	e.set_kind_converted(pa, pb, EdgeData.CurveKind.CUBIC)
	ctx.emit_live_change()


## Which slot CurveKindPanel's Mirror button copies FROM: the one whose handle was dragged most
## recently, when that edge is still part of the selection, else slot 0 (the `a`-side handle). So
## "shape one end, click Mirror" always reads as "copy what I just did to the other end", and a
## selection the user hasn't bent yet gets the predictable a -> b direction.
func last_bend_slot_for(edge_ids: Array[int]) -> int:
	return _last_bend_slot if edge_ids.has(_last_bend_edge_id) else 0


## Curve mode: makes every selected CUBIC edge symmetric about its own middle, by mirroring the
## last-dragged handle's bow onto the opposite endpoint (see last_bend_slot_for). One undo step,
## skipped entirely when nothing would change -- straight/quad edges have no second slot to mirror
## onto, so a selection without a CUBIC in it is a no-op.
func mirror_curve_to_other_end() -> void:
	if mode != Mode.CURVE:
		return
	var sel := ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.is_empty():
		return
	# Read-only pre-check before begin_change, which snapshots unconditionally.
	if not TopologyOps.any_edge_of_kind(ctx.doc, sel, EdgeData.CurveKind.CUBIC):
		return
	var from_slot := last_bend_slot_for(sel)
	ctx.begin_change()
	var changed := TopologyOps.mirror_edge_curve_slots(ctx.doc, sel, from_slot)
	ctx.end_change()
	DebugLog.line("[edit] mirror-curve slot=%d edges=%d" % [from_slot, changed])


## Curve mode: advances every selected edge's curve kind STRAIGHT -> QUAD -> CUBIC -> STRAIGHT (one
## undo step), converting control points as it goes (TopologyOps.set_edges_curve_kind) so the curves
## don't jump. A mixed selection restarts the cycle at STRAIGHT, which is the one kind that
## unambiguously means the same thing for every edge in it. No-op outside Curve mode, with nothing
## selected, or when the target kind changes nothing.
func cycle_curve_kind() -> void:
	if mode != Mode.CURVE:
		return
	var sel := ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.is_empty():
		return
	var common := TopologyOps.common_curve_kind(ctx.doc, sel)
	var next := EdgeData.CurveKind.STRAIGHT if common == -1 else (common + 1) % 3
	# Read-only pre-check before begin_change, which snapshots unconditionally (no diff-after check
	# exists) -- same reason has_curved_neighbor gates the plain-click auto-fit path. Only bites
	# when every selected id is dangling, since `next` differs from `common` by construction.
	if not TopologyOps.any_edge_of_other_kind(ctx.doc, sel, next):
		return
	ctx.begin_change()
	var changed := TopologyOps.set_edges_curve_kind(ctx.doc, sel, next)
	ctx.end_change()
	DebugLog.line("[edit] kind=%s edges=%d" % [DebugLog.enum_name(EdgeData.CurveKind.keys(), next), changed])


## Curve mode, middle-click: advances the curve kind of the one edge directly under the cursor
## (STRAIGHT -> QUAD -> CUBIC -> STRAIGHT), converting control points as it goes so the drawn curve
## doesn't jump -- the pointer twin of the 0-key `cycle_curve_kind` above, which acts on the whole
## edge selection instead. Deliberately ignores AND never touches the selection: the target is
## whatever the cursor is on, so a middle-click can retype a neighbour mid-edit without collapsing
## a multi-edge selection the user built up. Returns true when it consumed the click, so the
## shell's own middle-click gesture (hide, see CanvasHide) stays untouched everywhere else. Picks
## through the normal `_pick()`, so an instance's cloned geometry is filtered out exactly as it is
## for hover/grab (its curve edit would be reverted by the next resync tick anyway).
func cycle_curve_kind_at_cursor() -> bool:
	if mode != Mode.CURVE or ctx.canvas == null:
		return false
	var hit := _pick()
	if hit["kind"] != SelectionModel.Kind.EDGE:
		return false
	var eid: int = hit["id"]
	var e := ctx.doc.edges.get_edge(eid)
	if e == null:
		return false
	var next := (e.curve + 1) % 3
	var ids: Array[int] = [eid]
	ctx.begin_change()
	TopologyOps.set_edges_curve_kind(ctx.doc, ids, next)
	ctx.end_change()
	DebugLog.line("[edit] kind=%s e%d" % [DebugLog.enum_name(EdgeData.CurveKind.keys(), next), eid])
	return true


## Sets the dragged handle to the live cursor position. By default this snaps to the nearest
## 0.1-cell (decimal grid) -- same resolution a decimal-grid-toggled vertex drag gets (see
## _decimal_active), but on by default here rather than opted into: a curve handle's exact grid
## alignment matters far less than a vertex's. CurveKindPanel's "Snap Handle Grid" checkbox
## (ctx.curve_handle_decimal_grid) turns it off for genuinely free handle placement -- the magnet
## align below still applies then, since it snaps onto real neighbouring handles rather than a
## grid. Also magnet-snaps toward another
## curve handle's x/y in the same shape (see _apply_handle_alignment) within the match tolerance.
## While ctx.curve_angle_snap is on instead (opt-in, CurveKindPanel's own checkbox), the handle's
## angle around its own anchor rounds to ctx.handle_angle_snap_deg, same idiom
## GradientHandleTool._drag_handle's p1 handle uses around p0. Lazily opens the undo step on the
## first actual move (mirrors the MOVE gesture's convention so a click-without-drag on a handle
## costs nothing).
func _drag_handle() -> void:
	var e := ctx.doc.edges.get_edge(_handle_edge_id)
	if e == null:
		return
	var pa := Vector2(ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(ctx.doc.vertices.get_pos(e.b))
	var world := ctx.canvas.cursor_world()
	if ctx.curve_angle_snap:
		# The handle's own anchor is its pivot -- chord midpoint for QUAD's slot 0, `a`/`b` for
		# CUBIC's two slots (EdgeData._handle_anchor) -- same "angle-snap around a pivot instead of
		# the usual grid rounding" idiom GradientHandleTool's p1 handle uses around p0. Skips both
		# the decimal-grid rounding AND the magnet-align below, for the same reason gradient's does:
		# forcing an already-precise trig position onto the 0.1 grid would fight the snap.
		var anchor := e.handle_anchors(pa, pb)[_handle_idx]
		world = HandleAlign.snap_angle(anchor, world, ctx.handle_angle_snap_deg)
		ctx.canvas.clear_handle_alignment_guides()
	else:
		if ctx.curve_handle_decimal_grid:
			world = (world * 10.0).round() / 10.0
		world = _apply_handle_alignment(world)
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	e.set_control_from_world(pa, pb, _handle_idx, world)
	ctx.emit_live_change()


## Magnet-snaps a dragged curve handle's raw (already decimal-grid-snapped) position toward another
## handle's x and/or y within the shared shape (see TopologyOps.boundary_edge_ids) -- "of their
## kind" means only other curve handle points, on the same edge or a sibling boundary edge, never a
## vertex or a different shape's handle. Feeds the
## match to the canvas's handle-alignment guide overlay every call, same "Figma dashed guide line"
## idiom EditTool's own vertex-drag _apply_alignment already uses (see HandleAlign.snap for why this
## is a separate, simpler single-point version of that).
func _apply_handle_alignment(raw: Vector2) -> Vector2:
	if ctx.canvas == null:
		return raw
	var candidates: Array[Vector2] = []
	for eid in _shape_edges_for(_handle_edge_id):
		var edge := ctx.doc.edges.get_edge(eid)
		if edge == null:
			continue
		var pa := Vector2(ctx.doc.vertices.get_pos(edge.a))
		var pb := Vector2(ctx.doc.vertices.get_pos(edge.b))
		var pts := edge.handle_points(pa, pb)
		for i in pts.size():
			if eid == _handle_edge_id and i == _handle_idx:
				continue  # the handle being dragged isn't a candidate for itself
			candidates.append(pts[i])
	var res := HandleAlign.snap(raw, candidates, ctx.canvas.world_align_tol())
	ctx.canvas.set_handle_alignment_guides(res["has_x"], res["x"], res["has_y"], res["y"], res["highlight"])
	return res["point"]


## The edge set making up `edge_id`'s own "shape" (same unit TopologyOps.shape_component/
## layer_shapes use) -- its owning face's whole boundary_edge_ids (every edge is always part of
## some face's loop by construction; falls back to just itself for a malformed/orphan edge).
func _shape_edges_for(edge_id: int) -> Array[int]:
	var fid := TopologyOps.face_owning_edge(ctx.doc, edge_id)
	if fid == -1:
		return [edge_id]
	return TopologyOps.boundary_edge_ids(ctx.doc, fid)


## Public wrapper for the shell's right-click arrange menu: selects `kind`/`id` like a plain click
## (Shape mode still expands to the whole connected component) without disturbing an existing
## selection that already contains it -- callers check `ctx.selection.has()` first.
func ensure_selected(kind: int, id: int) -> void:
	_select_target(kind, id, false)


func _select_target(kind: int, id: int, additive: bool) -> void:
	if mode == Mode.SHAPE or mode == Mode.LAYER:
		var comp := _visible_only(TopologyOps.connected_component(ctx.doc, kind, id)) if mode == Mode.SHAPE \
			else TopologyOps.layer_component(ctx.doc, TopologyOps.layer_of(ctx.doc, kind, id))
		if not additive and _component_fully_selected(comp):
			return  # the whole clicked shape (not just the one picked primitive) is already part of
			# the (possibly multi-shape) selection -- keep it intact for drag
		# ONE `changed` emission for the whole component, never one per id -- see
		# SelectionModel.add_sets for what a per-id loop costs on a big shape/layer.
		var cv := PackedInt32Array(comp["vertices"])
		var ce := PackedInt32Array(comp["edges"])
		var cf := PackedInt32Array(comp["faces"])
		# Shape mode floods every linked shape in at once; the one clicked is still the first pick
		# (SelectionModel.face_anchor, the Layers panel's edit-focus seed).
		var picked := _picked_face(kind, id) if mode == Mode.SHAPE else -1
		if additive:
			ctx.selection.add_sets(cv, ce, cf, PackedInt32Array(), picked)
		else:
			ctx.selection.select_sets(cv, ce, cf, PackedInt32Array(), picked)
		return
	if additive:
		ctx.selection.toggle(kind, id)
	elif not ctx.selection.has(kind, id):
		ctx.selection.select_only(kind, id)


## The face a pick landed on, or -1 for a vertex (no one shape owns it).
func _picked_face(kind: int, id: int) -> int:
	if kind == SelectionModel.Kind.FACE:
		return id
	if kind == SelectionModel.Kind.EDGE:
		return TopologyOps.face_owning_edge(ctx.doc, id)
	return -1


## Whether every vertex/edge/face in `comp` (a connected_component result) is already in the current
## selection -- checking only the one raw picked primitive (a single shared vertex, say) is not
## enough: two distinct shapes can share a vertex, and clicking that shared vertex while a DIFFERENT
## shape is selected must still reflood to the shape actually under the cursor, not silently keep the
## old selection (which would then drag only that one shared vertex while the rest of the newly
## -clicked shape stays put -- a real bug, see DEVLOG 2026-08-11 (7)).
func _component_fully_selected(comp: Dictionary) -> bool:
	for v in comp["vertices"]:
		if not ctx.selection.has(SelectionModel.Kind.VERTEX, int(v)):
			return false
	for e in comp["edges"]:
		if not ctx.selection.has(SelectionModel.Kind.EDGE, int(e)):
			return false
	for f in comp["faces"]:
		if not ctx.selection.has(SelectionModel.Kind.FACE, int(f)):
			return false
	return true


## Builds the drag set from the current selection and enters MOVE. A vertex sitting off-grid (a
## Free-mode Duplicate & Scale placement, or a prior modifier-held decimal drag) is always draggable
## -- only the resulting move's snap resolution depends on whether a modifier is held (see
## _decimal_active/_drag_delta), never whether the drag can start at all.
func _begin_move_from_selection() -> void:
	_move_vertices.clear()
	_orig_pos.clear()
	var vset: Dictionary[int, bool] = {}
	for vid in ctx.selection.of_kind(SelectionModel.Kind.VERTEX):
		vset[vid] = true
	for eid in ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var e := ctx.doc.edges.get_edge(eid)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	# A moved vertex or edge end on a compound's cut line takes its twin on the neighbouring piece with
	# it, or the pieces part (SeamTwins). A selected FACE's loop does not: moving one piece on its own
	# is detaching it, and dragging its twins would stretch the neighbours instead.
	var picked: Array[int] = []
	for vid in vset:
		picked.append(vid)
	for twin in SeamTwins.of(ctx.doc, picked):
		vset[twin] = true
	for fid in ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var f := ctx.doc.faces.get_face(fid)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	for vid in vset:
		var id := int(vid)
		_move_vertices.append(id)
		_orig_pos[id] = ctx.doc.vertices.get_pos(id)
	_move_one_point = MoveLanding.is_one_point(_orig_pos.values())
	_orig_gradient.clear()
	for fid in TopologyOps.gradient_faces_fully_in(ctx.doc, vset):
		var f := ctx.doc.faces.get_face(fid)
		_orig_gradient[fid] = {"p0": f.gradient.p0, "p1": f.gradient.p1}
	_move_shape_instances.clear()
	for fid in ShapeComponentOps.instances_intersecting_vertex_set(ctx.doc, _move_vertices):
		_move_shape_instances[fid] = ctx.doc.faces.get_face(fid).instance_offset
	_move_layer_instances.clear()
	for lid in ComponentOps.instances_intersecting_vertex_set(ctx.doc, _move_vertices):
		_move_layer_instances[lid] = ctx.doc.layers.get_layer(lid).instance_offset
	_snapshot_move_box()
	_state = MOVE if not _move_vertices.is_empty() else IDLE
	_align_candidates.clear()
	_align_own_shape.clear()
	_align_cand_xs = PackedFloat64Array()
	_align_cand_ys = PackedFloat64Array()
	_align_pending = _state == MOVE


## Layer mode's dragged side (see _apply_alignment_layer): the bounding box of everything this drag
## moves, plus which layers own it -- both snapshotted once at gesture start, mirroring _orig_pos's
## own convention. Cheap enough to always compute; only Layer mode reads it back.
func _snapshot_move_box() -> void:
	_move_layers.clear()
	_move_bbox_min = Vector2.ZERO
	_move_bbox_max = Vector2.ZERO
	var first := true
	for vid in _move_vertices:
		var p: Vector2 = _orig_pos[vid]
		if first:
			_move_bbox_min = p
			_move_bbox_max = p
			first = false
		else:
			_move_bbox_min = _move_bbox_min.min(p)
			_move_bbox_max = _move_bbox_max.max(p)
	for eid in ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var lid := TopologyOps.layer_of(ctx.doc, SelectionModel.Kind.EDGE, eid)
		if lid != -1:
			_move_layers[lid] = true
	for fid in ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var lid := TopologyOps.layer_of(ctx.doc, SelectionModel.Kind.FACE, fid)
		if lid != -1:
			_move_layers[lid] = true


## Candidate vertices this MOVE gesture's alignment snapping can match against: every vertex NOT in
## this drag's own _move_vertices, scoped like _box_vertices (CanvasView.is_in_edit_scope) --
## EXCEPT when the Layers panel has no selection (has_edit_focus() is
## false): is_in_edit_scope's normal "empty focus = everywhere in scope" would make alignment snap
## against the WHOLE document, which this feature deliberately narrows to just the active layer
## instead (_layer_vertex_ids) -- a one-off deviation from every other is_in_edit_scope caller's
## semantics, scoped only to this feature. Snapshotted once at MOVE-gesture start, mirroring
## _move_vertices/_orig_pos's own snapshot convention. Also snapshots _align_own_shape -- every
## vertex TopologyOps.connected_component floods to from a dragged vertex (shared edges/faces, same
## "shape" flood Shape mode itself selects with) -- so a match can be told apart as "the dragged
## shape's own other geometry" vs. "a different shape entirely" for the guide-color split.
## Gathers this MOVE gesture's candidates if the press deferred them (`_align_pending`).
func _ensure_align_candidates() -> void:
	if _align_pending:
		_gather_align_candidates()


func _gather_align_candidates() -> void:
	_align_pending = false
	_align_candidates.clear()
	_align_own_shape.clear()
	_align_cand_xs = PackedFloat64Array()
	_align_cand_ys = PackedFloat64Array()
	if ctx.canvas == null:
		return
	var moving: Dictionary[int, bool] = {}
	for vid in _move_vertices:
		moving[vid] = true
	if mode == Mode.LAYER:
		_gather_align_candidates_layer(moving)  # different scope AND different match unit -- see below
		return
	var parts := TopologyOps.parts_by_primary(ctx.doc)
	for vid in _move_vertices:
		if _align_own_shape.has(vid):
			continue
		var comp := TopologyOps.connected_component_using(ctx.doc, SelectionModel.Kind.VERTEX, vid, parts)
		for v in comp["vertices"]:
			_align_own_shape[int(v)] = true
	# Only the scope's own vertices are walked, never the whole document: with a Layers-panel focus
	# that is the focus set itself (is_in_edit_scope's other half -- "touched by the selection" --
	# is exactly the vertices being dragged, which are excluded anyway), else the active layer's.
	var pool: Array[int] = ctx.canvas.edit_focus_ids() if ctx.canvas.has_edit_focus() \
		else _layer_vertex_ids(ctx.active_layer)
	pool.sort()  # document (id) order, as the whole-store walk this replaced produced
	for vid in pool:
		if moving.has(vid) or not ctx.doc.vertices.has(vid):
			continue
		if not ctx.canvas.vertex_visible(vid):
			continue
		_align_candidates.append(vid)


## Every vertex on `layer_id` -- VertexStore carries no layer field itself, so this is inferred from
## the layer-tagged edges and faces using it: the endpoints of the layer's edges and the loops of its
## faces. A vertex touching neither belongs to no layer and is never an active-layer candidate.
func _layer_vertex_ids(layer_id: int) -> Array[int]:
	var seen: Dictionary[int, bool] = {}
	for eid in ctx.doc.edges.ids_in_layer(layer_id):
		var e := ctx.doc.edges.get_edge(eid)
		seen[e.a] = true
		seen[e.b] = true
	for fid in ctx.doc.faces.ids_in_layer(layer_id):
		for v in ctx.doc.faces.get_face(fid).loop:
			seen[int(v)] = true
	var out: Array[int] = []
	for vid in seen:
		out.append(vid)
	return out


## Layer mode's own candidate scan (see _apply_alignment_layer for the match itself). Two deliberate
## differences from the general version above:
##
## * SCOPE -- the Layers-panel edit focus is ignored entirely. Every other caller of
##   is_in_edit_scope narrows to the focused layer/shape, but in Layer mode that focus IS the layer
##   being dragged (clicking a layer row sets both the focus and the selection), so scoping down
##   left the candidate list empty and no guide could ever appear -- a layer was the one thing that
##   could never be lined up against anything. Candidates here are every OTHER visible, unlocked
##   layer (_move_layers holds the dragged ones). This is the second one-off deviation from
##   is_in_edit_scope's semantics, alongside the active-layer fallback documented above.
## * UNIT -- besides each candidate vertex's own x/y, every candidate layer contributes its bbox
##   anchors (left/center/right, top/middle/bottom), so a dragged layer can snap edge-to-edge or
##   center-to-center with a neighbor, not just onto some individual point of it. Coordinates are
##   deduped (whole-grid geometry repeats the same few values constantly) to keep the per-frame
##   BboxAlign scan short.
func _gather_align_candidates_layer(moving: Dictionary[int, bool]) -> void:
	var xs: Dictionary[float, bool] = {}
	var ys: Dictionary[float, bool] = {}
	var seen: Dictionary[int, bool] = {}
	for lid in ctx.doc.layers.order():
		if _move_layers.has(lid):
			continue
		if not ctx.doc.layers.is_visible(lid) or ctx.doc.layers.is_locked(lid):
			continue
		var lo := Vector2.ZERO
		var hi := Vector2.ZERO
		var any := false
		for v in TopologyOps.layer_component(ctx.doc, lid)["vertices"]:
			var vid := int(v)
			if moving.has(vid) or seen.has(vid) or not ctx.canvas.vertex_visible(vid):
				continue
			seen[vid] = true
			var p := ctx.doc.vertices.get_pos(vid)
			_align_candidates.append(vid)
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
	_align_cand_xs = BboxAlign.on_grid_only(PackedFloat64Array(xs.keys()))
	_align_cand_ys = BboxAlign.on_grid_only(PackedFloat64Array(ys.keys()))


## The box's moving corner: the live fractional cursor, not the pre-rounded `cell`, so a box spans
## any world rect from `_press_world` (a vertex between whole cells can be boxed alone). `cell` is
## the fallback with no canvas.
func _box_corner(cell: Vector2i) -> Vector2:
	return ctx.canvas.cursor_world() if ctx.canvas != null else Vector2(cell)


## Box-select is mode-aware (mirrors click-select): each mode boxes only its own kind, so an Edge-mode
## drag yields a clean multi-edge selection. Shape mode expands every boxed entity to its whole
## connected component. Edges/faces are limited to visible, unlocked layers; vertices are layer-agnostic.
func _apply_box(end: Vector2) -> void:
	match mode:
		Mode.VERTEX:
			_box_vertices(end)
		Mode.EDGE, Mode.CURVE:
			_box_edges(end)
		Mode.FACE:
			_box_faces(end)
		Mode.SHAPE:
			_box_shapes(end)
		Mode.LAYER:
			_box_layers(end)


## Every _box_* below scope-checks (`CanvasView.is_in_edit_scope`) against candidates gathered
## into a local list first, and only mutates `ctx.selection` once the whole scan is done -- adding
## as it goes would make an already-boxed sibling (sharing a vertex/owner) start passing the
## selection-based scope tier mid-loop, silently widening what the rest of the box picks up.
func _box_vertices(end: Vector2) -> void:
	var hits: Array[int] = []
	for vid in ctx.doc.vertices.ids():
		if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
			continue
		if ctx.canvas != null and not ctx.canvas.vertex_visible(vid):
			continue
		if _in_rect(ctx.doc.vertices.get_pos(vid), _press_world, end):
			hits.append(vid)
	ctx.selection.add_sets(PackedInt32Array(hits), PackedInt32Array(), PackedInt32Array())


func _box_edges(end: Vector2) -> void:
	var hits: Array[int] = []
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for eid in ctx.doc.edges.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.EDGE, eid):
				continue
			var e := ctx.doc.edges.get_edge(eid)
			if not TopologyOps.edge_visible(ctx.doc, eid):
				continue
			if _in_rect(ctx.doc.vertices.get_pos(e.a), _press_world, end) and _in_rect(ctx.doc.vertices.get_pos(e.b), _press_world, end):
				hits.append(eid)
	ctx.selection.add_sets(PackedInt32Array(), PackedInt32Array(hits), PackedInt32Array())


func _box_faces(end: Vector2) -> void:
	var hits: Array[int] = []
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for fid in ctx.doc.faces.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.FACE, fid):
				continue
			if not TopologyOps.face_visible(ctx.doc, fid):
				continue
			if _loop_in_rect(ctx.doc.faces.get_face(fid).loop, _press_world, end):
				hits.append(fid)
	ctx.selection.add_sets(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(hits))


## Shape mode: every vertex inside the box seeds its connected component; the union of those
## components (vertices + edges + faces) is selected, so whole shapes come along.
func _box_shapes(end: Vector2) -> void:
	var parts := TopologyOps.parts_by_primary(ctx.doc)
	var seen: Dictionary[int, bool] = {}
	var hit_v: Dictionary[int, bool] = {}
	var hit_e: Dictionary[int, bool] = {}
	var hit_f: Dictionary[int, bool] = {}
	for vid in ctx.doc.vertices.ids():
		if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
			continue
		if ctx.canvas != null and not ctx.canvas.vertex_visible(vid):
			continue
		if seen.has(vid) or not _in_rect(ctx.doc.vertices.get_pos(vid), _press_world, end):
			continue
		var comp := TopologyOps.connected_component_using(ctx.doc, SelectionModel.Kind.VERTEX, vid, parts)
		for v in comp["vertices"]:
			seen[int(v)] = true
			hit_v[int(v)] = true
		for e in comp["edges"]:
			hit_e[int(e)] = true
		for f in comp["faces"]:
			hit_f[int(f)] = true
	var filtered := _visible_only({"vertices": hit_v.keys(), "edges": hit_e.keys(), "faces": hit_f.keys()})
	ctx.selection.add_sets(PackedInt32Array(filtered["vertices"]), PackedInt32Array(filtered["edges"]),
		PackedInt32Array(filtered["faces"]))


## Layer mode: every layer/sub-layer touched by an edge or face inside the box gets its whole
## layer_component unioned into the selection (scan-then-commit-once, same reason as _box_shapes'
## own comment above).
func _box_layers(end: Vector2) -> void:
	var layer_ids: Dictionary[int, bool] = {}
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for eid in ctx.doc.edges.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.EDGE, eid):
				continue
			var e := ctx.doc.edges.get_edge(eid)
			if not TopologyOps.edge_visible(ctx.doc, eid):
				continue
			if _in_rect(ctx.doc.vertices.get_pos(e.a), _press_world, end) and _in_rect(ctx.doc.vertices.get_pos(e.b), _press_world, end):
				layer_ids[layer_id] = true
		for fid in ctx.doc.faces.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.FACE, fid):
				continue
			if not TopologyOps.face_visible(ctx.doc, fid):
				continue
			if _loop_in_rect(ctx.doc.faces.get_face(fid).loop, _press_world, end):
				layer_ids[layer_id] = true
	var lv := PackedInt32Array()
	var le := PackedInt32Array()
	var lf := PackedInt32Array()
	for lid in layer_ids:
		var comp := TopologyOps.layer_component(ctx.doc, int(lid))
		lv.append_array(PackedInt32Array(comp["vertices"]))
		le.append_array(PackedInt32Array(comp["edges"]))
		lf.append_array(PackedInt32Array(comp["faces"]))
	ctx.selection.add_sets(lv, le, lf)


func _loop_in_rect(loop: PackedInt32Array, a: Vector2, b: Vector2) -> bool:
	for v in loop:
		if not _in_rect(ctx.doc.vertices.get_pos(int(v)), a, b):
			return false
	return not loop.is_empty()


## TopologyOps.connected_component floods across shared vertices/edges with no visibility check of
## its own, so a hidden shape (or one on a hidden layer/sub-layer) touching a visible one rides
## along for free -- both Shape mode's box-select and its plain click (_select_target) flood a seed
## into a whole component and must filter the result before it ever reaches ctx.selection. Edges/
## faces are dropped by their own hidden flag + (cascading) layer visibility; vertices keep the
## looser CanvasView.vertex_visible test, since a vertex shared with a still-visible owner must stay
## selectable.
func _visible_only(comp: Dictionary) -> Dictionary:
	var verts: Array[int] = []
	var edges: Array[int] = []
	var faces: Array[int] = []
	for v in comp["vertices"]:
		if not TopologyOps.vertex_visible(ctx.doc, int(v)):
			continue
		verts.append(int(v))
	for e in comp["edges"]:
		if not TopologyOps.edge_visible(ctx.doc, int(e)):
			continue
		edges.append(int(e))
	for f in comp["faces"]:
		if not TopologyOps.face_visible(ctx.doc, int(f)):
			continue
		faces.append(int(f))
	return {"vertices": verts, "edges": edges, "faces": faces}


func _in_rect(p: Vector2, a: Vector2, b: Vector2) -> bool:
	var lo := a.min(b)
	var hi := a.max(b)
	return p.x >= lo.x and p.x <= hi.x and p.y >= lo.y and p.y <= hi.y


## Locks a move delta to the nearest of the 8 cardinal/diagonal directions (Shift while dragging).
func _constrain(d: Vector2i) -> Vector2i:
	var ax := absi(d.x)
	var ay := absi(d.y)
	if ax > ay * 2:
		return Vector2i(d.x, 0)
	if ay > ax * 2:
		return Vector2i(0, d.y)
	var m := mini(ax, ay)
	return Vector2i(signi(d.x) * m, signi(d.y) * m)


## Fractional analog of _constrain -- decimal-grid dragging's own Shift cardinal/45° lock.
func _constrain_fractional(d: Vector2) -> Vector2:
	var ax := absf(d.x)
	var ay := absf(d.y)
	if ax > ay * 2.0:
		return Vector2(d.x, 0.0)
	if ay > ax * 2.0:
		return Vector2(0.0, d.y)
	var m := minf(ax, ay)
	return Vector2(signf(d.x) * m, signf(d.y) * m)


## Whether this frame's drag/insert should snap to 0.1 (true) or the whole integer grid (false).
## Reads the user's persisted View Options "decimal grid" toggle (CanvasView.is_pref_decimal_grid) --
## same toggle that drives the canvas's own decimal sub-grid overlay. Never evaluated while
## mode == CURVE (unreachable from that mode's call sites, which never gate on grid alignment at
## all), so no explicit mode check is needed here.
func _decimal_active() -> bool:
	if _modifier_override != null:
		return _modifier_override
	return ctx.canvas != null and ctx.canvas.is_pref_decimal_grid()


## Test seam: forces _decimal_active()'s result instead of depending on the global Input singleton's
## real key state (which no test in this suite fakes). Pass null to restore live polling.
func set_modifier_override_for_test(v) -> void:
	_modifier_override = v
