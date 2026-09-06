class_name ReferencePanel
extends VBoxContainer
## Reference-image controls: opacity, grow/shrink (+/- and, x10, ++/--), move, crop, snap-to-origin,
## and activate/clear. Disabled (greyed, no-op) while no image is loaded -- EXCEPT `_ref_btn` (see
## below), which stays live so it can still activate the Reference tool with nothing loaded yet.
## Emits changes so the shell updates the active document's ReferenceImage — mirrors ColorPanel's
## shape (plain Controls, signals out, no document access in here). No separate show/hide toggle --
## dragging opacity to 0 already hides it, so a dedicated control would just be a second way to do
## the same thing. Move and Crop are both toggles that hand off to on-canvas mouse gestures
## (ReferenceTool's existing body-drag-to-move/corner-drag-to-resize for Move; a dragged selection
## for Crop, see ReferenceTool.start_crop) rather than doing anything themselves —
## set_move_active()/set_crop_active() are how the shell reflects the gesture's actual state (Enter/
## Esc/tool-switch/the other toggle) back onto these buttons without re-emitting
## move_toggled/crop_toggled. `Origin` is a plain momentary action, not a toggle -- moving a crop
## selection's own top-left corner off (0,0) is common (cropping never re-centers the placement), so
## this snaps it straight back.
##
## `_ref_btn` sits on the opacity row, right of the slider -- this used to be the main toolbar's
## standalone Reference button (`ToolBar.Btn.REFERENCE`, moved here 2026-08-07) fused with the old
## always-red `_clear` icon button it replaced outright. Two states, switched purely on whether a
## reference image is currently loaded (`_has_reference`, set by set_state's `enabled` param): empty
## -- draws the same picture-frame glyph the toolbar button always used, click emits
## `activate_requested` (shell activates the Reference tool, same as the old button did); loaded --
## draws that same glyph at rest, but swaps to a red ✕ the instant the mouse hovers it (`_hovering`),
## and a click always clears the reference (`clear_requested`) rather than activating the tool --
## Move (above) is the on-ramp into dragging an already-loaded image, so losing this button's
## activate-while-loaded behavior costs nothing. Hover-only red-X, not a permanent one, so the
## button doesn't read as "delete" at a glance while just browsing the panel.
##
## The scale row is all icon buttons (no "Scale" label, no text) — ++/+/-/-- grow/shrink the
## reference image, and the trailing link-glyph toggle (`_link_drawing`) is a pure state flag with no
## handler of its own: the four scale buttons read its `button_pressed` at click time and pass it
## along on `scale_requested` so the shell can also scale the whole document's geometry by the same
## factor, anchored on the reference rect's center. Document vertices stay integer-grid by convention
## (see CLAUDE.md), so that scale always rounds to the nearest whole cell — lossy vs. the reference
## image's free float resize, by design.

## Live value on every slider tick -- the shell applies it for the canvas redraw but takes no undo
## entry. `opacity_committed` is the drag's end (or an immediate click/keyboard jump with no drag in
## flight), which is where the shell lands the whole gesture as ONE undo step. Splitting them mirrors
## LayerOpacityPopup's previewed/committed pair; a bare HSlider has no commit moment of its own.
signal opacity_changed(v: float)
signal opacity_committed(v: float)
signal scale_requested(up: bool, big: bool, scale_drawing: bool)
signal move_toggled(on: bool)
signal crop_toggled(on: bool)
signal move_to_origin_requested
signal clear_requested
## `_ref_btn` clicked while no reference image is loaded -- the shell activates the Reference tool
## (ToolBar.Btn.REFERENCE), same as the old standalone toolbar button did.
signal activate_requested

const _COLOR_DANGER := Color("e57373")

var _opacity := HSlider.new()
var _opacity_dragging := false  # see _on_opacity: gates whether a value tick is also the commit
var _ref_btn := RichTooltipButton.new()
var _ref_icon: _RefIcon
var _has_reference := false
var _hovering := false
var _scale_up_big := RichTooltipButton.new()
var _scale_up := RichTooltipButton.new()
var _scale_down := RichTooltipButton.new()
var _scale_down_big := RichTooltipButton.new()
var _link_drawing := RichTooltipButton.new()
var _move := RichTooltipButton.new()
var _crop := RichTooltipButton.new()
var _to_origin := RichTooltipButton.new()


func _ready() -> void:
	var ol := Label.new()
	ol.text = "Opacity"
	add_child(ol)

	var opacity_row := HBoxContainer.new()
	_opacity.min_value = 0.0
	_opacity.max_value = 1.0
	_opacity.step = 0.05
	_opacity.value = ReferenceImage.DEFAULT_OPACITY
	_opacity.value_changed.connect(_on_opacity)
	_opacity.drag_started.connect(_on_opacity_drag.bind(true))
	_opacity.drag_ended.connect(func(_changed: bool) -> void: _on_opacity_drag(false))
	_opacity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opacity_row.add_child(_opacity)
	_ref_btn.text = ""
	_ref_btn.tooltip_text = RichTooltip.title("Reference") + "\nClick to activate"
	_ref_btn.custom_minimum_size = Vector2(28, 0)
	_ref_btn.focus_mode = Control.FOCUS_NONE
	_ref_btn.mouse_entered.connect(func() -> void: _hovering = true; _ref_icon.queue_redraw())
	_ref_btn.mouse_exited.connect(func() -> void: _hovering = false; _ref_icon.queue_redraw())
	_ref_btn.pressed.connect(func() -> void:
		if _has_reference:
			clear_requested.emit()
		else:
			activate_requested.emit())
	_ref_icon = _RefIcon.new()
	_ref_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ref_icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ref_icon.panel = self
	_ref_btn.add_child(_ref_icon)
	opacity_row.add_child(_ref_btn)
	add_child(opacity_row)

	var scale_row := HBoxContainer.new()
	_scale_up_big.tooltip_text = RichTooltip.title("Grow ×10")
	_scale_up_big.pressed.connect(func() -> void: scale_requested.emit(true, true, _link_drawing.button_pressed))
	_add_icon(_scale_up_big, _Icon.Kind.GROW_BIG)
	_scale_up.tooltip_text = RichTooltip.title("Grow")
	_scale_up.pressed.connect(func() -> void: scale_requested.emit(true, false, _link_drawing.button_pressed))
	_add_icon(_scale_up, _Icon.Kind.GROW)
	_scale_down.tooltip_text = RichTooltip.title("Shrink")
	_scale_down.pressed.connect(func() -> void: scale_requested.emit(false, false, _link_drawing.button_pressed))
	_add_icon(_scale_down, _Icon.Kind.SHRINK)
	_scale_down_big.tooltip_text = RichTooltip.title("Shrink ×10")
	_scale_down_big.pressed.connect(func() -> void: scale_requested.emit(false, true, _link_drawing.button_pressed))
	_add_icon(_scale_down_big, _Icon.Kind.SHRINK_BIG)
	_link_drawing.toggle_mode = true
	_link_drawing.tooltip_text = RichTooltip.title("Link Drawing") + "\nAlso scales the drawing when resizing\n(rounded to nearest grid cell)"
	_add_icon(_link_drawing, _Icon.Kind.LINK_DRAWING)
	for b in [_scale_up_big, _scale_up, _scale_down, _scale_down_big, _link_drawing]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scale_row.add_child(b)
	add_child(scale_row)

	var origin_row := HBoxContainer.new()
	_to_origin.text = "Origin"
	_to_origin.tooltip_text = "Move to (0,0), keep size\nHandy after cropping"
	_to_origin.pressed.connect(func() -> void: move_to_origin_requested.emit())
	_move.text = "Move"
	_move.toggle_mode = true
	_move.tooltip_text = "Drag on canvas to move or resize\n(body moves, corners rescale)\n%s or click again to stop" % RichTooltip.key("Esc")
	_move.toggled.connect(func(on: bool) -> void: move_toggled.emit(on))
	_crop.text = "Crop"
	_crop.toggle_mode = true
	_crop.tooltip_text = "Drag corners/edges to pick the area to keep\n%s or click again to apply, %s to cancel" % [RichTooltip.key("Enter"), RichTooltip.key("Esc")]
	_crop.toggled.connect(func(on: bool) -> void: crop_toggled.emit(on))
	for b in [_to_origin, _move, _crop]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		origin_row.add_child(b)
	add_child(origin_row)

	set_state(ReferenceImage.DEFAULT_OPACITY, false)


## Reflects the active document's reference state without re-emitting signals. `_ref_btn` is
## deliberately never disabled here (unlike every other control on this panel) -- it must stay
## clickable with no image loaded so it can activate the Reference tool.
func set_state(opacity: float, enabled: bool) -> void:
	_opacity.set_value_no_signal(opacity)
	_opacity.editable = enabled
	_scale_up_big.disabled = not enabled
	_scale_up.disabled = not enabled
	_scale_down.disabled = not enabled
	_scale_down_big.disabled = not enabled
	_link_drawing.disabled = not enabled
	_move.disabled = not enabled
	_crop.disabled = not enabled
	_to_origin.disabled = not enabled
	_has_reference = enabled
	_ref_btn.tooltip_text = (RichTooltip.title("Reference") + "\n%s to clear" % RichTooltip.key("Click")) if enabled else (RichTooltip.title("Reference") + "\nClick to activate")
	_ref_icon.queue_redraw()


## Reflects whether the Reference tool is active for a plain move/resize (as opposed to idle or
## cropping) onto the button without re-emitting move_toggled -- same idiom as
## ToolBar.set_grid_scale_down_enabled.
func set_move_active(on: bool) -> void:
	_move.set_pressed_no_signal(on)


## Reflects the crop gesture's actual state (Enter/Esc/tool-switch/the Move toggle) onto the button
## without re-emitting crop_toggled.
func set_crop_active(on: bool) -> void:
	_crop.set_pressed_no_signal(on)


## A click/keyboard jump on the slider changes the value without ever starting a drag, so with no
## drag in flight the tick IS the commit; during a drag only the release commits (_on_opacity_drag).
func _on_opacity(v: float) -> void:
	opacity_changed.emit(v)
	if not _opacity_dragging:
		opacity_committed.emit(v)


func _on_opacity_drag(started: bool) -> void:
	_opacity_dragging = started
	if not started:
		opacity_committed.emit(_opacity.value)


## Strips the button's text and paints a small vector glyph over it instead (same "draw-only child
## Control" idiom as ToolButton._Glyph, trimmed down: no label/keycaps, this row has neither).
func _add_icon(btn: Button, kind: int) -> void:
	btn.text = ""
	btn.custom_minimum_size = Vector2(0, 24)
	var icon := _Icon.new()
	icon.kind = kind
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	btn.add_child(icon)


## Draw-only glyphs for the scale row's icon buttons.
class _Icon extends Control:
	enum Kind { GROW, SHRINK, GROW_BIG, SHRINK_BIG, LINK_DRAWING }
	var kind: int = Kind.GROW

	func _draw() -> void:
		var col := ThemeProvider.COLOR_TEXT
		var c := size * 0.5
		var r := 6.0
		match kind:
			Kind.GROW:
				_draw_plus(c, r, col)
			Kind.SHRINK:
				_draw_minus(c, r, col)
			Kind.GROW_BIG:
				_draw_plus(c, r, col)
				draw_arc(c, r + 4.0, 0.0, TAU, 20, col, 1.5)
			Kind.SHRINK_BIG:
				_draw_minus(c, r, col)
				draw_arc(c, r + 4.0, 0.0, TAU, 20, col, 1.5)
			Kind.LINK_DRAWING:
				# Two overlapping rings -- a chain-link motif for "the drawing scales along with
				# the reference image", distinct from the plain grow/shrink glyphs above.
				draw_arc(c + Vector2(-r * 0.4, 0.0), r * 0.65, 0.0, TAU, 16, col, 2.0)
				draw_arc(c + Vector2(r * 0.4, 0.0), r * 0.65, 0.0, TAU, 16, col, 2.0)

	func _draw_plus(c: Vector2, r: float, col: Color) -> void:
		draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 2.0)
		draw_line(c + Vector2(0.0, -r), c + Vector2(0.0, r), col, 2.0)

	func _draw_minus(c: Vector2, r: float, col: Color) -> void:
		draw_line(c + Vector2(-r, 0.0), c + Vector2(r, 0.0), col, 2.0)


## _ref_btn's glyph: the same picture-frame-plus-mountain glyph ToolButton.Glyph.REFERENCE always
## drew (copied, not shared -- ToolButton's glyph draw code lives on a class this panel doesn't use)
## while idle, or while loaded-but-not-hovered; swaps to a red ✕ the instant a reference image is
## loaded AND the mouse is over the button -- see ReferencePanel doc comment.
class _RefIcon extends Control:
	var panel: ReferencePanel

	func _draw() -> void:
		var c := size * 0.5
		var r := 8.0
		if panel != null and panel._has_reference and panel._hovering:
			var col := ReferencePanel._COLOR_DANGER
			draw_line(c + Vector2(-r, -r), c + Vector2(r, r), col, 2.0)
			draw_line(c + Vector2(-r, r), c + Vector2(r, -r), col, 2.0)
			return
		var col := ThemeProvider.COLOR_TEXT
		draw_rect(Rect2(c - Vector2(r, r * 0.8), Vector2(r * 2.0, r * 1.6)), col, false, 2.0)
		var tri := PackedVector2Array([
			c + Vector2(-r * 0.6, r * 0.6),
			c + Vector2(0.0, -r * 0.2),
			c + Vector2(r * 0.6, r * 0.6),
		])
		draw_colored_polygon(tri, col)
