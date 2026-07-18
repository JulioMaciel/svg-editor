class_name GamePreviewRenderer
extends Node
## Renders the active document exactly as the game would see it: rasterizes the exported SVG via
## the same thorvg path Godot's importer uses (Image.load_svg_from_string), at one or more
## requested resolution multiples of the logical `canvas_cells` frame (scale 1 = canvas_cells ×
## canvas_cells, the native game tile size; higher scales re-rasterize from the SVG at that many
## times the resolution — not a nearest-neighbor stretch — so curve/antialiasing quality at export
## time is inspectable). Each rendered raster — only if the library has any recipes — is re-run
## through ShaderCodegen.library_shader (the same marker-substitution shader the game ships) via an
## offscreen SubViewport, mirroring TextureBaker's bake lifecycle. Optionally (crisp_edges) a second
## such pass runs a hard alpha-threshold shader afterward, collapsing thorvg's antialiased edge
## coverage to binary in/out so diagonal/curved edges read as a clean stair-step instead of a blur
## under nearest-filter zoom (same crispness class axis-aligned edges already have for free). A
## debounce Timer collapses bursts of document edits into one render pass (one image per requested
## scale); `rendered` fires once per scale as each frame lands.

signal rendered(scale: int, texture: ImageTexture)

const DEBOUNCE_SEC := 0.25

## Hard alpha-threshold post-process: collapses antialiased edge coverage to fully in/out at the 50%
## line. Plain content-independent canvas_item shader — the real fix belongs in stronghold (this app
## never builds the game); prototyped here so the Preview dock can show the technique before it's
## handed off, same GLSL copy-paste-ready either way.
const _CRISP_SHADER_SRC := """
shader_type canvas_item;

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	COLOR = vec4(c.rgb, step(0.5, c.a));
}
"""

var _viewport: SubViewport
var _rect: TextureRect
var _timer: Timer
var _pending_doc: AssetDocument
var _pending_library: TextureLibrary
var _pending_scales: Array[int] = [1]
var _pending_crisp := false
var _last_hash: Dictionary[int, int] = {}


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	_rect = TextureRect.new()
	_rect.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_viewport.add_child(_rect)
	add_child(_viewport)
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.wait_time = DEBOUNCE_SEC
	_timer.timeout.connect(_on_timeout)
	add_child(_timer)


## Debounced entry point — call after any document/library/preview-resolution/crisp-toggle change.
## Collapses bursts (drags, autosave-adjacent edits) into a single render pass `DEBOUNCE_SEC` after
## the last call, one image per scale in `scales`.
func request(doc: AssetDocument, library: TextureLibrary, scales: Array[int], crisp_edges: bool = false) -> void:
	_pending_doc = doc
	_pending_library = library
	_pending_scales = scales
	_pending_crisp = crisp_edges
	_timer.start()


func _on_timeout() -> void:
	for scale in _pending_scales:
		await _render(_pending_doc, _pending_library, scale, _pending_crisp)


## The actual render at one scale. A library with no recipes and crisp_edges off resolves
## synchronously — the raw raster already *is* the game frame, no GPU round trip needed. Otherwise
## one GPU pass runs the marker-substitution shader (same as the game's import-time shader), and/or
## one more runs the crisp-edges threshold shader, chained in that order.
func _render(doc: AssetDocument, library: TextureLibrary, scale: int = 1, crisp_edges: bool = false) -> void:
	var svg := SvgExporter.to_svg(doc)
	var shader_src := ShaderCodegen.library_shader(library) if library.size() > 0 else ""
	var h := _content_hash(svg, shader_src, scale, crisp_edges)
	if _last_hash.get(scale, 0) == h:
		return
	var img := Image.new()
	var raster_scale := float(scale) / float(maxi(1, doc.px_per_cell))
	var err := img.load_svg_from_string(svg, raster_scale)
	if err != OK or img.get_width() <= 0:
		return
	_last_hash[scale] = h
	if library.size() == 0 and not crisp_edges:
		rendered.emit(scale, ImageTexture.create_from_image(img))
		return
	if library.size() > 0:
		img = await _run_shader_pass(img, shader_src, {"pattern_scale": _pattern_scale(doc.px_per_cell, scale)})
	if crisp_edges:
		img = await _run_shader_pass(img, _CRISP_SHADER_SRC, {})
	rendered.emit(scale, ImageTexture.create_from_image(img))


## Runs `img` through one offscreen shader pass, returning the rendered result. Shared by the
## library-recipe pass and the crisp-edges pass so both reuse the same SubViewport plumbing.
func _run_shader_pass(img: Image, shader_src: String, params: Dictionary) -> Image:
	var shader := Shader.new()
	shader.code = shader_src
	var mat := ShaderMaterial.new()
	mat.shader = shader
	for key in params:
		mat.set_shader_parameter(key, params[key])
	_rect.material = mat
	_rect.texture = ImageTexture.create_from_image(img)
	_rect.size = Vector2(img.get_width(), img.get_height())
	_viewport.size = Vector2i(img.get_width(), img.get_height())
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()


static func _content_hash(svg: String, shader_src: String, scale: int = 1, crisp_edges: bool = false) -> int:
	return hash("%s %s %d %s" % [svg, shader_src, scale, crisp_edges])


## Undoes a re-rasterized row's pixel-density change so its pattern matches the canvas/native
## frame: raster pixel = world_cell * scale, so multiplying the shader's pixel_uv by this recovers
## world-svg-pixel units regardless of which scale the row was rendered at.
static func _pattern_scale(px_per_cell: int, scale: int) -> float:
	return float(maxi(1, px_per_cell)) / float(maxi(1, scale))
