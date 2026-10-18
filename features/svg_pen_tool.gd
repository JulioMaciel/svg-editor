class_name SvgPenTool
extends Tool
## Draws new paths in an SVG-model document: click for a corner anchor, click-and-drag for a smooth
## one (the drag sets its outgoing handle and mirrors it into the incoming side, so the curve passes
## through smoothly). The SVG kind's counterpart to LineTool -- but where that builds a closed
## ribbon FACE, because a grid edge paints nothing, this builds a real path.
##
## Finishing:
##   * click the first anchor  -> closes the subpath
##   * Enter (`confirm`)       -> finishes it open
##   * right-click             -> removes the last anchor, same as LineTool's own undo-a-point
##   * Esc (`cancel`)          -> discards the whole in-progress path
##
## The whole chain is ONE undo step, opened on the first click and closed when the path is finished,
## so a five-click shape does not cost five Ctrl+Z. The node is real and in the tree the entire time,
## which is what makes it draw as you go without any separate preview path.

var _node_id := -1
var _dragging := false


func activate() -> void:
	_node_id = -1
	_dragging = false
	if ctx.canvas != null:
		ctx.canvas.svg_paint.set_show_anchors(true)


func deactivate() -> void:
	_finish()
	if ctx.canvas != null:
		ctx.canvas.svg_paint.set_show_anchors(false)


## Esc: throw the in-progress path away entirely.
func cancel() -> bool:
	if _node_id == -1:
		return false
	var id := _node_id
	_node_id = -1
	_dragging = false
	ctx.doc.svg.remove(id)
	ctx.svg_selection.clear()
	ctx.end_change()
	DebugLog.line("[svg-pen] cancel n%d" % id)
	return true


## Enter: keep the path as drawn, open.
func confirm() -> void:
	_finish()


func on_pressed(_cell: Vector2i, _additive: bool) -> void:
	if not _is_svg():
		return
	var world := ctx.canvas.cursor_world()
	if _node_id == -1:
		_start(world)
		_dragging = true
		return
	var sp := _subpath()
	if sp == null:
		return
	# Clicking the first anchor closes the loop rather than stacking a duplicate on top of it.
	if sp.size() >= 3 and _local(world).distance_to(sp.anchors[0]) <= _close_tolerance():
		sp.closed = true
		_finish()
		return
	sp.add_anchor(_local(world))
	_dragging = true
	ctx.emit_live_change()


## Dragging straight after a click bends the anchor just placed: the drag point is its outgoing
## handle, mirrored into the incoming side so the curve runs smoothly through it.
func on_dragged(_cell: Vector2i) -> void:
	if not _dragging or _node_id == -1 or not _is_svg():
		return
	var sp := _subpath()
	if sp == null or sp.size() == 0:
		return
	var last := sp.size() - 1
	var offset := _local(ctx.canvas.cursor_world()) - sp.anchors[last]
	sp.out_handles[last] = offset
	sp.in_handles[last] = -offset
	ctx.emit_live_change()


func on_released(_cell: Vector2i) -> void:
	_dragging = false


## Right-click removes the last anchor placed; removing the last one left abandons the path.
func on_secondary(_cell: Vector2i) -> void:
	if _node_id == -1 or not _is_svg():
		return
	var sp := _subpath()
	if sp == null:
		return
	sp.remove_anchor(sp.size() - 1)
	if sp.size() == 0:
		cancel()
		return
	ctx.emit_live_change()


func _start(world: Vector2) -> void:
	ctx.begin_change()
	_node_id = ctx.doc.svg.add(SvgNode.Kind.PATH)
	var node := ctx.doc.svg.get_node(_node_id)
	node.name = "Path"
	node.fill = ctx.color
	var sp := SvgSubpath.new()
	sp.add_anchor(TopologyOps.snap_decimal(world))
	node.subpaths = [sp]
	ctx.svg_selection.select_only(_node_id)
	ctx.emit_live_change()


## Commits the chain. A path that never got a second anchor draws nothing, so it is dropped rather
## than left in the tree as an invisible row.
func _finish() -> void:
	if _node_id == -1:
		return
	var id := _node_id
	_node_id = -1
	_dragging = false
	var node := ctx.doc.svg.get_node(id)
	if node != null and (node.subpaths.is_empty() or node.subpaths[0].size() < 2):
		ctx.doc.svg.remove(id)
		ctx.svg_selection.clear()
		DebugLog.line("[svg-pen] dropped n%d: under 2 anchors" % id)
	elif node != null:
		DebugLog.line("[svg-pen] n%d anchors=%d closed=%s" % [id, node.subpaths[0].size(), node.subpaths[0].closed])
	ctx.end_change()


func _subpath() -> SvgSubpath:
	var node := ctx.doc.svg.get_node(_node_id)
	if node == null or node.subpaths.is_empty():
		return null
	return node.subpaths[0]


## The cursor point in the new node's own space, snapped. The node has an identity transform, so
## this is only a translation in practice -- written through world_transform anyway so it keeps
## working if a future change parents a fresh path under a group.
func _local(world: Vector2) -> Vector2:
	var inv := ctx.doc.svg.world_transform(_node_id).affine_inverse()
	return TopologyOps.snap_decimal(inv * world)


## How close to the first anchor a click has to land to close the loop -- the canvas pick tolerance,
## so it stays a constant on-screen distance at any zoom.
func _close_tolerance() -> float:
	return maxf(ctx.canvas.world_pick_tol(), 0.001)


func _is_svg() -> bool:
	return ctx.doc != null and ctx.doc.is_svg() and ctx.svg_selection != null and ctx.canvas != null
