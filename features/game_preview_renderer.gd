class_name GamePreviewRenderer
extends Node
## Renders the active document exactly as the game would see it: rasterizes the exported SVG via
## the same thorvg path Godot's importer uses (Image.load_svg_from_string), scaled down to the
## logical `canvas_cells` frame size (not the export px_per_cell resolution — the game tile is
## canvas_cells × canvas_cells), then — only if the library has any recipes — re-runs that raster
## through ShaderCodegen.library_shader (the same marker-substitution shader the game ships) via an
## offscreen SubViewport, mirroring TextureBaker's bake lifecycle. A debounce Timer collapses bursts
## of document edits into one render; `rendered` fires once a frame has actually landed.

signal rendered(texture: ImageTexture)

const DEBOUNCE_SEC := 0.25

var _viewport: SubViewport
var _rect: TextureRect
var _timer: Timer
var _pending_doc: AssetDocument
var _pending_library: TextureLibrary
var _last_hash: int = 0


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


## Debounced entry point — call after any document/library change. Collapses bursts (drags,
## autosave-adjacent edits) into a single render `DEBOUNCE_SEC` after the last call.
func request(doc: AssetDocument, library: TextureLibrary) -> void:
	_pending_doc = doc
	_pending_library = library
	_timer.start()


func _on_timeout() -> void:
	_render(_pending_doc, _pending_library)


## The actual render. A library with no recipes resolves synchronously — the raw raster already
## *is* the game frame, no GPU round trip needed. A library with recipes needs one GPU pass
## through the shared marker-substitution shader, same as the game's import-time shader.
func _render(doc: AssetDocument, library: TextureLibrary) -> void:
	var svg := SvgExporter.to_svg(doc)
	var shader_src := ShaderCodegen.library_shader(library) if library.size() > 0 else ""
	var h := _content_hash(svg, shader_src)
	if h == _last_hash:
		return
	var img := Image.new()
	var scale := 1.0 / float(maxi(1, doc.px_per_cell))
	var err := img.load_svg_from_string(svg, scale)
	if err != OK or img.get_width() <= 0:
		return
	_last_hash = h
	if library.size() == 0:
		rendered.emit(ImageTexture.create_from_image(img))
		return
	var shader := Shader.new()
	shader.code = shader_src
	var mat := ShaderMaterial.new()
	mat.shader = shader
	_rect.material = mat
	_rect.texture = ImageTexture.create_from_image(img)
	_rect.size = Vector2(img.get_width(), img.get_height())
	_viewport.size = Vector2i(img.get_width(), img.get_height())
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	await RenderingServer.frame_post_draw
	var result := _viewport.get_texture().get_image()
	rendered.emit(ImageTexture.create_from_image(result))


static func _content_hash(svg: String, shader_src: String) -> int:
	return hash(svg + " " + shader_src)
