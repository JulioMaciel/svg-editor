# This Godot Project — `svg-editor`

Standalone **vector SVG editor** for **game art assets**, *stronghold* game (`C:/Users/User/Documents/Godot/stronghold`) — rimworld-like, top-down 2D, grid/tile medieval-magic game. Sibling tool to IDE at `C:/Users/User/Documents/Godot/godot-ide`, same architecture + AI-driven workflow.

Phase-1 scope: **named layers, vector paint (fill/stroke colors), multi-selection**, **points → edges → faces** vector model. **Integer-grid vertices**; edges may be straight or **bowed (quadratic/cubic bezier)** via fractional control-point offsets — see "Curved edges" in Standing decisions. Native, exclusively **dark mode**.

Every asset is an independent drawing (source of truth — exact topology), persisted together in one
single-file store (see Standing decisions "Single-file asset store") rather than one file each.
Export is autonomous: every edit auto-bakes a shared SDF/color atlas straight into stronghold's
assets folder (see Standing decisions "Atlas Export") — no manual export step, no flat `.svg` files.
Editor never builds the game — only produces assets.

---

# Knowledge base layout (read this first)

Project knowledge split across in-repo, version-controlled files:

- **`CLAUDE.md`** (this file) — always-loaded durable context: rules, architecture map, gotchas, standing decisions for **core** editing (topology, tools, mirror, curves) and generic architecture patterns. Keep lean.
- **`DEVLOG.md`** — detailed dated implementation history (how each feature built). **Read on demand**, not every task.
- **`TODO.md`** — forward-looking candidate features (not started till explicitly discussed).
- **Per-feature deep-dive docs, in `.claude/docs/`** — for one big, fairly isolated feature whose
  full design/discussion/in-progress notes would otherwise bloat this always-loaded file. This file
  keeps only a one-line pointer into Architecture map + Standing decisions; **read on demand**, only
  when working on that feature. Current ones: `TEXTURES.md` (procedural node-graph marker-color
  shader), `BORDER_STYLES.md` (named stroke library + dash/cap/join + hand-drawn rendering),
  `GRADIENTS.md` (per-face fill gradients), `ATLAS_EXPORT.md` (batch atlas baking),
  `PREVIEW_CRISP_EDGES.md` (Preview dock's live analytic-SDF edge reconstruction),
  `HALF_CELL_VERTICES.md` (per-doc half-cell vertex snap toggle + why it's integer doubling, not
  float storage). Spin a new one
  out when a Standing decisions entry
  for a single feature grows past a few paragraphs, or (per a 2026-07-17 pass) when several already
  -written entries turn out to be one isolated cluster that's easier to read pulled together.

**RULE: Never create external memory files** (e.g. `~/.claude/.../memory/`). All durable project knowledge stays in-repo — here, `DEVLOG.md`, or a per-feature doc like the ones above (still in-repo, version-controlled, just not always-loaded). Decision made → add dated `DEVLOG.md` entry; changes standing rule → update this file (or the relevant per-feature doc) too.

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
Every dialog/panel/popup in this codebase (`SettingsDialog`, `ColorEditPopup`, `FileSystemPanel`, ...) builds its whole Control tree in `_ready()` — there are only two `.tscn` files in the whole project (`main/editor_shell.tscn`, `tests/test_main.tscn`). Reference nodes via a held `var`, not node-path strings/`%Name` (there is no authored scene tree to put a unique name in). Code-built child Controls need `set_anchors_and_offsets_preset(PRESET_FULL_RECT)`, not `set_anchors_preset(...)` — anchors-only leaves a 0x0 control, draws nothing.

---

# Validate after every change (headless parse check)

```powershell
C:\Users\User\Documents\Godot\exe\Godot_v4.7.1-stable_win64.exe --headless --editor --quit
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
- `theme/` — `ThemeProvider` (dark palette for panels, canvas background, grid lines, hover/selection; `make_theme()`'s `Theme` sets a solid `PopupPanel` stylebox app-wide — every popup (`ColorEditPopup`, `SettingsDialog`, `ShortcutsDialog`, `ShapePickerPopup`, `TileGridScalePopup`, `NodeSearchPopup`) inherits it via the theme instead of each one overriding its own — the engine's default `PopupPanel` style is translucent, unreadable over canvas art; `draw_row_state_bg(node, rect, is_active, is_hovered)` is the shared dock-row hover/active background paint, used by `PanelRow`/`BordersPanel`/`TexturePanel`).
- `documents/` — model + persistence: SRP-split stores (`VertexStore`, `EdgeStore`, `FaceStore`, `LayerStore`) + metadata, held directly by `AssetDocument` (coordinator, emits `changed`) — one topology per asset. `DocumentIO` (save/load a lone `.svgart` JSON — now only used by "Save a copy" and the one-time migration tool, see Standing decisions "Single-file asset store"); `AssetStoreIO` (save/load the single-file asset store container); `SvgExporter` / `SvgWriter` (pure model → SVG string → disk). `FaceGradient` (per-face fill gradients, `FaceData.gradient`) — see `.claude/docs/GRADIENTS.md`. `TextureNodeTypes`/`TextureGraph`/`TextureRecipe`/`TextureLibrary`/`ShaderCodegen`/`TextureLibraryIO`/`TextureExport` (procedural marker-color shader system) — see `.claude/docs/TEXTURES.md`. `BorderStyle`/`BorderStyleLibrary`/`BorderStyleLibraryIO` (named stroke library) — see `.claude/docs/BORDER_STYLES.md`. `AtlasPacker`/`AtlasManifest`/`AtlasWriter` (batch atlas baking) — see `.claude/docs/ATLAS_EXPORT.md`.
- `features/` — `AssetStore` (in-memory table of every asset, keyed by virtual path — see Standing decisions "Single-file asset store"; unit-tested in `tests/unit/asset_store_test.gd`); `GridSnapper` (world↔grid + snap, + `world_to_screen` for fractional curve-handle points), `ShapeTypes` (pure shape registry: Square/Triangle/Diamond/Hexagon/Octagon unit corners + grid placement, shared by creation/preview/glyphs), `topology_ops` (pure mutations: `add_polygon_shape` (generic N-corner, optional border-style id), `add_default_shape` (square wrapper), `add_open_polyline` (open vertex chain, no face — the Line tool's creation op, shares vertices via `vertex_at_or_create`), `boundary_edge_ids` (a face's loop → its boundary edge ids, for border-style application), `insert_vertex_on_edge` (subdivides a curve at the insertion point), `dissolve_vertex` (curved sides merge back straight), `move_vertex`, delete-cascade, `connected_component`, `mirror_across_axis` (takes a `Rect2i` region, not a bare axis int — reflects
curve control offsets too — see Standing decisions "Mirror mode" for the live-editing gaps built on
top: `is_slave_vertex`/`_edge`/`_face` classifiers, `is_region_valid`, and `clamp_delta_to_master`
(now genuinely 2D)), `elevate_half_cell` (one-time per-doc coordinate-space doubling backing Half-cell
vertex snap — see Standing decisions "Vertices stay integer grid coords, always" and `.claude/docs/
HALF_CELL_VERTICES.md`), `ExportBounds` (pure doc → export-region math, grid-cell space — see Standing decisions "Infinite canvas" and Domain model below), `SelectionModel`, `History` (snapshot undo/redo), `Picker` (mode-aware screen-space hit-test incl. curved-edge sampled distance + `nearest_curve_handle` (gradient-specific hit-testing — see `.claude/docs/GRADIENTS.md`); skips hidden AND locked layers — vertices stay pickable regardless, shared/layer-agnostic; a trailing
`mirror_region` (`Rect2i`) param on its entry points skips Mirror mode's slave-side hits, see
Standing decisions "Mirror mode"), `RecolorSession` (live preview-on-drag recolor of selection, commit/cancel, one undo step); `BorderApplySession`/`SketchStroke`/`DashSplitter`/`StrokeRibbon` (border apply + hand-drawn/dash/ribbon stroke geometry) — see `.claude/docs/BORDER_STYLES.md`; `GradientEditSession`/`GradientBaker` (gradient stop editing + native gradient bake) — see `.claude/docs/GRADIENTS.md`; `ShortcutActions` + `ShortcutMap` (pure rebindable-keybinding registry/table, resolve key→action, override-only persistence; includes `GESTURE_CONFIRM` (Enter) alongside `GESTURE_CANCEL` (Esc)); tools = `EditTool` (Vertex/Edge/Face/Shape/**Curve** modes — only Curve mode shows/grabs a bend handle (chord-midpoint for QUAD, both cubic handles for CUBIC) + kind-cycling; Edge mode never bends, it only selects/moves the edge body) + `AddShapeTool` (multi-shape, see below; links the active border style to new edges) + `PaintTool` — one shared instance backing **two** toolbar buttons/`ToolController` ids, `Id.PAINT` (flat) and `Id.GRADIENT`; `ctx.paint_mode` (forced by `ToolController.set_active` on every switch, not chosen via a dock toggle) picks which behavior applies — full Gradient-mode on-canvas interaction detail lives in `.claude/docs/GRADIENTS.md` + `ReferenceTool` + `LineTool` (pen tool — click-chains an open polyline via `add_open_polyline`, also links the active border style) + `MirrorRegionTool` (draws/resizes/moves the Mirror region rectangle — see Standing decisions "Mirror mode"), routed by `ToolController` (`Id.EDIT/ADD/PAINT/GRADIENT/REFERENCE/LINE/MIRROR_REGION`; `confirm_active()`/`cancel_active()` forward Enter/Esc to the active tool's `confirm()`/`cancel()`); `TextureBaker` (offscreen-bake of a `TextureRecipe`) — see `.claude/docs/TEXTURES.md`.
- `ui/` — `CanvasView` (Control; `_draw()` renders grid/faces/edges/vertices + curved-edge/-face boundary sampling + bezier-handle overlay + hover/selection highlights + add-shape/insert/**line**-chain ghosts (`set_line_preview`/`clear_line_preview`); edge stroke width = `e.width * zoom`, selected/hover are a floor on top, not a fixed override; routes mouse as grid-cell + right-click signals; pan/zoom; `set_texture_resolver` (marker-color fill resolution, see `.claude/docs/TEXTURES.md`); dashed/multi-line ribbon-edge rendering (see `.claude/docs/BORDER_STYLES.md`); `set_gradient_baker` + draggable axis-handle overlay (see `.claude/docs/GRADIENTS.md`) — gradient wins if a face somehow has both a gradient and a marker-texture fill; four independent `set_pref_grid`/`set_pref_edges`/`set_pref_curve_handles`/`set_pref_vertices` display prefs gate `_draw_grid`/`_draw_edges`/`_draw_curve_handles` outright and AND-gate `_draw_vertices` with the existing tool-driven `_show_vertices` (`vertices_visible()`), driven by `ViewOptionsPanel`); `ViewOptionsPanel` (floating top-right overlay docked inside `_canvas_host`, five compact icon-only toggle buttons: the four display prefs above plus `Option.TILE_GRID` (moved in from `ToolBar`, 2026-07-19 — a 2x2-separated-squares glyph, distinct from `Option.GRID`'s square+crosshair; right-click emits `tile_grid_scale_requested` opening `TileGridScalePopup`, same as the old toolbar button did), `PanelContainer` styled with `ThemeProvider.make_floating_panel_style()`, Settings-persisted via `editor_shell._on_view_option_toggled`); `ToolBar` = **docked left tool column** (flat panel, matches the right dock; full canvas-row height) (tall `ToolButton`s = custom-drawn glyph + label + shortcut keycap, accent-highlighted when active; the Add button's glyph morphs to the active `ShapeTypes` shape, right-click opens `ShapePickerPopup`; the Line button sits next to Add, default key `L`; a thin `ColorPickerButton` swatch sits beside Paint (paint **fill** color, edit-alpha popup, `ToolBar.set_paint_color`/`get_paint_color`/`open_color_picker`/`color_changed`, a warning-colored outline + tooltip via `set_color_warning` when the color collides with a registered texture marker, see `.claude/docs/TEXTURES.md`); Paint is followed by two Gradient buttons (see `.claude/docs/GRADIENTS.md`); the single Mirror tool button (`Btn.MIRROR_REGION`, key `M`, `ToolButton.Glyph.MIRROR`, a member of the same exclusive `ButtonGroup` as Vertex/Edge/Face/Shape/Curve — not a separate on/off toggle, see Standing decisions "Mirror mode") sits after a momentary "Center" button (`center_view_pressed` → `CanvasView.center_on_content`, recenters pan on the doc's content bbox without touching zoom — Tile Grid used to sit in this slot, moved to `ViewOptionsPanel` above), drawing/resizing/moving the region rectangle that mirroring is scoped to; a spacer pushes a single gear "More" button to the foot of the column, opening a `PopupMenu` (`ToolBar.MoreMenu`) with one momentary action — "Keyboard shortcuts…" (`settings_requested`, opening `SettingsDialog`, itself has its own "Keyboard shortcuts…" button through to `ShortcutsDialog`) — rather than a flat peer button (canvas size is gone from this menu entirely — see Standing decisions "Infinite canvas"; Atlas Export used to be a second item here too, but it runs autonomously now — see `.claude/docs/ATLAS_EXPORT.md`); docked panels (`FileSystemPanel` (projects-dir browser: recursive tree of `.svgart` files + subfolders, custom-drawn `_Row` rows with folder/file glyphs, chevron expand/collapse, hover-only trash delete, double-click inline rename, right-click context menu (Open/Rename/Delete); signals: `open_requested`, `new_requested`, `refresh_requested`, `rename_requested`, `delete_requested`; sits in a 200px dock column between the toolbar and canvas; `refresh(root, active_path)` rebuilds the list, active row accented); `LayersPanel` — custom-drawn rows (inner `_Row extends PanelRow` — `ui/panel_row.gd` owns the shared row idiom: hover/active painting, hover-only trash, inline rename; FileSystemPanel's rows extend it too) with eye/lock glyphs and native drag-and-drop reorder, full-width "Add Layer" row below the list; Borders panel + border-style popup editing — see `.claude/docs/BORDER_STYLES.md`; Texture panel + graph editor — see `.claude/docs/TEXTURES.md`; `DockSection` (collapsible titled wrapper for one right-dock panel: divider + ▸/▾ header button, expanded state Settings-persisted per section title, optional take-leftover-height flag — wraps the right dock's Layers/Borders/Reference sections AND the whole Textures/Preview columns); `StatusBar` (bottom strip; `set_export_status(ok)` shows the autonomous atlas export's last result — see Standing decisions "Atlas Export")); `ColorEditPopup` (live recolor picker, Enter/click-out commit · Esc cancel; the shell's shared instance handles recolors + gradient stops (see `.claude/docs/GRADIENTS.md`) — `BorderStylesController` owns its own instance for border editing (see `.claude/docs/BORDER_STYLES.md`)); `ShapePickerPopup` (small horizontal panel of shape-glyph buttons, pick-and-close); `SettingsDialog` (modal: tile period (0 = freeform, current doc only — see Standing decisions "Infinite canvas"), export px/cell, canvas zoom base, atlas page size, atlas export target dir + Browse, debug-log toggle, curve-handle grid-snap toggle, curved-faces toggle (applies to current doc too); a "Keyboard shortcuts…" button opens `ShortcutsDialog`); `ShortcutsDialog` (modal keybinding editor: chip rows, capture-next-key, conflict-reject, reset); `FileDialog`s for open/save-as, plus `SettingsDialog`'s atlas target-dir Browse — see `.claude/docs/ATLAS_EXPORT.md`.
- `main/` — `editor_shell.gd` / `.tscn`: thin coordinator, owns active `AssetDocument`; `_adopt_document(doc, path)` swaps it in and runs the whole-document UI refresh (`_refresh_for_document()`). Composed with feature coordinators it holds (downward calls, upward signals): `TextureWorkspace` — see `.claude/docs/TEXTURES.md`; `BorderStylesController` — see `.claude/docs/BORDER_STYLES.md`; `AtlasExportCoordinator` — see `.claude/docs/ATLAS_EXPORT.md`.

## Domain model — planar graph (straight or curved edges) with faces
**Shared-vertex** topology so moving one point updates every edge/face using it:
- **Vertex** — `int id → Vector2i` grid cell (integers only).
- **Edge** — `id → { a, b, layer, stroke:Color, width:int, style:int, roughness:float, bowing:float, sketch_passes:int, dash_length:float, dash_gap:float, cap:int, join:int, line_count:int, line_gap:float, curve:CurveKind, cp1:Vector2, cp2:Vector2 }`.
  `curve` is STRAIGHT (default) / QUAD / CUBIC. `cp1`/`cp2` are fractional **offsets**, not absolute
  positions — QUAD's `cp1` offsets the chord midpoint (only one handle); CUBIC's `cp1`/`cp2` offset
  endpoints `a`/`b` respectively (Inkscape-style, each handle follows its own node). All curve math
  (`sample`, `abs_controls`, `svg_tail`/`oriented_svg_tail`, `subdivide`, `nearest_t`, `cycle_kind`)
  lives on `EdgeData` — canvas, exporter, picker, and topology ops all call into it rather than
  duplicating bezier formulas. `style` is the linked `BorderStyle` id (-1: unlinked) — see
  `.claude/docs/BORDER_STYLES.md`; `stroke`/`width` are always the resolved, render/export-ready values.
- **Face** — `id → { loop:PackedInt32Array of vertex ids, layer, fill:Color, gradient:FaceGradient }`;
  a closed loop. Renders/exports as a straight polygon, or — per-document `AssetDocument.curved_faces`
  — as a path walking each boundary edge (straight or bowed) in the loop's direction. `gradient`
  (null: none — see `.claude/docs/GRADIENTS.md`) overrides the flat fill; either way `fill` is kept
  as a resolved-cache color (the gradient's first stop) for code that reads it directly.
- **Layer** — `id → { name, visible, locked, order }`; z-order = layer order; entities reference layer id.

Vertex coords = integer grid cells (`Vector2i`); curve handles are fractional grid-space `Vector2`.
Export scales cells → pixels via `px_per_cell` (straight → `<line>`/`<polygon>`, curved → `<path>`
with `Q`/`C` commands).

The canvas itself has no fixed size — `AssetDocument.tile_period` (0 = freeform/infinite, the
default) replaced the old `canvas_cells`; see Standing decisions "Infinite canvas" for the full
model and `ExportBounds` for the export-region math.

`AssetDocument` owns exactly one Vertex/Edge/Face/Layer set — one complete, independently-authored
drawing per `.svgart` file (a creature facing, a furniture orientation, an equip state each get
their own file, sharing a filename prefix; nothing in the model assembles or derives one from
another). Every `.svgart` file is its own export unit (named via `AssetDocument.name`), packed into
the shared game-facing atlas by Atlas Export (`AtlasExportCoordinator`, the one export path — see
`.claude/docs/PREVIEW_CRISP_EDGES.md`).

---

# Standing decisions (the "why" — don't re-litigate)

- **Single-file asset store — one-.svgart-file-per-asset was retired (2026-07-19) in favor of one
  physical file holding every asset, while the FileSystem dock keeps behaving exactly like a file
  browser.** `AssetStore` (`features/asset_store.gd`) replaced `ProjectBrowser`: an in-memory
  `Dictionary[String, Dictionary]` keyed by a virtual `/`-separated path with **no extension** (e.g.
  `"props/chair"`) → each entry a raw `AssetDocument.to_json()` blob; only the currently-open asset
  is ever materialized into a live `AssetDocument` (`materialize`/`serialize`). No folder is ever its
  own entry — a folder is purely the set of `/` prefixes shared by the keys underneath it, derived on
  the fly by `list_tree` (same row shape `{path,name,is_dir,depth,has_children}` the old disk-backed
  version had, so `FileSystemPanel` needed almost no changes). `rename`/`delete` accept either a real
  key (single asset) or a folder prefix (every key underneath, bulk); both guard against a rename
  creating a key that's simultaneously a plain asset **and** (via another key's prefix) a folder —
  rejected as a conflict, same as a straight name collision. `AssetStoreIO`
  (`documents/asset_store_io.gd`) is the pure file IO half — one JSON container
  `{format_version, assets}`, `.svgartdb` extension, `SettingsKeys.DEFAULT_STORE_PATH` — mirroring
  `DocumentIO`'s save/open shape exactly. `DocumentIO` itself is **not** retired — every stored
  entry's JSON is still exactly the same shape a lone `.svgart` file always was, and `DocumentIO` is
  still used by the one-time migration tool (`tools/migrate_projects_to_store.gd`, non-destructive —
  leaves original files on disk, never overwrites a key already migrated, safe to re-run) and by
  "Save a copy" (below). This is **storage-format-only** — narrower than the "Variants" feature tried
  and reverted the same week (see below): every asset stays a fully independent drawing, no shared
  palette, no composite/glued geometry: two entries never reference or merge into each other, purely
  a different physical layout on disk for the exact same one-drawing-per-key model.
  `editor_shell._store: AssetStore` is loaded once at boot (`_load_store`); switching the active
  asset (`_do_open`/`_adopt_document`) no longer reads a separate file from disk — the incoming asset
  is already resident in memory, only a genuinely dirty outgoing doc still triggers the normal
  debounced-flush disk write (of the whole store file, via `_write_current`). `_current_key` (was
  `_current_path`) is a virtual key, not a real path. **"Save As" was repurposed as "Save a copy"**
  (`Ctrl+Shift+S`, `DocumentIO.save` to an arbitrary external file) — it no longer renames the active
  asset, since renaming is the FileSystem dock's job now (inline rename on its row, same as any other
  entry); **"Open" was repurposed as "Import .svgart file…"** (`Ctrl+O`, `DocumentIO.open` on an
  arbitrary external file, inserted as a brand-new store entry) — there's nothing left to "browse to"
  for opening an existing asset, since every resident one already shows in the dock. "Show in
  Explorer" is gone from the dock's context menu (no more per-asset file to reveal).
- **Shared-vertex topological model.** Points, edges, faces reference shared vertex ids, so editing one vertex propagates to every edge/face using it. Pure `topology_ops` hold mutations (insert-on-edge, dissolve, delete-cascade, connected-component), the testable core.
- **A "shape" = face (loop, fill) + its boundary edges (stroke, width, border style).** `add_polygon_shape` builds any N-corner shape (face + N edges); `add_default_shape` is its square wrapper; insert/dissolve ops keep edges + face loops in sync (and carry an edge's linked style along, same as stroke/width — see `.claude/docs/BORDER_STYLES.md`).
- **Open lines (the Line/pen tool) are standalone edges with no face — reverses the old "closed shapes only" deferral.** The data model never actually required face membership (`EdgeData` has no `face_id`; rendering/picking/persistence/export are all edge-agnostic), so this only needed a creation gesture: `LineTool` (toolbar `Btn.LINE`/`ToolController.Id.LINE`, default key `L`) click-chains points (`TopologyOps.vertex_at_or_create` reuses shared vertices), previewed live via `CanvasView.set_line_preview`/`clear_line_preview`. Clicking the last-placed point again, pressing Enter (`ShortcutActions.GESTURE_CONFIRM` → `Tool.confirm()`/`ToolController.confirm_active()`), or switching tools (`deactivate()`) commits the chain as one undo step via `TopologyOps.add_open_polyline` (no face, ever — by design); Esc (`cancel()`) abandons it instead; right-click pops the last point. New line edges link the active border style exactly like `AddShapeTool`'s shapes do (same `ctx.border_style`/resolved fields), so every existing border-style path — apply-to-selection, live GG-edit re-resolve, hand-drawn sketchy rendering — works on lines with zero new border code (see `.claude/docs/BORDER_STYLES.md`).
- **Polygon2D-style direct manipulation, not click-to-place.** One `EditTool` with Vertex/Edge/Face/Shape/Curve modes (grab-on-press; drag deforms; box-select on empty space). Creation = drop a ready-made shape (`AddShapeTool`, default Square; Triangle/Diamond/Hexagon/Octagon via `ShapeTypes`) then deform. Vertex mode: press edge → insert vertex, drag it (one undo); right-click vertex → dissolve. Modeled on `polygon_2d_plus` addon's modes — borrow interaction, not its triangulation/per-vertex-color. Magnet snap-to-vertex unneeded: integer grid cells coincide exactly when overlapped. (Old pen/face/select tools removed.)
- **No tool active is a real, first-class state — the app boots into it, and the 5 Edit-tool mode
  buttons (Vertex/Edge/Face/Shape/Curve) toggle off on a re-click, not just switch.** `editor_shell
  ._setup_tools()` calls `ToolController.deactivate_all()` right after construction (before the old
  hardcoded `set_active(Btn.VERTEX)` boot default — removed from `ToolBar._ready()` too, since
  `_refresh_tool_ui()` is now the single source of truth for the toolbar's initial pressed state);
  canvas clicks/drags no-op while off (`ToolController`'s `_on_pressed`/`_on_dragged`/etc. all
  null-guard `_active`) — pan/zoom still work, since those are handled directly in `CanvasView`, not
  routed through a tool. `editor_shell._on_toolbar` special-cases the 5 mode buttons only: re-clicking
  the currently-active one calls `deactivate_all()` instead of re-affirming the same mode; every other
  toolbar button (Add/Reference/Line/Paint/Gradient/`MIRROR_REGION`) keeps the old always-activate
  behavior — `_refresh_tool_ui()` re-presses those after any native `ButtonGroup.allow_unpress`
  self-unpress, so only the 5 mode buttons are actually toggle-off-able. The Mirror Region tool
  (`Btn.MIRROR_REGION`) and the 5 mode buttons are automatically mutually exclusive for free — they
  already share the same `ButtonGroup`/`ToolController._active`, so activating one deactivates the
  other with no extra wiring. **Real bug this surfaced and fixed**: `ToolController.set_edit_mode`
  used to unconditionally call `_active.deactivate()` when switching into a mode — a crash the first
  time it ran with `_active == null` (Esc's "return to no tool" step already reached this state pre-
  existing this change, just rarely, since most post-Esc actions went through the null-safe
  `set_active` path instead); now null-guarded. See `tests/unit/tool_controller_test.gd`.
- **Mirror mode = live symmetry within a user-drawn region, addon-parity with polygon_2d_plus's
  Mirror Modifier — reworked 2026-07-19 from a fixed whole-canvas axis to a flexible, user-placed
  rectangle, then merged same-day from two toolbar controls into one; the region itself moved off
  the document onto `ToolContext` (transient, never persisted) 2026-07-20.** (The original design
  mirrored the *entire* infinite canvas across a fixed vertical line at world x=0; a first
  region-based pass kept a separate `Btn.MIRROR_REGION` "draw the rectangle" tool alongside a
  persistent on/off toggle button — flagged as redundant and merged into a single button the same
  day. See DEVLOG.md 2026-07-19 for both passes.) `ToolContext.mirror_region: Rect2i` (grid cells;
  empty = undrawn) is a true bounded rectangle, drawn/resized/moved via the single Mirror tool
  (toolbar `Btn.MIRROR_REGION`, key `M`, in the same exclusive `ButtonGroup` as
  Vertex/Edge/Face/Shape/Curve) — press-drag on empty space draws it, corner/edge-midpoint handles
  resize it (1-cell-per-axis floor, opposite anchor fixed), a body-press moves it, right-click
  clears it. **It is transient session state, not `AssetDocument`'s** — never saved to disk, not
  undo/redo-tracked, survives tool/asset switches within one running session (a document reload
  always starts blank; `FORMAT_VERSION` 21 -> 22 dropped it from `to_json()`/`from_json()` — see
  DEVLOG.md 2026-07-20). Only the *resulting mirrored geometry* is real, persisted document data —
  drawing/resizing/moving/clearing the region isn't itself undo-tracked, but the slave-geometry
  rebuild it triggers is (one undo step per gesture, same as before). **There is no separate on/off
  flag** — `ToolContext.mirror_active()` is exactly `TopologyOps.is_region_valid(mirror_region)`;
  clearing the region (right-click) is the only way to turn mirroring off, redrawing/resizing it
  back is the only way to turn it back on. The live-mirroring *effect* stays tool-independent exactly
  as before this change — gating it by "Mirror tool currently selected" was considered and rejected,
  since authoring master-side points always happens in Vertex/Curve mode, mutually exclusive with
  the Mirror tool itself; only persistence changed, not runtime behavior. (An old file's `mirror_on`
  JSON key, from either pre-region design, is simply never read again — no migration, same reasoning
  as the `canvas_cells`→`tile_period` non-migration below.) Only geometry **fully inside** the region
  participates: its left half is
  authored ("master"), its right half ("slave") is wiped and regenerated from it after every change
  (`TopologyOps.mirror_across_axis(doc, axis_vertical, region)`, idempotent) — geometry entirely
  outside the region, or an edge/face **straddling** its boundary (some vertices in, some out), is
  left alone: ordinary, unmirrored, freely editable. `axis_vertical` stays a parameter (TopologyOps
  itself is orientation-agnostic, still tested both ways) even though every real caller passes `true`
  — region-mirroring is left/right only. The region's own left/top/bottom edges bound "master" now
  too, not just its right edge capped by the midline. `editor_shell._sync_mirror_ui()` pushes
  `mirror_active()` to every consumer (ctx, canvas guide+dimming, status bar) — called after every
  model change and doc load; the toolbar button's own pressed-look comes from the ordinary
  active-tool refresh (`_refresh_tool_ui`), not a separate sync path, since it's just a tool like any
  other now.
  **Integer-exact reflection at any region position/parity**: the doubled axis coordinate
  `2*position + size` is always an integer regardless of whether the region's width/height is odd or
  even, so `TopologyOps._mirror_cell`/`_is_slave`/`clamp_delta_to_master` do exact integer-doubled
  comparisons — no float axis, even though the true midline can land on a half-cell (only the on-
  canvas guide line, in `CanvasView._draw_mirror_region`, uses the float midline, purely cosmetic).
  **Live during vertex/handle drags, but NOT during a region resize/move**: `ToolContext
  .emit_live_change()` is the mid-drag counterpart of `end_change()` — re-mirrors before
  `doc.emit_changed()` — so `EditTool`'s vertex/handle drags and insert-on-edge call it instead of a
  bare `emit_changed()`. It reads its own `mirror_region`/`mirror_active()` (the only copy that
  exists, since 2026-07-20). Went through a ToolContext
  hook rather than a `doc.changed` listener specifically to dodge a reentrancy guard: the hook only
  ever fires once per motion event, by construction. **`MirrorRegionTool`'s own resize/move drags
  deliberately do NOT call it** (`_apply_live()` in `features/mirror_region_tool.gd`, 2026-07-19 perf
  fix) — `mirror_across_axis` is a full wipe+rebuild whose underlying `VertexStore.find_at`/
  `EdgeStore.using_vertex`/`find_between`/`FaceStore.using_vertex` are all linear scans (no reverse
  index), and a resize/move can flip classification for a large swath of the document on every single
  motion event — measurably laggy on real assets (user-reported). Instead, `_apply_live()` only
  writes `ctx.mirror_region` and pushes it to `CanvasView`'s own region cache directly (`canvas
  .set_mirror_region(...)`, the same call `editor_shell._sync_mirror_ui()` makes on commit) — cheap,
  since the rectangle guide/handles and every existing entity's slave/master dimming (`view_is_slave`)
  all read that same cache, so they still preview live against the dragged bounds. The actual slave
  geometry itself doesn't move/appear/disappear until release, where the normal `end_change()` ->
  `_after_model_change()` -> `_apply_mirror_if_on()` path runs the one real mirror pass. A narrower,
  lower-risk fix than adding real O(1) indices to the stores (considered, deferred — would also speed
  up ordinary vertex-drag live-mirroring, not just this gesture, but touches every mutator across all
  three stores). See DEVLOG.md 2026-07-19 for the fix; before this, the rectangle guide itself was
  *also* stale mid-drag — `_apply_live()` didn't push to the canvas cache at all, so the whole region
  visibly froze at its pre-drag position for the duration of any resize/move (fixed in the same pass).
  **Slave half is read-only and dimmed**: `TopologyOps.is_slave_vertex`/`_edge`/`_face` classify (a
  vertex is slave only if it's *inside the region* **and** strictly past the midline — outside the
  region entirely is neither master nor slave, i.e. ordinary geometry, which is what "master" means
  "the region's own left half" rather than "everything left of an infinite line"; edge/face slave
  still requires **ALL** vertices strictly slave); `Picker`'s entry points take a trailing
  `mirror_region: Rect2i` and skip slave hits (its own `axis_vertical=true` stays hardcoded — region
  mirroring is vertical-only), `EditTool` box-select filters the same way, and `CanvasView` dims
  slave draws by `MIRROR_SLAVE_DIM` (0.45× alpha) — except **vertices**, which are skipped entirely
  (`_draw_vertices`), not dimmed: a point handle always reads as grabbable regardless of alpha, so a
  ghost dot there is just misleading.
  **Master drags are clamped in 2D** (`TopologyOps.clamp_delta_to_master`, used by `EditTool`'s MOVE
  drag and `editor_shell._nudge`): a dragged master vertex can't cross the midline (landing exactly
  on it is allowed), **and** can't leave the region's own Y-range or its own outer X edge either —
  "master" is a bounded half now, not an unbounded half-plane. An origin outside the region entirely
  is ungoverned (unclamped); a slave-side origin is ignored, same reasoning as before (an
  axis-straddling edge can still be dragged by its master end). Curve handles (`cp1`/`cp2`) are
  exempt from the clamp — they're free-vector offsets, legitimately allowed to bow across the axis.
  **A region resize/move can orphan a former slave edge** (impossible under the old fixed axis, which
  never moved) — `mirror_across_axis` clears every surviving edge's `mirror_of` before regenerating
  each pass, so a slave copy that falls outside a shrunk/moved region and survives (no longer fully
  slave) doesn't keep pointing at a master it's no longer linked to. **A slave vertex shared by a
  kept region-straddling edge/face is protected from the wipe** (only removed if nothing surviving
  step 1's face/edge wipe still references it) — otherwise a dangling reference; and mirror-vertex
  creation itself is **lazy**, only for a vertex actually used by an edge/face that ends up mirrored
  (plus a standalone pass for genuinely isolated in-region vertices) — an eager unconditional pass
  would create a stray, unreferenced mirror point for a vertex whose only edge is a straddling one
  that itself never gets mirrored.
  **Not mirrored**: `FaceGradient` axis/stop geometry (see `.claude/docs/GRADIENTS.md`) —
  `mirror_across_axis` only ever copies a face's flat `fill` to its slave twin, so a gradient's
  on-canvas handles stay purely master-side (candidate follow-up, see `TODO.md`); nor can a
  texture-marker face's *pattern* visually flip — `ShaderCodegen`'s UV is absolute world/pixel
  position, not shape-relative, so a mirrored marker face just continues the pattern (this is
  inherent to the shared-shader architecture, not something an editor-side raster trick could fix
  without also diverging from the real in-game render — investigated and rejected, see `DEVLOG.md`
  2026-07-03 (8)). **Is mirrored live on-screen, but NOT at export time (since 2026-07-20)**: a
  slave edge's hand-drawn sketchy wobble (`EdgeData.mirror_of` links it to its master edge)
  is reflected across the region's midline only in `CanvasView` (which still has a session's live
  `ctx.mirror_region` to compute that midline from) — `SvgExporter` can run standalone/headless via
  Atlas Export with no editor session, so once the region stopped being persisted it lost the axis
  it used to reflect against; a former slave edge now exports its own independently-seeded wobble,
  same as any ordinary edge (accepted regression, see DEVLOG.md 2026-07-20). Before that change, both
  `CanvasView` and `SvgExporter` reflected it identically, computing the midline from
  `AssetDocument.mirror_region` — see `.claude/docs/BORDER_STYLES.md` "Hand-drawn (sketchy) border
  lines" for that era's independently-seeded-axis regression fix (2026-07-19), now moot for export.
- **Curved edges (quadratic/cubic bezier) — bending is Curve mode's job only, never Edge mode's.** Reverses the old "straight lines only" deferral. An edge's `cp1`/`cp2` are fractional **offsets** (not positions) so a curve rides along for free when its vertices move/mirror — see Domain model above. **Curve mode** (toolbar/`5`) is the sole interaction path: shows the hovered/selected edge's handle(s) (a single chord-midpoint handle for QUAD, both endpoint-anchored handles for CUBIC — a fresh edge's offset is zero, so it's invisible until dragged), press-on-handle bends/drags it (lazy-undo, `EditTool._drag_handle`/`_try_grab_handle`), press elsewhere on the chord selects without moving the body, right-click straightens (`curve = STRAIGHT`, data kept in case you cycle back), and `C` cycles STRAIGHT→QUAD→CUBIC on the lone selected edge (`EditTool.cycle_curve_kind`). **Edge mode never shows or grabs a handle** — pressing anywhere on an edge there, including the old handle's exact spot, just selects/moves the edge body like any other point on the chord; switch to Curve mode to bend it. One Settings-backed grid-snap toggle (`ToolContext.curve_snap`) applies to the handle drag. Faces bow their fill to match a curved boundary (`AssetDocument.curved_faces`, Settings-seeded default + per-doc override, SettingsDialog checkbox) — **on by default** so a bowed edge never looks clipped by a flat fill; toggle off for the old flat-polygon-fill behavior.
- **Add tool's shape switches by double-press-`A` (cycle) or right-click on the Add button (`ShapePickerPopup`).** Mirrors Paint's GG-double-press pattern (`editor_shell._add_key`/`_last_a_ms`). `AddShapeTool` stays a pure tool (no `Settings` access) — the shell persists the active shape (`SettingsKeys.EDITOR_ADD_SHAPE`) and morphs the toolbar glyph on `shape_type_changed`.
- **Project file = source of truth; SVG = export artifact.** `.svgart` (JSON) preserves exact topology + layers for lossless re-edit; `SvgExporter` writes flat `.svg`/curved `<path>` for game. `AssetDocument.FORMAT_VERSION` is 22 (17's curve fields + `curved_faces` + edge `style` + multi-preview states + `FaceData.gradient` + border dash/cap/join/multi-line fields, 18's `canvas_cells` → `tile_period` rename — see Standing decisions "Infinite canvas" — 19's `mirror_region` added alongside the then-still-present `mirror_on`, 20's `mirror_on` removed outright (mirroring is on exactly when `mirror_region` is valid) — see Standing decisions "Mirror mode" — 21's `vertex_elevated` added, see Standing decisions "Vertices stay integer grid coords, always" — 22's `mirror_region` removed outright, moved off the document onto `ToolContext` as transient session state, never persisted — see Standing decisions "Mirror mode"); loading an older file is automatic — missing keys default to straight/flat/unlinked/null via plain `.get(...)` fallbacks, no explicit migration code needed. One real conditional handles the rest: `AssetDocument.from_json` checks `d.has("canvases")` and, if present, flattens canvas 0 of what was a FORMAT_VERSION 12-16 multi-canvas file (the since-removed "Variants" feature — extra canvases and any `tags`/`palette` keys are just dropped, re-author them as separate files instead); a flat pre-v12 file (no `canvases` wrapper at all) and a v12/v13 file's now-dropped `outputs`/`next_output_id` keys both just fall through untouched.
- **No "Save" button — the app autosaves.** A new/opened doc always has a `_current_key` (a fresh doc gets the first free `untitled[-N]` key via `_unique_key`, not inserted into the store until the first edit). Every model/setting change marks `_dirty` and (re)starts a one-shot debounce `Timer` (`AUTOSAVE_DELAY_SEC`); on timeout `_write_current` serializes the active doc into `AssetStore` and writes the **whole store** via `AssetStoreIO.save` if still dirty. `editor_shell._save()` (Ctrl+S, no button) just forces that pending write now. Swapping the doc (`New`/`Open`/`Import`) flushes the outgoing doc first; `NOTIFICATION_WM_CLOSE_REQUEST` (with `set_auto_accept_quit(false)`) flushes both this and the atlas-export saver before the window actually closes. `Save As`/`Ctrl+Shift+S` is "Save a copy" now, not "Save" or rename — see Standing decisions "Single-file asset store".
- **Vertices stay integer grid coords, always** — curve control handles are the only genuinely
  fractional data (`cp1`/`cp2` offsets). **Half-cell vertex snap** (toolbar toggle next to Curve
  mode, or Ctrl+Wheel Up/Down) is not an exception to this: a document that opts in gets its entire
  coordinate space doubled once (`TopologyOps.elevate_half_cell` — every vertex, curve offset,
  `tile_period`, with `px_per_cell` halved to compensate — no longer `mirror_region` too, since
  2026-07-20 that's transient `ToolContext` state, not the document's), so a "half cell" is just
  an ordinary odd integer afterward — `VertexStore`, Mirror mode's integer-exact axis math, and
  `Picker` never see a float. Sticky per-document (`AssetDocument.vertex_elevated`, never reverts)
  and strictly opt-in (only elevated the first time the toggle is turned on for that specific
  document) so a document that never uses it never pays the SDF-bake atlas-footprint cost a doubled
  coordinate space carries. Chosen over real fractional vertex storage specifically to avoid touching
  `VertexStore`'s dedup, the mirror math, or the JSON format — see `.claude/docs/
  HALF_CELL_VERTICES.md` for the full discussion (including why a runtime-perspective evaluation of
  the atlas/shader pipeline actually favored true float vertices, and why this project built the
  integer-doubling version anyway).
- **Paint = vector fill, not raster.** Paint tool recolors face's fill or edge's stroke from current color. No bitmap layers / brush engine.
- **Export target = stronghold's assets folder** (configurable via `export/target_dir`, default `stronghold/assets`). Godot auto-imports `.svg` → `CompressedTexture2D`. Editor never builds stronghold.
- **Reference image = embedded tracing guide, never exported.** `AssetDocument.reference` (pasted via Ctrl+V) is an embedded base64 PNG with a *fractional*-cell placement rect (unlike the integer-grid art) — `SvgExporter` only walks faces/edges so it's excluded by construction.
- **Shortcuts = data-driven `ShortcutMap`, persisted via `Settings`, NOT Godot InputMap.** Every keyboard action is a StringName id in `ShortcutActions` (defaults/labels/order); `ShortcutMap` maps id → list of combos (a combo = `int` keycode `| KEY_MASK_*`, rendered/parsed via `OS.get_keycode_string`/`find_keycode_from_string`). `editor_shell._unhandled_key_input` resolves the key → id → Callable (`_build_dispatch`). User-rebindable in `ShortcutsDialog` (gear button at the foot of the docked tool column); override-only persistence in `SettingsKeys.SECTION_INPUT`. Pure + unit-tested.
- **Testing = our own in-repo runner** (copied from IDE) — no third-party deps; runs as scene so autoloads live.
- **Texturized colors** — procedural node-graph marker-color shader system, matched by a shared game shader rather than SVG metadata. Full design in `.claude/docs/TEXTURES.md`.
- **Border styles + Textured Borders + hand-drawn sketchy lines** — a named stroke library reference-linked from edges, plus dash/cap/join/multi-line ribbon geometry and geometric (non-shader) hand-drawn wobble. Full design in `.claude/docs/BORDER_STYLES.md`.
- **Color popup = middle-click, anchored at the click — not a keyboard gesture, not screen-
  centered.** Reversed the original "double-tap G opens the color picker" (GG) design: middle-click
  is a direct, tool-independent gesture (`CanvasView.middle_clicked(at)`, `ui/canvas_view.gd` —
  middle button press+release with movement under `MIDDLE_CLICK_MOVE_TOL` counts as a click, over
  it counts as the existing pan-drag; no change to panning itself) routed by `EditorShell
  ._on_canvas_middle_clicked` to whichever popup fits what's directly under the cursor (click-
  target, not the current selection — works the same in every tool, not just Paint/Gradient): a
  gradient stop opens its single-RGBA popup (see `.claude/docs/GRADIENTS.md`), a border-styled edge opens the
  border-style editor (see `.claude/docs/BORDER_STYLES.md`), any
  other face/edge opens a single-entity `RecolorSession`, and empty space falls back to the current
  paint color (`ToolBar.open_color_picker`). `ColorEditPopup.edit`/`edit_border` both take an optional
  `at: Vector2` (default sentinel `(-1,-1)` = old centered behavior, still used by the non-canvas
  triggers — Borders dock's ✎, "New style…") and anchor the popup there instead
  (`_popup_sized`), clamped to the screen. GG itself isn't gone — the same double-tap-Paint idiom
  now lands on **Gradient** instead (`_paint_key`'s double-tap branch calls `_on_toolbar
  (_gradient_btn_for_kind())`, landing on whichever of Linear/Radial was last used rather than
  always resetting to Linear) rather than opening a picker. See `DEVLOG.md` 2026-07-02.
- **Gradient fills** — per-face inline `FaceGradient`, no shared library (unlike Border styles/
  Texturized colors), Figma-style on-canvas editing. Full design in `.claude/docs/GRADIENTS.md`.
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
- **Variants (multi-canvas assets + per-entity Palette + tag vocabulary) were tried and fully
  removed (2026-07-18).** The idea was one project file holding every hand-drawn variant of an
  entity (facing/orientation/equip state) plus a shared palette and tag vocabulary — it added a
  whole layer of model/UI complexity (`DocumentCanvas`, `Palette`, `TagSchema`/`TagSchemaController`,
  the Variants/Palette/Tags docks) for something a simpler convention covers just as well: author
  each variant as its own `.svgart` file sharing a filename prefix (`rock.svgart`, `rock_large
  .svgart`). `AssetDocument` is back to owning exactly one Vertex/Edge/Face/Layer set; Atlas Export
  takes a flat list of files, one atlas entry per file, no per-file canvas/variant sub-selection.
  See DEVLOG.md 2026-07-18 for the removal.
- **`SettingsDialog` is the single place preferences are edited** (gear button). Tile period (current doc only, 0 = freeform — see "Infinite canvas" below) / export px-per-cell / canvas zoom base (`CanvasView.set_base_cell_px`, on-screen only — independent of export `px_per_cell`) / atlas page size + atlas export target dir / debug-log toggle / curve-handle grid-snap / curved-faces, plus paint color (seeded into the toolbar's swatch at boot via `ToolBar.set_paint_color`, saved on change) all persist via `Settings` (tile_period is the one exception — see below). Px-per-cell/curved-faces edits apply to the **currently open** document too, not just future new docs. Theme/palette colors (`ThemeProvider`) are NOT yet Settings-driven — deferred, see `TODO.md`. Stroke width is no longer a `SettingsDialog` concern — it's a `BorderStyle` property, managed via the Borders dock.
- **Atlas Export is the one game asset export path, and runs autonomously — no manual dialog** (reversal, 2026-07-18: the old `AtlasExportDialog` file-selection popup is gone). `editor_shell.gd` holds a second debounced `Autosaver` (`_export_saver`, `AUTO_EXPORT_DELAY_SEC` — longer than the document's own `AUTOSAVE_DELAY_SEC` since baking+packing+PNG-encoding every asset is heavier than a JSON write) marked dirty by the same `_mark_dirty()` every doc/library edit already calls. Its flush action bakes **every** `.svgart` under the projects dir on every run (`AtlasExportCoordinator.run_export(projects_dir) -> bool`, no selection argument) and reflects success/failure on `StatusBar.set_export_status(ok)`, since there's no dialog result to look at anymore. `FILE_EXPORT` (Ctrl+E, "Export now") force-flushes it immediately instead of opening anything, mirroring the existing Ctrl+S/`_save()` pattern. Page size + target dir moved to `SettingsDialog` (above) — the dialog footer that used to own them is gone. **It ships a shared SDF/color atlas, not flat baked pixels.** The old flat per-canvas SVG export and the old flat-baked atlas mode (`CanvasBaker`) are both retired. `AtlasExportCoordinator` bakes each file's face geometry into an analytic-SDF + hard-nearest-color control-texture pair (`PolygonSdf`/`FaceBoundarySampler` — the same technique the Preview dock's "Crisp" toggle previews live, see `.claude/docs/PREVIEW_CRISP_EDGES.md`), packs **once** with `AtlasPacker` (pure geometry), and composes **two** parallel atlas page sets (`AtlasWriter.compose_pages`, same placements, so they can't drift) plus one shared `crisp_edges_atlas.gdshader` + `atlas_manifest.json` (v4: one entry per asset file, two page lists, plus a `page_dims` array since each page is now cropped to its occupied content rather than always written at the full `page_size` square — see `.claude/docs/ATLAS_EXPORT.md`) — sized so the whole exported world can render through a handful of `MultiMeshInstance2D` drawcalls (one per atlas page) in-game via `INSTANCE_CUSTOM`-driven per-instance UV lookup. Per-asset bake dimensions come from `ExportBounds.compute(doc)` (see "Infinite canvas" below), not a stored size — a `tile_period>0` doc bakes at that exact square; a freeform doc bakes at its computed (possibly non-square) geometry bbox. Three earlier approaches to the shader itself (raster alpha-threshold, SDF baked once and blitted, a raster-alpha coverage fallback) — and one earlier, rejected export shape (a texture pair per canvas + one `Sprite2D` per sprite) — were each tried and superseded for specific, non-obvious reasons; known accepted gap: gradient/texture-recipe fills degrade to a flat swatch under this pipeline (`TODO.md`). Read `.claude/docs/PREVIEW_CRISP_EDGES.md` before revisiting this code, so a future pass doesn't re-walk the same dead ends.
- **Infinite canvas — the fixed per-doc `canvas_cells` square was retired (2026-07-18) in favor of an infinite grid + export-time auto-sizing.** The SDF/Atlas export technique (above) reconstructs crisp output at any resolution from the real vector geometry, so a pre-declared canvas size stopped being load-bearing for ordinary sprites. `AssetDocument.tile_period: int` replaced `canvas_cells`: `0` (the default for new docs) = freeform — `ExportBounds.compute(doc)` derives the export region from the doc's actual geometry (every vertex plus curved-edge samples, padded by half the widest stroke width + a flat slack margin, rounded outward to whole cells; a possibly-non-zero origin and non-square size); `>0` = a fixed exact period in cells, for seamless-tileable assets (floor/wall textures) that need a known, game-aligned repeat size — behaves byte-identical to the old fixed-canvas-size model (exact `[0,tile_period]²` region, no bbox math at all). **Legacy `canvas_cells` is deliberately NOT migrated** — tried first, reversed same-day (2026-07-18) once a real reopened asset (`tree.svgart`, an ordinary sprite, not a tile) rendered bounded at its old incidental size instead of infinite: since almost every pre-existing file had *some* `canvas_cells` value regardless of whether it was ever meant as an exact tile period, auto-preserving it left nearly every old asset silently stuck bounded, defeating the point of going infinite. `from_json` now always defaults `tile_period` to `0` unless an explicit `tile_period` key is present — every pre-existing file (including the real seamless tile assets, `terrain.svgart`/`terrain_dirt.svgart`/`grass.svgart`) reopens freeform; a genuine tile asset needs its period re-declared exactly once via `SettingsDialog`. Only brand-new documents share this same freeform default, so there's exactly one migration rule, not two. The toolbar's old "Change canvas size…" popup, `CanvasSizePopup`, and the rescaling `CanvasResize` op are gone outright (this was the user-facing trigger for the whole change) — a doc that wants a fixed period sets it via `SettingsDialog`'s "Tile period" row instead (current-doc-only, same pattern as `px_per_cell`; **non-destructive**, unlike the old `CanvasResize.apply` — changing it never rescales any geometry). Mirror mode's axis moved off `canvas_cells / 2` to a **fixed** world x=0 at the time (see "Mirror mode" above for its later 2026-07-19 region-based rework) — no new UI needed for this canvas_cells removal itself, since `TopologyOps`/`Picker`/`EditTool`/`ToolContext` never read `canvas_cells` themselves. `CanvasView`'s grid/tiling-ghost/tile-grid-subdivision/mirror-axis-guide draws all split on `doc.is_freeform()`: bounded stays exactly the old bounded-extent behavior; freeform draws only across whatever world-space rect is currently visible (`_visible_world_rect()`), computed from live pan/zoom rather than a stored extent — and `fit_to_available`/`center_pan` (the continuous per-resize self-heal) now no-op for a freeform doc, so a window resize never yanks its pan/zoom around; `frame_default_view` (called once per doc-adopt, not per resize) is the one-time initial-framing counterpart — reworked 2026-07-19 to center on the doc's content bounding box (`ExportBounds.compute(doc)`) at a nominal zoom for freeform docs, replacing the old plain world-origin centering (an off-origin drawing used to open framed on empty space). Bounded docs need no equivalent change: `ExportBounds` already returns their exact `[0,tile_period]²` square, identical to what `fit_to_available`/`center_pan` already centered on. The manual "Center View" toolbar button (`CanvasView.center_on_content`, `ToolBar.center_view_pressed`) reuses this same bbox-centering, pan-only and zoom-untouched, so it can be pressed any time the view has drifted. Seamless-tiling wrap-preview ghosts and the shape-drop clamp (`ShapeTypes.grid_corners`/`TopologyOps.default_shape_corners`) are both `tile_period`-gated too — meaningless/unclamped respectively when freeform. See DEVLOG.md 2026-07-18 for the full implementation pass.

---

# Gotchas & hard-won lessons (carried from the IDE; verify as we hit them)

- Headless run that "hangs" usually scene whose root **script failed to parse** → `_ready` never runs → nothing calls `quit()`. Suspect parse error first.
- **In this tool's non-interactive PowerShell, bare `& nativeExe ...` can silently no-op.** Shell out via `Start-Process -PassThru -Wait` with explicit `-RedirectStandardOutput/-Error` (see `build_exe.ps1` / `tests/run_tests.ps1`).
- Draw-only overlays: `mouse_filter = IGNORE`, `PRESET_FULL_RECT`, `queue_redraw()` on caret/scroll/resize/document change.
- `ColorPicker` can stretch `wrap_controls` window off-screen — keep `wrap_controls=false`, clamp size to `get_tree().root.size`, put tall controls in `ScrollContainer`.
- Verify rendering by snapshotting real frame: `get_viewport().get_texture().get_image().save_png(...)`.
- **A node built + wired inside `editor_shell._build_draw_view()`/`_build_ui()` is still off-tree at that point — its `_ready()` has NOT fired yet**, because the whole `HBoxContainer` subtree those methods assemble isn't attached to the live SceneTree until they return. Calling a setter that reaches into `_ready()`-built children (e.g. a `Dictionary` of buttons) crashes — silently in headless parse-check/tests (dummy renderer never trips it) and as an actual **segfault in the exported release EXE** (debug template just logs a `SCRIPT ERROR: Out of bounds get index` and limps on, masking it). Two established fixes, both already in the codebase: `ToolBar`'s setters null/has-guard every `_ready()`-built field before touching it; `DockSection`/`PanelRow`/`ViewOptionsPanel` sidestep the whole problem by building their child controls in `_init()` instead of `_ready()`, so they exist the instant `.new()` returns. Prefer `_init()` for any new panel the shell wires up synchronously during boot. **Headless `--editor --quit` and the test runner do NOT catch this** — the only way this surfaced was actually launching the built EXE (`svg-editor.console.exe` for stderr). **The same "boot sequence hasn't settled yet" hazard extends past `_ready()` to geometry** — a Control's `size`/`get_combined_minimum_size()` (and a Container's own combined-minimum-size, even computed from its own just-set stylebox override) can still be wrong/stale for a couple frames after construction, not just before `_ready()`. Don't chase a fresh one-off timing fix per call site (tried and failed twice on `ViewOptionsPanel.anchor_top_right()` — see DEVLOG 2026-07-18 (21)-(23)); instead hook into `editor_shell._schedule_startup_refit()`, which already exists specifically to wait two frames for layout to settle before trusting any size (`_ensure_window_fits_ui`'s own docstring documents the same hazard for `_root_ui.get_combined_minimum_size()`). If code-only reasoning about a layout bug doesn't converge after one attempt, dump the actual runtime `anchor_*`/`offset_*`/`size`/`get_global_rect()` values via a temporary `print()` and a real (non-headless) launch rather than guessing further — this exact bug survived two rounds of plausible-sounding code fixes before being diagnosed this way.

# Response Rules
- Be terse. No filler.
- One-sentence answers when possible.
- No trailing summaries of what you just did.
- Skip "Here's what I did..." preambles.
- Code changes: show only diff, not whole file.
- Don't repeat question before answering.
