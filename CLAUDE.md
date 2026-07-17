# This Godot Project — `svg-editor`

Standalone **vector SVG editor** for **game art assets**, *stronghold* game (`C:/Users/User/Documents/Godot/stronghold`) — rimworld-like, top-down 2D, grid/tile medieval-magic game. Sibling tool to IDE at `C:/Users/User/Documents/Godot/godot-ide`, same architecture + AI-driven workflow.

Phase-1 scope: **named layers, vector paint (fill/stroke colors), multi-selection**, **points → edges → faces** vector model. **Integer-grid vertices**; edges may be straight or **bowed (quadratic/cubic bezier)** via fractional control-point offsets — see "Curved edges" in Standing decisions. Native, exclusively **dark mode**.

Editor saves editable **project file** (`.svgart`, source of truth — exact topology) + **exports `.svg`** to stronghold assets folder; Godot auto-imports as texture. Editor never builds game — only produces assets.

---

# Knowledge base layout (read this first)

Project knowledge split across three in-repo, version-controlled files:

- **`CLAUDE.md`** (this file) — always-loaded durable context: rules, architecture map, gotchas, standing decisions. Keep lean.
- **`DEVLOG.md`** — detailed dated implementation history (how each feature built). **Read on demand**, not every task.
- **`TODO.md`** — forward-looking candidate features (not started till explicitly discussed).

**RULE: Never create external memory files** (e.g. `~/.claude/.../memory/`). All durable project knowledge stays in-repo — here or `DEVLOG.md`. Decision made → add dated `DEVLOG.md` entry; changes standing rule → update this file too.

---

# Git workflow

- **Never create branches.** Work directly on `main`.
- **Auto-commit to `main` once full pipeline green** (parse check → tests → build EXE). Never commit red/broken state — fix first, or tell user not committed.
- **Never push.** User always pushes manually.

---

# Project rules — read and apply before any GDScript / Godot work

## GDScript Typing
Every variable must end with concrete, non-`Variant` type. `:=` (inference) fine when RHS known type; never use `:=` on `Variant`-returning expr (e.g. `cfg.get_value(...)`) — use explicit `var x: T = expr`. Type Arrays/Dicts with concrete element types; prefer `Packed*` arrays for native types (`PackedVector2Array`, `PackedInt32Array`). Generic assertion helpers in `tests/framework/test_case.gd` = one deliberate exception.

## SRP decoupling rule
Single Responsibility everywhere — no monolith classes/files. One focused responsibility per class; prefer composition (small objects held by coordinator) over god-objects. Downward calls, upward signals; controllers/tools never call each other — `main/editor_shell.gd` only coordinator. Keep pure logic (model, ops, exporter) free of UI, stays unit-testable. Follow data-oriented patterns (arrays/dicts of plain data processed by free functions) where it fits.

## UI is code-built in `_ready()`, not `.tscn`-authored
Every dialog/panel/popup in this codebase (`SettingsDialog`, `TagAssignPopup`, `FileSystemPanel`, `AtlasExportDialog`, ...) builds its whole Control tree in `_ready()` — there are only two `.tscn` files in the whole project (`main/editor_shell.tscn`, `tests/test_main.tscn`). Reference nodes via a held `var`, not node-path strings/`%Name` (there is no authored scene tree to put a unique name in). Code-built child Controls need `set_anchors_and_offsets_preset(PRESET_FULL_RECT)`, not `set_anchors_preset(...)` — anchors-only leaves a 0x0 control, draws nothing.

---

# Validate after every change (headless parse check)

```powershell
C:\Users\User\Documents\Godot\exe\Godot_v4.6.1-stable_win64.exe --headless --editor --quit
```

**GOTCHA: `--editor --quit` can exit 0 _with_ script parse errors — check stderr, not just exit code.** After adding new `class_name`, run also refreshes `.godot/global_script_class_cache.cfg` (needed before any scene/test referencing that class loads). Parse check necessary, not sufficient — pair with test suite.

---

# Build the Windows EXE after changes — RULE: always, as the final step

Project is AI-driven; user revision-tests against built executable, rarely opens Godot. **Always rebuild EXE as last step** of any change touching app code/scenes/resources, so user just reopens `build\svg-editor.exe`.

```powershell
build_exe.ps1            # release -> build\svg-editor.exe (single file, PCK embedded)
build_exe.ps1 -Debug     # debug build (keeps console/stderr)
```

**Order of operations every change: parse check → tests → build EXE.** Build only once parse + tests green; either fails, fix first, say EXE not built. Skip build only for changes that can't affect app (edits to `*.md`, `tests/`, this file). Report build result (path + size). Config lives `export_presets.cfg` (committed); `build/` git-ignored. One-time prereq (satisfied): 4.6.1.stable export templates.

**RULE: never launch `build\svg-editor.exe` (or any visual smoke test) after building, unless the user explicitly asks.** Launching it steals focus and disrupts the user's other windows. Parse check + test suite are the default proof of correctness — report the build done and stop; offer to launch only if asked.

---

# Testing (in-repo runner) — RULE: run after every change

Framework: our own ~2-file runner under `tests/framework/` (no third-party dep — copied from IDE). Discovers `tests/**/*_test.gd`, runs each suite, prints summary, exits 0 (all pass) / 1 (any failure or none found).

- Suites live `tests/unit/`; one per source file: `tests/unit/<source>_test.gd`, headed
  `extends "res://tests/framework/test_case.gd"` (extend **by path**, NOT `class_name`).
- Test methods are `test_<behavior>()`; override `before()/after()/before_test()/after_test()`.
- Assertions = flat methods on base (`assert_true/false`, `assert_eq/ne` (deep-compares
  arrays), `assert_lt/gt`, `assert_null/not_null`, `assert_contains`, `assert_has/has_all`,
  `assert_size`, `assert_empty/not_empty`, `fail`).
- **Bases** (extend closest fit): `test_case` (plain) · `settings_test_case` (isolates
  `Settings` autoload onto temp config) · `node_test_case` (+ `_mount(node)` so `_ready` runs) ·
  `temp_dir_test_case` (throwaway `user://` dir for disk round-trips).
- Test may be coroutine — runner `await`s it (`_await_frames`, `_await_until`).

```powershell
tests\run_tests.ps1               # whole suite
tests\run_tests.ps1 topology      # only suites whose path contains "topology"
```

**THE RULE — after ANY change:** run suite. **Add tests with every change** — new feature → add/extend its `<source>_test.gd`; bug fix → add regression test first. Change not done till tests pass. Scene whose root script fails to parse **hangs** runner — keep parse-clean.

---

# Architecture map (current)

Standalone Godot 4.6.1 app; **pure GDScript**; GL Compatibility renderer. SRP-decoupled: downward calls, upward signals; `main/editor_shell.gd` only coordinator.

- `core/` — `Settings` autoload (ConfigFile) + `SettingsKeys` constants; `DebugLog` (auto-logging); `Autosaver` (debounced dirty-flag writer — one instance per persisted thing: document in the shell, each game-wide library inside its coordinator; a flush action returning `false` keeps the dirty flag so the write is retried). Session = last `.svgart` path stored in Settings, reopened on launch.
- `theme/` — `ThemeProvider` (dark palette for panels, canvas background, grid lines, hover/selection; `make_theme()`'s `Theme` sets a solid `PopupPanel` stylebox app-wide — every popup (`ColorEditPopup`, `SettingsDialog`, `ShortcutsDialog`, `ShapePickerPopup`, `CanvasSizePopup`, `TileGridScalePopup`, `NodeSearchPopup`) inherits it via the theme instead of each one overriding its own — the engine's default `PopupPanel` style is translucent, unreadable over canvas art; `draw_row_state_bg(node, rect, is_active, is_hovered)` is the shared dock-row hover/active background paint, used by `PanelRow`/`BordersPanel`/`TexturePanel`).
- `documents/` — model + persistence: SRP-split stores (`VertexStore`, `EdgeStore`, `FaceStore`, `LayerStore`) held by `DocumentCanvas` (one independent topology/"part" — a facing, an orientation, an equip piece), a collection of which `AssetDocument` (coordinator + metadata, emits `changed`) owns; `AssetDocument`'s own `vertices`/`edges`/`faces`/`layers`/`reference`/`canvas_cells`/`px_per_cell`/`curved_faces`/`mirror_on`/`preview_states` are computed properties forwarding to the active canvas (`active_canvas_id`), so every pre-multi-canvas caller of these fields is unchanged — see "Multi-canvas assets + variant outputs". `CanvasExporter` (`export_all()` — one `<canvas.name>.svg` per canvas, direct 1:1, no Output/Transform indirection; wraps each via `AssetDocument.wrap_canvas` so `SvgExporter`/`SvgWriter` need zero changes). `Palette` (per-entity named colors + a curated texture/border-style shortlist — see Standing decisions "Per-entity Palette") — `AssetDocument.palette`, `FaceData.palette_color_id`. `DocumentIO` (save/load `.svgart` JSON); `SvgExporter` / `SvgWriter` (pure model → SVG string → disk). Gradient fills (see Standing decisions): `FaceGradient` (linear/radial, N-stop `Stop{offset,color}` list, absolute fractional grid-space `p0`/`p1` axis points, `to_gradient()`/`uv_for()`/`handle_points()`) — `FaceData.gradient` (nullable). Texturized colors (see Standing decisions): `TextureNodeTypes` (pure node-type registry: ports/params/GLSL `Callable` per type), `TextureGraph` (nodes + named-port wiring, topo sort), `TextureRecipe` (id/name/marker_color/tiling/graph), `TextureLibrary` (recipe collection, `recipe_for_color` marker lookup, marker-uniqueness), `ShaderCodegen` (pure graph/library → GLSL), `TextureLibraryIO` (editor's own `texture_library.json`) / `TextureExport` (game-facing `textures.gdshader` + `texture_registry.json`) — game-wide, not per-document. Border styles / Textured Borders (see Standing decisions): `BorderStyle` (id/name/color/width/roughness/bowing/sketch_passes/dash_length/dash_gap/cap/join/line_count/line_gap), `BorderStyleLibrary` (id-keyed collection, `seed_default_if_empty`), `BorderStyleLibraryIO` (editor's own `border_styles.json`) — game-wide, not per-document; resolves to plain SVG stroke attributes, or — when the resolved color matches a registered texture marker — a filled ribbon polygon reusing the Texturized-colors shader/export contract unchanged. Variant tags (see Standing decisions): `TagSchema` (key -> allowed values vocabulary, key is its own identity), `TagSchemaIO` (editor's own `tag_schema.json`) — game-wide, not per-document, unlike `AssetDocument.tags` (file-wide key/value defaults) or `DocumentCanvas.tags` (per-variant override) or `Palette`. `VariantManifest` (`write()` — the `variants.json` manifest `CanvasExporter.export_all` writes alongside the SVGs, mapping each tagged canvas's exported filename to its tags). Atlas Export (see "Atlas Export" below) adds three more pure modules: `AtlasPacker` (shelf/row bin packing — `Item`/`Placement`/`Result`), `AtlasManifest` (multi-asset `atlas_manifest.json` builder/writer, nests `VariantManifest`'s shape one level deeper), `AtlasWriter` (composes baked per-canvas Images into padded/edge-extended atlas page Images, writes them as PNGs). Mosaic Tiles (see "Mosaic Tiles" below) is a separate raster-grid domain model, not another `DocumentCanvas` variant: `MosaicCell` (shape/size_x/size_y/rotation/color-or-recipe-id, `encode_shape_texel`/`encode_color_texel`/`decode` to/from two RGBA8 texels, quantized to the 1/255 grid a real exported PNG would store), `MosaicGrid` (a small tileable chunk of cells, `wrapped_cell` for seamless neighbor lookup, `to_shape_image`/`to_color_image`), `MosaicAsset`/`MosaicLibrary`/`MosaicLibraryIO` (id/name/grid, game-wide collection + its own `mosaic_library.json`, mirrors `BorderStyleLibrary`), `MosaicShaderCodegen` (pure GLSL generator for the shared runtime shader — reuses `ShaderCodegen.recipe_function` unchanged for a cell linked to a texture recipe), `MosaicExport` (game-facing `mosaic.gdshader` + per-chunk control-texture PNG pair + `mosaic_registry.json` encoding schema doc, mirrors `TextureExport`).
- `features/` — `ProjectBrowser` (pure disk logic for the FileSystem dock: `list_tree` recursive flat-list walker filtering `.svgart` + dotfiles, `rename`/`delete`/`new_folder` wrappers returning `String`/`Error`; no UI, no Settings; unit-tested in `tests/unit/project_browser_test.gd`; `list_all_files` is a sibling recursive-all variant with no `expanded` param, enumerating every `.svgart` file for Atlas Export's file picker); `CanvasBaker` (Atlas Export — bakes one `DocumentCanvas` to a final flat `Image`, reusing `GamePreviewRenderer`'s offscreen SubViewport/ShaderMaterial marker-substitution pass but at the canvas's actual export resolution, see "Atlas Export" below); `GridSnapper` (world↔grid + snap, + `world_to_screen` for fractional curve-handle points), `ShapeTypes` (pure shape registry: Square/Triangle/Diamond/Hexagon/Octagon unit corners + grid placement, shared by creation/preview/glyphs), `topology_ops` (pure mutations: `add_polygon_shape` (generic N-corner, optional border-style id), `add_default_shape` (square wrapper), `add_open_polyline` (open vertex chain, no face — the Line tool's creation op, shares vertices via `vertex_at_or_create`), `boundary_edge_ids` (a face's loop → its boundary edge ids, for border-style application), `insert_vertex_on_edge` (subdivides a curve at the insertion point), `dissolve_vertex` (curved sides merge back straight), `move_vertex`, delete-cascade, `connected_component`, `mirror_across_axis` (reflects curve control offsets too — see Standing
decisions "Mirror mode" for the live-editing gaps built on top: `is_slave_vertex`/`_edge`/`_face`
classifiers and `clamp_delta_to_master`)), `CanvasResize` (pure canvas-resize op — `SIZES` const `[16,32,64,128,256]`, `neighbors(current)` adjacency (one step at a time, falls back to the full list for a non-canonical size), `apply(doc, new_cells)` scales vertex positions (rounded), edge `cp1`/`cp2` curve offsets, face `FaceGradient` `p0`/`p1`, and `ReferenceImage.rect` by `new_cells/canvas_cells` so existing content still fills the canvas after a resize — `px_per_cell` untouched), `SelectionModel`, `History` (snapshot undo/redo), `Picker` (mode-aware screen-space hit-test incl. curved-edge sampled distance + `nearest_curve_handle` + `nearest_gradient_handle`/`nearest_gradient_stop`/`gradient_axis_hit` (all scoped to one face, for `PaintTool`'s on-canvas gradient editing — `gradient_stop_screen_points` nudges each stop marker perpendicular off the raw axis so a stop at offset 0/1 never coincides with the p0/p1 handle hit-test); skips hidden AND locked layers — vertices stay pickable regardless, shared/layer-agnostic; a trailing
`mirror_axis` param on its 5 entry points skips Mirror mode's slave-side hits, see Standing decisions
"Mirror mode"), `RecolorSession` (live preview-on-drag recolor of selection, commit/cancel, one undo step), `BorderApplySession` (same live preview/commit/cancel shape as `RecolorSession`, but links+resolves a `BorderStyle` (incl. dash/cap/join/multi-line fields) onto edges — faces expand to their boundary edges via `boundary_edge_ids`), `SketchStroke`/`DashSplitter`/`StrokeRibbon` (pure, zero-dependency stroke geometry: hand-drawn wobble, arc-length dash-splitting, and cap/join-aware ribbon-polygon building respectively — see Standing decisions "Textured Borders"), `GradientEditSession` (same live preview/commit/cancel shape again, but for a single face's `FaceGradient` — only ever asked to change one stop's color at a time now, since add/remove/move-offset all happen directly on-canvas), `GradientBaker` (per-face-id-cached `GradientTexture2D`, native linear/radial fill — no shader/SubViewport bake needed, unlike `TextureBaker`); `ShortcutActions` + `ShortcutMap` (pure rebindable-keybinding registry/table, resolve key→action, override-only persistence; includes `GESTURE_CONFIRM` (Enter) alongside `GESTURE_CANCEL` (Esc)); tools = `EditTool` (Vertex/Edge/Face/Shape/**Curve** modes — only Curve mode shows/grabs a bend handle (chord-midpoint for QUAD, both cubic handles for CUBIC) + kind-cycling; Edge mode never bends, it only selects/moves the edge body) + `AddShapeTool` (multi-shape, see below; links the active border style to new edges) + `PaintTool` — one shared instance backing **two** toolbar buttons/`ToolController` ids, `Id.PAINT` (flat) and `Id.GRADIENT`; `ctx.paint_mode` (forced by `ToolController.set_active` on every switch, not chosen via a dock toggle) picks which behavior applies, and each is now fully gated on it — the flat tool never shows/grabs a gradient face's handles even if it already has one (a flat click there just fully replaces it). In `GRADIENT` mode `PaintTool` paints a `FaceGradient` (fresh bbox-fit default, or same-kind restyle keeping existing geometry) and owns a gradient face's entire on-canvas interaction, Figma-style — p0/p1 axis handle drag; dragging an existing stop marker changes its offset; clicking one with no drag emits `stop_color_edit_requested` for the shell to open a bare color popup; clicking empty space on the axis inserts a stop there (color interpolated via `Gradient.sample`) and immediately drags it, one undo step, mirroring `EditTool`'s Vertex-mode edge-insert; right-click a stop removes it; `activate()` shows handles immediately for the current hover/selection, not waiting for the next mouse-motion event) + `ReferenceTool` + `LineTool` (pen tool — click-chains an open polyline via `add_open_polyline`, also links the active border style), routed by `ToolController` (`Id.EDIT/ADD/PAINT/GRADIENT/REFERENCE/LINE`; `confirm_active()`/`cancel_active()` forward Enter/Esc to the active tool's `confirm()`/`cancel()`); `TextureBaker` (Texturized colors — bakes a `TextureRecipe` to a tiling `ImageTexture` via an offscreen SubViewport running `ShaderCodegen.preview_shader`; async, cached by graph-content hash; not unit-tested for real pixel output — see CanvasView's own note); `MosaicSdf` (Mosaic Tiles — pure square/rect/circle signed-distance-field math + polynomial `smooth_union`, a GDScript reference validated by its own tests before `MosaicShaderCodegen` reproduces the identical formulas in GLSL, so a shader bug is distinguishable from a math bug); `MosaicBaker` (same offscreen-SubViewport/cached-by-content-hash idiom as `TextureBaker`, but the compiled `Shader` only depends on the `TextureLibrary` — a grid edit just swaps the two control-texture uniforms, no shader recompile).
- `ui/` — `CanvasView` (Control; `_draw()` renders grid/faces/edges/vertices + curved-edge/-face boundary sampling + bezier-handle overlay + hover/selection highlights + add-shape/insert/**line**-chain ghosts (`set_line_preview`/`clear_line_preview`); edge stroke width = `e.width * zoom`, selected/hover are a floor on top, not a fixed override; routes mouse as grid-cell + right-click signals; pan/zoom; `set_texture_resolver` wires a `TextureLibrary`+`TextureBaker` so a face whose fill matches a marker color draws the recipe's baked pattern instead of a flat fill (faces only — edges never resolve texture markers, see Standing decisions "Textured Borders"); a dashed/multi-line edge instead takes `_edge_needs_ribbon`/`_draw_ribbon_edge`'s cap/join-aware ribbon-polygon path rather than the plain/sketchy fast path; `set_gradient_baker` wires a `GradientBaker` so a face with `gradient != null` draws its `GradientTexture2D` pattern instead, mutually exclusive with the marker-texture path — gradient wins if both are somehow set; draggable axis-handle overlay via `set_gradient_handles`/`clear_gradient_handles`, drawn by `_draw_gradient_handles`); `ToolBar` = **docked left tool column** (flat panel, matches the right dock; full canvas-row height) (tall `ToolButton`s = custom-drawn glyph + label + shortcut keycap, accent-highlighted when active; the Add button's glyph morphs to the active `ShapeTypes` shape, right-click opens `ShapePickerPopup`; the Line button sits next to Add, default key `L`; a thin `ColorPickerButton` swatch sits beside Paint (paint **fill** color, edit-alpha popup, `ToolBar.set_paint_color`/`get_paint_color`/`open_color_picker`/`color_changed`, a warning-colored outline + tooltip via `set_color_warning` when the color collides with a registered texture marker); Paint is followed by two Gradient buttons, **Linear** (default key `U`) and **Radial** (default key `Shift+U`) — distinct `Btn`/`Glyph` pairs (`GRADIENT_LINEAR`/`GRADIENT_RADIAL`), both routed to the same shared `PaintTool` instance via `ToolController.Id.GRADIENT` (`editor_shell._on_toolbar` also sets `ctx.gradient.kind` from which of the two was pressed; `_current_btn`/`_gradient_btn_for_kind` reflect it back for the pressed-button highlight and the GG/keyboard jump), each with its own read-only preview `TextureRect` beside it (`ToolBar.set_gradient_preview`, baked by `GradientBaker.get_preview_texture` from the live `ctx.gradient` template — see Standing decisions "Gradient fills"); a standalone Mirror toggle (key `M`, `Btn`-less like Tile Grid — see Standing decisions "Mirror mode") sits after Tile Grid; a spacer pushes a single gear "More" button to the foot of the column, opening a `PopupMenu` (`ToolBar.MoreMenu`) with three momentary actions — "Change canvas size…" (`canvas_size_requested`, opens `CanvasSizePopup` on `CanvasResize.neighbors(doc.canvas_cells)` — one-step-at-a-time canvas resize, rescaling content to fit), "Keyboard shortcuts…" (`settings_requested`, opening `SettingsDialog`, itself has its own "Keyboard shortcuts…" button through to `ShortcutsDialog`), and "Atlas Export…" (`atlas_export_requested`, opens `AtlasExportDialog`, see "Atlas Export" below) — rather than flat peer buttons; docked panels (`FileSystemPanel` (projects-dir browser: recursive tree of `.svgart` files + subfolders, custom-drawn `_Row` rows with folder/file glyphs, chevron expand/collapse, hover-only trash delete, double-click inline rename, right-click context menu (Open/Rename/Delete); signals: `open_requested`, `new_requested`, `refresh_requested`, `rename_requested`, `delete_requested`; sits in a 200px dock column between the toolbar and canvas; `refresh(root, active_path)` rebuilds the list, active row accented); `VariantsPanel` (dock title "Variants" — the user-facing term for `DocumentCanvas`, see CLAUDE.md "Multi-canvas assets"; one row per canvas — a canvas's own name IS its export identity, see `CanvasExporter` — same `PanelRow` idiom as `LayersPanel`/`FileSystemPanel`: hover-trash, double-click rename (renames the export too), plain click selects/switches; footer "+ Add Variant" and "Export All", writing every canvas's `<name>.svg` in one action); `PalettePanel` (one row per entity `Palette.ColorEntry` — swatch hit-rect opens `ColorEditPopup` for the RGBA, plain click sets active + applies to selection, hover-trash deletes, double-click renames inline; footer "+ Add Color"; lives in the Textures/Borders dock column, see Standing decisions "Per-entity Palette"); `LayersPanel` — custom-drawn rows (inner `_Row extends PanelRow` — `ui/panel_row.gd` owns the shared row idiom: hover/active painting, hover-only trash, inline rename; FileSystemPanel's rows extend it too) with eye/lock glyphs and native drag-and-drop reorder, full-width "Add Layer" row below the list; `BordersPanel` (one row per `BorderStyle`, full-row line-preview drawn at the style's own color/width/dash/cap/join/multi-line — no name shown, no delete control on the row itself; double-click opens the style editor (`ColorEditPopup.edit_border`, which carries the name field *and* a "Delete style" button — see below), "New style…" button; a row click sets the active style for new shapes *and* applies it to the current selection in one undo step); `TexturePanel` (a recipe list reused in both workspaces — rows show the recipe's real baked pattern (2×2-tiled thumbnail via `set_baker`/`TextureBaker`, falls back to flat marker color until the first bake lands); header has 2 independent `OptionButton` dropdowns — Columns (1–6, `1` = a `VBoxContainer` list: thumbnail + name + ✎/✕, double-click name to rename inline) and Size (Small/Medium/Large/XLarge thumbnail px — `Size` enum) — `set_display_settings`/`display_settings_changed`; columns ≥ 2 swaps to a `GridContainer` of that many columns with thumbnail-only tiles (name on hover tooltip, right-click `PopupMenu` for Edit/Delete), independent of the chosen Size; both settings are shared + `Settings`-persisted across both dock instances (`SettingsKeys.TEXTURE_PANEL_COLUMNS`/`TEXTURE_PANEL_SIZE`, synced in `TextureWorkspace._on_display_settings_changed`); plus a "New texture…" button; in the Draw workspace it gets its own dock column, wrapped in a collapsible `DockSection` (`embedded = true` — the section provides the divider+title, the panel keeps only its dropdown row) and a row click selects the paint-with recipe, in the Textures workspace's dock a row click/✎ loads it into `TextureGraphEditor`); `DockSection` (collapsible titled wrapper for one right-dock panel: divider + ▸/▾ header button, expanded state Settings-persisted per section title, optional take-leftover-height flag — wraps the right dock's Layers/Borders/Reference sections AND the whole Textures/Preview columns); `StatusBar`); `TextureGraphEditor` (embedded node-graph editor, `GraphEdit`-based: a node-type palette adds nodes, `TextureNodeUI` builds each `GraphNode` (row 0 = output, then one row per input port, then per-param widget rows with no port), `connection_request`/`disconnection_request`/`delete_nodes_request` drive `TextureGraph` edits directly on the *live* `TextureRecipe` object stored in the shell's `TextureLibrary` — no clone, no Save/Cancel; every mutation emits `changed(recipe_id)` for the shell to re-bake/refresh/debounce-autosave); `ColorEditPopup` (live recolor picker, Enter/click-out commit · Esc cancel; the shell's shared instance handles recolors + gradient stops only — `BorderStylesController` owns its own instance for border editing; `edit_border(name, color, width, roughness, bowing, passes, dash_length, dash_gap, cap, join, line_count, line_gap, at)` is a second mode — adds a name field, width spinbox, cap/join segmented-button rows, a dash-preset dropdown (Solid/Dashed/Dotted/Custom) + length/gap spinboxes, a line-count/gap row, a live `_StylePreview` (a synthetic bent sample run through the same offset/dash/ribbon pipeline as `CanvasView._draw_ribbon_edge`, so cap/join is visible even though a real straight edge has no interior bend to show it on), and a "Delete style" button (danger-colored, single click, `border_delete_requested` — moved here off `BordersPanel`'s row itself, see Standing decisions "Border styles") — resolves to `border_committed`/`border_cancelled` instead of `color_committed`/`edit_cancelled`; the plain `edit(color)` mode is also reused, unmodified, to edit a single gradient stop's color — opened via `PaintTool.stop_color_edit_requested`, routed through `GradientEditSession` by the shell; there's no third popup mode for gradients, since add/remove/move-offset all live on-canvas); `ShapePickerPopup` (small horizontal panel of shape-glyph buttons, pick-and-close); `CanvasSizePopup` (same pattern, listing `CanvasResize.neighbors(doc.canvas_cells)` as plain size labels instead of shape glyphs); `SettingsDialog` (modal: grid default cells, export px/cell, canvas zoom base, export target dir + Browse, debug-log toggle, curve-handle grid-snap toggle, curved-faces toggle (applies to current doc too); a "Keyboard shortcuts…" button opens `ShortcutsDialog`); `ShortcutsDialog` (modal keybinding editor: chip rows, capture-next-key, conflict-reject, reset); `FileDialog`s for open/save-as/export; `AtlasExportDialog` (Atlas Export's selection dialog — file/variant checklist with lazy per-file load only on check, an optional per-tag-key filter row, and a page-size/target-dir footer with a cheap size-only pack estimate; see "Atlas Export" below); `MosaicPanel` (Mosaic Tiles' docked chunk list — mirrors `TexturePanel`'s list-mode row shape (baked-thumbnail + name + hover edit/delete + inline rename) trimmed to a single list, no columns/grid-size modes) and `MosaicGridView` (the paint surface — a brush row (shape/size/rotation/color-or-recipe) over a click-to-paint grid that always shows the *actual shader-rendered* live preview pushed in by `MosaicWorkspace`, never raw unrendered cell data; mutates the live `MosaicAsset.grid` in place, no clone/Save step, same as `TextureGraphEditor`).
- `main/` — `editor_shell.gd` / `.tscn`: thin coordinator, owns active `AssetDocument`; `_switch_canvas(id)` changes which `DocumentCanvas` is being edited (no `CanvasView`/tool/panel changes needed — they all read through `AssetDocument`'s forwarding properties) and shares its per-canvas UI refresh (`_refresh_for_active_canvas()`) with `_adopt_document`'s own tail; `_export_all_outputs()` calls `OutputExporter.export_all`; palette editing (`_on_palette_color_selected`/`_on_palette_swatch_edit_requested`/etc.) is thin wiring directly in the shell — no separate coordinator, since `Palette` lives on `AssetDocument` itself with no game-wide library/autosave to own, unlike Textures/Borders below. Composed with two feature coordinators it holds (downward calls, upward signals): `TextureWorkspace` (texture library + baker + its `Autosaver` + the recipe open in the graph editor + wiring/sync of both `TexturePanel` docks; signals `repaint_needed`/`open_requested`/`paint_color_selected`) `BorderStylesController` (border-style library + its `Autosaver` + active-style resolution into `ToolContext` + apply-to-selection + live style editing through its own `ColorEditPopup`; `setup()` also takes the shell's `TextureWorkspace.library`/`.baker` so the border popup/dock can offer the texture-recipe swatch picker; signal `document_dirtied`), and `TagSchemaController` (the game-wide tag vocabulary + its `Autosaver` + the `TagsPanel` dock + its own `TagKeyEditPopup` — simpler than the other two, it never touches `ToolContext`/`AssetDocument` directly, just emits `key_removed`/`key_renamed`/`value_removed`/`value_renamed` for the shell to cascade into the open document's canvases; see Standing decisions "Variant tags"), and `AtlasExportCoordinator` (owns the Atlas Export batch pipeline — the first coordinator to load multiple `AssetDocument`s at once via `DocumentIO.open`, one per selected file, never touching the shell's own active document; see Standing decisions "Atlas Export"). A third coordinator, `MosaicWorkspace` (mosaic library + baker + its `Autosaver` + wiring of the `MosaicPanel` dock + `MosaicGridView` paint surface; takes the shell's existing `TextureWorkspace.library` by reference, same borrowing pattern as `BorderStylesController.setup()`, purely so a cell can link a texture recipe), backs a third ribbon workspace (`EditorShell.View.MOSAIC`, alongside `DRAW`/`TEXTURES` — see Standing decisions "Mosaic Tiles").

## Domain model — planar graph (straight or curved edges) with faces
**Shared-vertex** topology so moving one point updates every edge/face using it:
- **Vertex** — `int id → Vector2i` grid cell (integers only).
- **Edge** — `id → { a, b, layer, stroke:Color, width:int, style:int, roughness:float, bowing:float, sketch_passes:int, dash_length:float, dash_gap:float, cap:int, join:int, line_count:int, line_gap:float, curve:CurveKind, cp1:Vector2, cp2:Vector2 }`.
  `curve` is STRAIGHT (default) / QUAD / CUBIC. `cp1`/`cp2` are fractional **offsets**, not absolute
  positions — QUAD's `cp1` offsets the chord midpoint (only one handle); CUBIC's `cp1`/`cp2` offset
  endpoints `a`/`b` respectively (Inkscape-style, each handle follows its own node). All curve math
  (`sample`, `abs_controls`, `svg_tail`/`oriented_svg_tail`, `subdivide`, `nearest_t`, `cycle_kind`)
  lives on `EdgeData` — canvas, exporter, picker, and topology ops all call into it rather than
  duplicating bezier formulas. `style` is the linked `BorderStyle` id (-1: unlinked) — see Standing
  decisions "Border styles"; `stroke`/`width` are always the resolved, render/export-ready values.
- **Face** — `id → { loop:PackedInt32Array of vertex ids, layer, fill:Color, gradient:FaceGradient,
  palette_color_id:int }`; a closed loop. Renders/exports as a straight polygon, or — per-document
  `AssetDocument.curved_faces` — as a path walking each boundary edge (straight or bowed) in the
  loop's direction. `gradient` (null: none — see Standing decisions "Gradient fills") overrides the
  flat fill; `palette_color_id` (-1: unlinked — see Standing decisions "Per-entity Palette") links
  the fill to a named `Palette.ColorEntry`; either way `fill` is kept as a resolved-cache color
  (the gradient's first stop, or the linked palette entry's color) for code that reads it directly.
- **Layer** — `id → { name, visible, locked, order }`; z-order = layer order; entities reference layer id.

Vertex coords = integer grid cells (`Vector2i`); curve handles are fractional grid-space `Vector2`.
Export scales cells → pixels via `px_per_cell` (straight → `<line>`/`<polygon>`, curved → `<path>`
with `Q`/`C` commands).

`AssetDocument` doesn't own a single Vertex/Edge/Face/Layer set directly — it owns a collection of
`DocumentCanvas` "parts" (one per creature facing/furniture orientation/equip state — each a
complete, independently-authored drawing, never derived or assembled from another — see
"Multi-canvas assets + variant outputs" below), each exported directly as its own
`<canvas.name>.svg` (`CanvasExporter`, no separate Output/Transform layer), plus a per-entity
`Palette` of named colors (+ a curated texture/border-style shortlist) shared across every canvas
— see "Per-entity Palette" below.

---

# Standing decisions (the "why" — don't re-litigate)

- **FileSystem dock = editor-side browser over `_projects_dir()`, no document coupling.** `FileSystemPanel` + `ProjectBrowser` are purely coordinator ↔ disk — no model changes, no `FORMAT_VERSION` bump. Expand/collapse state lives in `FileSystemPanel._expanded` (a `Dictionary`); the panel is rebuilt by calling `refresh(root, active_path)`. The shell (`editor_shell._refresh_filesystem`) calls `refresh` from `_new_document`, `_do_open`, `_on_save_path`, and each file-op handler (`_on_fs_rename`, `_on_fs_delete`). Rename of the active document updates `_current_path`, `_doc.name`, `EDITOR_LAST_DOCUMENT`, and `_update_title` in one step. Deleting the active document falls back to `_new_document()`. Autosave does NOT call `_refresh_filesystem` (to avoid rebuilding the list every 1 s during editing); new untitled files appear after Save As or the next explicit open/refresh.
- **Shared-vertex topological model.** Points, edges, faces reference shared vertex ids, so editing one vertex propagates to every edge/face using it. Pure `topology_ops` hold mutations (insert-on-edge, dissolve, delete-cascade, connected-component), the testable core.
- **A "shape" = face (loop, fill) + its boundary edges (stroke, width, border style).** `add_polygon_shape` builds any N-corner shape (face + N edges); `add_default_shape` is its square wrapper; insert/dissolve ops keep edges + face loops in sync (and carry an edge's linked style along, same as stroke/width).
- **Open lines (the Line/pen tool) are standalone edges with no face — reverses the old "closed shapes only" deferral.** The data model never actually required face membership (`EdgeData` has no `face_id`; rendering/picking/persistence/export are all edge-agnostic), so this only needed a creation gesture: `LineTool` (toolbar `Btn.LINE`/`ToolController.Id.LINE`, default key `L`) click-chains points (`TopologyOps.vertex_at_or_create` reuses shared vertices), previewed live via `CanvasView.set_line_preview`/`clear_line_preview`. Clicking the last-placed point again, pressing Enter (`ShortcutActions.GESTURE_CONFIRM` → `Tool.confirm()`/`ToolController.confirm_active()`), or switching tools (`deactivate()`) commits the chain as one undo step via `TopologyOps.add_open_polyline` (no face, ever — by design); Esc (`cancel()`) abandons it instead; right-click pops the last point. New line edges link the active border style exactly like `AddShapeTool`'s shapes do (same `ctx.border_style`/resolved fields), so every existing border-style path — apply-to-selection, live GG-edit re-resolve, hand-drawn sketchy rendering — works on lines with zero new border code.
- **Polygon2D-style direct manipulation, not click-to-place.** One `EditTool` with Vertex/Edge/Face/Shape/Curve modes (grab-on-press; drag deforms; box-select on empty space). Creation = drop a ready-made shape (`AddShapeTool`, default Square; Triangle/Diamond/Hexagon/Octagon via `ShapeTypes`) then deform. Vertex mode: press edge → insert vertex, drag it (one undo); right-click vertex → dissolve. Modeled on `polygon_2d_plus` addon's modes — borrow interaction, not its triangulation/per-vertex-color. Magnet snap-to-vertex unneeded: integer grid cells coincide exactly when overlapped. (Old pen/face/select tools removed.)
- **Mirror mode = live symmetry, addon-parity with polygon_2d_plus's Mirror Modifier.** A vertical
  axis at `canvas_cells / 2`; the left ("master") half is authored, the right ("slave") half is
  wiped and regenerated from it after every change (`TopologyOps.mirror_across_axis`, idempotent).
  The flag lives on the document (`AssetDocument.mirror_on`, persists + rides undo/redo) rather than
  the shell, toggled by `M`/the toolbar Mirror button/`editor_shell._set_mirror` and pushed to every
  consumer by one sync point, `editor_shell._sync_mirror_ui()` (ctx, canvas guide+dimming, status,
  toolbar) — called after every model change, doc load, and canvas-cells edit (the axis cell moves).
  **Live during drags, not just on commit**: `ToolContext.emit_live_change()` is the mid-drag
  counterpart of `end_change()` — re-mirrors before `doc.emit_changed()` — so `EditTool`'s vertex/
  handle drags and insert-on-edge call it instead of a bare `emit_changed()`. Went through a
  ToolContext hook rather than a `doc.changed` listener specifically to dodge a reentrancy guard: the
  hook only ever fires once per motion event, by construction. **Slave half is read-only and
  dimmed**: `TopologyOps.is_slave_vertex`/`_edge`/`_face` classify (edge/face slave requires **ALL**
  vertices strictly past the axis — one touching it stays interactive, since its own mirror position
  is itself); `Picker`'s 5 entry points take a trailing `mirror_axis` and skip slave hits, `EditTool`
  box-select filters the same way, and `CanvasView` dims slave draws by `MIRROR_SLAVE_DIM` (0.45×
  alpha) — except **vertices**, which are skipped entirely (`_draw_vertices`), not dimmed: a point
  handle always reads as grabbable regardless of alpha, so a ghost dot there is just misleading.
  **Master drags are clamped to the axis** (`TopologyOps.clamp_delta_to_master`, used by
  `EditTool`'s MOVE drag and `editor_shell._nudge`) so a dragged vertex can't cross into slave
  territory mid-gesture and get wiped by its own live re-mirror; landing exactly on the axis is
  allowed, and slave-side origins in a multi-vertex move are ignored so an axis-straddling edge can
  still be dragged by its master end. Curve handles (`cp1`/`cp2`) are exempt from the clamp — they're
  free-vector offsets, legitimately allowed to bow across the axis. **Not mirrored**: `FaceGradient`
  axis/stop geometry — `mirror_across_axis` only ever copies a face's flat `fill` to its slave twin,
  so a gradient's on-canvas handles stay purely master-side (candidate follow-up, see `TODO.md`); nor
  can a texture-marker face's *pattern* visually flip — `ShaderCodegen`'s UV is absolute world/pixel
  position, not shape-relative, so a mirrored marker face just continues the pattern (this is
  inherent to the shared-shader architecture, not something an editor-side raster trick could fix
  without also diverging from the real in-game render — investigated and rejected, see `DEVLOG.md`
  2026-07-03 (8)). **Is mirrored exactly**: a slave edge's hand-drawn sketchy wobble
  (`EdgeData.mirror_of` links it to its master edge; `CanvasView`/`SvgExporter` render/export its
  wobble as the master's own computed stroke points, reflected, rather than an independently-seeded
  one — see "Hand-drawn (sketchy) border lines" below).
- **Curved edges (quadratic/cubic bezier) — bending is Curve mode's job only, never Edge mode's.** Reverses the old "straight lines only" deferral. An edge's `cp1`/`cp2` are fractional **offsets** (not positions) so a curve rides along for free when its vertices move/mirror — see Domain model above. **Curve mode** (toolbar/`5`) is the sole interaction path: shows the hovered/selected edge's handle(s) (a single chord-midpoint handle for QUAD, both endpoint-anchored handles for CUBIC — a fresh edge's offset is zero, so it's invisible until dragged), press-on-handle bends/drags it (lazy-undo, `EditTool._drag_handle`/`_try_grab_handle`), press elsewhere on the chord selects without moving the body, right-click straightens (`curve = STRAIGHT`, data kept in case you cycle back), and `C` cycles STRAIGHT→QUAD→CUBIC on the lone selected edge (`EditTool.cycle_curve_kind`). **Edge mode never shows or grabs a handle** — pressing anywhere on an edge there, including the old handle's exact spot, just selects/moves the edge body like any other point on the chord; switch to Curve mode to bend it. One Settings-backed grid-snap toggle (`ToolContext.curve_snap`) applies to the handle drag. Faces bow their fill to match a curved boundary (`AssetDocument.curved_faces`, Settings-seeded default + per-doc override, SettingsDialog checkbox) — **on by default** so a bowed edge never looks clipped by a flat fill; toggle off for the old flat-polygon-fill behavior.
- **Add tool's shape switches by double-press-`A` (cycle) or right-click on the Add button (`ShapePickerPopup`).** Mirrors Paint's GG-double-press pattern (`editor_shell._add_key`/`_last_a_ms`). `AddShapeTool` stays a pure tool (no `Settings` access) — the shell persists the active shape (`SettingsKeys.EDITOR_ADD_SHAPE`) and morphs the toolbar glyph on `shape_type_changed`.
- **Project file = source of truth; SVG = export artifact.** `.svgart` (JSON) preserves exact topology + layers for lossless re-edit; `SvgExporter` writes flat `.svg`/curved `<path>` for game. `AssetDocument.FORMAT_VERSION` is 14 (curve fields + `curved_faces` + edge `style` + multi-preview states + `FaceData.gradient` + `mirror_on` + border dash/cap/join/multi-line fields + multi-canvas + per-entity `Palette`/`FaceData.palette_color_id` — see "Multi-canvas assets + variant outputs" / "Per-entity Palette" below); loading an older file is automatic — missing keys default to straight/flat/unlinked/null via plain `.get(...)` fallbacks, no explicit migration code needed. The one exception is the v12 canvases shape: a flat pre-v12 file is structurally different (no `canvases` wrapper), so `AssetDocument.from_json` has exactly one real conditional (`d.has("canvases")`) rather than a per-key default — a v12/v13 file's now-dropped `outputs`/`next_output_id` keys are simply never read, no migration needed for those — see that section for why the canvases-shape branch is the deliberate exception to the rule.
- **No "Save" button — the app autosaves.** A new/opened doc always has a `_current_path` (a fresh doc gets the first free `untitled[-N].svgart` in the projects dir, assigned but not written until the first edit). Every model/setting change marks `_dirty` and (re)starts a one-shot debounce `Timer` (`AUTOSAVE_DELAY_SEC`); on timeout it writes via `DocumentIO.save` if still dirty. `editor_shell._save()` (Ctrl+S, no button) just forces that pending write now. Swapping the doc (`New`/`Open`) flushes the outgoing doc first; `NOTIFICATION_WM_CLOSE_REQUEST` (with `set_auto_accept_quit(false)`) flushes before the window actually closes. `Save As` still opens a `FileDialog` — it's "save a copy under a new name/location," not "save," and is the only way to rename the project file.
- **Vertices stay integer grid coords** — only curve control handles are fractional (deferred sub-cell *vertex* coords still apply, see `TODO.md`).
- **Paint = vector fill, not raster.** Paint tool recolors face's fill or edge's stroke from current color. No bitmap layers / brush engine.
- **Export target = stronghold's assets folder** (configurable via `export/target_dir`, default `stronghold/assets`). Godot auto-imports `.svg` → `CompressedTexture2D`. Editor never builds stronghold.
- **Reference image = embedded tracing guide, never exported.** `AssetDocument.reference` (pasted via Ctrl+V) is an embedded base64 PNG with a *fractional*-cell placement rect (unlike the integer-grid art) — `SvgExporter` only walks faces/edges so it's excluded by construction.
- **Shortcuts = data-driven `ShortcutMap`, persisted via `Settings`, NOT Godot InputMap.** Every keyboard action is a StringName id in `ShortcutActions` (defaults/labels/order); `ShortcutMap` maps id → list of combos (a combo = `int` keycode `| KEY_MASK_*`, rendered/parsed via `OS.get_keycode_string`/`find_keycode_from_string`). `editor_shell._unhandled_key_input` resolves the key → id → Callable (`_build_dispatch`). User-rebindable in `ShortcutsDialog` (gear button at the foot of the docked tool column); override-only persistence in `SettingsKeys.SECTION_INPUT`. Pure + unit-tested.
- **Testing = our own in-repo runner** (copied from IDE) — no third-party deps; runs as scene so autoloads live.
- **Texturized colors = marker colors, matched by a shared game shader — not SVG metadata.** The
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
  perlin/voronoi noise are deferred (see `TODO.md`), the v1 `value_noise` type is a simpler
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
  Settings-configured path). Feature-complete end to end — see `DEVLOG.md` 2026-06-27 (phases 1-3)
  and 2026-06-27 (ribbon workspace switch) and `TODO.md` for the remaining polish-tier follow-ups
  (flat/marker collision warning, perlin/voronoi nodes, node-layout persistence).
- **Border styles = a named library, reference-linked from edges — not a one-shot preset.** Modeled
  directly on Texturized colors (game-wide library + dock + live link). `EdgeData.style` (-1:
  unlinked) is the link; `stroke`/`width`/`roughness`/`bowing`/`sketch_passes`/`dash_length`/
  `dash_gap`/`cap`/`join`/`line_count`/`line_gap` are always the resolved cache, so rendering/export
  read them unchanged. A face/shape's "border" is its boundary edges' style — no separate per-face
  field, since the shared-vertex model already means adjacent faces share an edge and its border
  (`TopologyOps.boundary_edge_ids` maps a face → its edges). Applying a style to a selection
  (`BorderApplySession`, mirrors `RecolorSession`) sets `style` and copies all of the style's
  resolved fields onto every targeted edge as one undo step. Editing a style itself
  (`ColorEditPopup.edit_border`, opened via the Borders dock's double-click or middle-clicking a
  styled edge) is library-level, not a document undo step (same as a texture recipe re-bake) — it
  re-resolves the new fields onto every edge linking to that style (`BorderStylesController
  ._resolve_to_edges`), live during the popup's drag-preview and landed on commit. An edge with
  `style == -1` (e.g. loaded from a pre-this-feature document) falls back to the old plain
  color-only recolor on middle-click — there's no style definition to live-edit. The library is
  **game-wide**, not per-document (`BorderStyleLibraryIO`'s own `border_styles.json`,
  Settings-configured path), and always seeds one default style (`seed_default_if_empty`) so
  there's something to paint with. See `DEVLOG.md` 2026-06-29. **Deleting a style lives on the
  editor popup, not the dock row** (`ColorEditPopup`'s "Delete style" button, `border_delete_requested`
  → `BorderStylesController._on_delete_from_popup` → the existing `_on_delete_requested` unlink-then-
  remove logic, unchanged). `BordersPanel._Row` originally had its own hover-reveal ✕ (a real
  overlapping `Button` toggling `.visible`) — reproducibly flickered and ate clicks, because
  changing `.visible` on a child that occludes the cursor mid-hover retriggers Godot's
  topmost-control recompute, ping-ponging `mouse_entered`/`mouse_exited` on the row forever. First
  fix attempt (fade via `modulate.a` instead of `.visible`, since alpha doesn't affect hit-testing)
  killed the flicker but the user still found it unreliable in practice, so the button was removed
  from the row entirely rather than debugged further — delete now only reachable from inside the
  style editor popup (already a deliberate, double-click-to-open surface, so no accidental-click
  guard/two-click-confirm is needed there, unlike the old row). If a future dock-row hover-delete is
  ever added again, follow `PanelRow`'s pattern (`ui/panel_row.gd`, used by `LayersPanel`/
  `FileSystemPanel`) — a hand-drawn glyph + manual `Rect2.has_point` hit-test in `_gui_input`, no
  overlapping `Control` at all — rather than a real overlapping `Button`.
- **Textured Borders = dash/cap/join/multi-line strokes on edges.** Closes the "dashed/dotted
  strokes" item `BorderStyle` was left extensible for. Two pure geometry modules, both
  zero-dependency like `SketchStroke` (`features/dash_splitter.gd` / `features/stroke_ribbon.gd`):
  `DashSplitter.split(base, dash_length, dash_gap)` walks a polyline by cumulative arc length into
  "on"/"off" runs (0/0 = solid, unchanged fast path); `StrokeRibbon` turns a centerline into either
  a cheap per-point-normal `offset()` (the `line_count` multi-line/double-stroke fan-out) or a
  fillable `build_polygon(base, width, cap, join)` — two offset side rails + join geometry at
  interior bends (`Join.MITER` falls back to `Join.BEVEL` past `MITER_LIMIT` or on a near-180°
  reversal) + cap geometry at both ends (`Cap.BUTT`/`ROUND`/`SQUARE`). `CanvasView
  ._edge_needs_ribbon(e)` (dashed or multi-line) gates the more expensive ribbon draw path
  (`_draw_ribbon_edge`) — every pre-existing document/style (solid, single-line) keeps the exact
  old fast path (`draw_line`/sketchy loop), zero behavior change. Once in the ribbon path, cap/join
  render as a real filled polygon (`build_polygon`), not a plain `draw_polyline` — cap/join have no
  visual meaning on a bare polyline (Godot's own line draw has no cap/join control), so this is the
  only place they're actually visible; `BordersPanel`'s row preview and `ColorEditPopup`'s
  `_StylePreview` mirror this exactly, so a Cap/Join choice always shows *somewhere* in-app, not
  only in the exported SVG. Export mirrors the geometry: `SvgExporter._ribbon_edge_svg` walks the
  identical `SketchStroke.passes → StrokeRibbon.offset ×line_count → DashSplitter.split` sequence
  and emits one plain stroked `<path>` per "on" run (`stroke-linecap` set from `e.cap`; no
  `stroke-linejoin`/`stroke-dasharray` attribute — dashing is real split geometry, not a CSS
  dasharray). Deferred (see `TODO.md`): a solid (non-dashed/non-multi-line) curved or sketchy edge
  with a non-default `join` exports correctly but won't visibly change in the live canvas preview
  (the ribbon path isn't triggered for join alone — only dash/multi-line trigger it); cross-edge
  corner joins (two separate `EdgeData` records meeting at a shared vertex are never fused into one
  ribbon); only a 2-number `(dash_length, dash_gap)` pair is modeled, not SVG's full
  arbitrary-dash-array generality. See `DEVLOG.md` 2026-07-04 (3). **Procedural texture patterns on
  borders (reusing Texturized colors' marker-color-match pipeline) shipped in that same entry, then
  were removed the same day** (2026-07-04 (5)) — a border becoming texturable purely because its
  resolved `stroke` color happened to match a registered `TextureLibrary` marker, with a
  texture-recipe swatch row in `ColorEditPopup`'s border editor to pick one, turned out to be more
  surface area than the feature was worth: an extra picker row nobody asked for twice, plus the
  fixed-width popup's `ScrollContainer` picking up a spurious horizontal scrollbar once that row's
  swatches overflowed it. `CanvasView._edge_needs_ribbon`/`_draw_ribbon_edge` and
  `SvgExporter._edge_svg`/`_ribbon_edge_svg` no longer reference `TextureLibrary`/`TextureRecipe` at
  all for edges (`SvgExporter.to_svg`/`SvgWriter.write` dropped their now-dead `texture_library`
  param entirely); textured *faces* are a separate, unaffected feature (still `TextureLibrary`/
  `TextureBaker`, see "Texturized colors" above) — only the edge/border linkage was cut.
- **Color popup = middle-click, anchored at the click — not a keyboard gesture, not screen-
  centered.** Reversed the original "double-tap G opens the color picker" (GG) design: middle-click
  is a direct, tool-independent gesture (`CanvasView.middle_clicked(at)`, `ui/canvas_view.gd` —
  middle button press+release with movement under `MIDDLE_CLICK_MOVE_TOL` counts as a click, over
  it counts as the existing pan-drag; no change to panning itself) routed by `EditorShell
  ._on_canvas_middle_clicked` to whichever popup fits what's directly under the cursor (click-
  target, not the current selection — works the same in every tool, not just Paint/Gradient): a
  gradient stop opens its single-RGBA popup, a border-styled edge opens the border-style editor, any
  other face/edge opens a single-entity `RecolorSession`, and empty space falls back to the current
  paint color (`ToolBar.open_color_picker`). `ColorEditPopup.edit`/`edit_border` both take an optional
  `at: Vector2` (default sentinel `(-1,-1)` = old centered behavior, still used by the non-canvas
  triggers — Borders dock's ✎, "New style…") and anchor the popup there instead
  (`_popup_sized`), clamped to the screen. GG itself isn't gone — the same double-tap-Paint idiom
  now lands on **Gradient** instead (`_paint_key`'s double-tap branch calls `_on_toolbar
  (_gradient_btn_for_kind())`, landing on whichever of Linear/Radial was last used rather than
  always resetting to Linear) rather than opening a picker. See `DEVLOG.md` 2026-07-02.
- **Gradient fills = per-face inline `FaceGradient`, no shared library — unlike Border styles/
  Texturized colors.** Faces-only (v1); geometry is inherently per-shape, so there's nothing to
  usefully share across faces the way a named `BorderStyle`/`TextureRecipe` is (edge-stroke
  gradients deferred, see `TODO.md`). Mirrors how flat-color paint already works — the toolbar's
  swatch is just "current color," no named-swatch list — rather than the game-wide-library pattern.
  **The template is live, not a frozen default**: `ToolContext.sync_gradient_template(fg)` clones
  `fg.kind`/`.stops` into `ctx.gradient` and emits `gradient_template_changed`, called from every
  place a gradient face's *stops* actually change post-commit — `PaintTool.on_secondary` (right-
  click remove), `PaintTool.on_released`'s `STOP` branch (drag/insert commit), and
  `GradientEditSession.commit()` (popup-driven stop-color edit) — so the template always reflects
  whatever gradient the user most recently touched, not just the coded white→transparent default.
  Axis-only handle drags are excluded (no stop content changes). `editor_shell` persists it
  (`SettingsKeys.UI_GRADIENT_TEMPLATE`, a `Dictionary` of `FaceGradient.to_json()`) and rebakes two
  small preview textures (`GradientBaker.get_preview_texture(fg, kind_override)` — same bake logic
  as `get_texture`, refactored into a shared `_bake()`, cached per kind instead of per face id)
  pushed to the toolbar's Linear/Radial swatches (`ToolBar.set_gradient_preview`, read-only
  `TextureRect`s beside each button, no click interaction — unlike the flat-color swatch, a
  gradient's multiple stops don't fit a single click-to-edit gesture). Deliberately not hooked into
  the generic `_after_model_change()` (fires on every edit app-wide); the dedicated signal only
  fires when the template itself changed. `p0`/`p1`
  are **absolute** fractional grid-space points (like `ReferenceImage.rect` — "a guide, not art
  geometry"), not vertex-relative offsets like `EdgeData.cp1`/`cp2`: a fill gradient's axis has no
  natural anchor vertex, so dragging the face's vertices does not re-fit it (Illustrator-like).
  Rendered via a native `Gradient`/`GradientTexture2D` (`GradientBaker`, cached by content hash) —
  no shader/SubViewport bake pipeline needed, unlike Texturized colors' procedural recipes, since
  `GradientTexture2D` builds its own N-stop image natively. `FaceGradient.uv_for`'s RADIAL branch
  preserves the full 2D offset direction from `p0` (not just distance) — a genuine affine function
  of world position within the radius, which `CanvasView`'s per-vertex-only UV computation (fed to
  `draw_colored_polygon`, which linearly interpolates across triangle interiors) reconstructs
  *exactly* everywhere, letting the GPU's per-pixel sample of the already-correct 2D
  radially-symmetric baked texture show a real circular falloff. A first cut collapsed direction to
  a fixed ray (only distance, like `axis_t` — a genuinely 1D concept used for scalar stop
  placement, unaffected by this): nonlinear, so per-vertex interpolation reconstructed it only at
  the vertices themselves, and since the default radius (half the bbox width) is smaller than most
  shapes' corner distance, every vertex clamped to the same outer-stop color — a radial gradient
  rendered as a flat fill with no visible center at all. Exported as a real SVG
  `<linearGradient>`/`<radialGradient>` in one `<defs>` block + `fill="url(#gradN)"`
  (`SvgExporter._gradient_defs`, omitted entirely with no gradients) — **not** the marker-color +
  shared-shader trick, since (unlike procedural noise patterns) a gradient is natively expressible
  in the SVG spec, and Godot's thorvg importer rasterizes `<linearGradient>`/`<radialGradient>`
  correctly at game asset import time. **All of a gradient face's editing is `PaintTool`'s job, not
  a 6th `EditTool` mode** — a gradient axis/stops are a paint concern (same category as flat fill,
  already entirely outside `EditTool`), Figma-style direct manipulation instead of a popup stop-list
  editor (reversed a first-cut popup-based design this same day — see `DEVLOG.md`). Gradient painting
  is its own dedicated pair of **Gradient Linear**/**Gradient Radial** toolbar tools (default keys
  `U`/`Shift+U`), separate from flat **Paint** — both buttons route to the same shared `PaintTool`
  instance (`ToolController.Id.PAINT`/`.GRADIENT` force
  `ctx.paint_mode` on every switch), and all gradient handle/stop interaction is gated on that mode:
  the flat tool never shows or grabs a gradient face's handles, even one it's hovering/clicking,
  full stop. Both hide shape vertices like Face edit-mode already does (`editor_shell._refresh_tool_ui`'s
  `hide_vertices` check, broadened from Face-mode-only) — painting was showing them, which read as a
  topology-editing affordance neither tool actually offers. `activate()` shows handles immediately on switching to the Gradient tool over an
  already-selected gradient face, without waiting for a hover event. Dragging the `p0`/`p1` axis
  handle repositions the whole axis (mirrors `EditTool`'s Curve-mode handle state) — `p0` (origin)
  draws as a circle, `p1` (direction+radius) as a square, mirroring how Figma's own on-canvas
  gradient handles differentiate the two roles; dragging an existing stop marker (drawn as a
  diamond, the nearest one to the cursor gets an accent outline as a hover cue) changes its offset
  along the axis; clicking a stop with **no** drag, or middle-clicking it (`EditorShell
  ._on_canvas_middle_clicked` hit-testing the stop directly, tool-independent — see "Color popup =
  middle-click" below), emits `PaintTool.stop_color_edit_requested`/routes straight to
  `_begin_stop_color_edit` for the shell to open a `ColorEditPopup.edit` popup anchored at the
  click for just that one stop's RGBA (routed through
  `GradientEditSession`, mirroring `RecolorSession`'s live-preview/commit/cancel shape, but touching
  only that stop's color — axis geometry is never part of a popup session); clicking empty space on
  the axis line inserts a stop there (color interpolated via `Gradient.sample(t)`) and immediately
  starts dragging it, one undo
  step regardless of further movement, mirroring `EditTool`'s Vertex-mode "press edge → insert
  vertex, drag it" gesture; right-click a stop marker removes it (mirrors right-click-dissolve-
  vertex/right-click-straighten-curve elsewhere in this app), no-op below 2 stops. Grabbing a stop
  vs. the axis handle vs. "empty space" is disambiguated by `Picker.nearest_gradient_stop`/
  `nearest_gradient_handle`/`gradient_axis_hit` (all scoped to one face) — a stop's screen position
  is nudged `Picker.GRADIENT_STOP_OFFSET_PX` (20px) perpendicular off the raw axis line
  (`gradient_stop_screen_points`) so a stop sitting at the common default offset 0.0/1.0 never
  hit-test-collides with the `p0`/`p1` handle, which would otherwise be permanently ungrabbable —
  this offset must stay comfortably bigger than `CanvasView.GRADIENT_PICK_TOL` (14px, gradient
  interactions get their own more generous tolerance than the shared `PICK_TOL` since handles were
  too fiddly to land a click on), or the nudged stop's own hit-test circle reaches back and
  swallows clicks meant for the raw axis point. Click-vs-drag on a stop is told apart the same way
  `EditTool` tells a plain click from a vertex move (comparing the press cell to the current cell)
  rather than a pixel-distance threshold, since `CanvasView`'s `pointer_dragged` fires on every
  motion event, not gated on the cell changing. There's no popup for the "current gradient" paint
  template's stops either — a fresh gradient brush always starts from the coded default (white →
  transparent white) and gets customized on-canvas per-face after painting; kind selection is just
  clicking the Linear or Radial toolbar button (not `Settings`-persisted across restarts — see
  `TODO.md`) — which brush is active is the Paint/Gradient toolbar buttons' job now.
  `FaceStore.set_fill` clears any gradient it overwrites — flat paint always fully replaces one.
- **Hand-drawn ("sketchy") border lines are geometric, not a shader.** `BorderStyle` carries
  `roughness`/`bowing`/`sketch_passes`; pure `features/sketch_stroke.gd` (`SketchStroke.passes`)
  perturbs a base world/grid-cell polyline — a straight chord, or an already-sampled curve via
  `EdgeData.sample` — into 1+ wobbled polylines, seeded by edge id so a redraw never "swims" and a
  style's look is reproducible. `CanvasView._draw_sketchy_edge` and
  `SvgExporter._sketchy_edge_svg` both call it over the *same* base points (the latter via a shared
  `_edge_world_points`-style helper) so on-screen preview and the exported `<path>` (multi-subpath,
  one per pass) match exactly; because it's plain perturbed geometry rather than SVG metadata, it
  survives Godot's thorvg rasterization into the game texture like any other stroke. Face *fills*
  stay smooth — only edge strokes go sketchy. See `DEVLOG.md` 2026-06-29. **Mirror mode's slave edge
  is the exception to "seeded by edge id"**: `EdgeData.mirror_of` (see Standing decisions "Mirror
  mode") makes it render the master's own computed wobble, reflected, instead of an independently
  seeded one — see `DEVLOG.md` 2026-07-03 (8).
- **Every docked panel is collapsible (`DockSection`); Textures and Preview keep dedicated
  columns.** Draw workspace columns: Files | tool column | canvas | right dock (Layers / Paint /
  Borders / Reference sections) | Textures | Preview. A first cut (2026-07-02) folded Textures +
  Preview into the right dock too; user preferred them as their own columns (they want the width
  for thumbnails/preview frames) — so each is a whole-column `DockSection` that minimizes to its
  header strip instead (2026-07-03). `DockSection` = divider + ▸/▾ header, expanded state
  Settings-persisted per section title; Reference and Borders default collapsed. `DockSection
  .set_subtitle(text)` appends "— text" to the header without touching collapse state — Borders'
  section uses it to show the active style name (`BordersPanel.active_name_changed`, wired in
  `editor_shell._build_draw_view`); `BordersPanel` used to hand-roll its own accordion header for
  this exact purpose before `set_subtitle` existed, which is what motivated adding it — every
  right-dock section is now a plain content Control wrapped in `DockSection`, no exceptions.
  Offscreen work backing a hidden section is skipped and caught up on expand (`_request_preview`
  guards on `is_visible_in_tree`).
- **The shell delegates whole feature clusters to coordinator Nodes it holds** (`TextureWorkspace`,
  `BorderStylesController`) rather than absorbing their handlers — same downward-calls/upward-signals
  rule as tools/panels. Each coordinator owns its game-wide library, its `Autosaver`, and its UI
  wiring; the shell only routes cross-feature concerns (view switch, canvas repaint, doc dirty).
  Feature-specific popups are per-coordinator instances (border editing has its own
  `ColorEditPopup`), so shared-popup signal demuxing via sentinel fields is gone — don't reintroduce it.
- **Multi-canvas assets — one project file holds every variant, not a separate `.svgart`/`.svg`
  pair per variant; a canvas's own name IS its export identity, no separate Output/Transform
  layer.** The real need: one entity (a creature, a piece of furniture) has several visual variants
  driven by real-time game status (facing, damage state, equip state, ...) — each variant is its
  own complete, independently hand-drawn canvas, never assembled or derived from another. Went
  through two narrower designs first, both cut the same day the user actually tried them (see
  `DEVLOG.md`): a first cut modeled equip states as baked Composite outputs merging multiple
  canvases; a second cut kept a separate `ExportOutput`/`CanvasTransform` layer letting one canvas
  export as several rotated/flipped variants. Both rejected on the same grounds — a mechanical
  transform is never sufficient, the artist always draws the new form fresh, so there is no
  scenario where an Output-as-distinct-from-Canvas indirection earns its complexity. `AssetDocument`
  restructured from owning exactly one topology to owning a collection of `DocumentCanvas` "parts"
  (see Domain model above), each exported directly via `CanvasExporter` as its own `<canvas.name>
  .svg`. **Zero call-site changes needed app-wide**: `AssetDocument`'s `vertices`/`edges`/`faces`/
  `layers`/`reference`/`canvas_cells`/`px_per_cell`/`curved_faces`/`mirror_on`/`preview_states` all
  became computed properties forwarding to whichever `DocumentCanvas` is active (`active_canvas_id`)
  — every one of the ~290 pre-existing call sites across `features/`/`ui/`/`main/` keeps compiling
  and editing exactly as if there were still only one canvas. Canvases are referenced **by stable
  id, never array index** (same reason `LayerStore` separates id from z-order). `CanvasExporter
  .export_all()` wraps each canvas via `AssetDocument.wrap_canvas` — **`SvgExporter`/`SvgWriter`
  needed zero changes**, since the wrapped canvas presents exactly the interface they already read;
  a single unnamed canvas (the common non-variant case) exports as the *document's* own name, not a
  placeholder, so a plain single-asset project behaves exactly like the old one-document-one-`.svg`
  export with zero authoring required. Migration: `AssetDocument.from_json` has exactly **one** real
  conditional (`d.has("canvases")`) — the one deliberate exception to the "no explicit migration
  code, just `.get()` fallbacks" rule, since a flat-vs-nested shape change genuinely isn't
  expressible as a per-key default; a legacy flat file is fed straight into `DocumentCanvas
  .from_json` (a near-verbatim relocation of the old flat `AssetDocument.from_json` body, so it
  still tolerates every older sub-version's missing keys unchanged) as canvas id 0. A v12/v13 file's
  now-dropped `outputs`/`next_output_id` keys are simply never read — nothing to migrate, the layer
  they described is gone. UI (`VariantsPanel`, "Variants" dock, see `ui/` above) is deliberately minimal-viable — a
  power-user authoring feature, not the primary daily workflow for the common single-canvas/
  no-variants case.
- **Per-entity Palette — named colors (+ a curated texture/border-style shortlist) shared across
  every canvas of one entity, so editing one definition updates every variant using it.** The
  companion half of the point above: what should actually carry over between an entity's variants
  isn't merged geometry, it's shared paint. Textures and Border styles already had this property
  (game-wide libraries + an id link with a resolved-cache convention — see "Texturized colors" /
  "Border styles"); the gap was **Colors** — `FaceData.fill` was always a raw baked-in value, no
  indirection. `documents/palette.gd` (`Palette`, mirrors `BorderStyleLibrary`'s id-keyed-collection
  idiom) lives on `AssetDocument` itself — per-entity, not its own game-wide IO file, since a
  palette's colors are specific to *this* entity's look, unlike Textures/Borders which are shared
  game-wide — holding named `ColorEntry{id,name,color}` slots plus `texture_recipe_ids`/
  `border_style_ids` (a curated shortlist into the existing game-wide libraries, a display filter,
  not a new library). `FaceData.palette_color_id` (-1: unlinked) links a face's fill to an entry,
  same resolved-cache convention as `EdgeData.style`; `FaceStore.link_palette_color`/
  `unlink_palette_color` mirror `set_fill`/`clear_gradient`. `AssetDocument.set_palette_color(id,
  color)` is the one genuinely new behavior — it walks **every canvas**, not just the active one,
  re-resolving `fill` on every face linked to that entry, which is the whole point: edit the entity's
  palette once, every variant (every `DocumentCanvas`) using that color updates together.
  `remove_palette_color` unlinks (not deletes) every referencing face first, keeping its last
  resolved `fill` — mirrors `BorderStylesController`'s detach-then-remove order for a deleted style.
  `ToolContext.palette_color` (-1: none) is the currently-selected named color new flat paints link
  to (`PaintTool`'s flat-fill branch calls `FaceStore.link_palette_color` instead of `set_fill` when
  it's set); picking a raw color from the toolbar swatch clears it back to -1 (a manual color pick
  severs the palette link). `ui/palette_panel.gd` (`PalettePanel`) mirrors `BordersPanel`'s row-list
  shape (row click = set active + apply to selection) but skips its popup-editor override — a
  palette entry only has name+color, so a dedicated swatch hit-rect (same idiom as `LayersPanel
  ._Row`'s eye/lock rects) opens the shared `ColorEditPopup` directly, with live-preview-while-
  dragging re-resolving cross-canvas on every tick (a third `_editing_palette_color_id` sentinel
  alongside the shell's existing gradient-stop/layer-tag ones demuxes `_color_popup`'s shared
  commit/cancel signals). Lives in the Textures/Borders dock column (`textures_vb`) — the same
  *kind* of thing as those two, just per-document instead of game-wide. The curated texture/border
  shortlist's own UI (a checklist filtering `TexturePanel`/`BordersPanel` to just the entries this
  entity uses) is a deferred fast-follow, not blocking — see `TODO.md`.
- **Variant tags — a curated, project-wide key/value vocabulary, so the game can pick the right
  exported SVG for an entity's real-time state** (facing, equip, damage...). Unlike Palette
  (per-entity, lives on `AssetDocument`), the vocabulary itself is game-wide — mirrors Textures/
  Border styles (`documents/tag_schema.gd` (`TagSchema`), `TagSchemaIO`'s own `tag_schema.json`,
  `main/tag_schema_controller.gd` (`TagSchemaController`) + its own `Autosaver`), because the *set
  of possible facings/equip states* is shared across every asset, unlike a palette's colors which
  are specific to one entity's look. Tags are assigned at **two levels of one file**, not just the
  variant: `AssetDocument.tags` (file-wide defaults — "this whole asset is a `category:creature`")
  and each `DocumentCanvas`'s own `tags` (per-variant specifics driven by runtime state — "this
  facing is `facing:north`"), both `Dictionary` (String -> String) — a key links to the schema by
  plain string match, not id — the vocabulary is small/human-curated, and the key needs to travel
  verbatim into the export manifest anyway. A canvas's own tag value overrides the file-wide one on
  a shared key (`CanvasExporter.export_all`'s merge, `doc.tags.duplicate(); merge(c.tags, true)`); a
  canvas that never sets a key simply inherits the file-wide value. This two-level split (not just
  per-variant) was added same-day after the first cut shipped variant-only tags and the user
  clarified their original ask already meant both levels — "set to each file art and optionally to
  each variant." `TagAssignPopup` (`ui/tag_assign_popup.gd`) is reused for both: opened from a
  `VariantsPanel` row's tag glyph for one canvas's own tags (passed the file's `AssetDocument.tags`
  as `inherited_tags`, so an unset key's value pill shows what's inherited instead of nothing being
  selected — see the "Tags Redesign direction 1a" addendum below for the pill-picker mechanics), or
  from a pinned "File" row at the top of the Variants list (same `_Row` control as a variant row,
  just no rename/delete — see `PanelRow._show_trash()`) for `AssetDocument.tags` itself (no
  `inherited_tags` — nothing sits above the file level). `AssetDocument.FORMAT_VERSION` bumped
  14->15 for the per-variant field, then 15->16 for the file-wide one, both plain `.get()`-fallback
  defaults `{}`, no migration needed. Removing/renaming a schema key or value doesn't touch the
  document directly —
  `TagSchemaController` never holds a document reference at all, unlike `BorderStylesController` —
  it only emits `key_removed`/`key_renamed`/`value_removed`, and the shell cascades into
  `AssetDocument.strip_tag_key`/`strip_tag_value`/`rename_tag_key` (mirrors
  `set_palette_color`/`remove_palette_color`'s cross-canvas walk, and now also strip/migrate the
  file-wide `AssetDocument.tags` alongside every canvas's own). Schema management
  (`ui/tags_panel.gd`, `TagsPanel` — a docked list, no "active" concept unlike Borders/Textures
  since nothing is "painted with" a tag; key rename is the row's own inline `PanelRow` rename, not
  a popup field — a key's *values* are `TagKeyEditPopup`'s whole job) is a deliberately separate
  surface from per-variant assignment (`ui/tag_assign_popup.gd`'s `TagAssignPopup`, opened from a
  small tag-glyph on a `VariantsPanel` row, read-only over the schema) — same split as
  Borders/Textures keeping their dock apart from their apply/paint-with action, rejected a single
  combined popup for the same reason the Textured-Borders texture-swatch-in-`ColorEditPopup`
  experiment was cut same-day (2026-07-04): more surface area than the feature needs. A
  `VariantsPanel` row's tag summary is never folded into `_name`/rename — the row's `_name` must
  stay the bare variant name, since `PanelRow`'s inline rename reads/writes `_name` directly and
  folding a tag summary into it would corrupt the actual name on the next rename; the full summary
  is still in the row's tooltip, alongside an always-visible inline `key:value, key:value` chip
  (see the UX-redesign paragraph below for why tooltip-only wasn't enough). Export:
  `CanvasExporter.export_all` writes a `variants.json`
  (`documents/variant_manifest.gd`, `{"version":1,"variants":{"<name>.svg": {...effective tags}}}`)
  directly inside its existing per-canvas loop (reuses the filename it already computed, no
  separate pass), one entry per canvas whose *merged* (file-wide + own) tags are non-empty —
  entirely skipped when that merge is empty for every canvas, zero behavior change for untagged
  projects. Tag
  assignment/removal-cascade are metadata edits, not undo steps — same treatment as canvas rename/
  layer visibility — but do explicitly mark the document's `Autosaver` dirty directly
  (`_doc_saver.mark_dirty()`), the same way `_on_grid_cells_changed`/`_on_curved_faces_changed` do
  for non-undo document-field edits: plain `doc.emit_changed()` alone only triggers `CanvasView`'s
  redraw (`ui/canvas_view.gd`'s `_doc.changed.connect(queue_redraw)` is the *only* listener), not
  autosave — confirmed while building this feature, see `DEVLOG.md` 2026-07-06.
  **UX redesign (2026-07-07)** closed three gaps found by re-reading the feature end to end:
  (1) *Discoverability* — `TagsPanel`'s `DockSection` moved out of the Textures column into
  `right_vb`, directly under Variants (was a totally different dock column from where assignment
  actually happens), and now defaults expanded (was collapsed); `VariantsPanel` row's tag-glyph dot
  now always draws (hollow when untagged, filled once tagged) instead of only when already tagged,
  so the click target reads as an affordance instead of being invisible on an untagged row — same
  "always draw, vary the fill" idiom `PalettePanel`'s swatch already used. (2) *Assignment speed* —
  `TagAssignPopup` gained one narrow bridge: each key's dropdown carries a trailing "+ New value…"
  sentinel that swaps to an inline `LineEdit`, committing via `TagSchemaController
  .add_value_for_key` and a new `refresh()` (rebuilds rows without repositioning the popup) —
  closes the old 4-popup round trip for a never-before-used value, without merging schema
  management into the assign popup (that combination stays rejected, same grounds as the
  Textured-Borders experiment above). Bulk/multi-canvas assignment stayed deliberately out of
  scope — `VariantsPanel` has no multi-select machinery to build on, and the new bridge already
  kills the dominant real case; see `TODO.md` for the deferred shape. (3) *Visibility* — both
  `VariantsPanel` and `TagsPanel` rows now draw inline always-visible summaries (a capped
  `key:value` chip; up to 3 value badges + "+N" overflow, or a dim "no values yet" placeholder)
  instead of tooltip-only, reusing `ThemeProvider.COLOR_KEYCAP_BG`/`COLOR_KEYCAP_TEXT` (the same
  badge idiom as a toolbar shortcut keycap) rather than inventing new theme colors; `PanelRow`
  gained a `_right_reserved_w()` hook so the shared name-ellipsis calculation accounts for a
  subclass's own right-side glyphs (this also fixed a pre-existing overlap bug — `VariantsPanel`'s
  tag-glyph column was never subtracted from the available name width before). Separately, while
  tracing the delete/rename cascades, found renaming a tag **value** was delete-then-re-add only
  (`TagKeyEditPopup` had add+delete, no rename) and `AssetDocument.strip_tag_value` unconditionally
  erases the assignment everywhere it's used — so a value typo fix silently unassigned every
  variant using it, project-wide. Fixed with a real migrating path mirroring key rename exactly:
  `TagSchema.rename_value` + `AssetDocument.rename_tag_value` (migrates matching assignments,
  leaves other values alone) + `TagSchemaController.value_renamed`/`_on_value_rename_requested` +
  inline double-click-to-rename on `TagKeyEditPopup`'s value rows (mirrors `PanelRow
  .begin_rename`'s Enter/blur-commits, Escape-cancels contract, even though those rows are plain
  `HBoxContainer`s, not `PanelRow` itself).
  **Tags Redesign direction "1a" (2026-07-07, same day)**: sourced from a claude.ai/design
  brainstorm doc (`Tags Redesign.dc.html`) sketching three unpicked directions on top of the UX
  redesign above; user picked "1a — Polished." Two more changes, both still UI-only: (1) the
  separate `VariantsPanel` footer "File Tags…" button is gone — the file's own tags are now a
  pinned row at the top of the Variants list, the same `_Row` control as a variant row (`PanelRow`
  gained `_show_trash()`, mirroring `_rename_enabled()`, so this one row can opt out of both).
  (2) `TagAssignPopup` dropped its per-key `OptionButton` for an `HFlowContainer` of flat `Button`
  pills — click a value to assign it, click the assigned one again to clear (replaces the old
  "(none)" entry), a "↺ inherit" link next to any key holding its own override, reusing
  `VariantsPanel`'s own ●/○ marker-glyph idiom for own/inherited pill state. The existing inline
  "+ New value…" bridge moved from an `OptionButton` sentinel to a trailing "+" pill; a new
  "+ New tag type…" row at the bottom (two inline `LineEdit`s: key + optional first value) lets a
  brand-new key be created without leaving the popup (`new_key_requested` →
  `TagSchemaController.add_key_with_value`, mirrors `add_value_for_key`'s shape). Popup content now
  scrolls (`ScrollContainer`, matching the design doc's own `overflow:auto`) since pill rows can
  wrap to more than one line. Directions 1b (merge Tag Types vocabulary into the same panel, with
  per-key usage dots) and 1c (kill the popup, inline accordion per row) were sketched but not
  picked — `TagsPanel` needed no changes for 1a, its value-badge/inline-rename shape already
  matched. See `DEVLOG.md` 2026-07-07 for the full writeup.
- **`SettingsDialog` is the single place preferences are edited** (gear button). Grid default cells / export px-per-cell / canvas zoom base (`CanvasView.set_base_cell_px`, on-screen only — independent of export `px_per_cell`) / export target dir / debug-log toggle / curve-handle grid-snap / curved-faces, plus paint color (seeded into the toolbar's swatch at boot via `ToolBar.set_paint_color`, saved on change) all persist via `Settings`. Grid-cell/px-per-cell/curved-faces edits apply to the **currently open** document too, not just future new docs. Theme/palette colors (`ThemeProvider`) are NOT yet Settings-driven — deferred, see `TODO.md`. Stroke width is no longer a `SettingsDialog` concern — it's a `BorderStyle` property, managed via the Borders dock.
- **Atlas Export — bakes selected Variants across many `.svgart` files into shared atlas pages + a JSON manifest, so the game can render with far fewer drawcalls than one texture per sprite.** Additive, not a replacement for the existing per-canvas `CanvasExporter`/`SvgExporter` SVG export or the runtime `ShaderCodegen.library_shader` marker-substitution shader — both stay exactly as they are for whatever already depends on them. The insight that unblocked the design: the runtime shader and the atlas solve two *orthogonal* problems (procedural-pattern substitution vs. drawcall batching via a shared texture+material), not sequential steps of one pipeline — so Atlas Export instead **bakes every selected canvas fully to real pixels at export time** (`features/canvas_baker.gd` `CanvasBaker`, reusing `GamePreviewRenderer`'s offscreen SubViewport/ShaderMaterial marker-substitution pass, but at the canvas's actual `canvas_cells * px_per_cell` export resolution rather than that renderer's own low-resolution preview-scale convention), so the shipped atlas needs **zero runtime shader** — gradients/borders were already baked via plain SVG rasterization, only Texturized-colors' procedural fills needed this treatment. Packing is a pure shelf/row bin packer (`documents/atlas_packer.gd` `AtlasPacker` — `Item`/`Placement`/`Result`, descending-height sort, each item's own pixel content inset by a small padding+edge-extend gutter to guard against texture-filter bleed at region edges) across one or more **size-capped** pages rather than one monolithic atlas (GPU max texture dimension is a real ceiling — a naive "whole game, one drawcall" reading of "atlas" overclaims; realistically it is one drawcall **per page/material**, still a large win over per-sprite drawcalls). `documents/atlas_writer.gd` `AtlasWriter` composes baked Images into page Images (pure CPU blit) and writes them as PNGs; `documents/atlas_manifest.gd` `AtlasManifest` writes `atlas_manifest.json` — a JSON manifest (not a generated `.gd` script, matching `VariantManifest`/`TextureExport`'s existing JSON precedent), nesting `VariantManifest`'s `{filename: tags}` shape one level deeper (`assets.<name>.variants.<variant>.{tags,page,rect}`) since this spans multiple source files, not one document's own canvases. Two collision guards: an asset-name collision (two different source files resolving to the same name) auto-suffixes and logs rather than silently overwriting; an item whose reserved footprint cannot fit any page at all is skipped (never clipped/overflowed) and reported. `main/atlas_export_coordinator.gd` `AtlasExportCoordinator` is the batch pipeline coordinator (same downward-calls/upward-signals shape as `TextureWorkspace`/`BorderStylesController`) — the **first feature to load multiple `AssetDocument`s at once** (`DocumentIO.open` fresh per selected file, discarded after use), deliberately never touching the shell's active document; `_open_atlas_export()` flushes the pending autosave first in case the active document is among the selection. `ui/atlas_export_dialog.gd` `AtlasExportDialog` is the selection UI (flat file checklist, lazy per-file load only on check, optional per-tag-key filter row, page-size/target-dir footer with a cheap size-only pack estimate) — deliberately minimal-viable, same stance as `VariantsPanel`/`TagAssignPopup`. Reachable via the toolbar's gear "More" menu (`ToolBar.MoreMenu.ATLAS_EXPORT`), alongside Canvas Size and Keyboard Shortcuts.
- **Mosaic Tiles — a repeating tileable chunk authored as a small per-cell control-data grid, rendered by one shared runtime shader that generates real deformed shapes (not just recolors pixels).** Every prior shader (`ShaderCodegen.library_shader`) only ever *recolors* pixels that are already fully shaped by SVG rasterization; this is a different render family where the shader itself draws the shape. Design settled via user Q&A before building (see the "Mosaic Tiles" plan this was built from): **repeating chunk** (like a terrain tile the game's TileMap repeats), not a whole-map canvas — keeps this app's "isolated piece, game assembles the world" split intact; **cross-cell blob/overlap** (metaball-style, a shape can bleed into neighboring cells) over clipped-to-own-cell; **per-pixel params encoded in the control texture's own color channels** (not baked shader constants) — one shared shader, unlimited authored variety; **runtime-mutable** — the game rewrites cells live (damage/growth/erosion), so this app's job stops at authoring the *initial* content + the shared shader + documenting the exact encoding (`mosaic_registry.json`'s `encoding` block) so the game's own write code stays byte-compatible — mirrors how Textures/Border styles are game-wide libraries the game consumes independently; this app never runs the game.

  **Encoding** is two RGBA8 texels per cell (`MosaicCell.encode_shape_texel`/`encode_color_texel`): the shape texel is `{r: shape_id/255, g: size_x, b: size_y, a: rotation}` (`Shape` enum NONE/SQUARE/RECT/CIRCLE; `size_x`/`size_y` are 0..1, scaled by `MosaicCell.MAX_RADIUS_CELLS` (1.5) into an actual grid-cell radius — a deliberate perf guardrail, see below); the color texel is `{r,g,b: flat color}` when unlinked or `{r: recipe_id/255}` when linked to a `TextureLibrary` recipe, disambiguated by its own alpha channel (`< 0.5` flat, `>= 1.0` recipe) — the same "a plain color field is overloaded as a marker" idiom `ShaderCodegen`'s marker-match already uses, just carrying an explicit index instead of a fuzzy color match this time. Every channel is quantized to the nearest 1/255 step on encode so a pure-GDScript round-trip test behaves exactly like round-tripping through a real exported PNG.

  **Rendering is a metaball/signed-distance-field shader**, not a per-texel lookup: `MosaicShaderCodegen.mosaic_shader` (GLSL) and `MosaicSdf` (its GDScript reference, validated first so a shader bug is distinguishable from a math bug) both sample a fixed 3x3 neighborhood of the control texture per fragment, evaluate each neighbor's square/rect/circle SDF in its own rotated cell-local space, and combine via a polynomial `smooth_union` (blended surface = "is this pixel inside any shape") while separately tracking the *hard*-nearest neighbor for which cell's color wins (kept apart so the blob boundary can blend softly while the fill still reads as one shape's flat/recipe color, never an average of two). Integer cell-index wraparound (`% dims`, mirrored in `MosaicGrid.wrapped_cell` for the GDScript side) makes a chunk tile seamlessly at its own edges. **The one real content-side constraint**: a shape's radius must stay within `MAX_RADIUS_CELLS` so the fixed 3x3 neighborhood is always sufficient — an authoring guardrail, not an engine limit, same spirit as `TextureLibrary.MIN_MARKER_DISTANCE`'s margin-over-`EPSILON` check. This is standard SDF-font/blur-shader cost (9 texture fetches + 9 cheap SDF evals per pixel) — cheap on any target GPU, and since the shader has zero per-instance uniforms (same as `library_shader`), many placed chunk instances sharing one unmutated control texture still batch into a single Godot 2D drawcall.

  **`MosaicShaderCodegen` reuses `ShaderCodegen.recipe_function` unchanged** for a cell linked to a texture recipe, rather than duplicating graph->GLSL emission — the shared shader emits every library recipe's function unconditionally (same "emit everything, dispatch by id/color match" convention as `library_shader`) plus an `if (recipe_idx == N)` dispatch chain keyed off the color texel's decoded index. `MosaicBaker` mirrors `TextureBaker`'s offscreen-SubViewport/cached-by-content-hash idiom for the editor's live authoring preview, but splits the two things that actually change independently: the compiled `Shader` only depends on the `TextureLibrary` (rebuilt on `_ensure_shader` only when its hash changes), while a grid edit just swaps the `shape_tex`/`color_tex` uniforms on the existing material — no shader recompile per keystroke.

  **v1 is deliberately minimal-viable, same stance as `VariantsPanel`/`AtlasExportDialog`**: fixed chunk dimensions at creation (no in-app resize UI yet — a candidate follow-up, see `TODO.md`), fixed square/rect/circle SDF primitives rather than the full `TextureNodeTypes` node-graph (that combination — a node-graph-authored *shape*, not just fill — would need a new sampler2D `PortType` + a uniform-declaration mechanism neither `NodeTypeDef` nor its `glsl: Callable` has today; deferred, not rejected). `MosaicWorkspace`/`MosaicPanel`/`MosaicGridView` mirror `TextureWorkspace`/`TexturePanel`/`TextureGraphEditor`'s shapes exactly (game-wide library + `Autosaver`, live-mutate-in-place with no clone/Save step, a third ribbon workspace toggle) — see `main/`/`ui/` above. Export (`MosaicExport`, reachable automatically alongside `_export_textures()` whenever the SVG export runs, same "cheap and idempotent" treatment) writes one shared `mosaic.gdshader` + one shape/color control-texture PNG pair per authored chunk + `mosaic_registry.json`.

  **Per-cell paint strokes get real undo/redo — the one place this feature deliberately breaks from
  the Textures/Border-styles "library edit, no undo" precedent** (see "Border styles" above: editing
  a style is library-level, not a document undo step). The reasoning doesn't transfer: a border style
  or texture recipe is tuned rarely and deliberately, but painting a grid is direct-manipulation
  click-work — the same category as `EditTool`'s vertex drags, where a misclick is common and
  undo is expected. `MosaicWorkspace` owns a plain `History` (whole-grid JSON snapshots — a chunk's
  grid is tiny, so no diffing is worth building) scoped to whichever chunk is currently open, cleared
  on switching to a different chunk so undo never jumps across chunks (mirrors how the Draw
  workspace's own `_history` is document-scoped, not global). `MosaicGridView` stays a pure tool with
  no `History` reference of its own — it emits `about_to_change(asset_id)` synchronously right before
  each cell mutation (mirrors `ToolContext.begin_change()`'s "push before mutating" contract without
  the coupling), which `MosaicWorkspace` listens to and snapshots. `EditorShell._undo()`/`_redo()`
  (Ctrl+Z/Ctrl+Y) route to `MosaicWorkspace.undo()`/`redo()` while the Mosaic ribbon workspace is
  active, and to the document's own history otherwise — one physical shortcut, dispatched by which
  workspace is visible.

---

# Gotchas & hard-won lessons (carried from the IDE; verify as we hit them)

- Headless run that "hangs" usually scene whose root **script failed to parse** → `_ready` never runs → nothing calls `quit()`. Suspect parse error first.
- **In this tool's non-interactive PowerShell, bare `& nativeExe ...` can silently no-op.** Shell out via `Start-Process -PassThru -Wait` with explicit `-RedirectStandardOutput/-Error` (see `build_exe.ps1` / `tests/run_tests.ps1`).
- Draw-only overlays: `mouse_filter = IGNORE`, `PRESET_FULL_RECT`, `queue_redraw()` on caret/scroll/resize/document change.
- `ColorPicker` can stretch `wrap_controls` window off-screen — keep `wrap_controls=false`, clamp size to `get_tree().root.size`, put tall controls in `ScrollContainer`.
- Verify rendering by snapshotting real frame: `get_viewport().get_texture().get_image().save_png(...)`.

# Response Rules
- Be terse. No filler.
- One-sentence answers when possible.
- No trailing summaries of what you just did.
- Skip "Here's what I did..." preambles.
- Code changes: show only diff, not whole file.
- Don't repeat question before answering.
