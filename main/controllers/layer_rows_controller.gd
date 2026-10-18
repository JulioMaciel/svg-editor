class_name LayerRowsController
extends Node
## The Layers panel's LAYER rows and panel-wide interaction (.claude/docs/LAYERS_PANEL.md): add / reparent / delete /
## reorder / rename / duplicate / merge, the eye, lock and solo toggles, opacity and preview-alpha popups, side tag,
## hover previews and the panel's own multi-select mirror. Persisted toggles use `record_change` (they fire mid-press
## on a row, so a synchronous refresh would free the pressed row); everything else is one begin_change .. end_change
## with the refusal checked BEFORE it. Shape rows live in `ShapeRowsController`, instances in `ComponentsController`.

signal dirtied

var _ctx: ToolContext
var _svc: LayersService
var _layers: LayersPanel
var _color_popup: ColorEditPopup
var _opacity_popup: LayerOpacityPopup
var _preview_alpha_popup: PreviewAlphaPopup
var _component_delete_dialog: ComponentDeleteDialog
## The layers the open opacity popup edits (the right-clicked one first; empty = disarmed) and each one's opacity
## when it opened -- the rewind point of `on_opacity_committed`.
var _editing_opacity_layer_ids: Array[int] = []
var _opacity_origs: Dictionary[int, float] = {}
var _editing_layer_tag_ids: Array[int] = []  ## empty: no popup-driven layer colour-tag edit in progress
var _preview_alpha_target_kind := ""  ## "layer" or "shape": which _layers / canvas setter pair to call
var _preview_alpha_target_ids: Array[int] = []  ## the right-clicked row first, then its multi-select
var _pending_delete_layer_ids: Array[int] = []  ## empty: no ComponentDeleteDialog-gated layer delete in progress
var _pending_delete_masters: Array[int] = []


func attach_ui(ctx: ToolContext, svc: LayersService) -> void:
	_ctx = ctx
	_svc = svc
	_color_popup = ColorEditPopup.new()
	add_child(_color_popup)
	_color_popup.color_committed.connect(on_tag_committed)  # a tag has no live canvas effect, so no preview handler
	_color_popup.edit_cancelled.connect(on_tag_cancelled)
	_opacity_popup = LayerOpacityPopup.new()
	add_child(_opacity_popup)
	_opacity_popup.opacity_previewed.connect(on_opacity_previewed)
	_opacity_popup.opacity_committed.connect(on_opacity_committed)
	_opacity_popup.opacity_cancelled.connect(on_opacity_cancelled)
	_preview_alpha_popup = PreviewAlphaPopup.new()
	add_child(_preview_alpha_popup)
	_preview_alpha_popup.alpha_changed.connect(on_preview_alpha_changed)
	_component_delete_dialog = ComponentDeleteDialog.new()
	add_child(_component_delete_dialog)
	_component_delete_dialog.cascade_delete_confirmed.connect(on_component_delete_cascade)
	_component_delete_dialog.detach_confirmed.connect(on_component_delete_detach)
	_component_delete_dialog.cancelled.connect(on_component_delete_cancelled)


## The panel's layer-row and panel-wide signals (the singular ones feed the multi-select handlers a one-id batch).
func connect_layers(layers: LayersPanel, canvas: CanvasView) -> void:
	_layers = layers
	layers.add_requested.connect(on_add)
	layers.add_sub_layer_requested.connect(on_add_sub)
	layers.layer_move_to_parent_requested.connect(func(id: int, parent_id: int) -> void: on_move_to_parent([id], parent_id))
	layers.layers_move_to_parent_requested.connect(on_move_to_parent)
	layers.delete_requested.connect(func(id: int) -> void: on_delete([id]))
	layers.layers_delete_requested.connect(on_delete)
	layers.select_requested.connect(on_select)
	layers.visibility_set.connect(on_visibility)
	layers.visibility_batch_set.connect(on_visibility_batch)
	layers.visibility_solo_requested.connect(on_visibility_solo)
	layers.lock_set.connect(on_lock)
	layers.rename_requested.connect(on_rename)
	layers.reorder_requested.connect(on_reorder)
	layers.layer_z_requested.connect(on_stack_z)
	layers.select_all_requested.connect(func(id: int) -> void: on_select_all([id]))
	layers.layers_select_all_requested.connect(on_select_all)
	layers.duplicate_requested.connect(func(id: int) -> void: on_duplicate([id]))
	layers.layers_duplicate_requested.connect(on_duplicate)
	layers.merge_down_requested.connect(on_merge_down)
	layers.move_selection_requested.connect(on_move_selection)
	layers.opacity_requested.connect(func(id: int, at: Vector2) -> void: on_opacity_requested([id], at))
	layers.layers_opacity_requested.connect(on_opacity_requested)
	layers.color_tag_requested.connect(func(id: int, at: Vector2) -> void: on_color_tag_requested([id], at))
	layers.layers_color_tag_requested.connect(on_color_tag_requested)
	layers.color_tag_cleared.connect(func(id: int) -> void: on_color_tag_cleared([id]))
	layers.layers_color_tag_cleared.connect(on_color_tag_cleared)
	layers.layer_preview_alpha_requested.connect(on_layer_preview_alpha_requested)
	layers.shape_preview_alpha_requested.connect(on_shape_preview_alpha_requested)
	layers.side_requested.connect(on_side_requested)
	layers.force_children_names_requested.connect(on_force_children_names_requested)
	layers.panel_selection_changed.connect(on_panel_selection_changed)
	layers.shape_hover_requested.connect(on_shape_hover)
	layers.shape_hover_cleared.connect(on_shape_hover_cleared)
	layers.layer_hover_requested.connect(on_layer_hover)
	canvas.hover_changed.connect(on_canvas_hover_changed)


func on_add() -> void:
	_ctx.begin_change()
	var id := _ctx.doc.layers.add()
	_ctx.end_change()
	_svc.set_active(id)
	_svc.refresh()


## The panel never offers this on a sub-layer row; `add_sub_layer`'s -1 (one level only) is defense in depth.
func on_add_sub(parent_id: int) -> void:
	_ctx.begin_change()
	var id := _ctx.doc.layers.add_sub_layer(parent_id)
	_ctx.end_change()
	if id != -1:
		_svc.set_active(id)
	_svc.refresh()


## Every layer of `ids` under `new_parent_id` (-1 = to root), one undo step. Refused per layer by
## `LayerStore.can_set_parent` (the rule the menu enabled the entry by) BEFORE the step opens.
func on_move_to_parent(ids: Array[int], new_parent_id: int) -> void:
	var movable: Array[int] = []
	for id in ids:
		if _ctx.doc.layers.can_set_parent(id, new_parent_id):
			movable.append(id)
	if movable.is_empty():
		return
	_ctx.begin_change()
	var moved := 0
	for id in movable:
		if LayerEditOps.move_layer_to_parent(_ctx.doc, id, new_parent_id):
			moved += 1
	_ctx.end_change()
	_svc.refresh()
	_ctx.canvas.queue_redraw()
	DebugLog.line("[layers] moved %d layer(s) %s" % [moved, "to root" if new_parent_id == -1 else "into L%d" % new_parent_id])


## A delete cascades into each layer's sub-layers, so the "keep at least one layer" guard counts those too. A
## Component master with live instances would be orphaned: ComponentDeleteDialog asks (cascade / detach / cancel)
## before anything happens, and the choice resumes through `delete_layers`.
func on_delete(ids: Array[int]) -> void:
	var doc := _ctx.doc
	var remove_count := 0
	var masters: Array[int] = []
	for id in ids:
		if not doc.layers.has(id):
			return
		remove_count += 1 + doc.layers.children_of(id).size()
		for m in ComponentOps.masters_removed_by_layer_delete(doc, id):
			if not masters.has(m):
				masters.append(m)
	if ids.is_empty() or doc.layers.count() <= remove_count:
		return
	if not masters.is_empty():
		_pending_delete_layer_ids = ids
		_pending_delete_masters = masters
		_component_delete_dialog.open(masters.size(), ComponentOps.instances_of_any(doc, masters).size())
		return
	_ctx.begin_change()
	delete_layers(ids)
	_ctx.end_change()
	after_layers_deleted(ids)


## Deletes the `ids` still present -- one removed by an earlier cascade (an instance, a sub-layer) is skipped.
func delete_layers(ids: Array[int]) -> void:
	for id in ids:
		if _ctx.doc.layers.has(id):
			TopologyDelete.delete_layer(_ctx.doc, id)


func after_layers_deleted(ids: Array[int]) -> void:
	if not _ctx.doc.layers.has(_ctx.active_layer):
		_svc.set_active(_svc.top_layer())
	_svc.refresh()
	if ids.size() > 1:
		DebugLog.line("[layers] deleted %d layers" % ids.size())


## "Delete Instances Too": the pending delete, preceded by deleting every instance of every master it removes.
func on_component_delete_cascade() -> void:
	var ids := _pending_delete_layer_ids
	var masters := _pending_delete_masters
	_clear_pending_delete()
	if ids.is_empty():
		return
	_ctx.begin_change()
	for m in masters:
		for inst in ComponentOps.find_instances(_ctx.doc, m):
			TopologyDelete.delete_layer(_ctx.doc, inst)
	delete_layers(ids)
	_ctx.end_change()
	after_layers_deleted(ids)
	DebugLog.line("[components] cascade-deleted l%s and their instances" % str(ids))


## "Detach Instances": the pending delete, preceded by freezing every instance of every master into a plain layer.
func on_component_delete_detach() -> void:
	var ids := _pending_delete_layer_ids
	var masters := _pending_delete_masters
	_clear_pending_delete()
	if ids.is_empty():
		return
	_ctx.begin_change()
	for m in masters:
		for inst in ComponentOps.find_instances(_ctx.doc, m):
			ComponentOps.detach_instance(_ctx.doc, inst)
	delete_layers(ids)
	_ctx.end_change()
	after_layers_deleted(ids)
	DebugLog.line("[components] deleted l%s, detached their instances" % str(ids))


func on_component_delete_cancelled() -> void:
	_clear_pending_delete()


func _clear_pending_delete() -> void:
	_pending_delete_layer_ids = []
	_pending_delete_masters = []


## Marks the layer active and keeps the live Edit mode (Layer mode only when none is live); the panel's own
## `panel_selection_changed`, emitted right after, selects that mode's handles (`on_panel_selection_changed`).
func on_select(id: int) -> void:
	_ctx.selection.clear()  # drop any stale selection so the panel's own focus scope actually shows
	_svc.set_active(id)
	_svc.ensure_edit_mode(EditTool.Mode.LAYER)
	_svc.refresh_deferred()


## A hidden layer is missing from the baked atlas, so the eye is a real undo step. Compares the layer's OWN flag, not
## the parent-cascading `is_visible()`.
func on_visibility(id: int, vis: bool) -> void:
	var l := _ctx.doc.layers.get_layer(id)
	if l == null or l.visible == vis:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_ctx.doc.layers.set_visible(id, vis)
	_ctx.doc.emit_changed()
	dirtied.emit()


## The eye of a row inside a 2+ multi-select: `vis` onto every layer of `ids`, ONE undo step. Refreshes (deferred, past
## the held button) -- every other selected row's eye has to catch up too.
func on_visibility_batch(ids: Array[int], vis: bool) -> void:
	var changed := false
	for id in ids:
		var l := _ctx.doc.layers.get_layer(id)
		if l != null and l.visible != vis:
			if not changed:
				_ctx.record_change()
				changed = true
			_ctx.doc.layers.set_visible(id, vis)
	if changed:
		_ctx.doc.emit_changed()
		dirtied.emit()
		_svc.refresh_deferred()


## Ctrl+click on an eye (`VisibilitySolo`, LAYERS_PANEL.md): the rows named stay visible, everything else hides. One undo
## step, none when nothing changes; every row's eye catches up, so the refresh is deferred.
func on_visibility_solo(layer_ids: Array[int], seed_ids: Array[int], line_ids: Array[int]) -> void:
	var plan := VisibilitySolo.plan(_ctx.doc, {"layers": layer_ids, "shapes": seed_ids, "lines": line_ids})
	if VisibilitySolo.is_empty(plan):
		return
	_ctx.record_change()
	VisibilitySolo.apply(_ctx.doc, plan)
	_ctx.doc.emit_changed()
	dirtied.emit()
	_svc.refresh_deferred()
	var hid_layers: Array[int] = plan["layers_hide"]
	var hid_shapes: Array[int] = plan["shapes_hide"]
	var hid_lines: Array[int] = plan["lines_hide"]
	var shown_layers: Array[int] = plan["layers_show"]
	var shown_shapes: Array[int] = plan["shapes_show"]
	var shown_lines: Array[int] = plan["lines_show"]
	DebugLog.line("[hide] solo keep=%d hid layers=%d shapes=%d lines=%d shown=%d" % [
		layer_ids.size() + seed_ids.size() + line_ids.size(), hid_layers.size(), hid_shapes.size(),
		hid_lines.size(), shown_layers.size() + shown_shapes.size() + shown_lines.size()])
	DebugLog.verbose_line("[hide] keep=%s hid=%s shown=%s" % [_solo_ids(layer_ids, seed_ids, line_ids),
		_solo_ids(hid_layers, hid_shapes, hid_lines), _solo_ids(shown_layers, shown_shapes, shown_lines)])


## `L1,L3 f4..9 ln2` -- the three id kinds of a solo in DebugLog's notation, `-` when there are none.
func _solo_ids(layers: Array[int], shapes: Array[int], lines: Array[int]) -> String:
	var parts := PackedStringArray()
	if not layers.is_empty():
		parts.append(DebugLog.ids("L", layers))
	if not shapes.is_empty():
		parts.append(DebugLog.ids("f", shapes))
	if not lines.is_empty():
		parts.append(DebugLog.ids("ln", lines))
	return " ".join(parts) if not parts.is_empty() else "-"


## Lock is persisted document state, so it is an undo step too (UNDO.md).
func on_lock(id: int, locked: bool) -> void:
	var l := _ctx.doc.layers.get_layer(id)
	if l == null or l.locked == locked:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_ctx.doc.layers.set_locked(id, locked)
	_ctx.doc.emit_changed()
	dirtied.emit()


func on_reorder(id: int, to_index: int) -> void:
	_ctx.begin_change()
	_ctx.doc.layers.reorder(id, to_index)
	_ctx.end_change()
	_svc.refresh()


## A sub-layer's "Z-index" pick: it moves to that place in the whole layer stack (it may leave its parent's region).
## Refused by the move's own rule BEFORE `begin_change`.
func on_stack_z(id: int, z: int) -> void:
	if not _ctx.doc.layers.can_set_stack_z(id, z):
		return
	_ctx.begin_change()
	_ctx.doc.layers.set_stack_z(id, z)
	_ctx.end_change()
	_svc.refresh()
	DebugLog.line("[layers] z L%d -> %d/%d" % [id, z, _ctx.doc.layers.count()])


func on_rename(id: int, new_name: String) -> void:
	if new_name.strip_edges().is_empty():
		return
	var l := _ctx.doc.layers.get_layer(id)
	if l == null:
		return
	new_name = ShapeNaming.dedupe_layer_sibling_name(_ctx.doc, l.parent_id, id, new_name, l.side, l.side_v, l.side_r)
	if l.name == new_name:
		return  # a no-op costs no undo step
	_ctx.record_change()
	_ctx.doc.layers.rename(id, new_name)
	dirtied.emit()
	_svc.refresh()


func on_select_all(ids: Array[int]) -> void:
	var vs := PackedInt32Array()
	var es := PackedInt32Array()
	var fs := PackedInt32Array()
	for id in ids:
		var comp := TopologyQueries.layer_component(_ctx.doc, id)
		vs.append_array(PackedInt32Array(comp["vertices"]))
		es.append_array(PackedInt32Array(comp["edges"]))
		fs.append_array(PackedInt32Array(comp["faces"]))
	_ctx.selection.select_sets(vs, es, fs, PackedInt32Array())  # ONE emission: a per-id loop over ~7k ids overflowed the message queue
	_svc.tools.set_edit_mode(EditTool.Mode.LAYER)


## Each layer duplicated as a lone Duplicate would (directional naming and flip included), one undo step; the last
## copy becomes the active layer.
func on_duplicate(ids: Array[int]) -> void:
	_ctx.begin_change()
	var last := -1
	for id in ids:
		var new_id := LayerEditOps.duplicate_layer(_ctx.doc, id)
		if new_id != -1:
			last = new_id
	_ctx.end_change()
	if last != -1:
		_svc.set_active(last)
	_svc.refresh()
	if ids.size() > 1:
		DebugLog.line("[layers] duplicated %d layers" % ids.size())


func on_merge_down(id: int) -> void:
	if _ctx.doc.layers.index_of(id) <= 0:
		return  # bottom-most (or unknown): nothing below to merge into
	_ctx.begin_change()
	LayerEditOps.merge_layer_down(_ctx.doc, id)
	_ctx.end_change()
	if not _ctx.doc.layers.has(_ctx.active_layer):
		_svc.set_active(_svc.top_layer())
	_svc.refresh()


func on_move_selection(id: int) -> void:
	if _ctx.selection.is_empty():
		DebugLog.line("[layers] move selection to L%d: nothing selected" % id)
		return
	_ctx.begin_change()
	LayerEditOps.move_selection_to_layer(_ctx.doc, _ctx.selection, id)
	_ctx.end_change()
	_svc.refresh()


## The popup opens on `ids[0]`'s (the right-clicked row's) value and previews / commits the SAME opacity onto every
## layer -- one undo step for the session.
func on_opacity_requested(ids: Array[int], at: Vector2) -> void:
	_editing_opacity_layer_ids = ids
	_opacity_origs.clear()
	for id in ids:
		_opacity_origs[id] = _ctx.doc.layers.get_opacity(id)
	_opacity_popup.edit(_opacity_origs[ids[0]], at)


func _restore_opacity_origs() -> void:
	for id in _editing_opacity_layer_ids:
		if _ctx.doc.layers.has(id):
			_ctx.doc.layers.set_opacity(id, _opacity_origs[id])


func on_opacity_previewed(v: float) -> void:
	for id in _editing_opacity_layer_ids:
		_ctx.doc.layers.set_opacity(id, v)
	_ctx.doc.emit_changed()


## One undo step for the whole popup session: the rewind idiom of `RecolorSession.commit` (wind back to the opening
## values, push, apply the final once). The empty-ids guard is load-bearing -- the popup emits this on any PENDING
## hide, and `cancel_live_popups` disarms it by clearing the ids first.
func on_opacity_committed(v: float) -> void:
	if _editing_opacity_layer_ids.is_empty():
		return
	_restore_opacity_origs()
	var ids := _editing_opacity_layer_ids
	_editing_opacity_layer_ids = []
	var changing: Array[int] = []
	for id in ids:
		if _ctx.doc.layers.has(id) and not is_equal_approx(v, _opacity_origs[id]):
			changing.append(id)
	if changing.is_empty():
		_ctx.doc.emit_changed()
		return  # a no-op costs no undo step
	_ctx.record_change()
	for id in changing:
		_ctx.doc.layers.set_opacity(id, v)
	_ctx.doc.emit_changed()
	dirtied.emit()
	if ids.size() > 1:
		DebugLog.line("[layers] opacity x%d -> %.2f" % [changing.size(), v])


func on_opacity_cancelled() -> void:
	if _editing_opacity_layer_ids.is_empty():
		return
	_restore_opacity_origs()
	_ctx.doc.emit_changed()
	_editing_opacity_layer_ids = []


## Undo / redo / document switch: puts the opening opacities back and closes both popups, each DISARMED first (clearing the
## ids) -- a popup emits its commit on any PENDING hide, and the commit handlers early-return on no ids.
func cancel_live_popups() -> void:
	if not _editing_opacity_layer_ids.is_empty():
		_restore_opacity_origs()
		_editing_opacity_layer_ids = []
		_opacity_popup.hide()
	if not _editing_layer_tag_ids.is_empty():
		_editing_layer_tag_ids = []
		_color_popup.hide()


## An app-only viewing aid (right-click an eye), distinct from the persisted opacity above. The popup is seeded from
## the right-clicked row (`ids[0]`); every slider tick applies to all of `ids`.
func on_layer_preview_alpha_requested(ids: Array[int], at: Vector2) -> void:
	_preview_alpha_target_kind = "layer"
	_preview_alpha_target_ids = ids
	_preview_alpha_popup.edit(_ctx.canvas.get_layer_preview_alpha(ids[0]), at)


func on_shape_preview_alpha_requested(seed_ids: Array[int], at: Vector2) -> void:
	_preview_alpha_target_kind = "shape"
	_preview_alpha_target_ids = seed_ids
	_preview_alpha_popup.edit(_ctx.canvas.get_face_preview_alpha(seed_ids[0]), at)


## Every tick is final and never touches the document: no undo, no dirty flag.
func on_preview_alpha_changed(v: float) -> void:
	for id in _preview_alpha_target_ids:
		if _preview_alpha_target_kind == "layer":
			_layers.set_layer_preview_alpha(id, v)
			_ctx.canvas.set_layer_preview_alpha(id, v)
		else:
			_set_shape_preview_alpha(id, v)


func _set_shape_preview_alpha(seed_id: int, v: float) -> void:
	_layers.set_shape_preview_alpha(seed_id, v)
	_ctx.canvas.set_face_preview_alpha(seed_id, v)
	if not CompoundOps.is_part_face(_ctx.doc, seed_id):  # a compound's row dims every part (COMPOUND_SHAPES.md); a part has no row
		for pid in CompoundOps.find_parts(_ctx.doc, seed_id):
			_ctx.canvas.set_face_preview_alpha(pid, v)


## Layer side-tag menu (LayerData.side / side_v / side_r); `axis` is "h" / "v" / "r".
func on_side_requested(id: int, axis: String, side: String) -> void:
	var current := ""
	match axis:
		"h": current = _ctx.doc.layers.get_side(id)
		"v": current = _ctx.doc.layers.get_side_v(id)
		"r": current = _ctx.doc.layers.get_side_r(id)
	if current == side:
		return  # a no-op costs no undo step
	_ctx.record_change()
	match axis:
		"h": _ctx.doc.layers.set_side(id, side)
		"v": _ctx.doc.layers.set_side_v(id, side)
		"r": _ctx.doc.layers.set_side_r(id, side)
	dirtied.emit()
	_svc.refresh()
	DebugLog.line("[layers] side l%d axis=%s -> '%s'" % [id, axis, side])


## "Auto-name Children". Refused (the row flashes) when 2+ of the layer's tagged shapes share the same tags -- they
## would compose to one name the moment all start using the pattern.
func on_force_children_names_requested(id: int, value: bool) -> void:
	if value and ShapeNaming.layer_force_children_names_conflicts(_ctx.doc, id):
		DebugLog.line("[layers] force_children_names l%d REJECTED -- sibling shapes share the same tags" % id)
		_layers.flash_layer_warning(id, "Two or more shapes here already share the same tags")
		return
	if _ctx.doc.layers.get_force_children_names(id) == value:
		return  # a no-op costs no undo step
	_ctx.record_change()  # after the reject above: a refused edit pushes nothing
	_ctx.doc.layers.set_force_children_names(id, value)
	dirtied.emit()
	_svc.refresh()


## The panel's own multi-select (layers / shapes / groups / Lines) changed: `PanelSelection.resolve` turns the rows into
## the canvas edit focus (empty = no restriction) and the live Edit mode's own handles, mirrored into the REAL selection.
## It does not pick the Edit mode -- the row-click handler that fired first does. No explicit panel refresh: the
## selection's `changed` already queues one (a synchronous one would free the pressed row).
func on_panel_selection_changed(shapes: Array) -> void:
	var r := PanelSelection.resolve(_ctx.doc, shapes, _svc.panel_mirror_mode())
	var focus: Array[int] = r["focus"]
	_ctx.canvas.scope.set_edit_focus(focus)
	_ctx.selection.select_sets(r["vertices"], r["edges"], r["faces"], r["lines"])


## Hovering a shape row previews the shape's connected geometry on the canvas without touching the selection.
func on_shape_hover(seed_id: int) -> void:
	_ctx.canvas.highlights.set_hover_preview(TopologyQueries.connected_component(_ctx.doc, SelectionModel.Kind.FACE, seed_id))


func on_shape_hover_cleared() -> void:
	_ctx.canvas.highlights.clear_hover_preview()


## Hovering a layer row previews every direct child shape at once, unioned into one hover-preview set.
func on_layer_hover(layer_id: int) -> void:
	var verts: Dictionary = {}
	var edges: Dictionary = {}
	var faces: Dictionary = {}
	var parts := CompoundOps.parts_by_primary(_ctx.doc)
	for shape in TopologyQueries.layer_shapes(_ctx.doc, layer_id):
		if faces.has(shape["seed_id"]):
			continue  # already flooded as part of an earlier shape's component
		var comp := TopologyQueries.connected_component_using(_ctx.doc, SelectionModel.Kind.FACE, shape["seed_id"], parts)
		for v in comp["vertices"]:
			verts[v] = true
		for e in comp["edges"]:
			edges[e] = true
		for f in comp["faces"]:
			faces[f] = true
	_ctx.canvas.highlights.set_hover_preview({"vertices": verts.keys(), "edges": edges.keys(), "faces": faces.keys()})


## The reverse of the row -> canvas preview: the element under the cursor lights its row / tile (a face's shape unit =
## `compound_primary`, or a Line). Draw-only on both sides, so the two can never feed each other.
func on_canvas_hover_changed(kind: int, id: int) -> void:
	var doc := _ctx.doc
	if doc != null and not doc.is_svg():
		if kind == SelectionModel.Kind.FACE and doc.faces.get_face(id) != null:
			_layers.set_canvas_hover("shape", CompoundOps.compound_primary(doc, id))
			return
		if kind == SelectionModel.Kind.LINE and doc.lines.get_line(id) != null:
			_layers.set_canvas_hover("line", id)
			return
	_layers.set_canvas_hover("", -1)


## The popup opens on `ids[0]`'s (the right-clicked row's) tag; the commit tags every one of `ids`.
func on_color_tag_requested(ids: Array[int], at: Vector2) -> void:
	var current := _ctx.doc.layers.get_color_tag(ids[0])
	_editing_layer_tag_ids = ids
	_color_popup.edit(current if current.a > 0.0 else Color.WHITE, at)


func on_color_tag_cleared(ids: Array[int]) -> void:
	var tagged: Array[int] = []
	for id in ids:
		if _ctx.doc.layers.has(id) and _ctx.doc.layers.has_color_tag(id):
			tagged.append(id)
	if tagged.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for id in tagged:
		_ctx.doc.layers.set_color_tag(id, Color(0, 0, 0, 0))
	dirtied.emit()
	_svc.refresh()
	if ids.size() > 1:
		DebugLog.line("[layers] clear tag x%d" % tagged.size())


## One undo step per popup session, no rewind needed (nothing was previewed). Empty ids = disarmed by `cancel_live_popups`.
func on_tag_committed(c: Color) -> void:
	var ids := _editing_layer_tag_ids
	_editing_layer_tag_ids = []
	var tag := Color(c.r, c.g, c.b, 1.0)
	var changing: Array[int] = []
	for id in ids:
		if _ctx.doc.layers.has(id) and _ctx.doc.layers.get_color_tag(id) != tag:
			changing.append(id)
	if changing.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for id in changing:
		_ctx.doc.layers.set_color_tag(id, tag)
	dirtied.emit()
	_svc.refresh()
	if ids.size() > 1:
		DebugLog.line("[layers] color tag x%d -> #%s" % [changing.size(), tag.to_html(false)])


func on_tag_cancelled() -> void:
	_editing_layer_tag_ids = []
