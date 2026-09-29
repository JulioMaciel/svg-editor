class_name ThumbnailPainter
extends RefCounted
## The ONE way the Layers panel draws cached art (`FlatArt`, from `ShapeThumbnail`): grid tiles, list-row
## icons, layer composite icons and the hover card all come through here. Art is world-space (grid
## cells) and pre-triangulated, so a draw is one transform plus `canvas_item_add_triangle_array` per
## ring -- never a re-triangulation (CLAUDE.md "Face polygons are tessellated ... once").

## Mean luminance below which art is "dark" and gets the light well (house-style black outlines would
## vanish on the dark canvas colour).
const DARK_ART_LUM := 0.35


## `{"offset", "scale"}` mapping cell space into `rect` for art bounded by `bbox`, aspect kept and
## centred. `extent` > 0 fits a square of that many cells instead of the art's own bbox (a shared scale
## across tiles -- the grid's relative-scale mode), still centred on the art. A one-dimensional art (a
## hairline) is fitted by its long side alone.
static func fit(bbox: Rect2, rect: Rect2, extent: float = 0.0) -> Dictionary:
	if rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return {"offset": rect.position, "scale": 0.0}
	var w := maxf(bbox.size.x, 1e-3)
	var h := maxf(bbox.size.y, 1e-3)
	var s := minf(rect.size.x / w, rect.size.y / h)
	if extent > 0.0:
		s = minf(rect.size.x, rect.size.y) / extent
	var off := rect.position + (rect.size - Vector2(w, h) * s) * 0.5 - bbox.position * s
	return {"offset": off, "scale": s}


## Draws `art` (bounded by `bbox`) fitted into `rect` on `ci`, every colour's alpha times `alpha`.
static func draw_art(ci: CanvasItem, art: FlatArt, bbox: Rect2, rect: Rect2, alpha: float = 1.0, extent: float = 0.0) -> void:
	if art == null or art.is_empty():
		return
	var xf := fit(bbox, rect, extent)
	var s: float = xf["scale"]
	if s <= 0.0:
		return
	ci.draw_set_transform(xf["offset"], 0.0, Vector2(s, s))
	_submit(ci, art, alpha)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Draws several arts (each `{"art", "bbox"}`) as ONE picture fitted into `rect` by their union bbox --
## a layer's composite icon, its units in paint order. Arts are world-space, so no per-part offset.
static func draw_arts(ci: CanvasItem, parts: Array[Dictionary], rect: Rect2, alpha: float = 1.0) -> void:
	var union := union_bbox(parts)
	if union.size == Vector2.ZERO and parts.is_empty():
		return
	var xf := fit(union, rect)
	var s: float = xf["scale"]
	if s <= 0.0:
		return
	ci.draw_set_transform(xf["offset"], 0.0, Vector2(s, s))
	for p in parts:
		var art: FlatArt = p.get("art")
		if art != null:
			_submit(ci, art, alpha)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The bbox covering every part with art -- a zero Rect2 when none has any.
static func union_bbox(parts: Array[Dictionary]) -> Rect2:
	var have := false
	var out := Rect2()
	for p in parts:
		var art: FlatArt = p.get("art")
		if art == null or art.is_empty():
			continue
		var b: Rect2 = p["bbox"]
		out = b if not have else out.merge(b)
		have = true
	return out


## The well colour behind art of mean luminance `lum`: a light well for dark art, the canvas colour
## otherwise.
static func well_color(lum: float) -> Color:
	return ThemeProvider.COLOR_THUMB_WELL_LIGHT if lum < DARK_ART_LUM else ThemeProvider.COLOR_CANVAS_BG


## Area-weighted mean luminance of several parts (each `{"lum", "area"}`), 1.0 when there is no area.
static func mean_lum(parts: Array[Dictionary]) -> float:
	var total := 0.0
	var acc := 0.0
	for p in parts:
		var a: float = p.get("area", 0.0)
		total += a
		acc += a * float(p.get("lum", 1.0))
	return acc / total if total > 0.0 else 1.0


## A build is queued and there is no art yet: a faint dot in the well's centre.
static func draw_placeholder(ci: CanvasItem, rect: Rect2) -> void:
	var t := ThemeProvider.COLOR_TEXT
	ci.draw_circle(rect.get_center(), maxf(1.5, minf(rect.size.x, rect.size.y) * 0.06), Color(t.r, t.g, t.b, 0.25))


static func _submit(ci: CanvasItem, art: FlatArt, alpha: float) -> void:
	var rid := ci.get_canvas_item()
	for i in art.rings.size():
		var c := art.colors[i]
		c.a *= alpha
		RenderingServer.canvas_item_add_triangle_array(rid, art.indices[i], art.rings[i], PackedColorArray([c]))
