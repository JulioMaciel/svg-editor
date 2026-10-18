class_name SessionLogController
extends Node
## The editor side of the session log (.claude/docs/SESSION_LOG.md): the `>> ctx` context line, the Verbose-log `[sel]`
## selection trail, the Debug / Verbose toggles, and the status bar's "Log to Clipboard" report. Reads the document
## through `ToolContext` at call time.

## Compact tool / mode labels for `DebugLog.set_context`.
const _TOOL_ID_LABEL: Dictionary[int, String] = {
	ToolController.Id.EDIT: "EDIT", ToolController.Id.ADD: "ADD",
	ToolController.Id.GRADIENT: "GRADIENT",
	ToolController.Id.REFERENCE: "REFERENCE", ToolController.Id.LINE: "LINE",
	ToolController.Id.DUP_SCALE: "DUP_SCALE",
}
const _EDIT_MODE_LABEL: Dictionary[int, String] = {
	EditTool.Mode.VERTEX: "VERTEX", EditTool.Mode.EDGE: "EDGE", EditTool.Mode.FACE: "FACE",
	EditTool.Mode.SHAPE: "SHAPE", EditTool.Mode.CURVE: "CURVE", EditTool.Mode.LAYER: "LAYER", EditTool.Mode.OUTLINE: "OUTLINE",
}

var tools: ToolController  ## set by the shell's `_setup_tools`
var orphans: Dictionary = {"edges": [], "vertices": []}  ## the document's latest `OrphanScan`, pushed by the shell

var _ctx: ToolContext
var _saver: Autosaver
var _status: StatusBar
var _layers: LayersPanel
var _sel_trail := ""  # the last `[sel]` line written: repeats are skipped
var _sel_trail_queued := false  # coalesces a burst of selection changes into one `[sel]` line
var _sink: DebugLogSink  # engine errors -> the log; installed by the shell as its first act


func attach(ctx: ToolContext, saver: Autosaver, status: StatusBar, layers: LayersPanel) -> void:
	_ctx = ctx
	_saver = saver
	_status = status
	_layers = layers


func on_debug_log_changed(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_LOG_ENABLED, on)
	DebugLog.set_enabled(on)


## Logs the toggle itself (`[boot]`), so the log shows where a verbose window starts / ends, then re-logs the current
## selection even if unchanged.
func on_verbose_log_toggled(on: bool) -> void:
	Settings.set_bool(SettingsKeys.SECTION_DEBUG, SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED, on)
	DebugLog.set_verbose(on)
	DebugLog.line("[boot] verbose log %s" % ("ON" if on else "OFF"))
	_sel_trail = ""
	_log_trail()


func sync_context() -> void:
	DebugLog.set_context(_ctx.asset_key, _tool_context_label(), _ctx.active_layer)


## Selection changes arrive in bursts (a delete removes one id at a time, each emitting `changed`), so they log once,
## deferred. Free while verbose is off.
func queue_trail() -> void:
	if not DebugLog.is_verbose() or _sel_trail_queued:
		return
	_sel_trail_queued = true
	_flush_trail.call_deferred()


## "Log to Clipboard": puts a `SelectionReport` of the current selection on the OS clipboard for an AI agent. Flushes the
## pending save first so the agent reading the store sees what the editor shows. Logs `[clipboard] report <time>` plus
## the trail, or -- Verbose on -- the report's own rows, indented. No undo step.
func on_log_to_clipboard() -> void:
	var doc := _ctx.doc
	if doc == null:
		return
	_saver.flush()
	var info := SelectionReport.Info.new()
	info.time = Time.get_time_string_from_system()
	info.asset_key = _ctx.asset_key
	info.store_path = Settings.get_string(SettingsKeys.SECTION_EDITOR, SettingsKeys.EDITOR_STORE_PATH, SettingsKeys.DEFAULT_STORE_PATH)
	info.unsaved = _saver.dirty
	info.tool_label = _tool_context_label()
	info.edit_mode = _report_edit_mode()
	info.active_layer = _ctx.active_layer
	info.session_log = DebugLog.session_path()
	info.verbose = DebugLog.is_verbose()
	var text: String
	var summary: String
	var trail: String
	if doc.is_svg():
		text = SelectionReport.build_svg(doc, _ctx.svg_selection, info)
		summary = SelectionReport.svg_summary(_ctx.svg_selection)
		trail = SelectionReport.svg_trail(_ctx.svg_selection)
	else:
		info.panel_layer_ids = _layers.selected_layer_ids()
		info.orphan_vertices.assign(orphans.get("vertices", []) as Array)
		info.orphan_edges.assign(orphans.get("edges", []) as Array)
		text = SelectionReport.build(doc, _ctx.selection, info)
		summary = SelectionReport.summary(doc, _ctx.selection, info.panel_layer_ids)
		trail = SelectionReport.trail(doc, _ctx.selection, info.edit_mode, info.panel_layer_ids)
	DisplayServer.clipboard_set(text)
	_status.set_action_result("Selection log copied: %s" % summary)
	if not info.verbose:
		DebugLog.line("[clipboard] report %s %s" % [info.time, trail])
		return
	# The header line is dropped: asset / tool already sit on the log's own `>> ctx` line.
	DebugLog.line("[clipboard] report %s" % info.time)
	var rows := text.split("\n", false)
	for i in range(1, rows.size()):
		DebugLog.verbose_line("  " + rows[i])


func _flush_trail() -> void:
	_sel_trail_queued = false
	_log_trail()


## One compact `[sel]` line per actual change of what is selected (`SelectionReport.trail`'s id notation), so a reader of
## the log knows what each following action applied to.
func _log_trail() -> void:
	var doc := _ctx.doc
	if not DebugLog.is_verbose() or doc == null:
		return
	var t: String
	if doc.is_svg():
		t = SelectionReport.svg_trail(_ctx.svg_selection)
	else:
		var panel: Array[int] = []
		if _layers != null:
			panel = _layers.selected_layer_ids()
		t = SelectionReport.trail(doc, _ctx.selection, _report_edit_mode(), panel)
	var key := "%s|%s" % [_ctx.asset_key, t]  # ids are per asset: the same ids in another asset must re-log
	if key == _sel_trail:
		return
	_sel_trail = key
	DebugLog.verbose_line("[sel] " + t)


## The EditTool.Mode the report reads the selection in; -1 outside the Edit tool.
func _report_edit_mode() -> int:
	if tools == null or tools.active_id() != ToolController.Id.EDIT:
		return -1
	return tools.edit_mode()


func _tool_context_label() -> String:
	var id := tools.active_id()
	var label: String = _TOOL_ID_LABEL.get(id, "NONE")
	if id == ToolController.Id.EDIT:
		label += "/" + _EDIT_MODE_LABEL.get(tools.ui_edit_mode(), "?")
	elif id == ToolController.Id.ADD:
		label += "/" + ShapeTypes.label(tools.add_tool().shape_type).to_upper()
	return label


## Routes the engine's own errors / warnings into the session log (`DebugLogSink`). Idempotent.
func install_sink() -> void:
	if _sink != null:
		return
	_sink = DebugLogSink.new()
	OS.add_logger(_sink)


func _exit_tree() -> void:
	if _sink != null:
		OS.remove_logger(_sink)
		_sink = null


## A clean quit: a session whose log has no `[exit]` line ended in a crash or a kill.
func on_quit() -> void:
	DebugLog.line("[exit] clean")
