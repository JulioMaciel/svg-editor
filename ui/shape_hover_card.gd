class_name ShapeHoverCard
extends Control
## The Layers panel's hover preview: after a short dwell on a grid tile, a list row's icon or a layer's
## composite icon, a larger picture of the same cached art (`ThumbnailPainter`) with its name and a few
## detail lines (size in cells, layer path, badge notes) -- the name a tile does not draw, the detail an
## 18 px icon cannot show. Top-level and input-transparent, drawn LEFT of the dock (over the canvas
## edge) at the hovered item's height, clamped to the window. Owned and driven by `LayersPanel`.

const ART := 160.0
const PAD := 8.0
const GAP := 8.0  # between the card and the dock
const TITLE_H := 18.0
const LINE_H := 15.0
const TITLE_SIZE := 13
const TEXT_SIZE := 11

var _parts: Array[Dictionary] = []
var _title := ""
var _lines := PackedStringArray()


func _init() -> void:
	top_level = true
	z_index = 10
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Shows `parts` (each `{"art", "bbox", "lum", "area"}`) captioned `title` + `lines`, beside the item
## at global rect `anchor`, left of the dock whose left edge is `dock_left` (global x).
func show_card(anchor: Rect2, dock_left: float, parts: Array[Dictionary], title: String, lines: PackedStringArray) -> void:
	_parts = parts
	_title = title
	_lines = lines
	var s := card_size()
	var view := get_viewport_rect().size if is_inside_tree() else Vector2(INF, INF)
	var pos := Vector2(dock_left - GAP - s.x, anchor.get_center().y - s.y * 0.5)
	pos.x = maxf(pos.x, 0.0)
	pos.y = clampf(pos.y, 0.0, maxf(0.0, view.y - s.y))
	size = s
	global_position = pos
	visible = true
	queue_redraw()


func hide_card() -> void:
	visible = false


func is_showing() -> bool:
	return visible


func title() -> String:
	return _title


func card_size() -> Vector2:
	return Vector2(ART + PAD * 2.0, PAD + ART + PAD + TITLE_H + LINE_H * _lines.size() + PAD * 0.5)


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, ThemeProvider.COLOR_ISLAND_BG)
	draw_rect(rect, ThemeProvider.COLOR_ISLAND_BORDER, false, 1.0)
	var well := Rect2(PAD, PAD, ART, ART)
	draw_rect(well, ThumbnailPainter.well_color(ThumbnailPainter.mean_lum(_parts)))
	if ThumbnailPainter.union_bbox(_parts).has_area():
		ThumbnailPainter.draw_arts(self, _parts, well.grow(-4.0))
	var font := get_theme_default_font()
	if font == null:
		return
	var y := PAD + ART + PAD + TITLE_H - 4.0
	draw_string(font, Vector2(PAD, y), PanelRow.ellipsized(font, _title, ART, TITLE_SIZE),
		HORIZONTAL_ALIGNMENT_LEFT, ART, TITLE_SIZE, ThemeProvider.COLOR_TEXT_BRIGHT)
	for line in _lines:
		y += LINE_H
		draw_string(font, Vector2(PAD, y), PanelRow.ellipsized(font, line, ART, TEXT_SIZE),
			HORIZONTAL_ALIGNMENT_LEFT, ART, TEXT_SIZE, ThemeProvider.COLOR_KEYCAP_TEXT)
