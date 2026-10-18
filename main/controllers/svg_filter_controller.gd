class_name SvgFilterController
extends Node
## The SVG toolbar's Filter page of the bottom ContextDock: narrows the SVG selection live from
## SvgFilterPanel's criteria. The scope is PINNED while the page is open (captured at open and on
## Re-scope / Reset), never re-derived from the live selection -- the filter's own select_many would
## collapse its own scope on the first criteria tick. Isolate dims the unmatched rows (app-only view
## state, no undo). Twin of GridFilterController. See .claude/docs/SVG_ASSETS.md "Filter".

signal page_opening  ## the Colors page shares the dock's page slot -- the shell closes it
signal selection_narrowed  ## the SVG selection was rewritten: the shell refreshes the tree and status

var panel: SvgFilterPanel
var scope_ids := PackedInt32Array()
var scope_label := ""
var rows: Array[Dictionary] = []
var isolate := false
var _open_scope_ids := PackedInt32Array()  ## the scope at OPEN time, untouched by Re-scope: what Reset restores
var _open_scope_label := ""
var _ctx: ToolContext
var _toolbar: ToolBar


func attach_ui(dock: ContextDock, toolbar: ToolBar, ctx: ToolContext) -> void:
	_ctx = ctx
	_toolbar = toolbar
	toolbar.svg_filter_toggled.connect(on_toggled)
	panel = SvgFilterPanel.new()
	panel.criteria_changed.connect(apply_criteria)
	panel.rescope_requested.connect(rescope)
	panel.reset_requested.connect(reset)
	panel.isolate_toggled.connect(_on_isolate_toggled)
	panel.close_requested.connect(_on_close_requested)
	panel.visible = false
	dock.add_page(panel)


func on_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		_toolbar.set_svg_filter_pressed(false)
		return
	if on:
		_open()
	else:
		if panel.visible:
			DebugLog.line("[svg-filter] close")
		close()


func close() -> void:
	panel.visible = false
	_toolbar.set_svg_filter_pressed(false)
	_ctx.canvas.svg_paint.clear_filter_dim()
	isolate = false
	scope_ids = PackedInt32Array()
	rows = []


## After a real SVG model change (tool edit, undo/redo): re-stat the pinned scope and re-apply the
## criteria the controls already hold -- they must not reset.
func on_model_changed() -> void:
	if panel != null and panel.visible:
		_restat()
		apply_criteria(panel.criteria())


## Narrows the pinned scope to the current matches (label "selection"): progressive drill-down.
func rescope() -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return
	_capture_scope(_ctx.svg_selection.ids(), "selection")
	DebugLog.line("[svg-filter] rescope paths=%d" % rows.size())


## Restores the scope captured when the page opened.
func reset() -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return
	_capture_scope(_open_scope_ids, _open_scope_label)
	DebugLog.line("[svg-filter] reset scope=%s paths=%d" % [_open_scope_label, rows.size()])


## Re-runs match_ids against the pinned scope and narrows the SVG selection to the result -- the same
## seam every other SVG dock/tool handler writes through, so Delete/Group/Colors act on a filtered set.
func apply_criteria(c: SvgFilter.Criteria) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return
	var matched := SvgFilter.match_ids(rows, c)
	_ctx.svg_selection.select_many(matched)
	selection_narrowed.emit()
	_ctx.canvas.queue_redraw()
	panel.set_match_count(matched.size(), rows.size())
	_apply_isolate(matched)
	DebugLog.verbose_line("[svg-filter] %s -> %d/%d" % [c.describe(), matched.size(), rows.size()])


func _open() -> void:
	page_opening.emit()
	var ids := _ctx.svg_selection.ids()
	var label := "selection" if not ids.is_empty() else "all"
	_open_scope_ids = ids
	_open_scope_label = label
	isolate = false
	_capture_scope(ids, label)
	panel.visible = true
	DebugLog.line("[svg-filter] open scope=%s paths=%d" % [label, rows.size()])


func _on_close_requested() -> void:
	DebugLog.line("[svg-filter] close")
	close()


## Pins a new scope, re-stats it and hands the panel a full reset (set_scope clears every control
## to "no constraint") -- the shared body behind open / Re-scope / Reset.
func _capture_scope(ids: PackedInt32Array, label: String) -> void:
	scope_ids = ids
	scope_label = label
	_restat()
	panel.set_scope(rows, label)
	apply_criteria(panel.criteria())


func _restat() -> void:
	rows = SvgFilter.stats(_ctx.doc.svg, scope_ids) if (_ctx.doc != null and _ctx.doc.is_svg()) else []


func _on_isolate_toggled(on: bool) -> void:
	DebugLog.line("[svg-filter] isolate=%s" % on)
	isolate = on
	_apply_isolate(_ctx.svg_selection.ids())  # the SVG selection already IS the current match set


func _apply_isolate(matched: PackedInt32Array) -> void:
	if not isolate:
		_ctx.canvas.svg_paint.clear_filter_dim()
		return
	_ctx.canvas.svg_paint.set_filter_dim(FilterDim.outside(rows, matched))
