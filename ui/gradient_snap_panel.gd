class_name GradientSnapPanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-left corner, shown only while the Gradient
## tool is active (editor_shell._refresh_tool_ui) -- one "Snap Handle Angle" checkbox controlling
## ctx.gradient_angle_snap. Was previously a button buried in the top-right View Options panel
## (unrelated at a glance to the Gradient tool it actually affects); moved here so it sits next to
## the tool it changes, same "one floating panel per active tool" idiom as DupScalePanel (Dup Scale)
## and CurveKindPanel (Curve mode) already share this corner with.
##
## The increment it snaps to (previously a hardcoded 15°) is now adjustable -- see the bottom-right
## Angle panel's second gauge, ChainSelectAnglePanel.set_handle_angle_snap_deg, shared with
## CurveKindPanel's identically-named checkbox for curve bend handles.
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel (see its
## own header comment): the shell calls set_angle_snap() on this panel while it's still in a
## detached, not-yet-in-tree subtree during boot, where _ready() hasn't fired.

signal angle_snap_toggled(on: bool)

var _check := CheckButton.new()
var _vb := VBoxContainer.new()


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb.add_theme_constant_override(&"separation", 4)
	add_child(_vb)

	var title := Label.new()
	title.text = "Gradient"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_vb.add_child(title)

	_check.text = "Snap Handle Angle"
	_check.focus_mode = Control.FOCUS_NONE
	_check.tooltip_text = "Snap the direction handle's angle to a fixed increment\n(pick the increment on the bottom-right Angle panel)"
	_check.toggled.connect(func(on: bool) -> void: angle_snap_toggled.emit(on))
	_vb.add_child(_check)


## Seeds the checkbox (from ctx.gradient_angle_snap at boot) without emitting angle_snap_toggled.
func set_angle_snap(on: bool) -> void:
	_check.set_pressed_no_signal(on)


func angle_snap() -> bool:
	return _check.button_pressed


## Test seam: the checkbox itself, so tests can drive/inspect it directly.
func checkbox() -> CheckButton:
	return _check


## Anchors to the parent's bottom-left corner, `margin` px in from both edges -- copied from
## DupScalePanel.anchor_bottom_left (all three bottom-left panels share this corner; only one is
## ever visible at a time, since each is gated to a different active tool/mode).
func anchor_bottom_left(margin: float = 8.0) -> void:
	var panel_margin := get_theme_stylebox(&"panel").get_minimum_size()
	var target_size := _vb.get_combined_minimum_size() + panel_margin
	anchor_left = 0.0
	anchor_top = 1.0
	anchor_right = 0.0
	anchor_bottom = 1.0
	offset_left = margin
	offset_right = margin + target_size.x
	offset_bottom = -margin
	offset_top = -margin - target_size.y
