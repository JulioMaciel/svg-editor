class_name ChainSelectAnglePanel
extends ContextStrip
## Options strip at the right end of the bottom ContextDock, holding two independently collapsible
## degree-picker rows (in one flow, so a narrow canvas wraps them rather than widening the dock):
##
## - **Chain-select angle**: shown while Edit tool is in Edge or Curve mode
##   (editor_shell._refresh_tool_ui, `set_chain_row_visible`). Collapsed, it's a single toggle button
##   showing the current threshold as plain text (e.g. "45°") -- not an icon, so the value is readable
##   without expanding; clicking it reveals an AngleGauge (a semicircular click/drag dial, 15°-stepped,
##   0..360) to the toggle's left, controlling EditTool's double-click chain-select corner-turn
##   threshold (ctx.chain_select_angle_deg -- see CLAUDE.md "Double-click chain-select"). It no longer
##   shows under the Gradient tool, where it did nothing.
##
## - **Handle angle snap** (editor_shell.set_handle_row_visible): shown only while the Gradient tool is
##   active, or Edit tool is in Curve mode -- the two places a "snap a dragged handle's angle" checkbox
##   exists (GradientSnapPanel / CurveKindPanel, strips of this same dock). Same toggle-button-reveals-a-
##   gauge shape as the row above it, but this one is purely a value picker -- the actual on/off switch
##   lives on whichever of those two other strips is currently showing, next to it. Controls the shared
##   ctx.handle_angle_snap_deg (5..90 in steps of 5; a wider sweep than the chain row's 0..360 would be
##   meaningless for an angle *increment*).
##
## The strip itself is visible while either row is (the shell sets both, then `visible`).
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel (see its
## own header comment).

signal angle_changed(deg: int)
signal handle_angle_snap_deg_changed(deg: int)

const MIN_DEG := 0
const MAX_DEG := 360
const STEP_DEG := 15
const DEFAULT_DEG := 45

const HANDLE_MIN_DEG := 5
const HANDLE_MAX_DEG := 90
const HANDLE_STEP_DEG := 5
const HANDLE_DEFAULT_DEG := 15  # matches the fixed 15° gradient angle snap always used before this became adjustable

const _BTN_SIZE := Vector2(44, 28)

var _hb: HBoxContainer  # the whole chain-select row -- its own .visible is set_chain_row_visible
var _gauge_row: HBoxContainer
var _gauge := AngleGauge.new()
var _toggle_btn := RichTooltipButton.new()

var _handle_hb: HBoxContainer  # the whole handle row -- its own .visible is editor_shell.set_handle_row_visible
var _handle_gauge_row: HBoxContainer
var _handle_gauge := AngleGauge.new()
var _handle_toggle_btn := RichTooltipButton.new()


func _init() -> void:
	super()
	size_flags_horizontal = Control.SIZE_SHRINK_END  # the picker hugs the dock's right end
	_hb = _build_row("Chain angle", _gauge, _toggle_btn, MIN_DEG, MAX_DEG, STEP_DEG, DEFAULT_DEG,
			"Corners at or above this angle stop the chain",
			RichTooltip.title("Chain-Select Angle") + "\nDouble-click edge/curve chain-select limit",
			_on_gauge_changed, _on_toggle_toggled)
	_gauge_row = _gauge.get_parent() as HBoxContainer
	add_child(_hb)

	_handle_hb = _build_row("Handle snap", _handle_gauge, _handle_toggle_btn, HANDLE_MIN_DEG, HANDLE_MAX_DEG, HANDLE_STEP_DEG, HANDLE_DEFAULT_DEG,
			"Angle increment used when snapping a dragged handle",
			RichTooltip.title("Handle Angle Snap") + "\nIncrement for the Gradient/Curve strips' own Snap Handle Angle checkbox",
			_on_handle_gauge_changed, _on_handle_toggle_toggled)
	_handle_gauge_row = _handle_gauge.get_parent() as HBoxContainer
	_handle_hb.visible = false  # only relevant for the Gradient tool or Curve mode -- see set_handle_row_visible
	add_child(_handle_hb)


## Builds one {caption, collapsed toggle-button showing "N°" that reveals an AngleGauge to its left} row --
## the shape both the chain-select and handle-angle-snap rows share, parametrized by range/step/default
## and their own tooltip text + callbacks. Returns the row's own HBoxContainer.
func _build_row(caption: String, gauge: AngleGauge, toggle_btn: Button, min_v: int, max_v: int, step_v: int, default_v: int,
		gauge_tip: String, btn_tip: String, on_gauge_changed: Callable, on_toggle_toggled: Callable) -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 6)

	var gauge_row := HBoxContainer.new()
	gauge_row.visible = false
	gauge.min_value = min_v
	gauge.max_value = max_v
	gauge.step = step_v
	gauge.value = default_v
	gauge.tooltip_text = gauge_tip
	gauge.value_changed.connect(on_gauge_changed)
	gauge_row.add_child(gauge)
	hb.add_child(gauge_row)

	var label := Label.new()
	label.text = caption
	label.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT)
	label.add_theme_font_size_override(&"font_size", 11)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hb.add_child(label)

	toggle_btn.toggle_mode = true
	toggle_btn.custom_minimum_size = _BTN_SIZE
	toggle_btn.focus_mode = Control.FOCUS_NONE
	toggle_btn.text = "%d°" % default_v
	toggle_btn.tooltip_text = btn_tip
	toggle_btn.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	toggle_btn.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	toggle_btn.toggled.connect(on_toggle_toggled)
	hb.add_child(toggle_btn)
	return hb


func _on_toggle_toggled(on: bool) -> void:
	_gauge_row.visible = on


func _on_gauge_changed(deg: int) -> void:
	_toggle_btn.text = "%d°" % deg
	angle_changed.emit(deg)


func _on_handle_toggle_toggled(on: bool) -> void:
	_handle_gauge_row.visible = on


func _on_handle_gauge_changed(deg: int) -> void:
	_handle_toggle_btn.text = "%d°" % deg
	handle_angle_snap_deg_changed.emit(deg)


## Seeds the chain-select gauge's value (from Settings at boot) without emitting angle_changed.
func set_angle(deg: int) -> void:
	_gauge.set_value(deg)
	_toggle_btn.text = "%d°" % _gauge.value


func angle() -> int:
	return _gauge.value


## Seeds the handle-angle-snap gauge's value (from Settings at boot) without emitting
## handle_angle_snap_deg_changed.
func set_handle_angle_snap_deg(deg: int) -> void:
	_handle_gauge.set_value(deg)
	_handle_toggle_btn.text = "%d°" % _handle_gauge.value


func handle_angle_snap_deg() -> int:
	return _handle_gauge.value


## Shows/hides the whole chain-select row -- editor_shell turns it on only while Edit tool is in Edge or
## Curve mode, the two places a double-click chain-select exists to use it.
func set_chain_row_visible(on: bool) -> void:
	_hb.visible = on


## Shows/hides the whole handle-angle-snap row -- editor_shell turns it on only while the Gradient
## tool is active or Edit tool is in Curve mode, the two places a Snap Handle Angle checkbox exists
## to actually use this value. Hidden elsewhere (e.g. Edge mode, which has no handles at all).
func set_handle_row_visible(on: bool) -> void:
	_handle_hb.visible = on


## Test seams: the expand/collapse toggle buttons and dials, so tests can drive/inspect them
## directly (same idiom as ViewOptionsPanel.button_for).
func toggle_button() -> Button:
	return _toggle_btn


func gauge() -> AngleGauge:
	return _gauge


func handle_snap_toggle_button() -> Button:
	return _handle_toggle_btn


func handle_snap_gauge() -> AngleGauge:
	return _handle_gauge
