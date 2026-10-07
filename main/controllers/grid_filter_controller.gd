class_name GridFilterController
extends Node
## The grid toolbar's Filter page of the bottom ContextDock: narrows the selection's FACE bucket live
## from GridFilterPanel's criteria. User-HELD (like the SVG Filter / Colors pair), not tool-scoped; one
## of the mutually exclusive op pages (`page_opening` -> the shell's `_close_op_pages`). The scope is
## PINNED while open (see SvgFilterController); a selection change pushes no history and Isolate is
## app-only view state. See .claude/docs/FILTER.md.

signal page_opening(panel: Control)  ## the shell closes every other op page
signal edit_mode_requested(mode: int)
signal layers_refresh_requested

var panel: GridFilterPanel
var layers: LayersPanel  ## assigned by the shell once the Layers panel exists
var scope_ids := PackedInt32Array()
var scope_label := ""
var rows: Array[Dictionary] = []
var isolate := false
var _open_scope_ids := PackedInt32Array()
var _open_scope_label := ""
var _ctx: ToolContext
var _toolbar: ToolBar


func attach_ui(dock: ContextDock, toolbar: ToolBar, ctx: ToolContext) -> void:
	_ctx = ctx
	_toolbar = toolbar
	toolbar.grid_filter_toggled.connect(on_toggled)
	panel = GridFilterPanel.new()
	panel.criteria_changed.connect(apply_criteria)
	panel.rescope_requested.connect(rescope)
	panel.reset_requested.connect(reset)
	panel.isolate_toggled.connect(_on_isolate_toggled)
	panel.close_requested.connect(_on_close_requested)
	panel.visible = false
	dock.add_page(panel)


func on_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		_toolbar.set_grid_filter_pressed(false)
		return
	if on:
		open()
	else:
		if panel.visible:
			DebugLog.line("[filter] close")
		close()


func open() -> void:
	page_opening.emit(panel)
	var ids := PackedInt32Array(_ctx.selection.of_kind(SelectionModel.Kind.FACE))
	var label := "selection" if not ids.is_empty() else "all"
	_open_scope_ids = ids
	_open_scope_label = label
	isolate = false
	# Matches write FACE ids into the selection -- Face mode makes the result immediately paintable /
	# nudgeable. Set once here, not on every criteria tick: a later mode change is left alone.
	edit_mode_requested.emit(EditTool.Mode.FACE)
	_capture_scope(ids, label)
	panel.visible = true
	DebugLog.line("[filter] open scope=%s faces=%d" % [label, rows.size()])


func close() -> void:
	panel.visible = false
	_toolbar.set_grid_filter_pressed(false)
	_ctx.canvas.clear_face_filter_dim()
	isolate = false
	scope_ids = PackedInt32Array()
	rows = []


## After a real model change while open: re-stat the pinned scope (a deleted id just stops matching)
## and re-apply the criteria the controls already hold -- they must not reset.
func on_model_changed() -> void:
	if panel != null and panel.visible:
		_restat()
		apply_criteria(panel.criteria())


## Narrows the pinned scope to the current matches (label "selection"): progressive drill-down.
func rescope() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	_capture_scope(PackedInt32Array(_ctx.selection.of_kind(SelectionModel.Kind.FACE)), "selection")
	DebugLog.line("[filter] rescope faces=%d" % rows.size())


## Restores the scope captured when the page opened.
func reset() -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	_capture_scope(_open_scope_ids, _open_scope_label)
	DebugLog.line("[filter] reset scope=%s faces=%d" % [_open_scope_label, rows.size()])


## Re-runs match_ids against the pinned scope and narrows the FACE bucket via the single-emit
## select_many. Deliberately no full Layers rebuild per tick (wasteful and janky on a big asset while
## probing criteria): the panel is reconciled directly with `update_selection`, which frees no Controls
## and so can run even while a filter chip/slider still holds the mouse (the deferred selection-changed
## refresh waits that out). A match on a collapsed layer is beyond its cheap path: one rebuild, which
## expands the matched layers, then reconcile again.
func apply_criteria(c: GridFilter.Criteria) -> void:
	if _ctx.doc == null or _ctx.doc.is_svg():
		return
	var matched := GridFilter.match_ids(rows, c)
	_ctx.selection.select_many(SelectionModel.Kind.FACE, matched)
	var matched_faces: Array[int] = []
	for id in matched:
		matched_faces.append(id)
	if not layers.update_selection(matched_faces, [], [], []):
		layers_refresh_requested.emit()
		layers.update_selection(matched_faces, [], [], [])
	_ctx.canvas.queue_redraw()
	panel.set_match_count(matched.size(), rows.size())
	_apply_isolate(matched)
	DebugLog.verbose_line("[filter] %s -> %d/%d" % [c.describe(), matched.size(), rows.size()])  # the matched ids reach the log via the `[sel]` trail


func _on_close_requested() -> void:
	DebugLog.line("[filter] close")
	close()


## Pins a new scope, re-stats it and hands the panel a full reset -- the shared body behind open /
## Re-scope / Reset.
func _capture_scope(ids: PackedInt32Array, label: String) -> void:
	scope_ids = ids
	scope_label = label
	_restat()
	panel.set_scope(rows, label)
	apply_criteria(panel.criteria())


func _restat() -> void:
	rows = GridFilter.stats(_ctx.doc, scope_ids) if (_ctx.doc != null and not _ctx.doc.is_svg()) else []


func _on_isolate_toggled(on: bool) -> void:
	DebugLog.line("[filter] isolate=%s" % on)
	isolate = on
	_apply_isolate(PackedInt32Array(_ctx.selection.of_kind(SelectionModel.Kind.FACE)))  # the FACE bucket already IS the match set


func _apply_isolate(matched: PackedInt32Array) -> void:
	if not isolate:
		_ctx.canvas.clear_face_filter_dim()
		return
	_ctx.canvas.set_face_filter_dim(FilterDim.outside(rows, matched))
