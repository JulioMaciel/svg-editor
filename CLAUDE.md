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
  shader), `BORDER_SHAPES.md` (Border — a live-linked, one-per-shape outward-offset face painted
  behind its parent, added via the Layers panel's "Add Border" — replaced the old Outline Styles
  system entirely, see Standing decisions "Lines and Outlines were fully removed"),
  `GRADIENTS.md` (per-face fill gradients — the old per-edge stroke-gradient half was removed
  alongside Outline styles, see the same Standing decisions entry), `ATLAS_EXPORT.md` (batch atlas baking),
  `PREVIEW_CRISP_EDGES.md` (the analytic-SDF edge reconstruction technique backing Atlas Export's
  bake step),
  `GRID_SCALE.md` (per-doc Grid Scale Up/Down buttons + why it's integer doubling/halving, not
  float storage — plus the unrelated Reference-image scale buttons that share only the UI idiom),
  `INFINITE_CANVAS.md`
  (freeform grid + export-time auto-sizing), `HAND_PAINTED_TEXTURES.md` (per-face node-graph pattern
  id-link + tint, reusing `TEXTURES.md`'s authoring engine but baked into the atlas export instead of
  a runtime shader), `SESSION_LOG.md` (`DebugLog`'s per-launch `_logs/session_*.log`
  action trail for AI bug analysis — compact `[area] message` lines + coalesced `>> ctx` context
  lines, and the workflow for adding/retiring temporary `[dbg:<tag>]` diagnostic lines),
  `VERTEX_COLORS.md` (explicit per-vertex color overrides that auto-interpolate across a face's own
  corners, mesh-vertex-color style — see Standing decisions "Vertex/edge color paint"),
  `GAME_ASSET_CLASSES.md` (Atlas Export's codegen of `StaticAssets`/`DynamicAssets` — ready-to-use
  GDScript render classes written into the export target dir alongside the atlas pages/manifest).
  Spin a new one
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
- `theme/` — `ThemeProvider` (dark palette for panels, canvas background, grid lines, hover/selection; `make_theme()`'s `Theme` sets a solid `PopupPanel` stylebox app-wide — every popup (`ColorEditPopup`, `SettingsDialog`, `TileGridScalePopup`, `NodeSearchPopup`, `DirectionPickerPopup`) inherits it via the theme instead of each one overriding its own — the engine's default `PopupPanel` style is translucent, unreadable over canvas art; `draw_row_state_bg(node, rect, is_active, is_hovered)` is the shared dock-row hover/active background paint, used by `PanelRow`/`TexturePanel`).
- `documents/` — model + persistence: SRP-split stores (`VertexStore`, `EdgeStore`, `FaceStore`, `LayerStore` — a Layers-panel "Group" is a sub-layer of `LayerStore`, not its own store, see Standing decisions "Groups are sub-layers") + metadata, held directly by `AssetDocument` (`EdgeStore`/`FaceStore` each keep an explicit `_order: Array[int]` z-order alongside their id-keyed dict — `bring_to_front`/`send_to_back`/`bring_forward`/`send_backward`, see Standing decisions "Per-shape z-order") (coordinator, emits `changed`) — one topology per asset. `DocumentIO` (save/load a lone `.svgart` JSON — now only used by "Save a copy" and the one-time migration tool, see Standing decisions "Single-file asset store"); `AssetStoreIO` (save/load the single-file asset store container); `SvgExporter` / `SvgWriter` (pure model → SVG string → disk, faces/paths only — no per-edge stroke rendering, see Standing decisions "Lines and Outlines were fully removed"). `FaceGradient` (per-face fill gradients, `FaceData.gradient` — the per-edge stroke-gradient half, `EdgeGradient`, was removed alongside Outline styles) — see `.claude/docs/GRADIENTS.md`. `TextureNodeTypes`/`TextureGraph`/`TextureRecipe`/`TextureLibrary`/`ShaderCodegen`/`TextureLibraryIO`/`TextureExport` (procedural marker-color shader system) — see `.claude/docs/TEXTURES.md`. `AtlasPacker`/`AtlasManifest`/`AtlasWriter` (batch atlas baking) — see `.claude/docs/ATLAS_EXPORT.md`. `AssetClassNaming`/`AssetClassWriter` (generates `static_assets.gd`/`dynamic_assets.gd` game-side render classes from the same export) — see `.claude/docs/GAME_ASSET_CLASSES.md`.
- `features/` — `AssetStore` (in-memory table of every asset, keyed by virtual path — see Standing decisions "Single-file asset store"; unit-tested in `tests/unit/asset_store_test.gd`); `GridSnapper` (world↔grid + snap, + `world_to_screen` for fractional curve-handle points), `ShapeTypes` (pure shape registry: Square/Triangle/Diamond/Hexagon/Octagon unit corners + grid placement, shared by creation/preview/glyphs), `topology_ops` (pure mutations: `add_polygon_shape` (generic N-corner, optional per-edge curve data), `add_default_shape` (square wrapper), `boundary_edge_ids` (a face's loop → its boundary edge ids, for the per-shape z-order cascade below), `bring_selection_to_front`/`send_selection_to_back`/`bring_selection_forward`/`send_selection_backward` (z-order ops on a face+edge selection — see Standing decisions "Per-shape z-order"), `insert_vertex_on_edge` (subdivides a curve at the insertion point), `dissolve_vertex` (curved sides merge back straight), `move_vertex`, delete-cascade, `connected_component`, `scale_grid_up`/`scale_grid_down`/`can_scale_grid_down` (bidirectional per-doc
coordinate-space doubling/halving backing the Grid Scale Up/Down buttons — see Standing decisions
"Grid resolution scale" and `.claude/docs/GRID_SCALE.md`), `ExportBounds` (pure doc → export-region math, grid-cell space — see Standing decisions "Infinite canvas" and Domain model below), `SelectionModel`, `History` (snapshot undo/redo), `ClipboardOps` (copy/paste for shape selections and
whole layers — see Standing decisions "Universal copy & paste"), `Picker` (mode-aware screen-space hit-test incl. curved-edge sampled distance + `nearest_curve_handle` (gradient-specific hit-testing — see `.claude/docs/GRADIENTS.md`); skips hidden AND locked layers — vertices stay pickable regardless, shared/layer-agnostic; `nearest_vertex`/`nearest_edge`/`topmost_face`/`pick`/`pick_for_mode`
also take an optional trailing `allow: Callable(kind, id) -> bool` candidate filter — unbound (every
existing caller) means unfiltered, same as before; `CanvasView.pick_at_cursor_mode_scoped` is the one
caller that binds it, see `EditTool._pick()` below), `RecolorSession` (live preview-on-drag recolor of selection, commit/cancel, one undo step); `shape_component`/`face_owning_edge`/`create_group`/`ungroup` (topology_ops helpers identifying/walking/grouping a Layers-panel "shape" — always a face now, see Standing decisions "Lines and Outlines were fully removed"); `add_line_shape`/`ribbon_loop_points` (Add-Line's ribbon-shape FACE commit + its shared preview geometry) and `add_border`/`has_border`/`find_border`/`is_border_face`/`resync_borders` (Border shapes' creation + live vertex-follow re-derive pass) — see Standing decisions "Add-Line tool" / "Border shapes" and `.claude/docs/BORDER_SHAPES.md`; `GradientEditSession`/`GradientBaker` (FACE gradient stop editing + native gradient bake) — see `.claude/docs/GRADIENTS.md`; `ShortcutActions` + `ShortcutMap` (pure rebindable-keybinding registry/table, resolve key→action, override-only persistence; includes `GESTURE_CONFIRM` (Enter) alongside `GESTURE_CANCEL` (Esc); every toolbar button has a rebindable entry, including `GRID_SCALE_UP`/`GRID_SCALE_DOWN` and the 4 `MIRROR_SHAPE_*` actions, the only ones without one before 2026-08-01); tools = `EditTool` (Vertex/Edge/Face/Shape/**Curve** modes — only Curve mode shows/grabs a bend handle (chord-midpoint for QUAD, both cubic handles for CUBIC) + kind-cycling; Edge mode never bends, it only selects/moves the edge body) + `AddShapeTool` (multi-shape, see below; a new shape can get a Border afterward via the Layers panel's "Add Border" context-menu item, see `.claude/docs/BORDER_SHAPES.md`) + `GradientHandleTool` (`Id.GRADIENT` only — narrowed 2026-08-12 to just on-canvas gradient axis-handle dragging + target-locking, see Standing decisions "Paint column"; converting a face's paint kind is a one-shot `PaintApply.apply_flat`/`apply_gradient`/`apply_texture` call from the Paint column's "Set to X" buttons now, not a click-to-paint tool — full Gradient-mode on-canvas interaction detail lives in `.claude/docs/GRADIENTS.md`) + `ReferenceTool` (move/rescale the placement rect by drag; a separate crop sub-state, entered via `start_crop()`, lets a dragged selection trim the source pixels on `confirm()` — see `.claude/docs/GRID_SCALE.md` "Related but separate") + `LineTool` (click-chains a ribbon-shape FACE via `TopologyOps.add_line_shape` — no stroke of its own, fixed solid black fill, independent of the shared paint color; see Standing decisions "Add-Line tool"), routed by `ToolController` (`Id.EDIT/ADD/GRADIENT/REFERENCE/LINE` — `PAINT`/`PATTERN` removed 2026-08-12, no click-to-paint tool left to route to; `confirm_active()`/`cancel_active()` forward Enter/Esc to the active tool's `confirm()`/`cancel()`); `TextureBaker` (offscreen-bake of a `TextureRecipe`) — see `.claude/docs/TEXTURES.md`.
- `ui/` — `CanvasView` (Control; `_draw()` renders grid/faces/vertices + curved-edge/-face boundary sampling + bezier-handle overlay + add-shape/insert/**line**-chain ghosts (`set_line_preview` shows the Add-Line ribbon-shape ghost, via the same `TopologyOps.ribbon_loop_points` pure geometry the real commit uses); an edge itself paints nothing of its own (see Standing decisions "Lines and Outlines were fully removed") — `_draw_one_edge` draws only a selection/hover halo (fixed theme color/width) so edges stay visually locatable while editing, gated by the manual `_pref_edges` View Options toggle; routes mouse as grid-cell + right-click signals; pan/zoom; `set_texture_resolver` (marker-color fill resolution, see `.claude/docs/TEXTURES.md`); `set_gradient_baker` + draggable axis-handle overlay (see `.claude/docs/GRADIENTS.md`) — gradient wins if a face somehow has both a gradient and a marker-texture fill; four independent `set_pref_grid`/`set_pref_edges`/`set_pref_curve_handles`/`set_pref_vertices` display prefs, driven by `ViewOptionsPanel`, gate `_draw_grid`/`_draw_curve_handles` outright; `_draw_vertices` is AND-gated with a tool-driven counterpart, `_show_vertices`/`vertices_visible()` (Vertex mode only — vertex handles are a pure editing affordance, never part of the exported art). `Picker` picking itself is untouched by any of this (reads document geometry, not drawn pixels — an edge stays fully clickable regardless of stroke visibility). `_draw_faces_and_edges()` walks each layer's faces in z-order painting fill only (a Border face is just another face one z-order step behind its parent, see Standing decisions "Border shapes"). `_draw_vertices` is further gated per-vertex by `_vertex_in_edit_scope` (2026-08-02, reworked 2026-08-02 (6)): the UNION of whatever `_edit_focus_vertices` holds (`set_edit_focus`/`clear_edit_focus` — the Layers panel's fully-resolved current multi-select, layers/shapes/Groups all expanded to their vertices, pushed by `editor_shell._on_panel_selection_changed`; empty means nothing is selected in the panel, so there's no restriction at all — every layer/shape shows) with whatever the real `SelectionModel` touches (a real on-canvas selection, or a Layers panel "Select ..." context-menu action — deliberately additive, not a priority chain, see DEVLOG 2026-08-02 (5): selecting one of a focused shape's own vertices, e.g. to drag it, must not hide the rest of that shape); orphan vertices always show, edges/faces themselves are never hidden by this. `is_in_edit_scope(kind, id)` is the same union applied to interaction rather than rendering — an edge/face counts as in scope if `_edit_focus_vertices` is empty, or every vertex it touches is in that set, or `_selection` touches it; `EditTool._pick()` (every mode's single hit-test choke point) and box-select both route through it, so hover-preview/click/drag/right-click/box-select on a layer or shape outside the Layers panel's current selection all read as empty space — see DEVLOG 2026-08-02 (4)/(6). `_pick()` also gives the focused scope real picking PRIORITY (2026-08-04 (6), not just a post-hoc filter) — it tries `CanvasView.pick_at_cursor_mode_scoped(mode)` (a `Picker` pass restricted to in-scope candidates via the `allow` predicate above) before the unrestricted pick, so a focused shape's own vertex/edge wins over out-of-scope geometry that's merely closer/on top, instead of losing outright and reading as empty space (the old bug: a focused vertex sitting near/inside another shape's geometry was undraggable); `ViewOptionsPanel` (floating top-right overlay docked inside `_canvas_host`, five compact icon-only toggle buttons: the four display prefs above plus `Option.TILE_GRID` (moved in from `ToolBar`, 2026-07-19 — a 2x2-separated-squares glyph, distinct from `Option.GRID`'s square+crosshair; right-click emits `tile_grid_scale_requested` opening `TileGridScalePopup`, same as the old toolbar button did), `PanelContainer` styled with `ThemeProvider.make_floating_panel_style()`, Settings-persisted via `editor_shell._on_view_option_toggled`); `PaintPanel` (`ui/paint_panel.gd` — the **Paint column**: every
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
(`editor_shell._sync_paint_target_from_selection`, see Standing decisions "Paint column"); `ToolBar` = **docked left tool column** (flat panel, matches the right dock; full canvas-row height) (tall `ToolButton`s = custom-drawn glyph + label + shortcut keycap, accent-highlighted when active; a 2x2 grid of 4 half-width Add-shape buttons — Square/Triangle/Circle/Capsule (`Btn.ADD_SQUARE`/`ADD_TRIANGLE`/`ADD_CIRCLE`/`ADD_CAPSULE`, only Square has a default key, `Q`) — ahead of the rest of the column; right-clicking ANY of the 4 opens `ShapePickerPopup` for the 3 shapes without a grid slot (`Btn.ADD_DIAMOND/ADD_HEXAGON/ADD_OCTAGON` stay real logical ids/`ShortcutActions.TOOL_ADD_*` entries — still rebindable, no toolbar button of their own — see Standing decisions "Add tool's shapes: a 2x2 grid, plus a popup for the rest"); Circle shares Diamond's unit corners but its 4 boundary edges are bowed `CurveKind.CUBIC` arcs, not straight, and Capsule (2 straight sides + 2 semicircle caps, 6 vertices/6 edges) reuses Circle's own per-quarter-arc kappa offsets directly for its 4 curved edges — see Standing decisions "Circle and Capsule shapes reuse curved-edge machinery"; the Line button sits next to it, default key `E`; Paint/Gradient/Pattern no longer sit in this column at all — moved into `PaintPanel` (see above) by the 2026-08-10 painting-tools reorg, reusing this panel's own `Btn` enum values/`ShortcutActions` entries; since the 2026-08-12 redesign they're momentary "Set to X" actions with no `ButtonGroup` membership at all (not shared with `ToolBar.button_group()` anymore — there's nothing exclusive about them to keep in sync), so `Btn.PAINT`/`GRADIENT`/`PATTERN` stay real dispatch ids with no button slot here, same "logical id, no grid slot" idiom `Btn.REFERENCE`/`ADD_DIAMOND` already used; a momentary "Center" button (`center_view_pressed` → `CanvasView.center_on_content`, recenters pan on the doc's content bbox without touching zoom — Tile Grid used to sit in this slot, moved to `ViewOptionsPanel` above) sits near the end of the column; a spacer fills the rest of the column (the gear "More" button that used to sit here was removed 2026-08-01 — Settings now opens from a ribbon button, see `main/` below and Standing decisions "Unified Settings panel"); Grid Scale Up/Down are momentary actions outside `_group`/the `Btn` enum same as before, backed by a rebindable `ShortcutActions` id (`GRID_SCALE_UP`/`_DOWN`) whose keycap `refresh_keycaps()` paints on the button; Mirror Shape and Copy Curve are each **one single trigger button + a floating `DirectionPickerPopup`** (`Glyph.MIRROR_SHAPE_MENU`/`Glyph.MIRROR_CURVE_MENU`, a 4-way compass icon), not 4 inline buttons — reversed from the original one-row-of-4-per-family layout the same day it shipped, since 8 always-visible directional buttons crowded the column; clicking the trigger emits `mirror_shape_menu_requested`/`mirror_curve_menu_requested(global_rect)`, and `editor_shell` owns the actual `DirectionPickerPopup` instances (`_mirror_shape_popup`/`_mirror_curve_popup`, built once via `.setup(glyph, tooltips)`, same "shell owns the popup, toolbar only emits an open request with a global_rect" idiom as `TileGridScalePopup`/`ViewOptionsPanel.tile_grid_scale_requested`) — the popup's own 4 `ToolButton`s (`TopologyOps.MirrorShapeDir` order) emit `dir_chosen(dir)`, wired straight to `_on_mirror_shape_requested`/`_on_mirror_edge_curves_requested`, the same handlers the 4 individual `ShortcutActions.MIRROR_SHAPE_*`/`MIRROR_CURVE_*` keyboard shortcuts call directly (unaffected by this UI change). `ToolBar.set_mirror_shape_enabled`/`set_mirror_curve_enabled` now grey out just the one trigger button. None of the 3 direction families (Mirror Shape/Copy Curve/Flip Shape) ship a default keybinding for their directional actions — the trigger's small corner "modifier + compass" badge (`ToolButton.set_dir_mod`, drawn by `_draw_mini_compass`) only lights up once the user rebinds them consistently via the Settings dialog: `ToolBar._shared_family_modifier(shortcuts, expected: Dictionary[StringName, PackedInt32Array])` (`refresh_keycaps()`'s one shared helper backing all 3 triggers) returns the common modifier label ("Shift", "Ctrl+Alt", ...) only if every action in `expected` resolves to exactly one combo whose keycode is among that action's own allowed arrow keycode(s), all sharing one non-empty modifier — Mirror Shape/Copy Curve pass a single specific arrow per direction (4 entries, `left_to_right → KEY_RIGHT` etc.), while Flip Shape passes 2 entries each allowing EITHER arrow of its axis (`FLIP_SHAPE_HORIZONTAL → [KEY_LEFT, KEY_RIGHT]`, `FLIP_SHAPE_VERTICAL → [KEY_UP, KEY_DOWN]`) since a flip is symmetric and doesn't care which side triggered it. Copy Curve only overwrites curve shape on an edge's already-existing mirrored counterpart (`TopologyOps.mirror_edge_curves`), never creating/moving geometry the way Mirror Shape does — gated in Edge or Curve mode with 2+ edges selected (`editor_shell._refresh_mirror_curve_enabled`). A third family, **Flip Shape** (`_flip_shape_trigger_btn`, `Glyph.FLIP_MENU`, `flip_shape_menu_requested`), only ever offers 2 directions (`TopologyOps.FlipDir.HORIZONTAL`/`VERTICAL` — `DirectionPickerPopup.setup()` gained an optional `dirs: Array[int] = DIRS` param so Mirror Shape/Copy Curve's 4-way default stays untouched) — briefly split into 2 plain half-width buttons (2026-08-09) and reverted the same day back to the single trigger+popup shape, since a single button + `refresh_keycaps()`'s combined-badge idiom already covers it once the shared logic (below) was generalized past exactly-4-directions. Unlike either sibling, `TopologyOps.flip_shape` never creates/destroys an id — it reflects every vertex (+ curved-edge `cp1`/`cp2`, + reverses each touched face's `loop` to keep winding canonical) already in the selection in place about the selection's own bbox center, gated by the exact same Shape-or-Face-mode-+-non-empty-selection predicate as Mirror Shape (`editor_shell._mirror_shape_mode_active`, shared verbatim rather than duplicated); docked panels (`FileSystemPanel` (projects-dir browser: recursive tree of `.svgart` files + subfolders, custom-drawn `_Row` rows with folder/file glyphs, chevron expand/collapse, hover-only trash delete, double-click inline rename, right-click context menu (Open/Rename/Delete); signals: `open_requested`, `new_requested`, `refresh_requested`, `rename_requested`, `delete_requested`; sits in a 200px dock column between the toolbar and canvas; `refresh(root, active_path)` rebuilds the list, active row accented); `LayersPanel` — custom-drawn rows (inner `_Row extends PanelRow` — `ui/panel_row.gd` owns the shared row idiom: hover/active painting, hover-only trash, inline rename; FileSystemPanel's rows extend it too) with eye/lock glyphs and native drag-and-drop reorder, full-width "Add Layer" row below the list; a layer with shapes on it shows a chevron (same idiom as FileSystemPanel's folder tree; expand state persists across sessions per asset, see Standing decisions "Layers panel UI state persists per asset") that lists one indented `_ShapeRow` child per `TopologyOps.layer_shapes` entry ("Shape 1", "Shape 2", ... or a custom name — every row is a face now, see Standing decisions "Lines and Outlines were fully removed"), its own eye toggle, double-click rename, and drag-to-reorder scoped to same layer, see Standing decisions "Per-shape hide, rename, reorder"; a shape with a Border shows one further-indented, non-draggable "Border" child row directly beneath it, see Standing decisions "Border shapes". Multiple `_ShapeRow`s can be grouped via right-click → "Group" (once ≥2 same-layer rows are multi-selected) — mints a real sub-layer via `TopologyOps.create_group`, since a "Group" is a sub-layer (see Standing decisions "Groups are sub-layers"), not a bespoke row type. **The panel owns a genuine, persistent multi-select of its own** (2026-08-02 (6); `_selected_shape_keys`/`_selected_group_ids`/`_selected_layer_ids`, superseding the old ctrl/shift-only `_group_multi_selected` outline outright) — a plain click on a layer/shape/Group row replaces the whole selection with just that row (highlighted via the base `_is_active` bg, `set_multi_selected`'s outline is gone), ctrl/shift-click toggles it in/out; selecting a layer row expands to every one of its current children (`_select_layer_children`/`_deselect_layer_children`), so the layer row itself highlights only when ALL its children are selected (`_all_children_selected_from` — tri-state-checkbox-tree semantics; a childless layer tracks a direct flag in `_selected_layer_ids` instead, since there's nothing to expand into). `panel_selection_changed(shapes)` fires on every change, carrying every selected shape/Group-member as `{"seed_id"}`; `editor_shell._on_panel_selection_changed` resolves each via `TopologyOps.connected_component`, unions the vertices, and feeds `CanvasView.set_edit_focus` — the one place canvas edit-focus is set from the panel (see the `CanvasView` bullet above), deliberately separate from the real `SelectionModel`. Right-clicking a single shape row instead offers "Select Vertices"/"Select Edges"/"Select Faces"/"Select Shape" next to "Duplicate"/"Delete" and "Add Border" (or "Remove Border" on a Border's own row, see Standing decisions "Border shapes") — `LayersPanel.shape_select_kind_requested(seed_id, select_kind)` (`select_kind` a `SelectionModel.Kind`, or the `LayersPanel.SELECT_ALL` sentinel for the whole-component "Select Shape") is the actual opt-in path into the real `SelectionModel`, and `editor_shell._on_layer_shape_select_kind` also switches the toolbar's Edit mode (`_tools.set_edit_mode`) to match; the reverse direction also holds for real selection — `refresh`'s trailing `selected_faces`/`selected_edges`/`selected_vertices` params (canvas `SelectionModel` contents, passed by `editor_shell._refresh_layers()`) also mark a shape row `_is_active` (auto-expanding its layer/Group so the highlight is visible) whenever ANY canvas selection touches that shape, so selecting/deselecting on canvas mirrors into the dock too — see DEVLOG 2026-08-01 (6); hovering one instead emits `shape_hover_requested(seed_id)`/`shape_hover_cleared`, routed to `CanvasView.set_hover_preview`/`clear_hover_preview` (a `{"vertices","edges","faces"}` id-set overlay that widens the existing single-element `_hover_kind`/`_hover_id` hover styling in `_draw_faces_and_edges`/`_draw_vertices` to every element of the shape at once, without touching `_selection`); Texture panel + graph editor — see `.claude/docs/TEXTURES.md`; `DockSection` (collapsible titled wrapper for one right-dock panel: divider + ▸/▾ header button, expanded state Settings-persisted per section title, optional take-leftover-height flag — wraps the right dock's Layers/Outline/Reference sections AND the whole Textures column); `StatusBar` (bottom strip; `set_export_status(ok)` shows the autonomous atlas export's last result — see Standing decisions "Atlas Export")); `ColorEditPopup` (live recolor picker, Enter/click-out commit · Esc cancel; handles ONLY the layer color-tag editor now — plain face recolor moved to the middle-click eyedrop + selection-driven Flat-section live-recolor (see the Color popup standing decision), so `_on_popup_color_preview`/`_on_recolor_commit`/`_on_recolor_cancel` no longer branch on anything else; gradient stop colors are edited directly in the embedded `GradientPanel` instead, see `.claude/docs/GRADIENTS.md`); `SettingsDialog` (opened from the file ribbon's "Settings" button, see `main/` below — see Standing decisions "Unified Settings panel"; four expandable `DockSection`s: "General" (tile period, 0 = freeform, current doc only — see Standing decisions "Infinite canvas", export px/cell, canvas zoom base), "Atlas Export" (page size, target dir + Browse), "Display" (debug-log/curved-faces toggles, curved-faces applies to current doc too), "Keyboard Shortcuts" (embeds `ShortcutsSection` directly, no nested popup)); `ShortcutsSection` (`ui/shortcuts_section.gd` — chip rows, capture-next-key, conflict-reject, reset, `handle_key_input`/`cancel_capture` driven by the owning `SettingsDialog`'s own `window_input`/`popup_hide`); `FileDialog`s for open/save-as, plus `SettingsDialog`'s atlas target-dir Browse — see `.claude/docs/ATLAS_EXPORT.md`.
- `main/` — `editor_shell.gd` / `.tscn`: thin coordinator, owns active `AssetDocument`; `_adopt_document(doc, path)` swaps it in and runs the whole-document UI refresh (`_refresh_for_document()`). Composed with feature coordinators it holds (downward calls, upward signals): `TextureWorkspace` — see `.claude/docs/TEXTURES.md`; `AtlasExportCoordinator` — see `.claude/docs/ATLAS_EXPORT.md`.

## Domain model — planar graph (straight or curved edges) with faces
**Shared-vertex** topology so moving one point updates every edge/face using it:
- **Vertex** — `int id → Vector2` grid-space position, integer-valued by convention everywhere
  except Duplicate & Scale's Free mode, which can place a vertex genuinely off-grid — see Standing
  decisions "Vertices stay integer grid coords, by convention". Also carries an optional, sparse
  paint-override color (empty by default) — see Standing decisions "Vertex/edge color paint".
- **Edge** — `id → { a, b, layer, curve:CurveKind, cp1:Vector2, cp2:Vector2, extra_cp1:Array[Vector2],
  extra_cp2:Array[Vector2], hidden:bool, name:String }`. Pure topology — an edge has no visual of its
  own (no stroke color/width/dash/cap/join/gradient) since the Lines/Outlines removal, see Standing
  decisions "Lines and Outlines were fully removed"; every visible border going forward is either a
  face's fill, an Add-Line ribbon-shape face, or a Border face. `curve` is STRAIGHT (default) / QUAD /
  CUBIC. `cp1`/`cp2` are fractional **offsets**, not absolute positions — QUAD's `cp1` offsets the
  chord midpoint (only one handle); CUBIC's `cp1`/`cp2` offset endpoints `a`/`b` respectively
  (Inkscape-style, each handle follows its own node); `extra_cp1`/`extra_cp2` are optional additional
  "force" handles per slot (see "Multi-handle curved edges" below). All curve math (`sample`,
  `abs_controls`, `svg_tail`/`oriented_svg_tail`, `subdivide`, `nearest_t`, `cycle_kind`) lives on
  `EdgeData` — canvas, exporter, picker, and topology ops all call into it rather than duplicating
  bezier formulas.
- **Face** — `id → { loop:PackedInt32Array of vertex ids, layer, fill:Color, gradient:FaceGradient,
  pattern_recipe:int, border_of:int, hidden:bool, name:String }`; a closed loop. Renders/exports as a
  straight polygon, or — per-document `AssetDocument.curved_faces` — as a path walking each boundary
  edge (straight or bowed) in the loop's direction. `gradient` (null: none — see
  `.claude/docs/GRADIENTS.md`) overrides the flat fill and wins outright if set; `pattern_recipe` (-1:
  unlinked — a `TextureRecipe` id, see `.claude/docs/HAND_PAINTED_TEXTURES.md`) is the next priority,
  tinted by `fill`; either way `fill` is kept as a resolved-cache color (the gradient's first stop, or
  the chosen pattern tint) for code that reads it directly. `border_of` (-1: not a border, otherwise
  the id of the parent face this face is a live-linked Border for) — see Standing decisions "Border
  shapes" and `.claude/docs/BORDER_SHAPES.md`.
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
- **A "shape" = face (loop, fill) + its boundary edges (pure topology — an edge has no stroke of its own, see "Lines and Outlines were fully removed").** `add_polygon_shape` builds any N-corner shape (face + N edges); `add_default_shape` is its square wrapper; insert/dissolve ops keep edges + face loops in sync. A shape can get a Border afterward via the Layers panel's "Add Border" — see "Border shapes".
- **Add-Line (the Line tool) commits a closed ribbon-shape FACE, not a standalone open edge chain — reverses the old "closed shapes only" deferral the opposite way from how it was first solved.** See "Add-Line tool" under "Lines and Outlines were fully removed" for the current design (`TopologyOps.add_line_shape`/`ribbon_loop_points`, perpendicular-offset width vertices, fixed black fill).
- **Polygon2D-style direct manipulation, not click-to-place.** One `EditTool` with Vertex/Edge/Face/Shape/Curve modes (grab-on-press; drag deforms; box-select on empty space). Creation = drop a ready-made shape (`AddShapeTool`, default Square; Triangle/Diamond/Hexagon/Octagon via `ShapeTypes`) then deform. Vertex mode: press edge → insert vertex, drag it (one undo); right-click vertex → dissolve. Modeled on `polygon_2d_plus` addon's modes — borrow interaction; its per-vertex-color WAS originally left un-ported too, until "Vertex/edge color paint" below brought a version of it back (as an isolated, optional overlay, not by adopting the addon's own triangulation/rendering). Magnet snap-to-vertex unneeded: integer grid cells coincide exactly when overlapped. (Old pen/face/select tools removed.)
- **Vertex/edge color paint (mesh-vertex-color style), 2026-08-19 — explicit per-vertex color
  overrides that auto-interpolate across a face's own corners, additive and fully isolated from
  flat/gradient/pattern fill.** `VertexStore` carries a sparse, empty-by-default color override map;
  a face renders/bakes exactly as before unless ≥1 of its own loop vertices is painted — no new
  `FaceData.PaintKind`, no per-face mode toggle. `features/vertex_color_field.gd`
  (`VertexColorField.build_sampler`) blends colors known at an arbitrary set of points via **mean
  value coordinates** (Hormann & Floater — every point weighted by geometry alone, no triangulation
  of any kind), which is exactly continuous everywhere inside the region, convex or concave, and
  gives an exact 2-point linear blend on any straight edge between two of those points. Every real
  consumer actually calls `build_boundary_sampler`/`boundary_corners_and_colors(doc, f)` instead of
  feeding it the face's few raw loop corners directly — it densely samples each boundary EDGE
  (`BOUNDARY_STEPS`, matching `FaceBoundarySampler.CURVE_STEPS`'s own render density) and
  interpolates each sample's color along that edge's own curve parameter from its start vertex to
  its end vertex, so two adjacent same-colored vertices make their WHOLE shared curve read as a
  colored rim, not just those 2 points — that's what actually gives "auto-gradient between
  connected vertices" on a curved shape (added 2026-08-19 (4), after (3) below fixed seams but a
  painted edge still didn't visibly glow along its own curve). A first version (2026-08-19)
  triangulated the corner polygon once and did plain per-triangle barycentric blending instead of
  mean value coordinates — cheaper, but wrong on a concave shape: ear-clipping invents internal
  diagonals, and blending two very different corner colors along one reads as a hard visible seam
  (reported on a crescent-moon test shape; fixed 2026-08-19 (3), see
  `.claude/docs/VERTEX_COLORS.md`). Editor preview draws a `VertexColorBaker`-baked raster (small
  offline `Image` bake, cached by a CHEAP content key — just `f.loop`'s own vertex positions/colors
  + each boundary edge's raw `to_json()` fields, deliberately never the dense sampled boundary
  array itself, since `get_texture` runs on every canvas redraw — fixed 2026-08-19 (5) after a real,
  reported perf regression ("absurdly heavy and slow"). **Bakes/keys in a translation-invariant
  LOCAL frame relative to `f.loop[0]`'s own current position, not absolute world coordinates**
  (2026-08-19 (7), same architecture `GradientBaker` already uses: bake a position-independent
  pattern once, position it cheaply via UV math at draw time) — moving a shape (Shape/Face-mode
  drag, every vertex shifting by the same delta) is a pure cache hit, zero rebake; `get_bbox(face_
  id, doc, f)` reconstructs the current world rect cheaply every call. Two earlier, narrower fixes
  ((5)'s cheap key, and (6)'s internally-computed-but-still-world-space bbox to stop a continuous
  rebake while zooming) each patched one reported trigger without removing the actual world-space-
  baking coupling; (7) removed it outright) rather than a GPU
  per-vertex-color triangle draw — the same "non-linear color field breaks GPU triangle
  interpolation" fix RADIAL gradient and `TexturedGradientBaker` already needed; a first version of
  the editor path used the GPU-triangle technique too and it separately streaked in a
  zoom-dependent way, fixed 2026-08-19 (2), before the field-math bug above was found and fixed.
  Rides `StrokeBoundarySampler`'s existing `paint: Array[Callable]` extension point for the atlas
  bake, so `PolygonSdf.bake_color`, `AtlasExportCoordinator`'s texture-composite/hi-res-bake
  detection, and the runtime shader all needed **zero changes** — see `.claude/docs/VERTEX_COLORS.md`
  for the full design — 2026-08-19 (8) closed the one gap this originally shipped with (a face with
  both a linked texture AND painted vertices used to show the vertex-color fill alone in the live
  editor canvas even though the exported atlas already composited both correctly): new
  `TexturedVertexColorBaker` (`features/textured_vertex_color_baker.gd`) mirrors
  `TexturedGradientBaker` (bake the pattern NEUTRAL/white once, multiply by the tint's own
  per-pixel color) — both now call `TextureBaker.get_texture(recipe, Color.WHITE)`, the real
  queued/cached entry point, making both classes synchronous with no `_pending`/`baked` signal of
  their own (fixed 2026-08-19 (9), after v1 of both called `TextureBaker.bake_now` instead — a
  one-shot primitive not meant for a redraw loop, per its own doc comment — which is why the
  texture silently never appeared in the editor canvas at all until this fix). Tint half baked in
  the same translation-invariant local frame `VertexColorBaker`'s (7) fix uses (so moving this
  combo's shape doesn't force a rebake either) — the pattern half stays intentionally
  WORLD-anchored (tiling phase frozen to the shape's position at its last real bake, not a live
  per-frame update), an accepted editor-preview-only cosmetic tradeoff; the exported atlas is
  unaffected. **2026-08-20 (10)** fixed a second bug (9) exposed once the composite actually started
  appearing: `TexturedVertexColorBaker`/`TexturedGradientBaker` both computed `pat_uv` as
  `world / tiling`, with `world` in grid-cell units — but `tiling` is defined in real pixels
  (`ShaderCodegen`'s `pixel_uv / tiling` convention, same one `CanvasView._face_uvs` already converts
  for). Missing that `* px_per_cell` factor stretched the pattern `px_per_cell`x too large — the
  editor showed one huge smoothed blob where the exported game asset showed the correctly-scaled,
  compact pattern. `TexturedGradientBaker.get_texture`/`_key` gained a `px_per_cell: float` param
  (it has no `AssetDocument` of its own); `TexturedVertexColorBaker` reads `doc.px_per_cell` directly
  since it already takes `doc`. `PolygonSdf.bake_color`'s own export composite branch never had this
  bug — its sample point is already in real pixel coordinates by construction. **2026-08-20 (11)**
  fixed a second, separate gap: both composites pre-rasterize into a fixed 128×128 `Image` regardless
  of the shape's actual size, then stretch it over the polygon via UVs — Godot's live shader instead
  evaluates the recipe function per screen pixel every frame, always at full resolution, so a shape
  with many tile repeats across its real-pixel extent looked visibly softer/lower-frequency in the
  editor than in-game. Bake resolution is now derived from the shape's own real-pixel extent
  (`bbox.size * px_per_cell`, clamped `[64, 512]`) instead of a hardcoded constant — both `SIZE`
  consts became `MIN_SIZE`/`MAX_SIZE` bounds; no cache-key change needed, the derived size is purely
  a function of data the key already covers. UI: Paint
  column's `PaintApply.apply_vertex_color`/`clear_vertex_color`, one-shot ops over a VERTEX/EDGE
  selection (an edge expands to its 2 endpoints) via new "Paint Selected Vertices"/"Clear Vertex
  Color" buttons — existing "Paint as Flat"/"Paint as Gradient" renamed "Fill Shape (Flat)"/"Fill
  Shape (Gradient)" for shape-scope clarity now that a vertex-scoped sibling exists in the same
  column. `AssetDocument.FORMAT_VERSION` 43.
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
- **Curved edges (quadratic/cubic bezier) — bending is Curve mode's job only, never Edge mode's.** Reverses the old "straight lines only" deferral. An edge's `cp1`/`cp2` are fractional **offsets** (not positions) so a curve rides along for free when its vertices move/mirror — see Domain model above. **Curve mode** (toolbar/`5`) is the sole interaction path: shows the hovered/selected edge's handle(s) (a single chord-midpoint handle for QUAD, both endpoint-anchored handles for CUBIC — a fresh edge's offset is zero, so it's invisible until dragged), press-on-handle bends/drags it (lazy-undo, `EditTool._drag_handle`/`_try_grab_handle`), press elsewhere on the chord selects without moving the body, right-click straightens (`curve = STRAIGHT`, data kept in case you cycle back), and `0` cycles STRAIGHT→QUAD→CUBIC on the lone selected edge (`EditTool.cycle_curve_kind`). **Edge mode never shows or grabs a handle** — pressing anywhere on an edge there, including the old handle's exact spot, just selects/moves the edge body like any other point on the chord; switch to Curve mode to bend it. The handle drag always snaps to the nearest 0.1 grid cell (decimal-grid resolution, unconditional — no toggle, see "Curve/gradient handle drags always snap to the decimal grid" below) and magnet-snaps toward another curve handle's x/y in the same shape when close. Faces bow their fill to match a curved boundary (`AssetDocument.curved_faces`, Settings-seeded default + per-doc override, SettingsDialog checkbox) — **on by default** so a bowed edge never looks clipped by a flat fill; toggle off for the old flat-polygon-fill behavior.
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
- **Continue curve angle — Curve mode, Alt+click a neighbor edge (2026-08-18).** With exactly one
  curved edge selected, Alt+clicking an edge sharing a vertex with it bends that neighbor (instead of
  just selecting it) so its tangent at the shared vertex continues the selected edge's own tangent
  there — no kink where a bow meets the next edge. `TopologyOps.continue_curve_to_neighbor(doc,
  source_eid, target_eid)` is the pure op: reads the source's control point nearest the shared vertex
  (QUAD's lone control; CUBIC's `cp1`/`cp2` depending which endpoint it is), and places the target's
  own near control on the straight-line continuation of that direction past the vertex, scaled by the
  target's chord length relative to the source's (keeps the bow proportioned across differently-sized
  neighbors). A STRAIGHT/QUAD target is (re)set as QUAD; a CUBIC target only has its near slot
  overwritten, the far one untouched — either way the touched slot's extra "force" handles (see
  "Multi-handle curved edges" above) are cleared so the primary offset alone satisfies the tangent
  exactly. `EditTool._try_continue_curve_to_neighbor(alt_held)` is checked first in `on_pressed`,
  ahead of `_try_grab_handle` (a straight neighbor's own handle sits right at its chord midpoint,
  where a click would otherwise land); on success the target is selected (replacing the old
  selection), one undo step. Mentioned in the Curve toolbar button's own hover tooltip.
- **Double-click chain-select — Edge/Curve mode, double-click an edge (2026-08-18, threshold made
  user-adjustable via a gauge 2026-08-19).** Selects the clicked edge plus every edge reachable by walking its
  shape's boundary loop outward in both directions through "smooth" corners only — a shared vertex
  where the two edges' tangents turn less than `ctx.chain_select_angle_deg` (default 45°, 15°-step
  adjustable, see below) keeps the chain going, at or above it (an actual corner/point) stops it, so
  double-clicking one segment of a rounded boundary (several short edges/arcs) selects the whole
  rounded run without spilling onto the shape's real corners. `CanvasView.pointer_double_clicked`
  (Godot's own `mb.double_click` flag on a left press, replacing `pointer_pressed` for that press
  only) → `Tool.on_double_pressed` (no-op base hook, forwarded by `ToolController` like every other
  pointer signal) → `EditTool.on_double_pressed`, the only override, scoped to Edge/Curve mode.
  `_select_edge_chain`/`_walk_chain` scope the walk to the clicked edge's own shape
  (`_shape_edges_for`, the same helper Curve mode's handle-alignment uses) and stop on a sharp
  corner, a branch (more than one other in-scope edge at a vertex), or wrapping back onto an
  already-selected edge (a fully-smooth closed loop selects everything without hanging).
  `_corner_angle_deg`/`_edge_tangent_away` read each edge's true tangent at the shared vertex via
  `EdgeData.sample()`'s first/last two points, not the straight chord, so a bowed edge's real
  curvature decides the angle. The threshold itself lives on `ToolContext.chain_select_angle_deg`
  (session-wide tool state, same idiom as `ctx.gradient_angle_snap`), Settings-persisted
  (`UI_CHAIN_SELECT_ANGLE_DEG`), adjustable via `ChainSelectAnglePanel` (`ui/
  chain_select_angle_panel.gd`) — a small floating overlay docked in the canvas's bottom-right
  corner, visible only in Edge/Curve mode (`editor_shell._refresh_tool_ui`'s
  `_mirror_curve_mode_active()` check). Collapsed it's one toggle button showing the current value
  as plain text (e.g. "45°", not an icon — readable without expanding); clicking it expands the
  panel LEFTWARD (its own `anchor_bottom_right`, mirroring `ViewOptionsPanel.anchor_top_right`'s
  math to the opposite corner, re-run on every expand/collapse since the panel's own size changes
  then) to reveal `AngleGauge` (`ui/angle_gauge.gd`) — a self-contained semicircular click/drag dial
  (colored red→green band, tick marks, needle, digital read-out), 15°-stepped over the full 0..360
  range (0 = never chain past the first vertex either way; 360 = never stop on angle alone, only on
  a branch or the loop wrapping back to the start — the turn angle `_corner_angle_deg` computes can
  never exceed 180° in practice, so cranking the gauge past that is a deliberate "select the whole
  smooth run no matter what" extreme, not a dead zone). A drag outside the dial's valid upper
  semicircle clamps to whichever end (0/360) is nearer, split at the straight-down point.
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
  setter shape. Hide was editor-only until 2026-08-17 (`CanvasView._draw_faces_and_edges` and
  `Picker.topmost_face`/`nearest_edge` skip a hidden face/edge) -- **now also excludes the shape
  from export/atlas bake**, reversing that original scoping after a real bug report (a shape hidden
  via this toggle still rendered visible in-game): `SvgExporter.to_svg`, `FaceBoundarySampler
  ._visible_faces`, `StrokeBoundarySampler.build`, and `ExportBounds._visible_edge_ids` all now skip
  a per-shape-hidden face/chain the same way they already skip a hidden **layer** (see
  `face_boundary_sampler.gd`/`SvgExporter`'s `layer.visible` checks -- same scope now, just one
  granularity finer). **Vertex handles follow
  per-shape hide too (2026-08-01)** — `CanvasView._vertex_on_visible_layer` now also requires an
  owning edge/face be unhidden, not just its layer visible, so a shared vertex only keeps showing
  if some OTHER visible+unhidden owner remains (reverses the original "ANY owner visible" rule);
  `Picker` vertex pickability is untouched (vertices stay pickable regardless — a separate,
  deliberate rule, see Picker's own doc comment). `TopologyOps.set_shape_hidden(doc, seed_id, hidden)` cascades the whole shape unit
  (hides the face + its boundary edges together, via `boundary_edge_ids`); `set_shape_name` sets the
  seed face's `name` directly. Reorder
  (`TopologyOps.reorder_shape`) reuses the existing per-shape z-order cascade
  (`bring_selection_forward`/`send_selection_backward`) stepped one notch at a time to the drop
  target's position — deliberately not a bespoke splice, so it stays consistent with the arrow-key
  Arrange actions for free. `AssetDocument.FORMAT_VERSION` bumped to 29 for the two new
  optional fields; an old file has neither key, so it falls back to visible/unhidden + the auto
  "Shape N" label, same as a freshly-created face.
- **Groups are sub-layers — a Layers-panel "Group" is an ordinary sub-layer (`LayerData.parent_id`),
  not a separate `GroupData`/`group_id` data concept.** Created via Layers-panel multi-select
  (ctrl/shift-click ≥2 same-layer shape rows) → right-click → "Group", which calls
  `TopologyOps.create_group(doc, layer_id, member_ids, name)` — mints a real sub-layer
  (`LayerStore.add_sub_layer`, the standing one-level-of-nesting cap) and reassigns every member
  face onto it via `move_shape_to_layer` (its own boundary edges' layer moves with it). Since a
  Group is just an ordinary layer row, it gets opacity/color-tag/Delete/rename/reorder/merge-down/
  full drag-and-drop for free — no bespoke `_GroupRow` UI class. "Ungroup" (`TopologyOps.ungroup`)
  moves every current member back to the parent layer and deletes the now-empty sub-layer. Dragging
  a shape row onto an existing Group sub-layer's own row reuses the same generic shape→layer
  drag-drop path every layer row already has.
- **Outline/face paint order follows layer + shape z-order (2026-08-06, superseded 2026-08-18) —
  reversed the old flat "every face in the document, then every edge in the document" two-pass
  draw** (a back-layer edge stroke used to render over a front-layer face). Moot now that edges
  paint nothing of their own (see "Lines and Outlines were fully removed" below) — `_draw_faces_and_edges()`
  still walks each layer's faces in z-order and paints fill only, no separate edge-stroke pass left
  to mis-order against it. The one piece of its reasoning that still matters: a Border (see "Border
  shapes" below) is painted as an ordinary extra face one z-order step behind its parent
  (`FaceStore.send_backward`), so two overlapping faces (a shape + its own Border) already paint in
  the right order for free, via the same per-layer z-order walk — no bespoke interleaving needed.
- **Lines and Outlines were fully removed 2026-08-18, replaced by Add-Line ribbon-shape FACEs and
  Border shapes — the entire edge-stroke rendering subsystem is gone, not just the outline-template
  library.** Reverses "Line groups" and "Outline styles + Textured Outlines + hand-drawn sketchy
  lines" (both fully removed, along with "Per-shape outline toggle" above) outright: the old pen
  tool's standalone (faceless) open-polyline edges, `RawStrokeEditSession`/`LineToolController`'s
  middle-click/shift-click per-segment/whole-line raw-stroke popup, and the named `OutlineStyle`
  TEMPLATE library ("Set Outline"/"Remove Outline"/"Edit Outline"/copy-paste-outline-style, dash/
  cap/join/multi-line ribbon geometry, geometric hand-drawn wobble, `EdgeGradient` per-edge stroke
  gradients) are all gone. So is every `EdgeData` stroke-styling field (`stroke`, `width`,
  `roughness`, `bowing`, `sketch_passes`, `dash_length`, `dash_gap`, `cap`, `join`, `line_count`,
  `line_gap`, `outline_hidden`, `gradient`) and the classes that rendered/exported/baked them
  (`SketchStroke`, `DashSplitter`, `StrokeRibbon`, `EdgeJointGeometry`, `EdgeGradientMath`,
  `EdgeGradient`, `OutlineStyle`/`OutlineStyleLibrary`/`OutlineStyleLibraryIO`,
  `OutlineStylesController`, `OutlinePanel`, `SetOutlinePopup`) — an edge is pure topology now (`a`,
  `b`, `layer`, curve fields, `hidden`, `name`), with no visual of its own; every visible border
  going forward is either a face's fill, an Add-Line ribbon-shape face, or a Border face. Standalone
  (faceless) edges cease to exist as an *authored* concept — every shape the app creates is always a
  face (a normal shape, a ribbon-shape line, or a border) — so `is_standalone_edge`/
  `standalone_chain_containing`/`face_owning_boundary_edge`/`layer_lines_share_style`/
  `layer_outline_info`/`apply_outline_style`/`outline_style_from_edges`/`clear_outline`/
  `shape_outline_info`/`set_shape_outline_hidden`/`shape_outline_edge_ids`/`add_open_polyline`/
  `merge_lines`/`convert_shape_to_lines` are all gone from `TopologyOps` too (`face_owning_edge`
  replaces `face_owning_boundary_edge`, still -1 for a raw edge with no face — the data model itself
  doesn't forbid one, only no in-app tool creates one anymore). Every Layers-panel shape row is now
  a face (`seed_id` always a face id, no more `kind`/EDGE-kind rows) — `shape_component`,
  `delete_shape`, `set_shape_hidden`, `set_shape_name`, `move_shape_to_layer`, `reorder_shape`,
  `mapped_new_seed` all dropped their `kind` param accordingly; `layer_shapes` entries are just
  `{"seed_id", "edge_ids"}`. `create_group`/`ungroup` (Groups = sub-layers, unchanged) dropped their
  EDGE-kind-member validation branch — `member_ids` is just a flat `Array[int]` of face ids now.
  `ColorEditPopup` lost its `edit_outline`/`edit_segment` modes entirely — it now handles only the
  layer color-tag editor. `.claude/docs/LINE_GROUPS.md` and `.claude/docs/OUTLINE_STYLES.md` are
  deleted; `.claude/docs/GRADIENTS.md` lost its `EdgeGradient` section (`FaceGradient` fill
  gradients are untouched). `AssetDocument.FORMAT_VERSION` bumped to 41.
  - **Add-Line tool** (toolbar `Btn.LINE`, default key `E`) keeps its click-chain UX (click to add a
    point, click the last point again / Enter to confirm, right-click pops the last point, Esc
    cancels) but now commits a closed **ribbon-shaped FACE**, not a stroked polyline —
    `TopologyOps.add_line_shape(doc, cells, layer, fill, half_width)`. Each clicked point gets two
    vertices offset **`half_width` grid units perpendicular to the local path direction**
    (default `1.0`, the original fixed width — `ribbon_loop_points`/`_line_point_normal`): an
    endpoint uses its one adjacent segment's normal, an interior point miters the normalized
    average of both adjacent segments' normals. Offsets are rounded to the nearest 0.1 grid cell
    (`TopologyOps.snap_decimal`) since a perpendicular to a non-axis-aligned segment is generally
    irrational at unit length — vertices otherwise stay on the integer grid, no curves, no
    extension past the clicked points. The two offset rows stitch into one simple `2N`-vertex
    polygon (side A forward, side B reversed) — same "not a general straight-skeleton" caveat
    `_inset_loop` (below) already carries. Fill is a fixed `Color.BLACK` default (matches the old
    pen tool's fixed-black stroke default) — a Border can be added afterward via the Layers panel,
    same as any other shape. **Wheel resizes `LineTool._half_width`** (`on_scroll`, clamped
    `[1, MAX_HALF_WIDTH=32]`), same scroll-to-resize convention `AddShapeTool` uses for its shapes
    — reset to the `1.0` default on `deactivate()`; `CanvasView.has_line_preview()` gates wheel
    routing into it exactly like `has_shape_preview()`/`has_dup_scale_preview()` already do (see
    `CanvasView._handle_button`). **Holding Shift places (and previews) points on the 0.1 decimal
    grid** (`LineTool._point_for`/`_decimal_active`) instead of the whole cell, reading the live
    fractional `ctx.canvas.cursor_world()` the same way `EditTool`'s own decimal-drag path does —
    narrowed to just Shift, not `EditTool`'s Alt/Ctrl/Shift triad, since Add-Line has no unrelated
    gesture already claiming those other two keys. `CanvasView.set_line_preview` shows the same
    ribbon polygon ghost live as points are added, via the same `ribbon_loop_points` pure-geometry
    helper (now also fed `_half_width` so the ghost always matches what a commit would produce) —
    **and shows a live idle stub straddling the cursor even before the first point is placed**
    (`LineTool._refresh_preview`'s cells-empty branch: the cursor point doubled, a degenerate
    2-point ribbon that renders as a short highlighted segment — see
    `CanvasView._draw_line_preview`), so the tool always previews something the instant it's
    activated/hovered, same idiom `AddShapeTool`'s own ghost gives from pick-up.
  - **Border shapes** — a second FACE offset 1 grid unit outward from a shape's own boundary,
    painted immediately behind it, live-linked (parent vertex moves → border vertex follows
    automatically), one per shape max, listed as a nested indented child row directly under its
    parent shape in the Layers panel, added/removed via that row's right-click "Add Border"/"Remove
    Border". Full design (data model, the live-resync mechanism, locking rules, Layers-panel UI):
    `.claude/docs/BORDER_SHAPES.md`.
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
  non-flooding "shape" unit `layer_shapes`/`set_shape_hidden`/`reorder_shape` already use — a seed
  is just that face + its own `boundary_edge_ids` (every shape row is a face now, see Standing
  decisions "Lines and Outlines were fully removed"). `connected_component`'s flooding stays correct and unchanged for
  every other caller (Shape mode click/drag, Mirror Shape, Duplicate & Scale, canvas Ctrl+D via
  `selection_target`) — those genuinely want "everything touching," only the Layers-panel row
  actions don't. **A second, narrower bug in the same area, also fixed 2026-08-03**:
  `boundary_edge_ids` dedups via `find_between`, so two adjacent faces sharing a border edge (not
  just a corner vertex) share the literal same edge id in both loops — deleting one face's row used
  to delete that shared edge outright too, breaking the OTHER still-existing face's boundary (losing
  its stroke/curve there) even though that face's own row survived. `TopologyOps.delete_shape(doc,
  seed_id)` is now the one place `_on_layer_shape_delete` performs the actual deletion —
  it deletes the face(s) first, then only deletes a candidate boundary edge if no other still-existing
  face's boundary still claims it afterward (`_edge_owned_by_any_face`); skips it otherwise. Returns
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
  shape) plus a new `TopologyOps.mapped_new_seed(seed_id, comp, new_ids)` helper to find which
  new face corresponds to the original named seed (`comp`/`new_ids` share index order by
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
- **Project file = source of truth; SVG = export artifact.** `.svgart` (JSON) preserves exact topology + layers for lossless re-edit; `SvgExporter` writes flat `.svg`/curved `<path>` for game. `AssetDocument.FORMAT_VERSION` is 42 (42's hand-painted texture became an independent overlay instead of a third
paint-kind alternative — see Standing decisions "Hand-painted texture fill: texture became an
independent overlay" — a pure semantic change to `pattern_recipe`/`gradient`/`fill` coexistence, no
field shape changed, no migration needed (an old file can never have both `gradient` and
`pattern_recipe` set, so it loads identically). 41's Lines/Outlines removal — see Standing decisions "Lines and Outlines were
fully removed" — dropped `FaceData.border_of` in (a new field: -1/not-a-border by default, no
migration needed) and removed every `EdgeData` stroke-styling field (`stroke`, `width`, `roughness`,
`bowing`, `sketch_passes`, `dash_length`, `dash_gap`, `cap`, `join`, `line_count`, `line_gap`,
`outline_hidden`, `gradient`) outright — a genuine SEMANTIC change for old files (a shape's stroke
styling is simply gone, re-author it as a Border instead), not just an ignorable dropped key, same
"test assets only, no migration needed" treatment v34's semantic width change got below. 38's Groups (`GroupData`/`GroupStore`, `FaceData`/`EdgeData.group_id`) were retired outright in favor of
sub-layers — see Standing decisions "Groups are sub-layers"; unlike most removals below, a legacy file's `"groups"` block +
`"group_id"` keys are actively migrated into real sub-layers by `AssetDocument._migrate_legacy_groups`
rather than dropped, since this project's own `library.svgartdb` has real Group data. 37's `EdgeData` gained `extra_cp1`/`extra_cp2` — optional extra
"force" handles per curve slot, see Standing decisions "Multi-handle curved edges"; an old file has
neither key on any edge, falls back to no extras/today's exact single-handle behavior, no migration
needed. 36's `LayerData` gained `parent_id` — sub-layers, see Standing
decisions "Layers panel: a layer row's highlight is a direct fact ... sub-layers"; an old file has
no `"parent_id"` key on any layer, falls back to -1/top-level, no migration needed. 35's Mirror Region tool/Preview dock removal dropped `EdgeData.mirror_of` and `preview_states` outright — see Standing decisions "The Mirror Region tool ... were both fully removed"; an old file's now-dead keys are simply never read again. 34's outline redesign removed `EdgeData.style` outright (no more id-link to an `OutlineStyle` — "Set Outline" one-shot-copied a template's fields instead, back when the Outline styles system still existed — see Standing decisions "Lines and Outlines were fully removed" for its own later, full removal at v41) and reinterpreted `EdgeData.width`/`OutlineStyle.width` from raw int pixels to a float in grid-cell units — a genuine SEMANTIC change, not just an additive/ignorable key: an old file's `"style"` key is simply never read again, and an old integer `"width"` parses back fine numerically but renders very differently now (test assets only, no migration needed, per standing project convention). 33's `EdgeData` gained `outline_hidden` — the Layers panel's shape rows got a second, narrower per-shape draw toggle next to the existing eye (`TopologyOps.set_shape_outline_hidden`): hides just the boundary/chain edges' stroke, keeping the face's fill (and picking) untouched, unlike the existing hide which suppresses the whole shape; an old file has no `"outline_hidden"` key on any edge, falls back to false/outline-visible, no migration code needed. 32's `GroupData` gained `locked` — a Group row can now be locked, gating `Picker` hit-testing the same way a locked layer does (back when a Group was its own `GroupData`/`GroupStore`, before "Groups are sub-layers" retired that scheme at v38); an old file has no "locked" key on any group, falls back to false/unlocked, no migration code needed. 31's `FaceData` gained `group_id` too — Groups now accept FACE members (shapes) alongside EDGE members (lines), mixed freely, same field/idiom as EdgeData's own `group_id` from v30; an old file has no "group_id" key on any face, falls back to -1/ungrouped, no migration code needed. 30's `EdgeData` gained `group_id` and the document gained a `groups` (`GroupStore`) table — a Layers panel Group, a layer child holding multiple standalone lines; an old file has neither key, falling back to ungrouped/no groups. 29's `FaceData`/`EdgeData` gained `hidden`/`name` — the Layers panel's shape rows got their own eye toggle (`TopologyOps.set_shape_hidden`) and rename (`TopologyOps.set_shape_name`); an old file has neither key, falling back to visible/unhidden + the auto "Shape N" label. 28's `vertex_elevated` was removed outright — half-cell snap's one-way doc-coordinate doubling was replaced by the bidirectional Grid Scale Up/Down buttons, see Standing decisions "Grid resolution scale"; an old file's `"vertex_elevated"` key is simply never read again, same treatment as v20/v22's removals. 27's vertex positions became float — `VertexStore`, `Vector2i` -> `Vector2` — for Duplicate & Scale's Free mode, see Standing decisions "Vertices stay integer grid coords, by convention"; old integer-valued JSON parses back identically, no migration code needed. 26's the Lighting feature — authoring-time directional lights baked into the exported atlas — was fully removed; the transient 25's `lights` (`LightStore`) field is gone from the document entirely, an old file's `"lights"` key is simply never read again, same treatment mirror_region's own removal got at v22. 24's `FaceData` gained an explicit `pattern_recipe` id-link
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
- **Decimal (0.1) sub-grid — a modifier-HOLD gesture (2026-08-17, replacing the old persistent
  toggle outright), unrelated to Grid resolution scale above (that one doubles/halves the doc's
  actual coordinate space; this one is a runtime drag-precision mode, the doc's coordinates are
  untouched).** Holding Alt, Ctrl, or Shift while Edit tool is in Vertex/Edge/Face/Shape mode (Curve
  mode excluded — its handles are a separate, already-unconditional 0.1-snap, see below) shows a
  dotted 0.1-cell sub-grid overlay and switches drag/insert resolution from whole-cell to 0.1;
  releasing the modifier reverts to whole-cell resolution immediately. No persisted or even
  session-sticky state exists anymore — the effective flag is computed fresh, live, on every call:
  `EditTool._decimal_active()` (`Input.is_key_pressed(KEY_ALT) or ... KEY_CTRL or ... KEY_SHIFT`,
  each with a `set_modifier_override_for_test` seam so tests don't fake the global `Input`
  singleton) is what `_drag_delta`/`_insert_point` read; `CanvasView.decimal_grid_visible()`
  (`_decimal_grid_capable and _decimal_modifier_held()`) drives the overlay the same way, with
  `_decimal_grid_capable` pushed by `editor_shell._refresh_tool_ui()` on every tool/mode switch
  (`edit_mode != -1 and edit_mode != EditTool.Mode.CURVE`) — same "editing affordance, tool-driven
  gate" idiom `set_show_vertices` already used. The overlay shows on hover, before any drag starts
  (not only mid-gesture), so `CanvasView._input(event)` also force-`queue_redraw()`s on a bare
  Alt/Ctrl/Shift press/release even with the mouse sitting still — `_gui_input`'s mouse-motion-driven
  redraw path can't detect that on its own (see "Draw-only overlays" gotcha below).
  **Off-grid geometry is never refused/locked anymore, in any mode, regardless of any modifier** —
  this reverses the entire "off-grid vertex/edge refuses drag/insert/dissolve/curve-bend/straighten/
  cycle-kind unless the toggle is on" defensive-lock design the old feature had.
  `EditTool._begin_move_from_selection` no longer checks `TopologyOps.vertex_is_off_grid` at all — a
  drag on off-grid geometry always succeeds, snapped to whole-cell without a modifier held or 0.1
  with one. `_can_insert_on` was deleted outright (insert is unconditional now, needed to avoid
  reopening the old "Vertex mode masquerading as Edge mode" bug — see DEVLOG 2026-08-04 (7) — where a
  refused insert used to fall through to a plain select+drag of the whole edge body instead).
  Vertex-mode dissolve, Edge-mode insert, and Curve mode's handle-grab/add-extra-handle/cycle-kind/
  straighten all dropped their `TopologyOps.*_is_off_grid` guards the same way — leaving any of them
  gated behind the old toggle would have made them **permanently locked** once that toggle no longer
  exists, which is exactly the trap this rework closes. The muted "read-only" tint
  (`ThemeProvider.COLOR_VERTEX_READONLY`/`COLOR_EDGE_READONLY`, `CanvasView._show_edge_readonly_tint`)
  is gone too — there is nothing "locked" left to visually flag. **Curve-mode bend handles and
  gradient axis handles are unaffected by any of this** — they already always snap to 0.1
  unconditionally with no lock and no toggle involved (`EditTool._drag_handle`,
  `GradientHandleTool._drag_handle`), per the standing decision directly below ("Curve/gradient
  handle drags always snap to the decimal grid"). **Arrow-key nudge** (`editor_shell._nudge`) can't
  use the same 3-key OR — Ctrl+arrow-adjacent combos collide with existing shortcuts (`Ctrl+D`
  Duplicate, `Ctrl+S` Save) — so Shift alone does double duty there: held, it multiplies nudge
  distance by both 8 (fast-nudge) AND 0.1 (decimal) together, landing on 0.8 cells per press. The
  entire old persistent-toggle UI surface is gone: ToolBar's "Decimal" button, Alt+Wheel Up/Down over
  the canvas (Alt+Wheel now just zooms, like plain Wheel, when no shape/dup-scale preview claims it
  for its own unrelated fine-step gesture), `ShortcutActions.VIEW_TOGGLE_DECIMAL_GRID`, and the
  Layers-panel selection auto-sync (`editor_shell._sync_decimal_grid_to_selection`) that used to flip
  the toggle based on whether a selected shape's own vertices were off-grid — none of these concepts
  exist anymore since there's no sticky state left to toggle or sync.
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
  the same face's boundary edges
  (`EditTool._shape_edges_for`/`_apply_handle_alignment`, via `TopologyOps.boundary_edge_ids`/
  `face_owning_edge`); a gradient handle matches the *other* axis point of the same face's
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
  `.claude/docs/GRADIENTS.md` — a plain face selects it (`SelectionModel.select_only`) and eyedrops
  its resolved fill into `PaintPanel`'s swatch (`ColorBar.set_paint_color`, seed-only, no signal) —
  selecting it already expands the Flat accordion section and arms its live-recolor
  (`editor_shell._sync_paint_target_from_selection`/`_resync_flat_recolor`, re-`begin()`'d on every
  `SelectionModel.changed` while Flat is open), so the very next color change repaints the whole
  current selection, not just this one face, and empty space
  is a no-op (`ColorBar.open_color_picker()` is gone — the picker is already permanently visible in
  the Paint column, nothing left to open). `_color_popup`
  (`ColorEditPopup`)'s shared shell instance lost its only other caller as a result — it now handles
  just the layer color-tag editor, see the `ColorEditPopup` architecture-map entry.
  `ColorEditPopup.edit` takes an optional `at: Vector2` (default sentinel
  `(-1,-1)` = old centered behavior, still used by its non-canvas triggers) and anchors the popup
  there instead (`_popup_sized`), clamped to the screen. GG itself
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
  **Addendum, 2026-08-18: the whole 3-way accordion is gone — Texture moved out to the Textures
  column entirely, and became an independent overlay rather than a third alternative to Flat/
  Gradient (see "Hand-painted texture fill" below).** `PaintPanel` is no longer an accordion at all:
  Flat is one plain full-width button ("Paint as Flat", no content/section of its own — recoloring
  is just "drag the picker above, then click this"); Gradient is the column's one permanently-
  expanded section (a plain `VBoxContainer`, not a `DockSection` — nothing left to collapse),
  `size_flags_vertical = SIZE_EXPAND_FILL` so it grows to consume all leftover column height and its
  own trailing "Paint as Gradient" button always lands pinned at the column's bottom edge. Both
  buttons show a `"(N)"` suffix once more than one face is selected (`PaintPanel.set_selection_count`,
  replacing `set_selection_active`/`expand_section`/`_enforce_single_open`/the `section_changed`
  signal — all removed, there's no "which section is open" state left to track). Texture's own
  trigger moved to a new `TextureApplyBar` (`ui/texture_apply_bar.gd`) at the top of the Textures
  column, above the recipe list — same `"(N)"` count-suffix rule, plus an "Using: <recipe>" read-out
  (which recipe a click will link) and the old "Linked: <recipe>" read-out for the current
  selection's own state (moved verbatim from `PaintPanel.set_texture_target_label`). A Draw-dock
  `TexturePanel` row click now *always* arms `ctx.pattern_recipe` (`TextureWorkspace
  ._on_recipe_selected` dropped its old "which Paint-column section is open" branch entirely, along
  with the `paint_color_selected` signal/the "pick this recipe's marker color instead" meaning a
  click used to have) — `ctx.active_paint_kind` and `SettingsKeys.UI_PAINT_PANEL_SECTION` are both
  gone, nothing consumes them anymore. `PaintApply.apply_texture`/`FaceStore.set_pattern` dropped
  their `tint`/`ctx.color` argument outright — linking a texture no longer touches `fill`/`gradient`
  at all (see "Hand-painted texture fill" below for the full data-model change this enabled). Flat's
  live-recolor-on-drag (`_flat_recolor_session`) lost its "only while the Flat section is open" gate
  for the same reason — it now always previews onto whichever selected faces are flat-tinted
  (`gradient == null`), gated by nothing but the session's own inactive-empty-set no-op.
- **Hand-painted texture fill: texture became an independent overlay, not a third paint-kind
  alternative (2026-08-18) — a face can be linked to a texture recipe AND independently painted flat
  or gradient at the same time, the tint painting OVER the texture instead of replacing it.** Reverses
  the original v1 design's three-way mutual exclusion (`FaceStore.set_fill`/`set_gradient`/
  `set_pattern` used to each null out the other two — now `set_fill`/`set_gradient` leave
  `pattern_recipe` untouched, and `set_pattern` leaves `fill`/`gradient` untouched; tint itself stays
  exclusive, flat XOR gradient, unchanged). `FaceData.PaintKind` dropped `PATTERN`; `paint_kind()` was
  renamed `tint_kind()` (`FLAT`/`GRADIENT` only) and a new `has_texture() -> bool` reports the link
  separately. Flat-tint-over-texture needed no rendering changes (it already worked — `TextureBaker
  .get_texture(recipe, f.fill)`'s shader-uniform bake, unchanged). Gradient-tint-over-texture is
  new — confirmed with the user as a true per-pixel spatial composite (the gradient sweeps across the
  shape, not a flattened single color), needed in both places a textured face renders: **editor
  preview** via a new `TexturedGradientBaker` (`features/textured_gradient_baker.gd`) that bakes the
  recipe neutral/white once then rasterizes a composite `Image` over the face's world-space bbox,
  multiplying each texel's wrapped pattern sample by the gradient's color at that same world point
  (`fg.axis_t`/`fg.to_gradient().sample(t)`, the same idiom `StrokeBoundarySampler`'s atlas-export
  "paint" callable already used) — `CanvasView._draw_face_fill` now checks `pattern_recipe` first and
  branches on `gradient` presence, drawing the composite with plain bbox-relative UVs instead of
  `_face_uvs`' tiled ones; and **Atlas Export baking** via an additive branch in `PolygonSdf
  .bake_color` (when a pixel's face has both a valid `paint[idx]` gradient sampler AND a
  `pattern_images[idx]`, they multiply instead of the old either/or), fed by
  `StrokeBoundarySampler.build` now reporting `pattern_recipe_ids` unconditionally (no longer forced
  to `-1` whenever a gradient is set) and `AtlasExportCoordinator._build_pattern_arrays` baking a
  gradient-tinted face's pattern with `Color.WHITE` specifically so the multiply reproduces the tint
  exactly. **Accepted tradeoff**: the composite always externally multiplies regardless of whether the
  recipe's own graph wires a `Paint Color` node — flat-tint-over-texture is unaffected (still respects
  the graph's own wiring). See `.claude/docs/HAND_PAINTED_TEXTURES.md` for the full writeup.
  `AssetDocument.FORMAT_VERSION` bumped to 42 — pure semantic change (an old file can never have both
  `gradient` and `pattern_recipe` set, so it loads identically under the relaxed model), no migration.
- **Gradient fills** — per-face inline `FaceGradient`, no shared library (unlike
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
  | right dock (Layers section — the Outline section that used to sit alongside it was removed with
  the rest of the Outline styles system, see Standing decisions "Lines and Outlines were fully
  removed") | Textures column (Textures panel + Reference image,
  stacked). A first cut
  (2026-07-02) folded Textures + Preview into the right dock too; user preferred them as their own
  columns (they want the width for thumbnails/preview frames) — so each is a whole-column
  `DockSection` that minimizes to its header strip instead (2026-07-03). `DockSection` = divider + ▸/▾ header,
  expanded state Settings-persisted per section title; Reference defaults collapsed.
  `DockSection.set_subtitle(text)` appends "— text" to the header without touching collapse state
  (a subtitle identical to the title collapses back to a bare title instead of rendering e.g.
  "X — X", `_update_header_text`) — generic infrastructure; every right-dock section is a plain content Control wrapped in
  `DockSection`, no exceptions. Offscreen work backing a hidden section is skipped and caught up on expand
  (`_request_preview` guards on `is_visible_in_tree`).
- **The shell delegates whole feature clusters to coordinator Nodes it holds** (`TextureWorkspace`,
  `AtlasExportCoordinator`) rather than absorbing their handlers — same downward-calls/upward-signals
  rule as tools/panels. Each coordinator owns its game-wide library, its `Autosaver`, and its UI
  wiring; the shell only routes cross-feature concerns (view switch, canvas repaint, doc dirty).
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
  `TODO.md`. Same pass added the 6 previously-shortcut-less toolbar buttons
  (Grid Scale Up/Down, the 4 Mirror Shape buttons) as real, rebindable `ShortcutActions` entries so
  every toolbar button is now listed in this section — see the `features/` bullet above.
- **Atlas Export is the one game asset export path, and is manual-only (reversed 2026-08-04 — was autonomous/debounced).** Ships a shared SDF/color atlas (not flat baked pixels) — bakes every `.svgart` via `AtlasExportCoordinator`, no selection UI. An edit marks the export pending (`StatusBar`'s "changes not exported yet" pill) but never fires it itself; the user must click that pill or hit Ctrl+E (`FILE_EXPORT`) to actually run it — quitting the app with a pending export does NOT flush it either. Packing/writer/manifest/coordinator mechanics: `.claude/docs/ATLAS_EXPORT.md`. The SDF bake technique itself (what gets packed, and the dead-end history behind why): `.claude/docs/PREVIEW_CRISP_EDGES.md` — read before touching this code. Atlas Export also generates game-side `StaticAssets`/`DynamicAssets` render classes (`AssetClassWriter`) — see `.claude/docs/GAME_ASSET_CLASSES.md`.
- **Render category is a real, UI-driven `AssetDocument` field, not derived from the asset's store path (2026-08-20) — full cutover of the folder-convention codegen signal `GAME_ASSET_CLASSES.md` originally shipped with the same day.** `AssetClassNaming.category_for_path`/`variant_for_category`/`static_class_name`/`dynamic_family`/`dynamic_member_key` (the old `"props/rock_a"`-style path parsers) were removed outright, no fallback; every asset now carries its own `render_category`/`creature_facing` fields (`AssetDocument.FORMAT_VERSION` bumped to 44, then 45; `AtlasManifest` v6, then v7), edited via the FileSystem dock's per-row category badge + right-click "Render Category…" popup (`RenderCategoryPopup`, `ui/render_category_popup.gd`) — 4 real stored category values (Static Prop/Wind Plant/FX-Projectile/Creature, even though Prop and FX currently codegen identically as "static/base" — kept distinct for future-proofing) and a fixed N/E/S/W facing picker for creatures (never free text, by explicit user choice). Unlike `ColorEditPopup`/`LayerOpacityPopup`, clicking outside the popup **cancels**, not commits — there's no live canvas preview to justify the quiet-commit shortcut those two popups use. **A separate stored `creature_family` field was added then removed again the same day (v45)** — a creature's grouping family is instead derived straight from its own asset name (`AssetClassNaming.creature_family_from_name`, strips a trailing `"_<facing>"` suffix), matching the project's existing "facings share a filename prefix" naming convention, one less field to fill in by hand. A tagged creature row also shows its facing as a single-letter (N/E/S/W) label right beside its category badge on the FileSystem dock, not just in the hover tooltip. See `.claude/docs/GAME_ASSET_CLASSES.md`.
  **Assets panel organized into category sections (2026-08-22) — supersedes this bullet's original "the FileSystem dock's folder tree itself is untouched" framing.** `FileSystemPanel.refresh()` now renders 5 fixed, always-visible section headers (`_CategoryRow`, `_CATEGORY_ORDER`: Uncategorized first — new assets always start there — then Static Prop/Wind Plant/FX-Projectile/Creature) instead of one flat folder tree at the top level; each section independently expands/collapses (in-memory only, same as the existing per-folder `_expanded` state) and contains its own derived virtual-folder tree, scoped to just that category's assets via new `AssetStore.list_tree_for_category(category_filter, expanded)` — a folder with zero matching descendants under a given category is pruned entirely (falls out of `_walk` deriving dirs purely from a pre-filtered key pool; `list_tree` itself is unchanged, now just `_walk` over `all_keys()`). Folder *derivation* is untouched (still purely path-splitting), only no longer the panel's top level. `AssetStore.category_counts()` backs each header's `"Label (N)"` count. The same real folder path can legitimately appear nested under more than one section (mixed-category contents) — its `_expanded` collapse state is shared across sections deliberately (one real folder, one collapse state), not namespaced per-section. `_Row`'s four per-category glyph-drawing helpers (`_draw_category_glyph` + `_draw_glyph_prop/_wind_plant/_fx/_creature`) became `static` with an explicit leading `CanvasItem` param so `_CategoryRow`'s own header dot can share them (Godot's `draw_*` calls paint onto whichever object they're called on, so a shared drawer needs that object passed in rather than assuming `self`) — the tiny chevron stays duplicated into `_CategoryRow`, matching this file's existing "copy small glyph helpers, don't share" precedent (see `LayersPanel`'s own chevron copy). No `AssetDocument.FORMAT_VERSION` bump — UI/query-layer only, no persisted field shape changed.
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
- **Never assign `Control.size` directly on a Container whose content visibility changes after boot — it can get permanently stuck at a previous, larger size.** `Control.size`'s setter clamps UP to `get_combined_minimum_size()` on the control itself, and that value can be a step stale right after a CHILD's own `visible` flips (confirmed real bug, `ChainSelectAnglePanel`, 2026-08-19 (3)): its `_reanchor()` used to do `size = _hb.get_combined_minimum_size() + margin` — correct while EXPANDING, but collapsing computed a smaller target that kept getting clamped back up to the panel's own stale (still-expanded) cached minimum, so the panel visually never shrank back down. `ViewOptionsPanel.anchor_top_right()` uses the identical "assign `size` directly" pattern and never hit this, only because its content is fixed at boot — it only ever computes once, so there's no shrink transition to expose the staleness; a panel whose content visibility can toggle during the session (an expand/collapse button, a conditionally-shown row, ...) is the actual risk case. Fix: never assign `self.size` — set `offset_left/right/top/bottom` (+ `anchor_*`) directly from a locally-computed target size instead, letting Control DERIVE `size` from those; that sidesteps the clamp entirely, since it isn't the `size` SETTER being invoked.

# Response Rules
- Be terse. No filler.
- One-sentence answers when possible.
- No trailing summaries of what you just did.
- Skip "Here's what I did..." preambles.
- Code changes: show only diff, not whole file.
- Don't repeat question before answering.
