# Shader Tiles — runtime-shader-rendered chunks

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only when
working on this feature; `../../CLAUDE.md` itself keeps just a one-line pointer, in its Architecture map
and Standing decisions sections). Everything about this feature's design, scope, and status lives
here — treat this as the durable memory for Shader Tiles specifically.

**Status: shipped** (2026-07-17) — data model, shader, offscreen bake, authoring UI, export, and
per-chunk undo/redo are all built and green. See "Build history" at the bottom for the exact commits/
DEVLOG entries. Deferred/not-built items are listed explicitly near the bottom — don't assume
anything not marked shipped works.

---

## What it is (one paragraph)

Every other shader in this app (`ShaderCodegen.library_shader`, the Texturized-colors marker-match
shader) only ever *recolors* pixels that are already fully shaped by SVG rasterization. Shader Tiles
is a different render family: the shader itself *generates the shape* (square/rect/circle, blended
across cell boundaries metaball-style) from a small authored control-data grid, so a game tile
(rubble, foliage, rocks...) can deform in size/rotation/shape and blend seamlessly — purely at render
time, from a tiny authored texture. It's authored here as its own thing (not a `DocumentCanvas`
variant — the shared-vertex planar-graph model doesn't fit a raster control-grid), exported as a
control texture + shared `.gdshader`, and the *game* applies the shader per tile placement.

## Scope, settled by user Q&A before building

Four fork points were resolved with the user before any code was written (see "Build history" for
the original plan doc reference):

1. **Repeating tileable chunk**, not a whole-map canvas — the game's TileMap repeats it across the
   world. Keeps this app's "isolated piece, game assembles the world" split intact (same relationship
   `TextureRecipe.tiling` already has to the game's tilemap, just for a shape-generating shader
   instead of a color-only one).
2. **Cross-cell blob/overlap** (metaball-style — a shape can bleed into neighboring cells), not
   clipped to its own cell.
3. **Per-pixel params encoded in the control texture's own color channels** (not baked shader
   constants) — one shared shader, unlimited authored variety per chunk.
4. **Runtime-mutable** — the game rewrites cells live (damage/growth/erosion). This app's job stops
   at authoring the *initial* content + the shared shader + documenting the exact encoding so the
   game's own write code stays byte-compatible — mirrors how Textures/Border styles are game-wide
   libraries the game consumes independently; this app never runs the game.

## Why this is fine perf-wise

Cross-cell blob rendering is a standard metaball/signed-distance-field shader: 9 texture fetches + 9
cheap SDF evals per pixel (fixed 3x3 neighborhood) — same cost class as a small blur or an SDF-font
glyph shader, trivial for any target GPU. The shader has zero per-instance uniforms (same as
`library_shader`), so many placed chunk instances sharing one unmutated control texture still batch
into a single Godot 2D drawcall. The one real content-side constraint: a shape's radius must stay
within `ShaderTileCell.MAX_RADIUS_CELLS` (1.5) so the fixed 3x3 neighborhood is always sufficient — an
authoring guardrail, not an engine limit, same spirit as `TextureLibrary.MIN_MARKER_DISTANCE`'s
margin-over-`EPSILON` check.

## Encoding (the byte contract with the game)

Two RGBA8 texels per cell (`ShaderTileCell.encode_shape_texel`/`encode_color_texel`):

| Texel | Channel | Meaning |
|---|---|---|
| shape | `r` | `shape_id / 255` (0=none, 1=square, 2=rect, 3=circle) |
| shape | `g` | `size_x`, 0..1 (`radius_x = size_x * MAX_RADIUS_CELLS`, in grid cells) |
| shape | `b` | `size_y`, 0..1 (`radius_y = size_y * MAX_RADIUS_CELLS`) |
| shape | `a` | `rotation`, 0..1 turns |
| color | `r,g,b` | flat color RGB, used when `a < 0.5` |
| color | `a` | mode flag: `< 0.5` flat color in r/g/b; `>= 1.0` recipe mode, recipe id = `round(r * 255)` |

Disambiguating flat-vs-recipe via the color texel's own alpha is the same "a plain color field is
overloaded as a marker" idiom `ShaderCodegen`'s marker-match already uses, just carrying an explicit
index instead of a fuzzy color match this time. Every channel is quantized to the nearest 1/255 step
on encode so a pure-GDScript round-trip test behaves exactly like round-tripping through a real
exported PNG (see `shader_tile_cell_test.gd`). This exact table is also written machine-readably into
every export's `shader_tile_registry.json` under its `"encoding"` key (`ShaderTileExport._registry_json`) —
that's the copy the game's own runtime-mutation code should treat as authoritative, this table is
just the human-readable mirror.

## Rendering — metaball/SDF shader, not a per-texel lookup

`ShaderTileCodegen.tile_shader` (GLSL) and `ShaderTileSdf` (its GDScript reference, validated first
so a shader bug is distinguishable from a math bug) both sample a fixed 3x3 neighborhood of the
control texture per fragment, evaluate each neighbor's square/rect/circle SDF in its own rotated
cell-local space, and combine via a polynomial `smooth_union` (blended surface = "is this pixel
inside any shape") while separately tracking the *hard*-nearest neighbor for which cell's color wins
— kept apart so the blob boundary can blend softly while the fill still reads as one shape's
flat/recipe color, never an average of two. Integer cell-index wraparound (`% dims`, mirrored in
`ShaderTileGrid.wrapped_cell` for the GDScript side) makes a chunk tile seamlessly at its own edges.

`ShaderTileCodegen` reuses `ShaderCodegen.recipe_function` unchanged for a cell linked to a texture
recipe, rather than duplicating graph→GLSL emission — the shared shader emits every library recipe's
function unconditionally (same "emit everything, dispatch by id/color match" convention as
`library_shader`) plus an `if (recipe_idx == N)` dispatch chain keyed off the color texel's decoded
index.

`ShaderTileBaker` mirrors `TextureBaker`'s offscreen-SubViewport/cached-by-content-hash idiom for the
editor's live authoring preview, but splits the two things that actually change independently: the
compiled `Shader` only depends on the `TextureLibrary` (rebuilt in `_ensure_shader` only when its
hash changes), while a grid edit just swaps the `shape_tex`/`color_tex` uniforms on the existing
material — no shader recompile per keystroke.

## Undo/redo — the one place this deliberately breaks from Textures/Border-styles precedent

Every other game-wide library here (Textures, Border styles) has **no** undo — editing a
recipe/style is library-level, rare, and deliberate (see `../../CLAUDE.md` "Border styles"). That reasoning
doesn't transfer to Shader Tiles: painting a grid is direct-manipulation click-work, the same category
`EditTool`'s vertex drags are already in, where misclicks are routine and undo is expected (added
because the user asked for it right after trying the feature).

`ShaderTileWorkspace` owns a plain `History` (whole-grid JSON snapshots — a chunk's grid is a handful of
cells, so a diff/patch stack wasn't worth building), scoped to whichever chunk is currently open and
cleared on switching to a different one (`edit_asset` clears when `id != _editing_id`) so undo can't
jump across chunks — mirrors how the Draw workspace's own `_history` is document-scoped, not global.
`ShaderTileGridView` stays a pure tool with zero `History`/`Settings` coupling — it emits
`about_to_change(asset_id)` synchronously right before `_on_cell_clicked`/`_on_cell_right_clicked`
mutate the grid (mirrors `ToolContext.begin_change()`'s "push before mutating" contract without the
direct dependency); `ShaderTileWorkspace._on_view_about_to_change` is the one listener that actually
snapshots `asset.grid.to_json()` at that instant, guaranteed pre-mutation since GDScript signal
dispatch is synchronous. `EditorShell._undo()`/`_redo()` (the existing Ctrl+Z/Ctrl+Y dispatch) branch
on `_shader_tile_view.visible` — one physical shortcut routes to whichever workspace's own history is
active.

**GDScript gotcha hit while testing this**: a lambda closure captures a local variable *by value*,
not by reference — assigning to it from inside the lambda does not propagate back to the enclosing
scope (unlike Python/JS closures). To observe a signal's payload from a test, capture into an `Array`
and `.append()` (a reference type) instead of reassigning a plain typed local.

## v1 scope — deliberately minimal-viable

Same stance as `VariantsPanel`/`AtlasExportDialog`. **Shipped**:

- Fixed chunk dimensions at creation (default 8x8).
- Fixed square/rect/circle SDF primitives.
- Flat-color or linked-texture-recipe fill per cell.
- Per-chunk undo/redo.
- Live shader-rendered authoring preview.
- Export: shared shader + per-chunk control-texture PNG pair + registry JSON.

**Deferred, not built** (candidates for `../../TODO.md`, not rejected):

- **In-app chunk resize.** No UI to change a chunk's width/height after creation.
- **Node-graph-authored shapes.** Combining Shader Tiles with `TextureNodeTypes`' node graph (so a *shape*,
  not just a fill, could be node-authored) would need a new `sampler2D` `PortType` + a
  uniform-declaration mechanism neither `NodeTypeDef` nor its `glsl: Callable` has today.
- **Brush persistence.** The paint brush's shape/size/rotation/color/fill state isn't
  `Settings`-persisted across restarts (mirrors Gradient's own "kind not persisted" deferral).
- **Bulk/multi-cell paint tools** (rect-fill, flood-fill) — v1 is click-one-cell-at-a-time only.

## How to use (in-editor workflow)

1. Top ribbon: click the **Shader** tab (next to Draw/Textures).
2. Right dock (collapsible `DockSection`, like Layers/Borders/Textures): **+ New Chunk** → creates
   an 8×8 grid, opens it for editing.
3. Left tool column (mirrors Draw's `ToolBar` sitting left of the canvas): **Shape** as icon toggle
   buttons (None/Square/Rect/Circle), **Size X/Y**, **Rotation**, **Color**, **Fill** (Flat color, or
   a linked texture recipe — recipes are authored in the Textures workspace first, then picked here).
4. **Left-click** a cell → paints the current brush there. **Right-click** → erases (sets to None).
   Hovering highlights the cell under the cursor.
5. The canvas shows the real shader-rendered blended preview (brief async re-bake after each stroke —
   `ShaderTileBaker` renders through an offscreen SubViewport, same one-GPU-frame latency `TextureBaker`
   already has). Status bar shows the open chunk's name/grid size and hovered cell.
6. **Ctrl+Z / Ctrl+Y** — undo/redo, scoped to the currently open chunk.
7. Autosaves (`shader_tile_library.json`, debounced — same `Autosaver` pattern as Textures/Borders).
8. Rename/delete a chunk: hover its dock row (✎/✕ appear), double-click the name to rename inline.
9. Normal **Export SVG →** (file bar) also writes `shader_tiles/shader_tile.gdshader` + one shape/color PNG
   pair per chunk + `shader_tiles/shader_tile_registry.json`, alongside the existing `textures/` export —
   see `EditorShell._export_shader_tiles()`, hooked in right after `_export_textures()`.

## File map

Data (`documents/`):
- `shader_tile_cell.gd` (`ShaderTileCell`) — one cell: shape/size_x/size_y/rotation/color-or-recipe-id +
  `encode_shape_texel`/`encode_color_texel`/`decode` (see Encoding above).
- `shader_tile_grid.gd` (`ShaderTileGrid`) — a chunk's cell storage; `wrapped_cell` (seamless-tiling neighbor
  lookup); `to_shape_image`/`to_color_image` (bakes the two control-texture Images).
- `shader_tile_asset.gd` / `shader_tile_library.gd` / `shader_tile_library_io.gd` (`ShaderTileAsset`/`ShaderTileLibrary`/
  `ShaderTileLibraryIO`) — id/name/grid; game-wide id-keyed collection + its own `shader_tile_library.json`;
  a straight `BorderStyleLibrary`/`BorderStyleLibraryIO` mirror.
- `shader_tile_codegen.gd` (`ShaderTileCodegen`) — pure GLSL generator for the shared runtime
  shader (see Rendering above).
- `shader_tile_export.gd` (`ShaderTileExport`) — game-facing `shader_tile.gdshader` + per-chunk control-texture PNG
  pair + `shader_tile_registry.json`, mirrors `TextureExport`.

Feature/algorithm (`features/`):
- `shader_tile_sdf.gd` (`ShaderTileSdf`) — pure square/rect/circle SDF + polynomial `smooth_union`, the
  GDScript reference `ShaderTileCodegen` ports to GLSL line-for-line.
- `shader_tile_baker.gd` (`ShaderTileBaker`) — offscreen SubViewport live-preview bake, cached by content hash
  (see Rendering above for the shader/texture-uniform split).

UI (`ui/`):
- `shader_tile_panel.gd` (`ShaderTilePanel`) — docked chunk list, mirrors `TexturePanel`'s list-mode row
  (baked-thumbnail + name + hover edit/delete + inline rename), trimmed to one mode (no
  columns/grid-size display settings). `embedded` flag (mirrors `TexturePanel`'s) skips its own
  header when hosted in a `DockSection`, which is how the shell always hosts it now.
- `shader_tile_grid_view.gd` (`ShaderTileGridView`) — left-docked brush tool column (visually mirrors
  `ToolBar`) + click-to-paint canvas; pure UI, mutates the live `ShaderTileAsset.grid` in place (no
  clone/Save step, same contract as `TextureGraphEditor`); emits `about_to_change`/`changed` (see
  Undo/redo above) plus `cell_hovered`/`hover_cleared` for the status-bar hover readout.

Coordinator (`main/`):
- `shader_tile_workspace.gd` (`ShaderTileWorkspace`) — owns the library + baker + `Autosaver` + `History` +
  wiring of the dock/paint-view; borrows the shell's `TextureWorkspace.library` by reference (same
  pattern `BorderStylesController.setup()` uses) purely so a cell can link a recipe.
- `editor_shell.gd` — third ribbon workspace (`View.SHADER_TILE`, `_set_view`/`_build_shader_tile_view`),
  `_export_shader_tiles()` hooked into `_on_export_path`, `_undo()`/`_redo()` branch on
  `_shader_tile_view.visible`.

Settings (`core/settings_keys.gd`): `SECTION_SHADER_TILE`, `SHADER_TILE_LIBRARY_PATH` (default
`stronghold/assets/textures/shader_tile_library.json`).

Tests (`tests/unit/`): `shader_tile_cell_test.gd`, `shader_tile_grid_test.gd`, `shader_tile_sdf_test.gd`,
`shader_tile_asset_test.gd`, `shader_tile_library_test.gd`, `shader_tile_library_io_test.gd`,
`shader_tile_codegen_test.gd`, `shader_tile_baker_test.gd`, `shader_tile_export_test.gd`,
`shader_tile_grid_view_test.gd`, `shader_tile_workspace_test.gd`.

## Related precedent this feature borrows from (read there for the "why" behind the pattern)

- `../../CLAUDE.md` "Texturized colors" — the marker-color-match shader idiom `ShaderTileCodegen` reuses
  (`ShaderCodegen.recipe_function`) and the offscreen-SubViewport bake idiom `ShaderTileBaker` mirrors.
- `../../CLAUDE.md` "Border styles" — the game-wide-library + id-link + resolved-cache convention
  `ShaderTileLibrary`/recipe-linking follows; also the "library edit, no undo" precedent Shader Tiles' own
  undo/redo deliberately departs from (see Undo/redo above).
- `../../CLAUDE.md` "Atlas Export" — the orthogonal-problems framing (procedural substitution vs. drawcall
  batching) that motivated *not* reusing Atlas Export's baking approach here; Shader Tiles solves batching
  a different way (one small shared control texture + shader, not a baked pixel atlas).

## Build history

- `../../DEVLOG.md` **2026-07-17** — "Shader Tiles: runtime-shader-rendered chunks (new asset class, end
  to end)": full build, stages 1-4 (data+math → shader+bake → library+UI → export). Gate: full suite
  894/894.
- `../../DEVLOG.md` **2026-07-17 (2)** — "Shader Tiles: per-chunk undo/redo": added after this doc's
  feature shipped, same day, on direct user request. Gate: full suite 902/902.
- `../../DEVLOG.md` **2026-07-17 (3)** — "Shader Tiles: workspace chrome matched to Draw": UI-only
  pass reworking the panel/tool-column/canvas/status-bar chrome to match Draw's conventions, no
  data-model change. Gate: full suite 902/902.
