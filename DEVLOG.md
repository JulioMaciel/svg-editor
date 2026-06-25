# DEVLOG

Dated, append-only implementation history. Newest entries at the top. See `CLAUDE.md` for the
durable rules/architecture and `TODO.md` for forward-looking candidates.

---

## 2026-06-25 — Phase 1 editor complete (domain → tools → file IO)

Built the full phase-1 editor on top of the bootstrap, in committed stages (each parse → tests
→ build green):

- **Domain core** (`documents/`, `features/`): shared-vertex graph — `VertexStore`, `EdgeStore`,
  `FaceStore`, `LayerStore` (+ `EdgeData`/`FaceData`/`LayerData`), coordinated by `AssetDocument`
  (metadata + a single JSON form reused for file IO *and* undo snapshots). `GridSnapper` (pure
  screen↔cell), `TopologyOps` (vertex reuse, edge dedup, close-face, vertex move, delete-cascade,
  layer delete), `SelectionModel` (multi-kind), `History` (snapshot undo/redo).
- **Persistence**: `DocumentIO` (`.svgart` JSON save/open), `SvgExporter` (pure model → SVG:
  per-visible-layer `<g>`, faces `<polygon>`, edges `<line>`, cells scaled to integer px),
  `SvgWriter` (writes SVG to disk, creates dirs).
- **UI** (`ui/`, `theme/`): `ThemeProvider` (dark), `CanvasView` (renders grid/faces/edges/
  vertices, pan/zoom-to-cursor, routes input as grid-cell signals, pen-preview + select-box
  overlays, screen-space `Picker` hit-testing), `ToolBar`, `LayersPanel`, `ColorPanel`,
  `StatusBar`.
- **Tools** (`features/`): `ToolContext` + base `Tool` + `ToolController`; `PenTool` (continuous
  edges / outline close), `FaceTool` (filled polygon), `SelectTool` (click/shift-multi/box-select
  + drag-move, edges/faces follow), `PaintTool` (recolor fill/stroke).
- **Shell** (`main/editor_shell.gd`): file bar (New/Open/Save/Save As/Export) + dialogs, tool +
  panel wiring, keyboard (V/P/F/B tools, Ctrl+Z/Y undo/redo, Ctrl+N/O/S/Shift+S, Ctrl+E export,
  Delete, Esc-cancel), and session restore (reopen last `.svgart` on launch).

**Integration**: SVG exports default into `stronghold/assets/…` (configurable). A test loads an
exported SVG via Godot's own SVG engine (`Image.load_svg_from_string`) — the importer's path — so
assets are guaranteed to import into the game.

**Decisions made along the way** (now in `CLAUDE.md`): pen = outline edges (no auto-fill),
face = fill only (no edges); one undo snapshot per pen/face stroke; export only *visible* layers
(WYSIWYG); editor UI built procedurally in `editor_shell` (panels are SRP classes, convertible to
scenes later) rather than one large hand-authored `.tscn`.

**Verified**: 61 unit tests pass; parse clean; windowed render of a filled square + outline +
vertices confirmed; full-app screenshot confirms layout; EXE builds (~100 MB).

---

## 2026-06-25 — Project bootstrap (phase 1, step 1)

Created the `svg-editor` project skeleton, mirroring the IDE (`godot-ide`) architecture and
AI-driven workflow, to draw vector SVG game assets for *stronghold*.

**What was set up**
- **Build/test infra** (copied/adapted from the IDE): `build_exe.ps1` (headless export →
  `build/svg-editor.exe`, single EXE, PCK embedded, via the reliable `Start-Process` pattern);
  `export_presets.cfg` ("Windows" preset, `embed_pck=true`, product "SVG Editor", excludes
  `tests/*`, `*.md`, `_editor_debug.log`; no custom icon yet — `.ico` is a later nicety);
  `tests/run_tests.ps1` + the in-repo runner (`tests/framework/*`, `tests/test_main.tscn`) +
  `tests/unit/smoke_test.gd`.
- **Core infra**: `core/settings.gd` (`Settings` autoload, ConfigFile + typed getters/setters,
  incl. `get_color/set_color`) registered in `project.godot`; `core/settings_keys.gd`
  (`SettingsKeys` — sections editor/ui/grid/export/debug + project defaults incl.
  `DEFAULT_TARGET_DIR = stronghold/assets`); `core/debug_log.gd` (`DebugLog` — flat, immediately
  flushed `[area] message` log at `svg-editor/_editor_debug.log`).
- **Shell placeholder**: `main/editor_shell.tscn` + `editor_shell.gd` (enables `DebugLog` from
  settings; placeholder label). Set as `run/main_scene`; window 1600×900; GL Compatibility kept.
- **Docs**: this `DEVLOG.md`, `CLAUDE.md` (rules + architecture + standing decisions), `TODO.md`.
- `.gitignore` extended for `build/` and `_editor_debug.log`. `.claude/settings.local.json` perms.

**Standing decisions recorded** (see `CLAUDE.md`): shared-vertex topological model; `.svgart`
project file is source of truth + `.svg` export; integer grid / straight lines only (no curves);
vector-fill paint (no raster); export into stronghold assets; in-repo test runner.

**Gate**: parse check clean · `tests\run_tests.ps1` green (smoke) · first `build_exe.ps1` produces
`build/svg-editor.exe`.
