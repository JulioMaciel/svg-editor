class_name SvgTreeController
extends Node
## The SVG kind's node dock (SvgTreePanel): the panel emits intent, this mutates the document inside
## an undo pair and refreshes -- the counterpart of the Layers panel's handlers. `record_change` (not
## the begin/end pair) serves the metadata-only ones (visibility, lock, rename): they cannot alter
## derived geometry, and several fire mid-press on a row glyph that end_change()'s synchronous refresh
## would free out from under the in-flight press. See .claude/docs/UNDO.md, SVG_ASSETS.md "UI".

signal dirtied  ## an edit went through: the shell marks the document dirty for the autosaver
signal status_refresh_requested
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var panel: SvgTreePanel
var _ctx: ToolContext


## Builds the panel the shell wraps in the right dock's "SVG Nodes" section.
func attach_ui(ctx: ToolContext) -> SvgTreePanel:
	_ctx = ctx
	panel = SvgTreePanel.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.selection_changed.connect(select)
	panel.visibility_toggled.connect(toggle_visibility)
	panel.lock_toggled.connect(toggle_lock)
	panel.node_renamed.connect(rename)
	panel.delete_requested.connect(delete)
	panel.raise_requested.connect(raise_node)
	panel.lower_requested.connect(lower_node)
	panel.group_requested.connect(group)
	panel.ungroup_requested.connect(ungroup)
	panel.ungroup_all_requested.connect(ungroup_all)
	panel.make_hole_requested.connect(make_hole)
	panel.release_holes_requested.connect(release_holes)
	panel.node_hover_requested.connect(hover)
	panel.node_hover_cleared.connect(clear_hover)
	return panel


## Repaints the node dock from the live tree (the counterpart of the shell's `LayersService.refresh`); a
## no-op for a grid document, whose panel is hidden anyway.
func refresh() -> void:
	if panel == null:
		return
	if _ctx.doc != null and _ctx.doc.is_svg():
		_ctx.svg_selection.retain_existing(_ctx.doc.svg)
		panel.refresh(_ctx.doc.svg, _ctx.svg_selection.ids())
	else:
		panel.refresh(null)


## The tail of every SVG edit: tree, canvas, autosave, status.
func after_change() -> void:
	refresh()
	_ctx.canvas.queue_redraw()
	dirtied.emit()
	status_refresh_requested.emit()


func select(ids: PackedInt32Array) -> void:
	_ctx.svg_selection.select_many(ids)
	_ctx.canvas.queue_redraw()
	status_refresh_requested.emit()


## Hovering a row previews that node (a group: its whole subtree, see CanvasSvgPainter.paint_tree) on canvas.
func hover(id: int) -> void:
	_ctx.canvas.svg_paint.set_hover(id)


func clear_hover() -> void:
	_ctx.canvas.svg_paint.clear_hover()


func toggle_visibility(id: int) -> void:
	var n := _node(id)
	if n == null:
		return
	_ctx.record_change()
	n.visible = not n.visible
	after_change()


func toggle_lock(id: int) -> void:
	var n := _node(id)
	if n == null:
		return
	_ctx.record_change()
	n.locked = not n.locked
	after_change()


func rename(id: int, new_name: String) -> void:
	var n := _node(id)
	if n == null or n.name == new_name:
		return
	_ctx.record_change()
	n.name = new_name
	after_change()


func delete(id: int) -> void:
	if _node(id) == null:
		return
	_ctx.begin_change()
	_ctx.doc.svg.remove(id)
	_ctx.end_change()
	after_change()


## Raise / Lower move a node one slot among its siblings. The panel lists top-of-picture first, so
## "Raise" means later in paint order, i.e. a HIGHER index.
func raise_node(id: int) -> void:
	_reorder(id, 1)


func lower_node(id: int) -> void:
	_reorder(id, -1)


## Wraps the selected nodes in a new group, inserted where the topmost of them sat so the picture does
## not reorder. Refuses a selection spanning more than one parent: there is no single correct place
## for the result, and silently picking one would move artwork.
func group(ids: PackedInt32Array) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg() or ids.size() < 2:
		return
	var parent := -2
	var top := -1
	for id in ids:
		var n := _node(id)
		if n == null:
			return
		if parent == -2:
			parent = n.parent_id
		elif parent != n.parent_id:
			DebugLog.line("[svg] group refused: selection spans more than one parent")
			return
	var siblings := _siblings(parent)
	for id in ids:
		top = maxi(top, siblings.find(id))
	_ctx.begin_change()
	var gid := _ctx.doc.svg.add(SvgNode.Kind.GROUP, parent, top)
	_ctx.doc.svg.get_node(gid).name = "Group"
	for id in _ordered_by_paint(ids, parent):  # re-read per move: each reparent shifts the ones after it
		_ctx.doc.svg.reparent(id, gid)
	_ctx.end_change()
	_ctx.svg_selection.select_only(gid)
	after_change()


## Dissolves a group, leaving its children where they sat in paint order. Composes the group's own
## transform AND opacity into each child (exactly as draw_list composes them down the tree), or a
## transformed / semi-transparent group would silently move or fade its children on ungroup.
func ungroup(id: int) -> void:
	var n := _node(id)
	if n == null or not n.is_group():
		return
	var parent := n.parent_id
	var at := _siblings(parent).find(id)
	_ctx.begin_change()
	var kids := n.children.duplicate()
	var freed := PackedInt32Array()
	for i in kids.size():
		var child := _ctx.doc.svg.get_node(kids[i])
		if child != null:
			child.transform = n.transform * child.transform
			child.opacity = n.opacity * child.opacity
		_ctx.doc.svg.reparent(kids[i], parent, at + i)
		freed.append(kids[i])
	_ctx.doc.svg.remove(id)
	_ctx.end_change()
	_ctx.svg_selection.select_many(freed)
	after_change()


## Make Hole on `ids`: each path becomes a hole of the path beneath it that fully encloses it (SvgHoles). One undo step;
## the plan (`SvgHoles.plan_make`) is checked BEFORE it so a refusal pushes none and reaches the status line.
func make_hole(ids: PackedInt32Array) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return
	var plan := SvgHoles.plan_make(_ctx.doc.svg, ids)
	var why: String = plan["refusal"]
	if why != "":
		_refuse_hole("make", why)
		return
	var pairs: Array[Dictionary] = plan["pairs"]
	_ctx.begin_change()
	var enclosers := SvgHoles.make(_ctx.doc.svg, pairs)
	_ctx.end_change()
	_ctx.svg_selection.select_many(PackedInt32Array(enclosers))
	for p in pairs:
		DebugLog.line("[svg-hole] make n%d -> n%d holes=%d" % [int(p["inner"]), int(p["encloser"]),
			SvgHoles.count(_ctx.doc.svg.get_node(int(p["encloser"])))])
	status_message.emit("Made %d %s" % [pairs.size(), "hole" if pairs.size() == 1 else "holes"])
	after_change()


## Release Holes on `ids`: every hole of each path becomes a node of its own right above it.
func release_holes(ids: PackedInt32Array) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return
	var picks := PackedInt32Array()
	for id in ids:
		if SvgHoles.count(_node(id)) > 0:
			picks.append(id)
	if picks.is_empty():
		_refuse_hole("release", "Select a path with holes")
		return
	for id in picks:
		var why := SvgHoles.release_refusal(_ctx.doc.svg, id)
		if why != "":
			_refuse_hole("release", "'%s' %s" % [_node(id).name if _node(id).name != "" else "Path %d" % id, why])
			return
	_ctx.begin_change()
	var made: Array[int] = []
	for id in picks:
		made.append_array(SvgHoles.release(_ctx.doc.svg, id))
	_ctx.end_change()
	_ctx.svg_selection.select_many(PackedInt32Array(made))
	DebugLog.line("[svg-hole] release %s -> %s" % [DebugLog.ids("n", Array(picks)), DebugLog.ids("n", made)])
	status_message.emit("Released %d %s" % [made.size(), "hole" if made.size() == 1 else "holes"])
	after_change()


func _refuse_hole(op: String, why: String) -> void:
	DebugLog.line("[svg-hole] %s refused: %s" % [op, why])
	status_refusal.emit("%s Hole: %s" % [op.capitalize(), why])


## Flattens a group: every descendant PATH becomes a direct child of the clicked group, in paint order,
## and every group INSIDE it is removed; the clicked group itself survives (the difference from Ungroup)
## and its own transform / opacity are NOT composed in. An inner group that cannot be dissolved without
## changing the picture is kept WHOLE and moved up as a unit: one with a clip of its own, a
## `needs_raster` one, or a HIDDEN one (dissolving it would make its children appear).
func ungroup_all(id: int) -> void:
	var n := _node(id)
	if n == null or not n.is_group():
		return
	var moved: Array[Dictionary] = []
	var dissolved := PackedInt32Array()
	for child in n.children:
		_collect_flattened(child, Transform2D.IDENTITY, 1.0, moved, dissolved)
	if dissolved.is_empty():
		return  # nothing nested to remove: a no-op edit pushes no undo step
	_ctx.begin_change()
	var kept := PackedInt32Array()
	for i in moved.size():
		var entry: Dictionary = moved[i]
		var node := _ctx.doc.svg.get_node(int(entry["id"]))
		if node == null:
			continue
		node.transform = (entry["xform"] as Transform2D) * node.transform
		node.opacity = float(entry["opacity"]) * node.opacity
		# Index i keeps the walk's order: those already moved occupy 0..i-1, the groups still to be
		# removed trail behind.
		_ctx.doc.svg.reparent(node.id, id, i)
		kept.append(node.id)
	for gid in dissolved:  # outer-first, so removing an outer group takes its nested ones: hence has()
		if _ctx.doc.svg.has(gid):
			_ctx.doc.svg.remove(gid)
	_ctx.end_change()
	_ctx.svg_selection.select_many(kept)
	after_change()


func _reorder(id: int, delta: int) -> void:
	var n := _node(id)
	if n == null:
		return
	var siblings := _siblings(n.parent_id)
	var at := siblings.find(id)
	var to := at + delta
	if at == -1 or to < 0 or to >= siblings.size():
		return
	_ctx.begin_change()
	_ctx.doc.svg.move_to_index(id, to)
	_ctx.end_change()
	after_change()


## Depth-first over `id` and its subtree in paint order: appends every node that must move up to `out`
## (with the composed transform / opacity of the groups dissolved above it) and every dissolved group
## to `dissolved`. Bounded by the tree's depth, which SvgTree keeps acyclic.
func _collect_flattened(id: int, xform: Transform2D, opacity: float,
		out: Array[Dictionary], dissolved: PackedInt32Array) -> void:
	var n := _ctx.doc.svg.get_node(id)
	if n == null:
		return
	if n.is_group() and not n.has_clip() and not n.needs_raster and n.visible:
		dissolved.append(id)
		for child in n.children:
			_collect_flattened(child, xform * n.transform, opacity * n.opacity, out, dissolved)
		return
	out.append({"id": id, "xform": xform, "opacity": opacity})


## `ids` in their current paint order under `parent`, so a batch reparent keeps the stacking.
func _ordered_by_paint(ids: PackedInt32Array, parent: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for sib in _siblings(parent):
		if ids.has(sib):
			out.append(sib)
	return out


func _siblings(parent: int) -> PackedInt32Array:
	return _ctx.doc.svg.children_of(parent) if parent != -1 else _ctx.doc.svg.roots()


func _node(id: int) -> SvgNode:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return null
	return _ctx.doc.svg.get_node(id)
