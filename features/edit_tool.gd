class_name EditTool
extends Tool
## Polygon2D-style direct manipulation with four sub-modes (Vertex/Edge/Face/Shape). Grab-on-press:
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

enum Mode { VERTEX, EDGE, FACE, SHAPE, CURVE }
enum { IDLE, MOVE, BOX, HANDLE }

var mode: int = Mode.VERTEX

var _state := IDLE
var _press_cell := Vector2i.ZERO
var _press_world := Vector2.ZERO  # fractional cursor pos at press time -- only read in decimal-grid mode
var _change_open := false
var _move_vertices: Array[int] = []
var _orig_pos: Dictionary[int, Vector2] = {}
var _orig_gradient: Dictionary[int, Dictionary] = {}  # face id -> {p0, p1} for faces fully inside
# _move_vertices (a whole-shape drag), so a gradient face's axis rides along with the shape instead
# of staying pinned at its old world position -- see CLAUDE.md "Gradient fills" / FaceGradient's own
# header comment: p0/p1 are ABSOLUTE positions, unlike a vertex-relative curve cp1/cp2 offset.
var _align_candidates: Array[int] = []
var _align_own_shape: Dictionary[int, bool] = {}  # vertex ids TopologyOps.connected_component floods
# to from any dragged vertex -- "same shape as what's being dragged" for the guide-color split
var _handle_edge_id := -1
var _handle_idx := -1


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
		ctx.end_change()
	_state = IDLE
	_change_open = false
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
	if mode == Mode.SHAPE and hit["kind"] != Picker.NONE:
		ctx.canvas.clear_hover()
		ctx.canvas.set_hover_preview(TopologyOps.connected_component(ctx.doc, hit["kind"], hit["id"]))
	else:
		ctx.canvas.clear_hover_preview()
		ctx.canvas.set_hover(hit["kind"], hit["id"])
	# Vertex mode over an edge: a press inserts a vertex at `_insert_point(cell)` — preview that
	# point. Gated by _can_insert_on(id) so the ghost never promises an insert on_pressed will
	# actually refuse (an off-grid edge with the decimal grid off) -- a stale ghost there used to
	# make the press silently fall through to selecting/dragging the edge body instead, looking like
	# Edge mode had taken over.
	if mode == Mode.VERTEX and hit["kind"] == SelectionModel.Kind.EDGE and _can_insert_on(hit["id"]):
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
	# the cursor travels off the chord toward the handle itself, which sits away from the edge. Edge
	# mode never shows this — curving an edge is the dedicated Curve tool's job only.
	if mode == Mode.CURVE:
		ctx.canvas.set_curve_handles(_curve_handle_target(hit))
	else:
		ctx.canvas.clear_curve_handles()


func on_pressed(cell: Vector2i, additive: bool) -> void:
	_press_cell = cell
	_press_world = ctx.canvas.cursor_world() if ctx.canvas != null else Vector2(cell)
	_change_open = false
	if ctx.canvas != null:
		ctx.canvas.clear_insert_preview()  # the press commits it; drop the ghost during the gesture
		ctx.canvas.clear_fill_preview()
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
		ctx.canvas.set_select_box(cell, cell)
		return

	# Vertex mode: pressing an edge inserts a vertex and immediately drags it (one undo) — refused on
	# a Free-mode (off-grid) edge unless the decimal grid is on, see _can_insert_on.
	if mode == Mode.VERTEX and kind == SelectionModel.Kind.EDGE and _can_insert_on(id):
		ctx.begin_change()
		_change_open = true
		var v := TopologyOps.insert_vertex_on_edge(ctx.doc, id, _insert_point(cell))
		ctx.canvas.add_edit_focus_vertex(v)
		ctx.selection.select_only(SelectionModel.Kind.VERTEX, v)
		_move_vertices = [v]
		_orig_pos = {v: ctx.doc.vertices.get_pos(v)}
		_orig_gradient.clear()
		_state = MOVE
		_gather_align_candidates()
		ctx.emit_live_change()
		DebugLog.line("[edit] insert v%d on e%d" % [v, id])
		return

	_select_target(kind, id, additive)
	# Curve mode only selects — it never drags the edge body, just its handle(s) (above).
	if mode != Mode.CURVE:
		_begin_move_from_selection()


func on_dragged(cell: Vector2i) -> void:
	if _state == MOVE:
		var delta := _drag_delta(cell)
		if delta == Vector2.ZERO:
			return
		delta = _apply_alignment(delta)
		if not _change_open:
			ctx.begin_change()
			_change_open = true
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
		ctx.canvas.set_select_box(_press_cell, cell)
	elif _state == HANDLE:
		_drag_handle()


## This frame's move delta: whole-cell (grid-snapped) normally, or 0.1-cell fractional when the
## decimal sub-grid is on (ctx.decimal_grid) -- reads the live fractional cursor position instead of
## the pre-rounded integer `cell` param in that case, so a drag can land between whole cells. Shift
## still locks to the nearest cardinal/45° direction either way.
func _drag_delta(cell: Vector2i) -> Vector2:
	if ctx.decimal_grid and ctx.canvas != null:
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
	for vid in _move_vertices:
		var orig: Vector2 = _orig_pos[vid]
		var live_x := orig.x + delta.x
		var live_y := orig.y + delta.y
		for cid in _align_candidates:
			var cp := ctx.doc.vertices.get_pos(cid)
			var dx := absf(live_x - cp.x)
			if dx <= tol and dx < best_dx:
				best_dx = dx
				offset_x = cp.x - live_x
				target_x = cp.x
				best_cid_x = cid
			var dy := absf(live_y - cp.y)
			if dy <= tol and dy < best_dy:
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


## Where a Vertex-mode press-on-edge / Edge-mode right-click-insert actually places the new vertex:
## the raw integer `cell` normally, or the live cursor position snapped to the nearest 0.1 when the
## decimal sub-grid is on (ctx.decimal_grid) -- same "read cursor_world() instead of the pre-rounded
## cell" idiom as _drag_delta, so the insert preview ghost and the actual insert always agree.
func _insert_point(cell: Vector2i) -> Vector2:
	if ctx.decimal_grid and ctx.canvas != null:
		return (ctx.canvas.cursor_world() * 10.0).round() / 10.0
	return Vector2(cell)


## Whether inserting a new vertex on edge `id` is allowed right now: always for an on-grid edge,
## and also for an off-grid one once the decimal grid is on (matching _begin_move_from_selection's
## own off-grid drag unlock — see CLAUDE.md "Decimal (0.1) sub-grid"). Without this exception, a
## press on an off-grid edge always fell through to the plain select+drag path below (moving the
## whole edge body, indistinguishable from Edge mode) instead of inserting, even with the decimal
## grid on and the drag itself perfectly able to proceed at 0.1 resolution.
func _can_insert_on(id: int) -> bool:
	return not TopologyOps.edge_is_off_grid(ctx.doc, id) or ctx.decimal_grid


func on_released(_cell: Vector2i) -> void:
	if _state == MOVE or _state == HANDLE:
		if _change_open:
			ctx.end_change()
		if ctx.canvas != null:
			ctx.canvas.clear_alignment_guides()
			ctx.canvas.clear_handle_alignment_guides()
	elif _state == BOX:
		# Face mode, a plain click (no drag) on empty enclosed space fills that loop instead of
		# box-selecting; otherwise apply the box.
		if not (mode == Mode.FACE and _cell == _press_cell and _try_fill()):
			_apply_box(_cell)
		ctx.canvas.clear_select_box()
	_state = IDLE
	_change_open = false


## Right-click topology tweak, per mode: Vertex mode dissolves the point under the cursor; Edge mode
## inserts a vertex on the edge under the cursor (splitting it) — the Edge-mode counterpart to the
## Vertex-mode insert-on-press, since pressing an edge in Edge mode selects/moves it instead. A
## Free-mode (off-grid) target is refused by default (TopologyOps.vertex_is_off_grid/edge_is_off_grid)
## — except Edge mode's insert (_can_insert_on) and Vertex mode's dissolve, both also allowed once
## the decimal grid is on (ctx.decimal_grid), same unlock the drag/insert gestures already get.
func on_secondary(cell: Vector2i) -> void:
	if ctx.canvas == null:
		return
	if mode == Mode.VERTEX:
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.VERTEX and (ctx.decimal_grid or not TopologyOps.vertex_is_off_grid(ctx.doc, hit["id"])):
			ctx.begin_change()
			TopologyOps.dissolve_vertex(ctx.doc, hit["id"])
			ctx.selection.clear()
			ctx.end_change()
			DebugLog.line("[edit] dissolve v%d" % hit["id"])
	elif mode == Mode.EDGE:
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.EDGE and _can_insert_on(hit["id"]):
			ctx.begin_change()
			var v := TopologyOps.insert_vertex_on_edge(ctx.doc, hit["id"], _insert_point(cell))
			ctx.canvas.add_edit_focus_vertex(v)
			ctx.selection.clear()
			for eid in ctx.doc.edges.using_vertex(v):  # select the two halves for follow-up
				ctx.selection.add(SelectionModel.Kind.EDGE, eid)
			ctx.end_change()
			DebugLog.line("[edit] insert on e%d -> v%d" % [hit["id"], v])
	elif mode == Mode.CURVE:
		if _try_remove_extra_handle():
			return
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.EDGE and (ctx.decimal_grid or not TopologyOps.edge_is_off_grid(ctx.doc, hit["id"])):
			ctx.begin_change()
			ctx.doc.edges.get_edge(hit["id"]).curve = EdgeData.CurveKind.STRAIGHT
			ctx.selection.select_only(SelectionModel.Kind.EDGE, hit["id"])
			ctx.end_change()
			DebugLog.line("[edit] straighten e%d" % hit["id"])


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
	DebugLog.line("[edit] fill enclosed loop -> f%d" % fid)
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
	var scoped := ctx.canvas.pick_at_cursor_mode_scoped(mode)
	if scoped["kind"] != Picker.NONE:
		return scoped
	var hit := ctx.canvas.pick_at_cursor_mode(mode)
	if hit["kind"] != Picker.NONE and not ctx.canvas.is_in_edit_scope(hit["kind"], hit["id"]):
		return {"kind": Picker.NONE, "id": -1}
	return hit


## The edge (if any) whose handle(s) Edge mode should show right now: the directly-hovered edge,
## or — so handles don't vanish as the cursor leaves the chord to reach the handle — the lone
## selected edge.
func _curve_handle_target(hit: Dictionary) -> int:
	if hit["kind"] == SelectionModel.Kind.EDGE:
		return hit["id"]
	var sel := ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.size() == 1:
		return sel[0]
	return -1


## Tries to start a HANDLE drag on the edge currently shown by the canvas overlay. Returns true
## (and switches state) if the press landed on its handle. Refuses a Free-mode (off-grid) edge
## unless the decimal grid is on (same unlock as drag/insert -- see ctx.decimal_grid).
func _try_grab_handle() -> bool:
	if ctx.canvas == null:
		return false
	var scope_id := ctx.canvas.curve_handle_edge_id()
	if scope_id == -1:
		return false
	if TopologyOps.edge_is_off_grid(ctx.doc, scope_id) and not ctx.decimal_grid:
		return false
	var hit := ctx.canvas.pick_curve_handle_at_cursor([scope_id])
	if hit["edge_id"] == -1:
		return false
	_handle_edge_id = hit["edge_id"]
	_handle_idx = hit["handle_idx"]
	_state = HANDLE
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
	if TopologyOps.edge_is_off_grid(ctx.doc, eid) and not ctx.decimal_grid:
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
	_state = HANDLE
	ctx.emit_live_change()
	DebugLog.line("[edit] add extra handle e%d slot%d -> idx%d" % [eid, slot, idx])
	return true


## Curve mode right-click on an extra handle removes just that handle (one undo), instead of the
## whole-curve straighten a right-click elsewhere in Curve mode still does. Returns false (falling
## through to that straighten) for a right-click anywhere else, including on the primary handle.
func _try_remove_extra_handle() -> bool:
	if ctx.canvas == null:
		return false
	var eid := ctx.canvas.curve_handle_edge_id()
	if eid == -1:
		return false
	var e := ctx.doc.edges.get_edge(eid)
	if e == null:
		return false
	var hit := ctx.canvas.pick_curve_handle_at_cursor([eid])
	if hit["edge_id"] == -1 or not e.handle_is_extra(hit["handle_idx"]):
		return false
	ctx.begin_change()
	e.remove_extra_handle(hit["handle_idx"])
	ctx.end_change()
	DebugLog.line("[edit] remove extra handle e%d idx%d" % [eid, hit["handle_idx"]])
	return true


## Curve mode: cycles the lone selected edge's curve kind STRAIGHT -> QUAD -> CUBIC -> STRAIGHT
## (one undo step). No-op outside Curve mode, if zero/multiple edges are selected (ambiguous), or on
## a Free-mode (off-grid) edge with the decimal grid off.
func cycle_curve_kind() -> void:
	if mode != Mode.CURVE:
		return
	var sel := ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.size() != 1:
		return
	var e := ctx.doc.edges.get_edge(sel[0])
	if e == null:
		return
	if TopologyOps.edge_is_off_grid(ctx.doc, sel[0]) and not ctx.decimal_grid:
		return
	ctx.begin_change()
	e.cycle_kind()
	ctx.end_change()


## Sets the dragged handle to the live cursor position, always snapped to the nearest 0.1-cell
## (decimal grid) -- same resolution ctx.decimal_grid gives ordinary vertex drags, but unconditional
## here: a curve handle's exact grid alignment matters far less than a vertex's, so there's no reason
## to make the user opt in. Also magnet-snaps toward another curve handle's x/y in the same shape
## (see _apply_handle_alignment) within the match tolerance. Lazily opens the undo step on the first
## actual move (mirrors the MOVE gesture's convention so a click-without-drag on a handle costs
## nothing).
func _drag_handle() -> void:
	var e := ctx.doc.edges.get_edge(_handle_edge_id)
	if e == null:
		return
	var pa := Vector2(ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(ctx.doc.vertices.get_pos(e.b))
	var world := ctx.canvas.cursor_world()
	world = (world * 10.0).round() / 10.0
	world = _apply_handle_alignment(world)
	if not _change_open:
		ctx.begin_change()
		_change_open = true
	e.set_control_from_world(pa, pb, _handle_idx, world)
	ctx.emit_live_change()


## Magnet-snaps a dragged curve handle's raw (already decimal-grid-snapped) position toward another
## handle's x and/or y within the shared shape (see TopologyOps.boundary_edge_ids /
## standalone_chain_containing) -- "of their kind" means only other curve handle points, on the same
## edge or a sibling boundary/chain edge, never a vertex or a different shape's handle. Feeds the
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
## layer_shapes use) -- a face boundary edge's shape is its whole boundary_edge_ids, a standalone
## line edge's is its whole standalone_chain_containing.
func _shape_edges_for(edge_id: int) -> Array[int]:
	if TopologyOps.is_standalone_edge(ctx.doc, edge_id):
		return TopologyOps.standalone_chain_containing(ctx.doc, edge_id)
	var fid := TopologyOps.face_owning_boundary_edge(ctx.doc, edge_id)
	if fid == -1:
		return [edge_id]
	return TopologyOps.boundary_edge_ids(ctx.doc, fid)


## Public wrapper for the shell's right-click arrange menu: selects `kind`/`id` like a plain click
## (Shape mode still expands to the whole connected component) without disturbing an existing
## selection that already contains it -- callers check `ctx.selection.has()` first.
func ensure_selected(kind: int, id: int) -> void:
	_select_target(kind, id, false)


func _select_target(kind: int, id: int, additive: bool) -> void:
	if mode == Mode.SHAPE:
		var comp := TopologyOps.connected_component(ctx.doc, kind, id)
		if not additive and _component_fully_selected(comp):
			return  # the whole clicked shape (not just the one picked primitive) is already part of
			# the (possibly multi-shape) selection -- keep it intact for drag
		if not additive:
			ctx.selection.clear()
		for v in comp["vertices"]:
			ctx.selection.add(SelectionModel.Kind.VERTEX, int(v))
		for e in comp["edges"]:
			ctx.selection.add(SelectionModel.Kind.EDGE, int(e))
		for f in comp["faces"]:
			ctx.selection.add(SelectionModel.Kind.FACE, int(f))
		return
	if additive:
		ctx.selection.toggle(kind, id)
	elif not ctx.selection.has(kind, id):
		ctx.selection.select_only(kind, id)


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


## Builds the drag set from the current selection and enters MOVE -- unless any vertex in it is
## off-grid (a Free-mode Duplicate & Scale placement, or a prior decimal-grid drag) AND the decimal
## grid is off, in which case dragging is refused outright: the selection itself is untouched, so
## it's still deletable, just not movable/deformable. Turning the decimal grid on lifts this refusal
## (see ctx.decimal_grid / CLAUDE.md "Decimal (0.1) sub-grid"). See TopologyOps.vertex_is_off_grid.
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
	for fid in ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var f := ctx.doc.faces.get_face(fid)
		if f != null:
			for v in f.loop:
				vset[int(v)] = true
	if not ctx.decimal_grid:
		for vid in vset:
			if TopologyOps.vertex_is_off_grid(ctx.doc, int(vid)):
				_state = IDLE
				return
	for vid in vset:
		var id := int(vid)
		_move_vertices.append(id)
		_orig_pos[id] = ctx.doc.vertices.get_pos(id)
	_orig_gradient.clear()
	for fid in TopologyOps.gradient_faces_fully_in(ctx.doc, vset):
		var f := ctx.doc.faces.get_face(fid)
		_orig_gradient[fid] = {"p0": f.gradient.p0, "p1": f.gradient.p1}
	_state = MOVE if not _move_vertices.is_empty() else IDLE
	if _state == MOVE:
		_gather_align_candidates()


## Candidate vertices this MOVE gesture's alignment snapping can match against: every vertex NOT in
## this drag's own _move_vertices, scoped like _box_vertices (CanvasView.is_in_edit_scope) --
## EXCEPT when the Layers panel has no selection (has_edit_focus() is
## false): is_in_edit_scope's normal "empty focus = everywhere in scope" would make alignment snap
## against the WHOLE document, which this feature deliberately narrows to just the active layer
## instead (_vertex_on_layer) -- a one-off deviation from every other is_in_edit_scope caller's
## semantics, scoped only to this feature. Snapshotted once at MOVE-gesture start, mirroring
## _move_vertices/_orig_pos's own snapshot convention. Also snapshots _align_own_shape -- every
## vertex TopologyOps.connected_component floods to from a dragged vertex (shared edges/faces, same
## "shape" flood Shape mode itself selects with) -- so a match can be told apart as "the dragged
## shape's own other geometry" vs. "a different shape entirely" for the guide-color split.
func _gather_align_candidates() -> void:
	_align_candidates.clear()
	_align_own_shape.clear()
	if ctx.canvas == null:
		return
	var moving: Dictionary[int, bool] = {}
	for vid in _move_vertices:
		moving[vid] = true
	for vid in _move_vertices:
		if _align_own_shape.has(vid):
			continue
		var comp := TopologyOps.connected_component(ctx.doc, SelectionModel.Kind.VERTEX, vid)
		for v in comp["vertices"]:
			_align_own_shape[int(v)] = true
	var use_focus := ctx.canvas.has_edit_focus()
	for vid in ctx.doc.vertices.ids():
		if moving.has(vid):
			continue
		if use_focus:
			if not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
				continue
		elif not _vertex_on_layer(vid, ctx.active_layer):
			continue
		_align_candidates.append(vid)


## Whether vertex `vid` belongs to layer `layer_id` -- VertexStore carries no layer field itself, so
## this is inferred transitively via any edge or face using it that IS layer-tagged. A vertex
## touching neither (a fully isolated point, if one ever exists) belongs to no layer and is never a
## candidate under the active-layer fallback.
func _vertex_on_layer(vid: int, layer_id: int) -> bool:
	for eid in ctx.doc.edges.using_vertex(vid):
		var e := ctx.doc.edges.get_edge(eid)
		if e != null and e.layer == layer_id:
			return true
	for fid in ctx.doc.faces.using_vertex(vid):
		var f := ctx.doc.faces.get_face(fid)
		if f != null and f.layer == layer_id:
			return true
	return false


## Box-select is mode-aware (mirrors click-select): each mode boxes only its own kind, so an Edge-mode
## drag yields a clean multi-edge selection. Shape mode expands every boxed entity to its whole
## connected component. Edges/faces are limited to visible, unlocked layers; vertices are layer-agnostic.
func _apply_box(end_cell: Vector2i) -> void:
	match mode:
		Mode.VERTEX:
			_box_vertices(end_cell)
		Mode.EDGE, Mode.CURVE:
			_box_edges(end_cell)
		Mode.FACE:
			_box_faces(end_cell)
		Mode.SHAPE:
			_box_shapes(end_cell)


## Every _box_* below scope-checks (`CanvasView.is_in_edit_scope`) against candidates gathered
## into a local list first, and only mutates `ctx.selection` once the whole scan is done -- adding
## as it goes would make an already-boxed sibling (sharing a vertex/owner) start passing the
## selection-based scope tier mid-loop, silently widening what the rest of the box picks up.
func _box_vertices(end_cell: Vector2i) -> void:
	var hits: Array[int] = []
	for vid in ctx.doc.vertices.ids():
		if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
			continue
		if _in_rect(ctx.doc.vertices.get_pos(vid), _press_cell, end_cell):
			hits.append(vid)
	for vid in hits:
		ctx.selection.add(SelectionModel.Kind.VERTEX, vid)


func _box_edges(end_cell: Vector2i) -> void:
	var hits: Array[int] = []
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for eid in ctx.doc.edges.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.EDGE, eid):
				continue
			var e := ctx.doc.edges.get_edge(eid)
			if _in_rect(ctx.doc.vertices.get_pos(e.a), _press_cell, end_cell) and _in_rect(ctx.doc.vertices.get_pos(e.b), _press_cell, end_cell):
				hits.append(eid)
	for eid in hits:
		ctx.selection.add(SelectionModel.Kind.EDGE, eid)


func _box_faces(end_cell: Vector2i) -> void:
	var hits: Array[int] = []
	for layer_id in ctx.doc.layers.order():
		if not ctx.doc.layers.is_visible(layer_id) or ctx.doc.layers.is_locked(layer_id):
			continue
		for fid in ctx.doc.faces.ids_in_layer(layer_id):
			if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.FACE, fid):
				continue
			if _loop_in_rect(ctx.doc.faces.get_face(fid).loop, _press_cell, end_cell):
				hits.append(fid)
	for fid in hits:
		ctx.selection.add(SelectionModel.Kind.FACE, fid)


## Shape mode: every vertex inside the box seeds its connected component; the union of those
## components (vertices + edges + faces) is selected, so whole shapes come along.
func _box_shapes(end_cell: Vector2i) -> void:
	var seen: Dictionary[int, bool] = {}
	var hit_v: Dictionary[int, bool] = {}
	var hit_e: Dictionary[int, bool] = {}
	var hit_f: Dictionary[int, bool] = {}
	for vid in ctx.doc.vertices.ids():
		if ctx.canvas != null and not ctx.canvas.is_in_edit_scope(SelectionModel.Kind.VERTEX, vid):
			continue
		if seen.has(vid) or not _in_rect(ctx.doc.vertices.get_pos(vid), _press_cell, end_cell):
			continue
		var comp := TopologyOps.connected_component(ctx.doc, SelectionModel.Kind.VERTEX, vid)
		for v in comp["vertices"]:
			seen[int(v)] = true
			hit_v[int(v)] = true
		for e in comp["edges"]:
			hit_e[int(e)] = true
		for f in comp["faces"]:
			hit_f[int(f)] = true
	for v in hit_v:
		ctx.selection.add(SelectionModel.Kind.VERTEX, v)
	for e in hit_e:
		ctx.selection.add(SelectionModel.Kind.EDGE, e)
	for f in hit_f:
		ctx.selection.add(SelectionModel.Kind.FACE, f)


func _loop_in_rect(loop: PackedInt32Array, a: Vector2i, b: Vector2i) -> bool:
	for v in loop:
		if not _in_rect(ctx.doc.vertices.get_pos(int(v)), a, b):
			return false
	return not loop.is_empty()


func _in_rect(p: Vector2, a: Vector2i, b: Vector2i) -> bool:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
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
