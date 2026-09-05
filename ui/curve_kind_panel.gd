class_name CurveKindPanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-left corner, shown only while the Edit tool
## is in Curve mode (editor_shell._refresh_tool_ui) -- two radio-style buttons naming the way an
## edge is allowed to bow, which until now the user had no way to pick between:
##
## - "Center" (QUAD)  -- one handle, anchored at the edge's chord midpoint.
## - "Ends"   (CUBIC) -- two handles, one anchored at each endpoint; the only kind that can make
##   an S-curve, and previously reachable only via the auto-fit-from-curved-neighbors side effect
##   or the undiscoverable `0` key.
##
## There is deliberately no "Straight" button: right-clicking a curve in Curve mode already
## straightens it (EditTool.on_secondary), so a third button would just duplicate a gesture the
## user has, while taking room in a panel whose two real options are the ones with no other way in.
## A straight edge simply shows neither button pressed.
##
## One click does two things (see editor_shell._on_curve_kind_picked): it converts every currently
## selected edge to that kind, AND it becomes ctx.curve_default_kind, the kind a freshly dragged
## bend settles into. With nothing selected the panel is purely that default-picker.
##
## Below the pair sits "Mirror Ends", an action (not a mode): it copies the last-dragged handle's
## bow onto the opposite endpoint, reflected, so the curve becomes symmetric about its own middle.
## Only ever enabled while the selection is actually CUBIC -- there's no second slot to mirror onto
## otherwise -- which is also what makes it read as belonging to the "Ends" option above it.
##
## Below that, "Match Vertices" copies a curve off another edge of the document that spans the same
## two positions as the single selected edge (CurveMatch) -- the coincident-but-unlinked edges two
## flush shapes, a Border, or a mirrored duplicate leave lying on top of each other. With several
## such candidates the label gains a "[N]" count and each click rotates to the next one.
##
## Below that, "Snap Handle Angle" (ctx.curve_angle_snap, opt-in) makes a bend-handle drag round its
## angle around its own anchor to a fixed increment instead of the usual unconditional decimal-grid
## rounding -- same idea GradientSnapPanel's identically-named checkbox applies to the gradient
## direction handle, sharing the same adjustable increment (see the bottom-right Angle panel's
## second gauge, ChainSelectAnglePanel.set_handle_angle_snap_deg).
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel (see its
## own header comment): the shell calls set_kind() on this panel while it's still in a detached,
## not-yet-in-tree subtree during boot, where _ready() hasn't fired.

signal kind_picked(kind: int)
signal mirror_ends_requested
signal match_vertices_requested
signal angle_snap_toggled(on: bool)

const _BTN_SIZE := Vector2(58, 26)
## Left-to-right button order, fewer handles first so the row reads as increasing freedom.
const _ORDER: Array[int] = [EdgeData.CurveKind.QUAD, EdgeData.CurveKind.CUBIC]
const _LABEL := {
	EdgeData.CurveKind.QUAD: "Center",
	EdgeData.CurveKind.CUBIC: "Ends",
}
const _MATCH_LABEL := "Match Vertices"
const _TOOLTIP := {
	EdgeData.CurveKind.QUAD: "Bow from one handle at the edge's midpoint",
	EdgeData.CurveKind.CUBIC: "Bow from two handles, one at each endpoint — the only kind that can S-curve",
}

var _vb: VBoxContainer
var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _mirror_btn := Button.new()
var _match_btn := Button.new()
var _angle_snap_check := CheckButton.new()


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 4)
	add_child(_vb)

	var title := Label.new()
	title.text = "Curve"
	title.add_theme_color_override(&"font_color", ThemeProvider.COLOR_TEXT_BRIGHT)
	_vb.add_child(title)

	# allow_unpressed lets set_kind(-1) leave every button up for a mixed selection, which a
	# ButtonGroup otherwise forbids -- there is no honest button to press for "these edges differ".
	_group.allow_unpress = true
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 4)
	for kind in _ORDER:
		var b := _make_button(kind)
		_buttons[kind] = b
		hb.add_child(b)
	_vb.add_child(hb)

	_mirror_btn.text = "Mirror Ends"
	_mirror_btn.tooltip_text = "Copy the handle you last dragged onto the other endpoint, mirrored,\nso the curve is symmetric about its middle"
	_mirror_btn.focus_mode = Control.FOCUS_NONE
	_mirror_btn.disabled = true  # only meaningful on a CUBIC selection -- see set_mirror_enabled
	_mirror_btn.pressed.connect(func() -> void: mirror_ends_requested.emit())
	_vb.add_child(_mirror_btn)

	_match_btn.text = _MATCH_LABEL
	_match_btn.tooltip_text = "Copy the curve of another edge spanning the same two points\n(a flush neighbour shape, a border, a mirrored duplicate)"
	_match_btn.focus_mode = Control.FOCUS_NONE
	_match_btn.disabled = true  # needs exactly one selected edge with a coincident curved partner -- see set_match_state
	_match_btn.pressed.connect(func() -> void: match_vertices_requested.emit())
	_vb.add_child(_match_btn)

	_angle_snap_check.text = "Snap Handle Angle"
	_angle_snap_check.focus_mode = Control.FOCUS_NONE
	_angle_snap_check.tooltip_text = "Snap a dragged bend handle's angle to a fixed increment,\ninstead of the usual decimal-grid rounding\n(pick the increment on the bottom-right Angle panel)"
	_angle_snap_check.toggled.connect(func(on: bool) -> void: angle_snap_toggled.emit(on))
	_vb.add_child(_angle_snap_check)


func _make_button(kind: int) -> Button:
	var b := Button.new()
	b.text = _LABEL[kind]
	b.tooltip_text = _TOOLTIP[kind]
	b.toggle_mode = true
	b.button_group = _group
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = _BTN_SIZE
	b.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	b.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	# `pressed`, not `toggled`: re-clicking the already-pressed kind should still fire (re-applying
	# it to a newly changed selection is a perfectly reasonable thing to want), and with
	# allow_unpress on, `toggled(false)` would otherwise emit a meaningless un-press.
	b.pressed.connect(func() -> void: kind_picked.emit(kind))
	return b


## Seeds which button reads as active without emitting kind_picked. `kind` is an EdgeData.CurveKind,
## or -1 for "no single answer" (a mixed selection). STRAIGHT has no button of its own, so it lands
## here the same way -1 does: both buttons up, which is the honest reading of "this edge doesn't
## bow yet".
func set_kind(kind: int) -> void:
	for k in _buttons:
		_buttons[k].set_pressed_no_signal(k == kind)


## Enables the Mirror Ends action. The shell turns it on only while the selection is entirely
## CUBIC (editor_shell._sync_curve_kind_panel) -- nothing else has two slots to mirror between.
func set_mirror_enabled(on: bool) -> void:
	_mirror_btn.disabled = not on


## Test seam: the Mirror Ends action button.
func mirror_button() -> Button:
	return _mirror_btn


## Enables/labels the Match Vertices action from how many coincident curved edges the shell found
## for the single selected edge (editor_shell._sync_curve_kind_panel). `count` 0 disables it; 1
## leaves the plain label (there's nothing to rotate through); 2+ appends "[N]", so the user can
## see there are alternatives before clicking again to reach them.
func set_match_state(count: int) -> void:
	_match_btn.disabled = count <= 0
	_match_btn.text = _MATCH_LABEL if count <= 1 else "%s [%d]" % [_MATCH_LABEL, count]


## Test seam: the Match Vertices action button.
func match_button() -> Button:
	return _match_btn


## Seeds the Snap Handle Angle checkbox (from ctx.curve_angle_snap at boot) without emitting
## angle_snap_toggled.
func set_angle_snap(on: bool) -> void:
	_angle_snap_check.set_pressed_no_signal(on)


func angle_snap() -> bool:
	return _angle_snap_check.button_pressed


## Test seam: the Snap Handle Angle checkbox.
func angle_snap_checkbox() -> CheckButton:
	return _angle_snap_check


## The pressed kind, or -1 when none is.
func kind() -> int:
	for k in _buttons:
		if _buttons[k].button_pressed:
			return k
	return -1


## Test seam: one kind's button, so tests can click/inspect it directly.
func button_for(kind: int) -> Button:
	return _buttons.get(kind, null)


## Anchors to the parent's bottom-left corner, `margin` px in from both edges -- copied from
## DupScalePanel.anchor_bottom_left (they share this corner; only one is ever visible at a time,
## since that one is Dup Scale tool-gated and this one is Curve mode-gated). Sizes from the
## VBox's minimum plus the panel stylebox's own margins, NOT get_combined_minimum_size() on self,
## and never by assigning `size` -- see ViewOptionsPanel.anchor_top_right for both caching-lag bugs.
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
