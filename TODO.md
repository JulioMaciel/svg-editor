# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

## Deferred from phase 1 (explicitly out of scope for now)
- **Curves / bezier edges** — phase 1 is grid-limited straight lines only.
- **Sub-cell / decimal coordinates** — phase 1 is integer grid cells only.
- **Raster brush layers** — phase 1 paint is vector fill/stroke only (no bitmap painting).

## Candidate features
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
