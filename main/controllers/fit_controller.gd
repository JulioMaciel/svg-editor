class_name FitController
extends Node
## The toolbar's Fit button and its dock page (.claude/docs/FIT_CANVAS.md): the WHOLE asset is resized onto a
## smaller power-of-two cell frame, simplified first so its shapes survive the shrink, previewed live as the
## exclusive whole-asset canvas ghost (CanvasGhosts.set_asset) before Apply. Simplify's structural twin
## -- a pure plan() drives ghost AND commit -- but scoped by the DOCUMENT, not the selection.

signal page_opening(panel: Control)  ## the dock holds one page: the shell closes the sibling op pages
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var panel: FitCanvasPanel
var plan: Dictionary = {}
var _ctx: ToolContext
var _toolbar: ToolBar
var _replan: CoalescedCall


func _init() -> void:
	_replan = CoalescedCall.new(refresh_preview)


func attach_ui(dock: ContextDock, toolbar: ToolBar, ctx: ToolContext) -> void:
	_ctx = ctx
	_toolbar = toolbar
	toolbar.fit_toggled.connect(on_toggled)
	panel = FitCanvasPanel.new()
	panel.params_changed.connect(on_params_changed)
	panel.apply_requested.connect(apply)
	panel.cancel_requested.connect(cancel)
	panel.close_requested.connect(cancel)
	panel.visible = false
	dock.add_page(panel)


func on_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		_toolbar.set_fit_pressed(false)
		return
	if on:
		open()
	else:
		if panel.visible:
			DebugLog.line("[fit] close")
		close()


func open() -> void:
	page_opening.emit(panel)
	panel.visible = true
	_toolbar.set_fit_pressed(true)
	panel.set_strength(float(Settings.get_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_FIT_DETAIL, roundi(FitCanvas.DEFAULT_STRENGTH))))
	refresh_preview()
	var frame := ExportBounds.compute(_ctx.doc).size
	DebugLog.line("[fit] open frame=%dx%d -> %s" % [frame.x, frame.y, OpScope.plan_outcome(plan)])


func close() -> void:
	if panel == null:
		return
	if panel.visible:
		# Only disarm a ghost this panel owns: the shell calls every closer and the ghost channel is shared.
		_ctx.canvas.ghosts.clear()
	panel.visible = false
	_toolbar.set_fit_pressed(false)
	plan = {}
	_replan.reset()


func cancel() -> void:
	close()
	DebugLog.line("[fit] cancel")


func on_params_changed() -> void:
	refresh_preview()
	DebugLog.verbose_line("[fit] params target=%d strength=%s whole=%s -> %s" % [
		panel.target_cells(), DebugLog.num(panel.strength()), panel.whole_cells(),
		OpScope.plan_outcome(plan)])


## A fit plan (snapshot restore + whole-document simplify + frame search) is the heaviest of the op pages,
## so a burst of model changes (a multi-step edit, undo / redo) coalesces into one deferred re-plan.
func queue_replan() -> void:
	if panel == null or not panel.visible:
		return
	_replan.queue()


## Re-reads the asset's ladder, re-plans and re-arms the ghost. FitCanvas.plan is PURE. An asset with no
## smaller frame left (it shrank under the panel, e.g. an undo) shows that as the refusal and drops the ghost.
func refresh_preview() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg() or panel == null or not panel.visible:
		return
	var ladder := FitCanvas.ladder(_ctx.doc)
	panel.set_ladder(ladder, ExportBounds.compute(_ctx.doc).size, FitCanvas.fitting_frame(_ctx.doc))
	if ladder.is_empty():
		plan = {}
		panel.set_report({"refusal": "Nothing smaller to fit -- the asset is already at the minimum frame"})
		_ctx.canvas.ghosts.clear()
		return
	plan = FitCanvas.plan(_ctx.doc, panel.target_cells(), panel.strength(), panel.whole_cells())
	panel.set_report(plan)
	_arm_ghost()


## The plan carries the finished asset's own rings, colours and triangle lists. A refused plan has none:
## the canvas then shows the real art instead of a stale preview.
func _arm_ghost() -> void:
	var rings: Array[PackedVector2Array] = plan.get("rings", [] as Array[PackedVector2Array])
	if rings.is_empty():
		_ctx.canvas.ghosts.clear()
		return
	_ctx.canvas.ghosts.set_asset(rings, plan["colors"], plan["indices"], plan["frame"])


## One undo step for the whole fit (Simplify's discipline: re-plan, refuse before begin_change(), close
## before mutating). FitCanvas.apply restores the plan's own snapshot, so like an undo it can leave
## selection, edit focus and Layers-panel highlights pointing at vertices / faces the fit removed:
## `apply_ui` -- the undo path's own filter -- drops them BEFORE end_change().
func apply() -> void:
	await ShellBusy.run(self, "Fit Canvas: working...", status_message, _apply_now)


func _apply_now() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	var p := FitCanvas.plan(_ctx.doc, panel.target_cells(), panel.strength(), panel.whole_cells())
	if not bool(p.get("changed", false)):
		var why: String = p.get("refusal", "")
		status_refusal.emit("Fit Canvas: " + (why if not why.is_empty() else "already fits at this size"))
		DebugLog.line("[fit] refused: %s" % (why if not why.is_empty() else "already fits"))
		close()
		return
	var before_frame: Vector2i = p["before_frame"]
	var after_frame: Vector2i = p["after_frame"]
	var before_v := int(p["before_vertices"])
	var after_v := int(p["after_vertices"])
	close()
	var ui := _ctx.capture_ui()
	_ctx.begin_change("Fit Canvas")
	var res := FitCanvas.apply(_ctx.doc, p)
	if bool(res["applied"]):
		_ctx.apply_ui(ui)
	_ctx.end_change()
	if not bool(res["applied"]):
		return  # apply() rejected a stale plan -- end_change() already resynced
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_FIT_DETAIL, roundi(panel.strength()))  # sticky: the last APPLIED detail
	DebugLog.line("[fit] apply frame=%dx%d->%dx%d x%s v=%d->%d dropped=%d outlines_rebuilt=%d strength=%s" % [
		before_frame.x, before_frame.y, after_frame.x, after_frame.y, DebugLog.num(float(p["factor"])),
		before_v, after_v, int(p["dropped"]), int(p["outlines_rebuilt"]), DebugLog.num(panel.strength())])
	status_message.emit("Fit to %d x %d cells: %d -> %d vertices" % [after_frame.x, after_frame.y, before_v, after_v])


## Live whenever the asset offers a smaller power-of-two frame -- no selection or mode gate, unlike its
## siblings. FitCanvas.ladder is one ExportBounds pass, the cost the status bar already pays per model change.
func refresh_enabled() -> void:
	_toolbar.set_fit_enabled(_ctx.doc != null and not _ctx.doc.is_svg() and not FitCanvas.ladder(_ctx.doc).is_empty())
