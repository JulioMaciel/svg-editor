class_name TracePreview
extends Control
## Trace Image's before / after pair (.claude/docs/RASTER_TRACE.md): the pasted raster on the left, the traced art
## (`FlatArt` of the converted grid asset, the cheap stand-in the Layers thumbnails use) on the right, each fitted
## into its own square. Pure drawing -- the controller pushes both in. Built in `_init()`.

const SIDE := 150.0
const GAP := 10.0

var _source: ImageTexture = null
var _art: FlatArt = null
var _bbox := Rect2()
var _busy: bool = false


func _init() -> void:
	custom_minimum_size = Vector2(SIDE * 2.0 + GAP, SIDE)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func set_source(img: Image) -> void:
	_source = ImageTexture.create_from_image(img) if img != null and not img.is_empty() else null
	queue_redraw()


## `art` null (or empty) clears the right-hand square.
func set_art(art: FlatArt) -> void:
	_art = art
	_bbox = art.bounds() if art != null and not art.is_empty() else Rect2()
	queue_redraw()


func set_busy(busy: bool) -> void:
	if busy == _busy:
		return
	_busy = busy
	queue_redraw()


func has_art() -> bool:
	return _art != null and not _art.is_empty()


func _draw() -> void:
	var left := Rect2(0.0, 0.0, SIDE, SIDE)
	var right := Rect2(SIDE + GAP, 0.0, SIDE, SIDE)
	draw_rect(left, ThemeProvider.COLOR_CANVAS_BG)
	draw_rect(right, ThemeProvider.COLOR_CANVAS_BG)
	if _source != null:
		var ts := Vector2(_source.get_size())
		var f := minf(SIDE / ts.x, SIDE / ts.y)
		draw_texture_rect(_source, Rect2(left.position + (left.size - ts * f) * 0.5, ts * f), false)
	if has_art():
		ThumbnailPainter.draw_art(self, _art, _bbox, right.grow(-4.0), 0.35 if _busy else 1.0)
	var font := get_theme_default_font()
	if _busy and font != null:
		draw_string(font, Vector2(right.position.x, right.position.y + SIDE * 0.5 + 5.0), "tracing...",
			HORIZONTAL_ALIGNMENT_CENTER, SIDE, 12, ThemeProvider.COLOR_TEXT_BRIGHT)
	draw_rect(left, ThemeProvider.COLOR_ISLAND_BORDER, false, 1.0)
	draw_rect(right, ThemeProvider.COLOR_ISLAND_BORDER, false, 1.0)
