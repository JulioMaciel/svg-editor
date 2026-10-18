class_name SvgColorsController
extends Node
## The SVG toolbar's Colors page of the bottom ContextDock: suggests groups of shapes with
## near-identical FILL colours (SvgColorSuggest), lets the user check groups and pick a target colour
## each, then repaints every checked group at once -- one undo step per Repaint, none for a no-op.
## The scope is pinned at open ("selection if any, else all", like SvgFilterController); the hover /
## checked-set outline and Isolate are app-only view state and share CanvasView's SVG filter dim with
## the Filter page (the two are never open together). See .claude/docs/SVG_ASSETS.md "Similar Colors".

signal page_opening  ## the Filter page shares the dock's page slot -- the shell closes it
signal svg_changed  ## a repaint went through: the shell refreshes the SVG tree and status
signal status_message(text: String)
## A refusal or failure: same channel as status_message, drawn in the warning colour and held longer.
signal status_refusal(text: String)

var panel: SvgColorsPanel
var scope_ids := PackedInt32Array()
var scope_label := ""
var rows: Array[Dictionary] = []
var isolate := false
var _ctx: ToolContext
var _toolbar: ToolBar


func attach_ui(dock: ContextDock, toolbar: ToolBar, ctx: ToolContext) -> void:
	_ctx = ctx
	_toolbar = toolbar
	toolbar.svg_colors_toggled.connect(on_toggled)
	panel = SvgColorsPanel.new()
	panel.repaint_requested.connect(on_repaint_requested)
	panel.isolate_toggled.connect(_on_isolate_toggled)
	panel.close_requested.connect(_on_close_requested)
	panel.highlight_requested.connect(_on_highlight_requested)
	panel.visible = false
	dock.add_page(panel)


func on_toggled(on: bool, _at: Rect2) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		_toolbar.set_svg_colors_pressed(false)
		return
	if on:
		_open()
	else:
		if panel.visible:
			DebugLog.line("[svg-colors] close")
		close()


func close() -> void:
	panel.visible = false
	_toolbar.set_svg_colors_pressed(false)
	_ctx.canvas.svg_paint.clear_filter_dim()
	_ctx.canvas.svg_paint.clear_color_highlight()
	isolate = false
	scope_ids = PackedInt32Array()
	rows = []


## Re-stats the pinned scope after a real SVG model change while open, KEEPING the user's tolerance
## (SvgColorsPanel.set_rows re-clusters and rebuilds rows on its own).
func on_model_changed() -> void:
	if panel != null and panel.visible:
		_restat()
		panel.set_rows(rows)


## Repaints every checked group. `count_changes` runs BEFORE begin_change(): a no-op run must not
## leave a dead undo step.
func on_repaint_requested(assignments: Array[SvgColorSuggest.Assignment]) -> void:
	if _ctx.doc == null or not _ctx.doc.is_svg():
		return
	var n := SvgColorSuggest.count_changes(_ctx.doc.svg, assignments)
	if n == 0:
		status_refusal.emit("Repaint: nothing to change")
		DebugLog.line("[svg-colors] refused: nothing to change")
		return
	_ctx.begin_change()
	SvgColorSuggest.repaint(_ctx.doc.svg, assignments)
	_ctx.end_change()
	svg_changed.emit()
	status_message.emit("Repainted %d shape(s) in %d group(s)" % [n, assignments.size()])
	DebugLog.line("[svg-colors] repaint paths=%d groups=%d" % [n, assignments.size()])
	for a in assignments:
		DebugLog.verbose_line("[svg-colors] #%s <- %s" % [a.color.to_html(true), DebugLog.ids("n", Array(a.ids))])


func _open() -> void:
	page_opening.emit()
	var ids := _ctx.svg_selection.ids()
	var label := "selection" if not ids.is_empty() else "all"
	scope_ids = ids
	scope_label = label
	isolate = false
	_restat()
	panel.set_scope(rows, label)
	panel.visible = true
	DebugLog.line("[svg-colors] open scope=%s paths=%d" % [label, rows.size()])


func _on_close_requested() -> void:
	DebugLog.line("[svg-colors] close")
	close()


func _restat() -> void:
	rows = SvgFilter.stats(_ctx.doc.svg, scope_ids) if (_ctx.doc != null and _ctx.doc.is_svg()) else []


func _on_highlight_requested(ids: PackedInt32Array) -> void:
	_ctx.canvas.svg_paint.set_color_highlight(ids)


func _on_isolate_toggled(on: bool) -> void:
	DebugLog.line("[svg-colors] isolate=%s" % on)
	isolate = on
	_apply_isolate()


## Dims every pinned-scope row that is part of NO suggested group.
func _apply_isolate() -> void:
	if not isolate:
		_ctx.canvas.svg_paint.clear_filter_dim()
		return
	_ctx.canvas.svg_paint.set_filter_dim(FilterDim.outside(rows, panel.all_suggested_ids()))
