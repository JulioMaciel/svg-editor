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
  shader), `OUTLINE_STYLES.md` (named stroke TEMPLATE library, one-shot applied via the Layers
  panel's "Set Outline" — no live link — + dash/cap/join + hand-drawn rendering),
  `GRADIENTS.md` (per-face fill gradients + per-edge stroke gradients), `ATLAS_EXPORT.md` (batch atlas baking),
  `PREVIEW_CRISP_EDGES.md` (the analytic-SDF edge reconstruction technique backing Atlas Export's
  bake step),
  `GRID_SCALE.md` (per-doc Grid Scale Up/Down buttons + why it's integer doubling/halving, not
  float storage — plus the unrelated Reference-image scale buttons that share only the UI idiom),
  `INFINITE_CANVAS.md`
  (freeform grid + export-time auto-sizing), `HAND_PAINTED_TEXTURES.md` (per-face node-graph pattern
  id-link + tint, reusing `TEXTURES.md`'s authoring engine but baked into the atlas export instead of
  a runtime shader), `LINE_GROUPS.md` (Line tool's fixed black/1px default, middle-click per-segment
  / shift+click whole-line raw-stroke editing, and Groups — a Layers-panel layer child holding
  multiple standalone lines), `SESSION_LOG.md` (`DebugLog`'s per-launch `_logs/session_*.log`
  action trail for AI bug analysis — compact `[area] message` lines + coalesced `>> ctx` context
  lines, and the workflow for adding/retiring temporary `[dbg:<tag>]` diagnostic lines). Spin a new one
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

Framework mechanics (suite location, base classes, assertion methods, coroutine support) live in
`.claude/rules/testing.md` — auto-injected whenever an agent touches `tests/**/*.gd`, so not
duplicated here.

```powershell
tests\run_tests.ps1               # whole suite
tests\run_tests.ps1 topology      # only suites whose path contains "topology"
```

**THE RULE — after ANY change:** run suite. **Add tests with every change** — new feature → add/extend its `<source>_test.gd`; bug fix → add regression test first. Change not done till tests pass. Scene whose root script fails to parse **hangs** runner — keep parse-clean.

---

# Architecture map (current)

Standalone Godot 4.6.1 app; **pure GDScript**; GL Compatibility renderer. SRP-decoupled: downward calls, upward signals; `main/editor_shell.gd` only coordinator.

- `core/` — `Settings` autoload (ConfigFile) + `SettingsKeys` constants; `DebugLog` (auto-logging — one fresh session file per launch under `_logs/`, compact
  `[area] message` lines + coalesced `>> ctx asset=.../tool=.../layer=...` context lines, see
  `.claude/docs/SESSION_LOG.md`); `Autosaver` (debounced dirty-flag writer — one instance per persisted thing: document in the shell, each game-wide library inside its coordinator; a flush action returning `false` keeps the dirty flag so the write is retried). Session = last `.svgart` path stored in Settings, reopened on launch.
- `theme/` — `ThemeProvider` (dark palette for panels, canvas background, grid lines, hover/selection; `make_theme()`'s `Theme` sets a solid `PopupPanel` stylebox app-wide — every popup (`ColorEditPopup`, `SettingsDialog`, `TileGridScalePopup`, `NodeSearchPopup`, `DirectionPickerPopup`) inherits it via the theme instead of each one overriding its own — the engine's default `PopupPanel` style is translucent, unreadable over canvas art; `draw_row_state_bg(node, rect, is_active, is_hovered)` is the shared dock-row hover/active background paint, used by `PanelRow`/`OutlinePanel`/`TexturePanel`).
- `documents/` — model + persistence: SRP-split stores (`VertexStore`, `EdgeStore`, `FaceStore`, `LayerStore` — a Layers-panel "Group" is a sub-layer of `LayerStore`, not its own store, see Standing decisions "Groups are sub-layers" via "Line groups" and `.claude/docs/LINE_GROUPS.md`) + metadata, held directly by `AssetDocument` (`EdgeStore`/`FaceStore` each keep an explicit `_order: Array[int]` z-order alongside their id-keyed dict — `bring_to_front`/`send_to_back`/`bring_forward`/`send_backward`, see Standing decisions "Per-shape z-order") (coordinator, emits `changed`) — one topology per asset. `DocumentIO` (save/load a lone `.svgart` JSON — now only used by "Save a copy" and the one-time migration tool, see Standing decisions "Single-file asset store"); `AssetStoreIO` (save/load the single-file asset store container); `SvgExporter` / `SvgWriter` (pure model → SVG string → disk). `FaceGradient` (per-face fill gradients, `FaceData.gradient`) and `EdgeGradient` (per-edge stroke gradients, linear-only, no stored axis — the axis is a fixed per-edge perpendicular segment, `EdgeData.gradient_axis`, authored only via the raw-stroke popup's embedded Gradient section, never the Paint column, `EdgeData.gradient`; `OutlineStyle.gradient_stops` lets a named template carry one too) — see `.claude/docs/GRADIENTS.md`. `TextureNodeTypes`/`TextureGraph`/`TextureRecipe`/`TextureLibrary`/`ShaderCodegen`/`TextureLibraryIO`/`TextureExport` (procedural marker-color shader system) — see `.claude/docs/TEXTURES.md`. `OutlineStyle`/`OutlineStyleLibrary`/`OutlineStyleLibraryIO` (named stroke library) — see `.claude/docs/OUTLINE_STYLES.md`. `AtlasPacker`/`AtlasManifest`/`AtlasWriter` (batch atlas baking) — see `.claude/docs/ATLAS_EXPORT.md`.
- `features/` — `AssetStore` (in-memory table of every asset, keyed by virtual path — see Standing decisions "Single-file asset store"; unit-tested in `tests/unit/asset_store_test.gd`); `GridSnapper` (world↔grid + snap, + `world_to_screen` for fractional curve-handle points), `ShapeTypes` (pure shape registry: Square/Triangle/Diamond/Hexagon/Octagon unit corners + grid placement, shared by creation/preview/glyphs), `topology_ops` (pure mutations: `add_polygon_shape` (generic N-corner, optional outline-style id), `add_default_shape` (square wrapper), `add_open_polyline` (open vertex chain, no face — the Line tool's creation op, shares vertices via `vertex_at_or_create`), `boundary_edge_ids` (a face's loop → its boundary edge ids, for outline-style application and for the per-shape z-order cascade below), `bring_selection_to_front`/`send_selection_to_back`/`bring_selection_forward`/`send_selection_backward` (z-order ops on a face+edge selection — see Standing decisions "Per-shape z-order"), `insert_vertex_on_edge` (subdivides a curve at the insertion point), `dissolve_vertex` (curved sides merge back straight), `move_vertex`, delete-cascade, `connected_component`, `scale_grid_up`/`scale_grid_down`/`can_scale_grid_down` (bidirectional per-doc
coordinate-space doubling/halving backing the Grid Scale Up/Down buttons — see Standing decisions
"Grid resolution scale" and `.claude/docs/GRID_SCALE.md`), `ExportBounds` (pure doc → export-region math, grid-cell space — see Standing decisions "Infinite canvas" and Domain model below), `SelectionModel`, `History` (snapshot undo/redo), `ClipboardOps` (copy/paste for shape selections and
whole layers — see Standing decisions "Universal copy & paste"), `Picker` (mode-aware screen-space hit-test incl. curved-edge sampled distance + `nearest_curve_handle` (gradient-specific hit-testing — see `.claude/docs/GRADIENTS.md`); skips hidden AND locked layers — vertices stay pickable regardless, shared/layer-agnostic; `nearest_vertex`/`nearest_edge`/`topmost_face`/`pick`/`pick_for_mode`
also take an optional trailing `allow: Callable(kind, id) -> bool` candidate filter — unbound (every
existing caller) means unfiltered, same as before; `CanvasView.pick_at_cursor_mode_scoped` is the one
caller that binds it, see `EditTool._pick()` below), `RecolorSession` (live preview-on-drag recolor of selection, commit/cancel, one undo step); `RawStrokeEditSession` (same live-preview/commit/cancel shape, but writes literal stroke fields onto one or more edges directly — standalone-line edges AND, since the outline redesign, a FACE's whole boundary at once — never a linked `OutlineStyle`, there's no such link anymore; backs middle-click / shift+click / "Edit Outline" editing, see `.claude/docs/LINE_GROUPS.md` and `.claude/docs/OUTLINE_STYLES.md`); `is_standalone_edge`/`face_owning_boundary_edge`/`standalone_chain_containing` (topology_ops helpers identifying/walking an edge's owning shape from outside the Layers panel) and `create_group`/`ungroup` (Groups = sub-layers, see below); `apply_outline_style`/`clear_outline`/`shape_outline_edge_ids`/`SketchStroke`/`DashSplitter`/`StrokeRibbon` (one-shot outline template apply/remove + hand-drawn/dash/ribbon stroke geometry) — see `.claude/docs/OUTLINE_STYLES.md`; `GradientEditSession`/`GradientBaker` (FACE gradient stop editing + native gradient bake; the edge-gradient counterpart is folded directly into `RawStrokeEditSession` instead, no separate session class) — see `.claude/docs/GRADIENTS.md`; `ShortcutActions` + `ShortcutMap` (pure rebindable-keybinding registry/table, resolve key→action, override-only persistence; includes `GESTURE_CONFIRM` (Enter) alongside `GESTURE_CANCEL` (Esc); every toolbar button has a rebindable entry, including `GRID_SCALE_UP`/`GRID_SCALE_DOWN` and the 4 `MIRROR_SHAPE_*` actions, the only ones without one before 2026-08-01); tools = `EditTool` (Vertex/Edge/Face/Shape/**Curve** modes — only Curve mode shows/grabs a bend handle (chord-midpoint for QUAD, both cubic handles for CUBIC) + kind-cycling; Edge mode never bends, it only selects/moves the edge body) + `AddShapeTool` (multi-shape, see below; new shapes have no outline — set explicitly afterward via the Layers panel's "Set Outline", see `.claude/docs/OUTLINE_STYLES.md`) + `GradientHandleTool` (`Id.GRADIENT` only — narrowed 2026-08-12 to just on-canvas gradient axis-handle dragging + target-locking, see Standing decisions "Paint column"; converting a face's paint kind is a one-shot `PaintApply.apply_flat`/`apply_gradient`/`apply_texture` call from the Paint column's "Set to X" buttons now, not a click-to-paint tool — full Gradient-mode on-canvas interaction detail lives in `.claude/docs/GRADIENTS.md`) + `ReferenceTool` (move/rescale the placement rect by drag; a separate crop sub-state, entered via `start_crop()`, lets a dragged selection trim the source pixels on `confirm()` — see `.claude/docs/GRID_SCALE.md` "Related but separate") + `LineTool` (pen tool — click-chains an open polyline via `add_open_polyline`; every new line is fixed solid black/thin/unlinked, independent of the shared paint color, same "no outline until you set one" convention shapes now follow too — see Standing decisions "Line groups"), routed by `ToolController` (`Id.EDIT/ADD/GRADIENT/REFERENCE/LINE` — `PAINT`/`PATTERN` removed 2026-08-12, no click-to-paint tool left to route to; `confirm_active()`/`cancel_active()` forward Enter/Esc to the active tool's `confirm()`/`cancel()`); `TextureBaker` (offscreen-bake of a `TextureRecipe`) — see `.claude/docs/TEXTURES.md`.
- `ui/` — `CanvasView` (Control; `_draw()` renders grid/faces/edges/vertices + curved-edge/-face boundary sampling + bezier-handle overlay + hover/selection highlights + add-shape/insert/**line**-chain ghosts (`set_line_preview`/`clear_line_preview`); edge stroke width = `e.width * _base_cell_px * zoom` (`e.width` is grid-cell units, same convention as a vertex coordinate), selected/hover are a floor on top, not a fixed override; routes mouse as grid-cell + right-click signals; pan/zoom; `set_texture_resolver` (marker-color fill resolution, see `.claude/docs/TEXTURES.md`); dashed/multi-line ribbon-edge rendering (see `.claude/docs/OUTLINE_STYLES.md`); `set_gradient_baker` + draggable axis-handle overlay (see `.claude/docs/GRADIENTS.md`) — gradient wins if a face somehow has both a gradient and a marker-texture fill; four independent `set_pref_grid`/`set_pref_edges`/`set_pref_curve_handles`/`set_pref_vertices` display prefs, driven by `ViewOptionsPanel`, gate `_draw_grid`/`_draw_curve_handles` outright; `_draw_vertices` is AND-gated with a tool-driven counterpart, `_show_vertices`/`vertices_visible()` (Vertex mode only — vertex handles are a pure editing affordance, never part of the exported art). **`edges_visible()` is deliberately NOT tool-gated (reversed 2026-08-05)** — an edge's resolved stroke/width/dash/curve IS the asset's outline (what `SvgExporter` actually writes), not an editing affordance like a vertex handle, so it always renders regardless of tool/mode, gated only by the manual `_pref_edges` View Options toggle. The old `_show_edges`/`set_show_edges()` (Edge/Curve-mode-only, added 2026-08-04 (8)) silently hid an applied outline's stroke in every other mode — including Face/Shape mode, exactly where a shape's outline is set from (the Layers panel's "Set Outline" action, see `.claude/docs/OUTLINE_STYLES.md`) — making a correctly-applied outline look like a no-op; removed outright rather than widened. `Picker` picking itself was and is untouched either way (reads document geometry, not drawn pixels — an edge stays fully clickable regardless of stroke visibility). **`_draw_faces()`/`_draw_edges()` were merged into one `_draw_faces_and_edges()` (2026-08-06) — see Standing decisions "Outline/face paint order follows z-order"; every other mention of either name below refers to that single per-layer-interleaved pass now.** `_draw_vertices` is further gated per-vertex by `_vertex_in_edit_scope` (2026-08-02, reworked 2026-08-02 (6)): the UNION of whatever `_edit_focus_vertices` holds (`set_edit_focus`/`clear_edit_focus` — the Layers panel's fully-resolved current multi-select, layers/shapes/Groups all expanded to their vertices, pushed by `editor_shell._on_panel_selection_changed`; empty means nothing is selected in the panel, so there's no restriction at all — every layer/shape shows) with whatever the real `SelectionModel` touches (a real on-canvas selection, or a Layers panel "Select ..." context-menu action — deliberately additive, not a priority chain, see DEVLOG 2026-08-02 (5): selecting one of a focused shape's own vertices, e.g. to drag it, must not hide the rest of that shape); orphan vertices always show, edges/faces themselves are never hidden by this. `is_in_edit_scope(kind, id)` is the same union applied to interaction rather than rendering — an edge/face counts as in scope if `_edit_focus_vertices` is empty, or every vertex it touches is in that set, or `_selection` touches it; `EditTool._pick()` (every mode's single hit-test choke point) and box-select both route through it, so hover-preview/click/drag/right-click/box-select on a layer or shape outside the Layers panel's current selection all read as empty space — see DEVLOG 2026-08-02 (4)/(6). `_pick()` also gives the focused scope real picking PRIORITY (2026-08-04 (6), not just a post-hoc filter) — it tries `CanvasView.pick_at_cursor_mode_scoped(mode)` (a `Picker` pass restricted to in-scope candidates via the `allow` predicate above) before the unrestricted pick, so a focused shape's own vertex/edge wins over out-of-scope geometry that's merely closer/on top, instead of losing outright and reading as empty space (the old bug: a focused vertex sitting near/inside another shape's geometry was undraggable); `ViewOptionsPanel` (floating top-right overlay docked inside `_canvas_host`, five compact icon-only toggle buttons: the four display prefs above plus `Option.TILE_GRID` (moved in from `ToolBar`, 2026-07-19 — a 2x2-separated-squares glyph, distinct from `Option.GRID`'s square+crosshair; right-click emits `tile_grid_scale_requested` opening `TileGridScalePopup`, same as the old toolbar button did), `PanelContainer` styled with `ThemeProvider.make_floating_panel_style()`, Settings-persisted via `editor_shell._on_view_option_toggled`); `PaintPanel` (`ui/paint_panel.gd` — the **Paint column**: every
painting tool grouped in one place, a plain always-visible column inserted right after the canvas,
before Layers — see Standing decisions "Paint column". Does not own `ColorBar`/`GradientPanel`
internals; `editor_shell` still constructs those and parents them into `color_slot()`/
`gradient_slot()`. Holds, top to bottom: `ColorBar` (current-color swatch + recent-colors history —
embedded here since the 2026-08-10 painting-tools reorg, was a floating bottom-center overlay with a
small swatch-that-opens-a-popup before that; a plain, always-visible, always-embedded `ColorPicker`
(the full RGB/HSV/Linear picker a `ColorPickerButton`'s popup shows, permanently visible/fixed in
the column per explicit user request — `ColorPickerButton`/`open_color_picker()` are gone) — `set_paint_color`/
`get_paint_color`/`color_changed` (every live drag tick) /`color_committed` (fires once
`COMMIT_DEBOUNCE_SEC` passes with no further ticks — `ColorPicker` has no native popup-close/release
signal to hook the way `ColorPickerButton.popup_closed` did, so a restarting one-shot `Timer` stands
in — or atomically alongside a history pick), a warning-colored outline + tooltip via
`set_color_warning` when the color collides with a registered texture marker, see
`.claude/docs/TEXTURES.md`) + a click-to-reselect recent-colors history strip (mirrors the
`RecentColors` autoload now, see "Every ColorPicker: one shared config + Alpha slider + Recent
Colors" below — `_rebuild_history_row` re-reads `RecentColors.history()` on its `changed` signal;
pushed by `editor_shell._push_color_history` after a "Set to Flat"/"Set to Texture" apply or a
Flat-section live-recolor commit, never gradients or a picker's own live-drag ticks). Carries no gradient state at
all — "Set to Gradient" always applies current-color→black, freshly derived from this bar's own
color on every apply, see Standing decisions "Gradient fills"); the relocated Flat/Gradient/Texture
`ToolButton`s — **momentary "Set to X" actions since 2026-08-12, not click-to-paint tool buttons**
(reusing `ToolBar.Btn`'s own enum values so `editor_shell._on_toolbar`'s existing dispatch needs no
changes; NOT in any `ButtonGroup` — there's no "currently active" one of the three to reflect
anymore, see Standing decisions "Paint column"); a 3-way **accordion** of `DockSection`s (Flat/
Gradient/Texture, exactly one open at a time — `PaintPanel.expand_section`/`_on_section_toggled`/
`_enforce_single_open`) holding each kind's own properties: Flat is a bare hint (recoloring is just
"drag the picker above while this is open"), Gradient's content IS `gradient_slot()` (`GradientPanel`
parented in exactly as before — its own expand/collapse now controls the panel's visibility, so
`editor_shell` no longer `.show()`/`.hide()`s it directly, see `.claude/docs/GRADIENTS.md`), Texture
holds a linked-recipe read-out (`set_texture_target_label`) + a hint pointing at the Textures dock.
The accordion auto-syncs to the sole selected face's own paint kind
(`editor_shell._sync_paint_target_from_selection`, see Standing decisions "Paint column"); `ToolBar` = **docked left tool column** (flat panel, matches the right dock; full canvas-row height) (tall `ToolButton`s = custom-drawn glyph + label + shortcut keycap, accent-highlighted when active; a 2x2 grid of 4 half-width Add-shape buttons — Square/Triangle/Circle/Capsule (`Btn.ADD_SQUARE`/`ADD_TRIANGLE`/`ADD_CIRCLE`/`ADD_CAPSULE`, only Square has a default key, `Q`) — ahead of the rest of the column; right-clicking ANY of the 4 opens `ShapePickerPopup` for the 3 shapes without a grid slot (`Btn.ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON` stay real logical ids/`ShortcutActions.TOOL_ADD_*` entries — still rebindable, no toolbar button of their own — see Standing decisions "Add tool's shapes: a 2x2 grid, plus a popup for the rest"); Circle shares Diamond's unit corners but its 4 boundary edges are bowed `CurveKind.CUBIC` arcs, not straight, and Capsule (2 straight sides + 2 semicircle caps, 6 vertices/6 edges) reuses Circle's own per-quarter-arc kappa offsets directly for its 4 curved edges — see Standing decisions "Circle and Capsule shapes reuse curved-edge machinery"; the Line button sits next to it, default key `E`; Paint/Gradient/Pattern no longer sit in this column at all — moved into `PaintPanel` (see above) by the 2026-08-10 painting-tools reorg, reusing this panel's own `Btn` enum values/`ShortcutActions` entries; since the 2026-08-12 redesign they're momentary "Set to X" actions with no `ButtonGroup` membership at all (not shared with `ToolBar.button_group()` anymore — there's nothing exclusive about them to keep in sync), so `Btn.PAINT`/`GRADIENT`/`PATTERN` stay real dispatch ids with no button slot here, same "logical id, no grid slot" idiom `Btn.REFERENCE`/`ADD_DIAMOND` already used; a momentary "Center" button (`center_view_pressed` → `CanvasView.center_on_content`, recenters pan on the doc's content bbox without touching zoom — Tile Grid used to sit in this slot, moved to `ViewOptionsPanel` above) sits near the end of the column; a spacer fills the rest of the column (the gear "More" button that used to sit here was removed 2026-08-01 — Settings now opens from a ribbon button, see `main/` below and Standing decisions "Unified Settings panel"); Grid Scale Up/Down are momentary actions outside `_group`/the `Btn` enum same as before, backed by a rebindable `ShortcutActions` id (`GRID_SCALE_UP`/`_DOWN`) whose keycap `refresh_keycaps()` paints on the button; Mirror Shape and Copy Curve are each **one single trigger button + a floating `DirectionPickerPopup`** (`Glyph.MIRROR_SHAPE_MENU`/`Glyph.MIRROR_CURVE_MENU`, a 4-way compass icon), not 4 inline buttons — reversed from the original one-row-of-4-per-family layout the same day it shipped, since 8 always-visible directional buttons crowded the column; clicking the trigger emits `mirror_shape_menu_requested`/`mirror_curve_menu_requested(global_rect)`, and `editor_shell` owns the actual `DirectionPickerPopup` instances (`_mirror_shape_popup`/`_mirror_curve_popup`, built once via `.setup(glyph, tooltips)`, same "shell owns the popup, toolbar only emits an open request with a global_rect" idiom as `TileGridScalePopup`/`ViewOptionsPanel.tile_grid_scale_requested`) — the popup's own 4 `ToolButton`s (`TopologyOps.MirrorShapeDir` order) emit `dir_chosen(dir)`, wired straight to `_on_mirror_shape_requested`/`_on_mirror_edge_curves_requested`, the same handlers the 4 individual `ShortcutActions.MIRROR_SHAPE_*`/`MIRROR_CURVE_*` keyboard shortcuts call directly (unaffected by this UI change). `ToolBar.set_mirror_shape_enabled`/`set_mirror_curve_enabled` now grey out just the one trigger button. None of the 3 direction families (Mirror Shape/Copy Curve/Flip Shape) ship a default keybinding for their directional actions — the trigger's small corner "modifier + compass" badge (`ToolButton.set_dir_mod`, drawn by `_draw_mini_compass`) only lights up once the user rebinds them consistently via the Settings dialog: `ToolBar._shared_family_modifier(shortcuts, expected: Dictionary[StringName, PackedInt32Array])` (`refresh_keycaps()`'s one shared helper backing all 3 triggers) returns the common modifier label ("Shift", "Ctrl+Alt", ...) only if every action in `expected` resolves to exactly one combo whose keycode is among that action's own allowed arrow keycode(s), all sharing one non-empty modifier — Mirror Shape/Copy Curve pass a single specific arrow per direction (4 entries, `left_to_right → KEY_RIGHT` etc.), while Flip Shape passes 2 entries each allowing EITHER arrow of its axis (`FLIP_SHAPE_HORIZONTAL → [KEY_LEFT, KEY_RIGHT]`, `FLIP_SHAPE_VERTICAL → [KEY_UP, KEY_DOWN]`) since a flip is symmetric and doesn't care which side triggered it. Copy Curve only overwrites curve shape on an edge's already-existing mirrored counterpart (`TopologyOps.mirror_edge_curves`), never creating/moving geometry the way Mirror Shape does — gated in Edge or Curve mode with 2+ edges selected (`editor_shell._refresh_mirror_curve_enabled`). A third family, **Flip Shape** (`_flip_shape_trigger_btn`, `Glyph.FLIP_MENU`, `flip_shape_menu_requested`), only ever offers 2 directions (`TopologyOps.FlipDir.HORIZONTAL`/`VERTICAL` — `DirectionPickerPopup.setup()` gained an optional `dirs: Array[int] = DIRS` param so Mirror Shape/Copy Curve's 4-way default stays untouched) — briefly split into 2 plain half-width buttons (2026-08-09) and reverted the same day back to the single trigger+popup shape, since a single button + `refresh_keycaps()`'s combined-badge idiom already covers it once the shared logic (below) was generalized past exactly-4-directions. Unlike either sibling, `TopologyOps.flip_shape` never creates/destroys an id — it reflects every vertex (+ curved-edge `cp1`/`cp2`, + reverses each touched face's `loop` to keep winding canonical) already in the selection in place about the selection's own bbox center, gated by the exact same Shape-or-Face-mode-+-non-empty-selection predicate as Mirror Shape (`editor_shell._mirror_shape_mode_active`, shared verbatim rather than duplicated); docked panels (`FileSystemPanel` (projects-dir browser: recursive tree of `.svgart` files + subfolders, custom-drawn `_Row` rows with folder/file glyphs, chevron expand/collapse, hover-only trash delete, double-click inline rename, right-click context menu (Open/Rename/Delete); signals: `open_requested`, `new_requested`, `refresh_requested`, `rename_requested`, `delete_requested`; sits in a 200px dock column between the toolbar and canvas; `refresh(root, active_path)` rebuilds the list, active row accented); `LayersPanel` — custom-drawn rows (inner `_Row extends PanelRow` — `ui/panel_row.gd` owns the shared row idiom: hover/active painting, hover-only trash, inline rename; FileSystemPanel's rows extend it too) with eye/lock glyphs and native drag-and-drop reorder, full-width "Add Layer" row below the list; a layer with shapes on it shows a chevron (same idiom as FileSystemPanel's folder tree; expand state persists across sessions per asset, see Standing decisions "Layers panel UI state persists per asset") that lists one indented `_ShapeRow` child per `TopologyOps.layer_shapes` entry ("Shape 1", "Shape 2", ... or a custom name), its own eye toggle, double-click rename, and drag-to-reorder scoped to same layer + kind, see Standing decisions "Per-shape hide, rename, reorder"); multiple `_ShapeRow`s can be grouped via right-click → "Group" (once ≥2 same-layer EDGE-kind rows are multi-selected) into a `_GroupRow` (own chevron/eye/rename, right-click → "Ungroup", member rows indented one level deeper — see Standing decisions "Line groups" and `.claude/docs/LINE_GROUPS.md`). **The panel owns a genuine, persistent multi-select of its own** (2026-08-02 (6); `_selected_shape_keys`/`_selected_group_ids`/`_selected_layer_ids`, superseding the old ctrl/shift-only `_group_multi_selected` outline outright) — a plain click on a layer/shape/Group row replaces the whole selection with just that row (highlighted via the base `_is_active` bg, `set_multi_selected`'s outline is gone), ctrl/shift-click toggles it in/out; selecting a layer row expands to every one of its current children (`_select_layer_children`/`_deselect_layer_children`), so the layer row itself highlights only when ALL its children are selected (`_all_children_selected_from` — tri-state-checkbox-tree semantics; a childless layer tracks a direct flag in `_selected_layer_ids` instead, since there's nothing to expand into). `panel_selection_changed(shapes)` fires on every change, carrying every selected shape/Group-member as `{"kind","seed_id"}`; `editor_shell._on_panel_selection_changed` resolves each via `TopologyOps.connected_component`, unions the vertices, and feeds `CanvasView.set_edit_focus` — the one place canvas edit-focus is set from the panel (see the `CanvasView` bullet above), deliberately separate from the real `SelectionModel`. Right-clicking a single shape row instead offers "Select Vertices"/"Select Edges"/"Select Faces"/"Select Shape" (or "Select Line" for an EDGE-kind row, which also omits "Select Faces") next to "Duplicate" — `LayersPanel.shape_select_kind_requested(kind, seed_id, select_kind)` (`select_kind` a `SelectionModel.Kind`, or the `LayersPanel.SELECT_ALL` sentinel for the whole-component "Select Shape"/"Select Line") is the actual opt-in path into the real `SelectionModel`, and `editor_shell._on_layer_shape_select_kind` also switches the toolbar's Edit mode (`_tools.set_edit_mode`) to match; the reverse direction also holds for real selection — `refresh`'s trailing `selected_faces`/`selected_edges`/`selected_vertices` params (canvas `SelectionModel` contents, passed by `editor_shell._refresh_layers()`) also mark a shape row `_is_active` (auto-expanding its layer/Group so the highlight is visible) whenever ANY canvas selection touches that shape, so selecting/deselecting on canvas mirrors into the dock too — see DEVLOG 2026-08-01 (6); hovering one instead emits `shape_hover_requested(kind, seed_id)`/`shape_hover_cleared`, routed to `CanvasView.set_hover_preview`/`clear_hover_preview` (a `{"vertices","edges","faces"}` id-set overlay that widens the existing single-element `_hover_kind`/`_hover_id` hover styling in `_draw_faces_and_edges`/`_draw_vertices` to every element of the shape at once, without touching `_selection`); Outline panel + outline-style popup editing — see `.claude/docs/OUTLINE_STYLES.md`; Texture panel + graph editor — see `.claude/docs/TEXTURES.md`; `DockSection` (collapsible titled wrapper for one right-dock panel: divider + ▸/▾ header button, expanded state Settings-persisted per section title, optional take-leftover-height flag — wraps the right dock's Layers/Outline/Reference sections AND the whole Textures column); `StatusBar` (bottom strip; `set_export_status(ok)` shows the autonomous atlas export's last result — see Standing decisions "Atlas Export")); `ColorEditPopup` (live recolor picker, Enter/click-out commit · Esc cancel; the shell's shared instance now handles ONLY the layer color-tag editor — plain face/edge recolor moved to the middle-click eyedrop + selection-driven Flat-section live-recolor (see the Color popup standing decision), so `_on_popup_color_preview`/`_on_recolor_commit`/`_on_recolor_cancel` no longer branch on anything else; gradient stop colors are edited directly in the embedded `GradientPanel` instead, see `.claude/docs/GRADIENTS.md` — `OutlineStylesController` owns its own instance for outline editing (see `.claude/docs/OUTLINE_STYLES.md`), `LineToolController` owns its own instance (`edit_segment` mode) for standalone-line segment/whole-line raw-stroke editing (see `.claude/docs/LINE_GROUPS.md`)); `SettingsDialog` (opened from the file ribbon's "Settings" button, see `main/` below — see Standing decisions "Unified Settings panel"; four expandable `DockSection`s: "General" (tile period, 0 = freeform, current doc only — see Standing decisions "Infinite canvas", export px/cell, canvas zoom base), "Atlas Export" (page size, target dir + Browse), "Display" (debug-log/curved-faces toggles, curved-faces applies to current doc too), "Keyboard Shortcuts" (embeds `ShortcutsSection` directly, no nested popup)); `ShortcutsSection` (`ui/shortcuts_section.gd` — chip rows, capture-next-key, conflict-reject, reset, `handle_key_input`/`cancel_capture` driven by the owning `SettingsDialog`'s own `window_input`/`popup_hide`); `FileDialog`s for open/save-as, plus `SettingsDialog`'s atlas target-dir Browse — see `.claude/docs/ATLAS_EXPORT.md`.
- `main/` — `editor_shell.gd` / `.tscn`: thin coordinator, owns active `AssetDocument`; `_adopt_document(doc, path)` swaps it in and runs the whole-document UI refresh (`_refresh_for_document()`). Composed with feature coordinators it holds (downward calls, upward signals): `TextureWorkspace` — see `.claude/docs/TEXTURES.md`; `OutlineStylesController` — see `.claude/docs/OUTLINE_STYLES.md`; `AtlasExportCoordinator` — see `.claude/docs/ATLAS_EXPORT.md`; `LineToolController` (owns the middle-click segment / shift+click whole-line raw-stroke editor popup + session) — see `.claude/docs/LINE_GROUPS.md`.

## Domain model — planar graph (straight or curved edges) with faces
**Shared-vertex** topology so moving one point updates every edge/face using it:
- **Vertex** — `int id → Vector2` grid-space position, integer-valued by convention everywhere
  except Duplicate & Scale's Free mode, which can place a vertex genuinely off-grid — see Standing
  decisions "Vertices stay integer grid coords, by convention".
- **Edge** — `id → { a, b, layer, stroke:Color, width:float, roughness:float, bowing:float, sketch_passes:int, dash_length:float, dash_gap:float, cap:int, join:int, line_count:int, line_gap:float, curve:CurveKind, cp1:Vector2, cp2:Vector2 }`.
  `curve` is STRAIGHT (default) / QUAD / CUBIC. `cp1`/`cp2` are fractional **offsets**, not absolute
  positions — QUAD's `cp1` offsets the chord midpoint (only one handle); CUBIC's `cp1`/`cp2` offset
  endpoints `a`/`b` respectively (Inkscape-style, each handle follows its own node). All curve math
  (`sample`, `abs_controls`, `svg_tail`/`oriented_svg_tail`, `subdivide`, `nearest_t`, `cycle_kind`)
  lives on `EdgeData` — canvas, exporter, picker, and topology ops all call into it rather than
  duplicating bezier formulas. No id-link to a template anymore — see Standing decisions "Outline
  styles" / `.claude/docs/OUTLINE_STYLES.md`; `stroke`/`width` are always the resolved, render/
  export-ready values, and `width` is in **grid-cell units** (same convention as a vertex coordinate
  — 1.0 = one full cell wide), scaled to px at each render site (`CanvasView` by `_base_cell_px *
  zoom`, `SvgExporter` by `px_per_cell`).
- **Face** — `id → { loop:PackedInt32Array of vertex ids, layer, fill:Color, gradient:FaceGradient,
  pattern_recipe:int }`; a closed loop. Renders/exports as a straight polygon, or — per-document
  `AssetDocument.curved_faces` — as a path walking each boundary edge (straight or bowed) in the
  loop's direction. `gradient` (null: none — see `.claude/docs/GRADIENTS.md`) overrides the flat
  fill and wins outright if set; `pattern_recipe` (-1: unlinked — a `TextureRecipe` id, see
  `.claude/docs/HAND_PAINTED_TEXTURES.md`) is the next priority, tinted by `fill`; either way `fill`
  is kept as a resolved-cache color (the gradient's first stop, or the chosen pattern tint) for code
  that reads it directly.
- **Layer** — `id → { name, visible, locked, order }`; z-order = layer order; entities reference layer id.

Vertex coords are whole-number grid cells by convention (stored as `Vector2`, not `Vector2i` — see
Standing decisions below); curve handles are fractional grid-space `Vector2` offsets. Export scales
cells → pixels via `px_per_cell` (straight → `<line>`/`<polygon>`, curved → `<path>` with `Q`/`C`
commands) — losslessly for fractional vertices too, via `SvgExporter._fmt_num`/`_fmt_point`.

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
- **A "shape" = face (loop, fill) + its boundary edges (stroke, width, resolved outline fields).** `add_polygon_shape` builds any N-corner shape (face + N edges); `add_default_shape` is its square wrapper; insert/dissolve ops keep edges + face loops in sync (and carry an edge's stroke/width/dash/cap/join/etc along, see `.claude/docs/OUTLINE_STYLES.md`). A shape has no outline at creation time — it's set explicitly afterward via the Layers panel's "Set Outline".
- **Open lines (the Line/pen tool) are standalone edges with no face — reverses the old "closed shapes only" deferral.** The data model never actually required face membership (`EdgeData` has no `face_id`; rendering/picking/persistence/export are all edge-agnostic), so this only needed a creation gesture: `LineTool` (toolbar `Btn.LINE`/`ToolController.Id.LINE`, default key `L`) click-chains points (`TopologyOps.vertex_at_or_create` reuses shared vertices), previewed live via `CanvasView.set_line_preview`/`clear_line_preview`. Clicking the last-placed point again, pressing Enter (`ShortcutActions.GESTURE_CONFIRM` → `Tool.confirm()`/`ToolController.confirm_active()`), or switching tools (`deactivate()`) commits the chain as one undo step via `TopologyOps.add_open_polyline` (no face, ever — by design); Esc (`cancel()`) abandons it instead; right-click pops the last point. New line edges get a fixed black/thin default, same "no outline template until you set one" convention shapes now follow — see `.claude/docs/OUTLINE_STYLES.md`.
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
  toolbar button (Add/Reference/Line/Paint/Gradient) keeps the old always-activate
  behavior — `_refresh_tool_ui()` re-presses those after any native `ButtonGroup.allow_unpress`
  self-unpress, so only the 5 mode buttons are actually toggle-off-able. **Real bug this surfaced and fixed**: `ToolController.set_edit_mode`
  used to unconditionally call `_active.deactivate()` when switching into a mode — a crash the first
  time it ran with `_active == null` (Esc's "return to no tool" step already reached this state pre-
  existing this change, just rarely, since most post-Esc actions went through the null-safe
  `set_active` path instead); now null-guarded. See `tests/unit/tool_controller_test.gd`.
- **Curved edges (quadratic/cubic bezier) — bending is Curve mode's job only, never Edge mode's.** Reverses the old "straight lines only" deferral. An edge's `cp1`/`cp2` are fractional **offsets** (not positions) so a curve rides along for free when its vertices move/mirror — see Domain model above. **Curve mode** (toolbar/`5`) is the sole interaction path: shows the hovered/selected edge's handle(s) (a single chord-midpoint handle for QUAD, both endpoint-anchored handles for CUBIC — a fresh edge's offset is zero, so it's invisible until dragged), press-on-handle bends/drags it (lazy-undo, `EditTool._drag_handle`/`_try_grab_handle`), press elsewhere on the chord selects without moving the body, right-click straightens (`curve = STRAIGHT`, data kept in case you cycle back), and `C` cycles STRAIGHT→QUAD→CUBIC on the lone selected edge (`EditTool.cycle_curve_kind`). **Edge mode never shows or grabs a handle** — pressing anywhere on an edge there, including the old handle's exact spot, just selects/moves the edge body like any other point on the chord; switch to Curve mode to bend it. The handle drag always snaps to the nearest 0.1 grid cell (decimal-grid resolution, unconditional — no toggle, see "Curve/gradient handle drags always snap to the decimal grid" below) and magnet-snaps toward another curve handle's x/y in the same shape when close. Faces bow their fill to match a curved boundary (`AssetDocument.curved_faces`, Settings-seeded default + per-doc override, SettingsDialog checkbox) — **on by default** so a bowed edge never looks clipped by a flat fill; toggle off for the old flat-polygon-fill behavior.
- **Multi-handle curved edges — optional extra "force" handles per curve slot, default off (a curve
  still has exactly its usual 1 (QUAD)/2 (CUBIC) handles until the user explicitly adds more).**
  `EdgeData.extra_cp1`/`extra_cp2` (`Array[Vector2]`, empty by default) hold additional offsets for
  the `cp1`/`cp2` slot; the point actually fed into the bezier for that slot
  (`EdgeData.effective_cp1`/`effective_cp2`) is the arithmetic mean of the primary offset + its
  extras — mathematically identical to averaging what each handle would draw alone (a bezier is
  linear in its control point), so no new curve type, no polyline flattening, and no new SVG syntax
  is needed: `abs_controls` (the one choke point `sample`/`svg_tail`/`oriented_svg_tail`/`subdivide`
  all read control points through) just swaps `cp1`/`cp2` for the blended point, so a multi-handle
  QUAD/CUBIC edge still exports as exactly one `Q`/`C` command. `EdgeData.handle_points()` still
  exposes every individual handle (primary + extras, per slot) for picking/dragging/drawing —
  `_handle_layout()` is the one place that knows the flat index ↔ (slot, is_extra, extra_idx)
  mapping, used by `handle_points`/`handle_anchors`/`set_control_from_world`/`add_extra_handle`/
  `remove_extra_handle`/`handle_is_extra`. Curve mode only: **Ctrl+click on an already-curved edge's
  body** (`EditTool._try_add_extra_handle`) adds a new extra handle at the slot nearest the click
  (always slot 0 for QUAD; whichever end the click is nearer to for CUBIC) and immediately starts
  dragging it, one undo — same "press-on-body commits + drags in one gesture" idiom Vertex mode's
  insert-on-edge uses; only reachable when `_try_grab_handle` didn't already grab an existing handle
  first. **Right-click an extra handle removes just it** (`EditTool._try_remove_extra_handle`); a
  right-click anywhere else in Curve mode (including on the primary handle) still straightens the
  whole curve, unchanged. `CanvasView._draw_curve_handles` draws one anchor→handle guide line + dot
  per `handle_points()` entry (`ThemeProvider.COLOR_CURVE_HANDLE_EXTRA`/`_LINE_EXTRA`, a distinct
  violet from the primary handle's yellow). `TopologyOps.mirror_edge_curves` mirrors each
  `extra_cp1`/`extra_cp2` entry the same way it mirrors the primary (including the CUBIC
  slot-swap-on-reversed-a/b rule). `EdgeData.subdivide()`/`TopologyOps.insert_vertex_on_edge`
  deliberately **collapse a split curve's two halves to a single primary handle each** (their
  `curve_a`/`curve_b` result dicts only ever carry `curve`/`cp1`/`cp2`, never extras) — splitting N
  extra handles into two consistent N-handle halves isn't well-defined the same way a single bezier
  split is, so this is an explicit simplification, not an oversight. `AssetDocument.FORMAT_VERSION`
  37.
- **Per-shape z-order (bring to front / bring forward / send backward / send to back) — a "shape"
  (face + its boundary edges, same unit `boundary_edge_ids` already defines) reorders as one, even
  though `FaceStore` and `EdgeStore` keep independent paint orders.** Reverses the old "z-order is
  just accidental dict insertion order" state of affairs: both stores now carry an explicit
  `_order: Array[int]` (mirrors `LayerStore._order`'s proven pattern — flat, spans every layer,
  since cross-layer relative order is never observed, only same-layer neighbors are), with
  `bring_to_front`/`send_to_back` (erase + append/insert-at-0 — global-array-end is trivially also
  same-layer-end) and `bring_forward`/`send_backward` (swap with the adjacent same-layer sibling
  found via `ids_in_layer`, no-op at that layer's own front/back edge). `TopologyOps
  .bring_selection_to_front`/`send_selection_to_back`/`bring_selection_forward`/
  `send_selection_backward(doc, face_ids, edge_ids)` apply an op to a selection, cascading each
  selected face to its boundary edges (deduped against edges also selected directly — e.g. Shape
  mode's `connected_component` already selects both). Two entry points share this one pure path:
  keyboard (`ShortcutActions.SEL_BRING_TO_FRONT/SEL_BRING_FORWARD/SEL_SEND_BACKWARD/
  SEL_SEND_TO_BACK`, defaults Home/PageUp/PageDown/End, "Arrange" category — works in any mode,
  covers standalone `LineTool` edges too) and a canvas right-click context menu, but the menu is
  scoped to **Face and Shape mode only** — those are the only modes where `EditTool.on_secondary`
  was already a no-op (Vertex/Edge/Curve modes' right-click already means dissolve/insert/
  straighten respectively, left untouched). `EditTool.ensure_selected(kind, id)` (public wrapper
  around the existing private `_select_target`) lets `editor_shell._on_canvas_arrange_menu` select
  a not-yet-selected hit the same way a plain click would (Shape mode still expands to the whole
  connected component) before popping `_arrange_menu`, a `PopupMenu` built once whose item labels
  are rebuilt from live `ShortcutMap.display_strings()` on every open (so a rebind via
  `SettingsDialog`'s Keyboard Shortcuts section shows immediately). `FaceStore`/`EdgeStore.to_json` gained an explicit `"order"`
  array (old files fall back to `items` dict order, their de-facto order already) — see FORMAT_VERSION 23 below.
- **Per-shape hide, rename, reorder — the Layers panel's shape rows (same "shape" unit as z-order
  above) gained their own eye toggle, double-click rename, and drag-to-reorder, mirroring what
  layer rows already had.** `FaceData`/`EdgeData` gained `hidden: bool` and `name: String` (empty =
  no override); `FaceStore`/`EdgeStore.set_hidden`/`set_name` mirror the existing `set_layer`
  setter shape. Hide is **editor-only** — `CanvasView._draw_faces_and_edges` and
  `Picker.topmost_face`/`nearest_edge` skip a hidden face/edge, but export/atlas bake are
  untouched (deliberately narrower than hidden **layers**, which do skip export — see
  `face_boundary_sampler.gd`/`SvgExporter`'s `layer.visible` checks). **Vertex handles follow
  per-shape hide too (2026-08-01)** — `CanvasView._vertex_on_visible_layer` now also requires an
  owning edge/face be unhidden, not just its layer visible, so a shared vertex only keeps showing
  if some OTHER visible+unhidden owner remains (reverses the original "ANY owner visible" rule);
  `Picker` vertex pickability is untouched (vertices stay pickable regardless — a separate,
  deliberate rule, see Picker's own doc comment). `TopologyOps.set_shape_hidden(doc, kind, seed_id, hidden)` cascades the whole shape unit
  (a FACE-kind row hides the face + its boundary edges together, via `boundary_edge_ids`; an
  EDGE-kind row hides every edge in its standalone chain); `set_shape_name` sets the seed face's or
  seed edge's `name` directly (a chain's name lives on its seed edge only). Reorder
  (`TopologyOps.reorder_shape`) reuses the existing per-shape z-order cascade
  (`bring_selection_forward`/`send_selection_backward`) stepped one notch at a time to the drop
  target's position — deliberately not a bespoke splice, so it stays consistent with the arrow-key
  Arrange actions for free. **Cross-kind drag is rejected outright** (`_ShapeRow._can_drop_data`
  checks same layer + same kind before accepting the drop) — a FACE-kind and EDGE-kind shape's
  relative order still has no visual effect within one layer (`CanvasView._draw_faces_and_edges`
  draws a layer's standalone lines after all of that same layer's faces regardless of either
  store's own z-order, see "Outline/face paint order follows z-order" below for why that's the one
  ordering FaceStore/EdgeStore's independent `_order` arrays genuinely can't express), so there's
  nothing a cross-kind position within a layer could actually change on screen — cross-LAYER order
  is a different story now, see below. `AssetDocument.FORMAT_VERSION` bumped to 29 for the two new
  optional fields; an old file has neither key, so it falls back to visible/unhidden + the auto
  "Shape N" label, same as a freshly-created face/edge.
- **Per-shape outline toggle (2026-08-05) — a second, narrower draw toggle on the same shape rows,
  next to the eye: hides just the outline (stroke), keeping the fill/shape itself visible and fully
  pickable.** Sits in the row's own dead space between the name and the eye (`_ShapeRow
  ._right_reserved_w()`, same reservation idiom the layer row's `_Row` already uses for its own
  eye+lock pair) — a short line sample at the shape's actual resolved stroke color/width (blank,
  no hit target, if the shape has no real outline to begin with: transparent or zero-width, see
  `TopologyOps.shape_outline_info`, first boundary/chain edge is representative — same
  first-edge-is-representative simplification used throughout this outline surface). `EdgeData` gained
  `outline_hidden: bool` (`EdgeStore.set_outline_hidden` mirrors `set_hidden`) — deliberately an
  EDGE-only field, not touching `FaceData`/`EdgeData.hidden` at all, so a shape's fill and outline
  can now be independently visible. `TopologyOps.set_shape_outline_hidden(doc, kind, seed_id,
  hidden)` cascades over the exact same edge set `set_shape_hidden` does (a FACE-kind row's
  boundary edges, an EDGE-kind row's standalone chain). Draw-only, narrower than the eye toggle
  above: `CanvasView._draw_one_edge` skips a stroke when `outline_hidden` (alongside its existing
  `hidden` check), but `Picker` is untouched either way — an outline-hidden edge stays fully
  grabbable/editable, matching "keeping the shape visible" (i.e. interactive) even though its
  stroke isn't drawn. `AssetDocument.FORMAT_VERSION` bumped to 33 (then 34 the same day for the
  outline redesign below); an old file has no `"outline_hidden"` key on any edge, falls back to
  false/outline-visible. **Split into two separate controls (2026-08-06), reversing the initial
  single-swatch design** (the interim "widened to 3x `EYE_W` with an on-hover eye-glyph swap"
  state above is gone): the swatch (`_outline_x()`, unchanged width/position — a short line sample
  at the shape's resolved stroke color/width) now only opens the whole-shape outline editor on
  click (`_ShapeRow.outline_edit_requested` → `LayersPanel.shape_whole_edit_requested`, the same
  signal middle-click-on-a-line and the "Edit Outline" context-menu item already used —
  `editor_shell._on_shape_whole_edit_requested` needed no changes), no hover-to-eye swap anymore.
  Visibility moved to its own dedicated button (`_outline_eye_x()`, `EYE_W` wide, sits between the
  swatch and the shape-visibility eye) drawn with `_draw_eye_angular` — a straight-edged
  (non-rounded) eye glyph, deliberately distinct from `_draw_eye`'s rounded shape-visibility one so
  the two read as different actions at a glance; still fires `toggled_outline_visible` →
  `shape_outline_visibility_set` exactly as the swatch used to. `_right_reserved_w()` grew to
  reserve both the swatch and the new eye button's width. No `FORMAT_VERSION` bump — pure UI
  reshuffle, `EdgeData.outline_hidden` unchanged.
- **Outline/face paint order follows layer + shape z-order (2026-08-06) — reverses the old flat
  "every face in the document, then every edge in the document" two-pass draw.** Bug: an edge
  (outline) on a back layer/shape rendered over a face on a front layer/shape, since `CanvasView`
  used to run `_draw_faces()` (ALL layers) fully before `_draw_edges()` (ALL layers) even started —
  z-order was only ever respected *within* one already-fully-drawn pass, never *between* the two
  passes. Merged into one `_draw_faces_and_edges()`, per layer (`_doc.layers.order()`, unchanged):
  for each face in that layer's own z-order, draws its fill then immediately its own boundary edges
  (`TopologyOps.boundary_edge_ids`, tracked in a `covered` dict) — so a later (more-front) face's
  fill correctly paints over an earlier shape's boundary stroke, and a later *layer*'s faces/edges
  correctly paint over an earlier layer's, matching what `LayersPanel`/z-order actions already
  implied but the renderer didn't honor. Standalone (non-boundary) lines in the layer draw last,
  same relative "after this layer's shapes" placement the old flat pass gave every edge — just now
  scoped per layer instead of globally, so a line at least stays behind the *next* layer's faces.
  Per-edge draw logic (ribbon/sketchy/curved/straight, hover/selection/off-grid coloring) is
  unchanged, just extracted into `_draw_one_edge(e, eid, layer_opacity)` so both the boundary-edge
  and standalone-line call sites share it. **Still NOT fixed, by design**: a standalone line vs. a
  face on the exact same layer — `FaceStore`/`EdgeStore` keep independent z-order arrays with no
  cross-kind comparison (see "Per-shape hide, rename, reorder"'s "Cross-kind drag is rejected
  outright"), so there's no ordering to read; the standalone-lines-drawn-last-per-layer choice above
  is the same default the flat pass already had, just narrowed in scope, not a genuine fix for that
  one remaining case.
- **Line groups — the Line tool got a fixed black/thin default, per-segment/whole-line raw-stroke
  editing, and Groups (multiple shapes — FACE and/or EDGE, freely mixed — as one Layers-panel layer
  child).** New lines no
  longer inherit the shared `ctx.stroke_color`/`width`/`outline_style` (those `ToolContext` fields
  don't exist at all anymore, see Standing decisions "Outline styles") — `LineTool._finish()` always
  passes `Color.BLACK`/width `0.1` (relying on `TopologyOps.add_open_polyline`'s own defaults for
  everything else), so per-segment styling only ever happens after the fact. Middle-click a
  standalone line edge opens a full width/cap/join/dash/color editor scoped to just that edge
  (`RawStrokeEditSession`, `ColorEditPopup.edit_segment`, `LineToolController`) — a FACE's boundary
  edge instead opens the same editor scoped to the whole shape's boundary at once (generalized by
  the outline redesign, see Standing decisions "Outline styles"). Shift+left-click a standalone edge instead edits every
  segment in its whole connected chain at once (`ToolController._on_pressed` intercepts the click
  before any tool sees it, same as middle-click already does, tool/mode-independent); shift+click on
  a face's boundary edge is unaffected. Middle-click on a line's row in the Layers panel is the
  dock-side equivalent of shift+click (also whole-line; a FACE-kind row ignores middle-click), and
  an EDGE-kind row without a custom name falls back to "Line N" instead of "Shape N" (a FACE-kind
  row still falls back to "Shape N" — purely a display default, `TopologyOps.set_shape_name` still
  wins). **A "Group" is a sub-layer (2026-08-11, reverses the original `GroupData`/`GroupStore`
  design) — created via Layers-panel multi-select (ctrl/shift-click shape rows, any kind) →
  right-click → "Group"**, which calls `TopologyOps.create_group` to mint a real sub-layer (see
  "Layers panel ... sub-layers" below) and reassign the selected shapes onto it via
  `move_shape_to_layer`, instead of a separate `GroupData` row + `group_id` stamp. Since a "Group" is
  now an ordinary sub-layer, it gets opacity/color-tag/Delete/rename/reorder/merge-down/full drag-
  and-drop for free — no bespoke `_GroupRow` UI class left. "Ungroup" (`TopologyOps.ungroup`) moves
  every member back to the parent layer and deletes the now-empty sub-layer. Dragging a shape row
  onto an existing "Group" sub-layer's own row reuses the same generic shape→layer drag-drop path
  every layer row already has. A legacy file's old `groups`/`group_id` data migrates into a real
  sub-layer on load (`AssetDocument._migrate_legacy_groups`, `FORMAT_VERSION` 38) rather than being
  dropped. Full design + history: `.claude/docs/LINE_GROUPS.md`.
- **Universal copy & paste — Ctrl+C/Ctrl+V for a shape selection (vertices/edges/faces) or a whole
  layer, working equally as same-document duplicate or cross-asset paste after switching documents
  via the FileSystem dock.** `ClipboardOps.copy_selection`/`copy_layer` extract a fully
  self-contained JSON blob (never a live doc reference — only one `AssetDocument` is ever resident,
  see "Single-file asset store" above, so copy must capture everything up front);
  `paste_selection`/`paste_layer` mint entirely fresh ids in the destination doc via a `vmap`, same
  idiom `TopologyOps.duplicate_layer` already uses — no positional dedup, matching that convention.
  `editor_shell._clipboard` holds the last copy on a field `_adopt_document` deliberately never
  resets, so it survives an asset switch the same way `ToolContext.mirror_region` does.
  `ShortcutActions.SEL_COPY` (Ctrl+C) is new; **Ctrl+V stays `REF_PASTE`, now unified** —
  `editor_shell._paste()` prefers the internal clipboard (selection-kind lands on the destination
  doc's active layer, offset `+1,+1` cells so it's visibly distinct and immediately draggable;
  layer-kind creates a new layer at zero offset) and only falls through to the pre-existing OS-image
  reference paste when the internal clipboard is empty. `LayersPanel`'s right-click menu gained
  "Copy Layer" next to "Duplicate Layer"; paste has no separate menu item since Ctrl+V is universal.
  **Single-shape duplicate (2026-08-01) reuses this same blob machinery at shape granularity** —
  `ClipboardOps.copy_component(doc, component)` builds the identical blob shape straight from a
  `component`-shaped Dictionary (`{"vertices","edges","faces"}`, not just what's directly
  `SelectionModel`-selected), sharing a `_build_blob` helper with `copy_selection`.
  `ShortcutActions.SEL_DUPLICATE` (Ctrl+D — `D`/`Shift+D` stay Duplicate & Scale's, unaffected) →
  `editor_shell._duplicate_selection()` copies + pastes the current canvas selection in one undo
  step onto the active layer (offset, never touching `_clipboard`). `LayersPanel`'s shape-row
  right-click menu offers "Duplicate" for a lone selected row (`shape_duplicate_requested` →
  `editor_shell._on_layer_shape_duplicate`), duplicating onto the shape's own layer regardless of
  the current canvas selection — **fixed 2026-08-03 to source that Dictionary from
  `TopologyOps.shape_component`, not `connected_component`** (the latter floods across any shared
  vertex into an unrelated touching shape — a real bug where deleting/duplicating one Layers-panel
  row also deleted/duplicated a neighboring shape it merely touched at one point; `editor_shell
  ._on_layer_shape_delete` had the identical bug, same fix). `shape_component` is the same
  non-flooding "shape" unit `layer_shapes`/`set_shape_hidden`/`reorder_shape` already use — a FACE
  seed is just that face + its own `boundary_edge_ids`, an EDGE seed is just its
  `standalone_chain_containing`. `connected_component`'s flooding stays correct and unchanged for
  every other caller (Shape mode click/drag, Mirror Shape, Duplicate & Scale, canvas Ctrl+D via
  `selection_target`) — those genuinely want "everything touching," only the Layers-panel row
  actions don't. **A second, narrower bug in the same area, also fixed 2026-08-03**:
  `boundary_edge_ids` dedups via `find_between`, so two adjacent faces sharing a border edge (not
  just a corner vertex) share the literal same edge id in both loops — deleting one face's row used
  to delete that shared edge outright too, breaking the OTHER still-existing face's boundary (losing
  its stroke/curve there) even though that face's own row survived. `TopologyOps.delete_shape(doc,
  seed_kind, seed_id)` is now the one place `_on_layer_shape_delete` performs the actual deletion —
  it deletes the face(s) first, then only deletes a candidate boundary edge if `is_standalone_edge`
  says it's no longer claimed by any other still-existing face afterward; skips it otherwise. Returns
  what was actually removed so the caller can reconcile `SelectionModel`. `shape_component` itself is
  unchanged (still correctly reports the shared edge as part of both rows' own sets) — the guard is
  specifically in the deletion step, since duplicating a shared edge is harmless (an independent
  copy) but deleting it isn't.
- **Directional duplicate naming (2026-08-11) — Duplicate (layer, Group, or a single Layers-panel
  shape/line row) special-cases a source name carrying a lone directional cue.** If the name's only
  "left"/"right" or isolated "L"/"R" (case-insensitive, set off from surrounding letters by anything
  else — space, underscore, digit, hyphen, or string start/end; `TopologyOps
  .opposite_directional_name`'s own doc comment covers why plain regex `\b` is wrong here — it treats
  `_` as a word char and would miss "eye_L") is found, the copy is named with the opposite term
  (case style preserved: ALL CAPS / Capitalized / lowercase) instead of the usual "<name> copy", AND
  its whole duplicated geometry is flipped horizontally in place (`TopologyOps.flip_shape`, reused
  as-is, about the copy's own bounding-box center — deliberately NOT repositioned to the character's
  actual other side, since the doc tracks no symmetry-axis reference that could do that correctly).
  So duplicating "eye L" lands a correctly mirrored "eye R", not a second left eye needing manual
  flip+rename. `opposite_directional_name(name) -> String` is the pure detector (empty string = no
  match = old behavior). `duplicate_layer` collects its own newly-created vertex/edge/face ids as it
  builds the copy and feeds them to `flip_shape` when a swap applies — since a "Group" is a
  sub-layer (see "Groups are sub-layers" above), duplicating one already gets this directional-name
  flip for free, no separate `duplicate_group` path needed anymore; the
  Layers-panel per-row path (`editor_shell._on_layer_shape_duplicate`) already had
  `ClipboardOps.paste_selection`'s raw id lists to work with (a direct match for `flip_shape`'s input
  shape) plus a new `TopologyOps.mapped_new_seed(kind, seed_id, comp, new_ids)` helper to find which
  new face/edge corresponds to the original named seed (`comp`/`new_ids` share index order by
  construction — see `ClipboardOps`' own header comment). That per-row path only fires when the
  source shape/line has an explicit custom `name` set — the auto "Shape N"/"Line N" label was never
  a real name to swap. See DEVLOG 2026-08-11 (2) for the two real duplicate bugs (missing
  `extra_cp1`/`extra_cp2`, and `duplicate_group` dropping a FACE member's boundary edges entirely)
  found and fixed while chasing the bug report that led here.
- **Add tool's shapes: Square/Triangle/Circle/Capsule sit in a 2x2 grid of real toolbar buttons;
  Diamond/Hexagon/Octagon live in a right-click popup off any of the 4 (2026-08-07, reversing the
  same day's own earlier "Square is the only real button" cut below).** `ToolBar._ready()` builds
  the 4 as two `HBoxContainer` rows of 2 half-width `ToolButton`s (`custom_minimum_size.x =
  ToolButton.BTN_SIZE.x * 0.5 - 2.0`, same half-width idiom the Grid Scale/Duplicate-&-Scale button
  pairs already used) inside one `VBoxContainer`, replacing the old single full-size
  `Btn.ADD_SQUARE` button. Right-clicking ANY of the 4 (`ToolBar._add_shape_btn`'s own `gui_input`-
  intercept, now shared by all 4 instead of only being wired onto Square) emits
  `add_shape_menu_requested(global_rect)`, opening `ShapePickerPopup` (`ui/shape_picker_popup.gd`,
  same "fixed option list, single-click, close-on-outside-click" `PopupPanel` shape
  `DirectionPickerPopup`/`TileGridScalePopup` use) listing just the 3 shapes without a grid slot
  (Diamond/Hexagon/Octagon — `ShapePickerPopup.SHAPES` shrank from the 5 it held right after Circle
  shipped, since Triangle and Circle moved into the grid); picking one (`shape_chosen(shape_type)`)
  is wired to `editor_shell._on_shape_picked`, unchanged. `Btn.ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON`
  stay real enum values and real `ShortcutActions.TOOL_ADD_*` ids (rebindable, dispatched by
  `editor_shell`, listed in `SettingsDialog`'s Keyboard Shortcuts section — see "Shortcuts can be
  fully removed, mouse-only" below) with no toolbar button of their own, same "N logical ids, one
  `ToolController.Id`" `_BTN_TO_SHAPE` disambiguation idiom as before, just narrowed from 5 popup-
  only shapes to 3. `ToolBar.set_active` only remaps those 3 to `Btn.ADD_SQUARE` now — Triangle/
  Circle/Capsule each light their own real button directly, reversing the "Square stands in for the
  whole Add family" behavior those 3 used to get before they had buttons of their own. Sizing/
  shortcut/persistence machinery (`AddShapeTool`'s scroll-adjustable `_half`, `SettingsKeys
  .EDITOR_ADD_SHAPE`) is untouched by this — purely a toolbar layout change.
- **Circle and Capsule shapes reuse curved-edge machinery (2026-08-07) — neither is a new geometry
  primitive.** Circle: `ShapeTypes.unit_corners(CIRCLE)` literally returns `unit_corners(DIAMOND)`
  (same 4 cardinal corners — re-deriving via `_regular_ngon(4)`'s `cos`/`sin` was tried first and
  reverted same day: trig noise (~1e-16) failed an exact `PackedVector2Array` equality test against
  Diamond's literal array even though the shapes are geometrically identical). What actually makes
  it round: its 4 boundary edges are real `EdgeData.CurveKind.CUBIC` arcs, not straight — `ShapeTypes
  .circle_edge_curves(half)` computes the standard 4-point "magic kappa" bezier-circle-approximation
  control offsets (kappa = `4.0/3.0 * tan(PI/8)` ≈ `0.5522847498`), applied via a new optional
  trailing `edge_curves: Array[Dictionary]` param on `TopologyOps.add_polygon_shape` (empty for
  every other caller/shape, unchanged STRAIGHT-edge behavior). Capsule (stadium: 2 straight sides +
  2 semicircular caps, 6 vertices/6 edges, cap radius = straight-length = `half`, fixed 2:1 aspect)
  goes further — its 4 curved edges (2 quarter-arcs per cap) reuse `circle_edge_curves(half)`'s own
  4 output entries **directly, unchanged**, rather than re-deriving cap-specific offsets: a cap's
  quarter-arc tangent offset only depends on angle and radius, not on the cap's center position
  (`cp1`/`cp2` are offset vectors, translation-invariant), and the geometry happens to need exactly
  the same 4 `(θ, θ+π/2)` angle pairs Circle's own loop already computes, in the same order —
  confirmed by direct derivation, not assumed. `ShapeTypes.capsule_edge_curves(half)` is just
  `[STRAIGHT, circle_edge_curves(half)[0], [1], STRAIGHT, [2], [3]]`. Because this is all the same
  curve data Curve mode's bend handle already reads/writes, export (`SvgExporter._curved_face_svg`),
  picking, mirroring, and atlas baking all handle a placed Circle or Capsule for free — zero new
  code in any of them, and no `AssetDocument.FORMAT_VERSION` bump (`curve`/`cp1`/`cp2` were already
  serialized fields). Sizing reuses `AddShapeTool`'s existing scroll-adjustable `_half` unchanged —
  no new sizing UI, and Capsule's fixed 2:1 aspect means it stays a single-scalar shape like every
  other Add-tool shape (no second "length" control). Once placed either is ordinary editable
  geometry, same as any other Add-tool shape — no persisted "this is a circle/capsule" identity, no
  live radius handle. `CanvasView.set_shape_preview` gained an optional `sampled_pts` param (built
  by a shared `ShapeTypes._sample_closed_shape` helper via throwaway-`EdgeData`-then-`.sample()`,
  same idiom real curved-edge rendering uses) so the ghost preview traces the true arcs instead of a
  straight polygon outline — without it Circle's preview would be visually indistinguishable from
  Diamond's (they share unit corners). `ToolButton`'s `Glyph.ADD` glyph needed shape-specific
  branches for both (`draw_arc` for Circle; two `draw_line`s + two half-`draw_arc`s for Capsule's
  stadium outline) for the same reason. `TOOL_ADD_CIRCLE`/`TOOL_ADD_CAPSULE` ship with no default
  keybinding, same mouse-only convention every other popup-only-turned-grid Add shape follows (see
  "Shortcuts can be fully removed, mouse-only" below) — having a real grid button didn't change that
  convention, only Square kept its original default key.
- **Shortcuts can be fully removed, mouse-only (2026-08-03) — an action's default/rebound combo
  list can legitimately be empty, not just ≥1.** Reverses the old invariant ("every action needs a
  non-empty default", enforced by `shortcut_map_test.test_defaults_present_for_every_action`,
  which the Add-tool-buttons bullet above used to cite). Two parts: (1) `ShortcutsSection`'s ✕
  remove-key chip used to hide itself once only one combo was left (`if combos.size() > 1`); it now
  always shows, so a row can go to zero keys — an empty row shows a dim "Unbound — mouse only"
  label instead of chips. (2) A real persistence bug this surfaced: `ShortcutMap.load()` treated a
  loaded-but-empty `PackedStringArray` the same as "no override saved" and silently fell back to
  the compiled-in default — so fully unbinding an action didn't survive a restart. Fixed via a new
  `Settings.has_key(section, key)` wrapper (`_config.has_section_key`), which `load()` now checks
  instead of `stored.is_empty()`. `ShortcutActions.defaults()` itself was then updated (2026-08-03)
  to match the user's own long-settled `[input]` overrides in `settings.cfg` — several tools that
  are click-only in practice (Triangle/Diamond/Hexagon/Octagon add, Reference, all 4
  Mirror Shape directions, Duplicate & Scale both variants, tile-grid-guide toggle) now ship with
  **no** default key at all; Square kept a key (`Q`, moved off `A`); nudge moved from arrow keys to
  `WASD` (`A`/`D`/`W`/`S`, freed by unbinding Add-Square/Add-Triangle/the Mode-Shape `S` alias/
  Duplicate-&-Scale respectively); Paint/Gradient/Pattern/Change-Color
  consolidated onto one `G`-family (`G`, `Ctrl+G`, `Alt+G`, `B` — `Shift+G` freed 2026-08-06 when
  Gradient Linear/Radial merged into one button, kind now chosen in `GradientPanel` instead, see
  `.claude/docs/GRADIENTS.md`); View Center moved
  `H`→`C` (freeing `H`); Curve-cycle-kind moved `C`→`0` (freeing `C` for View Center); Line tool
  moved `L`→`E` (freed by dropping Edge-mode's `E` alias); Make-shape-from-selection moved
  `Ctrl+Shift+F`→`Shift+D` (freed by unbinding Duplicate & Scale Free); Grid Scale Up/Down moved
  from `[`/`]` to `F2`/`F1`. `tests/unit/shortcut_map_test.gd`'s defaults test now asserts a
  specific allow-list of actions are empty rather than requiring every action non-empty.
- **Project file = source of truth; SVG = export artifact.** `.svgart` (JSON) preserves exact topology + layers for lossless re-edit; `SvgExporter` writes flat `.svg`/curved `<path>` for game. `AssetDocument.FORMAT_VERSION` is 38 (38's Groups (`GroupData`/`GroupStore`, `FaceData`/`EdgeData.group_id`) were retired outright in favor of
sub-layers — see Standing decisions "Groups are sub-layers" via "Line groups" above and
`.claude/docs/LINE_GROUPS.md`; unlike most removals below, a legacy file's `"groups"` block +
`"group_id"` keys are actively migrated into real sub-layers by `AssetDocument._migrate_legacy_groups`
rather than dropped, since this project's own `library.svgartdb` has real Group data. 37's `EdgeData` gained `extra_cp1`/`extra_cp2` — optional extra
"force" handles per curve slot, see Standing decisions "Multi-handle curved edges"; an old file has
neither key on any edge, falls back to no extras/today's exact single-handle behavior, no migration
needed. 36's `LayerData` gained `parent_id` — sub-layers, see Standing
decisions "Layers panel: a layer row's highlight is a direct fact ... sub-layers"; an old file has
no `"parent_id"` key on any layer, falls back to -1/top-level, no migration needed. 35's Mirror Region tool/Preview dock removal dropped `EdgeData.mirror_of` and `preview_states` outright — see Standing decisions "The Mirror Region tool ... were both fully removed"; an old file's now-dead keys are simply never read again. 34's outline redesign removed `EdgeData.style` outright (no more id-link to an `OutlineStyle` — "Set Outline" one-shot-copies a template's fields instead, see Standing decisions "Outline styles" and `.claude/docs/OUTLINE_STYLES.md`) and reinterpreted `EdgeData.width`/`OutlineStyle.width` from raw int pixels to a float in grid-cell units — a genuine SEMANTIC change, not just an additive/ignorable key: an old file's `"style"` key is simply never read again, and an old integer `"width"` parses back fine numerically but renders very differently now (test assets only, no migration needed, per standing project convention). 33's `EdgeData` gained `outline_hidden` — the Layers panel's shape rows got a second, narrower per-shape draw toggle next to the existing eye (`TopologyOps.set_shape_outline_hidden`): hides just the boundary/chain edges' stroke, keeping the face's fill (and picking) untouched, unlike the existing hide which suppresses the whole shape; an old file has no `"outline_hidden"` key on any edge, falls back to false/outline-visible, no migration code needed. 32's `GroupData` gained `locked` — a Group row can now be locked, gating `Picker` hit-testing the same way a locked layer does, see Standing decisions "Line groups" and `.claude/docs/LINE_GROUPS.md`; an old file has no "locked" key on any group, falls back to false/unlocked, no migration code needed. 31's `FaceData` gained `group_id` too — Groups now accept FACE members (shapes) alongside EDGE members (lines), mixed freely, same field/idiom as EdgeData's own `group_id` from v30, see Standing decisions "Line groups" and `.claude/docs/LINE_GROUPS.md`; an old file has no "group_id" key on any face, falls back to -1/ungrouped, no migration code needed. 30's `EdgeData` gained `group_id` and the document gained a `groups` (`GroupStore`) table — a Layers panel Group, a layer child holding multiple standalone lines, see Standing decisions "Line groups" and `.claude/docs/LINE_GROUPS.md`; an old file has neither key, falling back to ungrouped/no groups. 29's `FaceData`/`EdgeData` gained `hidden`/`name` — the Layers panel's shape rows got their own eye toggle (`TopologyOps.set_shape_hidden`) and rename (`TopologyOps.set_shape_name`); an old file has neither key, falling back to visible/unhidden + the auto "Shape N" label. 28's `vertex_elevated` was removed outright — half-cell snap's one-way doc-coordinate doubling was replaced by the bidirectional Grid Scale Up/Down buttons, see Standing decisions "Grid resolution scale"; an old file's `"vertex_elevated"` key is simply never read again, same treatment as v20/v22's removals. 27's vertex positions became float — `VertexStore`, `Vector2i` -> `Vector2` — for Duplicate & Scale's Free mode, see Standing decisions "Vertices stay integer grid coords, by convention"; old integer-valued JSON parses back identically, no migration code needed. 26's the Lighting feature — authoring-time directional lights baked into the exported atlas — was fully removed; the transient 25's `lights` (`LightStore`) field is gone from the document entirely, an old file's `"lights"` key is simply never read again, same treatment mirror_region's own removal got at v22. 24's `FaceData` gained an explicit `pattern_recipe` id-link
(hand-painted texture fill, see Standing decisions "Hand-painted texture fill" — an old file has no
`"pattern_recipe"` key so it falls back to -1/unlinked — 23's `FaceStore`/`EdgeStore` gained an explicit `"order"`
array for per-shape z-order, see Standing decisions "Per-shape z-order" — an old file has no
`"order"` key so it falls back to dict order — 17's curve fields + `curved_faces` + edge `style` + multi-preview states + `FaceData.gradient` + outline dash/cap/join/multi-line fields, 18's `canvas_cells` → `tile_period` rename — see Standing decisions "Infinite canvas" — 19's `mirror_region` added alongside the then-still-present `mirror_on`, 20's `mirror_on` removed outright (mirroring was on exactly when `mirror_region` was valid) — 21's `vertex_elevated` added, see Standing decisions "Vertices stay integer grid coords, always" — 22's `mirror_region` removed outright, moved off the document onto `ToolContext` as transient session state (the Mirror Region tool this all backed was itself fully removed at v35, above); loading an older file is automatic — missing keys default to straight/flat/unlinked/null via plain `.get(...)` fallbacks, no explicit migration code needed. One real conditional handles the rest: `AssetDocument.from_json` checks `d.has("canvases")` and, if present, flattens canvas 0 of what was a FORMAT_VERSION 12-16 multi-canvas file (the since-removed "Variants" feature — extra canvases and any `tags`/`palette` keys are just dropped, re-author them as separate files instead); a flat pre-v12 file (no `canvases` wrapper at all) and a v12/v13 file's now-dropped `outputs`/`next_output_id` keys both just fall through untouched.
- **No "Save" button — the app autosaves.** A new/opened doc always has a `_current_key` (a fresh doc gets the first free `untitled[-N]` key via `_unique_key`, not inserted into the store until the first edit). Every model/setting change marks `_dirty` and (re)starts a one-shot debounce `Timer` (`AUTOSAVE_DELAY_SEC`); on timeout `_write_current` serializes the active doc into `AssetStore` and writes the **whole store** via `AssetStoreIO.save` if still dirty. `editor_shell._save()` (Ctrl+S, no button) just forces that pending write now. Swapping the doc (`New`/`Open`/`Import`) flushes the outgoing doc first; `NOTIFICATION_WM_CLOSE_REQUEST` (with `set_auto_accept_quit(false)`) flushes both this and the atlas-export saver before the window actually closes. `Save As`/`Ctrl+Shift+S` is "Save a copy" now, not "Save" or rename — see Standing decisions "Single-file asset store".
- **Vertices stay integer grid coords, by convention — not enforced by storage anymore.** Reverses
  the old "Vertices stay integer grid coords, always" rule (2026-07-25): `VertexStore` now stores
  `Vector2` (float), not `Vector2i`, because Duplicate & Scale's **Free** mode (the "Snap"/"Free"
  toolbar pair) needed to place genuinely off-grid vertices instead of rounding to the grid like
  every other tool — the two buttons were indistinguishable before this, since both ultimately
  rounded (`TopologyOps._snap_positions`; Free used to mean "round the whole shape as one unit
  anchored on its center," not "don't round at all"). **Scope is deliberately narrow**: only
  `TopologyOps._snap_positions`'s Free path (`free_placement == true`) ever writes a non-integer
  position — every other tool (EditTool drag, AddShapeTool, LineTool, pen-tool vertex reuse) still
  only ever writes whole-integer values, unchanged. Dragging a Free-placed vertex afterward preserves
  its fractional remainder (a drag delta is always a whole-cell relative move, added to the
  fractional origin — not a re-snap to the grid). `VertexStore.find_at`'s dedup stays exact-equality
  (safe, since every non-Free caller only ever produces whole-integer floats). `SvgExporter` exports fractional
  vertices losslessly via its existing `_fmt_num`/`_fmt_point` helpers (already used for
  gradients/curves) — a real truncation bug in `_face_svg`'s coordinate order (`int(p.x) *
  px_per_cell` instead of `int(p.x * px_per_cell)`) got fixed as part of this, harmless before since
  every vertex was whole-integer anyway. `AssetDocument.FORMAT_VERSION` bumped to 27 for the storage
  type widening; old integer-valued JSON parses back identically (`float(5) == 5.0`), no migration
  needed. **Free-mode geometry is locked against further edits once placed — delete is the only
  mutation left available.** `TopologyOps.is_off_grid(p)`/`vertex_is_off_grid`/`edge_is_off_grid`
  (pure predicates, exact-vs-rounded float compare) identify Free-mode vertices/edges; `EditTool`
  refuses every geometric mutation on one — drag (`_begin_move_from_selection` bails to `IDLE`
  before populating `_move_vertices`, selection itself untouched), Vertex-mode insert-on-press/
  right-click dissolve, Edge-mode right-click insert, Curve-mode handle grab/drag and right-click
  straighten, and `cycle_curve_kind()`. Selection and delete are deliberately NOT gated — a Free-mode
  shape stays selectable (so the delete-cascade shortcut still reaches it) and deletable, just frozen
  in place otherwise. Scoped to `EditTool` only: Paint/recolor is untouched (color isn't a grid-
  alignment concern), and Duplicate & Scale can still target a Free-mode shape as a source to
  duplicate-and-scale from (that only reads its position to derive a new, separate shape — never
  mutates the original).
- **Grid resolution scale** (toolbar `Grid+`/`Grid-` button pair next to Curve mode, or Ctrl+Wheel
  Up/Down) still uses its own separate mechanism, unchanged by the above: `Grid+` doubles the active
  doc's entire coordinate space (`TopologyOps.scale_grid_up` — every vertex, curve offset,
  `tile_period`, with `px_per_cell` halved to compensate), `Grid-` is the exact inverse
  (`TopologyOps.scale_grid_down`), so a "finer" position is just an ordinary integer either way — no
  float vertices involved. `Grid-` is greyed out (`ToolBar.set_grid_scale_down_enabled`) whenever
  `TopologyOps.can_scale_grid_down` is false (some vertex or `tile_period` isn't evenly halvable) —
  every click is a plain undoable step, no per-document sticky flag needed since the op is fully
  reversible (replaced the old one-way "Half-cell vertex snap" toggle, 2026-07-30 — see
  `.claude/docs/GRID_SCALE.md` for that history). See `.claude/docs/GRID_SCALE.md` for the full
  discussion (including why a runtime-perspective evaluation of the atlas/shader pipeline actually
  favored true float vertices back then too — the reasoning that later motivated Free mode's genuine
  float storage above — and why this feature still deliberately stays with integer doubling/halving
  rather than switching over). The Reference image panel's `Grow`/`Shrink` buttons are an unrelated
  feature that only shares the paired-button UI idiom — see the same doc's "Related but separate"
  section.
- **Decimal (0.1) sub-grid — a view toggle that also unlocks 0.1-resolution vertex dragging,
  unrelated to Grid resolution scale above (that one doubles/halves the doc's actual coordinate
  space; this one is a runtime drag-precision mode, the doc's coordinates are untouched).**
  ToolBar's "Decimal" button (`ToolButton.Glyph.DECIMAL_GRID`) or Alt+Wheel Up/Down over the canvas
  (`CanvasView.decimal_grid_requested`, directional: up=show/down=hide) toggles a dotted 0.1-cell
  sub-grid overlay (`CanvasView._draw_decimal_grid`, `ThemeProvider.COLOR_GRID_DECIMAL`) —
  `_pref_decimal_grid`, but unlike the grid/edges/vertices/curve-handles `_pref_*` siblings it is
  **deliberately session-only, never persisted via `Settings` — always boots off** (reversed 2026-08-04 (8) after a real boot
  bug: the canvas correctly restored a persisted-true value but the ToolBar button silently didn't,
  since it's built in `_ready()` — see DEVLOG — so persistence was dropped rather than patching the
  timing). The same on/off state is mirrored onto `ToolContext.decimal_grid` (`editor_shell
  ._on_decimal_grid_toggled` sets both, no `Settings` write), which
  is what `EditTool` actually reads: while it's on, `EditTool._begin_move_from_selection` no longer
  refuses a drag touching an off-grid vertex (`TopologyOps.vertex_is_off_grid`), and
  `EditTool._drag_delta` reads the live fractional cursor position (`CanvasView.cursor_world()`,
  captured at press as `_press_world`) instead of the pre-rounded integer cell, snapping the move
  delta to the nearest 0.1 (`(raw * 10.0).round() / 10.0`) rather than the nearest whole cell — Shift
  still cardinal/45°-locks via a fractional `_constrain_fractional`. Scope: plain vertex/edge-selection dragging and inserting a new vertex on an edge (Vertex
  mode's press-on-edge, Edge mode's right-click) are unlocked to 0.1 resolution, on both an on-grid
  AND an off-grid edge/vertex. Vertex-mode right-click dissolve is unlocked the same way (`on_secondary`:
  `ctx.decimal_grid or not TopologyOps.vertex_is_off_grid(...)`, fixed 2026-08-06 — right-click used
  to silently no-op on an off-grid vertex regardless of the toggle, the one gesture the decimal-drag/
  insert unlocks above had missed). **Curve-bend/straighten/cycle-kind on an off-grid edge share the
  same `ctx.decimal_grid` unlock too (fixed 2026-08-09, reversing the original "refused
  unconditionally" note that stood here)** — bending never moves the vertex itself (`cp1`/`cp2` are
  offsets, and the handle's own drag already snaps to the decimal grid unconditionally, unrelated to
  vertex-grid alignment), so gating curve edits on the endpoint's grid state was an unwarranted
  extra restriction, not a deliberate design choice — real bug: a shape with any Free-mode/decimal-
  dragged vertex could never have its curves edited at all, in or out of decimal mode.
  `EditTool._try_grab_handle`/`on_secondary`'s CURVE branch/`cycle_curve_kind` all gained the same
  `... and not ctx.decimal_grid` guard the other locks already had. The insert unlock
  (`EditTool._can_insert_on(id)`: `not TopologyOps.edge_is_off_grid(...) or ctx.decimal_grid`)
  matters even for an *on-grid* press: without it, a press on an off-grid edge always failed the old
  unconditional off-grid check and fell through to the shared select+drag path below, which decimal
  mode had ALREADY unlocked — silently moving the whole edge body instead of inserting, i.e. Vertex
  mode masquerading as Edge mode (a real bug, fixed 2026-08-04 (7); see DEVLOG). Vertex mode's
  press-on-edge insert and Edge mode's right-click insert (`on_secondary`) both route the new
  vertex's position through `EditTool._insert_point(cell)` — same "read `cursor_world()`, snap to
  nearest 0.1" idiom as `_drag_delta` — and `on_hover`'s insert-preview ghost is gated by the same
  `_can_insert_on` check, so it never previews an insert that would actually be refused
  (`CanvasView.set_insert_preview`/`_insert_pos: Vector2`/`_draw_insert_preview` via `_world_screen`).
  So decimal mode now has three ways to produce an off-grid vertex — a decimal-mode drag, a
  decimal-mode insert, or Duplicate & Scale's Free mode — all otherwise following the same
  off-grid-lock/coloring rules. Whenever the decimal sub-grid is OFF, any off-grid vertex/edge renders in a
  distinct muted read-only color (`COLOR_VERTEX_READONLY`/`COLOR_EDGE_READONLY`) instead of looking
  identical to normal geometry, so the drag lock has a visible reason attached; turning the sub-grid
  on shows that geometry in its normal color again (and makes it draggable). **The edge half of this
  tint is scoped to Edge/Curve mode only (2026-08-11, reversing its original always-on state)** — a
  vertex's read-only tint was already implicitly Vertex-mode-only (`_draw_vertices` only runs at all
  under `vertices_visible()`'s tool-driven gate), but an edge has no such gate (`edges_visible()` is
  deliberately NOT tool-scoped, see the `CanvasView` bullet above) — so a perfectly normal-looking,
  fully opaque edge whose endpoint merely happened to sit off-grid (e.g. deliberately placed at a
  half-cell x for symmetry) rendered permanently grey/slate in every mode, including with no tool
  active at all, for a lock reason the user couldn't act on outside Edge/Curve mode anyway. Real bug
  found via a "head" shape's boundary in `projects/library.svgartdb` — see DEVLOG 2026-08-11.
  `CanvasView.set_show_edge_readonly_tint(bool)` (mirrors `set_show_vertices`'s AND-gate idiom) is
  driven by `editor_shell._refresh_tool_ui()`: on only when Edit tool's mode is EDGE or CURVE, off
  otherwise — an off-grid edge's real stroke shows normally everywhere else. `ShortcutActions
  .VIEW_TOGGLE_DECIMAL_GRID` has no default key (Alt+Wheel is the real gesture), same "mouse-only"
  convention as several other toolbar buttons. **The Layers panel selection also auto-syncs this
  toggle (2026-08-06)** — `editor_shell._sync_decimal_grid_to_selection`, called at the end of
  `_on_panel_selection_changed`: ANY selected vertex off-grid turns the toggle ON, none off-grid
  turns it OFF (`_on_decimal_grid_requested`, same no-op-if-already-matching entry point Alt+Wheel
  uses, so it also silently resyncs the ToolBar button); only an empty selection leaves the toggle
  untouched — nothing to declare. Deliberately "any", not "every" (reversed same day from an
  all-or-nothing first cut) — a shape built mostly from decimal-dragged vertices can still happen to
  land one of them back on an exact integer coordinate (its original placement, before the rest got
  dragged off-grid), which the all-or-nothing rule read as "mixed" and silently left the toggle
  wherever it last was even though the shape is unmistakably a decimal one. **Fed each selected
  shape's own `TopologyOps.shape_component` vertices, NOT the flooded `connected_component` set the
  same handler already builds for `CanvasView.set_edit_focus`** — a separate real bug, also fixed
  same day: a Free-mode/decimal-placed shape that merely touches an ordinary on-grid shape at one
  shared vertex (e.g. an eyebrow line pinned onto a head outline) flooded that neighbor's on-grid
  vertices into the set too. `shape_component` stays scoped to just the clicked row's own geometry,
  same non-flooding unit `layer_shapes`/`set_shape_hidden`/per-row Duplicate already use.
- **Smart alignment guides (Figma-style) — while dragging in Vertex/Edge/Face/Shape mode (any mode
  that reaches `EditTool`'s shared `MOVE` state — Curve mode's bend-handle drag doesn't), a moved
  vertex set magnet-snaps onto another existing vertex's x/y within `CanvasView.ALIGN_TOL`, with a
  dashed guide line + highlight on every candidate lying on the matched line, not just the
  nearest.** `EditTool._apply_alignment` finds one best x-match and one best y-match across every
  (dragged vertex × candidate) pair so a multi-vertex drag (an edge's two endpoints, a face/shape's
  whole loop) snaps as one rigid translation, not per-vertex independently. Candidate scope reuses
  the Layers-panel edit-focus concept (`CanvasView.is_in_edit_scope`) with one carve-out: an empty
  Layers-panel focus falls back to just `ctx.active_layer` (`CanvasView.has_edit_focus()` +
  `EditTool._vertex_on_layer`) rather than `is_in_edit_scope`'s usual "empty = whole document" —
  narrower than every other caller, scoped only to this feature. **Each axis's guide is colored by
  whether its match came from the dragged shape's own other geometry vs. a different shape** —
  `EditTool._align_own_shape` (a `TopologyOps.connected_component` flood from every dragged vertex,
  snapshotted once per gesture alongside `_align_candidates`) tags each matched candidate id;
  `ThemeProvider.COLOR_ALIGN_GUIDE` (own shape) vs. `COLOR_ALIGN_GUIDE_OUTSIDE` (darker, a different
  shape) are picked independently per axis, so the vertical and horizontal guide lines can show two
  different colors on the same drag when their matches come from different kinds of source.
  Off-grid/
  fractional snap targets are allowed even with the decimal grid off (a deliberate, visible, user-
  directed action). No View
  Options toggle — always-on while dragging, matching Figma. See DEVLOG 2026-08-05.
- **Curve/gradient handle drags always snap to the decimal grid, plus their own handle-to-handle
  smart-align magnet (2026-08-16) — separate from the vertex-drag systems above.** Curve mode's
  bend-handle drag (`EditTool._drag_handle`) and both gradient axis handles
  (`GradientHandleTool._drag_handle`) always round the dragged position to the nearest 0.1 grid cell
  — unconditionally, no toggle (this retired the old `ToolContext.curve_snap` / `SettingsDialog`
  "Snap curve handles to grid" checkbox outright, which only rounded to the *whole* grid and
  defaulted off). Exception: while `ctx.gradient_angle_snap` is on, the gradient p1 handle's 15°
  angle-around-p0 snap (unchanged) skips the 0.1 rounding entirely — forcing its precise trig
  position onto the grid would fight the exact-radius point of that feature; p0 is always rounded,
  and p1 rounds too whenever angle-snap is off. Each drag also magnet-snaps its x/y onto another
  handle *of the same kind, in the same shape* — a curve handle matches other curve handle points on
  the same face's boundary edges or the same standalone line's chain
  (`EditTool._shape_edges_for`/`_apply_handle_alignment`, via `TopologyOps.boundary_edge_ids`/
  `standalone_chain_containing`); a gradient handle matches the *other* axis point of the same face's
  own gradient (`GradientHandleTool._apply_handle_alignment` — a face only has one gradient/two
  handles, so "same shape" collapses to p0↔p1). `HandleAlign.snap(raw, candidates, tol)`
  (`features/handle_align.gd`) is a simpler single-point sibling of `EditTool._apply_alignment`
  above (no own-shape/outside color split, since candidates are already pre-scoped). `CanvasView`
  draws this via a separate, parallel overlay (`set_handle_alignment_guides`/
  `clear_handle_alignment_guides`/`_draw_handle_alignment_guides`) taking raw `Vector2` candidates
  instead of vertex ids, kept apart from the vertex-id-based `_align_*` state above rather than
  generalizing it. See DEVLOG 2026-08-16 (7).
- **Layers panel UI state persists per asset (2026-08-06)** — reverses the old "in-memory only,
  like FileSystemPanel's folder tree" note on `_expanded`/`_group_expanded`. Chevron expand state
  and the panel's own multi-select (`_selected_shape_keys`/`_selected_group_ids`/
  `_selected_layer_ids`) now survive an app restart, keyed per asset (layer/shape/group ids are
  only meaningful within one document, so state can't be a single global blob). `LayersPanel
  .set_asset_key(key)` loads the bucket for `key` from `Settings.get_dictionary(SECTION_UI,
  UI_LAYERS_PANEL_STATE, {})` (one Dictionary value: asset key → `{expanded, group_expanded,
  selected_shape_keys, selected_group_ids, selected_layer_ids}`) and re-emits
  `panel_selection_changed` so `CanvasView.set_edit_focus` restores too — `editor_shell
  ._adopt_document` calls it right after setting `_current_key`, before the document refresh
  builds rows. Every mutating handler (`_toggle_expanded`/`_toggle_group_expanded`, every
  select/multi-toggle/clear on a layer, shape, or Group row) calls `_persist_state()` immediately
  after, same "write straight through on every change" idiom as `ColorBar`'s recent-colors history
  — no debounce, since a ConfigFile save is cheap and ties the write directly to the exact action
  that changed something. Renaming/moving the *currently open* asset (`editor_shell._on_fs_rename`)
  calls `LayersPanel.rekey_asset(new_key)` instead of `set_asset_key` — the in-memory state is
  still correct for the (unchanged) document, only its storage key moved, so re-keying just
  re-persists under the new key rather than discarding it and loading an empty bucket at a key
  that's never been saved before. **Known accepted gap**: renaming/deleting a *different* (not
  currently open) asset does not remap or prune its entry in the `UI_LAYERS_PANEL_STATE`
  dictionary — an orphaned bucket under its old key just lingers harmlessly (never matched again),
  not worth the extra plumbing for a cosmetic settings-file growth concern.
- **Paint = vector fill, not raster.** Paint tool recolors face's fill or edge's stroke from current color. No bitmap layers / brush engine.
- **Export target = stronghold's assets folder** (configurable via `export/target_dir`, default `stronghold/assets`). Godot auto-imports `.svg` → `CompressedTexture2D`. Editor never builds stronghold.
- **Reference image = embedded tracing guide, never exported.** `AssetDocument.reference` (pasted via Ctrl+V) is an embedded base64 PNG with a *fractional*-cell placement rect (unlike the integer-grid art) — `SvgExporter` only walks faces/edges so it's excluded by construction.
- **Shortcuts = data-driven `ShortcutMap`, persisted via `Settings`, NOT Godot InputMap.** Every keyboard action is a StringName id in `ShortcutActions` (defaults/labels/order); `ShortcutMap` maps id → list of combos (a combo = `int` keycode `| KEY_MASK_*`, rendered/parsed via `OS.get_keycode_string`/`find_keycode_from_string`). `editor_shell._unhandled_key_input` resolves the key → id → Callable (`_build_dispatch`). User-rebindable in `SettingsDialog`'s Keyboard Shortcuts `DockSection` (`ShortcutsSection`, opened via the ribbon's "Settings" button — see Standing decisions "Unified Settings panel"); override-only persistence in `SettingsKeys.SECTION_INPUT`. Pure + unit-tested.
- **Testing = our own in-repo runner** (copied from IDE) — no third-party deps; runs as scene so autoloads live.
- **Texturized colors** — procedural node-graph marker-color shader system, matched by a shared game shader rather than SVG metadata. Full design in `.claude/docs/TEXTURES.md`.
- **Hand-painted texture fill** — a per-face explicit link (`FaceData.pattern_recipe`) to a `TextureRecipe`'s node graph, tinted by the face's own `fill` via a new `paint_color` graph node — reuses Texturized colors' whole authoring engine (same `TextureLibrary`/`TexturePanel`/`TextureGraphEditor`, a recipe can be used either way at once) but resolves explicitly (not by color match) and bakes into the Atlas Export pipeline as real pixels (not a runtime shader) — the opposite export shape from Texturized colors, deliberately, since Outline styles already tried and reverted the marker-shader approach for a second feature. Full design in `.claude/docs/HAND_PAINTED_TEXTURES.md`.
- **Outline styles + Textured Outlines + hand-drawn sketchy lines** — a named stroke TEMPLATE library (never id-linked from edges — "Set Outline" one-shot-copies a template's fields onto a shape, see `.claude/docs/OUTLINE_STYLES.md`'s "Outline redesign" section), plus dash/cap/join/multi-line ribbon geometry and geometric (non-shader) hand-drawn wobble. Full design in `.claude/docs/OUTLINE_STYLES.md`.
- **Color popup = middle-click, anchored at the click — not a keyboard gesture, not screen-
  centered** (2026-07-02) — **and a plain face's middle-click is a select + eyedropper, not a popup**
  (2026-08-10, reversing that one branch's own original "opens a `RecolorSession` popup" shape from
  the same day; live-recolor itself became purely selection-driven on 2026-08-12, see the Paint
  column standing decision). Middle-click is a direct,
  tool-independent gesture (`CanvasView.middle_clicked(at)`, `ui/canvas_view.gd` — middle button
  press+release with movement under `MIDDLE_CLICK_MOVE_TOL` counts as a click, over it counts as the
  existing pan-drag; no change to panning itself) routed by `EditorShell._on_canvas_middle_clicked`
  to whichever action fits what's directly under the cursor (click-target, not the current selection
  — works the same in every tool, not just Paint/Gradient): a gradient face's body/axis is left alone
  entirely — nothing to open there anymore, stops/type are the embedded `GradientPanel`'s job, see
  `.claude/docs/GRADIENTS.md` — a outline-styled edge opens the outline-style editor (see
  `.claude/docs/OUTLINE_STYLES.md`), a plain face selects it (`SelectionModel.select_only`) and eyedrops
  its resolved fill into `PaintPanel`'s swatch (`ColorBar.set_paint_color`, seed-only, no signal) —
  selecting it already expands the Flat accordion section and arms its live-recolor
  (`editor_shell._sync_paint_target_from_selection`/`_resync_flat_recolor`, re-`begin()`'d on every
  `SelectionModel.changed` while Flat is open), so the very next color change repaints the whole
  current selection, not just this one face, and empty space
  is a no-op (`ColorBar.open_color_picker()` is gone — the picker is already permanently visible in
  the Paint column, nothing left to open). `_color_popup`
  (`ColorEditPopup`)'s shared shell instance lost its only other caller as a result — it now handles
  just the layer color-tag editor, see the `ColorEditPopup` architecture-map entry.
  `ColorEditPopup.edit`/`edit_outline` both take an optional `at: Vector2` (default sentinel
  `(-1,-1)` = old centered behavior, still used by the non-canvas triggers — Outline dock's ✎, "New
  style…") and anchor the popup there instead (`_popup_sized`), clamped to the screen. GG itself
  isn't gone — the same double-tap-Paint idiom now lands on **Gradient** instead (`_paint_key`'s
  double-tap branch calls `_on_toolbar(ToolBar.Btn.GRADIENT)` directly now that there's only one
  Gradient button — kind is chosen in the panel, not by which button was pressed) rather than opening
  a picker. See `DEVLOG.md` 2026-07-02 and 2026-08-10.
- **Paint column — every painting tool grouped into one always-visible dock column, replacing a
  toolbar button + two floating overlays (2026-08-10).** Reverses the old scattered arrangement:
  Paint/Gradient/Pattern buttons lived in `ToolBar`, the current-color swatch + recent-colors history
  floated as `ColorBar` over the canvas's bottom-center, and the gradient stop/kind editor floated as
  `GradientPanel` over the canvas's top-left. `PaintPanel` (`ui/paint_panel.gd`) is a new plain,
  always-visible column (like `ToolBar` itself — deliberately NOT a collapsible `DockSection`)
  inserted right after the canvas, before Layers (`main/editor_shell.gd._build_draw_view`, the last
  `view.add_child` before `_layers_col`). It doesn't own `ColorBar`/`GradientPanel` internals —
  `editor_shell` still constructs those exactly as before and parents them into `PaintPanel`'s
  `color_slot()`/`gradient_slot()` instead of `_canvas_host`, so every existing setter/signal wire for
  either stays untouched; only their "floating overlay" framing (stylebox override, hand-computed
  `anchor_bottom_center()`/`anchor_top_left()`) was dropped. Layout top to bottom: embedded color
  picker + history | separator | Gradient/Pattern buttons | gradient stop/kind editor (contextually visible) |
  expand-fill spacer | separator | **Paint Selection** toggle | **Paint** button. Paint/Gradient/
  Pattern reuse `ToolBar.Btn`'s own enum values (so `editor_shell._on_toolbar`'s dispatch needed no
  changes) and share `ToolBar`'s exclusive-tool `ButtonGroup` via a new `ToolBar.button_group()`
  getter, so the whole app still keeps exactly one active tool with zero cross-panel bookkeeping —
  Godot's `ButtonGroup` is a `Resource`, shareable across Controls in different parents. **Paint** is
  the old flat-paint tool unified into this new position — its cursor-changes-then-click-paints-
  target behavior (`PaintTool._update_paint_cursor`) is unchanged, just relocated; it is NOT a new
  feature. **Paint Selection** (`Glyph.PAINT_SELECTION`) IS new, and deliberately NOT in the shared
  `ButtonGroup` — it's an independent live-sync toggle, not a mutually-exclusive tool (Vertex mode
  can stay active while it's armed). While armed (`editor_shell._paint_selection_armed`, orchestrated
  directly in `editor_shell` via a second `RecolorSession` instance, `_paint_selection_session` —
  same direct-orchestration idiom the existing `_recolor`-for-popups pattern used, not a new
  coordinator class), every subsequent color change live-recolors every currently selected face
  (fill)/edge (stroke): `ColorBar.color_changed` (fires on every live drag tick) drives `.preview()`
  for live feedback; the `ColorBar.color_committed` signal (fires once a short debounce timer elapses
  with no further ticks — `ColorBar`'s picker is a plain embedded `ColorPicker`, not a
  `ColorPickerButton` (see the always-visible-picker addendum below), so there's no popup-close
  moment to hook anymore — or atomically alongside a history-swatch pick, which has no drag to
  debounce) drives `.commit()` (one undo step) and re-`begin()`s immediately after so the next drag
  can preview
  again. A `SelectionModel.changed` while armed commits whatever was previewed on the OLD selection
  first, then re-`begin()`s over the NEW one (`_resync_paint_selection`) — so switching what's
  selected mid-arm never silently drops an in-flight preview. Armed either by clicking the toggle by
  hand, or automatically by middle-clicking a plain face (see the Color popup standing decision above
  — this replaced that gesture's old plain-face `RecolorSession` popup outright). No
  `AssetDocument.FORMAT_VERSION` bump — this is UI/session-state only, nothing persisted-document
  shaped changed. See `DEVLOG.md` 2026-08-10.
  **Addendum, same day: `ColorBar`'s picker is a plain always-visible embedded `ColorPicker`, not a
  `ColorPickerButton`** — reversed the Paint column decision's own original swatch-that-opens-a-
  popup shape, per explicit user request that the picker itself stay "always visible and fixed" in
  the column rather than opened on demand. `ColorBar.open_color_picker()` and the small
  `ColorPickerButton` swatch are gone outright; `set_paint_color`/`get_paint_color`/`color_changed`/
  `push_history`/`history`/`set_history`/`set_color_warning` all kept their exact same signatures, so
  `editor_shell` needed no changes beyond deleting the now-pointless `open_color_picker()` call sites
  (`ShortcutActions.TOOL_CHANGE_COLOR`'s dispatch entry — still a real, rebindable action, just inert
  now; and `_on_canvas_middle_clicked`'s empty-space fallback). `color_committed`'s trigger changed
  from `ColorPickerButton.popup_closed` to a restarting one-shot `Timer`
  (`ColorBar.COMMIT_DEBOUNCE_SEC`, 0.35s) since a plain `ColorPicker` has no native "closed" moment —
  every `color_changed` tick restarts it, so it only fires once dragging actually stops. Warning
  outline (`set_color_warning`) moved from the swatch's own `normal` stylebox to a wrapping
  `PanelContainer`'s `panel` stylebox (`_picker_wrap`), since `ColorPicker` (a `VBoxContainer`) has no
  stylebox slot of its own to override. The bespoke recent-colors history strip (tied to actual
  `PaintTool.painted` commits, MRU-deduped, Settings-persisted) is unrelated to and kept alongside
  `ColorPicker`'s own native Swatches/Recent Colors sections (left at their defaults, not hidden) —
  two distinct features that happen to share the word "recent."
  **Addendum, 2026-08-12: Flat/Gradient/Texture reworked from click-to-paint tool buttons into
  selection-driven "Set to X" actions + a 3-way accordion, and the Paint Selection toggle was
  retired.** Reverses this decision's own original framing above ("Paint is the old flat-paint tool
  unified into this new position... NOT a new feature") — clicking Gradient/Texture used to switch
  the active tool to a click-to-paint brush (`PaintTool`, `ctx.paint_mode`); now all three are
  momentary actions (`PaintApply.apply_flat`/`apply_gradient`/`apply_texture`, `features/paint_apply.gd`)
  applied directly to whatever's already selected (`SelectionModel`), one undo step covering the
  whole selection — clicking a face to paint it is gone outright, selection is the only input.
  `PaintTool` was renamed `GradientHandleTool` and stripped to just its remaining job: on-canvas
  gradient axis-handle dragging (`Id.PAINT`/`Id.PATTERN` removed from `ToolController.Id` entirely,
  `Id.GRADIENT` narrowed). `ctx.paint_mode` was renamed `ctx.active_paint_kind`
  (`FaceData.PaintKind` — moved from `PaintTool.PaintMode`) and repurposed from "which click-to-paint
  tool is active" to "which accordion section is open," read only by `TextureWorkspace`'s
  Draw-dock recipe-row-click branch. The Paint Selection toggle (`Glyph.PAINT_SELECTION`, its own
  arm/disarm state machine) is gone — its live-recolor-while-dragging behavior folded into the Flat
  section simply *being* the open one (`_ctx.active_paint_kind == FaceData.PaintKind.FLAT`), armed
  automatically by opening it (by hand or via selection sync) rather than a separate toggle click; the
  underlying `RecolorSession` instance is unchanged, just renamed `_flat_recolor_session`. **Selecting
  a shape auto-syncs the whole column**: `editor_shell._sync_paint_target_from_selection` (hooked into
  `_on_selection_changed`) reads the sole selected face's `paint_kind()` and expands the matching
  `PaintPanel` section; if it's a gradient face it also auto-`_tools.set_active(Id.GRADIENT)` so
  on-canvas axis handles appear without an extra click (mirrors `GradientHandleTool
  ._gradient_handle_target`'s existing sole-selected-face-wins precedent — a multi/mixed-kind
  selection leaves the accordion/tool wherever it already was, no ambiguous "which one wins"). The
  accordion itself reuses `DockSection` (three instances, distinct `settings_slug`s) rather than a
  bespoke widget, with a thin exclusivity coordinator in `PaintPanel` (each section's `toggled(true)`
  collapses the other two) layered on top — `DockSection`'s own per-title persistence doesn't
  natively enforce "only one open," so `_enforce_single_open()` runs once at construction to collapse
  any stale multi-open config from before this accordion existed. The Texture section deliberately
  does NOT embed a recipe picker (that stays in the separate Textures dock column, per this file's
  own rationale for why that column has its own width) — just a "Set to Texture" trigger + a linked-
  recipe read-out. No `AssetDocument.FORMAT_VERSION` bump — UI/session-state only; one new `Settings`
  key (`UI_PAINT_PANEL_SECTION`) seeds `ctx.active_paint_kind` at boot, same pattern `UI_GRADIENT_KIND`
  already used.
  **Addendum, same day (2): the 3 "Set to X" buttons moved from a standalone row above the accordion
  into each section's own header row, became real toggle buttons again, and each section's inner
  descriptive hint text was removed.** Each button is now embedded via `DockSection
  .add_header_control()` at the right edge of its own section's header (the header title button
  expand-fills the row, pushing the appended control to the right) — labeled bare `"Set"` now (the
  header title text alongside it already says which kind), compact-sized (`_HEADER_BTN_SIZE`, 72×40
  vs. the old full 96×52) since it shares a row with header text instead of owning a full row. The 3
  buttons share one `ButtonGroup` (`toggle_mode = true` again, reversing the 2026-08-12 (1) "momentary,
  no group" cut) so exactly one is ever pressed, kept in lockstep with the accordion's own "exactly
  one section open" invariant: `PaintPanel.expand_section(kind)` both expands that section AND
  presses its button (a plain `.button_pressed = true` property assignment — fires `toggled` for the
  glyph redraw but NOT `pressed`, so it can never loop back into `action_selected`/re-trigger an
  apply; same safe idiom the pre-redesign `ToolBar.set_active`/`PaintPanel.set_active` already relied
  on). A header-title click (peek, unrelated to the button) still only expands/collapses via
  `_on_section_toggled` and does NOT touch button state — clicking "▸ Gradient" to look around must
  not visually claim its button was pressed. `PaintPanel._enforce_single_open()` now also presses the
  winning section's button at construction, keeping both in sync from boot. Flat's content is now a
  bare `Control.new()` (nothing to show); Texture's content is now just `set_texture_target_label`'s
  `Label` directly (no wrapping hint text); Gradient's content is unchanged (`gradient_slot()`).
- **Gradient fills** — per-face inline `FaceGradient`, no shared library (unlike Outline styles/
  Texturized colors); axis positioning on-canvas (Figma-style direct manipulation), everything else
  (type/stops/colors) in a panel embedded in the Paint column (was a floating panel before the Paint
  column standing decision above). Full design in `.claude/docs/GRADIENTS.md`.
- **Every Godot `ColorPicker` in the app shares one fixed config + two additions, via
  `ColorPickerExtras` (`ui/color_picker_extras.gd`, 2026-08-14) — a minimal VHS-circle wheel +
  sampler look (no mode dropdown, raw R/G/B/H/S/V sliders, hex field, presets, or swatch tray),
  matching an explicit user-supplied Godot inspector screenshot of the desired flags
  (`edit_alpha`/`edit_intensity`/`color_mode=MODE_RGB`/`deferred_mode=false`/
  `picker_shape=SHAPE_VHS_CIRCLE`/`can_add_swatches=false`/`sampler_visible=true`/
  `color_modes_visible=false`/`sliders_visible=false`/`hex_visible=false`/`presets_visible=false`).**
  `ColorPickerExtras.configure(p)` applies just the flags; `.setup(p)` (what every real call site
  uses) also appends a small row as the picker's own last child (`ColorPicker extends
  VBoxContainer`, so it lines up under the wheel like a native row) — a 10%-stepped Alpha `HSlider`
  (the native alpha edit is a continuous drag strip with no step control, which is why this is a
  separate control rather than a picker property) and a "+" button that pushes the picker's current
  color into the new `RecentColors` autoload (`core/recent_colors.gd` — the history storage moved
  off `ColorBar` and into here, no in-memory cache, always reads/writes straight through `Settings`
  so per-test config isolation still applies with zero extra plumbing; `ColorBar`'s own strip now
  just mirrors it via the `changed` signal). Applied at all 5 real usage sites: `ColorBar._picker`,
  `ColorEditPopup._picker`, `GradientPanel`'s per-stop swatch, `TextureGraphEditor`'s marker swatch,
  `TextureNodeUI`'s per-param VEC4 swatch (the latter 3 via `ColorPickerButton.get_picker()`, safe to
  call before the button is ever shown/added to the tree). **Gotcha this surfaced**: `ColorPicker
  .color`'s setter does NOT emit `color_changed` on a plain assignment (only real user interaction
  with the picker's own widgets does — confirmed by `color_bar_test.gd`'s existing
  `test_paint_color_round_trips_and_emits`, which re-emits by hand after assigning), so every
  existing direct reseed site (`ColorBar.set_paint_color`, `ColorEditPopup.edit`/
  `_seed_style_controls`, `TextureGraphEditor`'s two marker reseeds) needed a
  `ColorPickerExtras.resync(picker)` call added right after, or the Alpha slider goes stale until the
  user next drags something on the picker itself — the alpha-drag handler itself manually emits
  `color_changed` after writing the new alpha back, so a drag on this row still reads everywhere else
  (live preview, gradient stop preview, etc.) exactly like a real edit.
- **Lighting (authoring-time directional lights baked into the exported atlas) was fully removed
  2026-07-24, after a same-day rename attempt (SUN → "directional", POINT dropped) turned out not to
  be what was wanted either — the whole feature came out: `LightData`/`LightStore`/`LightField`/
  `LightTool`/`LightsPanel`/`LightEditPopup`/`LightEditSession`, the Light toolbar button/shortcut,
  the View Options Lights toggle, the Preview dock's `light_texture` shader param, and
  `AtlasExportCoordinator`'s `LightField.apply_to_color_image` insertion.** See DEVLOG.md 2026-07-24
  for the removal; no replacement is planned.
- **The Mirror Region tool (live symmetry within a user-drawn region, "Mirror mode") and the
  Preview dock (the docked live "as-in-game" inspection panel) were both fully removed 2026-08-07,
  by explicit user request — unrelated features, removed in one pass.** Mirror Region:
  `MirrorRegionTool`, `ToolContext.mirror_region`/`mirror_active()`/the mirror branch of
  `emit_live_change()`, `ToolController.Id.MIRROR_REGION`, `ToolBar.Btn.MIRROR_REGION`/
  `ShortcutActions.TOOL_MIRROR_REGION`, `EdgeData.mirror_of`, and every
  `TopologyOps` mirror-region primitive (`mirror_across_axis`, `is_region_valid`, `is_slave_vertex`/
  `_edge`/`_face`, `clamp_delta_to_master`) are gone outright — `Picker`'s entry points lost their
  `mirror_region` param entirely (no longer optional, removed) as a result. **Mirror Shape, Copy
  Curve, and Flip Shape (`TopologyOps.mirror_shape`/`mirror_edge_curves`/`flip_shape`, the
  `DirectionPickerPopup`-backed toolbar triggers) are a separate feature family and were
  deliberately kept** — they share only the "mirror" name and `_mirror_offset`, a small shared
  curve-offset-reflection helper. Preview dock: `ui/preview_dock.gd`/`preview_panel.gd`,
  `features/preview_defaults.gd`, `AssetDocument.preview_states`, and the whole ribbon
  "Preview" column/toggle are gone; `GamePreviewRenderer` was trimmed down to just the static
  SDF-bake constants/`sdf_bake_dims()`/`CRISP_EDGE_ATLAS_SHADER_SRC` that Atlas Export's own bake
  step still depends on (see `.claude/docs/PREVIEW_CRISP_EDGES.md`) — its live-render pipeline
  (`request()`/`_render()`/the `rendered` signal/`CRISP_EDGE_SHADER_SRC`) existed only to feed that
  dock and went with it. `AssetDocument.FORMAT_VERSION` bumped to 35 for both removed persisted
  fields (`preview_states`, `EdgeData.mirror_of`) — an old file's now-dead keys are simply never
  read again.
- **Every docked panel is collapsible (`DockSection`); Textures keeps its own dedicated
  column.** Draw workspace columns: Files | tool column | canvas | Paint column (`PaintPanel` — see
  the Paint column standing decision, a plain always-visible column, deliberately NOT a `DockSection`)
  | right dock (Layers / Outline sections) | Textures column (Textures panel + Reference image,
  stacked). A first cut
  (2026-07-02) folded Textures + Preview into the right dock too; user preferred them as their own
  columns (they want the width for thumbnails/preview frames) — so each is a whole-column
  `DockSection` that minimizes to its header strip instead (2026-07-03). Outline and Reference
  image swapped columns on 2026-08-05 (Outline moved under Layers, Reference image moved under
  Textures) — purely a layout swap, no ownership change. `DockSection` = divider + ▸/▾ header,
  expanded state Settings-persisted per section title; Outline and Reference default collapsed.
  `DockSection.set_subtitle(text)` appends "— text" to the header without touching collapse state
  (a subtitle identical to the title collapses back to a bare title instead of rendering e.g.
  "X — X", `_update_header_text`) — generic infrastructure, currently unused now that the Outline
  dock lost its "active style" concept (the redesign below removed the `active_name_changed` signal
  that used to drive it); every right-dock section is a plain content Control wrapped in
  `DockSection`, no exceptions. Offscreen work backing a hidden section is skipped and caught up on expand
  (`_request_preview` guards on `is_visible_in_tree`).
- **The shell delegates whole feature clusters to coordinator Nodes it holds** (`TextureWorkspace`,
  `OutlineStylesController`) rather than absorbing their handlers — same downward-calls/upward-signals
  rule as tools/panels. Each coordinator owns its game-wide library, its `Autosaver`, and its UI
  wiring; the shell only routes cross-feature concerns (view switch, canvas repaint, doc dirty).
  Feature-specific popups are per-coordinator instances (outline editing has its own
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
- **Unified Settings panel — `SettingsDialog` is the single place preferences (including keyboard
  shortcuts) are edited, opened from the file ribbon's "Settings" button, next to "Save Copy"
  (2026-08-01; reverses the old gear "More" button at the foot of the docked tool column, which
  opened a `PopupMenu` with one item that itself opened this same dialog).** Reorganized around
  four independently expandable `DockSection`s (same collapsible idiom as Layers/Outline/Textures)
  instead of one flat list: "General" (tile period, current doc only, 0 = freeform — see
  "Infinite canvas" below / export px-per-cell / canvas zoom base, `CanvasView.set_base_cell_px`,
  on-screen only — independent of export `px_per_cell`), "Atlas Export" (page size + target dir),
  "Display" (debug-log / curved-faces toggles), and "Keyboard Shortcuts" —
  the last embeds `ShortcutsSection` (`ui/shortcuts_section.gd`) directly, extracted from the old
  standalone `ShortcutsDialog` popup (now deleted) so rebinding a key no longer needs a second
  nested popup: `SettingsDialog.setup_shortcuts()`/`refresh_shortcuts()` forward to it, and its 3
  signals (`rebind_requested`/`reset_requested`/`reset_all_requested`) are re-emitted under
  `shortcut_*` names to keep `SettingsDialog`'s existing "pure view + intent emitter" contract. All
  8 non-shortcut values persist via `Settings` (tile_period is the one exception — see below).
  Px-per-cell/curved-faces edits apply to the **currently open** document too, not just future new
  docs. Theme/palette colors (`ThemeProvider`) are NOT yet Settings-driven — deferred, see
  `TODO.md`. Stroke width is no longer a `SettingsDialog` concern — it's a `OutlineStyle` property,
  managed via the Outline dock. Same pass added the 6 previously-shortcut-less toolbar buttons
  (Grid Scale Up/Down, the 4 Mirror Shape buttons) as real, rebindable `ShortcutActions` entries so
  every toolbar button is now listed in this section — see the `features/` bullet above.
- **Atlas Export is the one game asset export path, and is manual-only (reversed 2026-08-04 — was autonomous/debounced).** Ships a shared SDF/color atlas (not flat baked pixels) — bakes every `.svgart` via `AtlasExportCoordinator`, no selection UI. An edit marks the export pending (`StatusBar`'s "changes not exported yet" pill) but never fires it itself; the user must click that pill or hit Ctrl+E (`FILE_EXPORT`) to actually run it — quitting the app with a pending export does NOT flush it either. Packing/writer/manifest/coordinator mechanics: `.claude/docs/ATLAS_EXPORT.md`. The SDF bake technique itself (what gets packed, and the dead-end history behind why): `.claude/docs/PREVIEW_CRISP_EDGES.md` — read before touching this code.
- **Infinite canvas — the fixed per-doc `canvas_cells` square was retired (2026-07-18) in favor of
  an infinite grid + export-time auto-sizing.** `AssetDocument.tile_period: int` replaced
  `canvas_cells`: `0` (the default, freeform) — `ExportBounds.compute(doc)` derives the export region
  from the doc's actual geometry; `>0` = a fixed exact period in cells, for seamless-tileable assets.
  Legacy `canvas_cells` is deliberately not migrated (every pre-existing file reopens freeform, even
  real tile assets — re-declare the period once via `SettingsDialog`). Full design, rationale and
  file map: `.claude/docs/INFINITE_CANVAS.md`.
- **Reference button moved off the main toolbar into `ReferencePanel` itself, fused with clear
  (2026-08-07).** `ToolBar` no longer builds a `Btn.REFERENCE` button (the enum member and its
  `ShortcutActions.TOOL_REFERENCE`/default-`R` binding stay real, just with no grid slot — same
  "logical id, no button" idiom `ADD_DIAMOND`/`ADD_HEXAGON`/`ADD_OCTAGON` already used). Its old job
  (activate the Reference tool) now lives on `ReferencePanel._ref_btn`, sitting on the opacity row
  right of the slider, where the old always-red `_clear` icon button used to sit — `_clear` is gone,
  fused into this one button. Two states, switched on `_has_reference` (mirrors `set_state`'s
  `enabled` param, unlike every other control on this panel `_ref_btn` is never disabled): empty —
  click activates the Reference tool; loaded — click always clears the reference instead, and hovering
  swaps the button's glyph to a red ✕ (only while hovered, so it doesn't read as a permanent delete
  icon). `ReferencePanel.activate_requested`/`clear_requested` are the two signals out;
  `editor_shell` wires `activate_requested` straight to `_on_toolbar(ToolBar.Btn.REFERENCE)`, same
  path the old button's click went through.
- **Esc no longer deactivates the Edit tool's mode selection (Vertex/Edge/Face/Shape/Curve) — every
  other tool is untouched (narrowed 2026-08-07, after an initial same-day cut removed Esc-deactivate
  for EVERY toolbar button, which went too far).** The 5 Edit-tool mode buttons are a "selection
  mode" group — Esc backing out of one doesn't read as canceling anything, so it now only turns off
  by re-clicking the active mode, its own shortcut, or switching to a different mode. Every other
  toggle-style tool (Add, Line, Paint, Gradient, Reference, Texture, Dup Scale, ...) — directly
  mouse-click-dependent, not a "mode" — keeps its original Esc-backs-out behavior unchanged.
  `editor_shell._on_escape`'s third step is `if _tools.active_id() != -1 and _tools.active_id() !=
  ToolController.Id.EDIT: _tools.deactivate_all()` — a single extra `Id.EDIT` exclusion on the
  original check, not a removal. Esc's other two jobs are unchanged: (1) cancel an in-progress
  gesture (`Tool.cancel()` — a Line-tool chain, a crop, a drag) and (2) clear the canvas selection.
- **Add-shape grid buttons: only Square's right-click opens ShapePickerPopup; Capsule's right-click
  instead places the alternate (vertical) orientation (2026-08-07, narrowing the "any of the 4"
  behavior from the 2026-08-07 (earlier same-day) entry above under "Add tool's shapes").** Triangle
  and Circle's right-click do nothing now. `ToolBar._add_shape_btn` gained an `opens_popup: bool`
  param (`true` only for `Btn.ADD_SQUARE`); Capsule's own `gui_input` branch instead emits the new
  `add_capsule_vertical_requested` signal. `AddShapeTool.capsule_vertical: bool` (reset to `false` on
  `deactivate()`, same as `_half`) threads through `grid_corners`/`capsule_edge_curves`/
  `capsule_preview_points`'s new trailing `vertical` param — `ShapeTypes._rotate90_vec`/`_rotate90`
  rotate the unit corners and each curved edge's `cp1`/`cp2` by the same 90 degrees (a rigid
  transform, so winding and the kappa-arc math both stay correct unchanged). `editor_shell
  ._on_add_capsule_vertical_requested` activates Add Capsule then sets `capsule_vertical = true`; a
  plain left click on any Add-shape button (`_on_toolbar`'s `_BTN_TO_SHAPE` branch) always resets it
  back to `false` first, so the vertical variant is reachable only via that one right-click.
- **Layers panel: a layer row's highlight is a direct fact, not inferred from its children; Delete
  moved to the right-click menu; sub-layers (one level of nesting) (2026-08-07).** Four related
  changes to `ui/layers_panel.gd`:
  1. Reverses "a layer row highlights ONLY when ALL of its children are selected"
     (`_all_children_selected_from`, removed outright) — clicking every child individually used to
     silently light up the parent row too, reading as a phantom, un-clicked selection. `refresh()`
     now draws a layer row selected purely from `_selected_layer_ids.has(layer_id)`, a flag
     `_on_layer_row_selected`/`_on_layer_row_multi_toggle` set directly (both now always mark it,
     not just for a childless layer) whenever that ROW itself is clicked/ctrl-clicked — selecting a
     layer row is still shorthand for selecting all its current children (unchanged), but the
     reverse inference is gone.
  2. `_Row._show_trash()` → `false` (a layer row no longer has PanelRow's hover-only trash glyph,
     same as a shape row already didn't) — "Delete Layer" is a new `_on_context` popup item instead,
     disabled when deleting would leave the document with zero layers (`1 + children_of(id).size()`,
     see point 3).
  3. `LayerData.parent_id` (-1 = top-level, the default) + `LayerStore.add_sub_layer`/
     `is_sub_layer`/`children_of` add ONE level of nesting — a sub-layer is still just an ordinary
     `LayerStore` entry in the single flat `_order` z-order list (inserted directly above its
     parent), purely grouped by `parent_id` for the panel's own tree DISPLAY; every existing
     z-order op (reorder, `merge_layer_down`, `SvgExporter`/`CanvasView`'s paint loop) needed zero
     changes as a result. `_on_context`'s new "Add Sub-layer" item only shows on a top-level row
     (`not doc.layers.is_sub_layer(row.layer_id)`) → `add_sub_layer_requested(parent_id)` →
     `editor_shell._on_layer_add_sub`. `TopologyOps.delete_layer` now cascades into
     `children_of(layer_id)` first (recursion terminates after one level, a sub-layer has none of
     its own); `duplicate_layer` keeps a sub-layer's copy under the same parent (never promotes it
     to top-level) but does NOT duplicate a top-level layer's own sub-layers. `LayersPanel._Row`
     gained `set_indent`/`_indent` (mirroring `_ShapeRow`'s existing pattern) so a sub-layer row (and
     everything nested under it — its own shapes/groups, via `_add_shape_rows`' `indent` param) draws
     one tree-depth step in; `refresh()`'s old inline loop body split into `_add_layer_row`
     (recursive, one level) + `_add_shape_rows` (the shared shape/group-row tail) to do this without
     duplicating the top-level-vs-sub-layer render path. `AssetDocument.FORMAT_VERSION` bumped to 36
     for the new `parent_id` field — an old file has no `"parent_id"` key on any layer, falling back
     to -1/top-level, no migration needed.
  4. Removing the trash glyph (point 2) left a dead reserved-width gap between the eye/lock icons
     and the row's right edge — `_Row._eye_x()`/`_lock_x()` dropped their `TRASH_W` offset so the
     icons sit flush against the edge (just `TRASH_MARGIN` clearance) instead. The color-tag dot
     (used to share that same trash-hover-only spot, hidden while hovered so the trash glyph could
     take over) got its own slot left of the eye icon (`_dot_cx()`) and is no longer hover-gated —
     nothing competes for that spot anymore. Same pass: a layer/shape/Group row's hover tooltip
     (`PanelRow._draw()`'s `tooltip_text = _name`) was pure noise — it only ever repeated the name
     already drawn on the row — so each Layers-panel row class's `_draw_content()` immediately
     overwrites it back to `""` (runs after the base `_draw()` sets it, same override-hook idiom
     `_draw_content` already exists for). Scoped to the Layers panel only — `FileSystemPanel`'s own
     `PanelRow` subclass keeps its tooltip, unchanged.

---

# Gotchas & hard-won lessons (carried from the IDE; verify as we hit them)

- **When investigating a reported bug, read the latest `_logs/session_*.log` FIRST** — before
  speculative code reading. The `>> ctx` lines reconstruct exactly which asset/tool/layer the user
  was in when each `[area]` action fired; see `.claude/docs/SESSION_LOG.md` for the format and the
  workflow for adding temporary `[dbg:<tag>]` diagnostic lines at suspect call sites.
- Headless run that "hangs" usually scene whose root **script failed to parse** → `_ready` never runs → nothing calls `quit()`. Suspect parse error first.
- **In this tool's non-interactive PowerShell, bare `& nativeExe ...` can silently no-op.** Shell out via `Start-Process -PassThru -Wait` with explicit `-RedirectStandardOutput/-Error` (see `build_exe.ps1` / `tests/run_tests.ps1`).
- Draw-only overlays: `mouse_filter = IGNORE`, `PRESET_FULL_RECT`, `queue_redraw()` on caret/scroll/resize/document change.
- `ColorPicker` can stretch `wrap_controls` window off-screen — keep `wrap_controls=false`, clamp size to `get_tree().root.size`, put tall controls in `ScrollContainer`.
- Verify rendering by snapshotting real frame: `get_viewport().get_texture().get_image().save_png(...)`.
- **A Control-based drag-and-drop source must not be freed+recreated mid-gesture, or the drag silently never starts.** `Viewport`'s automatic drag detection (a held mouse button + motion past a threshold calling `_get_drag_data` on whichever Control has `gui.mouse_focus`) needs that ORIGINAL Control instance to still be alive when the threshold is crossed. `LayersPanel`'s rows select-on-press ("grab-on-press, like the canvas tools" — see Standing decisions), and that selection handler used to call `refresh()` synchronously, which frees and recreates every row in the panel, including the one just pressed — so its drag never got a chance to start, on any row type, silently (no error, just no visible drag effect on hold+move). Real unit tests didn't catch it because they call `_get_drag_data`/`_can_drop_data`/`_drop_data` directly, bypassing the engine's actual gesture detection entirely — this class of bug is invisible to that testing style. Fixed by deferring the rebuild one idle-frame tick (`LayersPanel._deferred_refresh`/`editor_shell._deferred_refresh_layers`, both `(func() -> void: ...).call_deferred()`) so same-frame-batched input (a real press-then-drag gesture is typically delivered as one batch) finishes processing against the still-alive original row first. Any future "press instantly rebuilds the row list" handler on a draggable row needs the same treatment.
- **A node built + wired inside `editor_shell._build_draw_view()`/`_build_ui()` is still off-tree at that point — its `_ready()` has NOT fired yet**, because the whole `HBoxContainer` subtree those methods assemble isn't attached to the live SceneTree until they return. Calling a setter that reaches into `_ready()`-built children (e.g. a `Dictionary` of buttons) crashes — silently in headless parse-check/tests (dummy renderer never trips it) and as an actual **segfault in the exported release EXE** (debug template just logs a `SCRIPT ERROR: Out of bounds get index` and limps on, masking it). Two established fixes, both already in the codebase: `ToolBar`'s setters null/has-guard every `_ready()`-built field before touching it; `DockSection`/`PanelRow`/`ViewOptionsPanel` sidestep the whole problem by building their child controls in `_init()` instead of `_ready()`, so they exist the instant `.new()` returns. Prefer `_init()` for any new panel the shell wires up synchronously during boot. **Headless `--editor --quit` and the test runner do NOT catch this** — the only way this surfaced was actually launching the built EXE (`svg-editor.console.exe` for stderr). **The same "boot sequence hasn't settled yet" hazard extends past `_ready()` to geometry** — a Control's `size`/`get_combined_minimum_size()` (and a Container's own combined-minimum-size, even computed from its own just-set stylebox override) can still be wrong/stale for a couple frames after construction, not just before `_ready()`. Don't chase a fresh one-off timing fix per call site (tried and failed twice on `ViewOptionsPanel.anchor_top_right()` — see DEVLOG 2026-07-18 (21)-(23)); instead hook into `editor_shell._schedule_startup_refit()`, which already exists specifically to wait two frames for layout to settle before trusting any size (`_ensure_window_fits_ui`'s own docstring documents the same hazard for `_root_ui.get_combined_minimum_size()`). If code-only reasoning about a layout bug doesn't converge after one attempt, dump the actual runtime `anchor_*`/`offset_*`/`size`/`get_global_rect()` values via a temporary `print()` and a real (non-headless) launch rather than guessing further — this exact bug survived two rounds of plausible-sounding code fixes before being diagnosed this way.

# Response Rules
- Be terse. No filler.
- One-sentence answers when possible.
- No trailing summaries of what you just did.
- Skip "Here's what I did..." preambles.
- Code changes: show only diff, not whole file.
- Don't repeat question before answering.
