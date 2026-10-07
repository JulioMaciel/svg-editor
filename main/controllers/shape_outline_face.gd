class_name ShapeOutlineFace
extends RefCounted
## The Shape face of the Outline page (.claude/docs/OUTLINE.md, SHAPE_OUTLINES.md): the live outline of the
## selected shapes and Lines -- width / colour / align / join / cap, Add, Remove, Expand to Shapes. Live drags
## go through `OutlineEditSession` (one undo step each). Owned by `OutlineController`, which decides when the
## face shows; everything shell-level goes up through it.

var panel: ShapeOutlinePanel
var edit: OutlineEditSession  ## live width/colour drag on the current selection's outline
var _page: OutlineController
var _ctx: ToolContext
var _color_popup: ColorEditPopup  ## a dedicated instance: the shell's `_color_popup` is wired to the layer colour-tag editor


func _init(page: OutlineController, ctx: ToolContext) -> void:
	_page = page
	_ctx = ctx


func attach_ui(dock: ContextDock) -> void:
	_color_popup = ColorEditPopup.new()
	_page.add_child(_color_popup)
	_color_popup.color_previewed.connect(on_color_previewed)
	_color_popup.color_committed.connect(on_color_committed)
	_color_popup.edit_cancelled.connect(on_color_edit_cancelled)
	edit = OutlineEditSession.new(_ctx)
	panel = ShapeOutlinePanel.new()
	push_scale()
	panel.set_width(_ctx.px_to_cells(_ctx.outline_default_width_px))
	panel.set_align(_ctx.outline_default_align)
	panel.set_join(_ctx.outline_default_join)
	panel.set_cap(_ctx.line_default_cap)
	panel.set_color(_ctx.outline_default_color)
	panel.width_previewed.connect(on_width_previewed)
	panel.width_committed.connect(on_width_committed)
	panel.align_picked.connect(on_align_picked)
	panel.join_picked.connect(on_join_picked)
	panel.cap_picked.connect(on_cap_picked)
	panel.color_swatch_pressed.connect(on_color_swatch_pressed)
	panel.add_requested.connect(add)
	panel.remove_requested.connect(remove)
	panel.expand_requested.connect(expand)
	panel.scope_picked.connect(_page.on_scope_picked)
	panel.close_requested.connect(_page.on_close_requested)
	panel.visible = false  # only shown while the Edit tool is in Outline mode
	dock.add_page(panel)


func show_face() -> void:
	panel.visible = true
	resync_edit()
	sync_panel()


func hide_face() -> void:
	edit.flush()
	panel.visible = false


## The candidate faces the selection would outline -- shared by every handler and the panel's button state so
## the panel can never act on a face the op would refuse (a Shape Component instance).
func targets() -> Array[int]:
	return TopologyOps.outline_candidate_faces(_ctx.doc, _ctx.selection.of_kind(SelectionModel.Kind.FACE))


func line_targets() -> Array[int]:
	return TopologyOps.outline_candidate_lines(_ctx.doc, _ctx.selection.of_kind(SelectionModel.Kind.LINE))


## `[outline] <what> faces=N lines=M`; the verbose line carries the id lists (SESSION_LOG.md "Line style").
func log_line(what: String) -> void:
	var faces := targets()
	var lines := line_targets()
	DebugLog.line("[outline] %s faces=%d lines=%d" % [what, faces.size(), lines.size()])
	DebugLog.verbose_line("[outline] f=%s ln=%s" % [DebugLog.ids("f", faces), DebugLog.ids("ln", lines)])


## Commits whatever was live-previewed on the OLD selection (finalizing any in-flight drag), then begins a
## fresh session over the NEW selection's eligible faces AND lines.
func resync_edit() -> void:
	edit.flush()
	edit.begin(targets(), line_targets())


func on_width_previewed(w: float) -> void:
	edit.preview_width(w)


## `w` is in grid CELLS (the panel shows pixels). The sticky default is kept in export pixels and moves only for
## a real edit: a focus-out on an untouched spin emits this too, and a 0 (an outline being switched off) must
## never become the width the next fresh outline starts at.
func on_width_committed(w: float) -> void:
	if w > 0.0 and (not edit.active() or edit.width_edit_pending()):
		var px := w * float(_ctx.doc.px_per_cell)
		_ctx.outline_default_width_px = px
		_ctx.line_default_width_px = px
		Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_OUTLINE_DEFAULT_WIDTH_PX_MILLI, roundi(px * 1000.0))
		Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_WIDTH_PX_MILLI, roundi(px * 1000.0))
	edit.commit_width(w)
	log_line("width=%s" % DebugLog.num(w))
	resync_edit()
	sync_panel()


func on_color_swatch_pressed(at: Vector2) -> void:
	_color_popup.edit(edit.seed_color(), at)


func on_color_previewed(c: Color) -> void:
	edit.preview_color(c)


func on_color_committed(c: Color) -> void:
	_ctx.outline_default_color = c
	_ctx.line_default_color = c
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_OUTLINE_DEFAULT_COLOR, c)
	Settings.set_color(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_COLOR, c)
	edit.commit_color(c)
	log_line("color=#%s" % c.to_html(true))
	resync_edit()
	sync_panel()


func on_color_edit_cancelled() -> void:
	edit.cancel()
	DebugLog.line("[outline] color cancel")
	resync_edit()
	sync_panel()


## One click applies to every eligible face AND becomes the sticky default. A read-only pre-check runs before
## begin_change() so re-clicking the align a selection already shares, or clicking with nothing selected,
## pushes no undo step. A face with no outline has no alignment to change (its first band takes the sticky
## default), so a selection of only those moves just the default.
func on_align_picked(align: int) -> void:
	_ctx.outline_default_align = align
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_OUTLINE_DEFAULT_ALIGN, align)
	var face_ids := targets()
	if TopologyOps.any_face_of_other_outline_align(_ctx.doc, face_ids, align):
		_ctx.begin_change()
		for fid in face_ids:
			_ctx.doc.faces.set_outline_align(fid, align)
		_ctx.end_change()
		log_line("align=%s" % DebugLog.enum_name(FaceData.OutlineAlign.keys(), align))
	sync_panel()


## Join is shared by a face's closed outline and a Line's open one (both use FaceData.OutlineJoin).
func on_join_picked(join: int) -> void:
	_ctx.outline_default_join = join
	_ctx.line_default_join = join
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_OUTLINE_DEFAULT_JOIN, join)
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_JOIN, join)
	var face_ids := targets()
	var line_ids := line_targets()
	if TopologyOps.any_face_of_other_outline_join(_ctx.doc, face_ids, join) or TopologyOps.any_line_of_other_outline_join(_ctx.doc, line_ids, join):
		_ctx.begin_change()
		for fid in face_ids:
			_ctx.doc.faces.set_outline_join(fid, join)
		for lid in line_ids:
			_ctx.doc.lines.set_outline_join(lid, join)
		_ctx.end_change()
		log_line("join=%s" % DebugLog.enum_name(FaceData.OutlineJoin.keys(), join))
	sync_panel()


## Cap is Line-only (a face's closed outline never has one).
func on_cap_picked(cap: int) -> void:
	_ctx.line_default_cap = cap
	Settings.set_int(SettingsKeys.SECTION_UI, SettingsKeys.UI_LINE_DEFAULT_CAP, cap)
	var line_ids := line_targets()
	if TopologyOps.any_line_of_other_outline_cap(_ctx.doc, line_ids, cap):
		_ctx.begin_change()
		for lid in line_ids:
			_ctx.doc.lines.set_outline_cap(lid, cap)
		_ctx.end_change()
		log_line("cap=%s" % DebugLog.enum_name(LineData.LineCap.keys(), cap))
	sync_panel()


## Face targets only: an unoutlined Line is invisible everywhere, so `sync_panel` keeps Remove disabled whenever
## a Line is among the targets (deleting the Line is its "remove"). Pre-checked, so a no-op pushes no undo step.
func remove() -> void:
	var face_ids := targets()
	if not TopologyOps.any_face_has_outline(_ctx.doc, face_ids):
		return
	_ctx.begin_change()
	for fid in face_ids:
		_ctx.doc.faces.clear_outline(fid)
	_ctx.end_change()
	resync_edit()
	sync_panel()
	log_line("remove")


## The width (cells) a fresh outline starts at: the sticky default in export pixels, or the factory one when a
## stored 0 would give an invisible outline.
func _stamp_width() -> float:
	if _ctx.outline_default_width_px > 0.0:
		return _ctx.px_to_cells(_ctx.outline_default_width_px)
	return _ctx.px_to_cells(float(SettingsKeys.DEFAULT_OUTLINE_DEFAULT_WIDTH_PX_MILLI) / 1000.0)


## One face's fresh outline: the sticky width / colour / align / join.
func _stamp(fid: int) -> void:
	_ctx.doc.faces.set_outline(fid, _stamp_width(), _ctx.outline_default_color, _ctx.outline_default_align,
		_ctx.outline_default_join)


## Every eligible selected face without an outline gets the sticky one. Refuses BEFORE begin_change(); one undo step.
func add() -> void:
	var bare: Array[int] = []
	for fid in targets():
		if not _ctx.doc.faces.get_face(fid).has_outline():
			bare.append(fid)
	if bare.is_empty():
		return
	edit.flush()
	_ctx.begin_change()
	for fid in bare:
		_stamp(fid)
	_ctx.end_change()
	resync_edit()
	sync_panel()
	log_line("add")


## Every selected OUTSIDE outline becomes an ordinary solid shape directly behind its parent (`OutlineExpand`) and
## the outline is cleared. Planned BEFORE begin_change(): a refusal pushes no step; a job that cannot run is
## skipped and named in the status line, the rest apply as ONE undo step, and the new shapes come up selected.
func expand() -> void:
	var face_ids := targets()
	var p := OutlineExpand.plan(_ctx.doc, face_ids)
	var why: String = p["refusal"]
	if not why.is_empty():
		_page.status_message.emit("Expand to Shapes: " + why)
		DebugLog.line("[outline] expand refused: %s" % why)
		return
	edit.flush()
	_ctx.begin_change()
	var made := OutlineExpand.apply(_ctx.doc, p)
	_ctx.end_change()
	var sets := OutlineSilhouette.result_sets(_ctx.doc, made)
	_ctx.selection.select_sets(sets["vertices"], sets["edges"], sets["faces"], PackedInt32Array())
	resync_edit()
	sync_panel()
	_page.layers_refresh_requested.emit()
	DebugLog.line("[outline] expand shapes=%d out=%d" % [(p["jobs"] as Array).size(), made.size()])
	DebugLog.verbose_line("[outline] in=%s out=%s" % [DebugLog.ids("f", face_ids), DebugLog.ids("f", made)])
	var done := "Expand to Shapes: %d outline%s expanded" % [made.size(), "" if made.size() == 1 else "s"]
	var notes: Array[String] = []
	for reason: String in p["skipped"]:
		notes.append("skipped (%s)" % reason)
	if bool(p["translucent"]):
		notes.append("a see-through shape or outline now shows the outline behind it")
	_page.status_message.emit(done if notes.is_empty() else "%s; %s" % [done, "; ".join(notes)])


## Layers shape-row menu "Add Outline" / "Remove Outline" on whole SHAPES (every member of a compound, so
## CompoundOutline groups them): one undo step, re-filtered through the shared TopologyOps.outline_*_targets
## predicates and refused before begin_change().
func on_shapes_outline(seed_ids: Array[int], on: bool) -> void:
	var seeds := TopologyOps.outline_add_targets(_ctx.doc, seed_ids) if on else TopologyOps.outline_remove_targets(_ctx.doc, seed_ids)
	if seeds.is_empty():
		return
	var faces: Array[int] = []
	for seed_id in seeds:
		faces.append_array(TopologyOps.outline_members(_ctx.doc, seed_id))
	edit.flush()
	_ctx.begin_change()
	for fid in faces:
		if on:
			_stamp(fid)
		else:
			_ctx.doc.faces.clear_outline(fid)
	_ctx.end_change()
	resync_edit()
	sync_panel()
	_page.layers_refresh_requested.emit()
	DebugLog.line("[outline] %s shapes=%d" % ["add" if on else "remove", seeds.size()])
	DebugLog.verbose_line("[outline] in=%s" % DebugLog.ids("f", seeds))


func on_shape_outline_requested(seed_id: int, on: bool) -> void:
	on_shapes_outline([seed_id], on)


## Tells the page how many export pixels one grid cell is: its width spin shows pixels while a face stores
## cells. Cheap (a no-op rescale when nothing changed), so every sync pushes it.
func push_scale() -> void:
	if panel != null and _ctx.doc != null:
		panel.set_px_per_cell(float(_ctx.doc.px_per_cell))


## Pushes width / align / join / colour / Add / Remove / Expand state from ground truth: the value(s) the selected
## eligible faces share (mixed leaves align / join un-pressed), or -- with nothing outlined -- the sticky defaults,
## so the panel always shows either what IS or what is about to be. The parameter fields edit only while the
## selection carries an outline; Add Outline is how one starts.
func sync_panel() -> void:
	if panel == null:
		return
	push_scale()
	if not panel.visible:
		return
	var doc := _ctx.doc
	var face_ids := targets()
	var line_ids := line_targets()
	var has_outline := TopologyOps.any_face_has_outline(doc, face_ids)
	for lid in line_ids:
		if doc.lines.get_line(lid).has_outline():
			has_outline = true
	panel.set_editable(has_outline)
	if not has_outline:
		panel.set_width(_ctx.px_to_cells(_ctx.outline_default_width_px))
		panel.set_align(_ctx.outline_default_align)
		panel.set_join(_ctx.outline_default_join)
		panel.set_cap(_ctx.line_default_cap)
		panel.set_color(_ctx.outline_default_color)
	else:
		panel.set_width(edit.seed_width())
		panel.set_align(TopologyOps.common_outline_align(doc, face_ids, _ctx.outline_default_align) if not face_ids.is_empty() else _ctx.outline_default_align)
		panel.set_join(_common_join_across(face_ids, line_ids))
		panel.set_cap(TopologyOps.common_line_outline_cap(doc, line_ids) if not line_ids.is_empty() else _ctx.line_default_cap)
		panel.set_color(edit.seed_color())
	# ALIGN means nothing for an open path, CAP means nothing for a closed one: a mixed selection disables both.
	panel.set_align_enabled(line_ids.is_empty())
	panel.set_cap_enabled(face_ids.is_empty())
	panel.set_remove_enabled(line_ids.is_empty() and TopologyOps.any_face_has_outline(doc, face_ids))
	panel.set_add_enabled(TopologyOps.any_face_without_outline(doc, face_ids))
	var expand_why := OutlineExpand.refusal(doc, face_ids)
	panel.set_expand_state(expand_why.is_empty(),
		"Turns each selected Outside outline into an ordinary shape behind its parent" if expand_why.is_empty() else expand_why)
	var acting_on: Array[String] = []
	if not face_ids.is_empty():
		acting_on.append("%d shape%s" % [face_ids.size(), "" if face_ids.size() == 1 else "s"])
	if not line_ids.is_empty():
		acting_on.append("%d Line%s" % [line_ids.size(), "" if line_ids.size() == 1 else "s"])
	panel.set_context(", ".join(acting_on) if not acting_on.is_empty() else "nothing selected")
	if not has_outline:
		panel.set_report("Select a shape that has an outline to edit it" if acting_on.is_empty()
			else "No outline on the selection yet -- Add Outline starts one", false)
	else:
		panel.set_report("" if face_ids.is_empty() else expand_why, true)


## What the whole target set agrees on for the JOIN row; a face / line DISAGREEMENT reads as mixed (-1).
func _common_join_across(face_ids: Array[int], line_ids: Array[int]) -> int:
	var doc := _ctx.doc
	if face_ids.is_empty():
		return TopologyOps.common_line_outline_join(doc, line_ids)
	if line_ids.is_empty():
		return TopologyOps.common_outline_join(doc, face_ids)
	var face_join := TopologyOps.common_outline_join(doc, face_ids)
	var line_join := TopologyOps.common_line_outline_join(doc, line_ids)
	return face_join if face_join != -1 and face_join == line_join else -1
