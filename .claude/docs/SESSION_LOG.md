# Session log — `DebugLog`'s per-launch action trail for AI bug analysis

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — **read on demand**, only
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
resumes writing into the *same* file, it does not truncate or start a second one. **The file opens lazily on the first
line written** (`[reset]` is its first line): an enabled-but-silent process creates none -- a stub file would count
against `MAX_SESSIONS` and evict a real session (this happened: every test run left one). The test runner and the
CLIs (`asset_gen`, benches, headless export) therefore `DebugLog.sandbox(user://...)` themselves; a suite that
redirects the dir restores it with `restore_log_dir()`. `DebugLog` is thread-safe (a mutex), since bakes and trace
jobs log from worker threads.

## Line format

Three line shapes, all flushed immediately per line (crash-safe):

- **Time line**, `@ HH:MM` — written in front of the next line whenever the wall-clock minute changed (not per action).
- **Context line**, `>> ctx asset=<key> tool=<label> layer=<id>` — written only when that tuple
  differs from the last one actually written, **and only in front of an action line** (`set_context` just records it: boot's
  three back-to-back switches, or A -> B -> A with no action, leave nothing). Called from
  `main/editor_shell.gd`'s `_refresh_tool_ui()`, `_set_active_layer()`, and `AssetLibraryController.on_rename()` — the
  three places tool/mode, active layer, and current asset key change). This is what keeps the log
  compact: ordinary action lines never have to restate what asset/tool/layer they happened under.
- **Action line**, `[area] message` — see "Line style" below. Tag vocabulary in use:
  `boot io edit nudge paint line add atlas texture outline layers clipboard fs view undo redo delete
  dup-scale mirror mirror-curve flip make-shape split hull bridge grow curve outline filter
  subtract subtract-z simplify fit svg svg-select svg-node svg-pen svg-filter svg-colors gradient
  reference sel bin err warn refused slow exit`.
- **Engine errors**, `[err] <message> @<file>:<line>` / `[warn] ...` (`DebugLogSink`, a `Logger` installed by
  `SessionLogController.install_sink` as the shell's first act): script errors, `push_error`/`push_warning`, `printerr`.
  Max 3 per file:line, then one `[err] @<file>:<line> +suppressed`; the script backtrace follows as indented `verbose_line` rows.
  The release EXE has no console, so this is the only place they surface.
- **`[refused] <status text>`** — every `StatusBar.set_action_error` (the one refusal choke point), so a refusal whose
  feature logs nothing of its own still shows (`DebugLog.refusal` skips it when the line just written already says `refused`/`FAILED`, so no refusal is stated twice). **`[slow] <label> ms=N`** — a `ShellBusy.run` op of `ShellBusy.slow_ms`
  (250) or more. **`[exit] clean`** — written on a normal quit: a session without it ended in a crash or kill.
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
[edit] move VERTEX v=1 d=2,0
>> ctx asset=props/chair tool=EDIT/FACE layer=0
[outline] open faces=2 lines=0
[outline] width=0.5 faces=2 lines=0
[io] saved props/chair
```

## Line style — written for AI agents, not humans (user rule, 2026-09-27)

Both the baseline and the verbose log are read by agents, so every line is compact and
non-redundant:
- `[tag] <verb> key=value ...` — verbs `open`, `close`, `cancel`, `apply`, `refused: <why>`; no prose,
  nothing the `>> ctx` line already says (asset/tool/layer).
- Notation from `DebugLog`'s formatters — the SAME one the Log to Clipboard report uses: ids
  prefixed `v e f ln L n`; id lists via `DebugLog.ids` (sorted, runs `v1..4`, `-` for none, capped
  at 500 with `,+N`); numbers via `DebugLog.num` (`3`, `0.25`); points via `DebugLog.vec` (`x,y`);
  enums by declared name via `DebugLog.enum_name` (`CUBIC`, `HORIZONTAL`).
- **Baseline** (`line`): one line per user action — counts plus single ids (`f10`, `ln3`).
  **Verbose** (`verbose_line`): the id lists (`in=` / `out=` / `f=`), per-tick parameter changes
  (`params ... -> ok|refused:<why>|none`) and per-group detail. A preview tick never logs at baseline.
- A panel's `close` is logged only by its toggle-off / X paths — apply, cancel and a sibling op page
  displacing it already imply it.

## Toolbar coverage

Every ToolBar / ModeBar feature (both asset kinds) logs; `tests/framework/log_capture.gd` lets a
suite assert its lines. Keep this table current when a toolbar feature is added or changed.

| Feature | Baseline | Verbose adds |
|---|---|---|
| Any tool / mode switch | `>> ctx … tool=EDIT/SHAPE` | `[sel]` trail |
| Edit drags (all modes) | `[edit] move <MODE> v=N d=x,y [shape_instances=N]`, `[edit] bend eN handle=I kind=K`; one-shot edits `insert`/`dissolve`/`straighten`/`fill`/`chain`/`kind=`/`auto-fit`/`extra-handle`/`mirror-curve` | move `v=<ids>`; bend `cp1= cp2= extras=` |
| Arrow/WASD nudge | `[nudge] v=N` once per coalesced run (= undo step) | `v=<ids>`, each step `d=x,y` |
| Add shapes (+ picker, vertical capsule) | `[add] <shape> fN LN at=x,y half=H [vertical]` | — |
| Line | `[line] lnN LN pts=P width=W` | `chain=` |
| Dup Scale | `[dup-scale] +f= +e= +v= shrink= mode= free=`, `refused: nothing selected` | `in= out=` |
| Make Shape | `[make-shape] fN LN from=K` | `from=` |
| Split | `[split] fA at vX,vY -> fA,fB` | — |
| Make / Release Hole (`HOLES.md`; toolbar pair, Layers shape menu, shortcut) | `[hole] make fI -> fE holes=N` (one per pick), `release fE.. -> fN..`, `make|release refused: <why>` (every outcome and refusal also reaches the status line as `Make Hole: ...`; a refusal pushes no undo step) | `make fI ring=v..`, `release holes=[{face, hole}..]` |
| SVG Make / Release Hole (`HOLES.md`; node menu, shortcut) | `[svg-hole] make nI -> nE holes=N`, `release nE.. -> nN..`, `make|release refused: <why>` | — |
| Select by Color (`SelectByColor`) | `[select-by-color] colors=#c,#c shapes=+N`, `none colors=`, `refused: <why>` (a selection change: no undo step) | `f=` added shape ids |
| Hull (`TARGET_PICK.md`) | `[hull] open sel=N`, `target fN`, `close` / `cancel`, `K faces -> fN mode=keep\|delete` / `refused: <reason>`; `[hull] mode=keep\|delete` from the right-click or the panel checkbox | `in=`, `paint=` (the target) |
| Bridge (`TARGET_PICK.md`) | `[bridge] open sel=N` (the corners), `target fN`, `close` / `cancel`, `fKEEP+fGONE -> fKEEP gap=<cells²>` / `refused: <reason>` | `v=` (the 4 picked corners) |
| Grow (`TARGET_PICK.md`) | `[grow] open sel=N`, `target fN`, `close` (toggle-off), `cancel` (X / Cancel / Esc), `fKEEP <- N faces mode=keep\|delete seams=S` / `refused: <reason>`; `[grow] mode=keep\|delete` from the right-click or the panel checkbox | `in=` (the shapes grown over), `minted=` (junction edge copies) |
| Mirror / Flip Shape | `[mirror] dir= shapes= axis=x@c mode= <non-zero counts>` / `refused dir=`, `[flip] axis= faces= v=` | `in= out=`, `f=` |
| Center | `[view] center zoom=` | — |
| View Options: Tile Grid / Seams | `[view] tile grid on\|off`, `[view] seams on\|dim` | — |
| Fit | `[fit] open frame=WxH -> <outcome>`, `close`, `cancel`, `refused:`, `apply frame=a->b x<f> v=a->b dropped= outlines_rebuilt= strength=` | `params target= strength= whole=` |
| Outline: Outline block | `[outline] open\|close\|width=\|color=\|color cancel\|align=\|join=\|cap=\|remove faces=N lines=M` | `f= ln=` |
| Outline: Add / Remove Outline (the Outline page's buttons and the Layers shape menu share one handler; `SHAPE_OUTLINES.md`) | `[outline] add\|remove shapes=N` (a refusal logs nothing and pushes no undo step) | `in=` shape ids |
| Outline: Expand to Shapes (`OUTLINE.md`) | `[outline] expand shapes=N out=M` (a refusal logs `[outline] expand refused: <why>` and pushes no undo step) | `in=` face ids, `out=` new shape ids |
| Paste SVG (Ctrl+Shift+V; `SVG_ASSETS.md`) | open grid asset: `[svg] pasted into L<id>: N shape(s), H hole(s), M Line(s)[ -- <warnings>]` / `[svg] paste into grid refused: <why>` (also on the status line, no undo step); open SVG asset / nothing open: `[svg] pasted N node(s)`; Paste as Grid: `[svg] pasted N node(s) as grid source <key>` then `[svg2grid] …` | — |
| Focus Bench (toolbar "Focus Bench", after Select by Color; `FOCUS_BENCH.md`) | `[focus] open shapes=N steps=N start=N`, `refused: <why>`, `step i/N shapes=N`, `weight colour=W steps=N`, `tab <tag>`, `add-<colour/same> added=N focus=N`, `<tab>[-move/remove/expand] shapes=N <info>` (an Accept), `<tab> refused: <why>`, `finish step=i/N` | `pick <tab> shape=N` |
| Trace Image ("+ New" → Trace Image…, Ctrl+Alt+V / Paste as Grid with an image on the clipboard; `RASTER_TRACE.md`) | `[trace] open px/cell=N`, `image WxH from <origin>` (clipboard / file / drop), `file refused (not an image)`, `file FAILED to load`, `paste: no image on the clipboard`, `plan colors=N shapes=N rings=N anchors=N faces=N ms=N` (each finished trace), `refused <why>` (also on the status line), `apply (Accept) colors=.. shapes=.. rings=.. anchors=.. faces=..` then the Paste as Grid lines for `traced_svg`, `cancel` (Esc / Cancel), `paste: clipboard image unreadable` | `params colors=N smooth=S min=N bg=<bool> side=N` (a knob moved) |
| Filter | `[filter] open scope= faces=`, `close`, `rescope`, `reset`, `isolate=` | `<criteria> -> matched/scope` (ids via `[sel]`) |
| Subtract / Subtract Z | `[subtract\|subtract-z] open scope= faces= min_area= -> <outcome>`, `[subtract] target fN` (the picked cutter, plain Subtract only), `close`, `cancel`, `refused:`, `apply …` | `scope=`, `params min_area=`, `in= out=` |
| Simplify | `[simplify] open scope= faces= strength= -> <outcome>`, `close`, `cancel`, `refused:`, `apply faces= v=a->b …` | `scope=`, `params strength=`, `in= out=` |
| Paint (Flat/Gradient/Texture ids) | `[paint] flat=#c\|gradient\|texture=rN faces=N`, `refused …` | `f=` |
| Curve panel (Curve mode) | `[curve] kind=\|match\|copy\|paste` | — |
| Canvas middle-click (not a toolbar button) | `[hide] middle-click shapes=N lines=M`; Alt: `[paint] select + eyedrop face fN (alt+middle-click)` | hide `f= ln=` |
| Layers-panel eye Ctrl+click (solo, `LAYERS_PANEL.md`) | `[hide] solo keep=N hid layers=A shapes=B lines=C shown=D` (nothing logged when nothing changes) | `keep= hid= shown=` (`L1 f2..4 ln1`) |
| Outline selection silhouette (`OUTLINE.md` "Wrap = Selection") | `[outline] silhouette shapes=N out=M rings=K` (one-click or the page's Create), `silhouette refused: <why>`, `open selection shapes=N rings=K` (the page in selection mode), `style copied from the selection` / `style pasted into the selection` | `silhouette out=` new shape ids |
| Outline mode (`OUTLINE.md` "Outline mode") | `[outline] open faces=N lines=M` (entering the mode), `close` (the page's X), `pick layer L<id>` / `pick layer L<id> (up)` (the middle-click climb), `scope=shape\|layer manual` (the page's switch) / `request` (layer badge / menu / climb); the scope line is logged only when it changes | `[outline] f=… ln=…` ids |
| Layer Outline settings panel (`LAYER_OUTLINES.md` "The settings panel", the Outline page's Layer face) | `[outline] layer open L<id> rings=N outline=<bool>`, `retarget L<old> -> L<new>` (the open panel following the active layer), `cancel` (X / Esc / Cancel; closing the Outline closes the page silently), `apply L<id>` / `apply L<id>: recolored` / ` refused: <why>`, `style copied L<id>: N ring(s)`, `style pasted into L<id>`, `export L<id>: N shape(s)[ as is]` / ` refused: <why>` | `preview L<id> N piece(s) <ms>ms[ cracks=N]`, `preview L<id> refused: <why>` (a preview tick never logs at baseline; ` cracks=N` also ends `[layers] layer outline L<id>: …` while the recipe seals cracks; ` band=1 fallbacks=N` likewise while it is a Band recipe) |
| Layer Outline menu actions (Layers panel; Update / Remove / multi-layer Add + Paste / Exclude) | `[layers] layer outline L<id>: N shape(s), rings=5+2px`, `layer outline L<id> refused: <why>`, `layer outline L<id> removed: N shape(s)`, `layer outline x2: L[1, 2]` / `layer outline style x2: L[1, 2]` (a multi-select Add / Paste), `layer_outline_excluded seed=N -> true\|false`; every outcome and refusal also reaches the status line as `Layer Outline: ...` | — |
| Sub-layer Z-index (Layers panel row menu, `LAYERS_PANEL.md` "Sub-layer Z-index") | `[layers] z L<id> -> <z>/<siblings>` | — |
| SVG Select / Nodes / Pen | `[svg-select] move nodes=N d=`, `[svg-node] move\|handle\|insert\|remove nN …`, `[svg-pen] nN anchors= closed=` / `dropped` / `cancel` | select `move n=` |
| SVG Filter / Colors | `[svg-filter] open\|close\|rescope\|reset\|isolate=`, `[svg-colors] open\|close\|isolate=\|refused:\|repaint paths= groups=` | criteria; per group `#c <- <ids>` |
| Layers view / dock width (`LAYERS_PANEL.md` "Grid view") | `[layers] view=list\|grid tile=N cols=auto\|N rel=on\|off` on commit (toggle, Cols pick, Size release, end of a Ctrl+wheel burst), `[layers] filter="…" shown=N` / `filter off`, `[layers] expand-all\|collapse-all n=N`, `[layers] box n=N [add]`, `[dock] layers width=N` on grip release | selection via `[sel]` |
| Assets delete / Recycle Bin (`RECYCLE_BIN.md`) | `[fs] deleted <key> bin=#a,#b\|- dropped=N`, `[bin] open n=N`, `[bin] restored #id <old> -> <key>[ open]` / `restored n=N renamed=R[ open]`, `[bin] purged #id <key>` / `purged n=N`, `[bin] emptied n=N`, `… FAILED` | group: `[bin] restore\|purge #id <key>` per entry |
| Keyboard commands (Ctrl+A, F, Ctrl+0, Ctrl+= / Ctrl+-, Enter on a page, A→B→A, Ctrl+Tab previous asset) | `[select-all] unit=N n=M`, `[view] fit zoom=Z`, `[view] frame selection zoom=Z`, `[confirm] applied the open page`, `[io] previous-asset -> <key>`, `[session] restored <key> (undo=<bool>)`, `[undo] <label>` / `[redo] <label>`; every refusal also reaches the status line in the warning colour and the log (only if the feature did not already log `refused`) | — |
The `tool=NONE`/`asset=untitled` line right after boot (before a real document is adopted and
`ToolController.deactivate_all()` has run) is expected every session — not a bug; since the ctx line is lazy it is now usually
folded into the first real context.

Tool labels: `TOOL` or `TOOL/MODE` (`EDIT/VERTEX`, `EDIT/CURVE`, `ADD/SQUARE`, `ADD/CAPSULE`,
`PAINT`, `GRADIENT`, `PATTERN`, `REFERENCE`, `LINE`, `DUP_SCALE`, `NONE`) — see
`SessionLogController._tool_context_label`.

## Workflow: adding temporary diagnostic lines during bug analysis

This is the operational reason this doc exists.

1. **When investigating a reported bug, read the latest session log FIRST** with `tools/log.ps1` (never a whole-file Read):
   no args = the newest session with content; `-List` (lines / last `@` / `exit` / errs per session); `-Back N`;
   `-Tail N`; `-Tag edit,undo` (matches under their `@` / `>> ctx`); `-Errors` (`[err] [warn] [refused] [slow]`, `[dbg:*]`,
   any `refused`/`FAILED`, `[exit]`). Do this before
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

Call sites: every toolbar feature's id-list detail ("Toolbar coverage" above), plus two tied to
Log to Clipboard (below), all in the same compact notation:
- **`[sel]` selection trail** (`SessionLogController._log_trail`, `SelectionReport.trail` /
  `svg_trail`): one line per actual change of what is selected — `[sel] f10,f12..14 ln2 panel=L1`,
  `[sel] v41 also=e17..19`, `[sel] none`. Ids only, the Edit mode's unit (Shape mode: compound
  primaries; Layer mode: layers), stray kinds as `also=`, Layers-panel rows as `panel=`. Deferred and
  coalesced (`SessionLogController.queue_trail` — the delete paths remove one id at a time), deduped per
  asset+text, re-queued on a tool/mode change (the unit changes), written immediately on Verbose-ON so
  a window starts from the current selection. Costs one bool check while verbose is off. This is the
  deliberate exception to "selection changes are not a baseline call site" (worked example above):
  opt-in only.
- **Report mirror**: a Log to Clipboard click writes the report's rows into the log too (below).

## Log to Clipboard — pointing an agent at exact elements

A `Button` right after "Verbose log" in `StatusBar` (`log_to_clipboard_requested`). The shell
(`SessionLogController.on_log_to_clipboard`) flushes the pending document save (so the store on disk matches
the ids), builds a `SelectionReport` (`features/selection_report.gd`, pure) of the live selection,
puts it on the OS clipboard, echoes a human summary on the status line, and logs
`[clipboard] report HH:MM:SS` (the time the report header names). Verbose off: the `[sel]` trail
text is appended to that one line. Verbose on: the report's rows follow it, indented two spaces,
minus the header (asset/tool are already on the log's `>> ctx` line), and the report header carries
a `verbose` token — telling the agent the session log holds the `[sel]` trail and the report copy.
No undo step.

**Written for AI agents, not humans (user rule, 2026-09-27): compact, no redundancy.** Only what the
store cannot answer cheaply goes in — ids, derived paths, positions, anomalies, app state. Anything
readable from `library.svgartdb` by id (paint, loops, bbox, curve handles, most flags) stays out.
Keep it that way when adding fields.

```
asset=creatures/wolf kind=grid tool=EDIT/VERTEX log=session_20260927_140001.log@14:03:11 active=L3
vertices 2:
v41 3.2,4 f10,f12 offgrid twin=v88
v42 5,4 f10 orphan
also: e17..19
paths:
f10 Body/Head/Eye[left]
f12 Body/Head/Shape 2
```
- Header: `store=` only when not the default path; `unsaved` only when the pre-report flush failed;
  `verbose` when Verbose log is on; `t=` instead of `log=…@` when logging is off. Empty selection →
  `selection=none`.
- Rows are id first, tokens, path LAST (paths may contain spaces). Ids: `v` `e` `f` `ln` `L` `n`;
  lists compress runs (`e17..19`).
- Mode's own unit gets one row per element. Shape/Layer mode omit the implied vertices/edges/faces;
  other modes put stray kinds on one `also:` line. Outside the Edit tool: faces → shapes, else edges,
  else vertices.
  - Vertex: `x,y`, owner faces/Lines by id (paths once, in the trailing `paths:` legend), `offgrid`
    (off the 0.1 grid), `twin=` (coincident within 1e-4 — seam twins, stacked duplicates), `orphan`.
  - Edge / Curve: `va-vb`, owners by id (legend), kind only when curved, `hidden`, `orphan`.
  - Face: `part_of=`, `hidden`, path. Shape: faces grouped by compound primary, `parts=`,
    `partial=k/n`, `hidden`, path. Layer: effective `hidden`/`locked`, `panel` (a Layers-panel row
    pick), path. Line: `hidden`, path.
  - Layers-panel rows outside Layer mode: own `panel layers N:` section.
- SVG kind: `nodes N:` rows `n5 PATH hidden Root/Group/path_2`; `anchors n5 K: <path>` rows
  `s0a3 12.5,4` (node-local).
- Caps: 200 rows per section (`+N more`), 500 ids per list.

**When the user pastes a report**: asset key + ids are ground truth — read that asset's entry in
`projects/library.svgartdb` (and the named session log) rather than guessing from path text.

## Housekeeping

- **Engine log vs tests** (2026-10-18): `tests/run_tests.ps1` and `tools/ship.ps1` pass `--log-file build/godot_test.log` / `godot_parse.log`.
  Godot keeps 5 files in `%APPDATA%/Godot/app_userdata/SVG Editor/logs/`; test runs used to rotate the EXE's `godot.log` (the only record of
  a native crash) away. A log without `[exit]` in `_logs/` + the EXE's `godot.log` is now the crash evidence.
- Boot `[io]` lines: `asset store unreadable ... locked=` (library failed to parse; original kept as `<path>.corrupt-<stamp>`, `.bak` tried),
  `last launch did not finish opening X -- skipped` (the `boot_pending` setting survived a crash/hang), `layer parent cycle broken n=`.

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
real hardcoded `_logs/` dir (it also covers the lazy open, lazy ctx and `@` lines). `tests/unit/debug_log_sink_test.gd` covers the engine-error lines, `shell_busy_test.gd` `[slow]`, `session_log_controller_test.gd` `[exit]`. `tests/unit/status_bar_test.gd` covers (`[refused]`, the "Verbose log" `CheckButton`
seeding/emit and the "Log to Clipboard" button; `tests/unit/selection_report_test.gd` and
`tests/unit/element_paths_test.gd` cover the report text and path naming. `tests/framework/test_runner.gd` disables `DebugLog` by default
(`DebugLog.set_enabled(false)` at the top of `_ready()`) so an ordinary tool-test suite exercising
`DebugLog.line()` incidentally never writes into a real session file — before this fix, every test
run silently wrote into the live debug log (a real pre-existing gotcha, fixed alongside this
feature, not just for it).
