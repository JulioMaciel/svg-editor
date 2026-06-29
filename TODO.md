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

## Texturized colors — feature-complete (phases 1-3 done, see DEVLOG 2026-06-27 x3)

Special "marker" colors paint as a procedural texture (grass, wood, …) in the *stronghold* game via
one shared shader, designed in a built-in node-graph editor (`TextureEditorDialog`). Plan:
`C:\Users\User\.claude\plans\plan-the-texturized-colors-synchronous-origami.md`.

- **Phase 1 (done):** pure model + GLSL codegen + export contract — `TextureNodeTypes`,
  `TextureGraph`, `TextureRecipe`, `TextureLibrary`, `ShaderCodegen`, `TextureExport`,
  `TextureLibraryIO`.
- **Phase 2 (done):** `TextureBaker` (SubViewport bakes a recipe to a tiling `ImageTexture`),
  `CanvasView` live textured-face preview, shell wiring + export step.
- **Phase 3 (done):** `TextureEditorDialog` (`GraphEdit`-based node editor) + `TextureNodeUI` — the
  full create/edit/delete-recipe flow with live preview and marker-color collision checking.
  `TexturePanel` is now just the select-to-paint list + entry points into the editor.

### Follow-ups (polish-tier, not blocking)
- ~~Flat-vs-marker-color collision warning in the plain `ColorPanel`~~ — done, see DEVLOG 2026-06-29.
- ~~Perlin/voronoi noise node types~~ — done, see DEVLOG 2026-06-29.
- ~~Node-graph layout persistence across edits~~ — done, see DEVLOG 2026-06-29.
- Optional export step patching the exported `.svg`'s `.import` to lossless + nearest filter (thorvg
  anti-aliasing / VRAM compression can in theory shift a marker color past the shader's epsilon).
- Edge-stroke textures (ties into "Border lines" below) — today only face fills can be textured.

## Border lines — done, see DEVLOG 2026-06-29

Named, reusable border styles (color + width) assignable to Edges, Faces, and Shapes via a Borders
dock + the GG popup. See `CLAUDE.md` "Border styles".

## Handmade-like lines — done, see DEVLOG 2026-06-29

Turned out not to need "Open polylines" or the Texturized-colors shader strategy — it's a geometric
problem (perturb the stroke path), not a pixel one. `BorderStyle` gained roughness/bowing/passes;
`SketchStroke` (pure) perturbs the same base points CanvasView and SvgExporter already used, so the
wobble previews on-canvas and survives the SVG → thorvg → game-texture pipeline as plain geometry.
