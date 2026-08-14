class_name ColorBar
extends PanelContainer
## The current-color picker + recent-colors history strip, embedded at the top of the Paint column
## (PaintPanel) — the one place paint color lives now, replacing the old per-toolbar-row swatches
## (ToolBar used to carry a ColorPickerButton beside both Paint and Texture, mirroring the same
## ctx.color). Since the painting-tools reorg this is a plain, always-visible embedded `ColorPicker`
## (full RGB/HSV/Linear tabs + sliders + hex field, same control a `ColorPickerButton`'s popup shows)
## — was a floating bottom-center overlay with a small swatch-that-opens-a-popup before that (see
## CLAUDE.md's Paint column standing decision); the user asked for the picker itself to stay
## permanently visible/fixed in the column instead of being opened on demand. Built entirely in
## _init() (no .tscn), same reasoning as ViewOptionsPanel: editor_shell wires setters into this panel
## while it's still part of a detached (not-yet-in-tree) subtree during boot, and _ready() wouldn't
## have fired yet at that point.
##
## Layout, top to bottom: the embedded `ColorPicker` (editable, always visible, `ColorPickerExtras
## .setup()`-configured — see ui/color_picker_extras.gd for the shared look + its own Alpha slider/
## "add to recent" button) | a recent-colors history strip (click to reselect). The history itself
## now lives in the `RecentColors` autoload, not here — this strip just mirrors it (`_rebuild_history_row`
## re-reads `RecentColors.history()` on its `changed` signal), so a push from ANY ColorPicker in the
## app (this one's own commit flow, or another picker's "+" button) shows up here too. The shell
## still pushes into it on every real committed paint action (see editor_shell._push_color_history),
## not on every live drag tick. color_committed (below) is this panel's own best-effort "the user
## stopped dragging" signal: `ColorPicker` has no native popup-close/release signal to hook (unlike
## `ColorPickerButton`, which had `popup_closed`), so a short debounce timer restarts on every
## color_changed tick and fires committed once ticks stop.
## Deliberately carries nothing gradient-related: the Gradient brush always paints
## [current color -> solid black], freshly derived from this picker's own current color on every
## paint rather than any separate remembered template, so there's no gradient state here to show —
## and manual on-canvas gradient-stop edits never feed back into this panel either way.

signal color_changed(c: Color)  ## the current color changed (edited directly, or a history swatch was picked) — fires on every live drag tick
signal color_committed(c: Color)  ## a color choice looks FINAL — ticks stopped for COMMIT_DEBOUNCE_SEC, or a history swatch was clicked (atomic, no drag) — drives the Paint Selection live-sync commit, see editor_shell

const HISTORY_SWATCH_SIZE := Vector2(22, 22)
const COMMIT_DEBOUNCE_SEC := 0.35  ## how long color_changed must stay quiet before a drag reads as "committed" — see color_committed above

var _picker := ColorPicker.new()
var _picker_wrap := PanelContainer.new()  ## carries the warning-outline stylebox override, see set_color_warning -- ColorPicker itself (a VBoxContainer) has no "panel" stylebox slot of its own
var _commit_timer := Timer.new()
var _history_row := HFlowContainer.new()  ## wraps across rows instead of overflowing -- this column is narrower than the old bottom bar was
var _vb: VBoxContainer


func _init() -> void:
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 6)
	add_child(_vb)

	_picker.color = SettingsKeys.DEFAULT_PAINT_COLOR
	ColorPickerExtras.setup(_picker)
	_picker.color_changed.connect(_on_picker_color)
	_picker_wrap.tooltip_text = "Paint color"
	_picker_wrap.add_child(_picker)
	_vb.add_child(_picker_wrap)

	_commit_timer.one_shot = true
	_commit_timer.wait_time = COMMIT_DEBOUNCE_SEC
	_commit_timer.timeout.connect(func() -> void: color_committed.emit(_picker.color))
	add_child(_commit_timer)

	_vb.add_child(HSeparator.new())

	_history_row.add_theme_constant_override(&"h_separation", 3)
	_history_row.add_theme_constant_override(&"v_separation", 3)
	_vb.add_child(_history_row)
	RecentColors.changed.connect(_rebuild_history_row)
	_rebuild_history_row()


## Seeds the picker without emitting (shell calls this once at startup, from Settings, and to seed
## the picker after a history-swatch pick already updated it internally). Never schedules a commit.
func set_paint_color(c: Color) -> void:
	_picker.color_changed.disconnect(_on_picker_color)
	_picker.color = c
	ColorPickerExtras.resync(_picker)
	_picker.color_changed.connect(_on_picker_color)


func get_paint_color() -> Color:
	return _picker.color


## Shows/hides a warning outline + tooltip on the picker (e.g. the current color collides with a
## registered texture marker, so painting with it would render textured instead of flat). Empty text
## clears the warning.
func set_color_warning(text: String) -> void:
	if text == "":
		_picker_wrap.tooltip_text = "Paint color"
		_picker_wrap.remove_theme_stylebox_override(&"panel")
		return
	_picker_wrap.tooltip_text = text
	var style := StyleBoxFlat.new()
	style.draw_center = false
	style.border_color = ThemeProvider.COLOR_WARNING
	style.set_border_width_all(2)
	_picker_wrap.add_theme_stylebox_override(&"panel", style)


func _rebuild_history_row() -> void:
	for child in _history_row.get_children():
		child.queue_free()
	for hex in RecentColors.history():
		var c := Color.html(hex)
		var b := Button.new()
		b.custom_minimum_size = HISTORY_SWATCH_SIZE
		b.focus_mode = Control.FOCUS_NONE
		b.tooltip_text = "#%s" % hex.substr(0, 6)
		var style := StyleBoxFlat.new()
		style.bg_color = c
		style.corner_radius_top_left = 3
		style.corner_radius_top_right = 3
		style.corner_radius_bottom_left = 3
		style.corner_radius_bottom_right = 3
		var hover_style := style.duplicate() as StyleBoxFlat
		hover_style.border_color = ThemeProvider.COLOR_TEXT_BRIGHT
		hover_style.set_border_width_all(2)
		b.add_theme_stylebox_override(&"normal", style)
		b.add_theme_stylebox_override(&"hover", hover_style)
		b.add_theme_stylebox_override(&"pressed", hover_style)
		b.pressed.connect(func() -> void: _pick_history_color(c))
		_history_row.add_child(b)


func _pick_history_color(c: Color) -> void:
	set_paint_color(c)
	color_changed.emit(c)
	color_committed.emit(c)  # atomic pick, no drag -- no debounce needed, this IS the final choice
	_commit_timer.stop()  # a pick right after an in-progress drag must not let the stale timer fire a second, redundant commit


func _on_picker_color(c: Color) -> void:
	color_changed.emit(c)
	_commit_timer.start()  # restart the "stopped dragging" debounce on every tick
