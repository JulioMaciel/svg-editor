# Terrains (seamless-tileable ground fills, clipped-tile game rendering)

A fifth `render_category` (`AssetClassNaming.RENDER_CATEGORY_TERRAIN`, `"terrain"`) for seamless
square ground patches — grass, dirt, stone floor — meant to fill a huge tile-grid map (the target
game's stated scale: ~1028x1028 tiles) as the backmost render layer. Reuses the existing
`AssetDocument.tile_period` fixed-square-export mechanism outright (see "Standing decision: no
parallel period field" below) rather than inventing a second one. The category's own new surface
area is: seam-wrapped baking so a patch's atlas tile genuinely repeats with no visible seam, a
wrap-mode atlas gutter to match, and a game-side `TerrainAssets.Renderer.fill(region, cell_size)`
that clips partial edge tiles by cropping both the mesh and the atlas UV proportionally instead of
leaving overhang for the GPU to clip.

## Why the existing static-asset bake path can't just be reused as-is

Two real defects, not stylistic ones:

1. **The SDF fades at the patch's own edge.** `GamePreviewRenderer`'s shader coverage is
   `1 - smoothstep(-aa, aa, d)`, and `d` (from `PolygonSdf.bake`) crosses zero exactly at a
   baked shape's own boundary. For an ordinary prop that boundary is the silhouette's real edge —
   correct. For a terrain patch, the boundary IS the tile's own square edge, so every exported
   patch would render with a soft, semi-transparent rim — a visible checkerboard of seams once
   tiled, worse the smaller `tile_period` is (the rim is a fixed number of texels regardless of
   patch size).
2. **The atlas gutter is edge-extend.** `AtlasWriter._edge_extend` duplicates the nearest edge
   pixel outward into the packing padding, so under `filter_linear` the outermost texel row blends
   against a copy of itself, not against the content that would actually sit there once the tile
   repeats. Fixing (1) alone still leaves this faint secondary seam.

Both are fixed by making the *bake* genuinely periodic (`TerrainWrap`) and making the *gutter*
wrap to the tile's own opposite edge (`AtlasWriter._wrap_extend`) instead of duplicating an edge.

## TerrainWrap (`features/terrain_wrap.gd`)

Pure `Dictionary -> Dictionary` transform over `StrokeBoundarySampler.build`'s own output shape
(`polygons`/`colors`/`paint`/`pattern_recipe_ids`/`tint_target`, index-parallel) — no Image/Node
dependency, unit-tested directly (`tests/unit/terrain_wrap_test.gd`). Only polygons whose bbox
actually reaches within a small margin (`GamePreviewRenderer.SDF_SPREAD_CELLS + 0.5`, in grid
cells) of the tile square's edge get duplicated, at the same 8 `±period` offsets
`CanvasView._draw_tiling_ghosts` already draws for the live seam-preview — an interior polygon's
copies could never influence a texel near the seam, and unconditional wrapping would multiply
polygon count (and bake cost, which is O(pixels × segments)) by 9 for no benefit. Each
polygon's copies come right after it (2026-09-26), keeping its place in paint order -- appended after
every original, a wrapped copy of a LOW shape painted over a higher original on the opposite edge.

A duplicate's `paint` callable (gradient/vertex-color sampler) is compensated to sample the
*original* callable at `p - offset`: since `offset` is an exact multiple of `period`, this makes
the duplicate's baked color at any point identical to what a true infinite periodic tiling of the
original gradient would produce there. A flat-color polygon (`paint[i]` invalid) needs no
compensation — `colors[idx]` alone is position-independent. A duplicated polygon carrying a
pattern fill is compensated the same way but via a separate `uv_offsets: Array[Vector2]` output
(index-parallel with `polygons`, zero for every original) instead — patterns are sampled directly
inside `PolygonSdf.bake_color`, not through a `paint` callable, so `bake_color` grew its own
trailing `uv_offsets` parameter (`uv_p := p - uv_offsets[idx]`, defaulted `[]` so every existing
non-terrain caller is byte-identical).

`AtlasExportCoordinator.run_export`'s prep loop calls `TerrainWrap.wrap` right after
`StrokeBoundarySampler.build`, only when `doc.render_category == RENDER_CATEGORY_TERRAIN` — every
downstream step (`_build_pattern_arrays`, the color-variant loop, `_bake_job`) already reads
`polygons`/`paint`/`pattern_recipe_ids`/`uv_offsets` straight off the (now-wrapped) `built` dict,
so nothing else needed to change shape.

## Wrap-mode atlas gutter (`documents/atlas_writer.gd`)

`AtlasWriter.compose_pages` gained a `wrap_keys: Dictionary` parameter (default `{}`, so every
non-terrain caller is unaffected). A placement whose key is in `wrap_keys` gets its padding gutter
filled by `_wrap_extend` (reads the rect's own opposite edge, via `posmod` against `rect.size`)
instead of `_edge_extend`. `AtlasExportCoordinator` builds `wrap_keys` once, from the final
`entries` dict (covers both a freshly-baked AND a cache-hit terrain asset — a cache hit never
re-runs the prep loop's own `is_terrain` local, but its manifest entry's `render_category` is
already known), and passes the same dict to both the SDF and color `compose_pages` calls — one
`wrap_keys` dict serves both passes for free since `AtlasPacker.scale_placements` preserves each
placement's `key`.

`_wrap_extend`'s two passes (left/right, then top/bottom) are independent of each other — unlike
`_edge_extend`, neither reads a pixel the other pass already wrote, so a diagonal corner gutter
pixel wraps correctly in **both** axes at once with no ordering dependency.

## Coverage warning

`AtlasExportCoordinator._check_terrain_coverage` scans a terrain bake's own outermost SDF texel
ring after baking; any texel encoding "fully outside" (`enc > 0.99`, i.e. `d >= spread_cells`, see
`PolygonSdf.bake`'s own `enc = clamp(d/spread*0.5+0.5, 0, 1)`) logs
`WARNING: terrain <name> does not fully cover its tile` — the single most likely terrain-authoring
mistake (the base fill face doesn't actually span the full `tile_period` square) caught at export
time instead of shipping as a mystery transparent gap once the game tiles the patch.

## Manifest v9 (`documents/atlas_manifest.gd`)

Gained `tile_period: int` (default 0) / `terrain_family: String` (default `""`) on `Entry`, sourced
from the matching `AssetDocument` fields the same way `render_category`/`creature_facing` already
are (fresh bake reads the doc; cache hit reuses the previous entry verbatim). A pre-v9 manifest
entry has neither key — `parse` defaults both, same graceful-degrade every prior version bump here
used.

## TerrainAssets codegen (`documents/asset_class_writer.gd`)

A third generated render class alongside `StaticAssets`/`DynamicAssets`, written as
`terrain_assets.gd` (`class_name TerrainAssets`). `_collect_terrain_rows` groups manifest entries
by `AssetClassNaming.terrain_family_of` (see "Standing decision: explicit terrain family" below),
sorts each family's members by their own `asset_name` for a deterministic variant order, and — like
`_collect_dynamic_rows` — picks whichever atlas page most of a family's members actually landed on
(`_dominant_page`), dropping (with a logged warning) any member that landed on a different page,
since a `Renderer` (one `MultiMeshInstance2D`) binds exactly one `ShaderMaterial` for its whole
life.

`Data.variants` is deliberately a **plain `Array`**, not `Array[Color]` — the same reason
`DynamicAssets.Data.facings` is a plain `Dictionary`, not `Dictionary[String, Dictionary]` (see
that class's own doc comment in `asset_class_writer.gd`): a nested typed container pulled back out
of a `const _ROWS` dict-of-array literal in the *generated* file carries no per-element type
metadata, so a typed target there would need a fresh literal expression, which a value read out of
`_ROWS` at runtime isn't.

### The clipped-tile fill

`TerrainAssets.Renderer.fill(region: Rect2i, cell_size: float, seed: int = 0)` is a one-shot bulk
operation, unlike `StaticAssets`/`DynamicAssets`'s incremental `place()`/`move()`/`remove()` API —
terrain is authored as "cover this whole region," not individually placed instances. It resizes the
`MultiMesh` exactly to however many `period`-sized tile squares intersect `region`, then per tile:

- `overlap := tile_rect.intersection(region)` — this **is** the clipping. A tile fully inside
  `region` gets `overlap == tile_rect`; a tile straddling the region's outer edge gets a smaller
  rect.
- The instance's quad is scaled/positioned to `overlap`'s own pixel rect (not the full tile), and
  its atlas UV sub-rect is cropped by the exact same fraction
  (`frac_pos = (overlap.position - tile_rect.position) / period`,
  `frac_size = overlap.size / period`) — so a half-cut edge tile shows exactly its own visible half
  of the source art, not the whole tile squeezed into a smaller quad.
- This was the user-confirmed design choice over a single big quad + wrapping shader: one
  `MultiMesh` per family, one draw call per page regardless of region size (a 1028×1028 map at a
  16-cell period is ~65×65 ≈ 4.2k instances), zero new shader — `INSTANCE_CUSTOM` already carries
  an arbitrary UV rect, `crisp_edges_atlas.gdshader` is untouched.
- Variant selection (`_pick_variant`) is a seeded hash of each tile's own `(tx, ty, seed)` —
  deterministic (the same `(region, cell_size, seed)` always re-fills identically) and needs no
  per-tile state.

## Generated demo scene (`assets_demo.gd`)

`AssetClassWriter.build_demo_scene_source` fills the world with every exported terrain family
BEFORE scattering static assets or spawning dynamic ones, so terrain always draws as the backmost
layer (same-`z_index` `CanvasItem` siblings draw in `add_child` order — no explicit `z_index`
needed). Each family gets its own equal-width vertical band across the demo's existing
`GRID_CELLS` world (`terrain_band_w := GRID_CELLS / family_count`) rather than every family filling
the same full square — so more than one exported terrain is actually visible at once instead of the
last-added one fully covering every other. The "nothing exported yet" early return also checks
terrain rows now, so a terrain-only library still generates a working demo.

## Sample content (`tools/seed_terrain_demo.gd`)

A one-shot headless seeder (same shape as `tools/seed_creature_color_variant_demo.gd`) that adds 3
sample terrain assets straight into the real asset library and runs a full Atlas Export — the
fastest way to get real, working terrain content into a target game's generated demo without
hand-drawing in the editor UI: `grass_a`/`grass_b` (shared `terrain_family = "grass"`, so
`TerrainAssets.fill()`'s seeded per-tile variant pick has two real options to alternate between)
and `dirt_a` (family left unset, exercising `terrain_family_of`'s own-name fallback instead of the
explicit-field path). Each is a flat base-color square filling the full `tile_period` square plus a
few small accent shapes kept well clear of `TerrainWrap`'s own border margin, so the accents are
pure interior "texture" and never get seam-duplicated. Safe to re-run — always overwrites just
these 3 entries by name. Run via:
```
Godot_v4.7.1-stable_win64.exe --headless --path <svg-editor project> res://tools/seed_terrain_demo.tscn
```

## Editor UI

`RenderCategoryPopup` gained a 5th category button ("Terrain") and a `_terrain_box` (visible only
while Terrain is selected): 4 Tile Size preset buttons (8/16/32/64, the sizes named in the root
`CLAUDE.md`) plus a spinbox for any other value, and a Family `LineEdit`. Picking Terrain seeds the
spinbox to 16 if `tile_period` was 0 (so Confirm never silently writes a 0-period terrain — the
export guard below is the backstop, not the primary defense). Committing writes
`AssetDocument.tile_period`/`terrain_family` alongside `render_category`, through the same
`_apply_render_category` path `creature_facing`/`color_variant_count` already use. Leaving Terrain
clears `terrain_family` (same "leaving Creature clears facing/variant_count" precedent) but does
**not** clear `tile_period` — that field is general-purpose (any doc can be a fixed-period seamless
asset, terrain or not, see `AssetDocument.tile_period`'s own doc comment), so re-categorizing away
from Terrain shouldn't silently discard an otherwise-meaningful period.

`FileSystemPanel` gained a 6th category section ("Terrain," `_draw_glyph_terrain` — a 2x2
checkerboard outline) and `ThemeProvider.COLOR_CATEGORY_TERRAIN` (earthy brown, distinct from
`COLOR_FOLDER`'s paler tan).

## Standing decision: no parallel period field

Terrain does **not** get its own `terrain_tile_size`-style field. `AssetDocument.tile_period` was
already exactly "fixed square export region of N cells," already drove `ExportBounds.compute`'s
`Rect2i(0, 0, period, period)` short-circuit, and already had a canvas seam-ghost preview
(`CanvasView._draw_tiling_ghosts`, toggle `T`) drawing the same 8 wrapped copies `TerrainWrap` now
bakes for real. Introducing a second field would just be two names for the same number with a sync
hazard between them.

## Standing decision: explicit terrain family, not a name-suffix guess

`AssetClassNaming.terrain_family_of(asset_name, terrain_family)` returns the stored field when
non-empty, else falls back to `asset_name` unchanged. Unlike creature facing (`_n`/`_e`/`_s`/`_w`,
a hard unambiguous suffix `creature_family_from_name` strips), a terrain name has no equivalent
convention — `grass_2` has no unambiguous separator between "family" and "variant index" — so
guessing would risk silently merging two unrelated single-tile terrains into one family. The
Render Category popup's Family field is where a user opts multiple terrain assets into sharing one
game-side `TerrainAssets` row/variant array.

## Explicitly out of scope (this pass)

- **Terrain-to-terrain transitions / autotiling** (grass meeting dirt with an edge/corner blend) —
  a real future feature, but a much larger one (per-asset transition-role tagging, mask baking, a
  game-side neighbor-lookup tiler). This pass is flat-fill-only: one terrain family fills a region,
  hard boundary where two differently-tagged regions meet.
- **No automatic seam-ghost toggle-on** when opening a terrain doc. `CanvasView`'s tiling-preview
  flag is deliberately session-global and persists across documents by design (a user who turned it
  off wants it off); forcing it on as a side effect of opening one particular category of file would
  violate that. Press `T` — it's the natural companion view for authoring seamless tiles either way.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Terrain category reuses `tile_period`, no parallel field.** The `terrain` render category (see
`.claude/docs/TERRAINS.md`) needs a fixed square export size, which `AssetDocument.tile_period`
already was for any doc — a terrain asset just requires `tile_period > 0` (enforced at export,
Atlas Export skips a terrain asset with none rather than baking garbage). Seam-wrapped baking
(`TerrainWrap`) + a wrap-mode atlas gutter (`AtlasWriter._wrap_extend`) make the exported patch
genuinely tile with no visible seam; the game-side `TerrainAssets.Renderer.fill(region, cell_size)`
clips partial edge tiles by proportionally cropping both mesh and atlas UV, never leaving overhang
for the GPU to clip. The generated demo scene (`assets_demo.gd`) fills one band per exported
terrain family, drawn backmost, before scattering static/dynamic assets on top;
`tools/seed_terrain_demo.gd` seeds real sample terrain content headlessly. Terrain-to-terrain
transitions/autotiling remain deliberately deferred — see TERRAINS.md's "Explicitly out of scope."
