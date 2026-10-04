class_name DupScalePanel
extends ContextStrip
## Options strip shown only while DuplicateScaleTool is active (editor_shell._refresh_tool_ui), in the
## bottom ContextDock -- one "Decimal Grid" CheckButton controlling ctx.dup_scale_free, plus the tool's
## gesture legend (it is mouse-only, and the toolbar tooltip was the one place that said how).
## Toggling the checkbox live-refreshes the on-canvas preview via DuplicateScaleTool.set_free() -- commit
## still happens the usual way (Enter or a left-click on the grid), this strip only ever picks Snap vs
## Free placement before that click lands. Built entirely in _init() (no .tscn), same off-tree-timing
## reason as ViewOptionsPanel (see its own header comment).

signal decimal_grid_toggled(on: bool)

var _check := CheckButton.new()


func _init() -> void:
	super("Dup Scale")
	_check.text = "Decimal Grid"
	_check.focus_mode = Control.FOCUS_NONE
	_check.tooltip_text = "Off: duplicate snaps each vertex to the grid (Snap)\nOn: duplicate keeps its exact scaled position, off-grid (Free)"
	_check.toggled.connect(func(on: bool) -> void: decimal_grid_toggled.emit(on))
	add_child(_check)
	_add_divider()
	_add_hint("Scroll resizes (Alt: decimal steps) · Right-click: Uniform/Inset · Enter or click commits · Esc cancels")


## Seeds the checkbox (from ctx.dup_scale_free, reset false on every DuplicateScaleTool.activate())
## without emitting decimal_grid_toggled.
func set_decimal_grid(on: bool) -> void:
	_check.set_pressed_no_signal(on)


func decimal_grid() -> bool:
	return _check.button_pressed


## Test seam: the checkbox itself, so tests can drive/inspect it directly.
func checkbox() -> CheckButton:
	return _check
