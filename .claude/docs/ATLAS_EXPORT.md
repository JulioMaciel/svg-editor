# Atlas Export — the one game asset export path, shared SDF/color atlas pages

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections). This doc covers the packing/writing *infrastructure*
(`AtlasPacker`/`AtlasWriter`/`AtlasManifest`/`AtlasExportCoordinator`) — for the
SDF baking technique itself (what actually gets packed, and why) see `.claude/docs/
PREVIEW_CRISP_EDGES.md`, which owns that side in depth.

## What it is

Bakes every asset in the `AssetStore` (one drawing each — no per-asset sub-selection; a project that
used to be several canvases in one file now gets that many sibling store entries sharing a key
prefix, see CLAUDE.md "Variants ... were tried and fully removed") and packs them into
shared atlas pages + a JSON manifest, so the game renders with far fewer drawcalls than one texture
per sprite. **This is now the one export path** (DEVLOG 2026-07-17 (16)) — the old flat per-file SVG
export and the old flat-baked atlas mode (`CanvasBaker`, reusing `GamePreviewRenderer`'s
marker-substitution SubViewport pass) were both retired in favor of it, a reversal of this doc's
original "additive, not a replacement" framing. `AtlasExportCoordinator` bakes each file into an
analytic-SDF + hard-nearest-color control-texture pair (`PolygonSdf`/`FaceBoundarySampler`, see
`PREVIEW_CRISP_EDGES.md`) instead of one flat baked image — so the shipped atlas *does* need a
runtime shader now (`crisp_edges_atlas.gdshader`), reversing the original "zero runtime shader"
framing too. The packing/composing/writing mechanics below are unchanged by that switch —
`AtlasPacker`'s packing is pure geometry (doesn't care what an item's image contains), so the
coordinator just calls `AtlasWriter.compose_pages` twice against the same placements (once for SDF
images, once for color images) instead of once.

**No manual selection dialog, but manual-only trigger (reversed 2026-08-04 — used to run
autonomously on a debounce; see DEVLOG 2026-07-18 for the original dialog removal this built on).**
The old `ui/atlas_export_dialog.gd` (`AtlasExportDialog`, a flat file-checklist picker) is gone, and
there is still no per-file selection UI — but the export itself no longer fires on its own.
`editor_shell.gd` holds a second `Autosaver` (`_export_saver`) purely for its `dirty`/`flush()`
bookkeeping now, not its debounce timer: `_mark_dirty()` (called by every doc/library edit,
alongside the document `Autosaver`) sets `_export_saver.dirty = true` directly and shows
`StatusBar`'s "changes not exported yet" pill, but never starts the timer, so nothing runs
automatically. The pill's `export_requested` signal and `FILE_EXPORT` (Ctrl+E, labeled "Export now")
are the only two triggers — both call `_export_saver.flush()`, whose flush action `_run_export()`
calls `AtlasExportCoordinator.run_export(store) -> bool` (no selection argument, always bakes every
asset resident in the `AssetStore`) and reflects the result on `StatusBar.set_export_status(ok)`.
Quitting the app does NOT flush a pending export (unlike the document/texture/outline savers, which
still do) — a stale atlas just waits for the next explicit export. Page size and target dir —
previously only ever editable via the dialog's own footer fields — live in `SettingsDialog`
(`SECTION_ATLAS`'s `ATLAS_PAGE_SIZE`/`ATLAS_TARGET_DIR`), the single place preferences are edited
(see `../../CLAUDE.md`).

## Standing decision

Packing is a pure shelf/row bin packer (`documents/atlas_packer.gd` `AtlasPacker` — `Item`/
`Placement`/`Result`, descending-height sort, each item's own pixel content inset by a small
padding+edge-extend gutter to guard against texture-filter bleed at region edges) across one or more
**size-capped** pages rather than one monolithic atlas (GPU max texture dimension is a real ceiling —
a naive "whole game, one drawcall" reading of "atlas" overclaims; realistically it is one drawcall
**per page/material**, still a large win over per-sprite drawcalls — and now, with `MultiMesh2D`
batching per page on the consuming side, genuinely close to that ideal). `documents/atlas_writer.gd`
`AtlasWriter` composes baked Images into page Images (pure CPU blit) and writes them as PNGs — each
page is then **cropped to its actual occupied content** via `AtlasWriter.trim_pages` (2026-07-19,
union of that page's placements' rects grown by the padding gutter) before writing, so `page_size` is
only the cap the packer used to decide when to open a new page, not the shipped pixel dimensions.
`documents/atlas_manifest.gd` `AtlasManifest` writes `atlas_manifest.json` (v4 — one entry per
exported file, no per-file variant nesting since each file is exactly one drawing now; two parallel
page lists, `sdf_pages`/`color_pages`, since every packed item now has both, at the identical `page`/
`rect`; a `page_dims` array giving each page's real post-crop width/height, since it's no longer
always `page_size`; plus top-level `shader`/`spread_cells` fields — see `PREVIEW_CRISP_EDGES.md`).
Two collision guards: an asset-name collision (two different source files resolving to the same
name) auto-suffixes and logs rather than silently overwriting; an item whose reserved footprint
cannot fit any page at all is skipped (never clipped/overflowed) and reported. `main/atlas_export_coordinator
.gd` `AtlasExportCoordinator` is the batch pipeline coordinator (same downward-calls/upward-signals
shape as `TextureWorkspace`/`OutlineStylesController`) — the **first feature to load multiple
`AssetDocument`s at once** (`AssetStore.materialize` fresh per key, discarded after use), deliberately
never touching the shell's active document — the whole run is only ever re-triggered manually now
(see "What it is" above), never on a timer. `_export_now` (Ctrl+E) flushes the document's own
`Autosaver` first (`_save()`) so the active doc's own pending edit isn't stale by the time the export
reads it; the status bar pill's `_on_export_requested` doesn't — same asymmetry as before this
change, unaffected by it. Also folds in re-exporting the Textures marker-shader registry
(`TextureExport.write`) on every run — the single "export everything the game needs" action, no
separate trigger.

## File map

Data (`documents/`):
- `AtlasPacker` — pure shelf/row bin packing (`Item`/`Placement`/`Result`), unchanged by the SDF
  switch.
- `AtlasManifest` — v4 multi-asset `atlas_manifest.json` builder/writer (one entry per file, two
  page lists + per-page `page_dims` + shader pointer, see `PREVIEW_CRISP_EDGES.md`).
- `AtlasWriter` — composes baked per-file Images into padded/edge-extended atlas page Images, crops
  each page to its occupied content (`trim_pages`), writes them as PNGs; called twice per batch now
  (SDF pass, color pass).

Feature (`features/`):
- `AssetStore.all_keys`/`materialize` — enumerates every asset and builds a fresh `AssetDocument` per
  key to export (the store itself is core, see `../../CLAUDE.md` "Single-file asset store").
- `PolygonSdf`/`FaceBoundarySampler`/`GamePreviewRenderer.sdf_bake_dims` — what actually gets baked
  per file now; see `PREVIEW_CRISP_EDGES.md` in depth, not duplicated here.

Coordinator (`main/`):
- `AtlasExportCoordinator` — owns the one export pipeline; the first coordinator to load multiple
  `AssetDocument`s at once, one per `AssetStore` key, never touching the shell's own active document.
  Held by `editor_shell.gd`, run off its debounced `_export_saver` (see "What it is" above) instead of
  a dialog selection.

## Related precedent this feature borrows from

- `PREVIEW_CRISP_EDGES.md` — the SDF/color baking technique this pipeline packs, and the full
  history of what was tried and rejected before landing on it (including the export shape itself —
  DEVLOG (15) was a rejected first attempt, (16) is this).
- `TEXTURES.md` "Texturized colors" — the marker-substitution shader idiom, still exported
  game-wide alongside the atlas (`TextureExport.write`, now folded into this same export action).
