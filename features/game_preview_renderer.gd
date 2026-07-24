class_name GamePreviewRenderer
extends Node
## Renders the active document exactly as the game would see it: rasterizes the exported SVG via
## the same thorvg path Godot's importer uses (Image.load_svg_from_string), at one or more
## requested resolution multiples of the doc's native export frame (see ExportBounds — a
## tile_period>0 doc's frame is that exact period square; a freeform doc's frame is its computed
## geometry bbox, possibly non-square; scale 1 = that frame's own pixel size; higher scales
## re-rasterize from the SVG at that many times the resolution — not a nearest-neighbor stretch —
## so curve/antialiasing quality at export time is inspectable). Each rendered raster — only if the
## library has any recipes — is re-run
## through ShaderCodegen.library_shader (the same marker-substitution shader the game ships) via an
## offscreen SubViewport, mirroring TextureBaker's bake lifecycle.
##
## Optionally (crisp_edges) also bakes three small control textures alongside the normal texture:
## `sdf_texture` (PolygonSdf.bake — a smooth analytic signed distance to the nearest face boundary,
## from the real geometry via FaceBoundarySampler, not derived from thorvg's raster),
## `color_texture` (PolygonSdf.bake_color — hard nearest-neighbor "whose fill color wins here" per
## pixel, never blended), and `light_texture` (LightField.bake_multiplier — the doc's own lights/
## shadows, see CLAUDE.md "Lighting"; live here so dragging a light's handles shows its effect in
## the Preview dock immediately, same debounce every other live edit already rides — the atlas
## export path bakes this permanently into color_texture instead, see AtlasExportCoordinator, so
## there is no separate "light atlas" to ship). Kept apart deliberately, same split the game's own (now-removed) Shader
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

signal rendered(scale: int, texture: ImageTexture, sdf_texture: ImageTexture, color_texture: ImageTexture, light_texture: ImageTexture)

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
## Hard ceiling on the baked dimension (`longest_side * SDF_BAKE_SUPERSAMPLE`) regardless of frame
## size — an authoring guardrail against a huge frame making the (still O(pixels × segments), pure
## CPU) bake noticeably slow, same spirit as ShaderTileCell.MAX_RADIUS_CELLS.
const SDF_BAKE_MAX_CELLS := 256

## The live SDF-reconstruction shader — canonical copy, so the Preview dock's live draw
## (PreviewPanel._TiledPreview) matches the game-facing atlas shader's own reconstruction math
## exactly (CRISP_EDGE_ATLAS_SHADER_SRC below reuses the same fragment logic, just with an added
## per-instance UV remap — see its own doc). Samples `color_tex` (PolygonSdf.bake_color — "whose
## fill color wins here," see its own doc) and `sdf_tex` (smooth analytic distance —
## PolygonSdf.bake), reconstructing coverage via a screen-space `fwidth`-derived antialiasing band,
## deliberately narrowed (DEVLOG (13)/(14)) for a visibly sharper edge at the same per-fragment
## cost. `color_tex` is `filter_linear`, not nearest (DEVLOG (17)) — `bake_color` never leaves a
## transparent texel when the asset has at least one face (unlike the original raw raster, whose
## dark-fringe bug (DEVLOG (10)) motivated nearest-filtering in the first place — this is a
## different texture with a different guarantee), so linear-filtering it is safe, and it smooths
## the boundary *between two different faces of the same asset* (e.g. a terrain tile's texture
## patches, a tree's layered canopy blobs) — `sdf_tex` only ever smooths the outer silhouette
## against transparency, never internal same-asset seams, so without this those looked hard/blocky
## once real multi-face assets were tested. See .claude/docs/PREVIEW_CRISP_EDGES.md for the full
## history of what was tried and rejected before this. Single-sprite only (UV 0..1 = the whole
## texture) — NOT what ships to the game; see CRISP_EDGE_ATLAS_SHADER_SRC for the atlas/MultiMesh2D
## version that actually exports.
const CRISP_EDGE_SHADER_SRC := """
shader_type canvas_item;

uniform sampler2D sdf_tex : filter_linear;
uniform sampler2D color_tex : filter_linear;
uniform sampler2D light_tex : filter_linear;
uniform float spread_cells;

void fragment() {
	vec4 fill = texture(color_tex, UV);
	fill.rgb *= texture(light_tex, UV).rgb;
	float enc = texture(sdf_tex, UV).r;
	float d = (enc - 0.5) * 2.0 * spread_cells;
	// fwidth(d) alone is the widest antialiasing band that avoids aliasing; narrowing it (< 1.0)
	// trades a little of that safety margin for a visibly sharper edge — same 2 texture fetches
	// either way, zero runtime cost either way, purely a tuning constant. 0.25 is close to the
	// floor: thin enough to read as crisp, but still a true sub-pixel gradient rather than a hard
	// step (a literal 0 would reintroduce true aliasing/shimmer on a live, moving/zooming game
	// view). Never a hard cutoff regardless — that already failed once (broken-jaggy look, see
	// DEVLOG 2026-07-17 (11)); this stays a gradient, just a much snugger one.
	float aa = max(fwidth(d) * 0.25, 0.0001);
	float face_coverage = 1.0 - smoothstep(-aa, aa, d);
	COLOR = vec4(fill.rgb, face_coverage);
}
"""

## The GAME-FACING shader — what Atlas Export actually ships (AtlasExportCoordinator writes this
## verbatim as `crisp_edges_atlas.gdshader`). Same reconstruction math as CRISP_EDGE_SHADER_SRC
## above, plus a per-instance UV remap into a shared atlas: every packed sprite lives at its own
## rect within one shared `sdf_atlas`/`color_atlas` page pair (AtlasManifest v3 — one `page`/`rect`
## covers both, since both are packed from the same AtlasPacker.pack() call), so many sprites can
## batch into a single MultiMeshInstance2D drawcall per atlas page. `INSTANCE_CUSTOM` (Godot's
## per-instance custom-data vec4, set via `MultiMesh.set_instance_custom_data`) carries that
## instance's own atlas rect in UV space (xy = origin, zw = size) — this is MultiMesh-only by
## design; `INSTANCE_CUSTOM` isn't meaningful on a plain Sprite2D, so this shader is NOT a drop-in
## replacement for CRISP_EDGE_SHADER_SRC's single-sprite use. See .claude/docs/
## PREVIEW_CRISP_EDGES.md's "Recommended in-game usage pattern" for the full MultiMesh2D setup.
const CRISP_EDGE_ATLAS_SHADER_SRC := """
shader_type canvas_item;

uniform sampler2D sdf_atlas : filter_linear;
uniform sampler2D color_atlas : filter_linear;
uniform float spread_cells;

varying vec4 atlas_rect;

void vertex() {
	atlas_rect = INSTANCE_CUSTOM;
	// QuadMesh's own built-in UV is V-flipped relative to Godot's 2D CanvasItem convention (it's
	// built for 3D Y-up use, not 2D Y-down) -- sampling it as-is renders every instance upside down
	// in a MultiMeshInstance2D. Flip V back before remapping into this instance's atlas rect.
	vec2 quad_uv = vec2(UV.x, 1.0 - UV.y);
	UV = atlas_rect.xy + quad_uv * atlas_rect.zw;
}

void fragment() {
	vec4 fill = texture(color_atlas, UV);
	float enc = texture(sdf_atlas, UV).r;
	float d = (enc - 0.5) * 2.0 * spread_cells;
	float aa = max(fwidth(d) * 0.25, 0.0001);
	float face_coverage = 1.0 - smoothstep(-aa, aa, d);
	COLOR = vec4(fill.rgb, face_coverage);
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
	var light_tex: ImageTexture = null
	if crisp_edges:
		var bounds := ExportBounds.compute(doc)
		var polygons := ExportBounds.translate(FaceBoundarySampler.polygons(doc), -Vector2(bounds.position))
		var colors := FaceBoundarySampler.fill_colors(doc)
		var layer_ids := FaceBoundarySampler.layer_ids(doc)
		var dims := sdf_bake_dims(bounds.size.x, bounds.size.y)
		var bake_w: int = dims["bake_w"]
		var bake_h: int = dims["bake_h"]
		var cell_size: float = dims["cell_size"]
		var sdf_img := PolygonSdf.bake(polygons, bake_w, bake_h, SDF_SPREAD_CELLS, cell_size)
		var color_img := PolygonSdf.bake_color(polygons, colors, bake_w, bake_h, cell_size)
		var light_img := LightField.bake_multiplier(polygons, layer_ids, doc.lights.list(), bake_w, bake_h, cell_size)
		sdf_tex = ImageTexture.create_from_image(sdf_img)
		color_tex = ImageTexture.create_from_image(color_img)
		light_tex = ImageTexture.create_from_image(light_img)
	rendered.emit(scale, ImageTexture.create_from_image(img), sdf_tex, color_tex, light_tex)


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


## The SDF/color control-texture bake dimensions for a given `cells_w`x`cells_h` export frame (see
## ExportBounds), and the matching `cell_size` (PolygonSdf.bake's texel-index -> world-position
## scale, shared by both axes so texels stay square) — shared by this class's own crisp-edges branch
## and AtlasExportCoordinator (+ its two duplicate call sites), so the game-exported atlas control
## textures are baked exactly the same way the Preview dock's own live Crisp toggle already bakes
## them (see SDF_BAKE_SUPERSAMPLE/SDF_BAKE_MAX_CELLS above for why this isn't just the frame size
## itself). Supersamples/caps off the longer side so a non-square frame's texel density stays even.
static func sdf_bake_dims(cells_w: int, cells_h: int) -> Dictionary:
	var w := maxi(1, cells_w)
	var h := maxi(1, cells_h)
	var longest := maxi(w, h)
	var bake_longest := clampi(longest * SDF_BAKE_SUPERSAMPLE, 1, SDF_BAKE_MAX_CELLS)
	var cell_size := float(longest) / float(bake_longest)
	return {
		"bake_w": maxi(1, roundi(float(w) / cell_size)),
		"bake_h": maxi(1, roundi(float(h) / cell_size)),
		"cell_size": cell_size,
	}
