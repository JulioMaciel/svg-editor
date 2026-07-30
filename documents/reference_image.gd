class_name ReferenceImage
extends RefCounted
## A pasted raster image shown behind the grid as a tracing aid — never exported to SVG (the
## exporter only walks faces/edges). Persisted as an embedded base64 PNG in the .svgart JSON so a
## clipboard-pasted image (no source path) still survives reopen. Placement (`rect`) is in
## fractional grid cells, not snapped — a guide, not art geometry, so the integer-grid rule for
## faces/edges/vertices doesn't apply here.

const DEFAULT_OPACITY := 0.5

var texture: ImageTexture        # runtime-only, rebuilt from png_b64 on load; not serialized
var png_b64: String = ""         # source of truth for persistence
var rect: Rect2 = Rect2()        # placement in grid cells (fractional): position + size
var opacity: float = DEFAULT_OPACITY
var visible: bool = true


func is_empty() -> bool:
	return png_b64.is_empty()


## Adopts `img` as the reference: aspect-fit centered inside a `fit_cells`-side square, opacity
## reset, visible. `fit_cells` is just a placement anchor the caller resolves (e.g. the doc's
## tile_period if it has one) — this class stays doc-agnostic.
func set_from_image(img: Image, fit_cells: int) -> void:
	var png: PackedByteArray = img.save_png_to_buffer()
	png_b64 = Marshalls.raw_to_base64(png)
	texture = ImageTexture.create_from_image(img)
	rect = _fit_rect(img.get_width(), img.get_height(), fit_cells)
	opacity = DEFAULT_OPACITY
	visible = true


func to_json() -> Dictionary:
	if is_empty():
		return {}
	return {
		"png": png_b64,
		"x": rect.position.x, "y": rect.position.y,
		"w": rect.size.x, "h": rect.size.y,
		"opacity": opacity,
		"visible": visible,
	}


func from_json(d: Dictionary) -> void:
	png_b64 = String(d.get("png", ""))
	if is_empty():
		texture = null
		rect = Rect2()
		return
	rect = Rect2(
		float(d.get("x", 0.0)), float(d.get("y", 0.0)),
		float(d.get("w", 0.0)), float(d.get("h", 0.0)))
	opacity = float(d.get("opacity", DEFAULT_OPACITY))
	visible = bool(d.get("visible", true))
	var bytes: PackedByteArray = Marshalls.base64_to_raw(png_b64)
	var img := Image.new()
	if img.load_png_from_buffer(bytes) == OK:
		texture = ImageTexture.create_from_image(img)
	else:
		texture = null


## Maps a cell-space sub-rect of this image's current placement `rect` (e.g. a user-dragged crop
## selection) to pixel space in the source image — clamped to the image bounds and floored at a
## 1x1 minimum so a degenerate selection never yields an empty region. The caller applies the
## result via `crop_to`.
func crop_px_rect(cell_rect: Rect2) -> Rect2i:
	if texture == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return Rect2i()
	var tex_size := Vector2(texture.get_size())
	var frac_pos := (cell_rect.position - rect.position) / rect.size
	var frac_size := cell_rect.size / rect.size
	var px := Rect2(frac_pos * tex_size, frac_size * tex_size).intersection(Rect2(Vector2.ZERO, tex_size))
	var px_rect := Rect2i(px.position.round(), px.size.round())
	px_rect.size.x = maxi(px_rect.size.x, 1)
	px_rect.size.y = maxi(px_rect.size.y, 1)
	return px_rect


## Crops the source image to `px_rect` (pixel space) and rebuilds `png_b64`/`texture` from the
## retained region — pixel data only, does not touch `rect`; the caller repositions/resizes that
## to match (e.g. to the crop selection's own cell-space rect) so the visible placement stays put.
func crop_to(px_rect: Rect2i) -> void:
	if texture == null:
		return
	var region := texture.get_image().get_region(px_rect)
	png_b64 = Marshalls.raw_to_base64(region.save_png_to_buffer())
	texture = ImageTexture.create_from_image(region)


## Largest rect that fits `w`x`h` inside the `fit_cells` square without distortion, centered.
static func _fit_rect(w: int, h: int, fit_cells: int) -> Rect2:
	if w <= 0 or h <= 0 or fit_cells <= 0:
		return Rect2(Vector2.ZERO, Vector2(fit_cells, fit_cells))
	var scale: float = minf(float(fit_cells) / float(w), float(fit_cells) / float(h))
	var size_cells := Vector2(w, h) * scale
	var pos := (Vector2(fit_cells, fit_cells) - size_cells) * 0.5
	return Rect2(pos, size_cells)
