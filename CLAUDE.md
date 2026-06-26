# This Godot Project — `svg-editor`

A standalone **vector SVG editor** for drawing **game art assets** for the *stronghold* game
(`C:/Users/User/Documents/Godot/stronghold`) — a rimworld-like, top-down 2D, grid/tile-based
medieval-magic game. It is a sibling tool to the custom IDE at `C:/Users/User/Documents/Godot/godot-ide`
and follows the same architecture and AI-driven workflow.

Phase-1 scope: **named layers, vector paint (fill/stroke colors), multi-selection, and a
points → edges → faces** vector model. **Grid-limited straight lines only** — integer
coordinates, **no curves, no decimals** (deferred). Native and exclusively **dark mode**.

The editor saves an editable **project file** (`.svgart`, the source of truth — preserves exact
topology) and **exports `.svg`** into the stronghold assets folder, where Godot auto-imports it
as a texture. The editor never builds the game; it only produces assets for it.

---

# Knowledge base layout (read this first)

Project knowledge is split across three in-repo, version-controlled files:

- **`CLAUDE.md`** (this file) — always-loaded durable context: project rules, architecture map, gotchas, standing decisions. Keep it lean.
- **`DEVLOG.md`** — the detailed, dated implementation history (how each feature was built). **Read on demand**, not every task.
- **`TODO.md`** — forward-looking candidate features (not started until explicitly discussed).

**RULE: Never create external memory files** (e.g. `~/.claude/.../memory/`). All durable project
knowledge stays in-repo — here or in `DEVLOG.md`. When a decision is made, add a dated `DEVLOG.md`
entry; if it changes a standing rule, also update this file.

---

# Git workflow

- **Never create branches.** Work directly on `main`.
- **Auto-commit to `main` once the full pipeline is green** (parse check → tests → build EXE). Never commit a red/broken state — fix first, or tell the user it wasn't committed.
- **Never push.** The user always pushes manually.

---

# Project rules — read and apply before any GDScript / Godot work

## GDScript Typing
Every variable must end up with a concrete, non-`Variant` type. `:=` (inference) is fine when the
right-hand side has a known type; never use `:=` on a `Variant`-returning expression (e.g.
`cfg.get_value(...)`) — use explicit `var x: T = expr`. Type Arrays/Dictionaries with concrete
element types; prefer `Packed*` arrays for native types (`PackedVector2Array`, `PackedInt32Array`).
The generic assertion helpers in `tests/framework/test_case.gd` are the one deliberate exception.

## No Hardcoded Strings
Never use hardcoded string literals for dictionary keys, signal names, input actions, or settings
keys — declare a `const K := &"name"` (StringName) at file scope and use it. Settings keys live in
`core/settings_keys.gd` (`SettingsKeys`). Signals are stricter: reference them **directly**
(`changed.connect(cb)`, `changed.emit()`), never by name.

## SRP decoupling rule
Single Responsibility, everywhere — no monolith classes/files. One focused responsibility per class;
prefer composition (small objects held by a coordinator) over god-objects. Downward calls, upward
signals; controllers/tools never call each other — `main/editor_shell.gd` is the only coordinator.
Keep pure logic (model, ops, exporter) free of UI so it stays unit-testable. Follow data-oriented
patterns (arrays/dicts of plain data processed by free functions) where it makes sense.

## Pre-build UI in scene files, not runtime from scripts
Build UI in `.tscn` scenes and reference nodes via Godot unique access (`%Name`), not node-path
strings. Code-built child Controls need `set_anchors_and_offsets_preset(PRESET_FULL_RECT)` (anchors
alone leave a 0×0 control that draws nothing).

---

# Validate after every change (headless parse check)

```powershell
C:\Users\User\Documents\Godot\exe\Godot_v4.6.1-stable_win64.exe --headless --editor --quit
```

**GOTCHA: `--editor --quit` can exit 0 _with_ script parse errors — check stderr, not just the
exit code.** After adding a new `class_name`, this run also refreshes
`.godot/global_script_class_cache.cfg` (needed before any scene/test referencing that class loads).
The parse check is necessary but not sufficient — pair it with the test suite.

---

# Build the Windows EXE after changes — RULE: always, as the final step

This project is AI-driven; the user revision-tests against the built executable and rarely opens
Godot. **Always rebuild the EXE as the last step** of any change touching app code/scenes/resources,
so the user just reopens `build\svg-editor.exe`.

```powershell
build_exe.ps1            # release -> build\svg-editor.exe (single file, PCK embedded)
build_exe.ps1 -Debug     # debug build (keeps console/stderr)
```

**Order of operations for every change: parse check → tests → build EXE.** Only build once parse +
tests are green; if either fails, fix first and say the EXE wasn't built. Skip the build only for
changes that can't affect the app (edits to `*.md`, `tests/`, or this file). Report the build result
(path + size). Config lives in `export_presets.cfg` (committed); `build/` is git-ignored. One-time
prereq (satisfied): the 4.6.1.stable export templates.

---

# Testing (in-repo runner) — RULE: run after every change

Framework: our own ~2-file runner under `tests/framework/` (no third-party dependency — copied from
the IDE). It discovers `tests/**/*_test.gd`, runs each suite, prints a summary, and exits 0 (all
pass) / 1 (any failure or none found).

- Suites live in `tests/unit/`; one per source file: `tests/unit/<source>_test.gd`, headed
  `extends "res://tests/framework/test_case.gd"` (extend **by path**, NOT a `class_name`).
- Test methods are `test_<behavior>()`; override `before()/after()/before_test()/after_test()`.
- Assertions are flat methods on the base (`assert_true/false`, `assert_eq/ne` (deep-compares
  arrays), `assert_lt/gt`, `assert_null/not_null`, `assert_contains`, `assert_has/has_all`,
  `assert_size`, `assert_empty/not_empty`, `fail`).
- **Bases** (extend the closest fit): `test_case` (plain) · `settings_test_case` (isolates the
  `Settings` autoload onto a temp config) · `node_test_case` (+ `_mount(node)` so `_ready` runs) ·
  `temp_dir_test_case` (a throwaway `user://` dir for disk round-trips).
- A test may be a coroutine — the runner `await`s it (`_await_frames`, `_await_until`).

```powershell
tests\run_tests.ps1               # whole suite
tests\run_tests.ps1 topology      # only suites whose path contains "topology"
```

**THE RULE — after ANY change:** run the suite. **Add tests with every change** — new feature →
add/extend its `<source>_test.gd`; bug fix → add a regression test first. A change is not done
until its tests pass. A scene whose root script fails to parse **hangs** the runner — keep parse-clean.

---

# Architecture map (current)

Standalone Godot 4.6.1 app; **pure GDScript**; GL Compatibility renderer. SRP-decoupled: downward
calls, upward signals; `main/editor_shell.gd` is the only coordinator.

- `core/` — `Settings` autoload (ConfigFile) + `SettingsKeys` constants; `DebugLog` (auto-logging). Session = the last `.svgart` path stored in Settings, reopened on launch.
- `theme/` — `ThemeProvider` (dark palette for panels, canvas background, grid lines, hover/selection).
- `documents/` — the model + persistence: SRP-split stores (`VertexStore`, `EdgeStore`, `FaceStore`, `LayerStore`) held by `AssetDocument` (coordinator + metadata, emits `changed`); `DocumentIO` (save/load `.svgart` JSON); `SvgExporter` / `SvgWriter` (pure model → SVG string → disk).
- `features/` — `GridSnapper` (world↔grid + snap), `topology_ops` (pure mutations: `add_default_shape`, `insert_vertex_on_edge`, `dissolve_vertex`, `move_vertex`, delete-cascade, `connected_component`), `SelectionModel`, `History` (snapshot undo/redo), `Picker` (mode-aware screen-space hit-test), `RecolorSession` (live preview-on-drag recolor of the selection with commit/cancel, one undo step); tools = `EditTool` (Vertex/Edge/Face/Shape modes) + `AddShapeTool` + `PaintTool`, routed by `ToolController`.
- `ui/` — `CanvasView` (Control; `_draw()` renders grid/faces/edges/vertices + hover/selection highlights + add-square/insert ghosts; routes mouse as grid-cell + right-click signals; pan/zoom); `ToolBar` is a **floating left island** overlaid on the canvas's top-left (tall `ToolButton`s = custom-drawn glyph + label + shortcut keycap, accent-highlighted when active); docked panels (`LayersPanel`, `ColorPanel`, `StatusBar`); `ColorEditPopup` (live recolor picker, Enter/click-out commit · Esc cancel); `FileDialog`s for open/save/export.
- `main/` — `editor_shell.gd` / `.tscn`: the thin coordinator, owns the active `AssetDocument`.

## Domain model — planar straight-line graph with faces
A **shared-vertex** topology so moving one point updates every edge/face that uses it:
- **Vertex** — `int id → Vector2i` grid cell (integers only).
- **Edge** — `id → { a, b, layer, stroke:Color, width:int }`; a polyline is a chain of edges sharing vertices.
- **Face** — `id → { loop:PackedInt32Array of vertex ids, layer, fill:Color }`; a closed loop.
- **Layer** — `id → { name, visible, locked, order }`; z-order = layer order; entities reference a layer id.

Coordinates are integer grid cells (`Vector2i`). Export scales cells → pixels via `px_per_cell`.

---

# Standing decisions (the "why" — don't re-litigate)

- **Shared-vertex topological model.** Points, edges, and faces reference shared vertex ids, so
  editing one vertex propagates to every edge/face using it. Pure `topology_ops` hold the mutations
  (insert-on-edge, dissolve, delete-cascade, connected-component) and are the testable core.
- **A "shape" = a face (loop, fill) + its boundary edges (stroke, width).** Closed filled polygons
  only — no standalone open polylines. `add_default_shape` makes a square (face + 4 edges); the
  insert/dissolve ops keep edges and face loops in sync.
- **Polygon2D-style direct manipulation, not click-to-place.** One `EditTool` with Vertex/Edge/
  Face/Shape modes (grab-on-press; drag deforms; box-select on empty space). Creation = drop a
  default square (`AddShapeTool`) then deform. Vertex mode: press an edge → insert a vertex and drag
  it (one undo); right-click a vertex → dissolve. Modeled on the `polygon_2d_plus` addon's modes —
  we borrow the interaction, not its triangulation/per-vertex-color. Magnet snap-to-vertex is
  unneeded: integer grid cells coincide exactly when overlapped. (Old pen/face/select tools removed.)
- **Project file is the source of truth; SVG is an export artifact.** `.svgart` (JSON) preserves
  exact topology + layers for lossless re-edit; `SvgExporter` writes a flat `.svg` for the game.
- **Integer grid coordinates, straight lines only.** No bezier/curves, no sub-cell decimals
  (deferred — see `TODO.md`).
- **Paint = vector fill, not raster.** The Paint tool recolors a face's fill or an edge's stroke
  from the current color. No bitmap layers / brush engine.
- **Export target = stronghold's assets folder** (configurable via `export/target_dir`, default
  `stronghold/assets`). Godot auto-imports the `.svg` → `CompressedTexture2D`. The editor never builds stronghold.
- **Testing = our own in-repo runner** (copied from the IDE) — no third-party deps; runs as a scene
  so autoloads are live.

---

# Gotchas & hard-won lessons (carried from the IDE; verify as we hit them)

- `--editor --quit` can exit 0 *with* parse errors — scan **stderr** for `SCRIPT ERROR`.
- A headless run that "hangs" is usually a scene whose root **script failed to parse** → `_ready`
  never runs → nothing calls `quit()`. Suspect a parse error first.
- **In this tool's non-interactive PowerShell, a bare `& nativeExe ...` can silently no-op.** Shell
  out via `Start-Process -PassThru -Wait` with explicit `-RedirectStandardOutput/-Error` (see
  `build_exe.ps1` / `tests/run_tests.ps1`).
- A code-built child Control needs `set_anchors_and_offsets_preset(PRESET_FULL_RECT)`, not
  `set_anchors_preset(...)` — anchors-only leaves a 0×0 control that draws nothing.
- Draw-only overlays: `mouse_filter = IGNORE`, `PRESET_FULL_RECT`, and `queue_redraw()` on
  caret/scroll/resize/document change.
- `ColorPicker` can stretch a `wrap_controls` window off-screen — keep `wrap_controls=false`, clamp
  size to `get_tree().root.size`, and put tall controls in a `ScrollContainer`.
- Verify rendering by snapshotting a real frame:
  `get_viewport().get_texture().get_image().save_png(...)`.
- After adding a new `class_name`, run `--editor --quit` once to refresh the class cache before
  tests/scenes that reference it.
