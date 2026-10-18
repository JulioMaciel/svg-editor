# Undo / Redo

Whole-document snapshot history. Everything here lives in `features/history.gd`,
`features/tool_context.gd`, and `main/editor_shell.gd`'s `_undo`/`_redo`/`_restore_entry` trio.

---

## Why snapshots, not command diffs

Assets are small (a few hundred vertices), and `AssetDocument.to_json()` already exists as the
**one** serialization path shared by file IO (`AssetStore.serialize` → `AssetStoreIO`) and by
`snapshot()`/`restore()`. A command-diff system would need a second, parallel description of every
mutation and would drift from that path the first time a field was added. Snapshots cost one
`to_json()` per edit and can never miss a field.

`History` keeps two `Array[Dictionary]` stacks capped at `LIMIT = 100`. `push` appends and **clears
the redo stack** — that clear is the only thing that forks history, which is why a mutation that
skips `push` is not merely un-undoable but actively corrupting (see "The rule" below).

`version()` counts stack movements. It exists so a caller can ask "did anything touch history since
I last looked?" without reaching into the arrays — `EditCommandsController.nudge`'s coalescing uses it, and so do the
tests. A refused undo/redo (empty stack) is not a movement.

---

## Entry shape

```gdscript
{"doc": AssetDocument.snapshot(), "ui": <restorable UI state>, "label": "Simplify"}
```

`"label"` is the step's name for the status line ("Undid: Simplify" / "Redid: Simplify"). `begin_change(label)` /
`record_change(label)` take it; it is optional -- an unlabelled step reads "Undid last change". `_undo` stamps the
REDO entry with the same label (`History.undo_label()` / `redo_label()` peek it first), so Redo names the step too.
An empty stack says "Nothing to undo" / "Nothing to redo" (warning colour). New call sites should pass a label.

`History` never looks inside an entry — they are opaque Dictionaries, so the class stays UI-free and
unit-testable. `ToolContext.make_entry()` builds them.

The `"ui"` half carries the selection ids, the canvas edit focus, the active layer, and the Layers
panel's own row highlight. It is deliberately **not** in `AssetDocument.to_json()`: none of it is
persisted art, and putting it there would mean a `FORMAT_VERSION` bump plus writing session UI state
into every saved asset. History entries never reach disk, so the entry is the right home.

`EditorShell` installs `_capture_ui_state` onto `ToolContext.ui_state_provider` once, in
`_setup_tools`. That indirection is required: `begin_change()` is called from ~25 sites in
`edit_tool.gd`, `paint_apply.gd`, `add_shape_tool.gd`, `line_tool.gd`, `gradient_handle_tool.gd`,
`reference_tool.gd` and `duplicate_scale_tool.gd`, none of which can reach the shell. Left unset (in
unit tests, or any headless `ToolContext`) entries carry an empty `"ui"` dict and restore behaves
exactly as it did before UI state existed.

**Redo is asymmetric, by design.** `begin_change()` is a *pre*-change hook, so an entry's UI state is
the state from just before the edit — undoing a delete restores the selection that existed the
instant before it. But `_history.undo(_ctx.make_entry())` pushes the *current* state onto the redo
stack, captured at the moment Ctrl+Z was pressed. So redo restores post-edit geometry with
undo-time UI state. That is standard for snapshot histories and not worth extra machinery.

---

## The rule: every persisted document mutation is an undo step

Under whole-document snapshots, "this edit isn't its own undo step" is **not achievable**. If a
handler mutates a persisted field without pushing, then:

1. the next Ctrl+Z restores a snapshot that predates the edit and silently reverts it, with no way
   back; and
2. the next Ctrl+Y silently reverts it too, because only `push` clears the redo stack.

The field cannot be excluded from the snapshot either — it is the same `to_json()` used for file IO.
So there are exactly two options for any persisted field: make it an undo step, or move it out of
the document entirely into app-only state (which is what `PreviewAlphaPopup`'s per-row preview alpha
did — see `LAYERS_PANEL.md` "Layers panel per-row preview alpha").

This is why layer/shape **visibility and lock are undo steps**, despite older comments in the code
claiming they were "live view tweaks". Photoshop and Figma both treat layer visibility as an undo
step for the same reason; here, visibility is additionally *exported* (a hidden shape is missing from
the baked atlas), so it is unambiguously a real edit.

### Three contracts

| Contract | Use for | Effect |
|---|---|---|
| `begin_change()` + `end_change()` | anything that moves a vertex, retypes an edge, or repaints a face | pushes; `end_change` re-derives Shape Instances → layer Instances, emits `doc.changed`, and fires `model_changed` (→ `_after_model_change` → a **synchronous** `LayersService.refresh()`) |
| `record_change()` | a metadata-only mutation the caller finalizes itself | pushes only |
| neither | rejected edits, no-op re-applies, non-current documents, app-only view aids | nothing |

`record_change()` exists because the Layers panel's metadata handlers cannot use the pair. Two
independent reasons: several of them fire **mid-press** on a row's eye icon, where `end_change()`'s
synchronous `LayersService.refresh()` frees the row under the press (exactly what `LayersService.refresh_deferred`
exists to avoid); and the resync trio would be pure waste, since none of those fields feed derived
geometry. It is a named method rather than an unpaired `begin_change()` so that "did this handler
forget to finalize?" stays answerable by grep.

### Two supporting idioms

**A no-op costs no undo step.** Every handler compares against the current value first and returns
without pushing when nothing would change. Watch out for `LayerStore.is_visible`/`is_locked`, which
**cascade into the parent** — a no-op guard must read the layer's own `visible`/`locked` field.

**Snapshot up front, push only if it moved.** For ops that report success rather than being
pre-checkable (`ComponentOps.set_component_master`, `ShapeComponentOps.set_shape_component_master`,
`_on_pattern_recipe_deleted`'s `touched` flag, `CanvasMenusController._on_layer_arrange_menu_action`), take
`_ctx.make_entry()` before the call and `_history.push(snapshot)` only afterwards, on success.

**Live previews collapse into one step via the rewind idiom.** `RecolorSession.commit` is the
reference implementation: the preview already mutated the model, so wind the value back to what the
session opened with, *then* push (so the snapshot is genuinely the pre-drag state), then apply the
final value once. `GradientEditSession.commit`, `LayerRowsController.on_opacity_committed` and
`ReferenceController._on_opacity_committed` all follow it. A bare `HSlider` has no commit moment of its own, so
`ReferencePanel` grew a `drag_started`/`drag_ended` pair and emits `opacity_committed` alongside its
live `opacity_changed` (a click or keyboard jump with no drag in flight commits immediately).

---

## What pushes, and what deliberately does not

**Pushes** — every geometry/paint/topology op (all of `EditTool`, `PaintApply`, `AddShapeTool`,
`LineTool`, `DuplicateScaleTool`, `GradientHandleTool`, `ReferenceTool`, the curve ops, clipboard
paste, delete, nudge, mirror/flip, grid scale, z-order); every layer op (add, add sub-layer, delete,
reorder, duplicate, merge down, group, move selection to layer);
Components and Instances (make/add/swap/unlock/detach/cascade-delete); and — new — every Layers-panel
metadata edit: layer visibility, lock, rename, opacity, color tag, side tags (h/v/r),
`force_children_names`, `component_master`; shape visibility, rename, `tint_target`, side tags,
`use_parent_name`, `component_master`; the document's `tile_period`, `px_per_cell`, `curved_faces`
and render category; reference-image opacity; and the mass texture unlink behind
`_on_pattern_recipe_deleted`.

**Deliberately pushes nothing:**

- `LayerRowsController.on_preview_alpha_changed` — the per-row preview alpha never touches the document at all.
- Every rejected edit: `ShapeNaming.parent_name_conflict` / `layer_force_children_names_conflicts`
  refusals, an empty rename string, a Shape Component/Instance refused a cross-layer move. A refusal
  mutates nothing, so a push would leave a dead step that swallows a later Ctrl+Z.
- Every no-op re-apply of a value that is already set.
- `AssetLibraryController.apply_render_category`'s **non-current-document** branch. It edits a different `AssetDocument`
  through `_store.materialize`; pushing that JSON onto the open document's stack would make the next
  Ctrl+Z stamp another asset over what is on screen.
- `AssetLibraryController.on_rename` / `on_delete` / `on_duplicate` / `on_bin_restore` / `on_bin_purge` —
  asset-store operations, not document edits (a delete is recovered through the Recycle Bin,
  `RECYCLE_BIN.md`).
- The `Settings` half of `SettingsController.on_px_per_cell_changed` / `on_curved_faces_changed`: those write the
  app-wide default for *future* new documents. Undo restores this document's field and leaves the
  default where the user put it.
- Preview handlers (`LayerRowsController.on_opacity_previewed`, `_on_popup_color_preview`, `RecolorSession
  .preview`, `GradientEditSession.preview`) and every cancel path.

---

## Per-asset history within a session (2026-10-18)

`_adopt_document` no longer wipes the history: the outgoing asset's `History`, selection, Edit mode and camera are
stashed in `AssetSessions` (`_stash_session`, last 5 assets) and handed back when it is reopened (`_restore_session`, after
`_refresh_for_document` framed the default view), so A -> B -> A keeps A's undo. Only while the asset still has the content
it left with (`AssetStore.content_hash`): a rename, Replace, bin restore or a re-conversion drops the stale state instead of
undoing into other art. A new `History.new()` is made for the incoming asset (never `clear()` -- the stashed one is the
outgoing asset's). Nothing is persisted.

## `_undo` / `_redo` invariants

1. **Cancel live sessions before capturing `current`.** `_cancel_live_sessions()` runs first.
   Without it, `RecolorSession`'s deferred commit — fired later off the selection change the restore
   itself causes, via `PaintController.resync_flat_recolor` — would rewind, `begin_change()`, and re-apply pre-undo
   colors *on top of* the just-restored document, both pushing a bogus entry and stamping old fills
   onto restored geometry. `cancel()` is a safe no-op on a session that never previewed. The opacity
   and color-tag popups are disarmed by clearing their target id **before** hiding, because
   `LayerOpacityPopup` emits `opacity_committed` on any PENDING hide and both commit handlers
   early-return on a `-1` id.
2. **`_doc.name` is pinned across the restore.** It is the asset store's business, not the undo
   stack's — only `AssetLibraryController.on_rename`/`_new_document` set it and neither is an undo step. Letting a
   snapshot carry an old name back would leave the live doc renamed while `_current_key` stayed put,
   and the next autosave would write the stale name under the new key.
3. **UI state is applied before `end_change()`**, so `_after_model_change`'s own `LayersService.refresh()`
   already sees the restored selection, and its "active layer vanished" fallback still guards a
   restored-but-now-dead `_active_layer`.
4. **Finish through `_ctx.end_change()`**, not a bare `emit_changed()`/`_after_model_change()` pair.
   That is what re-derives Shape Instance / layer Instance geometry after a restore.
5. **Dead ids are filtered on apply.** Redoing a delete (or undoing an add) leaves captured ids
   pointing at nothing; `_apply_ui_state` drops anything the restored document no longer has before
   writing it into `_selection` or the edit focus. This also cleans up stale focus ids, which used to
   survive a restore untouched.

---

## Nudge coalescing

A run of quick repeated arrow-key taps collapses into one entry, so walking a shape 20 cells across
doesn't eat 20 of History's 100 slots. `_unhandled_key_input` drops auto-repeat echoes, so a "run" is
consecutive taps rather than a held key — hence an idle window (`NUDGE_COALESCE_MSEC`) rather than a
key-release edge. The run also breaks the moment `_history.version()` moves (another edit, an undo, a
redo) or the selection changes, so one coalesced step never spans two gestures.

---

## Known gaps

- **A Ctrl+Z during a held `GradientHandleTool` drag is not cancelled.** There is no
  gesture-only cancel on `ToolController` (`cancel_active()` ends the whole tool), and the keyboard still routes while the canvas holds
  the mouse. Exotic enough to leave alone.
- **Nothing automatically catches a *new* handler that forgets to push.** The regression tests in
  `tests/unit/editor_shell_test.gd` cover every handler that exists today, but a future one is on the
  author. A debug-only audit was considered — hash `_doc.to_json()` in `_mark_dirty()` and warn when
  it changed while `_history.version()` did not — and deliberately not built.
- **The reference PNG is re-decoded on every restore.** `AssetDocument.from_json` builds a fresh
  `ReferenceImage`, and `ReferenceImage.from_json` unconditionally base64-decodes and rebuilds an
  `ImageTexture`. Safe to optimize (nothing caches `doc.reference` — every read is fresh into a
  local), just not done. Storage is *not* a concern: Godot Strings are copy-on-write, so 100 entries
  share one `png_b64` payload rather than copying it.
- **`TextureWorkspace` has no history at all.** It edits the game-wide texture library, which lives
  outside `AssetDocument` and has its own `Autosaver`. Out of scope for document undo.

---

## Tests

- `tests/unit/history_test.gd` — stack semantics, `LIMIT`/`pop_front`, entry opacity, `version()`.
- `tests/unit/tool_context_test.gd` — the three contracts, the `ui_state_provider` hook, push-time
  capture.
- `tests/unit/editor_shell_test.gd` — one case per handler plus the headline regressions: the
  reported bug (a visibility toggle undone by itself), the redo fork, the recolor-session hazard, the
  opacity popup during undo, selection/focus/active-layer restoration, dead
  id filtering, and nudge coalescing.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Every persisted document mutation is an undo step.** Undo is whole-document JSON snapshots
(`features/history.gd`, entries built by `ToolContext.make_entry`), so "this edit isn't its own undo
step" is not achievable: a handler that mutates a persisted field without pushing gets silently
reverted by the next Ctrl+Z (which restores a snapshot predating it) *and* by the next Ctrl+Y (only
`History.push` clears the redo stack). The field can't be excluded from the snapshot either — it's
the same `to_json()` used for file IO. So a persisted field either becomes an undo step or moves out
of the document into app-only state (what per-row preview alpha did). Three contracts:
`begin_change()`+`end_change()` for anything touching geometry/paint; **`record_change()`** for a
metadata-only edit the caller finalizes itself — the Layers panel's name/side-tag/color-tag/
visibility/lock/`tint_target`/`use_parent_name`/`component_master` handlers, which can't use the pair
because several fire mid-press on a row's eye icon where `end_change()`'s synchronous
`LayersService.refresh()` frees the row (and the resync trio would be pure waste); and **neither** for
rejected edits (`parent_name_conflict` etc. — a refusal mutates nothing, so a push would leave a dead
step), no-op re-applies, `AssetLibraryController.apply_render_category`'s non-current-document branch, the asset-store
`AssetLibraryController` store ops, the `Settings` half of the px-per-cell/curved-faces handlers, and app-only view aids.
Live previews collapse into one step via the rewind idiom (`RecolorSession.commit` is the reference:
wind back, push, apply once) — used by the gradient session and both opacity popups; `ReferencePanel`
grew a `drag_started`/`drag_ended` pair for it, since a bare `HSlider` has no commit moment.
`_undo`/`_redo` cancel live sessions before capturing `current`, pin `_doc.name` across the restore,
restore selection/edit focus/active layer/panel highlight from the entry's `"ui"` half (filtering ids
the restored doc no longer has), and finish through `end_change()` so Instances re-derive.
Full detail, including nudge coalescing and known gaps, in `.claude/docs/UNDO.md`.
