# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

## Deferred (explicitly out of scope for now)
- **Curves / bezier edges** — grid-limited straight lines only.
- **Sub-cell / decimal coordinates** — integer grid cells only.
- **Raster brush layers** — paint is vector fill/stroke only (no bitmap painting).
- **Open polylines** — closed filled shapes only (per the editing overhaul).

## Editing — deferred addon features worth revisiting (from polygon_2d_plus)
- Reference-image tracing (paste a background image to trace over).
- ~~Mirror mode (symmetry axis with auto-mirrored half).~~ Done 2026-06-26 (see DEVLOG). Live
  symmetry via master/slave-half regeneration; vertical center axis only (horizontal + adjustable
  axis are future).
- ~~Seamless-tiling preview (8 ghost copies around the tile).~~ Done 2026-06-26 (see DEVLOG).
- Vertex pairing / locking.
- ~~Fill an arbitrary enclosed edge-loop (cycle detection) in Face mode.~~ Done 2026-06-26 (see DEVLOG).
- ~~Multi-edge box-select + edge-mode insert.~~ Done 2026-06-26 (see DEVLOG).

## Candidate features
- Float the right-side Layers/Color panels into islands too (match the left tool island; optionally
  draggable/collapsible). Currently the left tool island floats; the right panel stays docked.
- Settings panel (grid size, px-per-cell, export target dir, paint defaults, theme, log toggle).
- Rebindable shortcuts system (tools, save/open/export, undo/redo).
- Snapping options (snap to vertex / edge midpoint / grid; toggle).
- Copy/paste + duplicate of selections; mirror / rotate (90°) transforms.
- Multiple canvas sizes / per-asset presets mirroring stronghold data domains.
- Tile/atlas export (pack several assets into one sheet).
- Per-asset SVG import-scale presets written into stronghold's `.import` files.
- Color palette management (named swatches, recent colors).
- Export preview (rasterized thumbnail of the SVG as the game will see it).
- A custom app icon (`icon.ico`) for the built EXE.
