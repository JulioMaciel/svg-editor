# DEVLOG

Dated, append-only implementation history. Newest entries at the top. See `CLAUDE.md` for the
durable rules/architecture and `TODO.md` for forward-looking candidates.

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
