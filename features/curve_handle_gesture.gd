class_name CurveHandleGesture
extends RefCounted
## EditTool's Curve-mode bend handles: which edge's handles show (hover + pinned selection), grabbing / adding / removing
## a handle, the drag itself (angle snap, 0.1 grid, `HandleAlign` magnet), and the curve-kind cycle / mirror actions.
## A friend of the tool: the press/drag/release state machine (`_state`, `_change_open`) stays on `EditTool`. .claude/docs/CURVES.md

var handle_edge_id := -1
var handle_idx := -1
var handle_promote_cubic := false  # this HANDLE drag started on a STRAIGHT edge while ctx.curve_default_kind is CUBIC -- upgrade it on release, see on_released
var last_bend_edge_id := -1  # edge whose handle was grabbed most recently, and which slot (0 = `a`-side, 1 = `b`-side) -- the source CurveKindPanel's Mirror button copies FROM, see mirror_curve_to_other_end
var last_bend_slot := 0

var _tool: EditTool


func _init(tool: EditTool) -> void:
	_tool = tool


## The edge (if any) whose handle(s) Edge mode should show right now: the directly-hovered edge,
## or — so handles don't vanish as the cursor leaves the chord to reach the handle — the lone
## selected edge. `hit` already comes from `_pick()`, which filters instance-locked edges out of
## the hovered case; the selected-edge fallback needs its own check since a stale selection can
## outlive a mode switch (e.g. selected whole in Shape mode, then switched to Curve).
func handle_target(hit: Dictionary) -> int:
	if hit["kind"] == SelectionModel.Kind.EDGE:
		return hit["id"]
	var sel := handle_pins()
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
func handle_pins() -> Array[int]:
	var out: Array[int] = []
	for eid in _tool.ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		if not _tool._edge_is_instance_locked(eid):
			out.append(eid)
	return out


## Pushes the Curve-mode handle overlay (hovered edge + pinned selection) to the canvas. Called on
## every hover and, via `refresh_curve_handles`, whenever the selection changes without the mouse
## having moved.
func push_handles(hit: Dictionary) -> void:
	_tool.ctx.canvas.set_curve_handles(handle_target(hit))
	_tool.ctx.canvas.set_curve_handle_pins(handle_pins())


## Re-pushes the pinned handles after a selection change that no hover followed (e.g. selecting an
## edge from the Layers panel, or Esc clearing the selection) -- editor_shell calls this from
## _on_selection_changed while Curve mode is active. Leaves the hovered edge alone: the cursor
## hasn't moved, so `on_hover`'s answer for it still stands.
func refresh_handles() -> void:
	if _tool.ctx.canvas == null or _tool.mode != EditTool.Mode.CURVE:
		return
	_tool.ctx.canvas.set_curve_handle_pins(handle_pins())


## Tries to start a HANDLE drag on the edge currently shown by the canvas overlay. Returns true
## (and switches state) if the press landed on its handle.
##
## A still-STRAIGHT edge exposes exactly one handle (its chord midpoint), and dragging it always
## bends into QUAD -- CUBIC has no slot-1 handle to grab until it already IS cubic. So an intended
## default of CUBIC can't be honored at grab time without changing what the user is dragging
## mid-gesture; it's recorded here and applied on release instead (`on_released`), by which point
## the QUAD -> CUBIC degree elevation is exact and the drag felt identical.
func try_grab() -> bool:
	if _tool.ctx.canvas == null:
		return false
	var scope := _tool.ctx.canvas.curve_handle_scope_ids()
	if scope.is_empty():
		return false
	var hit := _tool.ctx.canvas.pick_curve_handle_at_cursor(scope)
	if hit["edge_id"] == -1:
		return false
	handle_edge_id = hit["edge_id"]
	handle_idx = hit["handle_idx"]
	var e := _tool.ctx.doc.edges.get_edge(handle_edge_id)
	handle_promote_cubic = e != null and e.curve == EdgeData.CurveKind.STRAIGHT \
			and _tool.ctx.curve_default_kind == EdgeData.CurveKind.CUBIC
	# Grabbing a handle selects its edge. Handles are shown for the merely-HOVERED edge too
	# (_curve_handle_target), so without this, bending an unselected edge left nothing selected: the
	# handles vanished the moment the cursor left the chord after release, the CurveKindPanel fell
	# back to showing the default, and the edge lost its selection highlight -- it read as the bend
	# deselecting the curve. Only replaces the selection when the grabbed edge isn't already in it,
	# so grabbing one handle of a multi-edge selection doesn't collapse it to that one edge.
	if not _tool.ctx.selection.has(SelectionModel.Kind.EDGE, handle_edge_id):
		_tool.ctx.selection.select_only(SelectionModel.Kind.EDGE, handle_edge_id)
	last_bend_edge_id = handle_edge_id
	last_bend_slot = e.handle_slot(handle_idx) if e != null else 0
	_tool._state = EditTool.HANDLE
	return true


## Curve mode, Ctrl+click on an already-curved (QUAD/CUBIC) edge's body: adds a new extra "force"
## handle at the slot nearest the click (always slot 0 for QUAD; whichever end of the curve the
## click is nearer to for CUBIC) and immediately starts dragging it, one undo -- same "press-on-body
## commits + drags in one gesture" idiom Vertex mode's insert-on-edge uses. Only reachable when
## `_try_grab_handle` didn't already grab an existing handle first, so this never fires on top of one.
## `ctrl_held` is read from the live `Input` state at the `on_pressed` call site (not polled here
## directly) so a test can drive this deterministically instead of faking global key state.
func try_add_extra(ctrl_held: bool) -> bool:
	if _tool.ctx.canvas == null or not ctrl_held:
		return false
	var eid := _tool.ctx.canvas.curve_handle_edge_id()
	if eid == -1:
		return false
	var e := _tool.ctx.doc.edges.get_edge(eid)
	if e == null or e.curve == EdgeData.CurveKind.STRAIGHT:
		return false
	var pa := Vector2(_tool.ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(_tool.ctx.doc.vertices.get_pos(e.b))
	var world := _tool.ctx.canvas.cursor_world()
	var slot := 0
	if e.curve == EdgeData.CurveKind.CUBIC:
		slot = 0 if e.nearest_t(pa, pb, world) < 0.5 else 1
	_tool.ctx.begin_change()
	var idx := e.add_extra_handle(slot, pa, pb, world)
	if idx == -1:
		_tool.ctx.end_change()
		return false
	_tool._change_open = true
	handle_edge_id = eid
	handle_idx = idx
	last_bend_edge_id = eid
	last_bend_slot = slot
	_tool._state = EditTool.HANDLE
	_tool.ctx.emit_live_change()
	DebugLog.line("[edit] extra-handle add e%d slot=%d idx=%d" % [eid, slot, idx])
	return true


## Curve mode right-click on an extra handle removes just that handle (one undo), instead of the
## whole-curve straighten a right-click elsewhere in Curve mode still does. Returns false (falling
## through to that straighten) for a right-click anywhere else, including on the primary handle.
func try_remove_extra() -> bool:
	if _tool.ctx.canvas == null:
		return false
	var scope := _tool.ctx.canvas.curve_handle_scope_ids()
	if scope.is_empty():
		return false
	var hit := _tool.ctx.canvas.pick_curve_handle_at_cursor(scope)
	if hit["edge_id"] == -1:
		return false
	var eid: int = hit["edge_id"]
	var e := _tool.ctx.doc.edges.get_edge(eid)
	if e == null or not e.handle_is_extra(hit["handle_idx"]):
		return false
	_tool.ctx.begin_change()
	e.remove_extra_handle(hit["handle_idx"])
	_tool.ctx.end_change()
	DebugLog.line("[edit] extra-handle remove e%d idx=%d" % [eid, hit["handle_idx"]])
	return true


## Applies ctx.curve_default_kind to an edge the user just finished bending out of STRAIGHT (the
## grab-time decision recorded in _try_grab_handle). Only ever upgrades the QUAD the drag itself
## produced into CUBIC, and only via the exact degree elevation, so the released curve is pixel-
## identical to what was on screen mid-drag -- it just gains the two endpoint handles. Runs inside
## the drag's own still-open undo step, so it costs no extra step of its own.
func apply_default_kind() -> void:
	if not handle_promote_cubic:
		return
	var e := _tool.ctx.doc.edges.get_edge(handle_edge_id)
	if e == null or e.curve != EdgeData.CurveKind.QUAD:
		return
	var pa := Vector2(_tool.ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(_tool.ctx.doc.vertices.get_pos(e.b))
	e.set_kind_converted(pa, pb, EdgeData.CurveKind.CUBIC)
	_tool.ctx.emit_live_change()


## Which slot CurveKindPanel's Mirror button copies FROM: the one whose handle was dragged most
## recently, when that edge is still part of the selection, else slot 0 (the `a`-side handle). So
## "shape one end, click Mirror" always reads as "copy what I just did to the other end", and a
## selection the user hasn't bent yet gets the predictable a -> b direction.
func last_bend_slot_for(edge_ids: Array[int]) -> int:
	return last_bend_slot if edge_ids.has(last_bend_edge_id) else 0


## Curve mode: makes every selected CUBIC edge symmetric about its own middle, by mirroring the
## last-dragged handle's bow onto the opposite endpoint (see last_bend_slot_for). One undo step,
## skipped entirely when nothing would change -- straight/quad edges have no second slot to mirror
## onto, so a selection without a CUBIC in it is a no-op.
func mirror_to_other_end() -> void:
	if _tool.mode != EditTool.Mode.CURVE:
		return
	var sel := _tool.ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.is_empty():
		return
	# Read-only pre-check before begin_change, which snapshots unconditionally.
	if not CurveEdgeOps.any_edge_of_kind(_tool.ctx.doc, sel, EdgeData.CurveKind.CUBIC):
		return
	var from_slot := last_bend_slot_for(sel)
	_tool.ctx.begin_change()
	var changed := CurveEdgeOps.mirror_edge_curve_slots(_tool.ctx.doc, sel, from_slot)
	_tool.ctx.end_change()
	DebugLog.line("[edit] mirror-curve slot=%d edges=%d" % [from_slot, changed])


## Curve mode: advances every selected edge's curve kind STRAIGHT -> QUAD -> CUBIC -> STRAIGHT (one
## undo step), converting control points as it goes (CurveEdgeOps.set_edges_curve_kind) so the curves
## don't jump. A mixed selection restarts the cycle at STRAIGHT, which is the one kind that
## unambiguously means the same thing for every edge in it. No-op outside Curve mode, with nothing
## selected, or when the target kind changes nothing.
func cycle_kind() -> void:
	if _tool.mode != EditTool.Mode.CURVE:
		return
	var sel := _tool.ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if sel.is_empty():
		return
	var common := CurveEdgeOps.common_curve_kind(_tool.ctx.doc, sel)
	var next := EdgeData.CurveKind.STRAIGHT if common == -1 else (common + 1) % 3
	# Read-only pre-check before begin_change, which snapshots unconditionally (no diff-after check
	# exists) -- same reason has_curved_neighbor gates the plain-click auto-fit path. Only bites
	# when every selected id is dangling, since `next` differs from `common` by construction.
	if not CurveEdgeOps.any_edge_of_other_kind(_tool.ctx.doc, sel, next):
		return
	_tool.ctx.begin_change()
	var changed := CurveEdgeOps.set_edges_curve_kind(_tool.ctx.doc, sel, next)
	_tool.ctx.end_change()
	DebugLog.line("[edit] kind=%s edges=%d" % [DebugLog.enum_name(EdgeData.CurveKind.keys(), next), changed])


## Curve mode, middle-click: advances the curve kind of the one edge directly under the cursor
## (STRAIGHT -> QUAD -> CUBIC -> STRAIGHT), converting control points as it goes so the drawn curve
## doesn't jump -- the pointer twin of the Shift+0 `cycle_curve_kind` above, which acts on the whole
## edge selection instead. Deliberately ignores AND never touches the selection: the target is
## whatever the cursor is on, so a middle-click can retype a neighbour mid-edit without collapsing
## a multi-edge selection the user built up. Returns true when it consumed the click, so the
## shell's own middle-click gesture (hide, see CanvasHide) stays untouched everywhere else. Picks
## through the normal `_pick()`, so an instance's cloned geometry is filtered out exactly as it is
## for hover/grab (its curve edit would be reverted by the next resync tick anyway).
func cycle_kind_at_cursor() -> bool:
	if _tool.mode != EditTool.Mode.CURVE or _tool.ctx.canvas == null:
		return false
	var hit := _tool._pick()
	if hit["kind"] != SelectionModel.Kind.EDGE:
		return false
	var eid: int = hit["id"]
	var e := _tool.ctx.doc.edges.get_edge(eid)
	if e == null:
		return false
	var next := (e.curve + 1) % 3
	var ids: Array[int] = [eid]
	_tool.ctx.begin_change()
	CurveEdgeOps.set_edges_curve_kind(_tool.ctx.doc, ids, next)
	_tool.ctx.end_change()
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
func drag() -> void:
	var e := _tool.ctx.doc.edges.get_edge(handle_edge_id)
	if e == null:
		return
	var pa := Vector2(_tool.ctx.doc.vertices.get_pos(e.a))
	var pb := Vector2(_tool.ctx.doc.vertices.get_pos(e.b))
	var world := _tool.ctx.canvas.cursor_world()
	if _tool.ctx.curve_angle_snap:
		# The handle's own anchor is its pivot -- chord midpoint for QUAD's slot 0, `a`/`b` for
		# CUBIC's two slots (EdgeData._handle_anchor) -- same "angle-snap around a pivot instead of
		# the usual grid rounding" idiom GradientHandleTool's p1 handle uses around p0. Skips both
		# the decimal-grid rounding AND the magnet-align below, for the same reason gradient's does:
		# forcing an already-precise trig position onto the 0.1 grid would fight the snap.
		var anchor := e.handle_anchors(pa, pb)[handle_idx]
		world = HandleAlign.snap_angle(anchor, world, _tool.ctx.handle_angle_snap_deg)
		_tool.ctx.canvas.guides.clear_handle_alignment_guides()
	else:
		if _tool.ctx.curve_handle_decimal_grid:
			world = (world * 10.0).round() / 10.0
		world = apply_alignment(world)
	if not _tool._change_open:
		_tool.ctx.begin_change()
		_tool._change_open = true
	e.set_control_from_world(pa, pb, handle_idx, world)
	_tool.ctx.emit_live_change()


## Magnet-snaps a dragged curve handle's raw (already decimal-grid-snapped) position toward another
## handle's x and/or y within the shared shape (see TopologyQueries.boundary_edge_ids) -- "of their
## kind" means only other curve handle points, on the same edge or a sibling boundary edge, never a
## vertex or a different shape's handle. Feeds the
## match to the canvas's handle-alignment guide overlay every call, same "Figma dashed guide line"
## idiom EditTool's own vertex-drag MoveAlign.apply already uses (see HandleAlign.snap for why this
## is a separate, simpler single-point version of that).
func apply_alignment(raw: Vector2) -> Vector2:
	if _tool.ctx.canvas == null:
		return raw
	var candidates: Array[Vector2] = []
	for eid in _tool._shape_edges_for(handle_edge_id):
		var edge := _tool.ctx.doc.edges.get_edge(eid)
		if edge == null:
			continue
		var pa := Vector2(_tool.ctx.doc.vertices.get_pos(edge.a))
		var pb := Vector2(_tool.ctx.doc.vertices.get_pos(edge.b))
		var pts := edge.handle_points(pa, pb)
		for i in pts.size():
			if eid == handle_edge_id and i == handle_idx:
				continue  # the handle being dragged isn't a candidate for itself
			candidates.append(pts[i])
	var res := HandleAlign.snap(raw, candidates, _tool.ctx.canvas.world_align_tol())
	_tool.ctx.canvas.guides.set_handle_alignment_guides(res["has_x"], res["x"], res["has_y"], res["y"], res["highlight"])
	return res["point"]
