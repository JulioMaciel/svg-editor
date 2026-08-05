# Texturized colors — procedural node-graph marker-color shader

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections).

## What it is

A "texture color" is just a face's normal `fill: Color` registered as a game-wide marker; the
game runs one shared shader that pattern-matches every sampled pixel's color against the
registered markers and substitutes that recipe's procedural color — **not** an SVG attribute or
metadata (the exported `.svg` is rasterized by Godot's thorvg importer into a `CompressedTexture2D`
before the game ever sees it, so nothing but pixels survives that step). Recipes are authored as a
node graph (`TextureGraph`/`TextureNodeTypes`), compiled to GLSL by `ShaderCodegen`, and baked live
in-editor via an offscreen SubViewport so the canvas preview matches the game's own render exactly.

**A `TextureRecipe`'s node graph can now be resolved two ways, not just one** — this doc covers the
original implicit marker-color match below; `.claude/docs/HAND_PAINTED_TEXTURES.md` covers the
newer explicit per-face id-link + tint (`FaceData.pattern_recipe`), which reuses this feature's
whole authoring engine (`TextureGraph`/`TextureNodeTypes`/`ShaderCodegen`/`TextureLibrary`/
`TexturePanel`/`TextureGraphEditor`) but bakes into the exported atlas instead of a runtime shader.
A single recipe can be used either way at once.

## Standing decision

**Texturized colors = marker colors, matched by a shared game shader — not SVG metadata.** The
exported `.svg` is rasterized by Godot's thorvg importer into a `CompressedTexture2D`; no SVG
attribute/metadata survives that step, only pixels. So a "texture color" is just a face's normal
`fill: Color` registered as a `TextureLibrary` marker — **zero** change to `FaceData`/`EdgeData`/
`AssetDocument`/`SvgExporter`, no `FORMAT_VERSION` bump. The game runs one shared `canvas_item`
shader (`ShaderCodegen.library_shader`, exported by `TextureExport` alongside `.svg`s) that
matches each sampled pixel against every registered marker color within `EPSILON` and substitutes
that recipe's procedural color. In-editor, `CanvasView` renders the same pattern on a painted face
via `TextureBaker` (offscreen SubViewport running `ShaderCodegen.preview_shader` — the standalone,
non-marker-matching form of the same per-recipe function), so editor and game render identically.
`TextureLibrary.MIN_MARKER_DISTANCE` keeps marker colors far enough apart that they can't collide
under that epsilon. Texture-graph recipes are authored via a node graph
(`TextureGraph`/`TextureNodeTypes`, GLSL emitted by `ShaderCodegen`) — built-in node types only;
perlin/voronoi noise are deferred (see `../../TODO.md`), the v1 `value_noise` type is a simpler
tiling-safe hash. Authored in the **Textures workspace** — a top-ribbon `[Draw][Textures]`
toggle (`EditorShell._set_view`) swaps the central+docked area between the normal SVG drawing
view and a full-area `TextureGraphEditor` (`GraphEdit`-based: a node-type palette, one
`TextureNodeUI` `GraphNode` per graph node, `connection_request`/`disconnection_request`/
`delete_nodes_request` drive `TextureGraph` edits) + its own `TexturePanel` recipe-list dock.
Selecting/creating a recipe in either dock (`EditorShell._edit_texture`/`_new_texture`) loads it
by reference — the editor mutates the *live* `TextureLibrary` entry directly, no clone, no Save/
Cancel: every change emits `TextureGraphEditor.changed(recipe_id)`, which re-bakes, refreshes
both docks, repaints the canvas, and debounce-autosaves the library (`EditorShell
._mark_texture_dirty`/`_flush_texture_autosave` — mirrors the document's own autosave). A
colliding marker color reverts the picker and warns rather than blocking a save. The library is
**game-wide**, not per-document (`TextureLibraryIO`'s own `texture_library.json`,
Settings-configured path). Feature-complete end to end — see `../../DEVLOG.md` 2026-06-27 (phases 1-3)
and 2026-06-27 (ribbon workspace switch) and `../../TODO.md` for the remaining polish-tier follow-ups
(flat/marker collision warning, perlin/voronoi nodes, node-layout persistence).

## File map

Data (`documents/`):
- `TextureNodeTypes` — pure node-type registry: ports/params/GLSL `Callable` per type.
- `TextureGraph` — nodes + named-port wiring, topo sort.
- `TextureRecipe` — id/name/marker_color/tiling/graph.
- `TextureLibrary` — recipe collection, `recipe_for_color` marker lookup, marker-uniqueness
  (`MIN_MARKER_DISTANCE`).
- `ShaderCodegen` — pure graph/library → GLSL (`library_shader` for the game, `preview_shader` for
  the editor bake).
- `TextureLibraryIO` — editor's own `texture_library.json`.
- `TextureExport` — game-facing `textures.gdshader` + `texture_registry.json`.

Feature (`features/`):
- `TextureBaker` — bakes a `TextureRecipe` to a tiling `ImageTexture` via an offscreen SubViewport
  running `ShaderCodegen.preview_shader`; async, cached by graph-content hash; not unit-tested for
  real pixel output — see `CanvasView`'s own note.

UI (`ui/`):
- `TexturePanel` — recipe list reused in both the Draw and Textures workspaces; rows show the
  recipe's real baked pattern (2×2-tiled thumbnail via `set_baker`/`TextureBaker`, falls back to
  flat marker color until the first bake lands); header has 2 independent `OptionButton` dropdowns
  — Columns (1–6, `1` = a `VBoxContainer` list: thumbnail + name + ✎/✕, double-click name to
  rename inline) and Size (Small/Medium/Large/XLarge thumbnail px) — `set_display_settings`/
  `display_settings_changed`; columns ≥ 2 swaps to a `GridContainer` of that many columns with
  thumbnail-only tiles (name on hover tooltip, right-click `PopupMenu` for Edit/Delete);
  both settings are shared + `Settings`-persisted across both dock instances
  (`SettingsKeys.TEXTURE_PANEL_COLUMNS`/`TEXTURE_PANEL_SIZE`, synced in
  `TextureWorkspace._on_display_settings_changed`); plus a "New texture…" button. In the Draw
  workspace it gets its own dock column, wrapped in a collapsible `DockSection`
  (`embedded = true` — the section provides the divider+title, the panel keeps only its dropdown
  row) and a row click selects the paint-with recipe; in the Textures workspace's dock a row
  click/✎ loads it into `TextureGraphEditor`.
- `TextureGraphEditor` — embedded node-graph editor, `GraphEdit`-based: a node-type palette adds
  nodes, `TextureNodeUI` builds each `GraphNode` (row 0 = output, then one row per input port,
  then per-param widget rows with no port), `connection_request`/`disconnection_request`/
  `delete_nodes_request` drive `TextureGraph` edits directly on the *live* `TextureRecipe` object
  stored in the shell's `TextureLibrary` — no clone, no Save/Cancel; every mutation emits
  `changed(recipe_id)` for the shell to re-bake/refresh/debounce-autosave.
- `CanvasView.set_texture_resolver` wires a `TextureLibrary`+`TextureBaker` so a face whose fill
  matches a marker color draws the recipe's baked pattern instead of a flat fill (faces only —
  edges never resolve texture markers, see `OUTLINE_STYLES.md`).
- `ToolBar`'s paint-color swatch shows a warning-colored outline + tooltip (`set_color_warning`)
  when the current color collides with a registered texture marker.

Coordinator (`main/`):
- `TextureWorkspace` (`main/`) — texture library + baker + its `Autosaver` + the recipe open in
  the graph editor + wiring/sync of both `TexturePanel` docks; signals `repaint_needed`/
  `open_requested`/`paint_color_selected`. Held by `editor_shell.gd` (downward calls, upward
  signals, same pattern as `OutlineStylesController`).

## Related precedent this feature is the precedent for

- `OUTLINE_STYLES.md` "Outline styles" — modeled directly on this feature's game-wide library +
  dock + live-link convention.
- `ATLAS_EXPORT.md` — bakes into an SDF/color control-texture atlas now, not flat marker-recipe
  pixels (the old `CanvasBaker`, which reused `GamePreviewRenderer`'s offscreen SubViewport/
  ShaderMaterial marker-substitution pass, was retired — see `PREVIEW_CRISP_EDGES.md`). Textures'
  own registry (`TextureExport.write`) is still exported unconditionally alongside every atlas.
