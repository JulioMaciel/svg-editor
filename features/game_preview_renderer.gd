class_name GamePreviewRenderer
extends RefCounted
## Shared SDF-bake math + the game-facing crisp-edge shader for Atlas Export (AtlasExportCoordinator's
## own two duplicate call sites -- the cache-hit and fresh-bake prep branches). See .claude/docs/
## PREVIEW_CRISP_EDGES.md for the full history of what was tried and rejected before this technique.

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

## How many texels the COLOR control texture bakes at per SDF texel — decoupled from the SDF's own
## resolution because SDF edge crispness is resolution-independent (the runtime shader reconstructs
## it analytically from distance + fwidth, see the shader src below), but a baked gradient fill has
## real per-texel color content that DOES need real spatial resolution: at the SDF's own texel
## density a tight gradient (e.g. a small iris highlight spanning under 3 grid cells on a tall
## multi-part asset, where SDF_BAKE_MAX_CELLS caps the WHOLE asset's texel budget) visibly bands.
## Flat (non-gradient) fills are unaffected either way — zero spatial frequency, any resolution
## reproduces them exactly. See DEVLOG 2026-08-16. Taken literally by
## `AtlasExportCoordinator._bake_job`'s `needs_hi_res_color` fast path (same-day follow-up, DEVLOG
## "Flat-only assets skip the 4x color supersample entirely") — a flat/pattern-and-gradient-free
## asset's color pass is baked at the SDF's own coarser resolution and nearest-upscaled to this
## multiplier's dims instead of actually testing every polygon at the full supersampled density; the
## FINAL page still packs at this multiplier's size either way, only the compute cost differs.
const COLOR_BAKE_MULTIPLIER := 4

## How many sub-samples per axis PolygonSdf.bake_color averages over a texel that sits on a seam
## between two polygons (2 = 2x2 = 4 samples, 5 coverage levels). Every boundary INTERNAL to an
## asset's silhouette reaches the game through the color page alone -- `bake`'s SDF is a union, so it
## erases them -- and a hard per-texel winner there rendered them as pixel-grid stair steps: a
## hand-authored grid asset (whose black outline rims and shading blobs are all internal seams) read
## as pixel art in-game while an SVG asset came out smooth, purely because SVG outline ribbons survive
## the union and so ride the analytic SDF instead. Deliberately small: the color page is already
## COLOR_BAKE_MULTIPLIER times finer than an asset's world size, so 4 samples is enough to remove the
## staircase, and only seam texels (a perimeter, not an area) pay for them -- see
## `.claude/docs/PREVIEW_CRISP_EDGES.md` "Internal seams" for the measurement.
const COLOR_EDGE_SAMPLES := 2

## The color control texture's own bake dims — an EXACT integer multiple of `sdf_dims` (from
## sdf_bake_dims), so its placement rect within the shared atlas page layout stays exactly
## proportional to the SDF placement (same relative position/size, just COLOR_BAKE_MULTIPLIER times
## finer). This is what lets AtlasExportCoordinator reuse the ONE AtlasPacker.pack() layout for both
## textures (via AtlasPacker.scale_placements) instead of packing twice — a second independent pack
## call over independently-rounded item sizes could reorder/reshelf items differently than the SDF
## pass, desyncing the two texture sets' shared rect. Because the scale is an exact integer, UV =
## rect / page_dims stays the identical fraction whether measured in SDF-page pixels or
## COLOR-page pixels — AtlasManifest/the runtime shader need no changes at all.
static func color_bake_dims(sdf_dims: Dictionary) -> Dictionary:
	var bake_w: int = sdf_dims["bake_w"]
	var bake_h: int = sdf_dims["bake_h"]
	var cell_size: float = sdf_dims["cell_size"]
	return {
		"bake_w": bake_w * COLOR_BAKE_MULTIPLIER,
		"bake_h": bake_h * COLOR_BAKE_MULTIPLIER,
		"cell_size": cell_size / float(COLOR_BAKE_MULTIPLIER),
	}


## How many texels the SDF texture's own RENDER (shipped) resolution bakes at per SDF *packing*
## texel — 2026-08-16 follow-up sibling to COLOR_BAKE_MULTIPLIER, same rationale but for silhouette
## precision instead of color precision: `sdf_bake_dims` (below) is still what `AtlasPacker.pack()`
## uses for LAYOUT (item sizes/shelf math, and everything `AtlasManifest`/the whole-asset export
## cache records — `entry.rect`/`page_dims` stay expressed in THAT unscaled space, completely
## unaffected by this constant, see AtlasExportCoordinator.run_export's own comments), but a thin
## outline (a fraction of a grid cell wide) baked at `SDF_BAKE_MAX_CELLS`'s effective density on a
## large multi-part asset can end up under 2 texels wide — not just jagged, genuinely UNRESOLVED: no
## texel center ever lands solidly "inside" it, so the analytic SDF's own encoded distance never
## reaches a confidently-inside value anywhere along it, and the shipped silhouette reads as a soft,
## edgeless blur no amount of the shader's own fwidth-based reconstruction can recover (that step
## only sharpens an already-correctly-encoded transition; it can't invent detail the bake never
## captured). Real bug: `human_s`'s ~0.5-0.6-cell-wide face-line outlines (and their hand-drawn
## SketchStroke hachures, finer still) on a ~100-cell-tall body. `hi_res_sdf_dims` produces the
## SDF's real RENDER dims the exact same shape `color_bake_dims` already does for color — an exact
## integer multiple of the SAME base `sdf_dims`, so `AtlasPacker.scale_placements` can derive its own
## placement layout from the one shared pack() call independently of color's own scaling.
const SDF_RENDER_MULTIPLIER := 4

static func hi_res_sdf_dims(sdf_dims: Dictionary) -> Dictionary:
	var bake_w: int = sdf_dims["bake_w"]
	var bake_h: int = sdf_dims["bake_h"]
	var cell_size: float = sdf_dims["cell_size"]
	return {
		"bake_w": bake_w * SDF_RENDER_MULTIPLIER,
		"bake_h": bake_h * SDF_RENDER_MULTIPLIER,
		"cell_size": cell_size / float(SDF_RENDER_MULTIPLIER),
	}


## The GAME-FACING shader — what Atlas Export actually ships (AtlasExportCoordinator writes this
## verbatim as `crisp_edges_atlas.gdshader`). Samples `color_atlas` (PolygonSdf.bake_color — "whose
## fill color wins here," see its own doc) and `sdf_atlas` (smooth analytic distance —
## PolygonSdf.bake), reconstructing coverage via a screen-space `fwidth`-derived antialiasing band,
## deliberately narrowed for a visibly sharper edge at the same per-fragment cost. Final alpha is
## `face_coverage * fill.a` (2026-08-16 fix, DEVLOG) — `fill.a` (color_atlas's OWN alpha) matters now
## that a real per-pixel gradient can bake genuine alpha variation (an EdgeGradient's `tip_fade`
## fades an outline's own ends to transparent, `AtlasBoundarySampler`/`EdgeGradientMath`): dropping it
## and using face_coverage alone (silhouette-only, binary within the ribbon polygon) rendered a
## tip-faded outline at full opacity across its whole length, losing the fade entirely — a uniform
## blob instead of a tapered line. `color_atlas` itself is baked PREMULTIPLIED now too (same DEVLOG
## entry, `PolygonSdf.bake_color`'s own doc comment) — `fill.rgb /= max(fill.a, EPS)` right after the
## texture sample recovers straight alpha for Godot's own (non-premultiplied) canvas_item blend,
## while still getting premultiplied's real benefit at the `filter_linear` sample itself: a
## transparent texel's RGB no longer darkens/grays a neighboring opaque texel under bilinear
## filtering (the classic dark-fringe artifact, DEVLOG (10) — reintroduced by real per-pixel alpha,
## fixed the same general way here). Both are a no-op for every opaque fill (fill.a == 1.0
## everywhere), so neither changes how any existing flat/opaque-gradient asset renders. Every packed
## sprite lives at its own rect within one shared `sdf_atlas`/`color_atlas` page pair (AtlasManifest
## v3 — one `page`/`rect` covers both, since both are packed from the same AtlasPacker.pack() call),
## so many sprites can batch into a single MultiMeshInstance2D drawcall per atlas page.
##
## Both samplers are `filter_linear_mipmap` (2026-09-26), with the pages imported with mipmaps
## (AtlasWriter.PAGE_IMPORT_PARAMS). The pages are baked finer than a sprite usually shows -- 32
## texels a cell for a small asset -- so plain bilinear point-sampled them once zoomed out: the colour
## page's antialiased internal seams and fine detail aliased and shimmered as a sprite moved. A
## magnified sprite reads mip 0, exactly as before. Mipmapping the colour page is correct because it
## is premultiplied (a mip averages premultiplied colour); the SDF's mips average distance, which
## only softens the edge further out, where `fwidth` widens the band anyway. The 8-texel gutter keeps
## a neighbour out of the first three levels, and a sprite small enough to read past them is a few
## pixels wide.
## `INSTANCE_CUSTOM` (Godot's per-instance custom-data vec4, set via
## `MultiMesh.set_instance_custom_data`) carries that instance's own atlas rect in UV space (xy =
## origin, zw = size) — this is MultiMesh-only by design. See .claude/docs/PREVIEW_CRISP_EDGES.md's
## "Recommended in-game usage pattern" for the full MultiMesh2D setup.
##
## Refactored into a shared `_ATLAS_COMMON_SRC` fragment (the sdf/color-sampling + coverage/
## premultiply-unpack logic above — kept as exactly ONE copy given its own bug-fix history) plus
## per-consumer `vertex()` variants, for AssetClassWriter's generated StaticAssets/DynamicAssets
## render classes (.claude/docs/GAME_ASSET_CLASSES.md): `CRISP_EDGE_ATLAS_WIND_SHADER_SRC` adds
## vertex-space sway for `plants/`-folder assets (still MultiMesh/`INSTANCE_CUSTOM`-driven).
## DynamicAssets (creatures) is MultiMesh-batched too now (see .claude/docs/CREATURE_COLOR_VARIANTS.md)
## and reuses the plain `CRISP_EDGE_ATLAS_SHADER_SRC` variant directly -- there is no single-sprite,
## per-node-uniform shader variant anymore.
const _ATLAS_COMMON_SRC := """
shader_type canvas_item;

uniform sampler2D sdf_atlas : filter_linear_mipmap;
uniform sampler2D color_atlas : filter_linear_mipmap;
uniform float spread_cells;

varying vec4 atlas_rect;

vec2 _atlas_remap(vec2 quad_uv) {
	return atlas_rect.xy + quad_uv * atlas_rect.zw;
}

void fragment() {
	vec4 fill = texture(color_atlas, UV);
	// color_atlas is baked premultiplied (PolygonSdf.bake_color) so filter_linear blends a
	// transparent texel's RGB as (0,0,0), not its own arbitrary underlying color -- un-premultiply
	// here, after the sample, to hand Godot's straight-alpha canvas_item blend the right RGB.
	vec3 straight_rgb = fill.rgb / max(fill.a, 0.0001);
	float enc = texture(sdf_atlas, UV).r;
	float d = (enc - 0.5) * 2.0 * spread_cells;
	float aa = max(fwidth(d) * 0.25, 0.0001);
	float face_coverage = 1.0 - smoothstep(-aa, aa, d);
	COLOR = vec4(straight_rgb, face_coverage * fill.a);
}
"""

const CRISP_EDGE_ATLAS_SHADER_SRC := _ATLAS_COMMON_SRC + """
void vertex() {
	atlas_rect = INSTANCE_CUSTOM;
	// QuadMesh's own built-in UV is V-flipped relative to Godot's 2D CanvasItem convention (it's
	// built for 3D Y-up use, not 2D Y-down) -- sampling it as-is renders every instance upside down
	// in a MultiMeshInstance2D. Flip V back before remapping into this instance's atlas rect.
	vec2 quad_uv = vec2(UV.x, 1.0 - UV.y);
	UV = _atlas_remap(quad_uv);
}
"""

## StaticAssets' `plants/`-folder variant — identical fragment(), plus vertex-space sway weighted by
## local mesh height so the sprite's authored base/anchor point (`quad_uv.y == 1`, post V-flip) never
## moves. `world_pos` (via `MODEL_MATRIX`, which is per-INSTANCE in a MultiMeshInstance2D) desyncs
## neighboring instances' phase so a field of grass doesn't sway in unison.
const CRISP_EDGE_ATLAS_WIND_SHADER_SRC := _ATLAS_COMMON_SRC + """
uniform float wind_speed = 1.5;
uniform float wind_strength = 0.08;
uniform float wind_phase_scale = 0.35;

void vertex() {
	atlas_rect = INSTANCE_CUSTOM;
	vec2 quad_uv = vec2(UV.x, 1.0 - UV.y);
	UV = _atlas_remap(quad_uv);

	float height_weight = 1.0 - quad_uv.y;
	vec2 world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
	float phase = TIME * wind_speed + dot(world_pos, vec2(wind_phase_scale));
	VERTEX.x += sin(phase) * wind_strength * height_weight;
}
"""

## Default wind-effect uniform values -- must be kept in sync BY HAND with the literal defaults baked
## into CRISP_EDGE_ATLAS_WIND_SHADER_SRC's own `uniform float wind_speed = ...` declarations above.
## A GDScript `const` initializer can't reference another sibling const through the `%` string-format
## operator (not a constant expression -- confirmed empirically, see GAME_ASSET_CLASSES.md's own
## "don't introduce an untested GDScript const-folding edge case" history), so the shader string keeps
## its own literals and these are a deliberately flagged, doc-commented duplicate. Read by
## AtlasExportCoordinator and threaded into AssetClassWriter.write -> build_demo_scene_source, which
## bakes them as the generated demo scene's wind-panel slider starting values.
const WIND_SPEED_DEFAULT := 1.5
const WIND_STRENGTH_DEFAULT := 0.08
const WIND_PHASE_SCALE_DEFAULT := 0.35


## The SDF/color control-texture bake dimensions for a given `cells_w`x`cells_h` export frame (see
## ExportBounds), and the matching `cell_size` (PolygonSdf.bake's texel-index -> world-position
## scale, shared by both axes so texels stay square) — shared by AtlasExportCoordinator (+ its two
## duplicate call sites) so every game-exported atlas control texture is baked the same way
## (see SDF_BAKE_SUPERSAMPLE/SDF_BAKE_MAX_CELLS above for why this isn't just the frame size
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
