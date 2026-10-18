class_name TargetOpController
extends Node
## Grow, Hull and Bridge: the ops that act around one picked TARGET shape, sharing ONE page of the bottom
## ContextDock (.claude/docs/TARGET_PICK.md). The selection is the OTHER shapes; the target is picked on the
## canvas, never implied. `TargetOps.plan` drives the panel's report AND Apply. The pick session
## (`TargetPick`) is the shell's -- Subtract's cutter shares it -- so the shell routes its changes here.

signal page_opening(panel: Control)  ## the dock holds one page: the shell closes the sibling op pages
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var panel: TargetPickPanel
var active_op := -1  ## the TargetOps.Op the open panel drives (-1 = closed)
var plan: Dictionary = {}  ## derived data: re-planned on every change, never authoritative
var grow_delete := false  ## Grow's sticky right-click mode (UI_GROW_DELETES): also delete the others
var hull_delete := true  ## Hull's sticky right-click mode (UI_HULL_DELETES): replace the originals
var _ctx: ToolContext
var _toolbar: ToolBar
var _scope: OpScope
var _pick: TargetPick
var _replan: CoalescedCall


func _init() -> void:
	_replan = CoalescedCall.new(refresh_preview)


func attach_ui(dock: ContextDock, toolbar: ToolBar, ctx: ToolContext, scope: OpScope, pick: TargetPick) -> void:
	_ctx = ctx
	_toolbar = toolbar
	_scope = scope
	_pick = pick
	toolbar.hull_toggled.connect(func(on: bool, _at: Rect2) -> void: on_toggled(TargetOps.Op.HULL, on))
	toolbar.hull_mode_toggled.connect(func() -> void: set_hull_delete(not hull_delete))
	hull_delete = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, true)
	toolbar.set_hull_delete(hull_delete)
	toolbar.bridge_toggled.connect(func(on: bool, _at: Rect2) -> void: on_toggled(TargetOps.Op.BRIDGE, on))
	toolbar.grow_toggled.connect(func(on: bool, _at: Rect2) -> void: on_toggled(TargetOps.Op.GROW, on))
	toolbar.grow_mode_toggled.connect(func() -> void: set_grow_delete(not grow_delete))
	grow_delete = Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, false)
	toolbar.set_grow_delete(grow_delete)
	panel = TargetPickPanel.new()
	panel.pick_toggled.connect(on_pick_toggled)
	panel.option_toggled.connect(on_option_toggled)
	panel.apply_requested.connect(apply)
	panel.cancel_requested.connect(cancel)
	panel.close_requested.connect(cancel)
	panel.visible = false
	dock.add_page(panel)


## Grow and Hull work in Face and Shape mode; Bridge reads the four corners the user clicked (Vertex mode).
func mode_active(op: int) -> bool:
	match op:
		TargetOps.Op.GROW, TargetOps.Op.HULL:
			return _scope.face_shape_mode()
		TargetOps.Op.BRIDGE:
			return _scope.vertex_mode()
	return false


## An op's toolbar gate, coarse on purpose (a plan needs a target, which only exists once the panel is open;
## the panel's report carries the fine reason): its mode, and a shape selected to act on.
func gate(op: int) -> bool:
	if not mode_active(op):
		return false
	if op == TargetOps.Op.BRIDGE:
		return String(ShapeBridge.pair(_ctx.doc, _ctx.selection.of_kind(SelectionModel.Kind.VERTEX))["refusal"]) == ""
	return not _ctx.selection.of_kind(SelectionModel.Kind.FACE).is_empty()


## The op's delete flag as the panel's checkbox shows it (Grow: also delete the others; Hull: the originals).
func option(op: int) -> bool:
	match op:
		TargetOps.Op.GROW:
			return grow_delete
		TargetOps.Op.HULL:
			return hull_delete
	return false


func refresh_enabled() -> void:
	_toolbar.set_hull_enabled(gate(TargetOps.Op.HULL))
	_toolbar.set_bridge_enabled(gate(TargetOps.Op.BRIDGE))
	_toolbar.set_grow_enabled(gate(TargetOps.Op.GROW))


## Pressing another op's button while one is open is a mode switch, not a close: `open` re-configures the panel.
func on_toggled(op: int, on: bool) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg() or (on and not gate(op)):
		_toolbar.set_target_op_pressed(active_op)
		return
	if on:
		open(op)
	elif active_op == op:
		DebugLog.line("[%s] close" % TargetOps.tag(op))
		close()


## Keyboard entry: flips the toolbar button and runs the SAME toggle a real click would, under the button's gate.
func on_shortcut(op: int) -> void:
	var on := not (panel.visible and active_op == op)
	if on and not gate(op):
		return
	_toolbar.set_target_op_pressed(op if on else -1)
	on_toggled(op, on)


## The target starts EMPTY on every open (user decision, 2026-10-03). No `set_edit_mode` call, Subtract's
## deviation for the same reason.
func open(op: int) -> void:
	page_opening.emit(panel)
	_pick.clear()
	active_op = op
	panel.configure(TargetOps.spec(op))
	panel.set_option(option(op))
	panel.visible = true
	_toolbar.set_target_op_pressed(op)
	refresh_preview()
	var picked := _ctx.selection.of_kind(SelectionModel.Kind.VERTEX if op == TargetOps.Op.BRIDGE else SelectionModel.Kind.FACE)
	DebugLog.line("[%s] open sel=%d" % [TargetOps.tag(op), picked.size()])


## Only tears down what THIS panel owns: the shell calls every closer and the pick session is shared with a
## sibling panel that may have just opened.
func close() -> void:
	if panel == null or active_op == -1:
		return
	active_op = -1
	plan = {}
	_replan.reset()
	panel.visible = false
	_toolbar.set_target_op_pressed(-1)
	_pick.clear()
	_ctx.canvas.highlights.clear_target_faces()


func cancel() -> void:
	var tag := TargetOps.tag(active_op)
	close()
	DebugLog.line("[%s] cancel" % tag)


## The panel's Pick button. Arms only inside the op's mode gate; the panel is resynced either way.
func on_pick_toggled(on: bool) -> void:
	_pick.set_picking(on and active_op != -1 and mode_active(active_op))
	panel.set_picking(_pick.is_picking())


## The panel's checkbox -- the same state the toolbar button's right-click flips.
func on_option_toggled(on: bool) -> void:
	match active_op:
		TargetOps.Op.GROW:
			set_grow_delete(on)
		TargetOps.Op.HULL:
			set_hull_delete(on)


## Grow's sticky mode, one state and one Settings key for the button's right-click and the checkbox.
## App-only, never an undo step.
func set_grow_delete(on: bool) -> void:
	if on == grow_delete:
		return
	grow_delete = on
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_GROW_DELETES, grow_delete)
	_toolbar.set_grow_delete(grow_delete)
	if active_op == TargetOps.Op.GROW:
		panel.set_option(grow_delete)
		refresh_preview()  # the two modes refuse different selections (layers, a Line on a seam)
	DebugLog.line("[grow] mode=%s" % ("delete" if grow_delete else "keep"))


## Hull's sticky mode (replace the originals, or keep them under a backdrop hull); legality is the same in both.
func set_hull_delete(on: bool) -> void:
	if on == hull_delete:
		return
	hull_delete = on
	Settings.set_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_HULL_DELETES, hull_delete)
	_toolbar.set_hull_delete(hull_delete)
	if active_op == TargetOps.Op.HULL:
		panel.set_option(hull_delete)
		refresh_preview()
	DebugLog.line("[hull] mode=%s" % ("delete" if hull_delete else "keep"))


## What `op` would do now. Outside the op's mode there is nothing to plan, so the panel says what is missing.
func plan_for(op: int) -> Dictionary:
	if not mode_active(op):
		var mode := "Vertex mode" if op == TargetOps.Op.BRIDGE else "Face or Shape mode"
		return {"refusal": "Switch to %s" % mode, "guide": true, "info": "", "op": op,
			"target": _pick.target(), "others": [] as Array[int], "raw": {}}
	return TargetOps.plan(op, _ctx.doc, _ctx.selection.of_kind(SelectionModel.Kind.FACE),
		_ctx.selection.of_kind(SelectionModel.Kind.VERTEX), _pick.target(), option(op))


## Collapses a burst of SelectionModel.changed emissions (one per id in Shape mode) into ONE re-plan.
func queue_replan() -> void:
	if panel == null or not panel.visible:
		return
	_replan.queue()


## Re-plans and pushes everything the open panel shows: the target's name, how many shapes it acts on, the
## report, and the target's canvas highlight. Pure: no document mutation, no history.
func refresh_preview() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg() or panel == null or not panel.visible or active_op == -1:
		return
	plan = plan_for(active_op)
	var tid := _pick.target()
	var others: Array = plan["others"]
	panel.set_target(OpScope.face_label(_ctx.doc, tid) if tid != -1 else "")
	panel.set_others("%d shape(s)" % others.size() if not others.is_empty() else "")
	panel.set_picking(_pick.is_picking())
	panel.set_pick_enabled(mode_active(active_op))
	panel.set_report(plan)
	var shown: Array[int] = []
	if tid != -1:
		shown.append(tid)
		shown.append_array(CompoundOps.find_parts(_ctx.doc, tid))  # a compound is outlined whole
	_ctx.canvas.highlights.set_target_faces(shown)


## Re-plans itself rather than trusting `plan`, checks the refusal BEFORE begin_change (a refused Apply leaves
## no dead undo step; the panel stays open). The panel closes and the pick disarms BEFORE the mutation:
## end_change() fires _after_model_change synchronously. One undo step; selects the result.
func apply() -> void:
	await ShellBusy.run(self, "Working...", status_message, _apply_now)


func _apply_now() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg() or active_op == -1:
		return
	var op := active_op
	var tag := TargetOps.tag(op)
	var p := plan_for(op)
	var refusal := String(p["refusal"])
	if refusal != "":
		status_refusal.emit("%s: %s" % [String(TargetOps.spec(op)["title"]), refusal])
		DebugLog.line("[%s] refused: %s" % [tag, refusal])
		return
	var verts_before := _ctx.selection.of_kind(SelectionModel.Kind.VERTEX)  # for the log: the result replaces the selection
	close()
	_ctx.begin_change(String(TargetOps.spec(op)["title"]))
	var keep := TargetOps.apply(_ctx.doc, p)
	_ctx.end_change()
	if keep == -1:
		return  # a stale plan: end_change() already resynced, nothing to select
	_ctx.select_result(TopologyQueries.shape_component(_ctx.doc, keep))
	var others: Array[int] = []
	others.assign(p["others"])
	var raw: Dictionary = p["raw"]
	match op:
		TargetOps.Op.GROW:
			DebugLog.line("[grow] f%d <- %d faces mode=%s seams=%d" % [keep, others.size(),
				"delete" if grow_delete else "keep", int(raw["seams"])])
			DebugLog.verbose_line("[grow] in=%s minted=%d" % [DebugLog.ids("f", others), (raw["mint"] as Array).size()])
			status_message.emit("Grew '%s' over %d shape(s)" % [OpScope.face_label(_ctx.doc, keep), others.size()])
		TargetOps.Op.HULL:
			var wrapped: Array[int] = []
			wrapped.assign(raw["wrapped"])
			DebugLog.line("[hull] %d faces -> f%d mode=%s" % [wrapped.size(), keep, "delete" if hull_delete else "keep"])
			DebugLog.verbose_line("[hull] in=%s paint=f%d" % [DebugLog.ids("f", wrapped), int(p["target"])])
			status_message.emit("Hulled %d shape(s)" % wrapped.size())
		TargetOps.Op.BRIDGE:
			DebugLog.line("[bridge] f%d+f%d -> f%d gap=%.3f" % [keep, int(raw["gone"]), keep, float(raw["gap_area"])])
			DebugLog.verbose_line("[bridge] v=%s" % DebugLog.ids("v", verts_before))
			status_message.emit("Bridged into '%s'" % OpScope.face_label(_ctx.doc, keep))
