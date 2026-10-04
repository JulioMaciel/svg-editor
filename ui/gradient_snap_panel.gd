class_name GradientSnapPanel
extends ContextStrip
## Options strip shown only while the Gradient tool is active (editor_shell._refresh_tool_ui), in the
## bottom ContextDock -- one "Snap Handle Angle" checkbox controlling ctx.gradient_angle_snap. Was
## previously a button buried in the top-right View Options panel (unrelated at a glance to the Gradient
## tool it actually affects); it sits in the strip of the tool it changes, the same "one strip per
## active tool" idiom as DupScalePanel (Dup Scale) and CurveKindPanel (Curve mode).
##
## The increment it snaps to (previously a hardcoded 15°) is adjustable -- see the angle pickers at the
## strip's right end, ChainSelectAnglePanel.set_handle_angle_snap_deg, shared with CurveKindPanel's
## identically-named checkbox for curve bend handles.
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel (see its
## own header comment): the shell calls set_angle_snap() on this panel while it's still in a detached,
## not-yet-in-tree subtree during boot, where _ready() hasn't fired.

signal angle_snap_toggled(on: bool)

var _check := CheckButton.new()


func _init() -> void:
	super("Gradient")
	_check.text = "Snap Handle Angle"
	_check.focus_mode = Control.FOCUS_NONE
	_check.tooltip_text = "Snap the direction handle's angle to a fixed increment\n(pick the increment with the angle picker at the right of this strip)"
	_check.toggled.connect(func(on: bool) -> void: angle_snap_toggled.emit(on))
	add_child(_check)


## Seeds the checkbox (from ctx.gradient_angle_snap at boot) without emitting angle_snap_toggled.
func set_angle_snap(on: bool) -> void:
	_check.set_pressed_no_signal(on)


func angle_snap() -> bool:
	return _check.button_pressed


## Test seam: the checkbox itself, so tests can drive/inspect it directly.
func checkbox() -> CheckButton:
	return _check
