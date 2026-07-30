class_name ReferencePanel
extends VBoxContainer
## Reference-image controls: opacity, grow/shrink (+/- and, x10, ++/--), move, crop, snap-to-origin,
## and clear. Disabled (greyed, no-op) while no image is loaded. Emits changes so the shell updates
## the active document's ReferenceImage — mirrors ColorPanel's shape (plain Controls, signals out, no
## document access in here). No separate show/hide toggle -- dragging opacity to 0 already hides it,
## so a dedicated control would just be a second way to do the same thing. Move and Crop are both
## toggles that hand off to on-canvas mouse gestures (ReferenceTool's existing body-drag-to-move/
## corner-drag-to-resize for Move; a dragged selection for Crop, see ReferenceTool.start_crop)
## rather than doing anything themselves — set_move_active()/set_crop_active() are how the shell
## reflects the gesture's actual state (Enter/Esc/tool-switch/the other toggle) back onto these
## buttons without re-emitting move_toggled/crop_toggled. `Origin` is a plain momentary action, not a
## toggle -- moving a crop selection's own top-left corner off (0,0) is common (cropping never
## re-centers the placement), so this snaps it straight back. `Clear` sits on the opacity row as a
## small danger-red icon button (✕) rather than a full-width row of its own. The scale row is all
## icon buttons (no "Scale" label, no text) — ++/+/-/-- grow/shrink the reference image, and the
## trailing link-glyph toggle (`_link_drawing`) is a pure state flag with no handler of its own: the
## four scale buttons read its `button_pressed` at click time and pass it along on `scale_requested`
## so the shell can also scale the whole document's geometry by the same factor, anchored on the
## reference rect's center. Document vertices stay integer-grid by convention (see CLAUDE.md), so
## that scale always rounds to the nearest whole cell — lossy vs. the reference image's free float
## resize, by design.

signal opacity_changed(v: float)
signal scale_requested(up: bool, big: bool, scale_drawing: bool)
signal move_toggled(on: bool)
signal crop_toggled(on: bool)
signal move_to_origin_requested
signal clear_requested

const _COLOR_DANGER := Color("e57373")

var _opacity := HSlider.new()
var _clear := Button.new()
var _scale_up_big := Button.new()
var _scale_up := Button.new()
var _scale_down := Button.new()
var _scale_down_big := Button.new()
var _link_drawing := Button.new()
var _move := Button.new()
var _crop := Button.new()
var _to_origin := Button.new()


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
	_opacity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	opacity_row.add_child(_opacity)
	_clear.text = "✕"
	_clear.tooltip_text = "Clear the reference image"
	_clear.custom_minimum_size = Vector2(28, 0)
	_clear.add_theme_color_override("font_color", _COLOR_DANGER)
	_clear.add_theme_color_override("font_hover_color", _COLOR_DANGER)
	_clear.pressed.connect(func() -> void: clear_requested.emit())
	opacity_row.add_child(_clear)
	add_child(opacity_row)

	var scale_row := HBoxContainer.new()
	_scale_up_big.tooltip_text = "Grow the reference image x10"
	_scale_up_big.pressed.connect(func() -> void: scale_requested.emit(true, true, _link_drawing.button_pressed))
	_add_icon(_scale_up_big, _Icon.Kind.GROW_BIG)
	_scale_up.tooltip_text = "Grow the reference image"
	_scale_up.pressed.connect(func() -> void: scale_requested.emit(true, false, _link_drawing.button_pressed))
	_add_icon(_scale_up, _Icon.Kind.GROW)
	_scale_down.tooltip_text = "Shrink the reference image"
	_scale_down.pressed.connect(func() -> void: scale_requested.emit(false, false, _link_drawing.button_pressed))
	_add_icon(_scale_down, _Icon.Kind.SHRINK)
	_scale_down_big.tooltip_text = "Shrink the reference image x10"
	_scale_down_big.pressed.connect(func() -> void: scale_requested.emit(false, true, _link_drawing.button_pressed))
	_add_icon(_scale_down_big, _Icon.Kind.SHRINK_BIG)
	_link_drawing.toggle_mode = true
	_link_drawing.tooltip_text = "Also scale the whole drawing when growing/shrinking the reference image (rounded to the nearest whole grid cell)"
	_add_icon(_link_drawing, _Icon.Kind.LINK_DRAWING)
	for b in [_scale_up_big, _scale_up, _scale_down, _scale_down_big, _link_drawing]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scale_row.add_child(b)
	add_child(scale_row)

	var origin_row := HBoxContainer.new()
	_to_origin.text = "Origin"
	_to_origin.tooltip_text = "Move the reference image to grid position (0, 0), keeping its size -- handy after cropping"
	_to_origin.pressed.connect(func() -> void: move_to_origin_requested.emit())
	_move.text = "Move"
	_move.toggle_mode = true
	_move.tooltip_text = "Drag the reference image on canvas to move or resize it (body moves, corners rescale) -- press again or Esc to stop"
	_move.toggled.connect(func(on: bool) -> void: move_toggled.emit(on))
	_crop.text = "Crop"
	_crop.toggle_mode = true
	_crop.tooltip_text = "Drag the corners/edges on canvas to select the area to keep, then press this again or Enter to apply, Esc to cancel"
	_crop.toggled.connect(func(on: bool) -> void: crop_toggled.emit(on))
	for b in [_to_origin, _move, _crop]:
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		origin_row.add_child(b)
	add_child(origin_row)

	set_state(ReferenceImage.DEFAULT_OPACITY, false)


## Reflects the active document's reference state without re-emitting signals.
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
	_clear.disabled = not enabled


## Reflects whether the Reference tool is active for a plain move/resize (as opposed to idle or
## cropping) onto the button without re-emitting move_toggled -- same idiom as
## ToolBar.set_grid_scale_down_enabled.
func set_move_active(on: bool) -> void:
	_move.set_pressed_no_signal(on)


## Reflects the crop gesture's actual state (Enter/Esc/tool-switch/the Move toggle) onto the button
## without re-emitting crop_toggled.
func set_crop_active(on: bool) -> void:
	_crop.set_pressed_no_signal(on)


func _on_opacity(v: float) -> void:
	opacity_changed.emit(v)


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
