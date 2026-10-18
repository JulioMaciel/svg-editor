class_name EditTool
extends Tool
## Polygon2D-style direct manipulation with six sub-modes (Vertex/Edge/Face/Shape/Curve/Layer). Grab-on-press:
## pressing a target drags it; a click that doesn't move just selects (Shift = add/toggle); pressing
## empty space starts a box-select. In Vertex mode, pressing an EDGE inserts a vertex there and
## immediately drags it (one undo); right-click dissolves a vertex. Edges/faces follow their
## vertices, so dragging deforms the shape.
##
## Every hit-test (`_pick()`, box-select) is scoped to the Layers panel's current focus via
## `CanvasEditScope.is_in_edit_scope` -- hover-preview, click, drag, and right-click all treat a vertex/
## edge/face outside the focused layer or shape as if nothing were there at all, same as
## `_draw_vertices`'s handle-visibility gating (see CLAUDE.md "Layers panel drives handle
## visibility, not selection").

enum Mode { VERTEX, EDGE, FACE, SHAPE, CURVE, LAYER, OUTLINE }
enum { IDLE, MOVE, BOX, HANDLE }

var mode: int = Mode.VERTEX
## OUTLINE mode (the Outline page's mode, .claude/docs/OUTLINE.md) only SELECTS -- it never moves or edits geometry -- and picks
## whole shapes like Shape mode, or with this set whole layers like Layer mode (the page's Shape | Layer switch).
var outline_layers := false

var _state := IDLE
var _press_cell := Vector2i.ZERO
var _press_world := Vector2.ZERO  # fractional cursor pos at press time -- a decimal drag's origin and the box-select's corner
var _change_open := false
var _box_forced := false  # this press held Alt: the BOX gesture is a marquee only, never Face mode's click-to-fill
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
## Smart align for MOVE gestures (candidates, guides, Layer mode's bbox match): see `MoveAlign`.
var _align := MoveAlign.new(self)
## Curve mode's bend-handle gestures (grab / add / remove / drag, kind cycling, the handle overlay): see `CurveHandleGesture`.
var curve := CurveHandleGesture.new(self)
var _modifier_override = null  # test seam: null = poll live Input; true/false = forced result


func set_mode(m: int) -> void:
	mode = m
	if ctx.canvas != null:
		ctx.canvas.highlights.clear_hover()
		ctx.canvas.clear_curve_handles()


## The selection unit this mode works in: OUTLINE resolves to SHAPE (or LAYER with `outline_layers`), every other mode is
## its own unit. Every selection rule below reads this, never `mode` itself.
func unit() -> int:
	if mode != Mode.OUTLINE:
		return mode
	return Mode.LAYER if outline_layers else Mode.SHAPE


func deactivate() -> void:
	if ctx.canvas != null:
		ctx.canvas.guides.clear_select_box()
		ctx.canvas.highlights.clear_hover()
		ctx.canvas.clear_curve_handles()
		ctx.canvas.guides.clear_alignment_guides()
		ctx.canvas.guides.clear_handle_alignment_guides()
	_state = IDLE
	curve.handle_promote_cubic = false


## Esc — end the current gesture in place (commit what's there; stop the box-select).
## Returns true when there was an in-progress gesture to cancel.
func cancel() -> bool:
	var had_gesture := _state != IDLE
	if ctx.canvas != null:
		ctx.canvas.guides.clear_select_box()
		ctx.canvas.highlights.clear_hover()
		ctx.canvas.guides.clear_alignment_guides()
		ctx.canvas.guides.clear_handle_alignment_guides()
	if (_state == MOVE or _state == HANDLE) and _change_open:
		if _state == HANDLE:
			curve.apply_default_kind()  # Esc commits the bend in place, so it gets the same upgrade a release would
		_log_gesture_commit()
		ctx.end_change()
	_state = IDLE
	_change_open = false
	curve.handle_promote_cubic = false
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
	if (unit() == Mode.SHAPE or unit() == Mode.LAYER) and hit["kind"] != Picker.NONE:
		ctx.canvas.highlights.clear_hover()
		var hover_comp := EditMarquee.visible_only(ctx.doc, TopologyQueries.connected_component(ctx.doc, hit["kind"], hit["id"])) if unit() == Mode.SHAPE \
			else TopologyQueries.layer_component(ctx.doc, TopologyQueries.layer_of(ctx.doc, hit["kind"], hit["id"]))
		ctx.canvas.highlights.set_hover_preview(hover_comp)
	else:
		ctx.canvas.highlights.clear_hover_preview()
		ctx.canvas.highlights.set_hover(hit["kind"], hit["id"])
	# Vertex mode over an edge: a press inserts a vertex at `_insert_point(cell)` — preview that
	# point.
	if mode == Mode.VERTEX and hit["kind"] == SelectionModel.Kind.EDGE:
		ctx.canvas.previews.set_insert(_insert_point(cell))
	else:
		ctx.canvas.previews.clear_insert()
	# Face mode over empty enclosed space: a click fills that loop — preview the region.
	if mode == Mode.FACE and hit["kind"] == Picker.NONE:
		var loop := FillLoop.enclosing_loop(ctx.doc, ctx.canvas.cursor_world())
		if loop.size() >= 3 and not FillLoop.face_exists_for_loop(ctx.doc, loop):
			ctx.canvas.previews.set_fill(_loop_cells(loop))
		else:
			ctx.canvas.previews.clear_fill()
	else:
		ctx.canvas.previews.clear_fill()
	# Curve mode only: show the hovered (or, failing that, the lone selected) edge's bend handle(s)
	# — a quick-bend press grabs one to bow the edge. Keeps showing the selected edge's handle while
	# the cursor travels off the chord toward the handle itself, which sits away from the edge, AND
	# while it travels over some other curve entirely (the pins, see _curve_handle_pins). Edge
	# mode never shows this — curving an edge is the dedicated Curve tool's job only.
	if mode == Mode.CURVE:
		curve.push_handles(hit)
	else:
		ctx.canvas.clear_curve_handles()


func on_pressed(cell: Vector2i, additive: bool) -> void:
	_press(cell, additive, Input.is_key_pressed(KEY_ALT))


## `alt_held` is read from the live `Input` state by `on_pressed` (not polled here) so a test can drive
## the whole press -> drag -> release path without faking global key state -- same seam idiom
## `_try_add_extra_handle`'s `ctrl_held` uses.
func _press(cell: Vector2i, additive: bool, alt_held: bool) -> void:
	_press_cell = cell
	_press_world = ctx.canvas.cursor_world() if ctx.canvas != null else Vector2(cell)
	_change_open = false
	_move_delta = Vector2.ZERO
	if ctx.canvas != null:
		ctx.canvas.previews.clear_insert()  # the press commits it; drop the ghost during the gesture
		ctx.canvas.previews.clear_fill()
	_box_forced = alt_held
	# Alt+press never picks, grabs a handle, moves or fills: it always starts the marquee, even over a
	# shape, so a crowded spot can still be box-selected. Checked before every other gesture.
	if alt_held:
		_begin_box(additive)
		return
	# Curve mode only: pressing exactly on the shown handle bends the curve instead of
	# selecting/moving the edge — checked first since a straight edge's handle sits ON the chord
	# (its midpoint). Edge mode has no handle to grab, so a press there always selects/moves.
	if mode == Mode.CURVE and curve.try_grab():
		return
	if mode == Mode.CURVE and curve.try_add_extra(Input.is_key_pressed(KEY_CTRL)):
		return
	var hit := _pick()
	var kind: int = hit["kind"]
	var id: int = hit["id"]

	if kind == Picker.NONE:
		_begin_box(additive)
		return

	# Vertex mode: pressing an edge inserts a vertex and immediately drags it (one undo).
	if mode == Mode.VERTEX and kind == SelectionModel.Kind.EDGE:
		ctx.begin_change()
		_change_open = true
		var at := _insert_point(cell)
		# An edge on a compound's cut line is split on BOTH pieces, and the two new vertices drag as
		# one (SeamTwins) -- splitting only one side would leave the cut no longer exactly shared.
		var twin_edge := SeamTwins.edge_twin(ctx.doc, id)
		var v := VertexEdgeOps.insert_vertex_on_edge(ctx.doc, id, at)
		if twin_edge != -1:
			VertexEdgeOps.insert_vertex_on_edge(ctx.doc, twin_edge, at)
		ctx.canvas.scope.add_edit_focus_vertex(v)
		ctx.selection.select_only(SelectionModel.Kind.VERTEX, v)
		_move_vertices = [v]
		_move_vertices.append_array(SeamTwins.of(ctx.doc, [v] as Array[int]))
		_orig_pos = {}
		for mv in _move_vertices:
			_orig_pos[mv] = ctx.doc.vertices.get_pos(mv)
			ctx.canvas.scope.add_edit_focus_vertex(mv)
		_move_one_point = MoveLanding.is_one_point(_orig_pos.values())
		_orig_gradient.clear()
		_move_shape_instances.clear()  # a freshly minted vertex is never instance-owned
		_move_layer_instances.clear()
		_state = MOVE
		_align.gather()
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
			and CurveEdgeOps.has_curved_neighbor(ctx.doc, id):
		ctx.begin_change()
		CurveEdgeOps.auto_fit_curve_from_neighbors(ctx.doc, id)
		ctx.end_change()
		DebugLog.line("[edit] auto-fit e%d" % id)

	# Selecting a lone gradient-tinted face synchronously auto-switches the active tool to GRADIENT
	# (PaintController.on_selection_changed) -- suppressed for this instant so a plain
	# canvas click/drag select can never trigger it: it would otherwise hand this very gesture's
	# on_dragged/on_released to GradientHandleTool instead (silently cancelling the move), or yank
	# the user out of Shape/Vertex/etc. mode the moment they drop it (see ToolContext
	# .selecting_for_move) -- deliberately NOT re-synced after the gesture ends either.
	ctx.selecting_for_move = true
	_select_target(kind, id, additive)
	# Curve mode only selects — it never drags the edge body, just its handle(s) (above); Outline mode only selects too.
	if mode != Mode.CURVE and mode != Mode.OUTLINE:
		_begin_move_from_selection()
	ctx.selecting_for_move = false


## Starts the marquee at the press. A plain (non-additive) press drops the selection first, exactly like
## a click on empty space.
func _begin_box(additive: bool) -> void:
	if not additive:
		ctx.selection.clear()
		ctx.deselected_empty_click.emit()
	_state = BOX
	ctx.canvas.guides.set_select_box_world(_press_world, _press_world)


func on_dragged(cell: Vector2i) -> void:
	if _state == MOVE:
		var delta := _drag_delta(cell)
		if delta == Vector2.ZERO:
			return
		if _move_one_point:
			delta = MoveLanding.landing_delta(_orig_pos[_move_vertices[0]], delta)
		delta = _align.apply(delta)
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
		ctx.canvas.guides.set_select_box_world(_press_world, _box_corner(cell))
	elif _state == HANDLE:
		curve.drag()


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
			curve.apply_default_kind()
		if _change_open:
			_log_gesture_commit()
			ctx.end_change()
		if ctx.canvas != null:
			ctx.canvas.guides.clear_alignment_guides()
			ctx.canvas.guides.clear_handle_alignment_guides()
	elif _state == BOX:
		# Face mode, a plain click (no drag) on empty enclosed space fills that loop instead of
		# box-selecting; otherwise apply the box. An Alt press never fills: it is always a marquee.
		if _box_forced or not (mode == Mode.FACE and _cell == _press_cell and _try_fill()):
			EditMarquee.apply(ctx, unit(), _press_world, _box_corner(_cell))
		ctx.canvas.guides.clear_select_box()
	_state = IDLE
	_change_open = false
	curve.handle_promote_cubic = false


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
		var e := ctx.doc.edges.get_edge(curve.handle_edge_id)
		if e == null:
			return
		DebugLog.line("[edit] bend e%d handle=%d kind=%s" % [curve.handle_edge_id, curve.handle_idx,
			DebugLog.enum_name(EdgeData.CurveKind.keys(), e.curve)])
		DebugLog.verbose_line("[edit] bend e%d cp1=%s cp2=%s extras=%d,%d" % [curve.handle_edge_id, DebugLog.vec(e.cp1),
			DebugLog.vec(e.cp2), e.extra_cp1.size(), e.extra_cp2.size()])


## Right-click topology tweak, per mode: Vertex mode dissolves the point under the cursor; Edge mode
## inserts a vertex on the edge under the cursor (splitting it) — the Edge-mode counterpart to the
## Vertex-mode insert-on-press, since pressing an edge in Edge mode selects/moves it instead.
func on_secondary(cell: Vector2i) -> void:
	if ctx.canvas == null:
		return
	if mode == Mode.VERTEX:
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.VERTEX:
			ctx.begin_change()
			VertexEdgeOps.dissolve_vertex(ctx.doc, hit["id"])
			ctx.selection.clear()
			ctx.end_change()
			DebugLog.line("[edit] dissolve v%d" % hit["id"])
	elif mode == Mode.EDGE:
		var hit := _pick()
		if hit["kind"] == SelectionModel.Kind.EDGE:
			ctx.begin_change()
			var v := VertexEdgeOps.insert_vertex_on_edge(ctx.doc, hit["id"], _insert_point(cell))
			ctx.canvas.scope.add_edit_focus_vertex(v)
			ctx.selection.clear()
			for eid in ctx.doc.edges.using_vertex(v):  # select the two halves for follow-up
				ctx.selection.add(SelectionModel.Kind.EDGE, eid)
			ctx.end_change()
			DebugLog.line("[edit] insert v%d on e%d" % [v, hit["id"]])
	elif mode == Mode.CURVE:
		if curve.try_remove_extra():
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
## the dock's ChainSelectAnglePanel -- see CLAUDE.md "Double-click chain-select") -- so double-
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
	var selected := EdgeChainSelect.chain(ctx.doc, start_id, scope, ctx.chain_select_angle_deg)
	ctx.selection.clear()
	for eid in selected:
		ctx.selection.add(SelectionModel.Kind.EDGE, eid)
	DebugLog.line("[edit] chain from=e%d edges=%d" % [start_id, selected.size()])


## Face-mode bucket-fill: if the cursor sits inside an enclosed (unfilled) edge loop, create a face
## filling it on the active layer with the current color (one undo) and select it. Returns true if a
## fill happened (so the caller skips box-select). The region is known empty here — the press hit
## nothing — so detection + close in one step; no dedup needed.
func _try_fill() -> bool:
	if ctx.canvas == null:
		return false
	var loop := FillLoop.enclosing_loop(ctx.doc, ctx.canvas.cursor_world())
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


## Scoped to the Layers panel's current focus (see CanvasEditScope.is_in_edit_scope) -- a hit outside it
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
	var scoped := _reject_instance_handle(ctx.canvas.pick_at_cursor_mode_scoped(unit()))
	if scoped["kind"] != Picker.NONE:
		return scoped
	var hit := _reject_instance_handle(ctx.canvas.pick_at_cursor_mode(unit()))
	if hit["kind"] != Picker.NONE and not ctx.canvas.scope.is_in_edit_scope(hit["kind"], hit["id"]):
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
## (`ComponentOps.owning_instance_vertex`/`ShapeComponentOps.owning_instance_vertex`).
func _vertex_is_instance_locked(vid: int) -> bool:
	return not ComponentOps.owning_instance_vertex(ctx.doc, vid).is_empty() \
		or not ShapeComponentOps.owning_instance_vertex(ctx.doc, vid).is_empty()


func _edge_is_instance_locked(eid: int) -> bool:
	var e := ctx.doc.edges.get_edge(eid)
	return e != null and _vertex_is_instance_locked(e.a)
















## The edge set making up `edge_id`'s own "shape" (same unit TopologyQueries.shape_component/
## layer_shapes use) -- its owning face's whole boundary_edge_ids (every edge is always part of
## some face's loop by construction; falls back to just itself for a malformed/orphan edge).
func _shape_edges_for(edge_id: int) -> Array[int]:
	var fid := TopologyQueries.face_owning_edge(ctx.doc, edge_id)
	if fid == -1:
		return [edge_id]
	return TopologyQueries.boundary_edge_ids(ctx.doc, fid)


## Public wrapper for the shell's right-click arrange menu: selects `kind`/`id` like a plain click
## (Shape mode still expands to the whole connected component) without disturbing an existing
## selection that already contains it -- callers check `ctx.selection.has()` first.
func ensure_selected(kind: int, id: int) -> void:
	_select_target(kind, id, false)


func _select_target(kind: int, id: int, additive: bool) -> void:
	if unit() == Mode.SHAPE or unit() == Mode.LAYER:
		var comp := EditMarquee.visible_only(ctx.doc, TopologyQueries.connected_component(ctx.doc, kind, id)) if unit() == Mode.SHAPE \
			else TopologyQueries.layer_component(ctx.doc, TopologyQueries.layer_of(ctx.doc, kind, id))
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
		var picked := _picked_face(kind, id) if unit() == Mode.SHAPE else -1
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
		return TopologyQueries.face_owning_edge(ctx.doc, id)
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
			for ring in f.rings():
				for v in ring:
					vset[int(v)] = true
	for vid in vset:
		var id := int(vid)
		_move_vertices.append(id)
		_orig_pos[id] = ctx.doc.vertices.get_pos(id)
	_move_one_point = MoveLanding.is_one_point(_orig_pos.values())
	_orig_gradient.clear()
	for fid in TransformOps.gradient_faces_fully_in(ctx.doc, vset):
		var f := ctx.doc.faces.get_face(fid)
		_orig_gradient[fid] = {"p0": f.gradient.p0, "p1": f.gradient.p1}
	_move_shape_instances.clear()
	for fid in ShapeComponentOps.instances_intersecting_vertex_set(ctx.doc, _move_vertices):
		_move_shape_instances[fid] = ctx.doc.faces.get_face(fid).instance_offset
	_move_layer_instances.clear()
	for lid in ComponentOps.instances_intersecting_vertex_set(ctx.doc, _move_vertices):
		_move_layer_instances[lid] = ctx.doc.layers.get_layer(lid).instance_offset
	_align.snapshot_box()
	_state = MOVE if not _move_vertices.is_empty() else IDLE
	_align.reset(_state == MOVE)







## The box's moving corner: the live fractional cursor, not the pre-rounded `cell`, so a box spans
## any world rect from `_press_world` (a vertex between whole cells can be boxed alone). `cell` is
## the fallback with no canvas.
func _box_corner(cell: Vector2i) -> Vector2:
	return ctx.canvas.cursor_world() if ctx.canvas != null else Vector2(cell)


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
