# TODO — forward-looking candidates

Not started until explicitly discussed and planned. See `CLAUDE.md` for standing decisions and
`DEVLOG.md` for shipped history.

## Deferred (explicitly out of scope for now)
- **Sub-cell / decimal vertex coordinates** — vertices stay integer grid cells only (curve control
  handles are already fractional — see `CLAUDE.md` "Curved edges").
- **Raster brush layers** — paint is vector fill/stroke only (no bitmap painting).
- **Open polylines** — closed filled shapes only (per the editing overhaul).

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

## Texturized colors

I want to have the ability to select some unique colors which when used on the image asset will adopt some pre-defined minimalist textures directly handled by godot shaders. We can even adopt a unique shader for all visual game assets, covering all the cases. For instance, i want to have a specific green tone color which when painted into some shapes, would have some grass texture, a brown color which would have wood-like texture, etc. Obviously, by having a color defined as texture, we would make it unable to use as flat color into the usualy painting tool as a flat color.
I think this would not actually be the challenge here, but the complex part is that i want a kind of texture-making addon builtin your app, which could handle the user on making their own textures. I am open to discuss alternatives, but i initially thought having some kind of visual node like the godot one, but refined and translated to our purpose.

## Border lines

I want to be able to set custom borders to individual Shapes, Faces, and Edges. User could define width and color for each element.

## Handmade-like lines

Notice: It may require the features "Open polylines" and "Border lines" firstly implemented.
I want to be able to offer the user to instead using strait solid lines, to have them stylized with some kind of hand drawn effects. I wonder if this may be  