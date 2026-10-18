class_name LayerOutlineFace
extends RefCounted
## The Layer face of the Outline page (.claude/docs/LAYER_OUTLINES.md "The settings panel", OUTLINE.md): the draft
## recipe of the active layer's generated outline -- or of a frozen SELECTION (Wrap = Selection) -- its canvas
## ghost, and Add / Update / Apply / Recolor / Remove. The panel edits a DRAFT held by `OutlineSession`; nothing
## touches the document until the main button. One pure `LayerOutline.plan` drives ghost AND commit. Owned by
## `OutlineController`, which decides which face shows.

var panel: LayerOutlinePanel
var session := OutlineSession.new()
var style_clip: OutlineRecipe = null  ## the session-only "Copy Outline Style" clipboard
var _selection_recipe: OutlineRecipe = null  ## the sticky recipe of the selection silhouette (never stored on a layer)
var _page: OutlineController
var _ctx: ToolContext
var _color_popup: ColorEditPopup  ## edits one ring's colour of the DRAFT
var _color_ring := -1  ## -1 = disarmed; cleared BEFORE a hide, as the popup commits on a PENDING one
var _color_orig := Color.WHITE
var _replan: CoalescedCall
var _quiet := false  ## after Remove / Export the re-opened face draws no ghost until a control moves or Preview is pressed


func _init(page: OutlineController, ctx: ToolContext) -> void:
	_page = page
	_ctx = ctx
	_replan = CoalescedCall.new(flush_replan)


func attach_ui(dock: ContextDock) -> void:
	_color_popup = ColorEditPopup.new()
	_page.add_child(_color_popup)
	_color_popup.color_previewed.connect(on_ring_color_previewed)
	_color_popup.color_committed.connect(on_ring_color_committed)
	_color_popup.edit_cancelled.connect(on_ring_color_cancelled)
	panel = LayerOutlinePanel.new()
	panel.changed.connect(on_panel_changed)
	panel.preview_requested.connect(on_preview_requested)
	panel.ring_color_pressed.connect(on_ring_color_pressed)
	panel.clear_exclusions_requested.connect(on_clear_exclusions)
	panel.apply_requested.connect(on_apply)
	panel.copy_style_requested.connect(on_copy_style)
	panel.paste_style_requested.connect(on_paste_style)
	panel.remove_requested.connect(on_remove)
	panel.export_requested.connect(on_export)
	panel.scope_picked.connect(_page.on_scope_picked)
	panel.wrap_picked.connect(on_wrap_picked)
	panel.cancel_requested.connect(on_cancel)
	panel.close_requested.connect(on_cancel)
	panel.visible = false  # only shown while a layer's outline settings are open
	dock.add_page(panel)


# --- Layers-panel actions (no page needed) -------------------------------------------------------------------


## The Layers-panel multi-select Add: every layer from its own recipe, ONE undo step.
func on_layers_add_requested(ids: Array[int]) -> void:
	apply_layers(ids, null, "layer outline")


## "Paste Outline Style" in a multi-layer menu: the clipboard's recipe becomes each layer's and its outline is
## generated (added, or regenerated: a hand-edited outline is replaced, as by Update), ONE undo step.
func on_layers_paste_requested(ids: Array[int]) -> void:
	if style_clip == null:
		return
	apply_layers(ids, style_clip, "layer outline style")


## Plans every layer of `ids` with `recipe` (null = each layer's own) first, then applies the plannable ones as
## ONE undo step and selects every new outline shape. A refused layer is skipped and named in the status line,
## flashed and logged.
func apply_layers(ids: Array[int], recipe: OutlineRecipe, what: String) -> void:
	await ShellBusy.run(_page, "Layer Outline: working...", _page.status_message, _apply_layers_now.bind(ids, recipe, what))


func _apply_layers_now(ids: Array[int], recipe: OutlineRecipe, what: String) -> void:
	var doc := _ctx.doc
	if session.is_open() and ids.has(session.layer_id):
		close()  # its draft is about to be replaced under it
		reopen.call_deferred()  # ... and the face comes back on the new recipe once this returns
	var plans: Dictionary[int, Dictionary] = {}
	var refusals: Array[String] = []
	for layer_id in ids:
		var p := LayerOutline.plan(doc, layer_id, recipe)
		var why: String = p["refusal"]
		if why.is_empty():
			plans[layer_id] = p
		else:
			refusals.append(why)
			_page.op.layers.flash_layer_warning(layer_id, why)
			DebugLog.line("[layers] layer outline L%d refused: %s" % [layer_id, why])
	var skipped := "; ".join(refusals)
	if plans.is_empty():
		_page.status_refusal.emit("Layer Outline: " + skipped if not skipped.is_empty() else "Layer Outline: nothing to do")
		return
	_ctx.begin_change("Layer Outline")
	for layer_id in plans:
		LayerOutline.apply(doc, layer_id, plans[layer_id])
	_ctx.end_change()
	var primaries: Array[int] = []
	for layer_id in plans:
		primaries.append_array(LayerOutline.primaries_of(doc, layer_id))
	_select_shapes(primaries)
	_page.layers_refresh_requested.emit()
	DebugLog.line("[layers] %s x%d: L%s" % [what, plans.size(), str(plans.keys())])
	var where := "'%s'" % layer_name(plans.keys()[0]) if plans.size() == 1 else "%d layers" % plans.size()
	var done := "Layer Outline: %s %s" % ["style pasted onto" if recipe != null else "added to", where]
	_page.status_message.emit(done if skipped.is_empty() else "%s; %s" % [done, skipped])


func layer_name(layer_id: int) -> String:
	var l := _ctx.doc.layers.get_layer(layer_id)
	return l.name if l != null else "layer %d" % layer_id


## Selects every vertex / edge / face of the shapes whose primaries are `primaries` (they have no Layers-panel row).
func _select_shapes(primaries: Array[int]) -> void:
	var vs := PackedInt32Array()
	var es := PackedInt32Array()
	var fs := PackedInt32Array()
	for primary in primaries:
		var comp := TopologyQueries.shape_component(_ctx.doc, primary)
		vs.append_array(PackedInt32Array(comp["vertices"]))
		es.append_array(PackedInt32Array(comp["edges"]))
		fs.append_array(PackedInt32Array(comp["faces"]))
	_ctx.selection.select_sets(vs, es, fs, PackedInt32Array())


## The one mint path behind Add/Update/Apply. Plans BEFORE begin_change(): a refused or empty plan flashes its
## reason on the row and pushes no undo step. `recipe` null regenerates from the layer's own recipe, otherwise from
## that draft (and records it on the layer); `ready_plan` is that plan already made (the preview's cached one).
## The new outline shapes come up selected on the canvas.
func rebuild(layer_id: int, recipe: OutlineRecipe, ready_plan: Dictionary = {}) -> void:
	var doc := _ctx.doc
	var p := ready_plan if not ready_plan.is_empty() else LayerOutline.plan(doc, layer_id, recipe)
	var why: String = p["refusal"]
	if not why.is_empty():
		_page.op.layers.flash_layer_warning(layer_id, why)
		_page.status_refusal.emit("Layer Outline: " + why)
		DebugLog.line("[layers] layer outline L%d refused: %s" % [layer_id, why])
		return
	var had := LayerOutline.has_outline(doc, layer_id)
	_ctx.begin_change("Layer Outline")
	LayerOutline.apply(doc, layer_id, p)
	_ctx.end_change()
	var primaries := LayerOutline.primaries_of(doc, layer_id)
	var rcp: OutlineRecipe = p["recipe"]
	var widths: Array[String] = []
	for ring in rcp.rings:
		widths.append(DebugLog.num(ring.width_cells))
	DebugLog.line("[layers] layer outline L%d: %d shape(s), rings=%s%s" % [layer_id, primaries.size(),
		"+".join(widths), _cracks_tag(p)])
	_page.status_message.emit("Layer Outline: %s '%s' (%s, %d shape%s)" % ["updated" if had else "added to",
		layer_name(layer_id), rcp.summary(), primaries.size(), "" if primaries.size() == 1 else "s"])
	if not primaries.is_empty():
		_select_shapes(primaries)
	_page.layers_refresh_requested.emit()


## "Remove Layer Outline": deletes every ring's shapes of the layer in ONE undo step; the recipe stays on the
## layer. Nothing to remove costs no undo step.
func on_layer_remove_requested(layer_id: int) -> void:
	var doc := _ctx.doc
	if doc == null or doc.is_svg() or not LayerOutline.has_outline(doc, layer_id):
		return
	if session.is_open() and session.layer_id == layer_id:
		close()
	_ctx.begin_change("Remove Layer Outline")
	var removed := LayerOutline.remove(doc, layer_id)
	_ctx.end_change()
	var sel := _ctx.selection
	for fid in sel.of_kind(SelectionModel.Kind.FACE):
		if not doc.faces.has(fid):
			sel.remove(SelectionModel.Kind.FACE, fid)
	for eid in sel.of_kind(SelectionModel.Kind.EDGE):
		if doc.edges.get_edge(eid) == null:
			sel.remove(SelectionModel.Kind.EDGE, eid)
	for vid in sel.of_kind(SelectionModel.Kind.VERTEX):
		if not doc.vertices.has(vid):
			sel.remove(SelectionModel.Kind.VERTEX, vid)
	DebugLog.line("[layers] layer outline L%d removed: %d shape(s)" % [layer_id, removed])
	_page.status_message.emit("Layer Outline: removed from '%s'" % layer_name(layer_id))
	_page.layers_refresh_requested.emit()


## The panel's "Remove" button: the open layer's outline goes; the face re-opens fresh (its main button reads Add Outline again).
func on_remove() -> void:
	if session.is_open() and not session.is_selection():
		on_layer_remove_requested(session.layer_id)
		reopen(true)


## The panel's "Copy style": the DRAFT the controls show (not the layer's saved recipe) into the session-only
## clipboard -- never the document, so no undo step and nothing persisted.
func on_copy_style() -> void:
	if not session.is_open() or _ctx.doc == null:
		return
	style_clip = panel.recipe()
	_page.op.layers.has_outline_style_clipboard = true
	if session.is_selection():
		panel.set_style_state(false, true)
		DebugLog.line("[outline] layer style copied from the selection: %d ring(s)" % style_clip.rings.size())
		_page.status_message.emit("Layer Outline: style copied from the selection")
		return
	panel.set_style_state(LayerOutline.has_outline(_ctx.doc, session.layer_id), true)
	DebugLog.line("[outline] layer style copied L%d: %d ring(s)" % [session.layer_id, style_clip.rings.size()])
	_page.status_message.emit("Layer Outline: style copied from '%s'" % layer_name(session.layer_id))


## The panel's "Paste style": the clipboard's recipe loaded into the DRAFT -- an edit like any other, so the
## ghost previews it and the main button commits it.
func on_paste_style() -> void:
	if not session.is_open() or style_clip == null:
		return
	panel.load_recipe(style_clip)
	DebugLog.line("[outline] layer style pasted into %s" % ("the selection" if session.is_selection() else "L%d" % session.layer_id))


## "Exclude from Layer Outline" / "Include in Layer Outline" on a plain shape row: a persisted per-shape flag the
## NEXT Update/Apply honours (the outline is generated, never live), so its own undo step but no redraw.
func on_shape_excluded_requested(seed_id: int, value: bool) -> void:
	on_shapes_excluded([seed_id], value)


func on_shapes_excluded(seed_ids: Array[int], value: bool) -> void:
	var doc := _ctx.doc
	var changing: Array[int] = []
	for seed_id in seed_ids:
		var f := doc.faces.get_face(seed_id)
		if f != null and not f.layer_outline and f.layer_outline_excluded != value:
			changing.append(seed_id)
	if changing.is_empty():
		return  # a no-op costs no undo step
	_ctx.record_change()
	for seed_id in changing:
		doc.faces.set_layer_outline_excluded(seed_id, value)
		DebugLog.line("[layers] layer_outline_excluded seed=%d -> %s" % [seed_id, value])
	_page.dirtied.emit()
	_page.layers_refresh_requested.emit()
	if panel != null and panel.visible:
		queue_replan()


# --- The face ------------------------------------------------------------------------------------------------


## Opens the face on `layer_id`'s recipe. `layer_id` becomes the active layer first, so the panel, the status bar
## and the Layers highlight always agree on one layer (an already-open panel follows it, see `follow_active_layer`).
## An instance layer or an empty one still opens it: the panel says why there is nothing to wrap.
func open(layer_id: int) -> void:
	var doc := _ctx.doc
	if doc == null or doc.is_svg() or doc.layers.get_layer(layer_id) == null:
		return
	if _ctx.active_layer != layer_id:
		_page.active_layer_requested.emit(layer_id)
		_page.layers_deferred_refresh_requested.emit()  # a badge click arrives mid-press on a row: never free the rows under it
	if panel.visible and session.layer_id == layer_id and not session.is_selection():
		return  # already showing it (the follow hook just retargeted, or it never moved)
	_page.page_opening.emit(panel)
	_show(layer_id, "open")


## `_set_active_layer`'s tail: an open panel is an inspector of "the layer I am working on", so it follows the
## active layer to another one. An unapplied draft is dropped, like Cancel.
func follow_active_layer() -> void:
	if panel == null or not panel.visible or not session.is_open() or _ctx.doc == null:
		return
	if session.is_selection():
		return  # a selection's page is frozen on its shapes
	if session.layer_id != _ctx.active_layer and _ctx.doc.layers.has(_ctx.active_layer):
		_show(_ctx.active_layer, "retarget")


## Seeds the panel and the session from `layer_id`'s recipe and plans the draft -- a fresh open and a retarget
## share it. `verb` ("open" / "retarget") is the log line's.
func _show(layer_id: int, verb: String) -> void:
	var doc := _ctx.doc
	var l := doc.layers.get_layer(layer_id)
	var previous := session.layer_id
	_color_ring = -1  # BEFORE the hide: a ring-colour popup still open belongs to the layer being left
	if _color_popup != null:
		_color_popup.hide()
	session.open(layer_id, l.outline)
	panel.visible = true
	_page.enter_layer_face()
	var outlined := LayerOutline.has_outline(doc, layer_id)
	panel.open(l.name, l.outline, not outlined, OutlineContent.excluded_shapes(doc, layer_id, l.outline).size(),
		style_clip != null)
	refresh_wrap_count()
	if verb == "retarget":
		_quiet = false
		DebugLog.line("[outline] layer retarget L%d -> L%d" % [previous, layer_id])
	else:
		DebugLog.line("[outline] layer open L%d rings=%d outline=%s" % [layer_id, l.outline.rings.size(), outlined])
	refresh_preview(false)


## Closes the face: its draft, plan, ghost and colour popup go. While Outline mode is on the Layer scope the page
## must not stay empty -- the callers that keep the mode (Apply, Cancel, Remove, an undo) follow with `reopen`.
func close() -> void:
	if panel == null:
		return
	if panel.visible:
		_ctx.canvas.ghosts.clear()
	_color_ring = -1  # BEFORE the hide: the popup commits on a PENDING one
	if _color_popup != null:
		_color_popup.hide()
	panel.visible = false
	session.close()
	_replan.reset()
	_quiet = false


## The face stays open while Outline mode is on the Layer scope: after an Apply / Create / Cancel / Remove, an undo, or
## its layer vanishing it re-opens on the active layer with a fresh draft (= the layer's recipe, so the main button now
## reads Update / Recolor). A no-op unless the mode wants the face and it is not showing. `quiet` (Remove / Export):
## the face draws no ghost of the outline that is now gone -- it would read as the outline still being there -- until a
## control moves or Preview is pressed.
func reopen(quiet: bool = false) -> void:
	var doc := _ctx.doc
	if _page.in_mode() and _page.scope == OutlineScopeSwitch.Scope.LAYER and doc != null and not doc.is_svg() \
			and not panel.visible:
		_quiet = quiet
		open(_ctx.active_layer)


## Whether the open face holds anything Esc / Cancel would revert: a draft that differs from the layer's recipe, or
## the selection page (which Cancel turns back into the layer's own).
func has_edits() -> bool:
	if not session.is_open():
		return false
	if session.is_selection():
		return true
	var l := _ctx.doc.layers.get_layer(session.layer_id)
	return l != null and not panel.recipe().equals(l.outline)


## Cancel reverts the draft to the layer's recipe (the face re-opens fresh); the mode stays.
func on_cancel() -> void:
	close()
	DebugLog.line("[outline] layer cancel")
	reopen()


func on_panel_changed() -> void:
	_quiet = false
	refresh_preview(false)


func on_preview_requested() -> void:
	_quiet = false
	refresh_preview(true)


## Coalesced re-plan after a document change under the open panel (a burst of edits is one plan). Also drops the
## panel when its layer is gone.
func queue_replan() -> void:
	if panel == null or not panel.visible:
		return
	_replan.queue()


func flush_replan() -> void:
	var doc := _ctx.doc
	if panel == null or not panel.visible or doc == null:
		return
	if session.is_selection():
		if not _prune_selection_source():
			close()
			reopen()
			return
		session.invalidate()
		refresh_preview(false)
		return
	var l := doc.layers.get_layer(session.layer_id)
	if l == null:
		close()
		return
	session.invalidate()
	panel.set_excluded_count(OutlineContent.excluded_shapes(doc, l.id, session.draft).size())
	refresh_preview(false)


## Drops what no longer exists from the frozen selection of an open selection page (a shape deleted, hidden or
## re-minted under it) and re-ranks the rest. False when nothing is left.
func _prune_selection_source() -> bool:
	var doc := _ctx.doc
	var src := session.source
	var faces: Array[int] = []
	for fid in src.face_ids:
		if doc.faces.has(fid):
			faces.append(fid)
	var lines: Array[int] = []
	for lid in src.line_ids:
		if doc.lines.has(lid):
			lines.append(lid)
	var fresh := OutlineSource.of_faces(doc, faces, lines)
	if fresh.face_ids.is_empty() and fresh.line_ids.is_empty():
		return false
	session.source = fresh
	session.layer_id = fresh.host_layer(doc)
	return true


## What the main button will do to the layer's outline for the current draft.
func _apply_mode(adds: bool) -> int:
	if adds:
		return LayerOutlinePanel.ApplyMode.ADD
	if session.unchanged(_ctx.doc):
		return LayerOutlinePanel.ApplyMode.UPDATE
	if session.paint_only(_ctx.doc):
		return LayerOutlinePanel.ApplyMode.RECOLOR
	return LayerOutlinePanel.ApplyMode.APPLY


## A refusal in the panel's report line. Nothing to wrap yet (an empty layer, every shape excluded) is NEUTRAL
## guidance -- what an outline wraps and where the art is -- not an error; anything else (an instance layer,
## every piece under the minimum size) is the refusal itself in warning colour.
func _show_refusal(id: int, draft: OutlineRecipe, why: String) -> void:
	var hint := OutlineText.empty_hint(_ctx.doc, id, draft)
	if hint.is_empty():
		panel.set_report(why, true)
	else:
		panel.set_report(hint)


## Re-plans the DRAFT and re-arms the ghost -- `LayerOutline.plan` is PURE, no document mutation, no history
## entry. Unasked (`force` false) only while `OutlineSession.auto_ok` says the layer is small and the last plan was
## fast; otherwise the ghost is dropped and the panel offers its Preview button (a huge imported layer's plan is
## minutes: it must never be a tick's side effect). Apply plans anyway, a deliberate wait. A layer with nothing to
## wrap never plans at all: no ghost, the button disabled, the reason in the report.
func refresh_preview(force: bool) -> void:
	var doc := _ctx.doc
	if not session.is_open() or doc == null or panel == null or not panel.visible:
		return
	var canvas := _ctx.canvas
	var id := session.layer_id
	session.set_draft(panel.recipe())
	var draft := session.draft
	var selection := session.is_selection()
	var adds := selection or not LayerOutline.has_outline(doc, id)
	var mode := LayerOutlinePanel.ApplyMode.CREATE if selection else _apply_mode(adds)
	panel.set_style_state(not adds, style_clip != null)
	var source := session.current_source()
	panel.set_scope(OutlineText.scope_line(source.scope(doc, draft)))
	var cheap_why := source.refusal(doc, draft)
	if not cheap_why.is_empty():
		canvas.ghosts.clear()
		panel.set_preview_manual(false)
		panel.set_apply_mode(mode, false)
		if selection:
			panel.set_report(cheap_why, true)
		else:
			_show_refusal(id, draft, cheap_why)
		DebugLog.verbose_line("[outline] layer preview L%d refused: %s" % [id, cheap_why])
		return
	panel.set_apply_mode(mode, true)
	if not force and (_quiet or not session.auto_ok(doc)):
		canvas.ghosts.clear()
		panel.set_preview_manual(true)
		panel.set_report("No outline is showing. Preview draws what Add Outline would generate." if _quiet else
			"Not previewed: the art is big or the last plan was slow. Preview plans it (it may take a while); "
			+ "Apply always does.")
		return
	var p := session.plan(doc)
	panel.set_preview_manual(session.last_ms > OutlineSession.PREVIEW_BUDGET_MS)
	var why: String = p["refusal"]
	if not why.is_empty():
		canvas.ghosts.clear()
		panel.set_apply_mode(mode, false)
		panel.set_report(why, true)
		DebugLog.verbose_line("[outline] layer preview L%d refused: %s" % [id, why])
		return
	panel.set_report(_report(p, mode))
	var ghost := OutlineGhost.build(doc, id, p)
	var rings: Array[PackedVector2Array] = ghost["rings"]
	var indices: Array[PackedInt32Array] = ghost["indices"]
	if rings.is_empty():
		canvas.ghosts.clear()
	elif selection:
		canvas.ghosts.set_outline_selection(int(p["anchor"]), int(p["host"]), rings, ghost["colors"], indices)
	else:
		canvas.ghosts.set_layer_outline(id, rings, ghost["colors"], indices, ghost["hidden"])
	DebugLog.verbose_line("[outline] layer preview L%d %d shape(s) %.0fms%s" % [id, rings.size(), session.last_ms,
		_cracks_tag(p)])


## ` cracks=N` (how many cracks of the rim `CrackSeal` bridged) for a plan whose recipe seals them, and ` band=1 fallbacks=N`
## (rings minted solid because the band did not hold) for a Band recipe; else nothing.
func _cracks_tag(p: Dictionary) -> String:
	var rcp: OutlineRecipe = p["recipe"]
	var tag := ""
	if rcp != null and rcp.cracks != OutlineRecipe.Cracks.OFF:
		tag += " cracks=%d" % int(p.get("cracks", 0))
	if rcp != null and rcp.band:
		tag += " band=1 fallbacks=%d" % int(p.get("band_fallbacks", 0))
	return tag


## The panel's one-line report of a plan: its shapes, how long it took, and what the main button
## (`mode`, a `LayerOutlinePanel.ApplyMode`) will do to an outline that is already there.
func _report(p: Dictionary, mode: int) -> String:
	var shapes := (p["regions"] as Array).size()
	var text := "%d shape%s, %.0f ms" % [shapes, "" if shapes == 1 else "s", session.last_ms]
	match mode:
		LayerOutlinePanel.ApplyMode.ADD:
			return text
		LayerOutlinePanel.ApplyMode.UPDATE:
			return text + "\nUpdate regenerates the outline from the current art (hand edits to it are lost)"
		LayerOutlinePanel.ApplyMode.RECOLOR:
			return text + "\nColours only: hand edits to the outline stay"
	return text + "\nApply regenerates the outline (hand edits to it are lost)"


## The main button: refuses on the panel first (no undo step, the panel stays), then either recolours (only ring
## colours changed on an outlined layer: a hand-edited outline survives) or generates through `rebuild` with the
## plan the preview already made -- Add, Update (the draft is the layer's recipe: regenerate from the art) and Apply
## alike, one undo step each.
func on_apply() -> void:
	await ShellBusy.run(_page, "Layer Outline: working...", _page.status_message, _on_apply_now)


func _on_apply_now() -> void:
	var doc := _ctx.doc
	if not session.is_open() or doc == null:
		return
	if session.is_selection():
		on_apply_selection()
		return
	var id := session.layer_id
	var l := doc.layers.get_layer(id)
	if l == null:
		close()
		reopen()
		return
	session.set_draft(panel.recipe())
	if session.paint_only(doc):
		var draft := session.draft.duplicate()
		close()
		_ctx.begin_change("Recolor Layer Outline")
		_recolor_rings(id, draft)
		_ctx.end_change()
		DebugLog.line("[outline] layer apply L%d: recolored" % id)
		_page.status_message.emit("Layer Outline: recolored '%s'" % l.name)
		_page.layers_refresh_requested.emit()
		reopen()
		return
	var p := session.plan(doc)
	var why: String = p["refusal"]
	if not why.is_empty():
		_show_refusal(id, session.draft, why)
		_page.status_refusal.emit("Layer Outline: " + why)
		DebugLog.line("[outline] layer apply L%d refused: %s" % [id, why])
		return
	var recipe := session.draft.duplicate()
	close()
	rebuild(id, recipe, p)
	DebugLog.line("[outline] layer apply L%d" % id)
	reopen()


## Repaints every ring of the layer's outline whose colour differs in `draft` (same ring count: a paint-only draft).
func _recolor_rings(layer_id: int, draft: OutlineRecipe) -> void:
	var l := _ctx.doc.layers.get_layer(layer_id)
	for k in draft.rings.size():
		if draft.rings[k].color != l.outline.rings[k].color:
			LayerOutline.recolor_ring(_ctx.doc, layer_id, k, draft.rings[k].color)


## The page's "Export as Shape": the outline becomes ordinary shapes of the layer (`LayerOutline.release`) -- the same
## pixels, but the layer keeps no outline. An outline already on the layer whose draft is untouched or colour-only is
## exported AS IT IS (a colour change recolours first; hand edits survive, nothing regenerates); a layer without one,
## or a draft that changes geometry, is generated from the draft first (as Add / Apply would). Refuses on the page
## before `begin_change()`; ONE undo step; the new shapes come up selected, now with Layers-panel rows.
func on_export() -> void:
	var doc := _ctx.doc
	if not session.is_open() or doc == null or session.is_selection():
		return
	var id := session.layer_id
	if doc.layers.get_layer(id) == null:
		close()
		reopen()
		return
	session.set_draft(panel.recipe())
	var as_is := LayerOutline.has_outline(doc, id) and (session.unchanged(doc) or session.paint_only(doc))
	var p: Dictionary = {}
	if not as_is:
		p = session.plan(doc)
		var why: String = p["refusal"]
		if not why.is_empty():
			_show_refusal(id, session.draft, why)
			_page.status_refusal.emit("Layer Outline: " + why)
			DebugLog.line("[outline] layer export L%d refused: %s" % [id, why])
			return
	var draft := session.draft.duplicate()
	close()
	_ctx.begin_change("Layer Outline to shapes")
	if not as_is:
		LayerOutline.apply(doc, id, p)
	else:
		_recolor_rings(id, draft)
	var released := LayerOutline.release(doc, id)
	_ctx.end_change()
	_select_shapes(released)
	DebugLog.line("[outline] layer export L%d: %d shape(s)%s" % [id, released.size(), "" if not as_is else " as is"])
	DebugLog.verbose_line("[outline] layer export out=%s" % DebugLog.ids("f", released))
	_page.status_message.emit("Layer Outline: exported '%s' as %d shape%s" % [layer_name(id), released.size(),
		"" if released.size() == 1 else "s"])
	_page.layers_refresh_requested.emit()
	reopen(true)


## The page's main button on a SELECTION: plan the draft, refuse on the page first (no undo step, the page stays),
## else close the page and mint (`_apply_selection`, one undo step).
func on_apply_selection() -> void:
	session.set_draft(panel.recipe())
	var p := session.plan(_ctx.doc)
	var why: String = p["refusal"]
	if not why.is_empty():
		panel.set_report(why, true)
		_page.status_refusal.emit("Outline Selection: " + why)
		DebugLog.line("[outline] silhouette refused: %s" % why)
		return
	var recipe := session.draft.duplicate()
	close()
	_apply_selection(p, recipe)
	reopen()


## "Include all": every excluded shape of the layer family back in, ONE undo step.
func on_clear_exclusions() -> void:
	if not session.is_open() or _ctx.doc == null or session.is_selection():
		return
	var l := _ctx.doc.layers.get_layer(session.layer_id)
	if l == null:
		return
	on_shapes_excluded(OutlineContent.excluded_shapes(_ctx.doc, l.id, session.draft), false)


# --- Ring colour popup ---------------------------------------------------------------------------------------


## A ring's swatch was pressed: the colour popup edits that ring of the DRAFT (live: every tick re-previews),
## and a cancel puts the colour back.
func on_ring_color_pressed(ring: int, at: Vector2) -> void:
	if not session.is_open():
		return
	var draft := panel.recipe()
	if ring < 0 or ring >= draft.rings.size():
		return
	_color_ring = ring
	_color_orig = draft.rings[ring].color
	_color_popup.edit(_color_orig, at)


func on_ring_color_previewed(c: Color) -> void:
	if _color_ring != -1:
		panel.set_ring_color(_color_ring, c)


## The -1 guard is load-bearing: the popup commits on a PENDING hide, and `close` disarms this handler by clearing
## the ring before hiding it.
func on_ring_color_committed(c: Color) -> void:
	var ring := _color_ring
	_color_ring = -1
	if ring != -1:
		panel.set_ring_color(ring, c)


func on_ring_color_cancelled() -> void:
	if _color_ring == -1:
		return
	panel.set_ring_color(_color_ring, _color_orig)
	_color_ring = -1


# --- Wrap = Selection ----------------------------------------------------------------------------------------


## The selection as an outline source: every selected shape whole (a part widens to its compound), and the selected Lines.
func selection_source() -> OutlineSource:
	return OutlineSource.of_faces(_ctx.doc, _ctx.selection.of_kind(SelectionModel.Kind.FACE),
		_ctx.selection.of_kind(SelectionModel.Kind.LINE), true)


## How many shapes the selection holds (a compound counts once, a Line is one) -- cheap, no source built.
func selection_count() -> int:
	var primaries: Dictionary[int, bool] = {}
	for fid in _ctx.selection.of_kind(SelectionModel.Kind.FACE):
		if _ctx.doc.faces.has(fid):
			primaries[CompoundOps.compound_primary(_ctx.doc, fid)] = true
	return primaries.size() + _ctx.selection.of_kind(SelectionModel.Kind.LINE).size()


## The selection silhouette's recipe: sticky for the session (what the last Create used), first seeded from the
## sticky outline width / colour / join so a fresh one looks like the user's outlines. Never stored on a layer.
func selection_recipe_seed() -> OutlineRecipe:
	if _selection_recipe == null:
		var r := OutlineRecipe.new()
		r.rings[0].width_cells = clampf(_ctx.outline_default_width, OutlineRecipe.MIN_WIDTH_CELLS, OutlineRecipe.MAX_WIDTH_CELLS)
		r.rings[0].color = _ctx.outline_default_color
		r.join = _ctx.outline_default_join
		_selection_recipe = r
	return _selection_recipe.duplicate()


## The Selection button counts the selected shapes (and is off with none): called when the page opens and on every
## selection change.
func refresh_wrap_count() -> void:
	if panel != null and panel.visible and _ctx.doc != null:
		panel.set_wrap_selection(selection_count())


## The Wrap switch: re-open the page on the other target -- the whole layer, or the selection frozen as it is now. A
## refused selection (nothing outlinable) leaves the page as it was and the switch back on its real state.
func on_wrap_picked(wrap: int) -> void:
	if wrap == LayerOutlinePanel.Wrap.SELECTION:
		open_selection_page()
	else:
		open(_ctx.active_layer)
	panel.set_wrap(LayerOutlinePanel.Wrap.SELECTION if session.is_selection() else LayerOutlinePanel.Wrap.LAYER)


## Commits a selection silhouette plan (`OutlineSilhouette.plan`): ONE undo step, the new shapes selected, the recipe
## remembered for the next one (this session only). A refusal reaches the status line and pushes nothing.
func _apply_selection(p: Dictionary, recipe: OutlineRecipe) -> void:
	var why: String = p["refusal"]
	if not why.is_empty():
		_page.status_refusal.emit("Outline Selection: " + why)
		DebugLog.line("[outline] silhouette refused: %s" % why)
		return
	_ctx.begin_change("Outline Selection")
	var made := OutlineSilhouette.apply(_ctx.doc, p)
	_ctx.end_change()
	_selection_recipe = recipe.duplicate()
	var sets := OutlineSilhouette.result_sets(_ctx.doc, made)
	_ctx.selection.select_sets(sets["vertices"], sets["edges"], sets["faces"], PackedInt32Array())
	_page.layers_refresh_requested.emit()
	DebugLog.line("[outline] silhouette shapes=%d out=%d rings=%d" % [made.size(), (p["regions"] as Array).size(), recipe.rings.size()])
	DebugLog.verbose_line("[outline] silhouette out=%s" % DebugLog.ids("f", made))
	_page.status_message.emit("Outline Selection: %d shape%s behind the selection (%s)" % [made.size(),
		"" if made.size() == 1 else "s", recipe.summary()])


## Opens the face as the outline of the CURRENT selection: the shapes are FROZEN at open (the page does not follow the
## active layer or the selection), the Wrap switch reads Selection and the main button "Create Outline".
func open_selection_page() -> void:
	var doc := _ctx.doc
	var source := selection_source()
	var why := source.refusal(doc)
	if not why.is_empty():
		_page.status_refusal.emit("Outline Selection: " + why)
		return
	_page.page_opening.emit(panel)
	close()  # a layer's page first: its draft, colour popup and ghost are not this one's
	var rcp := selection_recipe_seed()
	var shapes := int(source.scope(doc, rcp)["shapes"])
	session.open_selection(source, source.host_layer(doc), rcp)
	panel.visible = true
	_page.enter_layer_face()
	panel.open_selection("Selection · %d shape%s" % [shapes, "" if shapes == 1 else "s"], rcp, style_clip != null)
	refresh_wrap_count()
	DebugLog.line("[outline] layer open selection shapes=%d rings=%d" % [shapes, rcp.rings.size()])
	refresh_preview(false)
