class_name ShapeRowsController
extends Node
## The Layers panel's SHAPE and LINE rows (.claude/docs/LAYERS_PANEL.md, LINES.md): row click / "Select ..." picks,
## the eye, rename, reorder, move to layer, group, duplicate, delete, Close / Open Path, tint target, side tags,
## Use Parent Name and Copy / Paste Painting. Persisted toggles use `record_change` (they fire mid-press on a row);
## everything else is one begin_change .. end_change with the refusal checked BEFORE it. Plural handlers take
## `Array[int]` -- the panel's singular signals are one-id batches (`connect_layers`).

signal dirtied

var _ctx: ToolContext
var _svc: LayersService
var _layers: LayersPanel
## "Copy Painting" payload `{"fill", "gradient" (cloned or null), "pattern_recipe"}`: session-only, never part of
## the document, cleared on every document switch. Empty = nothing copied yet.
var _painting_clipboard: Dictionary = {}


func attach_ui(ctx: ToolContext, svc: LayersService) -> void:
	_ctx = ctx
	_svc = svc


func connect_layers(layers: LayersPanel) -> void:
	_layers = layers
	layers.shape_select_requested.connect(on_select)
	layers.line_select_requested.connect(on_select)
	layers.shape_select_kind_requested.connect(func(seed_id: int, kind: int) -> void: on_select_kind([seed_id], kind))
	layers.shapes_select_kind_requested.connect(on_select_kind)
	layers.shape_visibility_set.connect(on_shape_visibility)
	layers.shape_visibility_batch_set.connect(on_shape_visibility_batch)
	layers.line_visibility_set.connect(on_line_visibility)
	layers.line_visibility_batch_set.connect(on_line_visibility_batch)
	layers.shape_rename_requested.connect(on_shape_rename)
	layers.line_rename_requested.connect(on_line_rename)
	layers.shape_reorder_requested.connect(on_shape_reorder)
	layers.shape_move_to_layer_requested.connect(on_shape_move_to_layer)
	layers.shapes_move_to_layer_requested.connect(on_shapes_move_to_layer)
	layers.line_move_to_layer_requested.connect(on_line_move_to_layer)
	layers.lines_move_to_layer_requested.connect(on_lines_move_to_layer)
	layers.group_requested.connect(on_group)
	layers.shape_duplicate_requested.connect(func(seed_id: int) -> void: on_duplicate([seed_id]))
	layers.shapes_duplicate_requested.connect(on_duplicate)
	layers.shape_delete_requested.connect(func(seed_id: int) -> void: on_delete([seed_id]))
	layers.shapes_delete_requested.connect(on_delete)
	layers.line_delete_requested.connect(func(line_id: int) -> void: on_lines_delete([line_id]))
	layers.lines_delete_requested.connect(on_lines_delete)
	layers.line_close_requested.connect(on_line_close)
	layers.shape_open_path_requested.connect(on_shape_open_path)
	layers.shape_tint_target_requested.connect(func(seed_id: int, value: bool) -> void: on_tint_target([seed_id], value))
	layers.shapes_tint_target_requested.connect(on_tint_target)
	layers.shape_side_requested.connect(on_side_requested)
	layers.shape_use_parent_name_requested.connect(on_use_parent_name)
	layers.shape_copy_painting_requested.connect(on_copy_painting)
	layers.shape_paste_painting_requested.connect(func(seed_id: int) -> void: on_paste_painting([seed_id]))
	layers.shapes_paste_painting_requested.connect(on_paste_painting)


## A shape / Line row click: joins the row into the panel's own multi-select (`LayerRowsController.on_panel_selection_changed`
## resolves the canvas focus and mirrors the live mode's handles) and marks its layer active. Keeps the live Edit mode;
## Shape mode only when none is live -- the closest to "select this whole standalone object" for a Line too.
func on_select(layer_id: int, _id: int) -> void:
	_ctx.selection.clear()  # drop any stale selection so the panel's own focus scope actually shows
	_svc.set_active(layer_id)
	_svc.ensure_edit_mode(EditTool.Mode.SHAPE)
	_svc.refresh_deferred()


## Right-click "Select Vertices / Edges / Faces / Shape": the union of every shape's part, ONE selection emission,
## and the Edit mode switches to match (a plain click keeps the live mode). `select_kind` is a `SelectionModel.Kind`
## or `LayersPanel.SELECT_ALL` for the whole connected component.
func on_select_kind(seed_ids: Array[int], select_kind: int) -> void:
	var none := PackedInt32Array()
	var cv := PackedInt32Array()
	var ce := PackedInt32Array()
	var cf := PackedInt32Array()
	for seed_id in seed_ids:
		var comp := TopologyQueries.connected_component(_ctx.doc, SelectionModel.Kind.FACE, seed_id)
		cv.append_array(PackedInt32Array(comp["vertices"]))
		ce.append_array(PackedInt32Array(comp["edges"]))
		cf.append_array(PackedInt32Array(comp["faces"]))
	match select_kind:
		SelectionModel.Kind.VERTEX:
			_ctx.selection.select_sets(cv, none, none, none)
			_svc.tools.set_edit_mode(EditTool.Mode.VERTEX)
		SelectionModel.Kind.EDGE:
			_ctx.selection.select_sets(none, ce, none, none)
			_svc.tools.set_edit_mode(EditTool.Mode.EDGE)
		SelectionModel.Kind.FACE:
			_ctx.selection.select_sets(none, none, cf, none)
			_svc.tools.set_edit_mode(EditTool.Mode.FACE)
		_:  # LayersPanel.SELECT_ALL: the whole shape / line, as an on-canvas Shape-mode click
			_ctx.selection.select_sets(cv, ce, cf, none)
			_svc.tools.set_edit_mode(EditTool.Mode.SHAPE)
	_svc.refresh()


## A hidden shape is missing from the baked atlas, so the eye is a real undo step. `ShapeVisibility.set_shape_hidden`
## cascades to the boundary edges; the whole-document snapshot covers that.
func on_shape_visibility(seed_id: int, visible: bool) -> void:
	var f := _ctx.doc.faces.get_face(seed_id)
	if f == null or f.hidden == (not visible):
		return  # a no-op costs no undo step
	_ctx.record_change()
	ShapeVisibility.set_shape_hidden(_ctx.doc, seed_id, not visible)
	_ctx.doc.emit_changed()
	dirtied.emit()


## The eye inside a 2+ multi-select: ONE undo step, and a deferred refresh so every other selected row's eye catches up.
func on_shape_visibility_batch(seed_ids: Array[int], visible: bool) -> void:
	var changed := false
	for seed_id in seed_ids:
		var f := _ctx.doc.faces.get_face(seed_id)
		if f != null and f.hidden != (not visible):
			if not changed:
				_ctx.record_change()
				changed = true
			ShapeVisibility.set_shape_hidden(_ctx.doc, seed_id, not visible)
	if changed:
		_ctx.doc.emit_changed()
		dirtied.emit()
		_svc.refresh_deferred()


func on_line_visibility(line_id: int, visible: bool) -> void:
	var l := _ctx.doc.lines.get_line(line_id)
	if l == null or l.hidden == (not visible):
		return  # a no-op costs no undo step
	_ctx.record_change()
	_ctx.doc.lines.set_hidden(line_id, not visible)
	_ctx.doc.emit_changed()
	dirtied.emit()


func on_line_visibility_batch(line_ids: Array[int], visible: bool) -> void:
	var changed := false
	for line_id in line_ids:
		var l := _ctx.doc.lines.get_line(line_id)
		if l != null and l.hidden != (not visible):
			if not changed:
				_ctx.record_change()
				changed = true
			_ctx.doc.lines.set_hidden(line_id, not visible)
	if changed:
		_ctx.doc.emit_changed()
		dirtied.emit()
		_svc.refresh_deferred()


## The undo snapshot is taken BEFORE the `use_parent_name` clear, so one Ctrl+Z restores both the old name and the flag
## this silently turned off.
func on_shape_rename(seed_id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	var f := _ctx.doc.faces.get_face(seed_id)
	if f == null or (f.name == new_name and not f.use_parent_name):
		return  # a no-op costs no undo step
	new_name = ShapeNaming.dedupe_shape_sibling_name(_ctx.doc, f.layer, seed_id, new_name)
	_ctx.record_change()
	if _ctx.doc.faces.get_use_parent_name(seed_id):
		_ctx.doc.faces.set_use_parent_name(seed_id, false)  # a deliberate manual edit opts back out
	LayerEditOps.set_shape_name(_ctx.doc, seed_id, new_name)
	dirtied.emit()
	_svc.refresh()


func on_line_rename(line_id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	var l := _ctx.doc.lines.get_line(line_id)
	if l == null or l.name == new_name:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_ctx.doc.lines.set_name(line_id, new_name)
	dirtied.emit()
	_svc.refresh()


func on_shape_reorder(layer_id: int, seed_id: int, target_seed_id: int, before: bool) -> void:
	_ctx.begin_change()
	ZOrderOps.reorder_shape(_ctx.doc, layer_id, seed_id, target_seed_id, before)
	_ctx.end_change()
	_svc.refresh()
	_ctx.canvas.queue_redraw()


## A shape row dropped on a layer row: moves the whole shape unit there. A Shape Component / Instance must stay on its
## own layer (its geometry resyncs from the master's layer every tick, COMPONENTS.md).
func on_shape_move_to_layer(seed_id: int, target_layer_id: int) -> void:
	if ShapeComponentOps.is_shape_component(_ctx.doc, seed_id) or ShapeComponentOps.is_shape_instance(_ctx.doc, seed_id):
		_layers.flash_shape_warning(seed_id, "A Shape Component/Instance must stay on its own layer")
		return
	_ctx.begin_change()
	var moved := LayerEditOps.move_shape_to_layer(_ctx.doc, seed_id, target_layer_id)
	_ctx.end_change()
	if moved:
		_svc.refresh()
		_ctx.canvas.queue_redraw()


## "Move to Layer > <layer>" for 1..N shape rows: ONE undo step, "New Layer" included (minted inside it,
## `LayersService.move_target`). The panel already dropped shapes already on the target, so the step is never dead; a
## batch of only components / instances refuses BEFORE any layer exists.
func on_shapes_move_to_layer(seed_ids: Array[int], target_layer_id: int) -> void:
	var movable: Array[int] = []
	for seed_id in seed_ids:
		if ShapeComponentOps.is_shape_component(_ctx.doc, seed_id) or ShapeComponentOps.is_shape_instance(_ctx.doc, seed_id):
			_layers.flash_shape_warning(seed_id, "A Shape Component/Instance must stay on its own layer")
			continue
		movable.append(seed_id)
	if movable.is_empty():
		return
	_ctx.begin_change()
	var target := _svc.move_target(target_layer_id)
	var moved := 0
	for seed_id in movable:
		if LayerEditOps.move_shape_to_layer(_ctx.doc, seed_id, target):
			moved += 1
	_ctx.end_change()
	DebugLog.line("[layers] moved %d shape(s) to L%d" % [moved, target])
	_svc.refresh()
	_ctx.canvas.queue_redraw()


func on_line_move_to_layer(line_id: int, target_layer_id: int) -> void:
	_ctx.begin_change()
	var moved := LayerEditOps.move_line_to_layer(_ctx.doc, line_id, _svc.move_target(target_layer_id))
	_ctx.end_change()
	if moved:
		_svc.refresh()
		_ctx.canvas.queue_redraw()


## The panel already dropped Lines sitting on the target, so the one undo step is never dead.
func on_lines_move_to_layer(line_ids: Array[int], target_layer_id: int) -> void:
	_ctx.begin_change()
	var target := _svc.move_target(target_layer_id)
	var moved := 0
	for line_id in line_ids:
		if LayerEditOps.move_line_to_layer(_ctx.doc, line_id, target):
			moved += 1
	_ctx.end_change()
	DebugLog.line("[layers] moved %d line(s) to L%d" % [moved, target])
	_svc.refresh()
	_ctx.canvas.queue_redraw()


## "Group" over 1..N shape rows: a new sub-layer takes the shapes, one undo step (it is an ordinary layer, so opacity /
## tag / rename / reorder come for free).
func on_group(layer_id: int, member_ids: Array[int]) -> void:
	_ctx.begin_change()
	var sub_id := LayerEditOps.create_group(_ctx.doc, layer_id, member_ids, "")
	_ctx.end_change()
	if sub_id != -1:
		_svc.set_active(sub_id)
		DebugLog.line("[layers] grouped %d shapes into sub-layer #%d" % [member_ids.size(), sub_id])
	_svc.refresh()


## Each row's own shape unit (`TopologyQueries.shape_component`, its Outline included) onto its own layer, whatever the
## canvas selection is; a lone left / right name cue flips the copy and names it with the opposite term (CLAUDE.md,
## "Directional duplicate naming"). ONE undo step, every copy selected.
func on_duplicate(seed_ids: Array[int]) -> void:
	var units: Dictionary[int, Dictionary] = {}
	for seed_id in seed_ids:
		if _ctx.doc.faces.get_face(seed_id) == null:
			continue
		var comp := TopologyQueries.shape_component(_ctx.doc, seed_id)  # every outline of a compound, seed first (mapped_new_seed relies on it)
		var blob := ClipboardOps.copy_component(_ctx.doc, comp)
		if not blob.is_empty():
			units[seed_id] = {"comp": comp, "blob": blob}
	if units.is_empty():
		return
	_ctx.begin_change()
	var pasted: Dictionary = {"vertices": [], "edges": [], "faces": []}
	for seed_id in units:
		var f := _ctx.doc.faces.get_face(seed_id)
		var comp: Dictionary = units[seed_id]["comp"]
		var new_ids := ClipboardOps.paste_selection(_ctx.doc, units[seed_id]["blob"], f.layer)
		var swapped_name := ShapeNaming.opposite_directional_name(f.name)
		if swapped_name != "":
			TransformOps.flip_shape(_ctx.doc, new_ids, TransformOps.FlipDir.HORIZONTAL)
			var new_seed_id := LayerEditOps.mapped_new_seed(seed_id, comp, new_ids)
			if new_seed_id != -1:
				LayerEditOps.set_shape_name(_ctx.doc, new_seed_id, swapped_name)
		for kind: String in pasted:
			(pasted[kind] as Array).append_array(new_ids.get(kind, []))
		DebugLog.line("[layers] duplicated shape seed=%d -> layer %d" % [seed_id, f.layer])
	_ctx.end_change()
	_ctx.select_result(pasted)
	_svc.refresh()


## Deletes each row's own shape unit (`TopologyDelete.delete_shape`, its Outline included) -- NOT the connected component,
## so a touching-but-separate shape is never swept in. A Shape Component with live instances is refused (row flash);
## the rest go as ONE undo step.
func on_delete(seed_ids: Array[int]) -> void:
	var doomed: Array[int] = []
	for seed_id in seed_ids:
		if not ShapeComponentOps.find_shape_instances(_ctx.doc, seed_id).is_empty():
			_layers.flash_shape_warning(seed_id, "Delete or detach its instances first")
			continue
		var comp := TopologyQueries.shape_component(_ctx.doc, seed_id)
		if not ((comp["edges"] as Array).is_empty() and (comp["faces"] as Array).is_empty()):
			doomed.append(seed_id)
	if doomed.is_empty():
		return
	_ctx.begin_change()
	var gone: Array[Dictionary] = []
	for seed_id in doomed:
		if _ctx.doc.faces.has(seed_id):  # not already taken by an earlier unit's cascade
			gone.append(TopologyDelete.delete_shape(_ctx.doc, seed_id))
	_ctx.end_change()
	for result in gone:
		for fid in (result["faces"] as Array):
			_ctx.selection.remove(SelectionModel.Kind.FACE, int(fid))
		for eid in (result["edges"] as Array):
			_ctx.selection.remove(SelectionModel.Kind.EDGE, int(eid))
		for vid in (result["vertices"] as Array):
			if not _ctx.doc.vertices.has(int(vid)):
				_ctx.selection.remove(SelectionModel.Kind.VERTEX, int(vid))
	_svc.refresh()
	for seed_id in doomed:
		DebugLog.line("[layers] deleted shape seed=%d" % seed_id)


func on_lines_delete(line_ids: Array[int]) -> void:
	var doomed: Array[Dictionary] = []
	for line_id in line_ids:
		var l := _ctx.doc.lines.get_line(line_id)
		if l != null:
			doomed.append({"id": line_id, "chain": l.chain.duplicate(), "edges": TopologyQueries.line_edge_ids(_ctx.doc, line_id)})
	if doomed.is_empty():
		return
	_ctx.begin_change()
	for d in doomed:
		TopologyDelete.delete_line(_ctx.doc, int(d["id"]))
	_ctx.end_change()
	for d in doomed:
		_ctx.selection.remove(SelectionModel.Kind.LINE, int(d["id"]))
		for eid in (d["edges"] as Array):
			_ctx.selection.remove(SelectionModel.Kind.EDGE, int(eid))
		for vid in (d["chain"] as PackedInt32Array):
			if not _ctx.doc.vertices.has(int(vid)):
				_ctx.selection.remove(SelectionModel.Kind.VERTEX, int(vid))
		DebugLog.line("[layers] deleted line=%d" % int(d["id"]))
	_svc.refresh()


## Close Path (LINES.md): selects the resulting face. `close_line_candidate` also gates the menu item; re-checked here
## because a menu can go stale between opening and clicking (an undo in between).
func on_line_close(line_id: int) -> void:
	var l := _ctx.doc.lines.get_line(line_id)
	if l == null or not TopologyOps.close_line_candidate(_ctx.doc, line_id):
		return
	var layer_id := l.layer
	_ctx.begin_change()
	var fid := TopologyOps.close_line(_ctx.doc, line_id)
	_ctx.end_change()
	if fid != -1:
		_svc.pick_row_whole(layer_id, {"seed_id": fid}, true)
	_ctx.canvas.queue_redraw()
	DebugLog.line("[line] closed line=%d -> face=%d" % [line_id, fid])


## Open Path, the Close Path inverse: selects the resulting Line. `edge_id` is the panel's resolved candidate
## (`LayersPanel._shape_menu.open_path_edge_id`), re-checked here for the same staleness.
func on_shape_open_path(seed_id: int, edge_id: int) -> void:
	if not TopologyOps.open_face_candidate(_ctx.doc, seed_id, edge_id):
		return
	var layer_id := _ctx.doc.faces.get_face(seed_id).layer
	_ctx.begin_change()
	var lid := TopologyOps.open_face(_ctx.doc, seed_id, edge_id)
	_ctx.end_change()
	if lid != -1:
		_svc.pick_row_whole(layer_id, {"line_id": lid}, true)
	_ctx.canvas.queue_redraw()
	DebugLog.line("[line] opened face=%d -> line=%d" % [seed_id, lid])


## "Mark as Tint Target": inert metadata (no canvas effect, no `emit_changed`) read by the colour-variant bake
## (CREATURE_COLOR_VARIANTS.md) -- but persisted, so still an undo step.
func on_tint_target(seed_ids: Array[int], value: bool) -> void:
	var changing: Array[int] = []
	for seed_id in seed_ids:
		var f := _ctx.doc.faces.get_face(seed_id)
		if f != null and f.tint_target != value:
			changing.append(seed_id)
	if changing.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for seed_id in changing:
		_ctx.doc.faces.set_tint_target(seed_id, value)
		DebugLog.line("[layers] tint_target seed=%d -> %s" % [seed_id, value])
	dirtied.emit()
	_svc.refresh()


## Shape side-tag menu (FaceData.side / side_v / side_r), `axis` "h" / "v" / "r". Refused (the row flashes) when the shape
## uses the parent-name pattern (own flag or its layer's `force_children_names`) and the new tags would collide with a
## sibling's auto-name (`ShapeNaming.parent_name_conflict`).
func on_side_requested(seed_id: int, axis: String, side: String) -> void:
	var f := _ctx.doc.faces.get_face(seed_id)
	if f == null:
		return
	var side_h := f.side
	var side_v := f.side_v
	var side_r := f.side_r
	match axis:
		"h": side_h = side
		"v": side_v = side
		"r": side_r = side
	var layer := _ctx.doc.layers.get_layer(f.layer)
	var will_use_pattern := f.use_parent_name or (layer != null and layer.force_children_names)
	if will_use_pattern and ShapeNaming.parent_name_conflict(_ctx.doc, f.layer, seed_id, side_h, side_v, side_r) != -1:
		DebugLog.line("[layers] side seed=%d axis=%s -> '%s' REJECTED -- would collide with a sibling's auto-name" % [seed_id, axis, side])
		_layers.flash_shape_warning(seed_id, "Would match another shape's auto-name here")
		return
	var current := ""
	match axis:
		"h": current = f.side
		"v": current = f.side_v
		"r": current = f.side_r
	if current == side:
		return  # a no-op costs no undo step
	_ctx.record_change()  # after the reject above: a refused edit pushes nothing
	match axis:
		"h": _ctx.doc.faces.set_side(seed_id, side)
		"v": _ctx.doc.faces.set_side_v(seed_id, side)
		"r": _ctx.doc.faces.set_side_r(seed_id, side)
	dirtied.emit()
	_svc.refresh()
	DebugLog.line("[layers] side seed=%d axis=%s -> '%s'" % [seed_id, axis, side])


## "Use Parent Name" (FaceData.use_parent_name). Refused (the row flashes) when turning it on would collide with a sibling.
func on_use_parent_name(seed_id: int, value: bool) -> void:
	var f := _ctx.doc.faces.get_face(seed_id)
	if f == null:
		return
	if value and ShapeNaming.parent_name_conflict(_ctx.doc, f.layer, seed_id, f.side, f.side_v, f.side_r) != -1:
		DebugLog.line("[layers] use_parent_name seed=%d REJECTED -- would collide with a sibling" % seed_id)
		_layers.flash_shape_warning(seed_id, "Would match another shape's auto-name here")
		return
	if f.use_parent_name == value:
		return  # a no-op costs no undo step
	_ctx.record_change()  # after the reject above: a refused edit pushes nothing
	_ctx.doc.faces.set_use_parent_name(seed_id, value)
	dirtied.emit()
	_svc.refresh()


## Not a mutation: stashes the face's painting and tells the panel to enable "Paste Painting".
func on_copy_painting(seed_id: int) -> void:
	var f := _ctx.doc.faces.get_face(seed_id)
	if f == null:
		return
	_painting_clipboard = {
		"fill": f.fill,
		"gradient": f.gradient.clone() if f.gradient != null else null,
		"pattern_recipe": f.pattern_recipe,
	}
	_layers.has_painting_clipboard = true
	DebugLog.line("[layers] copied painting from seed=%d" % seed_id)


## A real visual mutation (unlike side / tint): one undo step through begin_change / end_change.
func on_paste_painting(seed_ids: Array[int]) -> void:
	var targets: Array[int] = []
	for seed_id in seed_ids:
		if _ctx.doc.faces.has(seed_id):
			targets.append(seed_id)
	if _painting_clipboard.is_empty() or targets.is_empty():
		return
	_ctx.begin_change()
	var g: FaceGradient = _painting_clipboard["gradient"]
	for seed_id in targets:
		if g != null:
			_ctx.doc.faces.set_gradient(seed_id, g.clone())
		else:
			_ctx.doc.faces.set_fill(seed_id, _painting_clipboard["fill"])
		_ctx.doc.faces.set_pattern(seed_id, _painting_clipboard["pattern_recipe"])
		DebugLog.line("[layers] pasted painting onto seed=%d" % seed_id)
	_ctx.end_change()
	_svc.refresh()


## Document switch: the clipboard is session-only.
func clear_painting_clipboard() -> void:
	_painting_clipboard = {}
	_layers.has_painting_clipboard = false
