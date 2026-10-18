class_name SvgNodeTool
extends Tool
## Anchor-level editing for an SVG-model document: drag anchors, drag their bezier handles, add an
## anchor on a segment, delete one. The SVG kind's counterpart to EditTool's VERTEX and CURVE modes
## rolled into one -- SVG has a single curve kind (cubic, one handle per side of each anchor), so
## there is nothing to switch between the way a grid edge switches QUAD/CUBIC.
##
## Handles are shown for SELECTED anchors only, the way Inkscape and Figma both do it: a path of any
## complexity is unreadable with every handle drawn at once, and it makes the pick order
## unambiguous -- a visible handle always wins over the anchor underneath it.
##
## Everything is picked and dragged in WORLD space and converted back through the node's own
## transform on write, so editing a node that lives inside a scaled or rotated group behaves the
## same as one at the root.

enum { IDLE, MOVE_ANCHOR, MOVE_HANDLE }

## Handle grab radius as a multiple of the canvas pick tolerance -- handles are drawn smaller than
## anchors but must stay at least as easy to grab, since they sit on top of them.
const HANDLE_TOL_SCALE := 1.0

var _state := IDLE
var _node_id := -1
var _sub := -1
var _idx := -1
var _out_side := false  # which handle of the anchor is being dragged
## Where the press landed, in the edited node's local space, plus how much of the drag has been
## applied so far. The delta is measured from the PRESS POINT, never from the pressed anchor: that
## anchor may not be in the selection (a shift-click can toggle it out), in which case it never
## moves, the delta never shrinks, and every motion event re-applies the whole thing.
var _press_local := Vector2.ZERO
var _last_applied := Vector2.ZERO
var _changed := false


func activate() -> void:
	_state = IDLE
	if ctx.canvas != null:
		ctx.canvas.svg_paint.set_show_anchors(true)


func deactivate() -> void:
	_close_change()
	_state = IDLE
	if ctx.canvas != null:
		ctx.canvas.svg_paint.set_show_anchors(false)


## Esc mid-drag. The edit stays applied and is closed properly rather than abandoned: the undo entry
## was already pushed on the first motion, so Ctrl+Z is the way back, and this is the contract
## EditTool.cancel already established. Skipping end_change left the geometry mutated but never
## fired model_changed, so the document was silently never marked dirty.
func cancel() -> bool:
	if _state == IDLE:
		return false
	_close_change()
	_state = IDLE
	return true


func _close_change() -> void:
	if _changed:
		_changed = false
		if _state == MOVE_ANCHOR:
			DebugLog.line("[svg-node] move n%d anchors=%d d=%s" % [_node_id, ctx.svg_selection.anchor_count(),
				DebugLog.vec(_last_applied)])
		elif _state == MOVE_HANDLE:
			DebugLog.line("[svg-node] handle n%d s%da%d side=%s" % [_node_id, _sub, _idx, "out" if _out_side else "in"])
		ctx.end_change()


func on_pressed(_cell: Vector2i, additive: bool) -> void:
	if not _is_svg():
		return
	_state = IDLE
	_changed = false
	var world := ctx.canvas.cursor_world()
	var tol := maxf(ctx.canvas.world_pick_tol(), 0.001)

	# A visible handle wins over everything -- it is drawn on top and is the smaller target.
	var handle := _handle_at(world, tol * HANDLE_TOL_SCALE)
	if not handle.is_empty():
		_node_id = int(handle["node"])
		_sub = int(handle["subpath"])
		_idx = int(handle["anchor"])
		_out_side = bool(handle["out"])
		_state = MOVE_HANDLE
		return

	var anchor := _anchor_at(world, tol)
	if not anchor.is_empty():
		var node_id := int(anchor["node"])
		var key := SvgSelection.anchor_key(int(anchor["subpath"]), int(anchor["anchor"]))
		if additive:
			ctx.svg_selection.toggle_anchor(node_id, key)
		else:
			ctx.svg_selection.select_anchor_only(node_id, key)
		_node_id = node_id
		_sub = int(anchor["subpath"])
		_idx = int(anchor["anchor"])
		_press_local = _local_of(node_id, world)
		_last_applied = Vector2.ZERO
		# A shift-click that toggled this anchor OUT of the selection is a deselect, not the start of
		# a drag -- arming one would move the anchors that are still selected while the cursor tracks
		# an anchor that no longer follows it.
		_state = MOVE_ANCHOR if ctx.svg_selection.has_anchor(node_id, key) else IDLE
		return

	# Nothing anchor-ish under the cursor: fall back to picking a whole node to edit.
	var hit := SvgPicker.node_at(ctx.doc.svg, world)
	if hit == -1:
		ctx.svg_selection.clear()
	else:
		ctx.svg_selection.select_only(hit)


## Right-click on an anchor removes it. A subpath that drops below two anchors draws nothing, so the
## whole node goes rather than leaving an invisible husk behind.
func on_secondary(_cell: Vector2i) -> void:
	if not _is_svg():
		return
	var world := ctx.canvas.cursor_world()
	var anchor := _anchor_at(world, maxf(ctx.canvas.world_pick_tol(), 0.001))
	if anchor.is_empty():
		return
	var node := ctx.doc.svg.get_node(int(anchor["node"]))
	if node == null or node.locked:
		return
	ctx.begin_change()
	node.subpaths[int(anchor["subpath"])].remove_anchor(int(anchor["anchor"]))
	if node.subpaths[int(anchor["subpath"])].size() < 2:
		node.subpaths.remove_at(int(anchor["subpath"]))
	var node_gone := node.subpaths.is_empty()
	if node_gone:
		ctx.doc.svg.remove(node.id)
	ctx.svg_selection.clear_anchors()
	ctx.end_change()
	DebugLog.line("[svg-node] remove n%d s%da%d%s" % [node.id, int(anchor["subpath"]), int(anchor["anchor"]),
		" node_removed" if node_gone else ""])


## Double-click on a segment inserts an anchor at the click point, splitting it. The new anchor is
## a corner (no handles): splitting a curve so it keeps its exact shape needs de Casteljau on both
## halves, which is a separate change; this is the useful, predictable half.
func on_double_pressed(_cell: Vector2i) -> void:
	if not _is_svg():
		return
	var world := ctx.canvas.cursor_world()
	var found := _segment_at(world, maxf(ctx.canvas.world_pick_tol(), 0.001))
	if found.is_empty():
		return
	var node := ctx.doc.svg.get_node(int(found["node"]))
	if node == null or node.locked:
		return
	var sp := node.subpaths[int(found["subpath"])]
	var at := int(found["after"]) + 1
	ctx.begin_change()
	var local := ctx.doc.svg.world_transform(node.id).affine_inverse() * world
	sp.anchors.insert(at, TopologyOps.snap_decimal(local))
	sp.in_handles.insert(at, Vector2.ZERO)
	sp.out_handles.insert(at, Vector2.ZERO)
	ctx.svg_selection.select_anchor_only(node.id, SvgSelection.anchor_key(int(found["subpath"]), at))
	ctx.end_change()
	DebugLog.line("[svg-node] insert n%d s%da%d at=%s" % [node.id, int(found["subpath"]), at, DebugLog.vec(sp.anchors[at])])


func on_dragged(_cell: Vector2i) -> void:
	if _state == IDLE or not _is_svg():
		return
	var node := ctx.doc.svg.get_node(_node_id)
	if node == null or node.locked or _sub >= node.subpaths.size():
		return
	var sp := node.subpaths[_sub]
	if _idx >= sp.size():
		return
	var local := _local_of(_node_id, ctx.canvas.cursor_world())
	if not _changed:
		ctx.begin_change()
		_changed = true
	if _state == MOVE_ANCHOR:
		# Measured from the PRESS POINT and applied incrementally, so the delta is independent of
		# whether the pressed anchor is itself moving. Every SELECTED anchor moves together, so a
		# multi-anchor selection drags as a unit.
		var delta := local - _press_local
		if delta == _last_applied:
			return
		var step := delta - _last_applied
		_last_applied = delta
		for key in ctx.svg_selection.anchor_keys():
			var s := SvgSelection.anchor_subpath(key)
			var a := SvgSelection.anchor_index(key)
			if s < node.subpaths.size() and a < node.subpaths[s].size():
				node.subpaths[s].anchors[a] += step
	else:
		var offset := local - sp.anchors[_idx]
		if _out_side:
			sp.out_handles[_idx] = offset
		else:
			sp.in_handles[_idx] = offset
	ctx.emit_live_change()


func on_released(_cell: Vector2i) -> void:
	_close_change()
	_state = IDLE


## `world` in `node_id`'s own local space, snapped -- the one place the world-to-local conversion
## happens, so press and drag agree about the frame they are measuring in.
func _local_of(node_id: int, world: Vector2) -> Vector2:
	return TopologyOps.snap_decimal(ctx.doc.svg.world_transform(node_id).affine_inverse() * world)


## The handle under `world`, as {node, subpath, anchor, out}, or {} -- searched over the SELECTED
## anchors only, which is exactly what is drawn.
func _handle_at(world: Vector2, tol: float) -> Dictionary:
	var node_id := ctx.svg_selection.anchor_node
	var node := ctx.doc.svg.get_node(node_id)
	if node == null or node.locked:
		return {}
	var xf := ctx.doc.svg.world_transform(node_id)
	var best := tol * tol
	var found: Dictionary = {}
	for key in ctx.svg_selection.anchor_keys():
		var s := SvgSelection.anchor_subpath(key)
		var a := SvgSelection.anchor_index(key)
		if s >= node.subpaths.size() or a >= node.subpaths[s].size():
			continue
		var sp := node.subpaths[s]
		for out_side in [false, true]:
			var off: Vector2 = sp.out_handles[a] if out_side else sp.in_handles[a]
			if off == Vector2.ZERO:
				continue  # a zero handle sits exactly on its anchor; picking it would be ambiguous
			var d := (xf * (sp.anchors[a] + off)).distance_squared_to(world)
			if d <= best:
				best = d
				found = {"node": node_id, "subpath": s, "anchor": a, "out": out_side}
	return found


## The anchor under `world` across every selected node, as {node, subpath, anchor}, or {}.
func _anchor_at(world: Vector2, tol: float) -> Dictionary:
	var best := tol * tol
	var found: Dictionary = {}
	for node_id in _editable_nodes():
		var node := ctx.doc.svg.get_node(node_id)
		if node == null or node.locked:
			continue
		var xf := ctx.doc.svg.world_transform(node_id)
		for s in node.subpaths.size():
			var sp := node.subpaths[s]
			for a in sp.size():
				var d := (xf * sp.anchors[a]).distance_squared_to(world)
				if d <= best:
					best = d
					found = {"node": node_id, "subpath": s, "anchor": a}
	return found


## The segment under `world`, as {node, subpath, after} where `after` is the index of the anchor the
## segment leaves from.
func _segment_at(world: Vector2, tol: float) -> Dictionary:
	var best := tol
	var found: Dictionary = {}
	for node_id in _editable_nodes():
		var node := ctx.doc.svg.get_node(node_id)
		if node == null or node.locked:
			continue
		var xf := ctx.doc.svg.world_transform(node_id)
		for s in node.subpaths.size():
			var sp := node.subpaths[s]
			var n := sp.size()
			for seg in sp.segment_count():
				var a := xf * sp.anchors[seg]
				var b := xf * sp.anchors[(seg + 1) % n]
				var d := world.distance_to(Geometry2D.get_closest_point_to_segment(world, a, b))
				if d <= best:
					best = d
					found = {"node": node_id, "subpath": s, "after": seg}
	return found


## Which nodes this tool acts on: the current selection, or the node whose anchors are selected.
func _editable_nodes() -> PackedInt32Array:
	var ids := ctx.svg_selection.ids()
	if ids.is_empty() and ctx.svg_selection.anchor_node != -1:
		ids = PackedInt32Array([ctx.svg_selection.anchor_node])
	return ids


func _is_svg() -> bool:
	return ctx.doc != null and ctx.doc.is_svg() and ctx.svg_selection != null and ctx.canvas != null
