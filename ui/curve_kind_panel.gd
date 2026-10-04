class_name CurveKindPanel
extends PanelContainer
## Small floating overlay docked in the canvas's bottom-left corner, shown only while the Edit tool
## is in Curve mode (editor_shell._refresh_tool_ui). Every action in it is an icon-only button with
## a rich hover tooltip (RichTooltipButton + a per-button _Icon overlay, same idiom as
## ReferencePanel's scale/move/crop row) -- the panel floats over the artwork, so the icons keep it
## small, and the tooltip carries the naming the labels used to. It has no title label either: it is
## only ever on screen in Curve mode, next to the pressed Curve toolbar button.
##
## Row 1 -- the two radio-style kind buttons, each filling half the row:
##
## - "Center" (QUAD)  -- one handle, anchored at the edge's chord midpoint.
## - "Ends"   (CUBIC) -- two handles, one anchored at each endpoint; the only kind that can make
##   an S-curve, and otherwise reachable only via the auto-fit-from-curved-neighbors side effect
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
## Row 2 -- two actions on the current selection:
##
## - "Mirror Ends" copies the last-dragged handle's bow onto the opposite endpoint, reflected, so
##   the curve becomes symmetric about its own middle. Only ever enabled while the selection is
##   actually CUBIC -- nothing else has a second slot to mirror onto.
## - "Match Vertices" copies a curve off another edge of the document that spans the same two
##   positions as a selected edge (CurveMatch) -- the coincident-but-unlinked edges two flush
##   shapes, a Border, or a mirrored duplicate leave lying on top of each other. It runs across the
##   whole edge selection (an edge with no coincident partner sits the click out), and where any of
##   them has several candidates the button draws a "[N]" count badge, each click rotating on.
##
## Row 3 -- Copy / Paste (CurveClipboard): lift the selected edge's bow into a session buffer, then
## stamp it onto any other edge(s), rebuilt in each target's own frame so it lands proportional
## instead of raw-offset-identical. These replaced the left toolbar's old "Copy Curve" button, whose
## 4-direction mirror popup was a different (and much narrower) idea of copying a curve; those 4
## directions survive only as the rebindable MIRROR_CURVE_* shortcut actions.
##
## Then the two checkboxes, both about how a bend-handle drag rounds (EditTool._drag_handle):
##
## - "Snap Handle Angle" (ctx.curve_angle_snap, opt-in) rounds the handle's angle around its own
##   anchor to a fixed increment -- same idea GradientSnapPanel's identically-named checkbox applies
##   to the gradient direction handle, sharing the same adjustable increment (see the bottom-right
##   Angle panel's second gauge, ChainSelectAnglePanel.set_handle_angle_snap_deg).
## - "Snap Handle Grid" (ctx.curve_handle_decimal_grid, ON by default) rounds the handle to the
##   nearest 0.1 cell, which is what curve handles always did unconditionally before this checkbox
##   existed. Turning it off is the only way to place a handle at a genuinely free position.
##
## Built entirely in _init() (no .tscn), same off-tree-timing reason as ViewOptionsPanel (see its
## own header comment): the shell calls set_kind() on this panel while it's still in a detached,
## not-yet-in-tree subtree during boot, where _ready() hasn't fired.

signal kind_picked(kind: int)
signal mirror_ends_requested
signal match_vertices_requested
signal copy_curve_requested
signal paste_curve_requested
signal angle_snap_toggled(on: bool)
signal handle_grid_toggled(on: bool)

const _BTN_H := 26.0
## Left-to-right button order, fewer handles first so the row reads as increasing freedom.
const _ORDER: Array[int] = [EdgeData.CurveKind.QUAD, EdgeData.CurveKind.CUBIC]
const _ICON := {
	EdgeData.CurveKind.QUAD: _Icon.Kind.CENTER,
	EdgeData.CurveKind.CUBIC: _Icon.Kind.ENDS,
}
const _TOOLTIP := {
	EdgeData.CurveKind.QUAD: "Bow from one handle at the edge's midpoint",
	EdgeData.CurveKind.CUBIC: "Bow from two handles, one at each endpoint — the only kind that can S-curve",
}

var _vb: VBoxContainer
var _group := ButtonGroup.new()
var _buttons: Dictionary[int, Button] = {}
var _mirror_btn: RichTooltipButton
var _match_btn: RichTooltipButton
var _match_icon: _Icon
var _copy_btn: RichTooltipButton
var _paste_btn: RichTooltipButton
var _angle_snap_check := CheckButton.new()
var _handle_grid_check := CheckButton.new()


func _init() -> void:
	add_theme_stylebox_override(&"panel", ThemeProvider.make_floating_panel_style())
	_vb = VBoxContainer.new()
	_vb.add_theme_constant_override(&"separation", 4)
	add_child(_vb)

	# allow_unpressed lets set_kind(-1) leave every button up for a mixed selection, which a
	# ButtonGroup otherwise forbids -- there is no honest button to press for "these edges differ".
	_group.allow_unpress = true
	var kind_row := _make_row()
	for kind in _ORDER:
		var b := _make_kind_button(kind)
		_buttons[kind] = b
		kind_row.add_child(b)
	_vb.add_child(kind_row)

	var action_row := _make_row()
	_mirror_btn = _make_action_button(_Icon.Kind.MIRROR,
		RichTooltip.title("Mirror Ends") + "\n" + RichTooltip.req("Needs a CUBIC selection")
		+ "\nCopy the handle you last dragged onto the other endpoint, mirrored,\nso the curve is symmetric about its middle",
		func() -> void: mirror_ends_requested.emit())
	action_row.add_child(_mirror_btn)
	_match_btn = _make_action_button(_Icon.Kind.MATCH,
		RichTooltip.title("Match Vertices") + "\n" + RichTooltip.req("Needs a selected edge with a coincident curve")
		+ "\nCopy the curve of another edge spanning the same two points\n(a flush neighbour shape, a border, a mirrored duplicate)\nApplies to every selected edge that has one; the badge\ncounts the alternatives, each click rotates on",
		func() -> void: match_vertices_requested.emit())
	_match_icon = _match_btn.get_child(0) as _Icon
	action_row.add_child(_match_btn)
	_vb.add_child(action_row)

	var clip_row := _make_row()
	_copy_btn = _make_action_button(_Icon.Kind.COPY,
		RichTooltip.title("Copy Curve") + "\n" + RichTooltip.req("Needs one selected edge")
		+ "\nLift this edge's bow into the curve buffer",
		func() -> void: copy_curve_requested.emit())
	clip_row.add_child(_copy_btn)
	_paste_btn = _make_action_button(_Icon.Kind.PASTE,
		RichTooltip.title("Paste Curve") + "\n" + RichTooltip.req("Needs a copied curve and selected edge(s)")
		+ "\nStamp the buffered bow onto every selected edge,\nrescaled and rotated to fit each one",
		func() -> void: paste_curve_requested.emit())
	clip_row.add_child(_paste_btn)
	_vb.add_child(clip_row)

	_angle_snap_check.text = "Snap Handle Angle"
	_angle_snap_check.focus_mode = Control.FOCUS_NONE
	_angle_snap_check.tooltip_text = "Snap a dragged bend handle's angle to a fixed increment,\ninstead of the usual decimal-grid rounding\n(pick the increment on the bottom-right Angle panel)"
	_angle_snap_check.toggled.connect(func(on: bool) -> void: angle_snap_toggled.emit(on))
	_vb.add_child(_angle_snap_check)

	_handle_grid_check.text = "Snap Handle Grid"
	_handle_grid_check.focus_mode = Control.FOCUS_NONE
	_handle_grid_check.set_pressed_no_signal(true)  # on by default -- see set_handle_grid / SettingsKeys.DEFAULT_CURVE_HANDLE_DECIMAL_GRID
	_handle_grid_check.tooltip_text = "Round a dragged bend handle to the nearest 0.1 cell.\nOff places handles at a genuinely free position\n(ignored while Snap Handle Angle is on)"
	_handle_grid_check.toggled.connect(func(on: bool) -> void: handle_grid_toggled.emit(on))
	_vb.add_child(_handle_grid_check)


func _make_row() -> HBoxContainer:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override(&"separation", 4)
	return hb


## The shared shell of every button in the panel: icon-only, no text, half-row wide (both children
## of a row expand equally, so a row always fills the panel's full width whatever the icons are).
func _make_icon_button(btn: Button, icon_kind: int, tip: String) -> Button:
	btn.text = ""
	btn.tooltip_text = tip
	btn.focus_mode = Control.FOCUS_NONE
	btn.custom_minimum_size = Vector2(0.0, _BTN_H)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.add_theme_stylebox_override(&"pressed", ThemeProvider.make_tool_active_style())
	btn.add_theme_stylebox_override(&"hover_pressed", ThemeProvider.make_tool_active_style())
	var icon := _Icon.new()
	icon.kind = icon_kind
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.add_child(icon)
	return btn


func _make_kind_button(kind: int) -> Button:
	var b := RichTooltipButton.new()
	_make_icon_button(b, _ICON[kind], RichTooltip.title(_kind_name(kind)) + "\n" + _TOOLTIP[kind])
	b.toggle_mode = true
	b.button_group = _group
	# `pressed`, not `toggled`: re-clicking the already-pressed kind should still fire (re-applying
	# it to a newly changed selection is a perfectly reasonable thing to want), and with
	# allow_unpress on, `toggled(false)` would otherwise emit a meaningless un-press.
	b.pressed.connect(func() -> void: kind_picked.emit(kind))
	# The icon tints itself from the button's pressed state, which set_pressed_no_signal skips.
	b.toggled.connect(func(_on: bool) -> void: (b.get_child(0) as Control).queue_redraw())
	return b


## A momentary (non-toggle) action button, disabled until the shell says otherwise.
func _make_action_button(icon_kind: int, tip: String, on_press: Callable) -> RichTooltipButton:
	var b := RichTooltipButton.new()
	_make_icon_button(b, icon_kind, tip)
	b.disabled = true
	b.pressed.connect(on_press)
	return b


static func _kind_name(kind: int) -> String:
	return "Center" if kind == EdgeData.CurveKind.QUAD else "Ends"


## Seeds which button reads as active without emitting kind_picked. `kind` is an EdgeData.CurveKind,
## or -1 for "no single answer" (a mixed selection). STRAIGHT has no button of its own, so it lands
## here the same way -1 does: both buttons up, which is the honest reading of "this edge doesn't
## bow yet".
func set_kind(kind: int) -> void:
	for k in _buttons:
		_buttons[k].set_pressed_no_signal(k == kind)
		(_buttons[k].get_child(0) as Control).queue_redraw()


## Enables the Mirror Ends action. The shell turns it on only while the selection is entirely
## CUBIC (editor_shell._sync_curve_kind_panel) -- nothing else has two slots to mirror between.
func set_mirror_enabled(on: bool) -> void:
	_set_action_enabled(_mirror_btn, on)


## Test seam: the Mirror Ends action button.
func mirror_button() -> Button:
	return _mirror_btn


## Enables/badges the Match Vertices action from the most coincident curved edges the shell found
## for any one selected edge (editor_shell._curve_match_count). `count` 0 disables it; 1
## leaves the bare icon (there's nothing to rotate through); 2+ draws a "[N]" badge, so the user can
## see there are alternatives before clicking again to reach them.
func set_match_state(count: int) -> void:
	_set_action_enabled(_match_btn, count > 0)
	_match_icon.badge = "" if count <= 1 else "[%d]" % count
	_match_icon.queue_redraw()


## Test seam: the Match Vertices action button.
func match_button() -> Button:
	return _match_btn


## The Match Vertices count badge ("" when there's nothing to rotate through) -- test/UI seam.
func match_badge() -> String:
	return _match_icon.badge


## Enables Copy (one selected edge to lift a curve from) and Paste (a filled buffer + selected
## edges to stamp it onto) -- see editor_shell._sync_curve_kind_panel.
func set_clipboard_state(copy_on: bool, paste_on: bool) -> void:
	_set_action_enabled(_copy_btn, copy_on)
	_set_action_enabled(_paste_btn, paste_on)


## Test seams: the Copy / Paste curve buttons.
func copy_button() -> Button:
	return _copy_btn


func paste_button() -> Button:
	return _paste_btn


func _set_action_enabled(btn: Button, on: bool) -> void:
	btn.disabled = not on
	(btn.get_child(0) as Control).queue_redraw()  # the icon dims itself from `disabled`, which fires no signal


## Seeds the Snap Handle Angle checkbox (from ctx.curve_angle_snap at boot) without emitting
## angle_snap_toggled.
func set_angle_snap(on: bool) -> void:
	_angle_snap_check.set_pressed_no_signal(on)


func angle_snap() -> bool:
	return _angle_snap_check.button_pressed


## Test seam: the Snap Handle Angle checkbox.
func angle_snap_checkbox() -> CheckButton:
	return _angle_snap_check


## Seeds the Snap Handle Grid checkbox (from ctx.curve_handle_decimal_grid at boot) without emitting
## handle_grid_toggled.
func set_handle_grid(on: bool) -> void:
	_handle_grid_check.set_pressed_no_signal(on)


func handle_grid() -> bool:
	return _handle_grid_check.button_pressed


## Test seam: the Snap Handle Grid checkbox.
func handle_grid_checkbox() -> CheckButton:
	return _handle_grid_check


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
## and never by assigning `size` -- see ThemeProvider.make_floating_panel_style for both caching-lag bugs.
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


## Draw-only child of each button: paints the action's icon, tinted by its parent's pressed/disabled
## state, plus (Match Vertices only) a small candidate-count badge. Kept as an inner class so the
## whole panel stays one file, same shape as ReferencePanel's own _Icon.
class _Icon extends Control:
	enum Kind { CENTER, ENDS, MIRROR, MATCH, COPY, PASTE }

	var kind: int = Kind.CENTER
	var badge: String = ""  ## Match Vertices' "[N]" candidate count; "" draws nothing

	func _draw() -> void:
		var parent := get_parent() as Button
		var col := ThemeProvider.COLOR_TEXT
		if parent != null:
			if parent.disabled:
				col = Color(col, col.a * 0.4)
			elif parent.button_pressed:
				col = ThemeProvider.COLOR_TEXT_BRIGHT
		var c := size * 0.5
		if not badge.is_empty():
			c.x -= 8.0  # make room on the right for the count
		match kind:
			Kind.CENTER:
				# One handle at the chord midpoint: an arc bowing up off its chord, with a stalk from
				# the chord's middle to the single control dot.
				_draw_quad(c, col)
				draw_line(c + Vector2(0.0, 5.0), c + Vector2(0.0, -6.0), Color(col, col.a * 0.5), 1.0)
				draw_circle(c + Vector2(0.0, -6.0), 2.5, col)
			Kind.ENDS:
				# Two endpoint handles -- an S, the only shape a CUBIC can make and a QUAD can't,
				# with a dot on each end's control point.
				_draw_cubic(c, col)
				draw_line(c + Vector2(-9.0, 5.0), c + Vector2(-3.0, -4.0), Color(col, col.a * 0.5), 1.0)
				draw_line(c + Vector2(9.0, -5.0), c + Vector2(3.0, 4.0), Color(col, col.a * 0.5), 1.0)
				draw_circle(c + Vector2(-3.0, -4.0), 2.5, col)
				draw_circle(c + Vector2(3.0, 4.0), 2.5, col)
			Kind.MIRROR:
				# One bow and its reflection across a dashed vertical axis -- "make the far end match
				# the end I just shaped".
				_draw_half_arc(c, col, false)
				_draw_half_arc(c, col, true)
				for i in 4:
					var y := c.y - 8.0 + float(i) * 4.5
					draw_line(Vector2(c.x, y), Vector2(c.x, y + 2.5), Color(col, col.a * 0.6), 1.0)
			Kind.MATCH:
				# The same bow twice, one solid and one ghosted right on top of it -- two edges
				# sharing both endpoints, which is exactly what the action looks for.
				draw_circle(c + Vector2(-9.0, 4.0), 2.0, col)
				draw_circle(c + Vector2(9.0, 4.0), 2.0, col)
				_draw_quad(c, Color(col, col.a * 0.45))
				_draw_quad(c + Vector2(0.0, 4.0), col)
			Kind.COPY:
				# Classic two-sheets copy motif.
				draw_rect(Rect2(c + Vector2(-8.0, -8.0), Vector2(10.0, 12.0)), Color(col, col.a * 0.55), false, 1.5)
				draw_rect(Rect2(c + Vector2(-2.0, -4.0), Vector2(10.0, 12.0)), col, false, 1.5)
			Kind.PASTE:
				# Clipboard: board + the clip tab on top.
				draw_rect(Rect2(c + Vector2(-7.0, -6.0), Vector2(14.0, 14.0)), col, false, 1.5)
				draw_rect(Rect2(c + Vector2(-4.0, -9.0), Vector2(8.0, 5.0)), col, true)
		if not badge.is_empty():
			var font := get_theme_default_font()
			if font != null:
				draw_string(font, Vector2(size.x - 20.0, size.y * 0.5 + 4.0), badge,
					HORIZONTAL_ALIGNMENT_RIGHT, 18.0, 10, col)

	## A shallow upward bow across the icon's width, on its chord's two endpoints.
	func _draw_quad(c: Vector2, col: Color) -> void:
		var a := c + Vector2(-9.0, 4.0)
		var b := c + Vector2(9.0, 4.0)
		var ctrl := c + Vector2(0.0, -6.0)
		var pts := PackedVector2Array()
		for i in 13:
			var t := float(i) / 12.0
			pts.append(a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t))
		draw_polyline(pts, col, 1.5)

	func _draw_cubic(c: Vector2, col: Color) -> void:
		var p0 := c + Vector2(-9.0, 5.0)
		var p1 := c + Vector2(-3.0, -4.0)
		var p2 := c + Vector2(3.0, 4.0)
		var p3 := c + Vector2(9.0, -5.0)
		var pts := PackedVector2Array()
		for i in 17:
			var t := float(i) / 16.0
			var a01 := p0.lerp(p1, t)
			var a12 := p1.lerp(p2, t)
			var a23 := p2.lerp(p3, t)
			pts.append(a01.lerp(a12, t).lerp(a12.lerp(a23, t), t))
		draw_polyline(pts, col, 1.5)

	## Half of the Mirror icon: a quarter-ish bow on one side of the centre axis, `flipped` drawing
	## the mirrored copy on the other side.
	func _draw_half_arc(c: Vector2, col: Color, flipped: bool) -> void:
		var s := -1.0 if flipped else 1.0
		var a := c + Vector2(-9.0 * s, 7.0)
		var ctrl := c + Vector2(-7.0 * s, -7.0)
		var b := c + Vector2(-1.0 * s, -7.0)
		var pts := PackedVector2Array()
		for i in 11:
			var t := float(i) / 10.0
			pts.append(a.lerp(ctrl, t).lerp(ctrl.lerp(b, t), t))
		draw_polyline(pts, col, 1.5)
