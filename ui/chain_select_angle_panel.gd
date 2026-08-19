class_name ChainSelectAnglePanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-right corner, shown only while Edit tool is
## in Edge or Curve mode (editor_shell._refresh_tool_ui). Collapsed, it's a single icon-only toggle
## button (protractor glyph); clicking it expands the panel LEFTWARD to reveal a 15°-stepped gauge
## (a value label + HSlider) controlling EditTool's double-click chain-select corner-turn threshold
## (ctx.chain_select_angle_deg -- see CLAUDE.md "Double-click chain-select"). Built entirely in
## _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel (see its own header comment).

signal angle_changed(deg: int)

const MIN_DEG := 15
const MAX_DEG := 90
const STEP_DEG := 15
const DEFAULT_DEG := 45
const _BTN_SIZE := Vector2(32, 28)
const _SLIDER_WIDTH := 96.0

var _hb: HBoxContainer
var _gauge_row: HBoxContainer
var _slider := HSlider.new()
var _value_label := Label.new()
var _toggle_btn := RichTooltipButton.new()
var _margin := 8.0


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 6)
	add_child(_hb)

	_gauge_row = HBoxContainer.new()
	_gauge_row.add_theme_constant_override(&"separation", 6)
	_gauge_row.visible = false
	_value_label.custom_minimum_size = Vector2(30, 0)
	_value_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_gauge_row.add_child(_value_label)
	_slider.min_value = MIN_DEG
	_slider.max_value = MAX_DEG
	_slider.step = STEP_DEG
	_slider.value = DEFAULT_DEG
	_slider.custom_minimum_size = Vector2(_SLIDER_WIDTH, 0)
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.tooltip_text = "Corners at or above this angle stop the chain"
	_slider.value_changed.connect(_on_slider_changed)
	_gauge_row.add_child(_slider)
	_hb.add_child(_gauge_row)

	_toggle_btn.toggle_mode = true
	_toggle_btn.custom_minimum_size = _BTN_SIZE
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_toggle_btn.tooltip_text = RichTooltip.title("Chain-Select Angle") + "\nDouble-click edge/curve chain-select limit"
	_toggle_btn.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	_toggle_btn.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	_toggle_btn.toggled.connect(_on_toggle_toggled)
	var glyph := _Glyph.new()
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_toggle_btn.add_child(glyph)
	_hb.add_child(_toggle_btn)

	_set_value_label(DEFAULT_DEG)


func _on_toggle_toggled(on: bool) -> void:
	_gauge_row.visible = on
	_reanchor()


func _on_slider_changed(v: float) -> void:
	var deg := int(round(v))
	_set_value_label(deg)
	angle_changed.emit(deg)


func _set_value_label(deg: int) -> void:
	_value_label.text = "%d°" % deg


## Seeds the gauge's value (from Settings at boot) without emitting angle_changed.
func set_angle(deg: int) -> void:
	_slider.set_value_no_signal(clampi(deg, MIN_DEG, MAX_DEG))
	_set_value_label(int(_slider.value))


func angle() -> int:
	return int(_slider.value)


## Test seams: the expand/collapse toggle button and the slider, so tests can drive/inspect them
## directly (same idiom as ViewOptionsPanel.button_for).
func toggle_button() -> Button:
	return _toggle_btn


func slider() -> HSlider:
	return _slider


## Anchors to the parent's bottom-right corner, `margin` px in from both edges -- same "compute
## size from _hb's own minimum size + the panel stylebox's own content margins, not
## get_combined_minimum_size() on self" reasoning as ViewOptionsPanel.anchor_top_right (see its own
## doc comment for the caching-lag bug that avoids). Unlike that one-time settle-wait call, this is
## also re-run internally on every expand/collapse toggle, since this panel's own size changes then
## and the caller has no way to know that happened.
func anchor_bottom_right(margin: float = 8.0) -> void:
	_margin = margin
	_reanchor()


func _reanchor() -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	size = _hb.get_combined_minimum_size() + panel_margin
	anchor_left = 1.0
	anchor_top = 1.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_right = -_margin
	offset_left = -_margin - size.x
	offset_bottom = -_margin
	offset_top = -_margin - size.y


## Draw-only child: a protractor glyph (matches ViewOptionsPanel's GRADIENT_ANGLE_SNAP icon idiom),
## tinted by the parent button's pressed (expanded) state.
class _Glyph extends Control:
	func _draw() -> void:
		var parent := get_parent() as Button
		var active := parent != null and parent.button_pressed
		var col := ThemeProvider.COLOR_TEXT_BRIGHT if active else ThemeProvider.COLOR_TEXT
		var c := size * 0.5
		var r := 7.0
		draw_arc(c, r, -PI * 0.5, 0.0, 8, col, 1.5)
		for i in range(0, 4):
			var a := -PI * 0.5 + float(i) / 3.0 * (PI * 0.5)
			var dir := Vector2(cos(a), sin(a))
			draw_line(c + dir * (r - 3.0), c + dir * r, col, 1.5)
		draw_line(c, c + Vector2(cos(-PI * 0.25), sin(-PI * 0.25)) * r, col, 2.0)
