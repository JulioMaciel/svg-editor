# Infinite canvas — freeform grid + export-time auto-sizing

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer in its Standing
decisions section, plus the core model summary in its Domain model section).

## What it is

The fixed per-doc `canvas_cells` square was retired (2026-07-18) in favor of an infinite grid +
export-time auto-sizing. The SDF/Atlas export technique (see `ATLAS_EXPORT.md`) reconstructs crisp
output at any resolution from the real vector geometry, so a pre-declared canvas size stopped being
load-bearing for ordinary sprites. `AssetDocument.tile_period: int` replaced `canvas_cells`: `0` (the
default for new docs) = freeform — `ExportBounds.compute(doc)` derives the export region from the
doc's actual geometry (every vertex plus curved-edge samples, padded by half the widest outline width
+ a flat slack margin, rounded outward to whole cells; a possibly-non-zero origin and non-square
size. An edge within `ROUND_EPS` = 1e-4 cells past a whole cell rounds onto it: float32 noise once
flipped maga56_grid's frame between 86 and 87 cells across an edit that moved no extent,
2026-09-27); `>0` = a fixed exact period in cells, for seamless-tileable assets (floor/wall textures) that
need a known, game-aligned repeat size — behaves byte-identical to the old fixed-canvas-size model
(exact `[0,tile_period]²` region, no bbox math at all).

## Standing decision

**Legacy `canvas_cells` is deliberately NOT migrated** — tried first, reversed same-day (2026-07-18)
once a real reopened asset (`tree.svgart`, an ordinary sprite, not a tile) rendered bounded at its old
incidental size instead of infinite: since almost every pre-existing file had *some* `canvas_cells`
value regardless of whether it was ever meant as an exact tile period, auto-preserving it left nearly
every old asset silently stuck bounded, defeating the point of going infinite. `from_json` now always
defaults `tile_period` to `0` unless an explicit `tile_period` key is present — every pre-existing
file (including the real seamless tile assets, `terrain.svgart`/`terrain_dirt.svgart`/`grass.svgart`)
reopens freeform; a genuine tile asset needs its period re-declared exactly once via `SettingsDialog`.
Only brand-new documents share this same freeform default, so there's exactly one migration rule, not
two. The toolbar's old "Change canvas size…" popup, `CanvasSizePopup`, and the rescaling
`CanvasResize` op are gone outright (this was the user-facing trigger for the whole change) — a doc
that wants a fixed period sets it via `SettingsDialog`'s "Tile period" row instead (current-doc-only,
same pattern as `px_per_cell`; **non-destructive**, unlike the old `CanvasResize.apply` — changing it
never rescales any geometry). Mirror mode's axis moved off `canvas_cells / 2` to a **fixed** world
x=0 at the time (see `MIRROR_MODE.md` for its later 2026-07-19 region-based rework) — no new UI
needed for this `canvas_cells` removal itself, since `TopologyOps`/`Picker`/`EditTool`/`ToolContext`
never read `canvas_cells` themselves.

## Mechanism

`CanvasView`'s grid/tiling-ghost/tile-grid-subdivision/mirror-axis-guide draws all split on
`doc.is_freeform()`: bounded stays exactly the old bounded-extent behavior; freeform draws only
across whatever world-space rect is currently visible (`_visible_world_rect()`), computed from live
pan/zoom rather than a stored extent — and `fit_to_available`/`center_pan` (the continuous
per-resize self-heal) now no-op for a freeform doc, so a window resize never yanks its pan/zoom
around; `frame_default_view` (called once per doc-adopt, not per resize) is the one-time
initial-framing counterpart — reworked 2026-07-19 to center on the doc's content bounding box
(`ExportBounds.compute(doc)`) at a nominal zoom for freeform docs, replacing the old plain
world-origin centering (an off-origin drawing used to open framed on empty space). Bounded docs need
no equivalent change: `ExportBounds` already returns their exact `[0,tile_period]²` square, identical
to what `fit_to_available`/`center_pan` already centered on. The manual "Center View" toolbar button
(`CanvasView.center_on_content`, `ToolBar.center_view_pressed`) reuses this same bbox-centering,
pan-only and zoom-untouched, so it can be pressed any time the view has drifted. Seamless-tiling
wrap-preview ghosts and the shape-drop clamp (`ShapeTypes.grid_corners`/
`TopologyOps.default_shape_corners`) are both `tile_period`-gated too — meaningless/unclamped
respectively when freeform. See `../../DEVLOG.md` 2026-07-18 for the full implementation pass.

## File map

Feature (`features/`):
- `export_bounds.gd` — `ExportBounds.compute(doc)`, the doc → export-region math (grid-cell space,
  content bbox for freeform, exact `[0,tile_period]²` for a fixed period).

Data (`documents/`):
- `asset_document.gd` — `tile_period: int`, `is_freeform()`.

UI (`ui/`):
- `canvas_view.gd` — `_visible_world_rect()`, `is_freeform()`-gated grid/tiling-ghost/mirror-guide
  draws, `fit_to_available`/`center_pan` freeform no-op, `frame_default_view`, `center_on_content`.
- `toolbar.gd` — `center_view_pressed` → `CanvasView.center_on_content`.
- `settings_dialog.gd` — "Tile period" row (current-doc-only, 0 = freeform).

## Related precedent this feature borrows from

- `ATLAS_EXPORT.md` — the SDF/Atlas export technique that made a pre-declared canvas size stop being
  load-bearing in the first place.
- `MIRROR_MODE.md` — the mirror axis's own later move off `canvas_cells` entirely, onto a
  user-drawn region.
