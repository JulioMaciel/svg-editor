# Session log — `DebugLog`'s per-launch action trail for AI bug analysis

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature or investigating a bug; `../../CLAUDE.md` itself keeps just a short
pointer + a Gotchas bullet).

## What it is

Every app launch, `DebugLog` (`core/debug_log.gd`) opens one fresh session file under
`_logs/session_YYYYMMDD_HHMMSS.log` (a hardcoded absolute path sibling to the project, same
convention as `SettingsKeys.DEFAULT_STORE_PATH`/`DEFAULT_TEXTURE_LIBRARY_PATH` — not `user://`, so
a human or Claude can browse it directly). Retention: newest `DebugLog.MAX_SESSIONS` (20) sessions
are kept, oldest pruned right before each new one is created. Latest session = the
lexicographically-last filename in `_logs/` (zero-padded timestamp, so sort-by-name ==
chronological) — deliberately no separate "latest.txt" pointer file, since that could dangle if a
session file is ever deleted by hand and a plain sort never can.

`DebugLog.line(text: String)` is unchanged and remains the one entry point every call site uses —
this was already a ~70-call-site convention across the codebase before this feature; the log just
became session-scoped (was: one file, truncated every time logging was toggled on) instead of a
one-shot debug dump. Toggling the `debug/log_enabled` Settings checkbox off then back on mid-session
resumes writing into the *same* file, it does not truncate or start a second one.

## Line format

Three line shapes, all flushed immediately per line (crash-safe):

- **Context line**, `>> ctx asset=<key> tool=<label> layer=<id>` — written only when that tuple
  differs from the last one actually written (`DebugLog.set_context`, called from
  `main/editor_shell.gd`'s `_refresh_tool_ui()`, `_set_active_layer()`, and `_on_fs_rename()` — the
  three places tool/mode, active layer, and current asset key change). This is what keeps the log
  compact: ordinary action lines never have to restate what asset/tool/layer they happened under.
- **Action line**, `[area] message` — the pre-existing convention, unchanged. Tag vocabulary in use:
  `boot io edit paint line add atlas texture outline layers clipboard fs view undo redo delete
  dup-scale mirror-curve make-shape merge-vertices gradient reference`.
- **Diagnostic line**, `[dbg:<short-tag>] message` — temporary, added by a Claude agent during bug
  analysis (see workflow below), never a permanent call site.

Example excerpt:
```
[reset] 2026-08-11 09:14:02
>> ctx asset=untitled tool=NONE layer=0
[boot] svg-editor shell ready
>> ctx asset=props/chair tool=EDIT/VERTEX layer=0
[io] opened props/chair
[edit] insert v41 on e17
>> ctx asset=props/chair tool=PAINT layer=0
[paint] face f9
[io] saved props/chair
```
The `tool=NONE`/`asset=untitled` line right after boot (before a real document is adopted and
`ToolController.deactivate_all()` has run) is expected every session — not a bug.

Tool labels: `TOOL` or `TOOL/MODE` (`EDIT/VERTEX`, `EDIT/CURVE`, `ADD/SQUARE`, `ADD/CAPSULE`,
`PAINT`, `GRADIENT`, `PATTERN`, `REFERENCE`, `LINE`, `DUP_SCALE`, `NONE`) — see
`_tool_context_label()` in `editor_shell.gd`.

## Workflow: adding temporary diagnostic lines during bug analysis

This is the operational reason this doc exists.

1. **When investigating a reported bug, read the latest `_logs/session_*.log` FIRST**, before
   speculative code reading. Reconstruct the user's actual tool/asset/layer sequence from the
   `>> ctx` lines and the surrounding `[area]` action lines — this is usually enough to narrow down
   which subsystem/call site to look at before opening a single source file.
2. If the existing log doesn't have enough resolution at the suspect call site, add a temporary
   line there: `DebugLog.line("[dbg:<short-tag>] <what you need to see>")`. Pick a short,
   bug-specific, greppable tag (e.g. `[dbg:mirror-dup]`) — not a generic one like `[dbg:tmp]` —
   so it won't collide with a future unrelated investigation and stays easy to find again later.
3. Ask the user to reproduce, then re-read the new session log.
4. Once the bug is understood/fixed, **choose one of two outcomes** — a judgment call, not a
   runtime flag or config toggle for a single one-off probe (see "Verbose mode" below for the one
   deliberate exception, aimed at a different, recurring situation):
   - **Remove** the line entirely if it was purely exploratory and unlikely to matter again.
   - **Comment it out in place**, directly above the disabled call, with a greppable marker so a
     future recurrence is fast to re-enable — left right next to the code it observes, not moved
     to a separate "diagnostics" section:
     ```gdscript
     # DIAG(2026-08-11): re-enable if selection drops on mirror-dup recurs — logs pre-scale bbox
     # DebugLog.line("[dbg:mirror-dup] pre-scale bbox=%s selection=%dv" % [bbox, sel.count()])
     ```
     Grep `DIAG(` to find every disabled diagnostic left in the codebase this way.

**Worked example — why selection-change logging is *not* a permanent baseline call site.**
Selection changes (a plain click, a box-select) fire on nearly every user gesture — even coalesced
to "only log when it actually differs," that's a per-click frequency that conflicts with staying
compact, and what got selected is normally already implied by whichever `[area]` action line
follows it (`[edit] insert v41 on e17` already names the target). So `SelectionModel`'s mutators
carry no baseline `DebugLog.line` call. If a specific bug investigation genuinely needs
selection-change visibility, that's exactly the case for step 2 above: add `[dbg:sel]` lines at
`SelectionModel`'s mutators for the duration of that investigation, then remove or disable them
per step 4 once done — don't re-add it as a permanent call site without re-deriving this tradeoff.

## Verbose mode — the exception to "no runtime flag"

The workflow above is for a narrow, one-off probe: add a `[dbg:tag]` line, reproduce, then remove
or `DIAG(...)`-comment it. It doesn't fit a different situation — an active, possibly multi-session
manual-test bug hunt where the compact baseline just isn't enough detail and the user wants a lot
more input/output visibility without a dialog trip every time they reproduce.

For that case: `DebugLog.set_verbose(bool)`/`is_verbose()` gate a second entry point,
`DebugLog.verbose_line(text)`, on top of the normal `_enabled` gate. It's driven by a one-click
`CheckButton` in `StatusBar` ("Verbose log", `ui/status_bar.gd`), persisted at
`SettingsKeys.DEBUG_VERBOSE_LOG_ENABLED` (`debug/verbose_log_enabled`), **off by default**. Toggling
it logs a `[boot] verbose log ON`/`OFF` marker via the normal `line()` path, so the session log shows
exactly when a verbose window was active.

Call sites added under this mode are **not** throwaway — unlike step 4 above, don't remove or
`DIAG`-comment a `verbose_line()` call once its bug is fixed. Leave it in place so the next
investigation (of that bug recurring, or an unrelated one at the same call site) already has the
detail available the moment verbose mode is flipped back on. This is the project's one deliberate
exception to "avoid infra for a single-purpose need" — because the need here isn't single-purpose,
it's the recurring cost of manual-test bug hunting.

As of this writing no `verbose_line()` call sites exist yet — the toggle/API landed first,
call sites get added the next time a bug hunt actually needs them.

## Log to Clipboard — pointing Claude at exact elements

A `Button` right after "Verbose log" in `StatusBar` (`log_to_clipboard_requested`). The shell
(`editor_shell._on_log_to_clipboard`) builds a `SelectionReport` (`features/selection_report.gd`,
pure) of the live selection, puts it on the OS clipboard, echoes the summary on the status line, and
writes ONE session-log line: `[clipboard] selection log <timestamp>: <summary> (<tool>)`. The same
timestamp heads the report, so a pasted report locates its moment in the named session log. Read-only
— no undo step, nothing persisted.

Report shape (grid kind):
```
[svg-editor selection] 2026-09-27 14:03:11
asset: creatures/wolf · grid · px_per_cell 8 · tile_period 0 (freeform) · store projects/library.svgartdb
tool: EDIT/SHAPE · active layer: Body/Head (L3)
session log: C:/.../_logs/session_20260927_140001.log
selected: 1 shape · 2 faces · 8 edges · 8 vertices
## shapes (1)
- Body/Head/Eye[left] · seed f10 · parts f11 · layer L3 · 8 verts · bbox (3, 3)-(7, 5) · fill #ff0000ff
## faces (2): f10 f11
## edges (8): e1 e2 …
## vertices (8): v1 v2 …
```
- **Mode-aware**: the Edit mode's own unit gets one detail row per element; every other selected kind
  a compact id list. Outside the Edit tool: faces → shapes, else edges, else vertices.
  - Vertex: position, `off 0.1 grid`, `coincident vN` (seam twins / stacked duplicates, 1e-4 bucket),
    owning faces + Lines by full path, `orphan` (from the shell's `OrphanScan` result), vertex colour.
  - Edge / Curve: endpoints + positions, curve kind (Curve mode adds `cp1`/`cp2` + extra-handle
    counts), layer, faces running along it (`faces N:` — more than 2 is suspicious), Lines, flags.
  - Face: path, `part of`, loop ids, bbox (loop vertices), fill / gradient / pattern / stroke, flags.
  - Shape: faces grouped by compound primary, `parts`, `partial k/n faces selected`, border, paint.
  - Layer: layers owning the selected faces/edges/Lines plus the Layers-panel row selection; z index,
    visibility/lock/opacity, counts, Layer Border recipe, component/instance, selected shapes on it.
  - Lines get a detail row in any mode; Layers-panel rows (edit focus, not `SelectionModel`) get their
    own `layers-panel selection` section outside Layer mode.
- SVG kind (`build_svg`): `nodes` (tree path, kind, subpath/anchor counts, fill/stroke, flags) and
  `anchors on nN` (`spS:aA` local + world position).
- Ids: `v` vertex, `e` edge, `f` face, `ln` Line, `L` layer, `n` SVG node — the same ids stored in
  `library.svgartdb` under the asset key. Paths come from `ElementPaths` (the Layers panel's own
  naming rule, side tags as `[top-left]`).
- Caps: 200 detail rows, 500 ids per list, 64 ids per loop/chain, 8 owners per vertex/edge.

**When the user pastes a report**: take the asset key + ids as ground truth, read that asset's entry
in `projects/library.svgartdb` (or its session log) rather than guessing from the path text.

## Housekeeping

- `.gitignore` covers `/_logs/`; `export_presets.cfg`'s `exclude_filter` excludes `_logs/*` from
  the exported PCK. **Session logs contain real asset/file paths and must never ship inside a
  built EXE** — if either exclusion is ever touched, re-verify this.
- Retention (`DebugLog.MAX_SESSIONS`) is a plain `const`, not a Settings key — deliberately, to
  avoid a config toggle for a single tuning value nobody has asked to control per-session.

## Testing

`tests/unit/debug_log_test.gd` covers filename generation/pattern, the `>> ctx` dedup rule,
retention pruning, enable/disable-resumes-same-file behavior, and verbose-mode gating
(`verbose_line` no-ops unless both `_enabled` and `_verbose` are on), using
`DebugLog.use_log_dir_for_test(dir)` (mirrors `Settings.use_config_for_test`) to redirect off the
real hardcoded `_logs/` dir. `tests/unit/status_bar_test.gd` covers the "Verbose log" `CheckButton`
seeding/emit and the "Log to Clipboard" button; `tests/unit/selection_report_test.gd` and
`tests/unit/element_paths_test.gd` cover the report text and path naming. `tests/framework/test_runner.gd` disables `DebugLog` by default
(`DebugLog.set_enabled(false)` at the top of `_ready()`) so an ordinary tool-test suite exercising
`DebugLog.line()` incidentally never writes into a real session file — before this fix, every test
run silently wrote into the live debug log (a real pre-existing gotcha, fixed alongside this
feature, not just for it).
