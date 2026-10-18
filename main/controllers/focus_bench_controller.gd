class_name FocusBenchController
extends Node
## Focus Bench (.claude/docs/FOCUS_BENCH.md): walks the open grid asset in similarity clusters on a Before | After split.
## Owns the workspace that COVERS THE CANVAS PANEL while it is open, the `FocusSession` and the scratch clone behind After.
## The shell opens it (toolbar button), forwards keys while it is open (`handle_key`), hides / restores the toolbar on
## `opening` / `closed` and closes it on every document switch; this controller never reaches into the shell.
##
## Preview and commit share ONE pure pair (`FocusOps.plan` + `apply`): the preview runs it on the pristine clone and shows the
## clone as After (Simplify draws its plan as a ghost instead), Accept re-plans on the LIVE document inside one undo step.
## The live `doc.changed` (an Accept, an undo, a Layers-panel edit) re-snapshots the clone and re-syncs the session.

## Emitted before the workspace shows: the shell closes the dock pages, any armed pick and hides the toolbar.
signal opening
## Emitted after the workspace hid: the shell brings the toolbar back.
signal closed
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var bench: FocusBench
var session: FocusSession

var _ctx: ToolContext
var _svc: LayersService
var _doc: AssetDocument = null  ## the live document the bench opened on
var _cache := ShapeSimplify.Cache.new()
var _picking := false  ## a target / cutter pick is armed (the next Before click sets it)
var _hover_shape: int = -1  ## the shape under the Before cursor (-1 none), for the Ctrl cursor
var _adopt: Array[int] = []  ## shape ids a commit minted: they join the focus on the next resync
var _sync_timer := Timer.new()  # trailing debounce: a Paint drag changes the document every frame, a resync is a full re-snapshot
var _plan_call: CoalescedCall
var _last_plan: Dictionary = {}
var _gradient_before := GradientBaker.new()
var _gradient_after := GradientBaker.new()


## A burst of live changes resyncs once, this long after the last one.
const RESYNC_DELAY_SEC := 0.15


func _init() -> void:
	_sync_timer.one_shot = true
	_sync_timer.wait_time = RESYNC_DELAY_SEC
	_sync_timer.timeout.connect(_resync)
	add_child(_sync_timer)
	_plan_call = CoalescedCall.new(_replan)


## `host` is the stack the workspace covers (the canvas panel): it fills it and hides until `open`.
func attach_ui(host: Control, ctx: ToolContext, svc: LayersService, library: TextureLibrary, baker: TextureBaker,
		cell_px: int) -> void:
	_ctx = ctx
	_svc = svc
	bench = FocusBench.new()
	bench.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bench.visible = false
	host.add_child(bench)
	bench.before.set_gradient_baker(_gradient_before)
	bench.after.set_gradient_baker(_gradient_after)
	bench.before.set_texture_resolver(library, baker)
	bench.after.set_texture_resolver(library, baker)
	set_base_cell_px(cell_px)
	bench.prev_requested.connect(func() -> void: go_step(-1))
	bench.next_requested.connect(func() -> void: go_step(1))
	bench.finish_requested.connect(finish)
	bench.weight_changed.connect(_on_weight_changed)
	bench.dim_changed.connect(_on_dim_changed)
	bench.show_all_toggled.connect(func(_on: bool) -> void: _apply_dim())
	bench.tab_selected.connect(_on_tab_selected)
	bench.before.face_picked.connect(_on_face_picked)
	bench.before.hover_changed.connect(_on_before_hover)
	bench.before.face_pick_cancelled.connect(_on_pick_cancelled)
	bench.before.pointer_pressed.connect(_on_before_pressed)
	_wire_tabs()


func _wire_tabs() -> void:
	for t in FocusOps.TABS:
		var tab: FocusTab = bench.tabs[t]
		tab.params_changed.connect(_queue_plan)
		tab.apply_requested.connect(func() -> void: accept(t, FocusOps.Action.NONE))
		tab.reset_requested.connect(func() -> void: _on_reset(t))
		tab.operands_all.connect(func() -> void: _on_operands(t, true))
		tab.operands_none.connect(func() -> void: _on_operands(t, false))
		tab.pick_toggled.connect(_on_pick_toggled)
	var select_tab := bench.tabs[FocusOps.Tab.SELECT] as FocusSelectTab
	select_tab.move_requested.connect(func() -> void: accept(FocusOps.Tab.SELECT, FocusOps.Action.MOVE))
	select_tab.remove_requested.connect(func() -> void: accept(FocusOps.Tab.SELECT, FocusOps.Action.REMOVE))
	select_tab.marks_all_requested.connect(_on_marks_all)
	select_tab.marks_none_requested.connect(_on_marks_none)
	select_tab.small_changed.connect(_on_small_changed)
	select_tab.color_add_requested.connect(add_color)
	select_tab.same_color_requested.connect(add_same_color)
	(bench.tabs[FocusOps.Tab.BRIDGE] as FocusTargetTab).clear_corners_requested.connect(_on_clear_corners)
	(bench.tabs[FocusOps.Tab.OUTLINE] as FocusOutlineTab).expand_requested.connect(
		func() -> void: accept(FocusOps.Tab.OUTLINE, FocusOps.Action.EXPAND))


func is_open() -> bool:
	return bench != null and bench.visible


func set_base_cell_px(px: int) -> void:
	if bench == null:
		return
	bench.before.set_base_cell_px(float(px))
	bench.after.set_base_cell_px(float(px))


## "" when the bench can open on `doc`, else why not (the toolbar gate and `open` read the same rule).
static func refusal(doc: AssetDocument) -> String:
	if doc == null:
		return "no document"
	if doc.is_svg():
		return "Focus Bench needs a grid asset"
	if not FocusOrder.has_shapes(doc):
		return "Focus Bench needs at least one shape"
	return ""


# --- Open / close ---------------------------------------------------------------------------------------------

## Shows the workspace on the open document, starting at the cluster that holds the selection.
func open() -> void:
	if is_open():
		return
	var doc := _ctx.doc
	var why := refusal(doc)
	if not why.is_empty():
		status_refusal.emit("Focus Bench: " + why)
		DebugLog.line("[focus] refused: " + why)
		return
	opening.emit()
	_doc = doc
	session = FocusSession.new()
	var selected: Array[int] = _ctx.selection.of_kind(SelectionModel.Kind.FACE)
	session.build(_doc, selected)
	session.reclone(_doc)
	_cache = ShapeSimplify.Cache.new()
	_adopt = []
	_picking = false
	bench.before.set_document(_doc)
	bench.after.set_document(session.clone)
	bench.set_show_all(false)
	_apply_view_prefs()
	bench.visible = true
	bench.grab_focus()
	if not _doc.changed.is_connected(_on_live_changed):
		_doc.changed.connect(_on_live_changed)
	bench.select_tab(FocusOps.Tab.SELECT)
	_enter_step(true)
	DebugLog.line("[focus] open shapes=%d steps=%d start=%d" % [session.rows.size(), session.count(), session.step + 1])


func finish() -> void:
	if not is_open():
		return
	DebugLog.line("[focus] finish step=%d/%d" % [session.step + 1, session.count()])
	close()


## Hides the workspace and lets go of both documents (also the shell's hook on a document switch / Trace opening).
func close() -> void:
	if not is_open():
		return
	_plan_call.reset()
	_sync_timer.stop()
	if _doc != null and _doc.changed.is_connected(_on_live_changed):
		_doc.changed.disconnect(_on_live_changed)
	bench.visible = false
	FocusCursor.apply(FocusCursor.Kind.NONE)
	bench.before.set_face_pick_mode(false)
	bench.before.highlights.clear_target_faces()
	bench.before.highlights.clear_warn_faces()
	bench.before.clear_focus_dim()
	bench.after.clear_focus_dim()
	bench.after.ghosts.clear()
	bench.before.set_document(AssetDocument.new())  # let go of the live document (a hidden canvas must not keep listening)
	bench.after.set_document(AssetDocument.new())
	bench.selection.clear()
	session = null
	_doc = null
	_last_plan = {}
	_picking = false
	closed.emit()


func _apply_view_prefs() -> void:
	var grid := Settings.get_bool(SettingsKeys.SECTION_UI, SettingsKeys.UI_VIEW_SHOW_GRID, SettingsKeys.DEFAULT_VIEW_SHOW_GRID)
	for c: CanvasView in [bench.before, bench.after]:
		c.set_pref_grid(grid)
		c.set_pref_edges(false)
		c.set_pref_vertices(false)
		c.set_pref_curve_handles(false)
		c.set_pref_decimal_grid(false)
		c.set_pref_seams(false)
		c.guides.set_tile_grid(false, 1)


# --- Keyboard -------------------------------------------------------------------------------------------------

## Esc: backs out of an armed pick first, then leaves the bench.
func escape() -> void:
	if _picking:
		_set_picking(false)
	else:
		finish()


## Every key the shell does not route to a global action while the bench is open. True = consumed.
func handle_key(k: InputEventKey) -> bool:
	if not is_open():
		return false
	var plain: bool = not (k.ctrl_pressed or k.alt_pressed or k.meta_pressed or k.shift_pressed)
	match k.keycode:
		KEY_ESCAPE:
			escape()
		KEY_PAGEUP:
			go_step(-1)
		KEY_PAGEDOWN:
			go_step(1)
		KEY_1, KEY_2, KEY_3, KEY_4, KEY_5, KEY_6, KEY_7:
			if plain:
				bench.select_tab(FocusOps.TABS[k.keycode - KEY_1])
	return true


# --- Steps ----------------------------------------------------------------------------------------------------

## Moves `delta` clusters (skipping any whose shapes are all gone) and enters it. No-op past either end.
func go_step(delta: int) -> void:
	if not is_open() or delta == 0:
		return
	var i := session.step + signi(delta)
	while i >= 0 and i < session.count() and not _has_live(i):
		i += signi(delta)
	if i < 0 or i >= session.count():
		return
	session.step_to(i, _doc)
	_enter_step(true)
	DebugLog.line("[focus] step %d/%d shapes=%d" % [session.step + 1, session.count(), session.focus.size()])


func _has_live(i: int) -> bool:
	for id in session.clusters[i]["ids"]:
		if _doc.faces.has(int(id)):
			return true
	return false


func _has_step(delta: int) -> bool:
	var i := session.step + delta
	while i >= 0 and i < session.count():
		if _has_live(i):
			return true
		i += delta
	return false


## Everything that follows from the focus set changing wholesale (a new step, a weight change): dims, selection, framing.
func _enter_step(frame: bool) -> void:
	_cache = ShapeSimplify.Cache.new()
	_set_picking(false)
	_refresh_all()
	if frame:
		_frame_later()
	_mirror_selection()


func _frame_later() -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame
	await get_tree().process_frame
	if is_open() and not session.focus.is_empty():
		bench.frame(session.bbox())


## Puts the step's shapes on the live selection so the Paint column and the Layers panel act on them.
func _mirror_selection() -> void:
	if not is_open():
		return
	var faces := PackedInt32Array()
	var edges := PackedInt32Array()
	var verts := PackedInt32Array()
	for id in session.focus:
		var comp := TopologyQueries.shape_component(_doc, id)
		for f in comp["faces"]:
			faces.append(int(f))
		for e in comp["edges"]:
			edges.append(int(e))
		for v in comp["vertices"]:
			verts.append(int(v))
	_ctx.selection.select_sets(verts, edges, faces, PackedInt32Array())


# --- Refresh --------------------------------------------------------------------------------------------------

## Recomputes every derived view of the session and re-plans the preview (no clone restore beyond what a plan needs).
func _refresh_all() -> void:
	if not is_open():
		return
	_refresh_header()
	_refresh_before()
	_apply_dim()
	_refresh_select_tab()
	(bench.tabs[FocusOps.Tab.SELECT] as FocusSelectTab).set_layers(_doc, _focus_layers())
	_replan()


func _refresh_header() -> void:
	var n := session.count()
	var text := "Step %d / %d  -  %d shape(s)" % [session.step + 1, n, session.focus.size()]
	if session.focus.is_empty():
		text = "Step %d / %d  -  nothing left in this step" % [session.step + 1, n]
	bench.set_step(text, _has_step(-1), _has_step(1))


## Before: the operands of the current tab drawn as selected, the target green, the removal suggestions red, the pick mode.
func _refresh_before() -> void:
	var tab := bench.current_tab()
	var faces := PackedInt32Array()
	for f in FocusOps.faces_of(_doc, session.operands_of(tab)):
		faces.append(f)
	var verts := PackedInt32Array()
	for v in session.verts:
		verts.append(v)
	bench.selection.select_sets(verts, PackedInt32Array(), faces, PackedInt32Array())
	if FocusOps.needs_target(tab):
		var tgt := int(session.targets.get(tab, -1))
		bench.before.highlights.set_target_faces(FocusOps.faces_of(_doc, [tgt] as Array[int]) if tgt != -1 and _doc.faces.has(tgt) else ([] as Array[int]))
	else:
		bench.before.highlights.clear_target_faces()
	if tab == FocusOps.Tab.SELECT:
		bench.before.highlights.set_warn_faces(FocusOps.faces_of(_doc, session.marks))
	else:
		bench.before.highlights.clear_warn_faces()
	var bridge := tab == FocusOps.Tab.BRIDGE
	bench.before.set_pref_vertices(bridge)
	bench.before.set_face_pick_mode(not bridge or _picking)
	if bridge:
		(bench.tabs[tab] as FocusTargetTab).set_corners(session.verts.size())


## The distinct layers the step's shapes sit on (the Move destination starts on them).
func _focus_layers() -> Array[int]:
	var out: Array[int] = []
	for fid in session.focus:
		var f := _doc.faces.get_face(fid)
		if f != null and not out.has(f.layer):
			out.append(f.layer)
	return out


func _refresh_select_tab() -> void:
	var tab := bench.tabs[FocusOps.Tab.SELECT] as FocusSelectTab
	tab.set_small_count(session.marks.size(), session.focus.size())
	var entries: Array[Dictionary] = []
	var fill_rows: Array[Dictionary] = []
	for r in session.rows:
		fill_rows.append({"id": r["id"], "fill": r["color"]})
	for e in GridFilter.palette(fill_rows, tab.tolerance()):
		entries.append({"color": e["color"], "count": (e["ids"] as Array).size() if e.has("ids") else int(e.get("count", 0))})
	tab.set_palette(entries)


## The dim keeps the step's shapes fully visible on Before, and on After also every shape the preview minted.
func _apply_dim() -> void:
	if not is_open():
		return
	if bench.show_all():
		bench.before.clear_focus_dim()
		bench.after.clear_focus_dim()
		return
	var keep := session.keep_faces(_doc)
	bench.before.set_focus_dim(keep, bench.dim_alpha())
	var after_keep := keep.duplicate()
	for fid in session.clone.faces.ids():
		if not _doc.faces.has(fid):
			after_keep.append(fid)
	bench.after.set_focus_dim(after_keep, bench.dim_alpha())


# --- The preview ----------------------------------------------------------------------------------------------

func _queue_plan() -> void:
	_plan_call.queue()


## The request tab `tab` plans / commits with: its operands, picks and knobs.
func _request(tab: int, action: int) -> Dictionary:
	var req := FocusOps.request()
	var ops: Array[int] = session.operands_of(tab)
	if tab == FocusOps.Tab.SELECT and action == FocusOps.Action.REMOVE:
		ops = session.marks.duplicate()
	req["operands"] = ops
	req["target"] = int(session.targets.get(tab, -1))
	req["verts"] = session.verts.duplicate()
	req["action"] = action
	bench.tabs[tab].fill_request(req)
	return req


## Plans the current tab on the pristine clone and shows the result on After.
func _replan() -> void:
	if not is_open():
		return
	var tab := bench.current_tab()
	var clone := session.fresh_clone()
	bench.after.ghosts.clear()
	var p: Dictionary
	if tab == FocusOps.Tab.SELECT:
		if session.marks.is_empty():
			p = {"refusal": "", "guide": false, "info": "No shape is under the small-shape threshold", "changed": false, "tab": tab}
		else:
			p = FocusOps.plan(tab, clone, _request(tab, FocusOps.Action.REMOVE))
			if String(p["refusal"]).is_empty():
				p["info"] = "Preview: Remove deletes %d marked shape(s)" % session.marks.size()
	else:
		p = FocusOps.plan(tab, clone, _request(tab, FocusOps.Action.NONE), _cache if tab == FocusOps.Tab.SIMPLIFY else null)
	_last_plan = p
	if String(p.get("refusal", "")).is_empty() and bool(p.get("changed", false)):
		if int(p["kind"]) == FocusOps.Kind.GHOST:
			_arm_ghost(p["raw"])
		else:
			FocusOps.apply(clone, p)
			session.clone_dirty = true
	clone.emit_changed()
	_apply_dim()
	bench.tabs[tab].show_plan(p, session.operands_of(tab).size(), session.focus.size())
	_sync_tab_extras(tab)


## Simplify's plan already carries its in-place ghost arrays; After draws them over the pristine clone.
func _arm_ghost(raw: Dictionary) -> void:
	var rings: Array[PackedVector2Array] = raw.get("rings", [] as Array[PackedVector2Array])
	if rings.is_empty():
		return
	bench.after.ghosts.set_in_place(rings, raw["colors"], raw["indices"], raw["ring_fids"], raw["hidden"],
		raw["outlines"], raw["dots_smooth"], raw["dots_corner"])


func _sync_tab_extras(tab: int) -> void:
	if FocusOps.needs_target(tab):
		var tgt := int(session.targets.get(tab, -1))
		var f := _doc.faces.get_face(tgt) if tgt != -1 else null
		var label := ""
		if f != null:
			label = f.name if not f.name.is_empty() else "shape %d" % tgt
		bench.tabs[tab].set_target_text(label)
		bench.tabs[tab].set_pick_armed(_picking)


# --- Commit ---------------------------------------------------------------------------------------------------

## Accept: re-plans on the LIVE document, refuses before begin_change, and lands the effect as ONE undo step.
func accept(tab: int, action: int) -> void:
	if not is_open():
		return
	var req := _request(tab, action)
	var p := FocusOps.plan(tab, _doc, req)
	var why := String(p.get("refusal", ""))
	if why.is_empty() and not bool(p.get("changed", false)):
		why = "nothing to do"
	var name := FocusOps.tag(tab) + ("-" + _action_name(action) if action != FocusOps.Action.NONE else "")
	if not why.is_empty():
		status_refusal.emit("Focus %s: %s" % [FocusOps.title(tab), why])
		DebugLog.line("[focus] %s refused: %s" % [name, why])
		return
	_ctx.begin_change()
	var res := FocusOps.apply(_doc, p)
	if int(res["layer"]) != -1 and int(req["layer"]) in [LayerTargets.NEW_LAYER, LayerTargets.NEW_SUB_LAYER]:
		_svc.set_active(int(res["layer"]))
	_adopt.assign(res["select"])
	_ctx.end_change()
	var info := String(p.get("info", ""))
	status_message.emit("Focus %s: %s" % [FocusOps.title(tab), info])
	DebugLog.line("[focus] %s shapes=%d %s" % [name, (req["operands"] as Array).size(), info])


static func _action_name(action: int) -> String:
	match action:
		FocusOps.Action.MOVE: return "move"
		FocusOps.Action.REMOVE: return "remove"
		FocusOps.Action.EXPAND: return "expand"
	return ""


# --- Live document --------------------------------------------------------------------------------------------

func _on_live_changed() -> void:
	_sync_timer.start()


## The live document changed (an Accept, an undo, a Layers-panel edit): re-snapshot the clone, re-sync the session, refresh.
func _resync() -> void:
	if not is_open():
		return
	session.reclone(_doc)
	session.sync(_doc, _adopt)
	_adopt = []
	if session.focus.is_empty():
		if _has_step(1):
			go_step(1)
			return
		if _has_step(-1):
			go_step(-1)
			return
	_refresh_all()
	_mirror_selection()


# --- Header / tab handlers ------------------------------------------------------------------------------------

func _on_weight_changed(w: float) -> void:
	if not is_open():
		return
	session.weight = w
	session.build(_doc, session.focus.duplicate())
	_enter_step(true)
	DebugLog.line("[focus] weight colour=%.2f steps=%d" % [w, session.count()])


func _on_dim_changed(_alpha: float) -> void:
	if is_open():
		_apply_dim()


func _on_tab_selected(tab: int) -> void:
	if not is_open():
		return
	_set_picking(false)
	_update_cursor()
	_refresh_before()
	_replan()
	DebugLog.line("[focus] tab %s" % FocusOps.tag(tab))


func _on_reset(tab: int) -> void:
	session.set_all(tab)
	session.targets.erase(tab)
	if tab == FocusOps.Tab.BRIDGE:
		session.verts.clear()
	bench.tabs[tab].reset_knobs()
	_set_picking(false)
	_refresh_all()


func _on_operands(tab: int, all: bool) -> void:
	if all:
		session.set_all(tab)
	else:
		session.set_none(tab)
	_refresh_before()
	_queue_plan()


func _on_marks_all() -> void:
	session.recompute_marks()
	_refresh_before()
	_refresh_select_tab()
	_replan()


func _on_marks_none() -> void:
	session.marks.clear()
	_refresh_before()
	_refresh_select_tab()
	_replan()


func _on_small_changed(pct: float) -> void:
	session.small_pct = pct
	session.recompute_marks()
	_refresh_before()
	_refresh_select_tab()
	_queue_plan()


func _on_clear_corners() -> void:
	session.verts.clear()
	_refresh_before()
	_queue_plan()


## A colour chip: adds every visible shape of that colour (within `tol`) to the step.
func add_color(color: Color, tol: float) -> void:
	if not is_open():
		return
	var added := 0
	for r in session.rows:
		if ColorMetric.distance(r["color"], color) <= tol and not session.focus.has(int(r["id"])):
			session.toggle_focus(int(r["id"]))
			added += 1
	_after_focus_edit("color", added)


## "Same colour": adds every shape painted like one of the step's shapes.
func add_same_color(tol: float) -> void:
	if not is_open():
		return
	var colors: Array[Color] = []
	for id in session.focus:
		var row := FocusOrder.row_of(session.rows, id)
		if not row.is_empty():
			colors.append(row["color"])
	var added := 0
	for r in session.rows:
		if session.focus.has(int(r["id"])):
			continue
		for c in colors:
			if ColorMetric.distance(r["color"], c) <= tol:
				session.toggle_focus(int(r["id"]))
				added += 1
				break
	_after_focus_edit("same-colour", added)


func _after_focus_edit(what: String, added: int) -> void:
	_refresh_all()
	_mirror_selection()
	status_message.emit("Focus: %d shape(s) added" % added)
	DebugLog.line("[focus] add-%s added=%d focus=%d" % [what, added, session.focus.size()])
	if added > 0:
		_frame_later()


# --- Canvas picks ---------------------------------------------------------------------------------------------

func _set_picking(on: bool) -> void:
	_picking = on
	_update_cursor()
	if is_open():
		var tab := bench.current_tab()
		bench.before.set_face_pick_mode(tab != FocusOps.Tab.BRIDGE or on)
		for t in FocusOps.TABS:
			if FocusOps.needs_target(t):
				bench.tabs[t].set_pick_armed(on and t == tab)


func _on_pick_toggled(on: bool) -> void:
	_set_picking(on)


func _on_pick_cancelled() -> void:
	if _picking:
		_set_picking(false)


## A left press on a shape of the Before pane: sets the armed target, or toggles the shape in the tab's operands (Shift on the
## Select tab toggles its red mark; Ctrl adds / removes a shape of the step).
func _on_face_picked(fid: int) -> void:
	if not is_open():
		return
	var shape := CompoundOps.compound_primary(_doc, fid)
	var tab := bench.current_tab()
	if _picking:
		session.targets[tab] = shape
		_set_picking(false)
		DebugLog.line("[focus] pick %s shape=%d" % [FocusOps.tag(tab), shape])
		_refresh_before()
		_replan()
		return
	if Input.is_key_pressed(KEY_CTRL):
		session.toggle_focus(shape)
		_refresh_all()
		_mirror_selection()
		return
	if not session.focus.has(shape):
		status_refusal.emit("Focus: Ctrl+click adds a shape from outside this step")
		return
	if tab == FocusOps.Tab.SELECT and Input.is_key_pressed(KEY_SHIFT):
		session.toggle_mark(shape)
		_refresh_before()
		_refresh_select_tab()
		_queue_plan()
		return
	session.toggle_operand(tab, shape)
	_refresh_before()
	_queue_plan()


## The Before hover moved: remember the hovered shape and refresh the Ctrl cursor.
func _on_before_hover(kind: int, id: int) -> void:
	_hover_shape = CompoundOps.compound_primary(_doc, id) if kind == SelectionModel.Kind.FACE and _doc.faces.has(id) else -1
	_update_cursor()


## A Ctrl press / release changes the cursor without any mouse motion.
func _input(event: InputEvent) -> void:
	if is_open() and event is InputEventKey and (event as InputEventKey).keycode == KEY_CTRL:
		_update_cursor.call_deferred()


func _update_cursor() -> void:
	if not is_open():
		return
	FocusCursor.apply(FocusCursor.kind_for(Input.is_key_pressed(KEY_CTRL), _hover_shape, session.focus, _picking,
		bench.current_tab() == FocusOps.Tab.BRIDGE))


## Bridge: with no pick armed, a press toggles a corner of a shape of the step (`toggle_corner`).
func _on_before_pressed(_cell: Vector2i, _additive: bool) -> void:
	if not is_open() or bench.current_tab() != FocusOps.Tab.BRIDGE or _picking:
		return
	var hit := bench.before.pick_at_cursor_mode(Picker.MODE_VERTEX)
	if int(hit["kind"]) != SelectionModel.Kind.VERTEX:
		return
	toggle_corner(int(hit["id"]))


## Bridge corner `vid`: drops it when already picked, else adds it (max 4, and only a vertex of a shape of this step).
func toggle_corner(vid: int) -> void:
	if not is_open():
		return
	if session.verts.has(vid):
		session.verts.erase(vid)
	elif session.verts.size() >= 4:
		status_refusal.emit("Focus Bridge: 4 corners are picked; click one to drop it")
		return
	elif not FocusOps.vertices_of(_doc, session.focus).has(vid):
		status_refusal.emit("Focus Bridge: a corner must belong to a shape of this step")
		return
	else:
		session.verts.append(vid)
	_refresh_before()
	_queue_plan()


# --- Test seams -----------------------------------------------------------------------------------------------

func last_plan() -> Dictionary:
	return _last_plan


func is_picking() -> bool:
	return _picking


## Runs the queued re-plan / resync now (tests do not wait a frame).
func flush() -> void:
	_plan_call.reset()
	_sync_timer.stop()
	_resync()
