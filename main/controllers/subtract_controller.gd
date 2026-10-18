class_name SubtractController
extends Node
## The grid toolbar's two Subtract buttons, sharing ONE page of the bottom ContextDock and one preview
## (.claude/docs/SUBTRACT.md). "Subtract": the PICKED cutter's area is boolean-subtracted out of every
## selected shape. "Subtract Z": every selected shape instead loses what the selected shapes IN FRONT of
## it cover, so the art renders identically. Both preview live as a canvas ghost before Apply; `z_mode`
## says which planner drives and is the ONLY difference downstream. The cutter pick is the shell's
## `TargetPick` session (TARGET_PICK.md); the shell routes its changes here through `on_pick_changed`.

signal page_opening(panel: Control)  ## the dock holds one page: the shell closes the sibling op pages
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var panel: ShapeSubtractPanel
var plan: Dictionary = {}  ## the pending ShapeSubtract plan -- the dict IS the pending state
var z_mode := false
var _pick_seen := -1  ## the cutter last re-planned for, so a pick change re-plans exactly once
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
	toolbar.subtract_toggled.connect(on_toggled)
	toolbar.subtract_z_toggled.connect(on_z_toggled)
	panel = ShapeSubtractPanel.new()
	panel.min_area_changed.connect(_on_min_area_changed)
	panel.pick_toggled.connect(on_pick_toggled)
	panel.apply_requested.connect(apply)
	panel.cancel_requested.connect(cancel)
	panel.close_requested.connect(cancel)
	panel.visible = false
	dock.add_page(panel)


func on_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		_toolbar.set_subtract_pressed(false)
		return
	if on:
		open(false)
	elif not z_mode:
		# Pressing the OTHER button while this one is open unpresses this one (set_subtract_pressed),
		# which lands here -- closing then would tear down the panel the other button just opened.
		if panel.visible:
			DebugLog.line("[subtract] close")
		close()


## The Z button's twin: same panel, preview and Apply, different planner. Toggling one while the other is
## open is a MODE SWITCH, not a close: `open` re-points the panel and re-plans.
func on_z_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		_toolbar.set_subtract_pressed(false)
		return
	if on:
		open(true)
	elif z_mode:
		if panel.visible:
			DebugLog.line("[subtract-z] close")
		close()


## No `set_edit_mode` call: the button's gate already requires Face or Shape mode, and forcing one over
## the other would fight the user. A selection that is not cuttable yet does not block the open either --
## the panel's refusal line explains what is missing.
func open(z: bool) -> void:
	page_opening.emit(panel)
	_pick.clear()  # the cutter starts EMPTY on every open, a mode switch included
	_pick_seen = -1
	z_mode = z
	panel.set_mode(z)
	panel.set_min_area(float(Settings.get_int(SettingsKeys.SECTION_UI, _area_key(z),
		roundi((ShapeSubtract.Z_DEFAULT_AREA if z else ShapeSubtract.DEFAULT_AREA) * 1000.0))) / 1000.0)
	panel.visible = true
	_toolbar.set_subtract_pressed(true, z)  # unpresses the other of the pair
	refresh_preview()
	var picked := scope(z)
	DebugLog.line("[%s] open scope=%s faces=%d min_area=%s -> %s" % ["subtract-z" if z else "subtract",
		"all" if z and _scope.whole_asset_fallback() else "selection", picked.size(),
		DebugLog.num(panel.min_area()), OpScope.plan_outcome(plan)])
	DebugLog.verbose_line("[%s] scope=%s" % ["subtract-z" if z else "subtract", DebugLog.ids("f", picked)])


func close() -> void:
	if panel == null:
		return
	# Only disarm what this panel owns: the shell calls every closer and the ghost channel is shared with
	# Simplify, so an unconditional clear would wipe the ghost a sibling just armed.
	if panel.visible:
		_ctx.canvas.ghosts.clear()
		_pick.clear()
		_ctx.canvas.highlights.clear_target_faces()
	panel.visible = false
	_toolbar.set_subtract_pressed(false)
	plan = {}
	_replan.reset()
	z_mode = false



static func _area_key(z: bool) -> StringName:
	return SettingsKeys.UI_SUBTRACT_Z_MIN_AREA_MILLI if z else SettingsKeys.UI_SUBTRACT_MIN_AREA_MILLI

func cancel() -> void:
	var tag := "subtract-z" if z_mode else "subtract"
	close()
	DebugLog.line("[%s] cancel" % tag)


func _on_min_area_changed(area: float) -> void:
	refresh_preview()
	DebugLog.verbose_line("[%s] params min_area=%s -> %s" % ["subtract-z" if z_mode else "subtract",
		DebugLog.num(area), OpScope.plan_outcome(plan)])


## Collapses a burst of SelectionModel.changed emissions (one PER id in Shape mode, and a plan is a
## Clipper run per target face) into ONE deferred re-plan.
func queue_replan() -> void:
	if panel == null or not panel.visible:
		return
	_replan.queue()


## Re-plans and re-arms the ghost. ShapeSubtract.plan is PURE -- no document mutation, no history entry
## (SUBTRACT.md: why an additive ghost, not a document-clone preview).
func refresh_preview() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg() or panel == null or not panel.visible:
		return
	var picked := scope(z_mode)
	plan = _plan_for(picked)
	if z_mode:
		# No single cutter in Z mode -- the panel hides that row, so only the replaced count is named.
		var cz := ShapeSubtract.candidates_z(_ctx.doc, picked)
		panel.set_picks("", (cz["targets"] as Array).size(), _scope.whole_asset_fallback())
	else:
		var c := ShapeSubtract.candidates(_ctx.doc, _pick.target(), picked)
		panel.set_picks(OpScope.face_label(_ctx.doc, int(c["cutter"])), (c["targets"] as Array).size())
		panel.set_picking(_pick.is_picking())
		panel.set_pick_enabled(_scope.face_shape_mode())
		var shown: Array[int] = []
		shown.assign(c["cutters"])
		_ctx.canvas.highlights.set_target_faces(shown)  # the cutter's whole shape, green
	panel.set_report(plan)
	_arm_preview()


## The ONE place the two planners are chosen between, shared by the preview and Apply so the ghost and
## the commit can never come from different planners.
func _plan_for(picked: Array[int]) -> Dictionary:
	if z_mode:
		return ShapeSubtract.plan_z(_ctx.doc, picked, panel.min_area())
	return ShapeSubtract.plan(_ctx.doc, _pick.target(), picked, panel.min_area())


## One already-bridged ghost ring per planned region, tinted by its source face's fill, plus the hidden
## fids (every touched face, vanished ones included). The rings are sampled from the very subpaths Apply
## will mint, so the ghost shows the refit CURVE rather than the flat boolean output.
func _arm_preview() -> void:
	var faces: Array = plan.get("faces", [])
	if faces.is_empty():
		_ctx.canvas.ghosts.clear()
		return
	if z_mode:
		_arm_z_preview(faces)
		return
	var rings: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var hidden := PackedInt32Array()
	var outlines: Array[PackedVector2Array] = []
	for entry in faces:
		var fid: int = entry["fid"]
		hidden.append(fid)
		var f := _ctx.doc.faces.get_face(fid)
		if f == null:
			continue
		var outer_rings: Array[PackedVector2Array] = entry["outer_rings"]
		for i in outer_rings.size():
			var holes: Array[PackedVector2Array] = []
			holes.assign(entry["hole_rings"][i])
			rings.append(RegionBool.keyhole(RegionBool.make(outer_rings[i], holes)))
			colors.append(f.fill)
			outlines.append(outer_rings[i])
			outlines.append_array(holes)
	_ctx.canvas.ghosts.set_shape(rings, colors, hidden, outlines)


## Subtract Z's preview: each trimmed shape drawn OPAQUE at its own paint-order slot
## (`CanvasGhosts.set_in_place`, Simplify's channel) plus the edges the trim creates on top. Z promises the
## art renders identically, so the translucent overlay plain Subtract uses would show a picture the result
## never has. The outline is the plan's `cut_runs` only, open: tracing whole rings drew every kept side
## of the shape as blue lines across the art.
func _arm_z_preview(faces: Array) -> void:
	var meshes: Array[PackedVector2Array] = []
	var colors := PackedColorArray()
	var indices: Array[PackedInt32Array] = []
	var ring_fids := PackedInt32Array()
	var hidden := PackedInt32Array()
	var outlines: Array[PackedVector2Array] = []
	for entry in faces:
		var fid: int = entry["fid"]
		hidden.append(fid)
		var f := _ctx.doc.faces.get_face(fid)
		if f == null:
			continue
		var world := PackedVector2Array()
		var idx := PackedInt32Array()
		outlines.append_array(entry["cut_runs"] as Array[PackedVector2Array])
		var outer_rings: Array[PackedVector2Array] = entry["outer_rings"]
		for i in outer_rings.size():
			var holes: Array[PackedVector2Array] = []
			holes.assign(entry["hole_rings"][i])
			var filled := FillTriangulator.holed(outer_rings[i], holes)
			var offset := world.size()
			world.append_array(filled["world"])
			for k in (filled["idx"] as PackedInt32Array):
				idx.append(k + offset)
		if world.is_empty():
			continue  # vanished: hidden, nothing drawn in its place
		meshes.append(world)
		indices.append(idx)
		colors.append(f.gradient.to_gradient().sample(0.5) if f.gradient != null else f.fill)
		ring_fids.append(fid)
	_ctx.canvas.ghosts.set_in_place(meshes, colors, indices, ring_fids, hidden, outlines,
		PackedVector2Array(), PackedVector2Array(), true)


## Toolbar gate: Face or Shape mode with 1+ selected face that could take part (plain Subtract: the cutter
## is picked in the panel, so one shape to cut is enough; Subtract Z still wants 2). The cheap
## `eligible_count` is deliberate -- this runs on EVERY SelectionModel.changed emission; the finer legality
## stays in the panel's refusal line. Subtract Z is also live with nothing selected (whole-asset fallback).
func refresh_enabled() -> void:
	var active := _scope.face_shape_mode()
	_toolbar.set_subtract_enabled(
		active and ShapeSubtract.eligible_count(_ctx.doc, scope(false)) >= 1,
		(active or _scope.whole_asset_fallback()) and ShapeSubtract.eligible_count(_ctx.doc, scope(true)) >= 2)


## The faces Subtract plans over: the raw FACE selection -- or, for Subtract Z (`z`) with nothing selected
## at all, every face of the asset.
func scope(z: bool) -> Array[int]:
	if z and _scope.whole_asset_fallback():
		return _ctx.doc.faces.ids()
	return _ctx.selection.of_kind(SelectionModel.Kind.FACE)


## Whether this panel owns the pick: plain Subtract only -- Subtract Z has no single cutter, its cutter row
## is hidden and never arms.
func pick_open() -> bool:
	return panel != null and panel.visible and not z_mode


## The cutter row's Pick button. Arms only inside Face or Shape mode.
func on_pick_toggled(on: bool) -> void:
	_pick.set_picking(on and pick_open() and _scope.face_shape_mode())
	panel.set_picking(_pick.is_picking())


## The shared TargetPick changed while this panel owns it: mirror it and re-plan once per new cutter.
func on_pick_changed() -> void:
	if not pick_open():
		return
	panel.set_picking(_pick.is_picking())
	if _pick.target() != _pick_seen:
		_pick_seen = _pick.target()
		refresh_preview()


## One undo step. Re-runs plan() itself rather than trusting `plan` (a slider drag can beat the panel's
## debounce); the precondition check runs BEFORE begin_change(), which snapshots unconditionally, so a
## no-op Apply leaves no dead undo step.
func apply() -> void:
	await ShellBusy.run(self, "Subtract: working...", status_message, _apply_now)


func _apply_now() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	var z := z_mode
	var picked := scope(z)
	var whole := z and _scope.whole_asset_fallback()
	var p := _plan_for(picked)
	if not bool(p.get("changed", false)):
		var why: String = p.get("refusal", "")
		status_refusal.emit("Subtract: " + (why if not why.is_empty() else "nothing to subtract"))
		DebugLog.line("[%s] refused: %s" % ["subtract-z" if z else "subtract",
			why if not why.is_empty() else "nothing to subtract"])
		close()
		return
	var cutter: int = p["cutter"]
	var cutter_name := OpScope.face_label(_ctx.doc, cutter)
	var faces_touched := (p["faces"] as Array).size()
	# Z mode leaves the front-most picks standing -- keep them selected alongside the new regions.
	var survivors: Array[int] = []
	if z and not whole:
		for fid in picked:
			if not _plan_touches(p, fid):
				survivors.append(fid)
	# Close + disarm BEFORE the mutation: end_change() fires _after_model_change SYNCHRONOUSLY, and its own
	# re-plan hook would otherwise rebuild a ghost over the geometry just committed.
	close()
	_ctx.begin_change("Subtract Z" if z else "Subtract")
	var res := ShapeSubtract.apply(_ctx.doc, p)
	_ctx.end_change()
	var new_fids: Array = res["faces"]
	var vanished := int(res["vanished"])
	if new_fids.is_empty() and vanished == 0:
		return  # apply() rejected a stale plan -- end_change() already resynced, nothing to select
	# Only an area that really cut something becomes the sticky default (per mode: Z has its own floor).
	Settings.set_int(SettingsKeys.SECTION_UI, _area_key(z), roundi(panel.min_area() * 1000.0))
	if not whole:  # a whole-asset trim leaves the selection empty, so a re-run covers the asset again
		var to_select := new_fids.duplicate()
		for fid in survivors:
			if _ctx.doc.faces.has(fid):
				to_select.append(fid)
		_scope.select_shapes(to_select)
	var touched_fids: Array[int] = []
	for entry in (p["faces"] as Array):
		touched_fids.append(int(entry["fid"]))
	if z:
		DebugLog.line("[subtract-z] apply trimmed=%d regions=%d holes=%d merged=%d dropped=%d removed=%d kept_whole=%d junctions=%d min_area=%s scope=%s" % [
			faces_touched, new_fids.size(), int(p["holes"]), int(res.get("merged", 0)), int(p["discarded"]), vanished,
			int(p["kept_outline"]) + int(p["kept_complex"]), int(res.get("split", 0)),
			DebugLog.num(panel.min_area()), "all" if whole else "selection"])
		DebugLog.verbose_line("[subtract-z] in=%s out=%s" % [DebugLog.ids("f", touched_fids), DebugLog.ids("f", new_fids)])
		status_message.emit("Trimmed %d shape(s): %d region(s)" % [faces_touched, new_fids.size()])
		return
	DebugLog.line("[subtract] apply cutter=f%d targets=%d regions=%d holes=%d merged=%d dropped=%d removed=%d exact=%d flattened=%d junctions=%d min_area=%s" % [
		cutter, faces_touched, new_fids.size(), int(p["holes"]), int(res.get("merged", 0)),
		int(p["discarded"]), vanished, int(p["exact"]), int(p["flattened"]), int(res.get("split", 0)),
		DebugLog.num(panel.min_area())])
	DebugLog.verbose_line("[subtract] in=%s out=%s" % [DebugLog.ids("f", touched_fids), DebugLog.ids("f", new_fids)])
	status_message.emit("Subtracted '%s' from %d shape(s): %d region(s)" % [
		cutter_name, faces_touched, new_fids.size()])


## True when `fid` is one of the faces `p` replaces, i.e. will not survive Apply.
func _plan_touches(p: Dictionary, fid: int) -> bool:
	for entry in (p.get("faces", []) as Array):
		if int(entry["fid"]) == fid:
			return true
	return false
