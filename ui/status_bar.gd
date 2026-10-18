class_name StatusBar
extends PanelContainer
## Bottom status strip: cursor cell, zoom %, selection count, active layer, model size (layers/
## sub-layers/shapes or SVG node counts), canvas size. Pure display — the shell pushes updates via
## the set_* methods.

signal export_requested  ## the pending-export pill button was clicked
signal verbose_log_toggled(on: bool)  ## the "Verbose log" checkbox changed
signal log_to_clipboard_requested  ## the "Log to Clipboard" button was clicked

var _cursor := Label.new()
var _zoom := Label.new()
var _selection := Label.new()
var _layer := Label.new()
var _counts := Label.new()
var _canvas := Label.new()
var _reference := Label.new()
var _tiling := Label.new()
var _export := Label.new()
var _export_btn := Button.new()
var _export_progress := ProgressBar.new()
var _verbose_log := CheckButton.new()
var _log_to_clipboard := Button.new()
var _action_result := Label.new()
var _busy := Label.new()  ## "processing" pill: the label of a long synchronous op (`ShellBusy`), hidden otherwise
## Guards set_action_result's auto-clear timer: bumped on every call, so a stale timer from an
## earlier message can never wipe out a newer one that arrived before it fired.
var _action_result_token := 0


func _ready() -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 18)
	add_child(hb)
	hb.add_child(_cursor)
	hb.add_child(_zoom)
	hb.add_child(_selection)
	hb.add_child(_layer)
	hb.add_child(_counts)
	hb.add_child(_canvas)
	hb.add_child(_reference)
	hb.add_child(_tiling)
	hb.add_child(_export)
	_export.mouse_filter = Control.MOUSE_FILTER_STOP  # a Label ignores the mouse by default; the FAILED reason is a tooltip
	hb.add_child(_export_btn)
	hb.add_child(_export_progress)
	hb.add_child(_verbose_log)
	hb.add_child(_log_to_clipboard)
	hb.add_child(_busy)
	hb.add_child(_action_result)
	_busy.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
	_busy.hide()
	_setup_export_btn()
	_setup_export_progress()
	_setup_verbose_log()
	_setup_log_to_clipboard()
	_action_result.add_theme_color_override(&"font_color", ThemeProvider.COLOR_ACCENT)
	set_cursor_point(Vector2.ZERO)
	set_zoom(1.0)
	set_selection_text("0")
	set_active_layer("")
	set_model_counts("")
	set_canvas_size(Vector2i.ZERO)
	set_reference_size(Vector2.ZERO)
	set_tiling(false)


## Camouflaged button, shown in place of the "export ✓ <time>" label while changes are queued but
## not yet baked (see set_export_pending) — click runs the export now. This is the ONLY way an
## export happens besides Ctrl+E: there is no automatic background export anymore. Deliberately
## blends into the status bar rather than calling attention to itself.
func _setup_export_btn() -> void:
	_export_btn.text = "changes not exported yet"
	_export_btn.focus_mode = Control.FOCUS_NONE
	_export_btn.pressed.connect(func() -> void: export_requested.emit())
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color.TRANSPARENT
	normal.content_margin_left = 0.0
	normal.content_margin_right = 0.0
	normal.content_margin_top = 0.0
	normal.content_margin_bottom = 0.0
	var hover: StyleBoxFlat = normal.duplicate()
	hover.bg_color = Color(1.0, 1.0, 1.0, 0.06)
	hover.set_corner_radius_all(4)
	_export_btn.add_theme_stylebox_override(&"normal", normal)
	_export_btn.add_theme_stylebox_override(&"hover", hover)
	_export_btn.add_theme_stylebox_override(&"pressed", hover)
	_export_btn.add_theme_stylebox_override(&"focus", normal)
	_export_btn.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	_export_btn.add_theme_color_override(&"font_color_hover", ThemeProvider.COLOR_TEXT)
	_export_btn.hide()


## Thin inline bar shown in place of both the pill and the passive label while a batch export is
## actually running (see set_export_running) — AtlasExportCoordinator.run_export now yields to the
## main loop and parallelizes its heavy per-asset bake across worker threads instead of running as
## one uninterrupted synchronous call, so this can update live instead of the UI just freezing for
## the batch's duration.
func _setup_export_progress() -> void:
	_export_progress.custom_minimum_size = Vector2(120, 0)
	_export_progress.min_value = 0.0
	_export_progress.max_value = 1.0
	_export_progress.value = 0.0
	_export_progress.show_percentage = false
	var fg := StyleBoxFlat.new()
	fg.bg_color = ThemeProvider.COLOR_ACCENT
	fg.set_corner_radius_all(3)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1.0, 1.0, 1.0, 0.08)
	bg.set_corner_radius_all(3)
	_export_progress.add_theme_stylebox_override(&"fill", fg)
	_export_progress.add_theme_stylebox_override(&"background", bg)
	_export_progress.hide()


## Toggled by editor_shell right around its `AtlasExportCoordinator.run_export` await — shows/hides
## the progress bar in place of the pill/label pair so the batch can't be re-triggered mid-run and
## the user sees it's actually working. `set_export_progress` drives the bar's fill while this is on.
func set_export_running(running: bool) -> void:
	if running:
		_export_btn.hide()
		_export.hide()
		_export_progress.value = 0.0
		_export_progress.show()
	else:
		_export_progress.hide()


## `total <= 0` (an empty store — nothing to bake) reads as an instantly-full bar rather than
## dividing by zero.
func set_export_progress(done: int, total: int) -> void:
	if total <= 0:
		_export_progress.max_value = 1.0
		_export_progress.value = 1.0
		return
	_export_progress.max_value = total
	_export_progress.value = done


## One-click alternative to the SettingsDialog debug-log checkbox: flips DebugLog's verbose mode
## on right when a bug reproduces, no dialog needed. Off by default (see SettingsKeys
## .DEBUG_VERBOSE_LOG_ENABLED) — lines logged through it are meant to stick around across bug
## fixes, unlike a throwaway `[dbg:tag]` line (see .claude/docs/SESSION_LOG.md).
func _setup_verbose_log() -> void:
	_verbose_log.text = "Verbose log"
	_verbose_log.tooltip_text = "Log full input/output detail for an active bug hunt (kept in the session log afterward). Off by default."
	_verbose_log.focus_mode = Control.FOCUS_NONE
	_verbose_log.toggled.connect(func(on: bool) -> void: verbose_log_toggled.emit(on))


## Sits right after "Verbose log": copies a SelectionReport of the current canvas selection (asset,
## tool/mode, every selected element's id + full path) to the OS clipboard, for pasting to Claude.
## The shell builds the text -- this bar has no model access (see .claude/docs/SESSION_LOG.md).
func _setup_log_to_clipboard() -> void:
	_log_to_clipboard.text = "Log to Clipboard"
	_log_to_clipboard.tooltip_text = "Copy the selected elements (asset, mode, full paths, ids, debug detail) to the clipboard, to paste to Claude."
	_log_to_clipboard.focus_mode = Control.FOCUS_NONE
	_log_to_clipboard.pressed.connect(func() -> void: log_to_clipboard_requested.emit())


## Boot-time seed from Settings, without emitting verbose_log_toggled.
func set_verbose_log(on: bool) -> void:
	_verbose_log.set_pressed_no_signal(on)


func set_zoom(z: float) -> void:
	_zoom.text = "zoom  %d%%" % roundi(z * 100.0)


## The pointer's grid-space position at the 0.1 snap (what a vertex placed here would get).
func set_cursor_point(p: Vector2) -> void:
	_cursor.text = "at  %.1f, %.1f" % [p.x, p.y]


## The selection summary from `SelectionReadout.text` ("3 shapes · 4.2×3.0").
func set_selection_text(text: String) -> void:
	_selection.text = "selected  %s" % text


func set_active_layer(layer_name: String) -> void:
	_layer.text = "layer  %s" % layer_name


## Whole-document size readout -- blank for an empty document (the same "blank rather than hide"
## idiom set_reference_size/set_tiling use). The shell composes the text itself (TopologyOps
## .document_counts for a grid doc, SvgTree.counts for an SVG one) since this bar has no model
## access of its own.
func set_model_counts(text: String) -> void:
	_counts.text = text


## `size` is the doc's export frame (ExportBounds.compute) in cells — `auto` marks a freeform
## (tile_period<=0) doc, whose size is computed from geometry rather than a fixed declared period.
func set_canvas_size(size: Vector2i, auto: bool = false) -> void:
	_canvas.text = "canvas  %d×%d%s" % [size.x, size.y, " (auto)" if auto else ""]


## `size` is the reference image's placement rect size, in fractional grid cells (ReferenceImage
## .rect.size) — blank when no reference is loaded.
func set_reference_size(size: Vector2) -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		_reference.text = ""
	else:
		_reference.text = "ref  %s×%s" % [_fmt_num(size.x), _fmt_num(size.y)]


func _fmt_num(v: float) -> String:
	return ("%d" % roundi(v)) if is_equal_approx(v, roundf(v)) else ("%.1f" % v)


## Tiling-preview indicator: a hint when on (T), blank when off.
func set_tiling(on: bool) -> void:
	_tiling.text = "tiling ⊞" if on else ""


const RESULT_HOLD_SEC := 4.0
## A refusal or failure stays up longer, so it can be read before it clears.
const ERROR_HOLD_SEC := 7.0


## The "processing" pill: `label` while a long op runs (the app is about to be unresponsive for it), empty hides it.
func set_busy(label: String) -> void:
	_busy.text = "" if label.is_empty() else "Processing: %s..." % label
	_busy.visible = not label.is_empty()


func is_busy_shown() -> bool:
	return _busy.visible


## Transient result line for a one-shot toolbar action ("Simplified 12 shape(s): 340 -> 120
## vertices", "Simplify: nothing to simplify") -- every Apply-style action and the Recycle Bin
## report through it, the app's one transient-message channel. Clears
## itself after RESULT_HOLD_SEC when mounted in a live SceneTree; if called outside one (e.g. a unit
## test that never mounted the bar) it just sets the text with no scheduled clear -- same fallback
## PanelRow.flash_warning uses. An empty string clears immediately. Guarded by
## `_action_result_token` so an earlier call's timer can never wipe out a later call's message.
func set_action_result(text: String) -> void:
	_show_result(text, ThemeProvider.COLOR_ACCENT, RESULT_HOLD_SEC)


## `set_action_result` for a refusal or failure (a controller's `status_refusal`): warning colour, held
## ERROR_HOLD_SEC, so a no-op never looks like a success. Also a `[refused]` line in the session log (the safety net for
## a refusal whose feature logs nothing of its own).
func set_action_error(text: String) -> void:
	DebugLog.refusal(text)
	_show_result(text, ThemeProvider.COLOR_WARNING, ERROR_HOLD_SEC)


func _show_result(text: String, color: Color, hold_sec: float) -> void:
	_action_result_token += 1
	var token := _action_result_token
	_action_result.text = text
	_action_result.add_theme_color_override(&"font_color", color)
	if text.is_empty():
		return
	var tree := get_tree()
	if tree != null:
		tree.create_timer(hold_sec).timeout.connect(func() -> void:
			if token == _action_result_token:
				_action_result.text = "")


## Manual atlas-export result — export only fires when the user clicks the pending pill or hits
## Ctrl+E, with no dialog to watch, so a failure (unwritable/unmounted target dir, etc.) needs to
## surface somewhere persistent.
func set_export_status(ok: bool, reason: String = "") -> void:
	set_export_running(false)
	set_export_pending(false)
	if ok:
		_export.remove_theme_color_override(&"font_color")
		_export.text = "export ✓ %s" % Time.get_time_string_from_system()
		_export.tooltip_text = ""
	else:
		_export.add_theme_color_override(&"font_color", ThemeProvider.COLOR_WARNING)
		_export.text = "export ✗ FAILED"
		_export.tooltip_text = reason


## Toggles between the passive "export ✓ <time>" label and a clickable pill button while an edit is
## queued for the atlas re-bake but hasn't been exported yet.
func set_export_pending(pending: bool) -> void:
	_export_btn.visible = pending
	_export.visible = not pending
