class_name ShapeTile
extends ShapeItem
## A shape unit in the Layers panel's grid view: its art (`ShapeThumbnail`) fitted to the tile's
## square -- aspect kept, centred, so every shape reads at one size whatever its real extent. Same
## signals, state and gestures as the list's `_ShapeRow` (`ShapeItem`); only the layout differs: the
## eye sits in the top-right corner (shown on hover, or always while hidden / dimmed), badges in the
## top-left, side letters bottom-left, a reorder drop lands left/right of the tile. No name is drawn --
## the tooltip carries it, with the shape's size in cells (the relative scale fitting erases). A
## rename edits in a top-level strip over the tile's bottom edge (`begin_rename`). Placed and sized by
## `TileFlow`.
## See .claude/docs/LAYERS_PANEL.md "Grid view".

const INSET := 3.0  # tile edge -> canvas-colour well, and well -> art
const EYE_BOX := 16.0  # top-right square the eye glyph owns (hit + draw)
const EYE_R := 5.0
const BADGE_R := 4.0
const BADGE_MIN_SIDE := 40.0  # below this the corner badges would cover the art
const HIDDEN_ALPHA := 0.3
const RENAME_H := 24.0
const RENAME_MIN_W := 120.0
const SIDE_FONT_SIZE := 9
const DROP_BAR_W := 3.0

var _art: FlatArt
var _bbox := Rect2()


func _init() -> void:
	super()  # PanelRow's hover wiring
	custom_minimum_size = Vector2.ZERO  # TileFlow sets the size; PanelRow's row height does not apply


## The unit's thumbnail -- `ShapeThumbnail.build`'s `art` and `bbox`.
func set_art(art: FlatArt, bbox: Rect2) -> void:
	_art = art
	_bbox = bbox
	queue_redraw()


func has_art() -> bool:
	return _art != null and not _art.is_empty()


## Where the art lands inside the tile, and at what scale: `{"offset", "scale"}` mapping cell space
## to tile px. A one-dimensional unit (a hairline) is fitted by its long side alone.
func art_transform() -> Dictionary:
	var well := Rect2(Vector2.ZERO, size).grow(-INSET * 2.0)
	var w := maxf(_bbox.size.x, 1e-3)
	var h := maxf(_bbox.size.y, 1e-3)
	var s := minf(well.size.x / w, well.size.y / h) if well.size.x > 0.0 and well.size.y > 0.0 else 0.0
	var off := well.position + (well.size - Vector2(w, h) * s) * 0.5 - _bbox.position * s
	return {"offset": off, "scale": s}


func _eye_rect() -> Rect2:
	return Rect2(size.x - EYE_BOX, 0.0, EYE_BOX, EYE_BOX)


func _rename_rect() -> Rect2:
	return Rect2(0.0, maxf(size.y - RENAME_H, 0.0), maxf(size.x, RENAME_MIN_W), RENAME_H)


## The field is wider than a small tile, so it goes TOP-LEVEL: a top-level Control is a GUI root, drawn
## AND picked above every sibling tile (a plain child only drew on top -- clicks on its overhang went
## to the next tile, which selected it and blurred-committed the half-typed name), and it escapes the
## dock's scroll clip. Kept inside the dock horizontally (the last column shifts it left). A scroll
## commits it, as a click elsewhere would: a top-level field cannot follow its tile.
func begin_rename() -> void:
	super()
	if not _renaming or _edit == null:
		return
	_edit.top_level = true
	var r := _rename_rect()
	var at := global_position + r.position
	var scroll := _scroll_container()
	if scroll != null:
		var bounds := scroll.get_global_rect()
		at.x = clampf(at.x, bounds.position.x, maxf(bounds.position.x, bounds.end.x - r.size.x))
		var bar := scroll.get_v_scroll_bar()
		if not bar.value_changed.is_connected(_on_scrolled_while_renaming):
			bar.value_changed.connect(_on_scrolled_while_renaming)
	_edit.global_position = at
	_edit.size = r.size


func _scroll_container() -> ScrollContainer:
	var n := get_parent()
	while n != null and not (n is ScrollContainer):
		n = n.get_parent()
	return n as ScrollContainer


func _on_scrolled_while_renaming(_value: float) -> void:
	if _renaming and _edit != null:
		_edit.release_focus()


## Name, then the unit's extent in cells, then any badge explanation.
func tooltip_body() -> String:
	var t := _name
	if has_art():
		t += "  ·  %s×%s cells" % [_cells(_bbox.size.x), _cells(_bbox.size.y)]
	var badges := _badge_tooltip()
	if not badges.is_empty():
		t += "\n" + badges
	return t


static func _cells(v: float) -> String:
	return ("%.1f" % v).trim_suffix(".0")


func _get_tooltip(at_position: Vector2) -> String:
	if _eye_rect().has_point(at_position):
		return "Right-click to set preview alpha"
	return tooltip_text


func _draw() -> void:
	tooltip_text = tooltip_body()
	var rect := Rect2(Vector2.ZERO, size)
	ThemeProvider.draw_row_state_bg(self, rect, _is_active, _hovered)
	var well := rect.grow(-INSET)
	if well.size.x > 0.0 and well.size.y > 0.0:
		draw_rect(well, ThemeProvider.COLOR_CANVAS_BG)
	_draw_art()
	if is_border or is_layer_border:
		_draw_dashed_frame(well, _name_color(ThemeProvider.COLOR_TEXT))
	if _is_active:
		draw_rect(rect.grow(-1.0), ThemeProvider.COLOR_ACCENT, false, 2.0)
	_draw_overlays()
	if _drag_marker != DROP_NONE:
		var x := 0.0 if _drag_marker == DROP_BEFORE else size.x - DROP_BAR_W
		draw_rect(Rect2(x, 0.0, DROP_BAR_W, size.y), ThemeProvider.COLOR_ACCENT, true)
	if _warning_text != "":
		tooltip_text += "\n" + _warning_text
		draw_rect(rect, ThemeProvider.COLOR_WARNING, false, 1.5)
	if _highlighted:
		draw_rect(rect, ThemeProvider.COLOR_ACCENT, false, 2.0)


## The art's pre-triangulated rings, submitted as-is under one transform -- no per-draw ear clipping
## (CLAUDE.md "Face polygons are tessellated ... once"). A hidden shape draws faint; the app-only
## preview alpha dims it too.
func _draw_art() -> void:
	if not has_art():
		return
	var xf := art_transform()
	var s: float = xf["scale"]
	if s <= 0.0:
		return
	var alpha := (1.0 if _visible_on else HIDDEN_ALPHA) * _preview_alpha
	draw_set_transform(xf["offset"], 0.0, Vector2(s, s))
	var ci := get_canvas_item()
	for i in _art.rings.size():
		var c := _art.colors[i]
		c.a *= alpha
		RenderingServer.canvas_item_add_triangle_array(ci, _art.indices[i], _art.rings[i], PackedColorArray([c]))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_overlays() -> void:
	if _hovered or not _visible_on or _preview_alpha < 1.0:
		var ec := _eye_rect().get_center()
		draw_circle(ec, EYE_BOX * 0.45, ThemeProvider.COLOR_ISLAND_BG)
		_draw_eye(ec, EYE_R, _visible_on)
	if size.x < BADGE_MIN_SIDE:
		return
	var x := INSET + BADGE_R + 3.0
	var y := INSET + BADGE_R + 3.0
	if _is_shape_component or _is_shape_instance:
		_draw_kind_badge(Vector2(x, y), BADGE_R)
		x += BADGE_R * 2.0 + 4.0
	if _tint_target:
		_draw_tint_badge(Vector2(x, y + 1.0), BADGE_R)
	if has_side_tag():
		var font := get_theme_default_font()
		if font != null:
			var text := _side_badge_text()
			var tw := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, SIDE_FONT_SIZE).x
			var box := Rect2(INSET + 1.0, size.y - INSET - 13.0, tw + 6.0, 12.0)
			draw_rect(box, ThemeProvider.COLOR_ISLAND_BG)
			draw_string(font, Vector2(box.position.x + 3.0, box.end.y - 3.0), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1, SIDE_FONT_SIZE, ThemeProvider.COLOR_TEXT_BRIGHT)


func _draw_dashed_frame(r: Rect2, col: Color) -> void:
	var c := Color(col.r, col.g, col.b, col.a * 0.6)
	draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), c, 1.0, 3.0)
	draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, c, 1.0, 3.0)
	draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), c, 1.0, 3.0)
	draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, c, 1.0, 3.0)


## Eye corner first (left: toggle, right: preview alpha), else the body's context menu / modifier
## clicks -- the row's own order (`_ShapeRow._pre_input`).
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
		_toggle_eye()
		return true
	return _modifier_click(mb)


func _get_drag_data(at_position: Vector2) -> Variant:
	if _eye_rect().has_point(at_position):
		return null
	return _begin_drag()


func _drop_before(at_position: Vector2) -> bool:
	return at_position.x < size.x * 0.5
