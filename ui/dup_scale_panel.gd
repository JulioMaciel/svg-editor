class_name DupScalePanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-left corner, shown only while DuplicateScaleTool
## is active (editor_shell._refresh_tool_ui) -- one "Decimal Grid" CheckButton controlling
## ctx.dup_scale_free. Toggling it live-refreshes the on-canvas preview via
## DuplicateScaleTool.set_free() (same already-visible-preview idea as InstanceTransformPopup's
## live fields) -- commit still happens the usual way (Enter or a left-click on the grid), this panel
## only ever picks Snap vs Free placement before that click lands. Built entirely in _init() (no
## .tscn), same off-tree-timing reason as ViewOptionsPanel (see its own header comment).

signal decimal_grid_toggled(on: bool)

var _check := CheckButton.new()
var _vb := VBoxContainer.new()


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb.add_theme_constant_override(&"separation", 4)
	add_child(_vb)

	var title := Label.new()
	title.text = "Dup Scale"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_vb.add_child(title)

	_check.text = "Decimal Grid"
	_check.focus_mode = Control.FOCUS_NONE
	_check.tooltip_text = "Off: duplicate snaps each vertex to the grid (Snap)\nOn: duplicate keeps its exact scaled position, off-grid (Free)"
	_check.toggled.connect(func(on: bool) -> void: decimal_grid_toggled.emit(on))
	_vb.add_child(_check)


## Seeds the checkbox (from ctx.dup_scale_free, reset false on every DuplicateScaleTool.activate())
## without emitting decimal_grid_toggled.
func set_decimal_grid(on: bool) -> void:
	_check.set_pressed_no_signal(on)


func decimal_grid() -> bool:
	return _check.button_pressed


## Test seam: the checkbox itself, so tests can drive/inspect it directly.
func checkbox() -> CheckButton:
	return _check


## Anchors to the parent's bottom-left corner, `margin` px in from both edges -- mirrors
## ChainSelectAnglePanel.anchor_bottom_right's math (own stylebox minimum size, not
## get_combined_minimum_size() on self -- see its comment for the caching-lag bug that avoids), just
## pinned to the opposite horizontal edge.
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
