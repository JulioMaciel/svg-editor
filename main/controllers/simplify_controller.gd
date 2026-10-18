class_name SimplifyController
extends Node
## The grid toolbar's Simplify button and its dock page (.claude/docs/SIMPLIFY.md): every selected shape
## loses the vertices whose detail a curved edge can carry instead, previewed live as a canvas ghost before
## Apply. Subtract's structural twin -- a pure plan() drives ghost AND commit -- but the commit rewrites
## each face's loop IN PLACE, so a shape keeps its id, name, tags, paint and z-order.

signal page_opening(panel: Control)  ## the dock holds one page: the shell closes the sibling op pages
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var panel: ShapeSimplifyPanel
var plan: Dictionary = {}
## The live-preview anchor budget `refresh_preview` checks. A var only so a test can lower it.
var live_budget: int = ShapeSimplify.LIVE_PREVIEW_ANCHOR_BUDGET
var _cache: ShapeSimplify.Cache  ## every tick after the first geometry-changing one is a cheap CurveReduce.at() replay
var _ctx: ToolContext
var _toolbar: ToolBar
var _scope: OpScope
var _replan: CoalescedCall


func _init() -> void:
	_replan = CoalescedCall.new(refresh_preview)


func attach_ui(dock: ContextDock, toolbar: ToolBar, ctx: ToolContext, scope: OpScope) -> void:
	_ctx = ctx
	_toolbar = toolbar
	_scope = scope
	toolbar.simplify_toggled.connect(on_toggled)
	panel = ShapeSimplifyPanel.new()
	panel.strength_changed.connect(_on_strength_changed)
	panel.apply_requested.connect(apply)
	panel.cancel_requested.connect(cancel)
	panel.close_requested.connect(cancel)
	panel.visible = false
	dock.add_page(panel)


func on_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		_toolbar.set_simplify_pressed(false)
		return
	if on:
		open()
	else:
		if panel.visible:
			DebugLog.line("[simplify] close")
		close()


## No `set_edit_mode` call: the button's gate already requires Face, Shape or Layer mode, and forcing one
## over another would fight the user. Re-entrant while open: only a fresh open seeds the sticky strength,
## so a slider the user is dragging keeps its value.
func open() -> void:
	var already_open := panel.visible
	page_opening.emit(panel)
	panel.visible = true
	_toolbar.set_simplify_pressed(true)
	_cache = ShapeSimplify.Cache.new()
	_ctx.canvas.set_selection_outline_hidden(true)  # let the ghost's own preview line/dots read clearly
	if not already_open:
		# The last APPLIED strength, so a re-run (after Update Grid Asset replaced the copy) is Apply.
		panel.set_strength(float(Settings.get_int(SettingsKeys.SECTION_UI,
			SettingsKeys.UI_SIMPLIFY_STRENGTH, roundi(ShapeSimplify.DEFAULT_STRENGTH))))
	refresh_preview()
	var picked := scope()
	DebugLog.line("[simplify] open scope=%s faces=%d strength=%s -> %s" % ["all" if _scope.whole_asset_fallback() else "selection",
		picked.size(), DebugLog.num(panel.strength()), OpScope.plan_outcome(plan)])
	DebugLog.verbose_line("[simplify] scope=%s" % DebugLog.ids("f", picked))


func close() -> void:
	if panel == null:
		return
	if panel.visible:
		_ctx.canvas.ghosts.clear()
		_ctx.canvas.set_selection_outline_hidden(false)
	panel.visible = false
	_toolbar.set_simplify_pressed(false)
	plan = {}
	_replan.reset()
	_cache = null


func cancel() -> void:
	close()
	DebugLog.line("[simplify] cancel")


func _on_strength_changed(strength: float) -> void:
	refresh_preview()
	DebugLog.verbose_line("[simplify] params strength=%s -> %s" % [DebugLog.num(strength), OpScope.plan_outcome(plan)])


## Subtract's twin: Shape-mode click-select emits SelectionModel.changed once PER id, and a plan runs the
## reducer over every selected face.
func queue_replan() -> void:
	if panel == null or not panel.visible:
		return
	_replan.queue()


## Re-plans and re-arms the ghost. ShapeSimplify.plan is PURE. Skips the plan entirely -- no ghost, no
## readout beyond the shape count -- once the selection is over `live_budget`; Apply is unaffected (it
## always runs the real plan()/apply(), a deliberate one-time wait rather than a live freeze).
func refresh_preview() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg() or panel == null or not panel.visible:
		return
	var picked := scope()
	panel.set_picks(ShapeSimplify.eligible_count(_ctx.doc, picked), _scope.whole_asset_fallback())
	var anchor_total := ShapeSimplify.eligible_anchor_total(_ctx.doc, picked)
	if anchor_total > live_budget:
		plan = {}
		_ctx.canvas.ghosts.clear()
		panel.set_preview_skipped(anchor_total)
		return
	plan = ShapeSimplify.plan(_ctx.doc, picked, panel.strength(), _cache)
	panel.set_report(plan)
	_arm_ghost()


## The plan already carries its own IN-PLACE ghost arrays, so this only forwards them (unlike Subtract,
## which rebuilds them from per-region entries).
func _arm_ghost() -> void:
	var rings: Array[PackedVector2Array] = plan.get("rings", [] as Array[PackedVector2Array])
	if rings.is_empty():
		_ctx.canvas.ghosts.clear()
		return
	_ctx.canvas.ghosts.set_in_place(rings, plan["colors"], plan["indices"],
		plan["ring_fids"], plan["hidden"], plan["outlines"],
		plan["dots_smooth"], plan["dots_corner"])


## Toolbar gate: Face, Shape or Layer mode -- or any mode with nothing selected (whole-asset fallback) --
## with 1+ face in `scope()` that could be simplified, through the CHEAP eligible_count (this runs on every
## SelectionModel.changed). The finer legality stays in the panel's refusal line.
func refresh_enabled() -> void:
	_toolbar.set_simplify_enabled((_scope.face_shape_layer_mode() or _scope.whole_asset_fallback())
		and ShapeSimplify.eligible_count(_ctx.doc, scope()) >= 1)


## The faces Simplify plans over: the raw FACE selection (which already holds a whole layer after a canvas
## Layer-mode click or a layer row click) -- except in Layer mode with no face selected, where the Layers
## panel's picked layer rows stand in (every face on each picked layer and its sub-layers, deduped). Outside
## Layer mode those picks are ignored, so a stale layer row never widens a Face / Shape pick. With nothing
## selected at all, every face of the asset.
func scope() -> Array[int]:
	var picked := _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	if not picked.is_empty():
		return picked
	if _scope.whole_asset_fallback():
		return _ctx.doc.faces.ids()
	if _scope.tools.edit_mode() != EditTool.Mode.LAYER:
		return picked
	var seen: Dictionary[int, bool] = {}
	for lid in _scope.layers.selected_layer_ids():
		if not _ctx.doc.layers.has(lid):
			continue
		for fid in TopologyQueries.layer_faces(_ctx.doc, lid):
			if not seen.has(fid):
				seen[fid] = true
				picked.append(fid)
	return picked


## One undo step for the whole batch. Re-runs plan() rather than trusting `plan`, checks the precondition
## BEFORE begin_change() so a no-op Apply leaves no dead undo step, and closes the panel before mutating
## because end_change() fires _after_model_change synchronously (Subtract's discipline verbatim).
func apply() -> void:
	await ShellBusy.run(self, "Simplify: working...", status_message, _apply_now)


func _apply_now() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	var picked := scope()
	var whole := _scope.whole_asset_fallback()
	var p := ShapeSimplify.plan(_ctx.doc, picked, panel.strength(), _cache,
		false)  # Apply never draws the ghost -- skip building it
	if not bool(p.get("changed", false)):
		var why: String = p.get("refusal", "")
		status_refusal.emit("Simplify: " + (why if not why.is_empty() else "nothing to simplify"))
		DebugLog.line("[simplify] refused: %s" % (why if not why.is_empty() else "nothing to simplify"))
		close()
		return
	var before := int(p["before"])
	var after := int(p["after"])
	close()
	_ctx.begin_change("Simplify")
	var res := ShapeSimplify.apply(_ctx.doc, p)
	_ctx.end_change()
	var touched: Array = res["faces"]
	if touched.is_empty():
		return  # apply() rejected a stale plan -- end_change() already resynced, nothing to select
	# Only a strength that really simplified something becomes the sticky default.
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_SIMPLIFY_STRENGTH, roundi(panel.strength()))
	if not whole:  # a whole-asset run leaves the selection empty, so a re-run covers the asset again
		_scope.select_shapes(touched)
	DebugLog.line("[simplify] apply faces=%d v=%d->%d dropped=%d curved=%d refused=%d strength=%s scope=%s" % [
		touched.size(), before, after, int(res["dropped"]), int(p["curved"]), int(p["refused"]),
		DebugLog.num(panel.strength()), "all" if whole else "selection"])
	DebugLog.verbose_line("[simplify] in=%s out=%s" % [DebugLog.ids("f", picked), DebugLog.ids("f", touched)])
	status_message.emit("Simplified %d shape(s): %d -> %d vertices" % [touched.size(), before, after])
