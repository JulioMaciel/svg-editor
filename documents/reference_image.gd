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


## Largest rect that fits `w`x`h` inside the `fit_cells` square without distortion, centered.
static func _fit_rect(w: int, h: int, fit_cells: int) -> Rect2:
	if w <= 0 or h <= 0 or fit_cells <= 0:
		return Rect2(Vector2.ZERO, Vector2(fit_cells, fit_cells))
	var scale: float = minf(float(fit_cells) / float(w), float(fit_cells) / float(h))
	var size_cells := Vector2(w, h) * scale
	var pos := (Vector2(fit_cells, fit_cells) - size_cells) * 0.5
	return Rect2(pos, size_cells)
