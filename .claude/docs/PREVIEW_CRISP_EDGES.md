# Preview dock "Crisp" — live analytic-SDF edge reconstruction

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a one-line pointer). This one
cluster spans **ten** same-day DEVLOG entries (2026-07-17 (6) through (15)) as the technique went
through several genuinely wrong attempts before landing — that history is the point of this doc:
read it before touching this code again, so a future pass doesn't re-walk the same dead ends.

## What it is

A "Crisp" checkbox in the Preview dock header (next to "Nearest filter"), backed by
`GamePreviewRenderer`/`PolygonSdf`/`FaceBoundarySampler`/`PreviewPanel`. The Preview dock shows
"as-in-game" rasterized rows (`GamePreviewRenderer`, see its own docstring) at small pixel sizes
(16×16, 32×32, ...) zoomed up for inspection. At those sizes, thorvg's own antialiasing on a
diagonal/curved edge reads as an ugly wide blur once zoomed — Crisp reconstructs that edge from the
real vector geometry instead, so it stays a clean, smooth, consistently-thin line at *any* zoom, the
same effect font/vector renderers get from a signed distance field (SDF).

**Now also exported to the game** (`CrispEdgeExport`, DEVLOG (15)) — see "Exporting to the game"
below — but adoption per-sprite is a *game-side* choice; nothing forces any given asset to use it.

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

**What actually works**, in `GamePreviewRenderer.CRISP_EDGE_SHADER_SRC` (the live shader, NOT baked
— see attempt 2 above; the canonical copy moved here from `ui/preview_panel.gd` in (15) so the
Preview dock's live draw and the game export can never silently drift apart):

```glsl
void fragment() {
    vec4 fill = texture(color_tex, UV);       // hard nearest-neighbor face color, never blended
    float enc = texture(sdf_tex, UV).r;        // smooth analytic signed distance, bilinear-sampled
    float d = (enc - 0.5) * 2.0 * spread_cells;
    float aa = max(fwidth(d) * 0.25, 0.0001);   // screen-space AA width, tuned snug (DEVLOG (13)/(14))
    float face_coverage = 1.0 - smoothstep(-aa, aa, d);
    COLOR = vec4(fill.rgb, face_coverage);
}
```

- **`sdf_tex`** (`PolygonSdf.bake`) — a smooth, *analytic* signed distance to the nearest face
  boundary, computed from the real vector geometry (`FaceBoundarySampler`, walking
  `doc.faces`/`doc.edges`/`doc.vertices` directly — not derived from thorvg's raster, which would
  just re-bake the same quantization this feature exists to remove). `filter_linear`, since bilinear
  reconstruction of the distance field is what makes the edge continuous.
- **`color_tex`** (`PolygonSdf.bake_color`) — a *separate*, hard nearest-neighbor "whose fill color
  wins here" texture. Deliberately never blended: sampling color from a texel that's linearly (or
  even just adjacently) blended toward a transparent/background texel's own RGB (usually stored as
  black) produces a dark fringe right at the edge, even though alpha itself is correct — this was a
  distinct bug from the threshold/baking ones above (DEVLOG (10)), found and fixed separately. This
  is the *exact* split the game's own now-removed Shader Tiles feature used for its metaball
  blending: "kept apart so the blob boundary can blend softly while the fill still reads as one
  shape's flat color, never an average of two." `filter_nearest`.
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

## v1 scope — known, accepted gaps

- **Face fills only.** `FaceBoundarySampler`/`PolygonSdf` only model closed face loops. A stroked
  edge or a standalone open line (Line tool) has no SDF opinion, so under Crisp it's simply
  invisible (alpha is `face_coverage` alone — see attempt 3 above for why there's no raster
  fallback). Extending this to strokes/open lines is a real, tracked candidate — see `../../TODO.md`
  ("Extend the Preview dock's SDF crisp-edges pass to strokes/open lines"); needs a width-aware
  per-edge distance (vs. `edge.width/2`), not just inside/outside a closed loop.
- **Not combined with Atlas Export.** `AtlasPacker`/`AtlasWriter`/`AtlasManifest` are strictly
  one-texture-per-item today; Crisp's control-texture pair has no atlas-packing path. See "When to
  use this vs. Atlas Export" below, and the `TODO.md` candidate.
- **Not mirror-aware in any special way** — but doesn't need to be: `TopologyOps.mirror_across_axis`
  writes real slave-side vertex/edge/face data into the document (see `../../CLAUDE.md` "Mirror
  mode"), so `FaceBoundarySampler` walking `doc.faces` directly already sees mirrored geometry with
  zero extra code.

## Exporting to the game

`documents/crisp_edge_export.gd` (`CrispEdgeExport`) writes the game-facing contract to
`<export_target>/crisp_edges/`, mirroring `TextureExport`'s shape (shared shader + registry,
`_write_text` helper) extended with a per-canvas texture pair, mirroring `CanvasExporter`'s
per-canvas loop (`CanvasExporter.export_name`/`AssetDocument.wrap_canvas`, reused directly):

- `crisp_edges.gdshader` — one shared copy of `GamePreviewRenderer.CRISP_EDGE_SHADER_SRC`,
  regardless of canvas count.
- `<canvas>_sdf.png` / `<canvas>_color.png` — one pair per canvas, baked via `PolygonSdf.bake`/
  `bake_color` through `FaceBoundarySampler`, at `GamePreviewRenderer.sdf_bake_dims(canvas_cells)`'s
  resolution — the *exact* same resolution the Preview dock's own live Crisp toggle bakes at, so
  what's shown there is what ships, byte-for-byte.
- `crisp_edges_registry.json` — `{"version", "shader", "spread_cells", "canvases": {"<name>":
  {"sdf", "color", "canvas_cells", "bake_cells"}}}`.

Wired into `editor_shell._export_all_canvases()` (`_export_crisp_edges()`, right after the
`CanvasExporter.export_all` loop) — **always on**, same stance `_export_textures()`'s registry
already takes: every canvas gets its control-texture pair, and whether a given sprite actually
*uses* the crisp shader in-game is a game-side choice, not an export-time gate. Not hooked into the
legacy single-svg `_on_export_path` — matches the existing asymmetry `_export_textures()` itself
already has there, not a regression introduced by this pass.

## Recommended in-game usage pattern

This answers "how do I actually use the exported files well" — none of this is built (stronghold is
untouched, see `../../CLAUDE.md`'s "editor never builds game"), it's guidance for whoever wires it up:

- **Sizing.** Set `sprite.texture = color_tex` (it doubles as both the shader's color input *and* the
  quad-size reference — no separate texture needed just for geometry) and `sprite.scale =
  target_px_size / color_tex.get_size()` to render at the intended game tile size while staying crisp
  at *any* camera zoom. This is the actual mechanism behind "ship less data, same quality at any
  zoom" — the bake resolution (capped at 256px) is decoupled from how large the sprite ever appears
  on screen.
- **Material.** One `ShaderMaterial` per sprite (`crisp_edges.gdshader`), with `sdf_tex`/`color_tex`/
  `spread_cells` shader params set from the registry's per-canvas entry.
- **When to use this vs. Atlas Export.** Standalone, "hero," or frequently-scaled sprites (a player
  character, a large creature) → Crisp shader. Numerous small background/clutter tiles → flat
  Atlas-baked (`.claude/docs/ATLAS_EXPORT.md`). Same orthogonal-strategies framing that doc already
  uses for Textures vs. Atlas Export — Crisp and Atlas Export are not meant to be combined as-is.
- **TileMap caveat.** Not a drop-in fit: a `TileMap` layer shares one material/atlas source, so
  per-cell distinct `sdf_tex`/`color_tex` uniforms aren't natively supported the way one `Sprite2D`'s
  own `ShaderMaterial` is. Using Crisp-shaded art on a TileMap would need either one shared
  control-texture atlas across every tile of that layer, or per-cell `Sprite2D`s instead of TileMap
  cells — real future work, not attempted here.
- **Batching caveat.** Unique per-sprite textures generally break 2D batching regardless of shader —
  not a cost this technique introduces, just worth knowing it's not "free" at scale the way a single
  shared atlas texture is.
- **Combining with Atlas Export** would need `AtlasPacker`/`AtlasWriter`/`AtlasManifest` to support
  2-3 companion textures per item with matching UV rects, and padding/edge-extension
  (`AtlasWriter._edge_extend`) applied to *all* of them, not just the color page — real, tracked
  future work (`../../TODO.md`), not attempted now.

## File map

Data (`documents/`):
- `crisp_edge_export.gd` (`CrispEdgeExport`) — the game-facing export, see "Exporting to the game"
  above. `write_all(doc, dir) -> Dictionary` (flat `{artifact_name: Error}`, same convention
  `CanvasExporter.export_all` returns).

Feature (`features/`):
- `face_boundary_sampler.gd` (`FaceBoundarySampler`) — pure `AssetDocument` → one closed polygon
  (grid-cell space) per visible face, `polygons(doc)`; parallel `fill_colors(doc)` (same
  order/indices, both walk a shared `_visible_faces()` helper so they can't drift out of sync).
  Walks each loop side via `doc.edges.find_between` + `EdgeData.sample` (same idiom
  `SvgExporter._curved_face_svg` uses for a curved `<path>` boundary) but emits raw points instead
  of SVG commands. A loop side walked backwards (`va != e.a`) samples canonically and reverses the
  point list after, rather than re-deriving a backwards curve — a plain reversal traces the exact
  same geometry, tail-first, which is all a flat point set needs.
- `polygon_sdf.gd` (`PolygonSdf`) — analytic distance math, built on `Geometry2D
  .is_point_in_polygon`/`get_closest_point_to_segment` (engine builtins, not hand-rolled).
  `polygon_signed_distance`/`union_signed_distance` (min() across each polygon's *own* signed
  distance — the exact union SDF). `nearest_polygon_index` (closest by *unsigned* distance, for
  color, independent of the smooth signed field). `bake`/`bake_color(polygons, ..., width, height,
  cell_size: float = 1.0)` — the two control-texture bakers described above.
- `game_preview_renderer.gd` (`GamePreviewRenderer`) — bakes `sdf_texture`/`color_texture` (both
  null unless `crisp_edges`) alongside the normal raster; `rendered(scale, texture, sdf_texture,
  color_texture)`. Pure CPU for the crisp bake (no GPU/SubViewport pass at all for it — only the
  library-recipe raster pass still needs one), so unlike that pass this is fully headless-testable.
  Also owns the canonical `CRISP_EDGE_SHADER_SRC` (the shader text — moved out of `PreviewPanel` in
  (15)) and `sdf_bake_dims(canvas_cells) -> Dictionary` (`{bake_cells, cell_size}`, shared by this
  class's own bake branch and `CrispEdgeExport`), so preview and export can never silently drift.

UI (`ui/`):
- `preview_panel.gd`'s `_TiledPreview` — the actual `draw_texture_rect` call site, i.e. the row's
  *real* current on-screen zoom, which is why the reconstruction shader *runs* here and not in
  `GamePreviewRenderer` (see attempt 2 above) — though the shader *text* itself now lives on
  `GamePreviewRenderer.CRISP_EDGE_SHADER_SRC` (moved in (15) so it's shared with the export). `_update_material` lazily compiles it
  once, swaps texture uniforms per update (mirrors `TextureBaker`'s own "compile once" split).
  `material = null` when `_sdf_tex` is null, so a plain (non-crisp) row draws exactly as before.
- `preview_dock.gd` — threads `sdf_tex`/`color_tex` through its per-scale texture cache
  (`_tex_by_scale`) the same way `tex`/`frame_px` already were.
- `main/editor_shell.gd` — `preview_crisp_cb` checkbox (Settings-persisted,
  `SettingsKeys.UI_PREVIEW_CRISP_EDGES`), `_on_preview_rendered` forwards the extra signal args.
  Independent of the "Nearest filter" checkbox — that only ever affects the base fill's own
  sampling now, not edge crispness (an earlier pass force-coupled them for the now-rejected
  threshold approach, then reverted it — see attempt 1/2 above).

Tests (`tests/unit/`): `face_boundary_sampler_test.gd`, `polygon_sdf_test.gd` (both fully headless —
pure geometry/distance math, no Node/GPU needed), `game_preview_renderer_test.gd` (the crisp-bake
path is headless-testable too, per above, including `sdf_bake_dims`; the library-recipe GPU path
stays EXE-only), `preview_panel_test.gd` (material attaches/clears correctly — state only, not a
visual assertion), `crisp_edge_export_test.gd` (`temp_dir_test_case` — real disk round-trip: shader
file content, registry JSON shape, PNG dimensions/pixel content — fully headless too, since writing
PNGs/JSON involves no GPU pass at all, unlike the shader's own on-screen appearance).
**The shader's actual on-screen sharpness/smoothness has no headless test** — every visual claim in
this doc was verified by building the EXE and looking at the Preview dock, same as the rest of this
feature's whole history.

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
- This doc — all of the above pulled into one place per `../../CLAUDE.md`'s "spin out a per-feature
  doc when several entries turn out to be one isolated cluster" rule.
- **(15)** — user asked whether the "same result at every preview size" observation meant a smaller
  export could save disk/atlas space; answer was no as-is (Crisp never shipped to the game), which
  motivated actually exporting it. Explored this repo's existing export precedent (Textures/Atlas
  Export) and confirmed `stronghold` is genuinely greenfield first. Deduped the shader text +
  bake-resolution formula into `GamePreviewRenderer` (`CRISP_EDGE_SHADER_SRC`/`sdf_bake_dims`), added
  `CrispEdgeExport`, wired it into `_export_all_canvases()`, always-on. See "Exporting to the game"/
  "Recommended in-game usage pattern" above for the shipped shape and the usage guidance this
  session's discussion converged on.
