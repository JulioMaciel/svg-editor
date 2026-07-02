# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

## Deferred (explicitly out of scope for now)
- **Sub-cell / decimal vertex coordinates** — vertices stay integer grid cells only (curve control
  handles are already fractional — see `CLAUDE.md` "Curved edges").
- **Raster brush layers** — paint is vector fill/stroke only (no bitmap painting).
- **Edge-stroke gradients** — gradient painting (v1) is faces-only; a gradient stroke along a
  (possibly curved) edge path needs its own geometry-mapping and export work, deferred.
- **"Current gradient" paint template persistence** — unlike the flat paint color, `ctx.gradient`
  (the template new gradient-brush strokes start from) isn't `Settings`-persisted across restarts;
  re-seeds to a fixed default each launch. Needs a small `ConfigFile` schema for an N-stop list.
- **Docked Figma-style gradient panel** (kind dropdown + inline gradient bar with draggable stops +
  stop rows with hex/alpha fields, kept in sync with the on-canvas handles) — considered when asked
  to mimic Figma's own gradient UI; chose canvas-only handle polish instead to keep the "everything
  on-canvas, no popup" direction from the same session. Revisit if on-canvas editing alone proves
  insufficient for precise numeric stop entry.

## Editing — deferred addon features worth revisiting (from polygon_2d_plus)
- Vertex pairing / locking.

## Candidate features
- Float the right-side Layers/Color panels into islands too (match the left tool island; optionally
  draggable/collapsible). Currently the left tool island floats; the right panel stays docked.
- Theme/palette customization (ThemeProvider's hardcoded COLOR_* constants) — exposing it in
  Settings needs all ~24 colors routed through Settings first; bigger refactor, deferred.
- Snapping options (snap to vertex / edge midpoint / grid; toggle).
- Copy/paste + duplicate of selections; mirror / rotate (90°) transforms.
- Multiple canvas sizes / per-asset presets mirroring stronghold data domains.
- Tile/atlas export (pack several assets into one sheet).
- Per-asset SVG import-scale presets written into stronghold's `.import` files.
- Color palette management (named swatches, recent colors).
- Export preview (rasterized thumbnail of the SVG as the game will see it).
