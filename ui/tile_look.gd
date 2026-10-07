class_name TileLook
extends RefCounted
## What every Layers grid tile shares, whatever it shows -- `ShapeTile` (a shape unit) and `LineTile`
## (a Line) extend different item bases, so this is composition: the thumbnail state (art, bbox,
## luminance, the relative-scale extent, a pending build), the geometry (well, eye corner, rename
## strip) and the drawing (state background, contrast well, art or placeholder, selection frame,
## drop bar, warning and highlight outlines, corner eye). See .claude/docs/LAYERS_PANEL.md "Grid view".

const INSET := 3.0  # tile edge -> well, and well -> art
const EYE_BOX := 16.0  # top-right square the eye glyph owns (hit + draw)
const EYE_R := 5.0
const HIDDEN_ALPHA := 0.3
const RENAME_H := 24.0
const RENAME_MIN_W := 120.0
const DROP_BAR_W := 3.0

var art: FlatArt
var bbox := Rect2()
var lum := 1.0  # the art's mean luminance -- picks the well colour
## Cells a whole tile spans in relative-scale mode (the layer's largest unit side), 0 = fit own bbox.
var extent := 0.0
## A thumbnail build is queued: draws a placeholder until the art lands (stale art stays drawn).
var pending := false


## Takes a `ShapeThumbnail` result (`{"art", "bbox", "lum"}`).
func set_thumb(thumb: Dictionary) -> void:
	art = thumb.get("art")
	bbox = thumb.get("bbox", Rect2())
	lum = thumb.get("lum", 1.0)
	pending = false


func has_art() -> bool:
	return art != null and not art.is_empty()


## The canvas-coloured (or light, for dark art) square the art sits in.
static func well_rect(size: Vector2) -> Rect2:
	return Rect2(Vector2.ZERO, size).grow(-INSET)


## Where the art is fitted: the well, one more inset in.
static func art_rect(size: Vector2) -> Rect2:
	return Rect2(Vector2.ZERO, size).grow(-INSET * 2.0)


static func eye_rect(size: Vector2) -> Rect2:
	return Rect2(size.x - EYE_BOX, 0.0, EYE_BOX, EYE_BOX)


## Bottom strip, at least RENAME_MIN_W wide -- placed top-level by PanelRow (`_rename_top_level`).
static func rename_rect(size: Vector2) -> Rect2:
	return Rect2(0.0, maxf(size.y - RENAME_H, 0.0), maxf(size.x, RENAME_MIN_W), RENAME_H)


## `ThumbnailPainter.fit` for this tile's art at `size`.
func art_transform(size: Vector2) -> Dictionary:
	return ThumbnailPainter.fit(bbox, art_rect(size), extent)


## Background, well and art (or placeholder). `alpha` dims the art (hidden, preview alpha).
func draw_base(ci: CanvasItem, size: Vector2, active: bool, hovered: bool, alpha: float) -> void:
	var rect := Rect2(Vector2.ZERO, size)
	ThemeProvider.draw_row_state_bg(ci, rect, active, hovered)
	var well := well_rect(size)
	if well.size.x <= 0.0 or well.size.y <= 0.0:
		return
	ci.draw_rect(well, ThumbnailPainter.well_color(lum))
	if has_art():
		ThumbnailPainter.draw_art(ci, art, bbox, art_rect(size), alpha, extent)
	elif pending:
		ThumbnailPainter.draw_placeholder(ci, well)


## A list row's small icon of the same art: contrast well, then art (fitted to its own bbox) or the
## placeholder. `rect` is the icon's square in the row.
func draw_icon(ci: CanvasItem, rect: Rect2, alpha: float) -> void:
	ci.draw_rect(rect, ThumbnailPainter.well_color(lum))
	var inner := rect.grow(-1.0)
	if has_art():
		ThumbnailPainter.draw_art(ci, art, bbox, inner, alpha)
	elif pending:
		ThumbnailPainter.draw_placeholder(ci, rect)


## Selection frame, drop bar (`drop_before`: -1 none, 1 before/left, 0 after/right), warning and
## highlight outlines.
func draw_marks(ci: CanvasItem, size: Vector2, active: bool, drop_before: int, warning: bool, highlighted: bool) -> void:
	var rect := Rect2(Vector2.ZERO, size)
	if active:
		ci.draw_rect(rect.grow(-1.0), ThemeProvider.COLOR_ACCENT, false, 2.0)
	if drop_before != -1:
		var x := 0.0 if drop_before == 1 else size.x - DROP_BAR_W
		ci.draw_rect(Rect2(x, 0.0, DROP_BAR_W, size.y), ThemeProvider.COLOR_ACCENT, true)
	if warning:
		ci.draw_rect(rect, ThemeProvider.COLOR_WARNING, false, 1.5)
	if highlighted:
		ci.draw_rect(rect, ThemeProvider.COLOR_ACCENT, false, 2.0)


## The corner eye -- on hover, or always while hidden or dimmed.
static func draw_eye_corner(ci: CanvasItem, size: Vector2, shown: bool, visible_on: bool, alpha: float) -> void:
	if not shown:
		return
	var ec := eye_rect(size).get_center()
	ci.draw_circle(ec, EYE_BOX * 0.45, ThemeProvider.COLOR_ISLAND_BG)
	PanelRow.draw_eye_glyph(ci, ec, EYE_R, visible_on, alpha)


## Dashed frame just inside the well -- a derived unit (a Border, a generated Layer Outline).
static func draw_dashed_frame(ci: CanvasItem, size: Vector2, col: Color) -> void:
	var r := well_rect(size)
	var c := Color(col.r, col.g, col.b, col.a * 0.6)
	ci.draw_dashed_line(r.position, Vector2(r.end.x, r.position.y), c, 1.0, 3.0)
	ci.draw_dashed_line(Vector2(r.end.x, r.position.y), r.end, c, 1.0, 3.0)
	ci.draw_dashed_line(r.end, Vector2(r.position.x, r.end.y), c, 1.0, 3.0)
	ci.draw_dashed_line(Vector2(r.position.x, r.end.y), r.position, c, 1.0, 3.0)


## "12×8.5 cells" for the art's extent -- "" without art.
func size_text() -> String:
	if not has_art():
		return ""
	return "%s×%s cells" % [_cells(bbox.size.x), _cells(bbox.size.y)]


static func _cells(v: float) -> String:
	return ("%.1f" % v).trim_suffix(".0")
