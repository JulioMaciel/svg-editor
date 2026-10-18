class_name EditCommandsController
extends Node
## The canvas's selection commands (the keys and the arrange menu share them through the shell's `_dispatch`): delete,
## bring / send, arrow-key nudge, the in-process shape / layer clipboard (copy / paste / duplicate) and Copy as SVG. Reads
## the document through `ToolContext` at call time.

signal svg_changed  ## an SVG node delete -> the shell refreshes the SVG tree
signal image_paste_requested  ## Ctrl+V with nothing on the in-process clipboard -> the reference image paste
signal status_message(text: String)  ## the outcome of a command, for the status line
signal status_refusal(text: String)  ## a command that had nothing to act on

## Arrow-key nudge coalescing (see `nudge`): the idle window that keeps a run of taps in one undo step.
const NUDGE_COALESCE_MSEC := 600

var tools: ToolController  ## set by the shell's `_setup_tools`

var _ctx: ToolContext
var _svc: LayersService
var _clipboard: Dictionary = {}  # the last Ctrl+C payload (a `ClipboardOps` blob): self-contained, survives an asset switch
var _nudge_run_until_msec: int = 0  # idle deadline of the current nudge run
var _nudge_run_version: int = -1  # the `History.version()` the run last agreed with: a mismatch starts a fresh step


func attach(ctx: ToolContext, svc: LayersService) -> void:
	_ctx = ctx
	_svc = svc


## A new selection starts a new nudge undo step.
func on_selection_changed() -> void:
	_nudge_run_until_msec = 0


func delete_selected() -> void:
	var doc := _ctx.doc
	var selection := _ctx.selection
	if doc.is_svg():
		var svg_selection := _ctx.svg_selection
		if svg_selection.is_empty():
			status_refusal.emit("Delete: nothing selected")
			return
		_ctx.begin_change("Delete")
		var svg_count := svg_selection.ids().size()
		for id in svg_selection.ids():
			doc.svg.remove(id)
		svg_selection.clear()
		_ctx.end_change()
		svg_changed.emit()
		DebugLog.line("[delete] svg")
		status_message.emit("Deleted %d node%s" % [svg_count, "" if svg_count == 1 else "s"])
		return
	if selection.is_empty():
		status_refusal.emit("Delete: nothing selected")
		return
	var deleted: int = selection.of_kind(SelectionModel.Kind.FACE).size() + selection.of_kind(SelectionModel.Kind.EDGE).size() + selection.of_kind(SelectionModel.Kind.VERTEX).size()
	_ctx.begin_change("Delete")
	TopologyDelete.delete_faces(doc, selection.of_kind(SelectionModel.Kind.FACE))
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		TopologyDelete.delete_edge_or_straighten(doc, eid)
	for vid in selection.of_kind(SelectionModel.Kind.VERTEX):
		VertexEdgeOps.dissolve_vertex(doc, vid)
	selection.clear()
	_ctx.end_change()
	DebugLog.line("[delete]")
	status_message.emit("Deleted %d item%s" % [deleted, "" if deleted == 1 else "s"])


## `op` is one of `TopologyOps`' bring / send-selection functions (doc, face_ids, edge_ids). A no-op when no face or edge
## is selected.
func apply_order_op(op: Callable) -> void:
	var face_ids := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	var edge_ids := _ctx.selection.of_kind(SelectionModel.Kind.EDGE)
	if face_ids.is_empty() and edge_ids.is_empty():
		return
	_ctx.begin_change("Reorder")
	op.call(_ctx.doc, face_ids, edge_ids)
	_ctx.end_change()


## Default = decimal-grid nudge (0.1 cell per press), Shift = a whole cell (Ctrl / Alt collide with Ctrl+D / Ctrl+S).
## A run of quick taps is ONE undo entry: the first nudge snapshots the pre-run state, the rest just mutate. Key echoes are
## dropped upstream, so a "run" is consecutive taps (hence an idle window, not a key-release edge). The run breaks when
## anything else touches history (`History.version()` moves) or the selection changes (`on_selection_changed`).
func nudge(dir: Vector2i) -> void:
	if tools.in_outline_mode():
		return  # Outline mode only selects: nothing moves in it
	var doc := _ctx.doc
	var selection := _ctx.selection
	var vset := _selected_vertex_set()
	if vset.is_empty():
		return
	# Same rule as EditTool's drag: a selected vertex or edge end on a compound's cut line takes its twin along
	# (SeamTwins); a selected face's loop does not.
	var picked: Array[int] = []
	for vid in selection.of_kind(SelectionModel.Kind.VERTEX):
		picked.append(vid)
	for eid in selection.of_kind(SelectionModel.Kind.EDGE):
		var e := doc.edges.get_edge(eid)
		if e != null:
			picked.append(e.a)
			picked.append(e.b)
	for twin in SeamTwins.of(doc, picked):
		vset[twin] = true
	var delta := Vector2(dir)
	if not Input.is_key_pressed(KEY_SHIFT):
		delta *= 0.1
	var vertex_ids: Array[int] = []
	var starts: Array[Vector2] = []
	for vid in vset:
		vertex_ids.append(int(vid))
		starts.append(doc.vertices.get_pos(int(vid)))
	# A lone vertex (plus stacked seam twins) lands ON the 0.1 grid, so a nudge repairs an off-grid one; a multi-vertex
	# nudge stays rigid (MoveLanding).
	if MoveLanding.is_one_point(starts):
		delta = MoveLanding.landing_delta(starts[0], delta)
	var shape_insts := ShapeComponentOps.instances_intersecting_vertex_set(doc, vertex_ids)
	var layer_insts := ComponentOps.instances_intersecting_vertex_set(doc, vertex_ids)
	var now := Time.get_ticks_msec()
	if now >= _nudge_run_until_msec or _ctx.history.version() != _nudge_run_version:
		_ctx.begin_change("Nudge")
		# One baseline line per coalesced run (= one undo step); each keypress is verbose-only.
		DebugLog.line("[nudge] v=%d" % vertex_ids.size())
		DebugLog.verbose_line("[nudge] v=%s" % DebugLog.ids("v", vertex_ids))
	DebugLog.verbose_line("[nudge] d=%s" % DebugLog.vec(delta))
	_nudge_run_until_msec = now + NUDGE_COALESCE_MSEC
	_nudge_run_version = _ctx.history.version()
	for fid in shape_insts:
		var f := doc.faces.get_face(fid)
		ShapeComponentOps.set_shape_instance_offset(doc, fid, f.instance_offset + delta)
	for lid in layer_insts:
		var l := doc.layers.get_layer(lid)
		ComponentOps.set_instance_offset(doc, lid, l.instance_offset + delta)
	for vid in vset:
		var id := int(vid)
		doc.vertices.set_pos(id, doc.vertices.get_pos(id) + delta)
	for fid in TransformOps.gradient_faces_fully_in(doc, vset):
		var f2 := doc.faces.get_face(fid)
		f2.gradient.p0 += delta
		f2.gradient.p1 += delta
	_ctx.end_change()


## Ctrl+A: selects everything the current Edit mode picks (its unit -- vertices, edges, shapes, layers), through the same
## `EditMarquee` a box-select uses, so visibility, lock and edit-scope rules hold. Replaces the selection.
func select_all() -> void:
	var doc := _ctx.doc
	if doc == null or doc.is_svg() or tools.active_id() != ToolController.Id.EDIT:
		status_refusal.emit("Select all: pick an Edit mode on a grid asset first")
		return
	_ctx.selection.clear()
	EditMarquee.apply(_ctx, tools.edit_mode(), Vector2(-1.0e6, -1.0e6), Vector2(1.0e6, 1.0e6))
	DebugLog.line("[select-all] unit=%d n=%d" % [tools.edit_mode(), _ctx.selection.count()])


## Bounding box (grid cells) of every vertex the selection touches; a zero Rect2 when nothing is selected.
func selection_bounds() -> Rect2:
	var vset := _selected_vertex_set()
	if vset.is_empty():
		return Rect2()
	var rect := Rect2()
	var first := true
	for vid in vset:
		var p := _ctx.doc.vertices.get_pos(int(vid))
		rect = Rect2(p, Vector2.ZERO) if first else rect.expand(p)
		first = false
	return rect


func copy_selection() -> void:
	if _ctx.selection.is_empty():
		status_refusal.emit("Copy: nothing selected")
		return
	var blob := ClipboardOps.copy_selection(_ctx.doc, _ctx.selection)
	if blob.is_empty():
		return
	_clipboard = blob
	DebugLog.line("[clipboard] copied selection (%d edges, %d faces)" % [
		(blob["edges"] as Array).size(), (blob["faces"] as Array).size()])
	status_message.emit("Copied %s" % _counted(blob))


## The in-process shape / layer clipboard wins over the OS image clipboard: pastes (offset) into the open document, or
## into another one after an asset switch. Only an empty one falls back to the reference image paste.
func paste() -> void:
	var doc := _ctx.doc
	match _clipboard.get("kind", ""):
		"selection":
			_ctx.begin_change("Paste")
			var new_ids := ClipboardOps.paste_selection(doc, _clipboard, _ctx.active_layer)
			_ctx.end_change()
			_ctx.select_result(new_ids)
			DebugLog.line("[clipboard] pasted selection onto layer %d" % _ctx.active_layer)
			status_message.emit("Pasted %s" % _counted(_clipboard))
		"layer":
			_ctx.begin_change("Paste layer")
			var new_id := ClipboardOps.paste_layer(doc, _clipboard)
			_ctx.end_change()
			if new_id != -1:
				_svc.set_active(new_id)
			_svc.refresh()
			DebugLog.line("[clipboard] pasted layer -> L%d" % new_id)
			status_message.emit("Pasted layer")
		_:
			image_paste_requested.emit()


func on_layer_copy(id: int) -> void:
	var blob := ClipboardOps.copy_layer(_ctx.doc, id)
	if blob.is_empty():
		return
	_clipboard = blob
	DebugLog.line("[clipboard] copied layer %d" % id)
	status_message.emit("Copied layer")


## Ctrl+D: copy + paste the selection in one undo step onto the active layer (offset by `ClipboardOps.PASTE_OFFSET`),
## without touching `_clipboard` -- a duplicate is not a copy the user asked to keep.
func duplicate_selection() -> void:
	var doc := _ctx.doc
	if _ctx.selection.is_empty():
		status_refusal.emit("Duplicate: nothing selected")
		return
	var blob := ClipboardOps.copy_selection(doc, _ctx.selection)
	if blob.is_empty():
		return
	_ctx.begin_change("Duplicate")
	var new_ids := ClipboardOps.paste_selection(doc, blob, _ctx.active_layer)
	_ctx.end_change()
	_ctx.select_result(new_ids)
	DebugLog.line("[duplicate] duplicated selection (%d edges, %d faces)" % [
		(blob["edges"] as Array).size(), (blob["faces"] as Array).size()])
	status_message.emit("Duplicated %s" % _counted(blob))


## Puts the open SVG document on the OS clipboard as SVG markup: the other half of Paste SVG, so an SVG asset round-trips
## out to SVG and not only to this app's own JSON.
func copy_as_svg() -> void:
	var doc := _ctx.doc
	if doc == null or not doc.is_svg():
		DebugLog.line("[svg] copy: the open asset is not the SVG kind")
		status_refusal.emit("Copy as SVG: only an SVG asset can be copied as SVG")
		return
	var text := SvgExporter.tree_to_svg(doc.svg, doc.px_per_cell)
	DisplayServer.clipboard_set(text)
	DebugLog.line("[svg] copied %d nodes as SVG (%d chars)" % [doc.svg.size(), text.length()])
	status_message.emit("Copied %d SVG node%s to the clipboard as SVG" % [doc.svg.size(), "" if doc.svg.size() == 1 else "s"])


## "3 shapes" / "2 edges" / "1 shape, 4 edges" -- a ClipboardOps blob in words, for the status line.
static func _counted(blob: Dictionary) -> String:
	var shapes: int = (blob.get("faces", []) as Array).size()
	var edges: int = (blob.get("edges", []) as Array).size()
	var parts: PackedStringArray = []
	if shapes > 0:
		parts.append("%d shape%s" % [shapes, "" if shapes == 1 else "s"])
	if edges > 0 and shapes == 0:
		parts.append("%d edge%s" % [edges, "" if edges == 1 else "s"])
	return ", ".join(parts) if not parts.is_empty() else "selection"


## Every vertex the selection touches: picked vertices, selected edges' ends, selected faces' loops.
func _selected_vertex_set() -> Dictionary:
	var doc := _ctx.doc
	var vset: Dictionary = {}
	for vid in _ctx.selection.of_kind(SelectionModel.Kind.VERTEX):
		vset[vid] = true
	for eid in _ctx.selection.of_kind(SelectionModel.Kind.EDGE):
		var e := doc.edges.get_edge(eid)
		if e != null:
			vset[e.a] = true
			vset[e.b] = true
	for fid in _ctx.selection.of_kind(SelectionModel.Kind.FACE):
		var f := doc.faces.get_face(fid)
		if f != null:
			for ring in f.rings():
				for v in ring:
					vset[int(v)] = true
	return vset
