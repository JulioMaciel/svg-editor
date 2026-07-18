# Atlas Export — the one game asset export path, shared SDF/color atlas pages

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections). This doc covers the packing/writing *infrastructure*
(`AtlasPacker`/`AtlasWriter`/`AtlasManifest`/`AtlasExportCoordinator`/`AtlasExportDialog`) — for the
SDF baking technique itself (what actually gets packed, and why) see `.claude/docs/
PREVIEW_CRISP_EDGES.md`, which owns that side in depth.

## What it is

Batch-selects canvases across many `.svgart` files and packs them into shared atlas pages + a JSON
manifest, so the game renders with far fewer drawcalls than one texture per sprite. **This is now
the one export path** (DEVLOG 2026-07-17 (16)) — the old flat per-canvas SVG export
(`CanvasExporter.export_all`) and the old flat-baked atlas mode (`CanvasBaker`, reusing
`GamePreviewRenderer`'s marker-substitution SubViewport pass) were both retired in favor of it, a
reversal of this doc's original "additive, not a replacement" framing. `AtlasExportCoordinator` now
bakes each selected canvas into an analytic-SDF + hard-nearest-color control-texture pair
(`PolygonSdf`/`FaceBoundarySampler`, see `PREVIEW_CRISP_EDGES.md`) instead of one flat baked image —
so the shipped atlas *does* need a runtime shader now (`crisp_edges_atlas.gdshader`), reversing the
original "zero runtime shader" framing too. The packing/composing/writing mechanics below are
unchanged by that switch — `AtlasPacker`'s packing is pure geometry (doesn't care what an item's
image contains), so the coordinator just calls `AtlasWriter.compose_pages` twice against the same
placements (once for SDF images, once for color images) instead of once.

## Standing decision

Packing is a pure shelf/row bin packer (`documents/atlas_packer.gd` `AtlasPacker` — `Item`/
`Placement`/`Result`, descending-height sort, each item's own pixel content inset by a small
padding+edge-extend gutter to guard against texture-filter bleed at region edges) across one or more
**size-capped** pages rather than one monolithic atlas (GPU max texture dimension is a real ceiling —
a naive "whole game, one drawcall" reading of "atlas" overclaims; realistically it is one drawcall
**per page/material**, still a large win over per-sprite drawcalls — and now, with `MultiMesh2D`
batching per page on the consuming side, genuinely close to that ideal). `documents/atlas_writer.gd`
`AtlasWriter` composes baked Images into page Images (pure CPU blit) and writes them as PNGs;
`documents/atlas_manifest.gd` `AtlasManifest` writes `atlas_manifest.json` (v2 — two parallel page
lists, `sdf_pages`/`color_pages`, since every packed item now has both, at the identical `page`/
`rect`; plus top-level `shader`/`spread_cells` fields — see `PREVIEW_CRISP_EDGES.md`). Two collision
guards: an asset-name collision (two different source files resolving to the same name)
auto-suffixes and logs rather than silently overwriting; an item whose reserved footprint cannot fit
any page at all is skipped (never clipped/overflowed) and reported. `main/atlas_export_coordinator
.gd` `AtlasExportCoordinator` is the batch pipeline coordinator (same downward-calls/upward-signals
shape as `TextureWorkspace`/`BorderStylesController`) — the **first feature to load multiple
`AssetDocument`s at once** (`DocumentIO.open` fresh per selected file, discarded after use),
deliberately never touching the shell's active document; `_open_atlas_export()` flushes the pending
autosave first in case the active document is among the selection. Also folds in re-exporting the
Textures marker-shader registry (`TextureExport.write`) on every run — now the single "export
everything the game needs" action, no separate trigger. `ui/atlas_export_dialog.gd`
`AtlasExportDialog` is the selection UI (flat file checklist, lazy per-file load only on check,
optional per-tag-key filter row, page-size/target-dir footer with a cheap size-only pack estimate,
item-sized via `GamePreviewRenderer.sdf_bake_dims` to match what's actually packed now) —
deliberately minimal-viable, same stance as `VariantsPanel`/`TagAssignPopup` (see `VARIANTS.md`).
Reachable via the toolbar's "Export →" button, the Variants dock's "Export All" button, and the
`FILE_EXPORT` shortcut — all three now open this one dialog.

## File map

Data (`documents/`):
- `AtlasPacker` — pure shelf/row bin packing (`Item`/`Placement`/`Result`), unchanged by the SDF
  switch.
- `AtlasManifest` — v2 multi-asset `atlas_manifest.json` builder/writer (two page lists + shader
  pointer, see `PREVIEW_CRISP_EDGES.md`).
- `AtlasWriter` — composes baked per-canvas Images into padded/edge-extended atlas page Images,
  writes them as PNGs; called twice per batch now (SDF pass, color pass).
- `CanvasExporter` — trimmed to just `export_name(doc, canvas)`, the shared naming rule this and
  `AtlasExportDialog` both key off of.

Feature (`features/`):
- `ProjectBrowser.list_all_files` — recursive-all variant of `list_tree` with no `expanded` param,
  enumerating every `.svgart` file for the file picker (the base `ProjectBrowser` is core, see
  `../../CLAUDE.md`).
- `PolygonSdf`/`FaceBoundarySampler`/`GamePreviewRenderer.sdf_bake_dims` — what actually gets baked
  per canvas now; see `PREVIEW_CRISP_EDGES.md` in depth, not duplicated here.

UI (`ui/`):
- `AtlasExportDialog` — file/variant checklist with lazy per-file load only on check, an optional
  per-tag-key filter row, and a page-size/target-dir footer with a cheap size-only pack estimate.

Coordinator (`main/`):
- `AtlasExportCoordinator` — owns the one export pipeline; the first coordinator to load multiple
  `AssetDocument`s at once, one per selected file, never touching the shell's own active document.
  Held by `editor_shell.gd`.

## Related precedent this feature borrows from

- `PREVIEW_CRISP_EDGES.md` — the SDF/color baking technique this pipeline packs, and the full
  history of what was tried and rejected before landing on it (including the export shape itself —
  DEVLOG (15) was a rejected first attempt, (16) is this).
- `TEXTURES.md` "Texturized colors" — the marker-substitution shader idiom, still exported
  game-wide alongside the atlas (`TextureExport.write`, now folded into this same export action).
