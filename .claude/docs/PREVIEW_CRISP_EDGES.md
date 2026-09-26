# Crisp edges — analytic-SDF reconstruction shipped as a shared atlas

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a one-line pointer). This one
cluster spans **fourteen** DEVLOG entries (2026-07-17 (6) through 2026-07-18 (17), then (19)-(20) —
(18) in between is the unrelated Variants-feature removal) as the technique went through several
genuinely wrong attempts before landing — that history is the point of this doc: read it before
touching this code again, so a future pass doesn't re-walk the same dead ends.

**2026-08-07: the Preview dock (the live "as-in-game" inspection panel this technique was originally
prototyped in) was fully removed** — see `../../CLAUDE.md`'s removal note. The SDF-bake math and the
game-facing shader documented below survive unchanged, now living solely in `GamePreviewRenderer` as
Atlas Export's own baking step; every mention of the Preview dock/`PreviewPanel` below is historical
context for *why* the technique looks the way it does, not live code.

## What it is

**Atlas Export** (`AtlasExportCoordinator`, DEVLOG (16)) — the *only* game asset export path
(the old flat per-file SVG export and flat-baked atlas mode were both retired in favor of this,
see "Standing decision" in `../../CLAUDE.md`). Every batch-exported file gets packed into one
**shared SDF atlas + one shared color atlas** (not a texture pair per sprite), plus one shared
`crisp_edges_atlas.gdshader` and one `atlas_manifest.json` — sized so the whole exported world can
render through a handful of `MultiMeshInstance2D` drawcalls (one per atlas page), not one per
sprite. See "Exporting to the game" below. The technique was originally prototyped live in the
now-removed Preview dock (a "Crisp" checkbox next to "Nearest filter") before being carried over to
this export path — see the 2026-08-07 note above.

## Standing decision — analytic SDF, hard-nearest color, reconstructed live at display time

Three earlier approaches were tried and rejected in this exact order; understanding why each failed
is load-bearing for anyone touching this code:

1. **Hard alpha-threshold** (`ALPHA = step(0.5, ALPHA)` on the existing raster — DEVLOG (6)/(7)).
   Binarizing thorvg's own noisy per-pixel coverage at a handful of source pixels can't approximate
   a diagonal cleanly — produces an uneven, broken-looking notch pattern, not a clean line. Rejected
   outright by the user ("real lines, not pixels"). Also needed Nearest filter forced on to even
   show the binarization, which is its own UX smell.
2. **SDF baked once at a fixed resolution, then just zoomed like any other texture** (DEVLOG (8)/(9)).
   Wrong architecture: SDF's whole trick — staying crisp at *any* zoom — only works if the
   reconstruction shader (the `fwidth`-based `smoothstep` below) runs at the actual *displayed*
   resolution each frame, because `fwidth` needs the real on-screen derivative. Baking it once at a
   small fixed size and then blitting that finished bitmap around is barely different from plain
   antialiasing, just repackaged — looked the same as attempt 1 all over again.
3. **`max(face_coverage, raw_alpha)` as a stroke/open-line fallback** (DEVLOG (11)). Once the live
   shader was in place, this let thorvg's own *wider* (in screen pixels, once zoomed) antialiasing
   band poke through outside the SDF's tight one, showing up as ghost jagged pixels around the new
   clean edge. Alpha is `face_coverage` alone now — no raster fallback at all.

**What actually works**, in `GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC` (the MultiMesh-aware
shader that actually ships, see below — NOT baked, see attempt 2 above; the single-sprite
`CRISP_EDGE_SHADER_SRC` variant this was prototyped in lived on the now-removed Preview dock, same
fragment math minus the per-instance UV remap):

```glsl
void fragment() {
    vec4 fill = texture(color_tex, UV);       // bilinear-sampled at display time (DEVLOG (17))
    float enc = texture(sdf_tex, UV).r;        // smooth analytic signed distance, bilinear-sampled
    float d = (enc - 0.5) * 2.0 * spread_cells;
    float aa = max(fwidth(d) * 0.25, 0.0001);   // screen-space AA width, tuned snug (DEVLOG (13)/(14))
    float face_coverage = 1.0 - smoothstep(-aa, aa, d);
    COLOR = vec4(fill.rgb, face_coverage * fill.a);
}
```

- **`sdf_tex`** (`PolygonSdf.bake`) — a smooth, *analytic* signed distance to the nearest face
  boundary, computed from the real vector geometry (`FaceBoundarySampler`, walking
  `doc.faces`/`doc.edges`/`doc.vertices` directly — not derived from thorvg's raster, which would
  just re-bake the same quantization this feature exists to remove). `filter_linear`, since bilinear
  reconstruction of the distance field is what makes the edge continuous.
- **`color_tex`** (`PolygonSdf.bake_color`) — a *separate* "whose fill color wins here" texture,
  storing one flat per-face representative color, hard nearest-neighbor **at bake time** (never
  blended/averaged when deciding which face's color a given baked texel gets). This is the *exact*
  split the game's own now-removed Shader Tiles feature used for its metaball blending: "kept apart
  so the blob boundary can blend softly while the fill still reads as one shape's flat color, never
  an average of two." **Known limitation**: because it's a flat swatch, a gradient or texture-recipe
  fill degrades to one representative color under Crisp — see "Fill fidelity" below.
  - **Display-time sampling is `filter_linear`, not `filter_nearest` (DEVLOG (17)).** Originally
    nearest, matching the bake's own hard-nearest logic — but that meant `sdf_tex` only ever
    antialiases an asset's *outer* silhouette (the union of all its faces); every boundary *between
    two faces of the same asset* (a terrain patch, a tree's layered canopy, a rock's shading blob)
    only shows up in `color_tex`, and nearest-filtering it rendered those internal seams raw
    pixel-blocky — the exact problem this feature exists to fix, just relocated. Switching to
    `filter_linear` softens it (**not** "fixes it" — that claim stood here until 2026-09-07, when the
    seams turned out to still ship as visible stair steps because the bake put them on the coarse
    grid with a hard per-texel winner; see "Internal seams" below for the actual fix), and was
    originally safe against reintroducing (10)'s dark-fringe bug
    (which was blending toward a genuinely *transparent* background texel in the old raw-raster
    path) on the reasoning that "any real asset is opaque everywhere in this texture, so linear
    sampling only ever blends between two real face colors, never toward transparency" — true for a
    flat swatch, but **(10)'s bug was genuinely REINTRODUCED once real gradients could bake (DEVLOG
    2026-08-16 (4))**: `paint`'s callable is evaluated even for the nearest-polygon halo/fallback
    outside a polygon's own silhouette, and a gradient with a transparent stop (a real, legitimate
    author choice — e.g. `tip_fade`, or a soft cross-track-faded stroke edge) returns a genuinely
    transparent color there, right next to a flat-opaque neighbor polygon — the same dark-fringe
    blend, just from gradient content instead of raw background. Fixed the general way instead of
    special-casing it away: `bake_color` now stores PREMULTIPLIED alpha (`rgb*a, a`), so a
    transparent texel's stored RGB is always `(0,0,0)` regardless of its nominal color — bilinear
    blending toward it can only ever pull a neighbor toward transparent, never toward an arbitrary
    dark color. The shader un-premultiplies right after sampling (`fill.rgb / max(fill.a, EPS)`),
    before Godot's own straight-alpha `canvas_item` blend — see `CRISP_EDGE_ATLAS_SHADER_SRC`'s own
    doc comment. A no-op for any opaque texel, so this doesn't change how any flat/opaque asset
    renders.
  - **Which face's color wins at a given texel is containment-first, not nearest-boundary-first
    (DEVLOG (19)).** `PolygonSdf.nearest_polygon_index` used to pick whichever polygon's boundary
    was geometrically closest, full stop — for a point genuinely inside one face (e.g. the tree
    asset's trunk) but near a *different*, overlapping face's edge (the canopy blob legitimately
    covering the trunk's top), that neighbor's boundary was often nearer than the containing face's
    own, so the pixel baked as the wrong face's color — visibly eating into/deforming the containing
    face's baked shape. Fixed to check containment first (topmost polygon in document z-order that
    actually contains the point wins, matching plain painter's-algorithm overlap semantics — same
    order `FaceBoundarySampler`/`CanvasView` already paint in); nearest-boundary distance is now only
    the fallback for points outside every polygon (still needed for the outer AA halo).
- **`face_coverage * fill.a` (2026-08-16 fix, DEVLOG).** `fill.a` (color_tex's own alpha) used to be
  discarded outright — final alpha was `face_coverage` alone, pure SDF-silhouette coverage. That was
  correct back when every fill was opaque everywhere, but once a real per-pixel gradient could bake
  genuine alpha variation (an `EdgeGradient` with `tip_fade`, or any gradient stop with alpha < 1),
  dropping `fill.a` rendered the WHOLE silhouette at full opacity regardless — a stroke meant to fade
  to transparent at its tips instead baked as a uniform full-opacity blob the whole length of the
  ribbon. Multiplying the two in is a no-op for every existing opaque asset (`fill.a == 1.0`
  everywhere), free at the same 2-texture-fetch cost.
- **`fwidth(d)`** is the widest antialiasing band that avoids aliasing; the `* 0.25` multiplier trades
  a little of that safety margin for visible sharpness, at the *exact same* per-fragment cost (still
  2 texture fetches + a few ALU ops) — a tuning constant, not an algorithm change, so it's free for
  runtime performance regardless of its value (DEVLOG (13) went 1.0→0.6, (14) went 0.6→0.25, close
  to the floor before a literal hard step would reintroduce true aliasing/shimmer on a live/moving
  game view — acceptable to flirt with in a static preview, not worth it for a shipped shader).
- **Corner rounding** (DEVLOG (12)): a single-channel SDF baked 1:1 with grid cells and bilinearly
  reconstructed visibly rounds convex corners — their true position lives at sub-texel precision a
  coarse bake never captures (the same reason MSDF exists for crisp text at any scale; not applied
  here, since a much cheaper fix sufficed). `GamePreviewRenderer.SDF_BAKE_SUPERSAMPLE` (8) bakes at
  8 texels per grid cell instead of 1, capped by `SDF_BAKE_MAX_CELLS` (256) so a huge canvas can't
  make the still-CPU, O(pixels × segments) bake slow. `PolygonSdf.bake`/`bake_color`'s `cell_size`
  param (texel index → world position scale, default 1.0) is what makes this possible without
  `PolygonSdf` itself needing to know about canvases or documents. The considered-and-declined
  alternative was a fully analytic per-fragment shader (polygon vertices as uniforms, exact
  per-pixel distance, zero rounding ever) — mathematically better but real new complexity (fixed-size
  uniform arrays, hand-written point-in-polygon in GLSL) this deep into the feature; not worth the
  risk once supersampling proved good enough.
- **Bbox-pruned per-pixel polygon culling (2026-08-16)** — a real multi-asset Atlas Export batch
  showed this O(pixels × segments) cost is the actual bottleneck (minutes, not the threading dispatch
  around it, see DEVLOG 2026-08-16 "PolygonSdf bbox-pruned..."). `union_signed_distance`/
  `nearest_polygon_index` gained an optional `bboxes: Array[Rect2]` param (one entry per polygon,
  precomputed ONCE per `bake`/`bake_color` call, not per pixel) — a polygon whose bbox the query point
  sits outside of is skipped outright (its true distance is provably >= the bbox distance, so it
  can't beat an already-as-good running best), a big win for any asset with several spatially-
  separated parts. Proven exact, not a heuristic: a polygon whose bbox CONTAINS the point is always
  still fully evaluated (the bound is 0/useless there), which is what keeps overlapping/nested
  polygons (the exact scenario DEVLOG (19) above cared about) correct — see
  `polygon_sdf_test.gd`'s bbox-specific tests. Every pre-existing `PolygonSdf` test still passes
  verbatim (bboxes are opt-in via the trailing param; omitted = old behavior, unchanged).
- **Per-bake spatial index, `PolygonIndex` (2026-09-24)** — bbox pruning does nothing for a polygon
  whose bbox covers the whole asset: a converted line-art outline (maga5.5_grid, ~8k boundary points,
  77 holes) was evaluated in full at every texel -- 20.7s for its SDF at base resolution, and Atlas
  Export renders the SDF 16x denser (`hi_res_sdf_dims`). `bake`/`bake_color` now ask a
  `features/polygon_index.gd` built once per call: tiles listing the polygons within the SDF spread,
  per-big-polygon segment buckets searched outward in Chebyshev rings, and cached per-row edge
  crossings for even-odd containment. A distance is only exact within the spread, the only range the
  encoding keeps, so the output is the reference's. The per-point functions stay as the REFERENCE the
  index is tested against (`polygon_index_test.gd`, byte-for-byte on a bake); the only real-asset
  differences found are texels where `is_point_in_polygon`'s own skewed ray passed through a vertex and
  flipped its parity. Measured per Atlas Export bake (4x SDF + flat colour pass): maga5.5_grid 419s + 56s
  -> 9.4s + 8.1s, human 32.9s + 14.3s -> 4.6s + 8.5s, maga_cc 4.1s + 1.5s -> 2.0s + 1.0s.
- **Point-count/tessellation-density blowup (DEVLOG 2026-08-16 "Tessellation point-count scoping
  investigation") — scoped, not yet fixed.** The remaining real bottleneck for several assets isn't
  pixel count at all: `StrokeRibbon`'s ROUND join always inserts a fixed 7 points per bend regardless
  of angle, `FaceBoundarySampler.CURVE_STEPS` is a flat 12-segment curve subdivision, `SketchStroke`
  densifies up to 16x per segment — one real asset's polygons hit 800-1000+ points each from this,
  independent of `PolygonSdf`'s own per-pixel cost. All three are shared with live canvas rendering
  and/or SVG export, not bake-only, so a fix needs its own design pass — see the DEVLOG entry for the
  full per-constant call-site map.
- **SDF render resolution decoupled from the packing/manifest resolution (2026-08-16 follow-up,
  sibling to the color decoupling above).** `SDF_BAKE_MAX_CELLS`'s 256-cell cap is fine for the
  packing/manifest space (an asset's own placement rect never needs finer than that to LAY OUT
  correctly), but the SDF is also what carries actual SILHOUETTE precision — and a thin stroke (a
  fraction of a grid cell wide) on a large multi-part asset can fall under 2 texels wide at that
  cap's effective density: not just jagged, genuinely UNRESOLVED, since no texel center then lands
  confidently "inside" it, so the shipped field never encodes a real inside/outside transition there
  at all — no amount of the shader's own `fwidth`-based reconstruction can recover detail the bake
  never captured (that step only sharpens an already-correct transition). Real bug:
  `human_s`'s ~0.5-0.6-cell-wide face-line strokes (plus their `SketchStroke` hachures, finer still)
  baked as a soft, edgeless blur in the shipped atlas despite rendering crisp on the live canvas.
  `GamePreviewRenderer.hi_res_sdf_dims` bakes/ships the SDF `SDF_RENDER_MULTIPLIER` (4) texels finer
  than the packing dims — the exact same "exact integer multiple of the shared base, reuse ONE
  `AtlasPacker.pack()` layout via `scale_placements`" trick `color_bake_dims` already established,
  applied independently (own multiplier, own scaled placements/padding/tight-canvas). Crucially,
  `AtlasManifest`'s recorded `rect`/`page_dims` stay in the UNSCALED (packing) space regardless —
  `page_dims` divides the SDF page's own real (scaled) size back down by the same multiplier before
  recording, an exact recovery (every input was scaled by the same integer, so `Rect2i`'s integer
  math is exactly scale-equivariant) — so the manifest format, the runtime shader, AND the
  whole-asset export cache's `old_entry.rect`-as-packing-footprint assumption are all completely
  unaffected; only the shipped `atlas_sdf_*.png`'s own real pixel size grows (`_load_cached_images`'s
  SDF region load needed the same `rect * multiplier` treatment color's cache path already had).
  Unlike color, there's no flat-fill fast path for SDF — silhouette shape isn't "reproduces
  identically at any resolution" the way a flat COLOR swatch is, so every asset always bakes SDF at
  the full render resolution regardless of fill kind. Real bake-time cost, accepted (offline export
  time, not runtime): `bake_w`×`bake_h` was already the SDF pass's dominant cost, and this multiplies
  it by `SDF_RENDER_MULTIPLIER²` (16x) same as color's own resolution bump did.

## Internal seams — the color page is the ONLY carrier of a boundary inside the silhouette (2026-09-07)

**The bug.** A hand-authored grid asset rendered in the game as pixel art — every outline a visible
staircase — while an imported SVG asset next to it rendered perfectly smooth. Both go through the
identical shader and the identical bake, so the difference wasn't the shader at all:

- `bake` is a **UNION** SDF (`union_signed_distance`, min over polygons). It encodes an asset's outer
  silhouette and nothing else: the moment two faces overlap or abut, the boundary *between* them is
  erased from the field. A Border face's black rim against the shape it sits behind, a ferrule
  against a handle, a shading blob over a body — all invisible to the SDF.
- So every such boundary reaches the game through `bake_color`'s page **alone**, which picked ONE
  hard winner per texel (`nearest_polygon_index`), and — on the flat-fill fast path — picked it on
  the COARSE `bake_w`×`bake_h` grid and `Image.resize(INTERPOLATE_NEAREST)`'d the result up to the
  color page's own `COLOR_BAKE_MULTIPLIER`-finer dims. The generated demo places a sprite at exactly
  its packing rect size, so that coarse grid is ~one texel per world unit: at any zoom past 1:1, one
  stair step per screen pixel or worse, in a shape whose outlines are *all* internal seams.
- The SVG asset only looked fine by accident of content: its visible artwork is stroke ribbons
  (`SvgFlatten` → Clipper outlines), which don't overlap each other, so they survive the union and
  ride the analytic SDF. Give an SVG asset a filled body behind its strokes and it stair-steps
  identically — this was never a grid-vs-SVG difference (`.claude/docs/SVG_ASSETS.md`).

**The fix — antialias the seams at bake time; the shader is unchanged.** Two additions to
`PolygonSdf.bake_color`, both opt-in trailing params so every prior caller stays byte-identical:

- **`edge_samples`** (`GamePreviewRenderer.COLOR_EDGE_SAMPLES` = 2, i.e. 2×2): a texel whose own 3×3
  neighborhood doesn't all resolve to the same winning polygon is resolved once per sub-sample and
  averaged in PREMULTIPLIED space (the same storage form, for the same DEVLOG (10) reason — a
  transparent sub-sample can only ever pull the average toward transparent). Winners are computed
  once into a coarse index map up front, which doubles as the "is this texel on a seam" test, so only
  a perimeter pays the extra samples, never an area.
- **`upscale`**: returns an image `upscale`× finer on both axes, resolving those seam texels at the
  fine grid while filling each interior texel's whole block from its one resolved color. This
  replaces the fast path's `Image.resize(INTERPOLATE_NEAREST)` — same output dims, same speed class,
  but the seam lands where the geometry actually puts it instead of snapping to the coarse grid.
  Exact **only** for flat fills (zero spatial frequency); never pass it alongside `paint`/
  `pattern_images`, whose color genuinely varies within a coarse texel. `_bake_job`'s hi-res
  (gradient/pattern) branch passes `edge_samples` alone.

**Cache invalidation is part of the fix.** `run_export`'s whole-asset cache keys on `content_hash`,
which fingerprints the stored document — never the math that turned it into pixels — so a bake fix
reaches exactly zero unedited assets on its own. `AtlasManifest.VERSION` (bumped to 10) is now
required to match before any cached region is trusted; a mismatch logs one line and re-bakes
everything. **Any future change to bake math bumps that same constant.**

**Verifying a render change without launching anything.** CLAUDE.md forbids launching the built EXE
(or the game) for a visual check, and this class of bug is invisible in every individual artifact —
the SDF page and the color page each look correct alone. Two headless tools close that gap:
`tools/export_atlas_headless.gd` (+ its `.tscn`) runs a real Atlas Export of the real library into
`user://atlas_export_diag`, and `tools/sim_game_shader.gd` re-implements the shipped shader's
`fragment()` on CPU over any atlas dir's manifest + pages, writing a composited PNG per asset at a
chosen zoom. Point the latter at two dirs for a genuine before/after. Its fragment math is a hand-kept
mirror of `GamePreviewRenderer._ATLAS_COMMON_SRC` — update both together.

**Still true after this fix:** an internal seam is antialiased at the color page's resolution, not
reconstructed analytically the way the silhouette is. Zoom far enough past the bake density and it
softens rather than staying razor-crisp, where the silhouette stays exact at any zoom. Giving seams
their own analytic field would need a second distance channel *plus* the neighboring color at each
texel (the winner's color alone can't blend against anything) — deliberately not built; the shipped
color page is already `COLOR_BAKE_MULTIPLIER`× finer than an asset's world size, which covers the
zoom range the game actually uses.

## Abutting seams — left out of the inside distance (2026-09-25)

**The bug.** The union SDF is the min over shapes, and each shape's own distance counts its own
boundary. Where two shapes OVERLAP, the deeper one wins and the boundary between them vanishes, as
above. Where they only ABUT — edge to edge, no overlap — both read 0 along the shared edge, so the
field dips to 0 inside the silhouette and the shader draws a hairline crack wherever a texel centre
lies near that seam. Nothing produced abutting shapes on purpose until Subtract became flush
(`.claude/docs/SUBTRACT.md` "Flush, exact seams" — its previous version kept a 2-texel underlap under
every seam for exactly this reason); a Split's two halves always had it.

**The fix — `PolygonSdf.seam_masks`.** One pass over every boundary segment of every polygon (outer
rings and holes), hashed by its two endpoints quantized at 1e-4 cells; a coordinate within a quarter quantum of a
rounding boundary is also looked up across it (`_seam_coords`, 2026-09-26 -- it replaced two
half-offset grids, which missed a pair whose two endpoints each straddled a different grid). A segment is a **seam** when another
polygon has the very same segment with its interior on the OPPOSITE side — the interior normal comes
from the ring's own shoelace sign, flipped for a hole. Then each shape's distance leaves its seams out
**on its own inside** (inside the outer ring; outside a hole ring): a point next to a seam reads as
deep as the union around it. Outside distances are untouched, so the silhouette and its zero-crossing
cannot move. `bake` builds the masks and hands them to `PolygonIndex` (a `seam` byte per indexed
segment, skipped by `dist(..., inside = true)`); `union_signed_distance`/`_shape_signed_distance`/
`polygon_signed_distance` take the same masks, so index and reference still agree byte for byte.

Rules it depends on:
- **Only an EXACTLY shared segment is a seam** — both sides sampled from the same curve piece. That is
  why Subtract splits the faces that survive at every junction its seams end on (`TopologyOps
  .split_edge_exact`): the bake samples edge by edge, so a seam against an unsplit side would sample
  differently and not match.
- **Two shapes stacked on the same segment (interiors on the same side) are no seam** — skipping it
  there would erase a real silhouette edge.
- **Not a geometric union.** Unioning the whole silhouette with `RegionBool.union` first would also
  close sub-sample gaps, but on a 162-shape converted asset it did not finish in 40 minutes, and the
  bake runs on every edit.
- An asset with no abutting shapes bakes byte-identically; `AtlasManifest.VERSION` went to 11 anyway so
  every cached region re-bakes once.

## Whole-bake review (2026-09-26)

A read-through of the entire pipeline found silent canvas-vs-game differences; each is fixed where it
started, and `AtlasManifest.VERSION` went to 12 so every cached region re-bakes once.

- **See-through fills composite.** The colour winner used to be "topmost containing shape, alone", so a
  fill with alpha < 1 (an SVG node's `opacity`, a translucent shading blob) REPLACED what lay under it:
  the game showed its ground through the body. `PolygonSdf.color_stack` (reference) /
  `PolygonIndex.stack` returns every containing polygon from the top down to the first OPAQUE one
  (a flat colour at full alpha and opacity; a gradient, vertex colour or pattern never counts) and
  `bake_color` composites them front to back, premultiplied. An all-opaque texel is a one-entry stack,
  so an all-opaque asset bakes byte-identically.
- **Layer opacity bakes.** `LayerData.opacity` never reached the bake, although the canvas multiplies
  every face by it. `StrokeBoundarySampler.build` returns an index-parallel `opacity` (the face's OWN
  layer, exactly `CanvasView._layer_draw_opacity`), `bake_color` multiplies it into each entry's
  resolved alpha. SVG folds its opacity into its colours, so its `opacity` is empty (= 1).
- **Lines bake with their own layer** -- after its faces, before the next layer's -- matching the
  canvas. They used to be appended after every layer and painted over the layers above.
- **The halo counts hole rims.** Outside every shape the nearest BOUNDARY wins, holes included
  (`PolygonSdf.boundary_distance`); the outer ring alone let another shape tint the antialiased rim of
  an empty counter.
- **Thin detail survives the flat fast path.** Seam texels were found by comparing coarse neighbours'
  winners, so a detail narrower than a coarse texel that fell between their centres was never seen and
  vanished (the SDF is a union: internal detail exists only on the colour page). With `upscale > 1` a
  coarse texel is also refined when any boundary passes within its footprint
  (`PolygonIndex.boundary_within`, `FOOTPRINT_RADIUS`).
- **Curves sample at the bake's density.** The grid kind used `FaceBoundarySampler.CURVE_STEPS` (12)
  per curve whatever the resolution; `StrokeBoundarySampler.build(doc, offset, texels_per_cell)` now
  samples every curve to `Bezier.FLATNESS_PX` texels of the FINEST pass that reads it (both kinds). Two
  faces sharing an edge still sample it identically -- the step count comes from the edge alone.
- **Per-asset spread.** One cell is under 4 render texels past a 256-cell frame, where the field
  saturated within a texel or two. `AtlasBake.spread_for` widens it to `MIN_SPREAD_TEXELS` render
  texels; the shader needs no change, since its band is `fwidth` of the very distance it decodes and a
  per-asset scale cancels (the manifest's `spread_cells` is nominal).
- **The SDF is single-channel** (`PolygonSdf.SDF_FORMAT`, L8): a quarter of the RGBA8 page memory and
  VRAM, read unchanged through `.r`.
- **One bake, shared.** `AtlasBake` (`prepare` + `bake`) is the whole single-asset bake;
  `AssetPreviewRenderer` runs it too, so a headless preview now shows the shipped SDF resolution and a
  terrain's seam wrap instead of an approximation of them (still without GPU patterns and variants).
- **Import settings.** Every page's `.import` sidecar gets `AtlasWriter.PAGE_IMPORT_PARAMS`: Godot's
  default `fix_alpha_border` rewrote near-transparent texels of the premultiplied colour page, which the
  shader's un-premultiply turned into a bright fringe; lossless, never VRAM-compressed.

**Mipmaps** (same day, follow-up): both pages import mipmapped and the shader samples
`filter_linear_mipmap` -- the pages are 32 texels a cell for a small asset, so a zoomed-out sprite
was point-sampled and its antialiased internal seams shimmered. `SdfComposite` mirrors it (`mip_chain`,
`lod`, `trilinear`), so a magnified preview is unchanged and a minified one averages like the game.

**A self-crossing face fills even-odd on both sides -- measured, no change.** The bake's containment
is even-odd, and the canvas's fallback for a ring ear clipping rejects (`FillTriangulator.planarized`)
is Clipper's self-union, which Godot runs EVEN-ODD (a loop wound twice comes back as a hole). Ear
clipping took 1 of the 8 real crossing faces in the store (maga_cc face 353, a micro-loop: 0.02% of
its area) and rejected the rest, so the one mismatch is invisible; a real crossing test before every
tessellation cost 17ms (maga_cc) to 154ms (maga4_copy_grid) per zoom re-tessellation, so it was not
kept.

## Exporting to the game — one shared atlas, one shader, MultiMesh2D-ready

Atlas Export (`main/atlas_export_coordinator.gd`, `AtlasExportCoordinator`) is now the **one** export
path (DEVLOG (16)) — the old per-file flat `SvgExporter` disk write and the old flat-baked atlas mode
(`CanvasBaker`) are both gone. **Manual-only** (reversed 2026-08-04, see `.claude/docs/ATLAS_EXPORT.md`
"What it is") — no automatic/debounced trigger; the only two triggers are the status bar's pending-
export pill and Ctrl+E (`FILE_EXPORT`), both flushing `editor_shell._export_saver` straight into
`run_export`, always every asset in the in-memory `AssetStore` (2026-08-16 added whole-asset content-
hash caching on top — see DEVLOG "Atlas Export: whole-asset caching..." — so an unchanged asset skips
the bake and reuses its previously-written pixels instead of always re-baking every asset).

Per file: `StrokeBoundarySampler.build` (not `FaceBoundarySampler.polygons`/`.fill_colors` directly —
see that class's own doc comment) → `PolygonSdf.bake`/`bake_color`
at `GamePreviewRenderer.sdf_bake_dims(canvas_cells)`'s resolution → one SDF image + one color image,
both the same size. `AtlasPacker.pack()` runs **once** (pure geometry — it doesn't care what the images contain) to
place every asset; `AtlasWriter.compose_pages()` runs **twice** against the *same* placements —
once for the SDF images, once for the color images — so the two page sets can never drift out of
geometric alignment with each other. Written to the target dir:

- `atlas_sdf_<n>.png` / `atlas_color_<n>.png` — one pair per page (usually just page 0, unless the
  batch doesn't fit on one page at the chosen page size). **Each page is cropped to its actual
  occupied content** (`AtlasWriter.trim_pages`, 2026-07-19) before writing — `page_size` is only the
  cap `AtlasPacker.pack()` used to decide when to open a new page, not the shipped pixel size, so a
  lightly-populated page ships far smaller than the nominal square.
- `crisp_edges_atlas.gdshader` — one shared copy of `GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC`.
- `atlas_manifest.json` (v4) — `{"version":4, "page_size", "page_dims": [{"w","h"}, ...], "shader",
  "spread_cells", "sdf_pages": [...], "color_pages": [...], "assets": {"<asset>": {"source_path",
  "page", "rect": {"x","y","w","h"}}}}`. One `page`/`rect` per asset applies identically to both page
  sets (see above — same placements). `page_dims[i]` is page `i`'s **actual** written pixel
  width/height (post-crop) — a UV lookup must normalize by that, not `page_size` (see "Atlas lookup"
  below). `AtlasManifest.build`/`write` take two parallel `PackedStringArray`s (`sdf_page_files`,
  `color_page_files`) instead of the old single `page_files`, plus the new `page_dims` array.
- `textures/textures.gdshader` + `texture_registry.json` — folded in too (what
  `editor_shell._export_textures()` used to do on its own trigger; that trigger is gone, this is the
  one export action now).

**Fill fidelity: gradients fixed 2026-08-16, texture-recipe patterns still a flat swatch.**
`PolygonSdf.bake_color` gained an optional trailing `paint: Array[Callable] = []` param (nullable
per-index, checked before `pattern_images` then flat `colors[idx]`) — a face or stroke with a real
gradient now bakes its EXACT per-pixel color (`FaceGradient`/`EdgeGradient`'s own analytic
`axis_t`/cross-track formulas, evaluated directly per bake texel — no rasterization/GPU-interpolation
step involved at all, so none of the seam classes documented elsewhere in this repo for the live
canvas's own mesh-based gradient rendering can occur here) instead of one representative swatch. See
`StrokeBoundarySampler`'s own doc comment and `../../DEVLOG.md` 2026-08-16. A texture-recipe
(procedural marker) fill still degrades to one flat swatch — same as before, still tracked as a
`../../TODO.md` candidate (source `color_tex` from a real raster bake instead).

**Color bake resolution decoupled from the SDF's (2026-08-16, same-day follow-up).** Baking real
gradients (above) exposed a real quality bug the flat-swatch bake never could: `sdf_bake_dims`'s
`SDF_BAKE_MAX_CELLS = 256` caps the WHOLE asset's texel budget to its longest side — fine for the
SDF texture, since edge crispness is reconstructed analytically at runtime (`fwidth`/`smoothstep`)
independent of texel density, but a real problem for the COLOR texture, whose gradient content has
no such runtime reconstruction. A tall multi-part asset (e.g. a ~100-cell-tall human figure) can
land under 3 texels/cell; a small, tight gradient (an eye highlight spanning ~2 cells) then bakes at
under 10 texels total — visibly blocky/banded, while an adjacent flat-color stroke (zero spatial
frequency, any resolution reproduces it exactly) on the same asset looks perfectly clean. Real bug
report: the `human_s` asset's eyeball ("ball", a tight LINEAR gradient) baked blocky in the game
atlas while its eyelashes ("cilios", flat fill) baked clean, both from the exact same document.

Fix: `GamePreviewRenderer.color_bake_dims(sdf_dims)` bakes the color texture at an EXACT integer
multiple (`COLOR_BAKE_MULTIPLIER = 4`) of the SDF's own bake dims — same world extent, `cell_size`
divided by the same factor, so gradient-bearing content gets real spatial resolution independent of
the SDF's own (deliberately edge-crispness-only) budget. Packing stays a SINGLE `AtlasPacker.pack()`
call (unchanged, at SDF resolution) — `AtlasPacker.scale_placements(placements, factor)` derives the
color pass's layout by scaling every placement's position+size by the exact same integer, rather than
re-packing color items independently (which could reshelve/reorder differently than the SDF pass on
rounding, desyncing the two texture sets' shared rect). Because the scale is an exact integer, `UV =
rect / page_dims` stays the identical fraction whether measured in SDF-page pixels or color-page
pixels — **`AtlasManifest`, the runtime shader, and every consumer are completely unchanged**, only
the color PNGs ship at higher resolution. `AtlasPacker.placements_extent(placements)` sizes the color
pass's page canvas to the ACTUAL scaled content instead of `page_size * factor` (which would
naively allocate e.g. a 16384-square/~1GB canvas per page at the default 4096 page size, regardless
of how sparse the page actually is) — bake-time/memory cost stays proportional to real content, not
the nominal packing cap. All of this is offline export-time cost only, same "zero runtime cost"
guarantee as the rest of this feature.

## Recommended in-game usage pattern (MultiMesh2D)

None of this is built in `stronghold` yet except the DEVLOG (16) proof scene — this is the concrete
recipe:

- **One `MultiMeshInstance2D` per atlas *page***, not per sprite. `multimesh = MultiMesh.new()`;
  `multimesh.transform_format = MultiMesh.TRANSFORM_2D`; `multimesh.use_custom_data = true`;
  `multimesh.mesh` = a UV-0..1 quad (`QuadMesh` works); `multimesh.instance_count = N`.
- **Placement**: `multimesh.set_instance_transform_2d(i, Transform2D(rotation, world_position))` per
  instance (scaled to whatever on-screen size you want — the SDF reconstruction stays crisp
  regardless, per the "Standing decision" section above).
- **Atlas lookup**: `multimesh.set_instance_custom_data(i, Color(rect.position.x / dims.w,
  rect.position.y / dims.h, rect.size.x / dims.w, rect.size.y / dims.h))` — from the manifest's
  `page`/`rect` for that asset, where `dims = page_dims[page]` (each page's **actual** cropped
  pixel size, not the nominal `page_size` — pages are cropped to content, see "Exporting to the
  game" above, so a page's real width/height can be smaller than `page_size` and even differ page to
  page). The shader's `vertex()` reads this as `INSTANCE_CUSTOM`
  and remaps `UV` into that sub-rect before the fragment stage samples it. `QuadMesh`'s own default
  UV is V-flipped for 2D use (it's a 3D-oriented `PrimitiveMesh`) — the shader flips it back before
  remapping (DEVLOG (20)), so a plain `QuadMesh` (as recommended below) renders right-side up with
  no caller-side workaround needed.
- **Material**: one `ShaderMaterial` (`crisp_edges_atlas.gdshader`) shared by the whole
  `MultiMeshInstance2D`, with `sdf_atlas`/`color_atlas` set to that page's two PNGs and
  `spread_cells` from the manifest. `MultiMeshInstance2D.texture` can just be the color atlas page
  (unused by the shader directly, but keeps the node's own bounds/culling sane).
- **Honest framing**: this is **one drawcall per atlas page**, not literally always one for the
  whole world — only exactly one if every exported sprite fits on a single page at the chosen page
  size. Still a massive reduction versus one drawcall per sprite.
- **`INSTANCE_CUSTOM` is MultiMesh-only** — `CRISP_EDGE_ATLAS_SHADER_SRC` is not a drop-in for a
  plain `Sprite2D`. A single-sprite (UV 0..1 = whole texture) variant existed on the now-removed
  Preview dock (`CRISP_EDGE_SHADER_SRC`) but was never carried over here — would need reintroducing
  if a non-MultiMesh consumer shows up.
- **TileMap caveat**: a `TileMap` layer's own atlas-source rendering doesn't go through this shader
  at all — using Crisp-shaded art *within* a TileMap would need a custom `TileData` shader override
  or per-cell `MultiMeshInstance2D` placement instead of `TileMap`'s own cell rendering. Not built.

## v1 scope — known, accepted gaps (stroke/line baking fixed 2026-08-16; see below)

- **Flat fill fidelity for texture-recipe patterns only** (see "Fill fidelity" above) — a real
  gradient (face OR stroke) now bakes exactly; a hand-painted texture-recipe fill still degrades to
  one flat swatch, still a `../../TODO.md` candidate.

## Stroke/line geometry now baked too (2026-08-16)

**Previously**: `FaceBoundarySampler`/`PolygonSdf` only modeled closed face loops — a stroked edge or
a standalone open line (Line tool) had no SDF opinion at all, so under Crisp it was simply invisible.

**Now**: `StrokeBoundarySampler` (`features/stroke_boundary_sampler.gd`) — a new sibling to
`FaceBoundarySampler` — walks `TopologyOps.layer_shapes` per visible layer (the same non-quadratic
"face + its boundary, or a standalone chain" enumeration the Layers panel already uses) and turns
every stroke into real fillable ribbon polygon(s) via the SAME `StrokeRibbon`/`DashSplitter`/
`SketchStroke` primitives `CanvasView._draw_ribbon_edge` already builds on-screen geometry from — one
polygon per sketch-pass x parallel-line x dash-"on"-run, exactly mirroring what's already rendered
live. A genuine bend between two independent standalone edges gets `EdgeJointGeometry
.join_bridge_polygon`/`concave_join_bridge_polygon` (2026-08-16, extended same-day from an initial
convex-only fill to BOTH sides — a sharp/acute bend can leave a real gap on the concave side too, not
just the convex one; see DEVLOG 2026-08-16 (6)) — deliberately does NOT attempt the abandoned
concave-side smooth-GRADIENT-blend feature reverted 4x the prior week (`../../DEVLOG.md` 2026-08-15
(8)-(19)), a different, harder problem (live GPU-mesh color blending) than this flat-blended-patch
silhouette fill — so a bent BUTT-capped chain doesn't leave a silhouette hole on either side.
`AtlasExport
Coordinator`/`tools/export_game_assets.gd` both now build `polygons`/`colors`/`paint` via
`StrokeBoundarySampler.build(doc, -Vector2(bounds.position), texels_per_cell)` instead of
`FaceBoundarySampler.polygons()/fill_colors()` directly — `FaceBoundarySampler`'s own public API is
untouched (still used elsewhere), just no longer the atlas bake's own entry point.

**Zero runtime/shader cost either way** — `GamePreviewRenderer.CRISP_EDGE_ATLAS_SHADER_SRC` is
byte-identical; every new cost (more polygons in `PolygonSdf`'s own O(pixels x segments) loop, the
new per-texel `Callable` invocations for a gradient) is inside `AtlasExportCoordinator.run_export()`'s
existing offline per-asset bake loop, unreachable from any game-facing code path.

`EdgeGradientMath`/`EdgeJointGeometry` (`features/`) hold the actual per-point gradient/joint math,
lifted verbatim out of `CanvasView` (which now just delegates to them) so the live canvas and the
bake share one implementation instead of two copies drifting apart — see their own class doc
comments and `../../DEVLOG.md` 2026-08-16.

## File map

Data (`documents/`):
- `atlas_manifest.gd` (`AtlasManifest`) — v3 shape, one entry per `.svgart` file, no per-variant
  nesting (see "Exporting to the game" above, DEVLOG (18)). `build`/`write(entries, sdf_page_files,
  color_page_files, page_size, shader_filename, spread_cells, ...)`.
- `atlas_packer.gd` (`AtlasPacker`) / `atlas_writer.gd` (`AtlasWriter`) — unchanged pure
  geometry/blit-and-edge-extend helpers (see `../../ATLAS_EXPORT.md`... actually
  `.claude/docs/ATLAS_EXPORT.md`); reused as-is, just called with the new (much smaller,
  `sdf_bake_dims`-sized) item dimensions and twice per batch (SDF pass, color pass).

Feature (`features/`):
- `face_boundary_sampler.gd` (`FaceBoundarySampler`) — pure `AssetDocument` → one closed polygon
  (grid-cell space) per visible face, `polygons(doc)`; parallel `fill_colors(doc)` (same
  order/indices, both walk a shared `_visible_faces()` helper so they can't drift out of sync).
- `polygon_index.gd` (`PolygonIndex`) — the per-bake spatial index `PolygonSdf.bake`/`bake_color` answer
  through (tiles, segment buckets, row crossings); exact against `PolygonSdf`'s per-point reference.
- `polygon_sdf.gd` (`PolygonSdf`) — analytic distance math, built on `Geometry2D
  .is_point_in_polygon`/`get_closest_point_to_segment` (engine builtins, not hand-rolled).
  `bake`/`bake_color(polygons, ..., width, height, cell_size: float = 1.0)` — the two
  control-texture bakers.
- `game_preview_renderer.gd` (`GamePreviewRenderer`) — owns `CRISP_EDGE_ATLAS_SHADER_SRC` (MultiMesh,
  what actually ships) plus `sdf_bake_dims(canvas_cells) -> Dictionary` (`{bake_cells, cell_size}`),
  shared by `AtlasExportCoordinator` (+ its duplicate call sites) so every game-exported atlas bakes
  identically. Pure static/const utility now — the live-preview render pipeline that used to share
  this file (SVG rasterize, debounce, `rendered` signal) was removed with the Preview dock.

Coordinator (`main/`):
- `atlas_export_coordinator.gd` (`AtlasExportCoordinator`) — the one export pipeline, see "Exporting
  to the game" above.

UI (`ui/`):
- `settings_dialog.gd` (`SettingsDialog`) — atlas page size + target dir fields (moved here once the
  old per-run `AtlasExportDialog` footer was removed, see `.claude/docs/ATLAS_EXPORT.md`).

Tests (`tests/unit/`): `face_boundary_sampler_test.gd`, `polygon_sdf_test.gd` (both fully headless —
pure geometry/distance math), `game_preview_renderer_test.gd` (`sdf_bake_dims` only, headless),
`atlas_manifest_test.gd` (v3 shape + round-trip), `atlas_packer_test.gd`/`atlas_writer_test.gd`
(unchanged). **`AtlasExportCoordinator` itself has no test file** — it needs `DocumentIO`/`Settings`
wiring, same untested-by-design boundary the rest of this codebase's UI-owning coordinators have.
**The atlas shader's actual on-screen sharpness/batching has no headless test** — verified by
building the EXE and by the `stronghold` proof scene (DEVLOG (16)).

## Build history

- `../../DEVLOG.md` **2026-07-17 (6)** — shipped the (later-rejected) hard alpha-threshold Crisp
  toggle.
- **(7)** — forced Nearest filter on when Crisp is on (needed for the threshold approach to show at
  all; later reverted in (9)).
- **(8)** — user rejected the threshold result outright ("real lines, not pixels"); rebuilt as a
  baked analytic SDF pass — still architecturally wrong (baked once, not live).
- **(9)** — found the real bug: SDF must reconstruct live, at display time. Moved the shader into
  `PreviewPanel`; reverted (7)'s Nearest-filter forcing (now counterproductive).
- **(10)** — found a second, distinct bug: dark fringe from sampling color off a texel blended
  toward transparent/black. Added the separate hard-nearest `color_tex`.
- **(11)** — found a third, distinct bug: residual jagged "ghost" pixels from the `max(face_coverage,
  raw_alpha)` stroke fallback letting the old wide AA band show through. Dropped the fallback.
- **(12)** — corners visibly rounded (expected SDF/bilinear limitation, not a bug this time).
  Supersampled the bake 8× (capped) via `PolygonSdf`'s new `cell_size` param.
- **(13)**/**(14)** — user confirmed it worked, asked for sharper; tightened the AA band multiplier
  (1.0 → 0.6 → 0.25), a free (zero runtime cost) tuning constant.
- **(15)** — first export pass: one texture pair per canvas, one `Sprite2D`+`ShaderMaterial` per
  sprite (`CrispEdgeExport`). **Rejected by the user** — didn't match the actual goal (shared atlas,
  MultiMesh2D batching) — fully superseded by (16), not kept.
- **(16)** — the real export: replaced (15) with a shared SDF+color atlas integrated into the
  existing Atlas Export pipeline (`AtlasPacker`/`AtlasWriter`/`AtlasManifest` v2), retired the old
  flat per-canvas SVG export and flat-baked atlas mode entirely (`CanvasExporter.export_all`,
  `CanvasBaker`, `VariantManifest` all removed), added the MultiMesh-aware
  `CRISP_EDGE_ATLAS_SHADER_SRC`, and built a real proof-of-concept `MultiMeshInstance2D` scene in
  `stronghold` (still otherwise greenfield) confirming it renders correctly and batches.
- This doc — all of the above pulled into one place per `../../CLAUDE.md`'s "spin out a per-feature
  doc when several entries turn out to be one isolated cluster" rule.
- **(17)** — user built real game-art content (terrain/grass/tree/rock) and ran the `stronghold`
  proof scene themselves; screenshot showed oversized/overlapping instances (the demo scene's own
  `TILE_SPACING`/`DISPLAY_SCALE`/camera-zoom constants, not a pipeline bug — fixed) and blocky
  internal same-asset seams (a real pipeline gap: `color_tex`/`color_atlas` switched
  `filter_nearest` → `filter_linear`, see "Standing decision" above for why that's safe).
- **(18)** — unrelated: the Variants (multi-canvas) feature was removed project-wide. Atlas Export's
  manifest bumped to v3 (flat per-file, no per-variant nesting — see `../../CLAUDE.md`), and the
  tool scripts (17) used (`tools/build_game_assets.gd`/`export_game_assets.gd`) were deleted since
  they targeted the old multi-canvas API; the real `.svgart` content they produced was kept.
- **(19)** — found a fourth, distinct baking bug (this one pre-dates (17), just not yet hit by
  content with real face overlap): `PolygonSdf.nearest_polygon_index` picked whichever polygon's
  boundary was nearest by unsigned distance, ignoring containment — visibly deformed the tree
  trunk's baked shape wherever it overlapped the canopy. Fixed to check containment first (topmost
  polygon in z-order wins), nearest-boundary only as the outside-every-polygon fallback. `tools/
  export_game_assets.gd` rewritten against the new (18) flat-manifest API and re-run to ship the fix.
- **(20)** — user confirmed (19) fixed the trunk, then reported the real `stronghold` render came
  out upside down. Isolated to the MultiMesh/atlas path only (Preview dock, no `QuadMesh` involved,
  already rendered right): `QuadMesh`'s own default UV is V-flipped for 3D use, and `CRISP_EDGE
  _ATLAS_SHADER_SRC`'s `vertex()` was remapping it straight into the atlas rect with no correction.
  One-line V-flip before the remap fixed it for every real consumer following the documented
  MultiMesh2D pattern, not just the demo scene.
- **2026-07-19** — pages were always written at the full `page_size` square regardless of how
  sparsely packed they were (a project with a handful of small assets still shipped a full 4096×4096
  PNG). Added `AtlasWriter.trim_pages` (crops each composed page to the union of its own placements'
  rects, grown by the padding gutter) and bumped the manifest to v4 (`page_dims` per page). See
  `.claude/docs/ATLAS_EXPORT.md` for the packer/writer side of this change.
