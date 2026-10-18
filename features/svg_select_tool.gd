class_name SvgSelectTool
extends Tool
## Pick and move whole nodes in an SVG-model document -- the SVG kind's default tool, and roughly
## what EditTool's SHAPE and LAYER modes are for a grid document.
##
## Like every other tool here it IGNORES the `cell: Vector2i` the canvas hands it and reads
## `ctx.canvas.cursor_world()` instead: an SVG document is float-space, so a whole-cell press
## position would quantise every drag to the grid. That is the same thing EditTool's own curve
## handles, LineTool, GradientHandleTool and ReferenceTool already do; no new canvas signal is
## needed for float input.
##
## A move writes the delta into each selected node's own `transform`, not into its anchors: that is
## what a transform is for, it keeps the geometry (and so the cached tessellation's signature per
## subpath) untouched, and it means moving a group moves everything under it for free. The delta is
## converted into each node's PARENT space first, so dragging a node that lives inside a scaled or
## rotated group tracks the cursor instead of drifting.

## Drag distance (world cells) below which a press counts as a click, not a move -- keeps a plain
## selecting click from pushing an undo step for a sub-pixel wobble.
const MOVE_EPSILON := 0.001

enum { IDLE, MOVE, BOX }

var _state := IDLE
var _press_world := Vector2.ZERO
var _last_applied := Vector2.ZERO
var _changed := false


func activate() -> void:
	_state = IDLE


func deactivate() -> void:
	_reset()


func cancel() -> bool:
	if _state == IDLE:
		return false
	if _state == MOVE and _changed:
		# Put everything back where it started; the undo entry was pushed on the first real move.
		_translate_selection(-_last_applied)
		ctx.emit_live_change()
		DebugLog.line("[svg-select] move cancel")
	_reset()
	if ctx.canvas != null:
		ctx.canvas.guides.clear_select_box()
	return true


func on_pressed(_cell: Vector2i, additive: bool) -> void:
	_press(additive, Input.is_key_pressed(KEY_ALT))


## `alt_held` is read from the live `Input` state by `on_pressed` so a test can drive it without faking
## global key state. Alt+press never picks or moves: it always starts the marquee, even over a node.
func _press(additive: bool, alt_held: bool) -> void:
	if not _is_svg():
		return
	_press_world = ctx.canvas.cursor_world()
	_last_applied = Vector2.ZERO
	_changed = false
	var hit := -1 if alt_held else SvgPicker.node_at(ctx.doc.svg, _press_world)
	if hit == -1:
		# Empty space (or Alt): start a marquee. A plain (non-additive) press also drops the selection,
		# the same thing ToolController does for the grid selection.
		if not additive:
			ctx.svg_selection.clear()
		_state = BOX
		return
	if additive:
		ctx.svg_selection.toggle(hit)
	elif not ctx.svg_selection.has(hit):
		ctx.svg_selection.select_only(hit)
	_state = MOVE


func on_dragged(_cell: Vector2i) -> void:
	if _state == IDLE or not _is_svg():
		return
	var world := ctx.canvas.cursor_world()
	if _state == BOX:
		ctx.canvas.guides.set_select_box_world(_press_world, world)
		return
	var delta := TopologyOps.snap_decimal(world - _press_world)
	if delta.is_equal_approx(_last_applied):
		return
	if not _changed and delta.length() > MOVE_EPSILON:
		# One undo entry per drag, pushed on the first movement that actually lands -- the same
		# "begin on first real change" shape ReferenceTool uses.
		ctx.begin_change()
		_changed = true
	if not _changed:
		return
	_translate_selection(delta - _last_applied)
	_last_applied = delta
	ctx.emit_live_change()


func on_released(_cell: Vector2i) -> void:
	if not _is_svg():
		_reset()
		return
	if _state == BOX:
		var rect := _box(ctx.canvas.cursor_world())
		ctx.canvas.guides.clear_select_box()
		if rect.size.length() > MOVE_EPSILON:
			ctx.svg_selection.select_many(SvgPicker.nodes_in_rect(ctx.doc.svg, rect))
	elif _changed:
		DebugLog.line("[svg-select] move nodes=%d d=%s" % [ctx.svg_selection.count(), DebugLog.vec(_last_applied)])
		DebugLog.verbose_line("[svg-select] move n=%s" % DebugLog.ids("n", Array(ctx.svg_selection.ids())))
		ctx.end_change()
	_reset()


## Moves every selected node by `delta` (world cells). A node whose own ancestor is also selected is
## skipped -- the ancestor's transform already carries it, and applying both would move it twice.
func _translate_selection(delta: Vector2) -> void:
	if delta == Vector2.ZERO:
		return
	var tree := ctx.doc.svg
	for id in ctx.svg_selection.ids():
		var node := tree.get_node(id)
		if node == null or node.locked or _has_selected_ancestor(tree, id):
			continue
		# The delta arrives in world space; a node's transform lives in its PARENT's space.
		var local := delta
		if node.parent_id != -1:
			local = tree.world_transform(node.parent_id).affine_inverse().basis_xform(delta)
		node.transform.origin += local


func _has_selected_ancestor(tree: SvgTree, id: int) -> bool:
	var node := tree.get_node(id)
	while node != null and node.parent_id != -1:
		if ctx.svg_selection.has(node.parent_id):
			return true
		node = tree.get_node(node.parent_id)
	return false


func _box(world: Vector2) -> Rect2:
	return Rect2(_press_world, Vector2.ZERO).expand(world)


func _is_svg() -> bool:
	return ctx.doc != null and ctx.doc.is_svg() and ctx.svg_selection != null and ctx.canvas != null


func _reset() -> void:
	_state = IDLE
	_changed = false
	_last_applied = Vector2.ZERO
