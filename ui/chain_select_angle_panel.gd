class_name ChainSelectAnglePanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-right corner, shown only while Edit tool is
## in Edge or Curve mode (editor_shell._refresh_tool_ui). Collapsed, it's a single toggle button
## showing the current threshold as plain text (e.g. "45°") -- not an icon, so the value is
## readable without expanding; clicking it expands the panel LEFTWARD to reveal an AngleGauge (a
## semicircular click/drag dial, 15°-stepped, 0..360) controlling EditTool's double-click
## chain-select corner-turn threshold (ctx.chain_select_angle_deg -- see CLAUDE.md "Double-click
## chain-select"). Built entirely in _init() (no .tscn), same off-tree-timing reason as
## ViewOptionsPanel (see its own header comment).

signal angle_changed(deg: int)

const MIN_DEG := 0
const MAX_DEG := 360
const STEP_DEG := 15
const DEFAULT_DEG := 45
const _BTN_SIZE := Vector2(44, 28)

var _hb: HBoxContainer
var _gauge_row: HBoxContainer
var _gauge := AngleGauge.new()
var _toggle_btn := RichTooltipButton.new()
var _margin := 8.0


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_hb = HBoxContainer.new()
	_hb.add_theme_constant_override(&"separation", 6)
	add_child(_hb)

	_gauge_row = HBoxContainer.new()
	_gauge_row.visible = false
	_gauge.min_value = MIN_DEG
	_gauge.max_value = MAX_DEG
	_gauge.step = STEP_DEG
	_gauge.value = DEFAULT_DEG
	_gauge.tooltip_text = "Corners at or above this angle stop the chain"
	_gauge.value_changed.connect(_on_gauge_changed)
	_gauge_row.add_child(_gauge)
	_hb.add_child(_gauge_row)

	_toggle_btn.toggle_mode = true
	_toggle_btn.custom_minimum_size = _BTN_SIZE
	_toggle_btn.focus_mode = Control.FOCUS_NONE
	_toggle_btn.text = "%d°" % DEFAULT_DEG
	_toggle_btn.tooltip_text = RichTooltip.title("Chain-Select Angle") + "\nDouble-click edge/curve chain-select limit"
	_toggle_btn.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	_toggle_btn.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	_toggle_btn.toggled.connect(_on_toggle_toggled)
	_hb.add_child(_toggle_btn)


func _on_toggle_toggled(on: bool) -> void:
	_gauge_row.visible = on
	_reanchor()


func _on_gauge_changed(deg: int) -> void:
	_toggle_btn.text = "%d°" % deg
	angle_changed.emit(deg)


## Seeds the gauge's value (from Settings at boot) without emitting angle_changed.
func set_angle(deg: int) -> void:
	_gauge.set_value(deg)
	_toggle_btn.text = "%d°" % _gauge.value


func angle() -> int:
	return _gauge.value


## Test seams: the expand/collapse toggle button and the dial, so tests can drive/inspect them
## directly (same idiom as ViewOptionsPanel.button_for).
func toggle_button() -> Button:
	return _toggle_btn


func gauge() -> AngleGauge:
	return _gauge


## Anchors to the parent's bottom-right corner, `margin` px in from both edges -- computed from
## _hb's own minimum size + the panel stylebox's own content margins, same "not
## get_combined_minimum_size() on self" reasoning as ViewOptionsPanel.anchor_top_right (see its own
## doc comment for the caching-lag bug that avoids). Unlike that one-time settle-wait call, this is
## also re-run internally on every expand/collapse toggle, since this panel's own size changes then
## and the caller has no way to know that happened.
func anchor_bottom_right(margin: float = 8.0) -> void:
	_margin = margin
	_reanchor()


## Deliberately never assigns `self.size` directly (unlike ViewOptionsPanel.anchor_top_right, which
## gets away with it since ITS content never changes after boot) -- Control's `size` setter clamps
## UP to `get_combined_minimum_size()` on `self`, and `self` (a PanelContainer) caches that value in
## a way that lags a step behind a child's own visibility flip (confirmed by a real regression: the
## panel grew correctly on expand but stayed stuck at the expanded size on collapse, since the
## smaller target size kept getting clamped back up to the stale cached larger one). Setting
## `offset_*`/`anchor_*` directly instead sidesteps that clamp entirely -- Control DERIVES `size`
## from those, rather than the other way around.
func _reanchor() -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _hb.get_combined_minimum_size() + panel_margin
	anchor_left = 1.0
	anchor_top = 1.0
	anchor_right = 1.0
	anchor_bottom = 1.0
	offset_right = -_margin
	offset_left = -_margin - target_size.x
	offset_bottom = -_margin
	offset_top = -_margin - target_size.y
