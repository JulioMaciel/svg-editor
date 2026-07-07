class_name CanvasBaker
extends Node
## Bakes one DocumentCanvas to a final flat Image for Atlas Export — fully resolving procedural
## texture-marker fills into real pixels, so nothing downstream needs the runtime marker-
## substitution shader. Reuses the same offscreen SubViewport/ShaderMaterial GPU-pass shape as
## GamePreviewRenderer._render, but at the canvas's actual export resolution (raster_scale 1.0 —
## SvgExporter already sizes the SVG at canvas_cells * px_per_cell, unlike GamePreviewRenderer's
## own low-resolution preview-scale convention) and pattern_scale 1.0 (raster px already equals
## world-svg px 1:1 at that resolution, no rescale needed). One SubViewport/TextureRect is reused
## across a whole batch export — no debounce/hash-cache, since a batch bakes each canvas exactly
## once.

var _viewport: SubViewport
var _rect: TextureRect


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_rect = TextureRect.new()
	_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_viewport.add_child(_rect)
	add_child(_viewport)


## Returns null (and logs) on SVG rasterization failure so one bad canvas can't abort a whole
## batch export.
func bake(canvas: DocumentCanvas, library: TextureLibrary) -> Image:
	var wrapped := AssetDocument.wrap_canvas(canvas)
	var svg := SvgExporter.to_svg(wrapped)
	var img := Image.new()
	var err := img.load_svg_from_string(svg, 1.0)
	if err != OK or img.get_width() <= 0:
		DebugLog.line("[atlas] failed to rasterize canvas '%s' (err %d)" % [canvas.name, err])
		return null
	if library.size() == 0:
		return img
	var shader := Shader.new()
	shader.code = ShaderCodegen.library_shader(library)
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("pattern_scale", 1.0)
	_rect.material = mat
	_rect.texture = ImageTexture.create_from_image(img)
	_rect.size = Vector2(img.get_width(), img.get_height())
	_viewport.size = Vector2i(img.get_width(), img.get_height())
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()
