class_name ShapeTile
extends ShapeItem
## A shape unit in the Layers panel's grid view: its art (`ShapeThumbnail`) fitted to the tile's
## square -- aspect kept, centred, so every shape reads at one size whatever its real extent (or, in
## relative-scale mode, at the layer's shared scale). Same signals, state and gestures as the list's
## `_ShapeRow` (`ShapeItem`); only the layout differs: the eye sits in the top-right corner (shown on
## hover, or always while hidden / dimmed), badges in the top-left, side letters bottom-left, a
## reorder drop lands left/right of the tile. No name is drawn -- the hover card (or tooltip) carries
## it, with the shape's size in cells. A rename edits in a top-level strip over the bottom edge. The
## thumbnail state and the chrome shared with `LineTile` live in `look` (`TileLook`). Placed and sized
## by `TileFlow`. See .claude/docs/LAYERS_PANEL.md "Grid view".

const BADGE_R := 4.0
const BADGE_MIN_SIDE := 40.0  # below this the corner badges would cover the art
const SIDE_FONT_SIZE := 9
const INSET := TileLook.INSET
const RENAME_H := TileLook.RENAME_H
const RENAME_MIN_W := TileLook.RENAME_MIN_W


func _init() -> void:
	super()  # PanelRow's hover wiring
	custom_minimum_size = Vector2.ZERO  # TileFlow sets the size; PanelRow's row height does not apply


## `{"offset", "scale"}` mapping cell space to tile px -- see ThumbnailPainter.fit.
func art_transform() -> Dictionary:
	return look.art_transform(size)


func _eye_rect() -> Rect2:
	return TileLook.eye_rect(size)


func _rename_rect() -> Rect2:
	return TileLook.rename_rect(size)


func _rename_top_level() -> bool:
	return true


## Name, then the unit's extent in cells, then any badge explanation.
func tooltip_body() -> String:
	var t := _name
	var cells := look.size_text()
	if not cells.is_empty():
		t += "  ·  " + cells
	var badges := _badge_tooltip()
	if not badges.is_empty():
		t += "\n" + badges
	return t


func _draw() -> void:
	tooltip_text = ""  # the hover card (LayersPanel) shows tooltip_body() -- a tooltip would repeat it
	look.draw_base(self, size, _is_active, is_hover_lit(), (1.0 if _visible_on else TileLook.HIDDEN_ALPHA) * _preview_alpha)
	_draw_excluded_mark(Rect2(Vector2.ZERO, size).grow(-INSET))
	if is_layer_border:
		TileLook.draw_dashed_frame(self, size, _name_color(ThemeProvider.COLOR_TEXT))
	_draw_badges()
	TileLook.draw_eye_corner(self, size, _hovered or not _visible_on or _preview_alpha < 1.0, _visible_on, _preview_alpha)
	var drop := -1 if _drag_marker == DROP_NONE else (1 if _drag_marker == DROP_BEFORE else 0)
	look.draw_marks(self, size, _is_active, drop, _warning_text != "", _highlighted)
	tooltip_text = _warning_text


func _draw_badges() -> void:
	if size.x < BADGE_MIN_SIDE:
		return
	var x := INSET + BADGE_R + 3.0
	var y := INSET + BADGE_R + 3.0
	if _is_shape_component or _is_shape_instance:
		_draw_kind_badge(Vector2(x, y), BADGE_R)
		x += BADGE_R * 2.0 + 4.0
	if _tint_target:
		_draw_tint_badge(Vector2(x, y + 1.0), BADGE_R)
		x += BADGE_R * 2.0 + 4.0
	_draw_border_badge(Vector2(x, y), BADGE_R)  # nothing without a Border: its art is already in the picture
	if has_side_tag():
		var font := get_theme_default_font()
		if font != null:
			var text := _side_badge_text()
			var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIDE_FONT_SIZE).x
			var box := Rect2(INSET + 1.0, size.y - INSET - 13.0, tw + 6.0, 12.0)
			draw_rect(box, ThemeProvider.COLOR_ISLAND_BG)
			draw_string(font, Vector2(box.position.x + 3.0, box.end.y - 3.0), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, SIDE_FONT_SIZE, ThemeProvider.COLOR_TEXT_BRIGHT)


## Eye corner first (left: toggle, Ctrl+left: solo, right: preview alpha), else the body's context menu /
## modifier clicks -- the row's own order (`_ShapeRow._pre_input`).
func _pre_input(mb: InputEventMouseButton) -> bool:
	var on_eye := _eye_rect().has_point(mb.position)
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if on_eye:
			preview_alpha_requested.emit(get_screen_position() + mb.position)
		else:
			context_requested.emit(get_screen_position() + mb.position)
		return true
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	if on_eye:
		_eye_pressed(mb)
		return true
	return _modifier_click(mb)


func _get_drag_data(at_position: Vector2) -> Variant:
	if _eye_rect().has_point(at_position):
		return null
	return _begin_drag()


func _drop_before(at_position: Vector2) -> bool:
	return at_position.x < size.x * 0.5
