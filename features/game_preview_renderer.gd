class_name GamePreviewRenderer
extends Node
## Renders the active document exactly as the game would see it: rasterizes the exported SVG via
## the same thorvg path Godot's importer uses (Image.load_svg_from_string), at one or more
## requested resolution multiples of the logical `canvas_cells` frame (scale 1 = canvas_cells ×
## canvas_cells, the native game tile size; higher scales re-rasterize from the SVG at that many
## times the resolution — not a nearest-neighbor stretch — so curve/antialiasing quality at export
## time is inspectable). Each rendered raster — only if the library has any recipes — is re-run
## through ShaderCodegen.library_shader (the same marker-substitution shader the game ships) via an
## offscreen SubViewport, mirroring TextureBaker's bake lifecycle.
##
## Optionally (crisp_edges) also bakes two small control textures alongside the normal texture:
## `sdf_texture` (PolygonSdf.bake — a smooth analytic signed distance to the nearest face boundary,
## from the real geometry via FaceBoundarySampler, not derived from thorvg's raster) and
## `color_texture` (PolygonSdf.bake_color — hard nearest-neighbor "whose fill color wins here" per
## pixel, never blended). Kept apart deliberately, same split the game's own (now-removed) Shader
## Tiles feature used: a smoothly-antialiased edge needs the SDF, but the fill color must never be
## sampled from a texel that's blended toward a transparent/background texel's own (usually black)
## RGB — that produces a dark fringe right at the edge even though the alpha itself is correct (see
## DEVLOG 2026-07-17 (10)). Neither is reconstructed into a final image here: SDF's whole point —
## staying crisp at any zoom — only holds if the reconstruction shader runs at the actual *displayed*
## resolution each frame (fwidth needs the real on-screen derivative), not once at a fixed bake size.
## An earlier version baked the crisp pass here and it was barely better than plain antialiasing once
## zoomed (see DEVLOG 2026-07-17 (8)/(9)) — PreviewPanel's live draw is where the SDF shader actually
## runs now; this class just hands it the small control textures.
##
## A debounce Timer collapses bursts of document edits into one render pass (one image per requested
## scale); `rendered` fires once per scale as each frame lands.

signal rendered(scale: int, texture: ImageTexture, sdf_texture: ImageTexture, color_texture: ImageTexture)

const DEBOUNCE_SEC := 0.25

## How far (in grid cells) PolygonSdf.bake clamps/encodes distance — only needs headroom around the
## boundary itself, not the whole shape; the actual antialiasing width is screen-space-derived
## (fwidth), computed by whoever reconstructs the edge from this at draw time, not here.
const SDF_SPREAD_CELLS := 1.0

## Bake the SDF/color control textures at this many texels per grid cell, not 1:1 — a single-channel
## SDF baked at native resolution and bilinearly reconstructed visibly rounds convex corners (their
## true position lives at sub-texel precision the bake never captured, well-known SDF/font-rendering
## limitation — this is why MSDF exists for text, not applicable here). Supersampling shrinks the
## rounding radius by this factor without changing the shader/architecture at all — UV sampling
## already works at any bake resolution. See DEVLOG 2026-07-17 (12).
const SDF_BAKE_SUPERSAMPLE := 8
## Hard ceiling on the baked dimension (`canvas_cells * SDF_BAKE_SUPERSAMPLE`) regardless of canvas
## size — an authoring guardrail against a huge canvas making the (still O(pixels × segments), pure
## CPU) bake noticeably slow, same spirit as ShaderTileCell.MAX_RADIUS_CELLS.
const SDF_BAKE_MAX_CELLS := 256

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


## The actual render at one scale. A library with no recipes resolves the base texture
## synchronously — the raw raster already *is* the game frame, no GPU round trip needed. A library
## with recipes needs one GPU pass through the shared marker-substitution shader (same as the game's
## import-time shader). crisp_edges additionally bakes the small SDF + color control textures (pure
## CPU, no GPU pass — see class doc) that the caller reconstructs into a crisp edge at its own
## display time.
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
	if library.size() > 0:
		img = await _run_shader_pass(img, shader_src, {"pattern_scale": _pattern_scale(doc.px_per_cell, scale)})
	var sdf_tex: ImageTexture = null
	var color_tex: ImageTexture = null
	if crisp_edges:
		var polygons := FaceBoundarySampler.polygons(doc)
		var colors := FaceBoundarySampler.fill_colors(doc)
		var canvas_cells := maxi(1, doc.canvas_cells)
		var bake_cells := clampi(canvas_cells * SDF_BAKE_SUPERSAMPLE, 1, SDF_BAKE_MAX_CELLS)
		var cell_size := float(canvas_cells) / float(bake_cells)
		var sdf_img := PolygonSdf.bake(polygons, bake_cells, bake_cells, SDF_SPREAD_CELLS, cell_size)
		var color_img := PolygonSdf.bake_color(polygons, colors, bake_cells, bake_cells, cell_size)
		sdf_tex = ImageTexture.create_from_image(sdf_img)
		color_tex = ImageTexture.create_from_image(color_img)
	rendered.emit(scale, ImageTexture.create_from_image(img), sdf_tex, color_tex)


## Runs `img` through one offscreen shader pass, returning the rendered result. Used for the
## library-recipe pass (the only GPU pass left in this class).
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
