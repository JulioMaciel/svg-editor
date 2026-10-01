# Atlas Export — the one game asset export path, shared SDF/color atlas pages

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections). This doc covers the packing/writing *infrastructure*
(`AtlasPacker`/`AtlasWriter`/`AtlasManifest`/`AtlasExportCoordinator`) — for the
SDF baking technique itself (what actually gets packed, and why) see `.claude/docs/
PREVIEW_CRISP_EDGES.md`, which owns that side in depth. For the generated game-side
`StaticAssets`/`DynamicAssets` render classes this pipeline also now writes on every export, see
`.claude/docs/GAME_ASSET_CLASSES.md`.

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
calls `AtlasExportCoordinator.run_export(store) -> bool` (no selection argument, considers every
asset resident in the `AssetStore` — but only actually re-bakes ones whose content changed since the
last export, see "Standing decision"'s whole-asset cache paragraph below) and reflects the result on
`StatusBar.set_export_status(ok)`.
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
name) auto-suffixes and logs rather than silently overwriting (`_unique_asset_name`, which also records
the suffixed name it hands out, so an asset literally named `a_2` cannot land on the `a_2` an earlier
`a` collision took); an item whose reserved footprint cannot fit any page at all is skipped (never
clipped/overflowed) and reported. **Who keeps the plain name** is decided by
`AtlasExportCoordinator.name_claim_order`, never by store insertion order (which flips between sessions:
a loaded file is key-sorted, a new asset is appended): categorized assets before uncategorized, grid
before SVG within each, then by key. An SVG asset and its Copy-as-Grid twin share a name
(`SVG_ASSETS.md` "The hidden `_svg` suffix"), so the asset the game uses must keep it.

**Non-blocking, with a progress dialog, and the actual pixel bake runs in parallel (2026-08-16, dialog
added same day as a follow-up).** `run_export` no longer runs as one uninterrupted synchronous call —
see DEVLOG 2026-08-16 (both entries). A sequential prep phase (materialize + geometry sampling + any
GPU pattern bake) `await get_tree().process_frame`s once per asset; the actual `PolygonSdf.bake`/
`bake_color` pixel cost (pure CPU math, no Node/Viewport access once prep has resolved a job's
inputs) is dispatched one `WorkerThreadPool.add_task` PER ASSET (not a single group task) so each
asset's own completion can be detected and reported individually. Three signals span the run:
`export_progress(done, total)` (whole-batch, wired to `StatusBar.set_export_progress` — `StatusBar
.set_export_running(true/false)` swaps in a `ProgressBar` in place of the pill/passive-label pair),
`export_phase_progress(phase, done, total)` (current phase only — "prep"/"bake"/"write", each
resetting to 0), and `export_item_logged(message)` (one line per notable event, no timestamp — the
listener stamps its own). `AtlasExportProgressDialog` (`ui/`, a `PopupPanel`, opened by
`editor_shell._run_export()` right before the `run_export` await) is the primary consumer of all
three: two `ProgressBar`s (overall % + current-phase %) and a 400×300 `TextEdit` log accumulating
`log_line()`-stamped entries (elapsed seconds since the dialog's own `open()`) — this is what makes a
slow run diagnosable: which specific asset's prep/bake line took long, and how big its bake
dimensions were. `main/atlas_export_coordinator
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

**Whole-asset export cache (2026-08-16) — an asset whose content hasn't changed since the last export
skips baking entirely.** `AssetStore.content_hash(key)` fingerprints a stored asset's raw JSON entry
(`hash(JSON.stringify(...))`, no `materialize()` needed just to check "did this change" — the exact
idiom `TextureBaker`/`GradientBaker` already use for their own bake caches). `run_export` reads the
target dir's existing `atlas_manifest.json` (`AtlasManifest.read`, v5 — see "File map") at the very
start of every run as the sole persisted record of the PREVIOUS export; a hash match attempts real
pixel recovery via `AtlasWriter.load_cached_region` cropping the asset's own region straight out of
the previously-written page PNGs (`Image.load` + `Image.get_region`; color region is `sdf_rect *
COLOR_BAKE_MULTIPLIER`, no geometry recomputation at all) — success skips `materialize`/
`StrokeBoundarySampler.build`/`PolygonSdf.bake`/`bake_color` outright for that asset, logged
`"cached <name> ..."`. Deliberately **no separate cache file** — the manifest already ships into the
stronghold assets folder, so it's the one shared "last export" record both this app and the game
project can already see. Any failure (no prior manifest, hash changed, or the old page file
missing/corrupt/rect-stale) gracefully falls back to a full fresh bake for just that one asset,
tagged in the log (`[cache: new]`/`[cache: changed]`/`[cache: stale]`) — never a crash over one bad
cached entry. Whole-asset only, deliberately not sub-asset/region delta baking (a changed asset still
fully rebakes itself) — see DEVLOG 2026-08-16 "Atlas Export: whole-asset caching..." for the full
design writeup and the two real structural bugs (an `items`/`jobs` index-alignment hazard, and a
wrong `jobs.is_empty()` early-return that would have skipped packing/writing entirely on a fully
cached re-export) this change surfaced and fixed along the way.

**`ExportBounds` is now visibility-aware for hidden LAYERS/sub-layers (2026-08-16, same DEVLOG
entry)** — `ExportBounds.compute`'s bbox and stroke-width padding scan both used to consider every
vertex/edge in the whole document regardless of layer visibility, wastefully inflating the bake
canvas with hidden-layer geometry that `StrokeBoundarySampler.build` already correctly excludes from
what actually gets drawn. Fixed via a new `_visible_edge_ids` helper mirroring that same sampler's own
walk -- and now also skips a per-shape-hidden face/chain (2026-08-17, see `../../CLAUDE.md`
"Per-shape hide" -- reverses that entry's own prior "deliberately unaffected, still bakes" note,
after a real bug report that a hidden shape rendered visible in-game), matching what's now excluded
from the bake itself for both hidden layers/sub-layers AND hidden shapes.

**Export correctness pass (2026-09-26, manifest v12).** See `PREVIEW_CRISP_EDGES.md` "Whole-bake
review" for the bake half; the export half:
- **`page_size` caps the SHIPPED page.** Packing runs in the packing space and both page sets scale it
  up by 4, so packing against `page_size` itself shipped pages 4x over it (16384 square at the 4096
  default). `AtlasExportCoordinator.packing_cap` packs against `page_size / 4`, never below one
  256-texel sprite plus gutter. The manifest's `page_size` records that cap.
- **Each asset's frame in cells** (`size_cells`, `origin_cells`) is in the manifest: a rect's texels per
  cell differ between assets (8 up to a 32-cell frame, fewer past it), so the game could not place two
  assets at one scale from rects alone. The generated demo places by it (`AssetClassWriter
  ._display_size`, 8 px a cell -- unchanged for every asset up to a 32-cell frame).
- **The cache verifies its pages.** The manifest records each page's MD5 (`sdf_page_md5`/
  `color_page_md5`); a cached region is only cropped from a page that still hashes to it -- a page
  rewritten without its manifest used to hand back a region of a different layout. The cache key also
  covers every texture recipe an asset links (`_cache_hash`, via `AssetStore.pattern_recipe_ids`): a
  recipe edit used to leave the stale pattern cached.
- **A cache hit is named as a fresh bake is** (`AssetStore.name_of`, claimed in the same
  `name_claim_order`), not by the old manifest's name, so a collision suffix does not outlive the
  collision.
- **A creature or terrain family packs as one block** (`AtlasPacker` `Item.group`, from
  `AssetClassNaming.page_group`): its renderer binds one page, so a member packed elsewhere was dropped
  from the game -- far likelier once pages were capped. A family too big for one page falls back to
  member-by-member packing.
- **One job per asset.** Colour variants share one SDF (`AtlasBake.bake` returns one SDF and a colour
  image per variant) instead of baking the same field N times.
- **Write failures and leftovers.** `write_pages` reports `save_png` errors (and fails the run);
  `remove_stale_pages` deletes a page (and its `.import`) past the current count; a failed wind-shader
  write is logged; an SVG node that needs a raster fallback is warned about (the atlas has none).

## File map

Data (`documents/`):
- `AtlasPacker` — pure shelf/row bin packing (`Item`/`Placement`/`Result`), unchanged by the SDF
  switch.
- `AtlasManifest` — v5 multi-asset `atlas_manifest.json` builder/writer (one entry per file, two
  page lists + per-page `page_dims` + shader pointer, see `PREVIEW_CRISP_EDGES.md`; v5 added
  per-asset `content_hash` + top-level `exported_at`, and the reverse-direction `parse`/`read`
  — pure JSON-dict-to-typed-shape + a thin disk-IO wrapper — backing the whole-asset export cache).
- `AtlasWriter` — composes baked per-file Images into padded/edge-extended atlas page Images, crops
  each page to its occupied content (`trim_pages`), writes them as PNGs; called twice per batch now
  (SDF pass, color pass). `load_cached_region` (2026-08-16) crops a region straight out of an
  already-written page PNG instead, for a cache-hit asset — never throws, `{"ok": false}` on any
  failure.

Feature (`features/`):
- `AssetStore.all_keys`/`materialize` — enumerates every asset and builds a fresh `AssetDocument` per
  key to export (the store itself is core, see `../../CLAUDE.md` "Single-file asset store").
  `content_hash(key)` (2026-08-16) fingerprints a stored asset's raw JSON entry directly, no
  `materialize()` needed — backs the whole-asset export cache.
- `StrokeBoundarySampler`/`PolygonSdf`/`GamePreviewRenderer.sdf_bake_dims` — what actually gets baked
  per file now; see `PREVIEW_CRISP_EDGES.md` in depth, not duplicated here.
- `ExportBounds` — the bake canvas region; visibility-aware for hidden layers/sub-layers since
  2026-08-16 (see "Standing decision" above), deliberately not for per-shape hidden state.

Coordinator (`main/`):
- `AtlasExportCoordinator` — owns the one export pipeline; the first coordinator to load multiple
  `AssetDocument`s at once, one per `AssetStore` key, never touching the shell's own active document.
  Held by `editor_shell.gd`, run off its debounced `_export_saver` (see "What it is" above) instead of
  a dialog selection. Emits `export_progress`/`export_phase_progress`/`export_item_logged` (see
  "Standing decision" above) — no selection dialog, but a progress dialog now (below).

UI (`ui/`):
- `AtlasExportProgressDialog` — the visible progress window opened by `editor_shell._run_export()`
  around every `run_export` call (2026-08-16 follow-up); overall + current-phase `ProgressBar`s and a
  400×300 timestamped log `TextEdit`. Pure view, no AssetStore/coordinator access of its own.

## Related precedent this feature borrows from

- `PREVIEW_CRISP_EDGES.md` — the SDF/color baking technique this pipeline packs, and the full
  history of what was tried and rejected before landing on it (including the export shape itself —
  DEVLOG (15) was a rejected first attempt, (16) is this).
- `TEXTURES.md` "Texturized colors" — the marker-substitution shader idiom, still exported
  game-wide alongside the atlas (`TextureExport.write`, now folded into this same export action).
