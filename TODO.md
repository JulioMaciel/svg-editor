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

## Texturized colors — IN PROGRESS (phases 1-2 done, see DEVLOG 2026-06-27 x2)

Special "marker" colors paint as a procedural texture (grass, wood, …) in the *stronghold* game via
one shared shader; a built-in node-graph panel lets the user design recipes. Plan:
`C:\Users\User\.claude\plans\plan-the-texturized-colors-synchronous-origami.md`.

- **Phase 1 (done):** pure model + GLSL codegen + export contract — `TextureNodeTypes`,
  `TextureGraph`, `TextureRecipe`, `TextureLibrary`, `ShaderCodegen`, `TextureExport`,
  `TextureLibraryIO`. No UI yet.
- **Phase 2 (done):** `TextureBaker` (SubViewport bakes a recipe to a tiling `ImageTexture`),
  `CanvasView` live textured-face preview, a minimal select-to-paint `TexturePanel`, shell wiring +
  export step. Every new recipe still gets the same placeholder checker graph (no authoring UI yet).
- **Phase 3 (next):** the node-graph editor dialog (`GraphEdit`-based) — create/edit/delete recipes,
  param widgets per node, live preview, marker-color assignment. Replaces `TexturePanel`'s/shell's
  placeholder-checker-graph stopgap.
- **Phase 4 / follow-ups:** flat-vs-marker-color collision warning in the plain `ColorPanel`;
  perlin/voronoi noise node types (v1 ships a simpler tiling-safe value-noise only); optional export
  step that patches the `.svg`'s `.import` to lossless + nearest filter (thorvg AA / VRAM
  compression can shift a marker color past the shader's matching epsilon); edge-stroke textures
  (ties into "Border lines" below).

## Border lines

I want to be able to set custom borders to individual Shapes, Faces, and Edges. User could define width and color for each element.

## Handmade-like lines

Notice: It may require the features "Open polylines" and "Border lines" firstly implemented.
I want to be able to offer the user to instead using strait solid lines, to have them stylized with some kind of hand drawn effects. I wonder if this may be a similar case to the "Texturized colors" on how enable user customize the visual effect and use same shader strategy, or we could think into a simpler alternative.
