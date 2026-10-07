class_name TileFlow
extends Container
## Lays its children out as a row-major grid of equal squares that always fills its width -- the
## Layers panel's grid view, one per expanded layer. Two sizing modes, because a fixed tile size and a
## fixed count per row cannot both hold once the width changes:
##   * Auto (`columns == 0`): `target` px is the wanted side; as many columns as fit, then every tile
##     is stretched so the row has no ragged gap on the right.
##   * N columns: side = width / N, `target` unused.
## The height follows the row count (`custom_minimum_size.y`), so the panel's list scrolls it like
## any other row. See .claude/docs/LAYERS_PANEL.md "Grid view".

const GAP := 4.0
const MIN_SIDE := 16.0

var _target := 56
var _columns := 0  # 0 = Auto
var _margin_left := 0.0
var _band := Color(0.0, 0.0, 0.0, 0.0)  # see set_band


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_PASS


func configure(target: int, columns: int) -> void:
	if target == _target and columns == _columns:
		return
	_target = target
	_columns = columns
	queue_sort()


## Left inset (px) -- the tree depth of the layer the tiles belong to.
func set_margin_left(px: float) -> void:
	_margin_left = px
	queue_sort()


## Background behind the tiles and their gaps (the Layers panel's depth band) -- transparent by default.
func set_band(c: Color) -> void:
	if c == _band:
		return
	_band = c
	queue_redraw()


func band() -> Color:
	return _band


func columns() -> int:
	return _columns


func _draw() -> void:
	if _band.a > 0.0:
		draw_rect(Rect2(0.0, 0.0, size.x, size.y + PanelRow.BAND_BLEED), _band)


## `Vector2i(columns, side)` for `width` px of room: Auto when `columns == 0`, else exactly `columns`.
## The side is whole px (no blurry half-pixel art) and never below MIN_SIDE; with no width yet (before
## the first layout) it is `target` in one column.
static func layout(width: float, target: int, columns: int, gap: float = GAP) -> Vector2i:
	if width <= 0.0:
		return Vector2i(1, maxi(target, int(MIN_SIDE)))
	var cols := columns
	if cols <= 0:
		cols = maxi(1, floori((width + gap) / (float(maxi(target, int(MIN_SIDE))) + gap)))
	var side := floori((width - gap * float(cols - 1)) / float(cols))
	return Vector2i(cols, maxi(side, int(MIN_SIDE)))


## Height the grid needs for `count` tiles in the given layout.
static func height_for(count: int, grid: Vector2i, gap: float = GAP) -> float:
	if count <= 0:
		return 0.0
	var rows := ceili(float(count) / float(grid.x))
	return float(rows * grid.y) + gap * float(rows - 1)


func _notification(what: int) -> void:
	if what != NOTIFICATION_SORT_CHILDREN:
		return
	var grid := layout(size.x - _margin_left, _target, _columns)
	var i := 0
	for child in get_children():
		var c := child as Control
		if c == null or not c.visible:
			continue
		var col := i % grid.x
		var row := i / grid.x
		fit_child_in_rect(c, Rect2(_margin_left + float(col) * (grid.y + GAP), float(row) * (grid.y + GAP), grid.y, grid.y))
		i += 1
	var h := height_for(i, grid)
	if not is_equal_approx(custom_minimum_size.y, h):
		custom_minimum_size = Vector2(0.0, h)  # parent re-lays out; the next sort lands on the same h
