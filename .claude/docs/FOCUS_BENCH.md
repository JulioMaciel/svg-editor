# Focus Bench

A workspace for cleaning a grid asset one similarity cluster at a time (user request, 2026-10-13). Toolbar button
"Focus Bench" (after Select by Color) → a `FocusBench` Control COVERS `_canvas_panel` (the Trace pattern: never a dock
page, `_close_op_pages` never closes it, it owns the keyboard) until Finish. The left ToolBar is hidden while it is open;
Layers / Paint / Assets stay usable. Grid assets only (`FocusBenchController.refusal`).

## Layout
- Header: step label, Colour↔Area weight slider (default 70/30), Dim slider (default 50%), "Show all" (a temporary full-alpha view).
- Body: **Before** (the live document, face-pick mode) | **After** (a scratch clone) — two `CanvasView`s, synced by world centre + zoom
  (`view_center_cell` / `set_view_center`, `_syncing` guard), `keep_view_on_resize` so a pane resize keeps the framing.
- Tabs: Select · Simplify · Hull · Grow · Bridge · Subtract · Outline (`FocusTab` extends `ContextPage`). A tab never needs a scrollbar: its body is `BODY_H` at least and grows to its tallest zone (`FocusTab.content_height`, re-fit on every zone minimum-size change); the canvases take what is left.
- Footer: Previous / Next / Finish, fixed on every tab.
- Shapes outside the focus are dimmed on both canvases (`CanvasView.set_focus_dim`); After keeps clone-only minted faces fully visible.

## Steps (`FocusOrder`, pure)
- One row per visible shape (a compound = its primary; Layer Outline primaries skipped): area, colour (gradient mean), bbox.
- `distance` = `w · ColorMetric.distance / 2 + (1 − w) · |log area ratio|`; `clusters` = greedy leader clustering (largest first,
  deterministic), chained by nearest leader. Scope = the whole asset; the first step holds the live selection.
- **Small shape** = area < `pct` × median area of the focus set (never with fewer than 2 shapes). Marked red (`set_warn_faces`).

## Preview vs commit (`FocusOps`, pure)
`FocusOps.plan(tab, doc, req, cache)` + `apply(doc, plan)` is the ONE pair: the preview runs it on the clone, Accept runs it on
the live document (`FocusBenchController.accept`: re-plan → refuse BEFORE `begin_change` → `begin_change` / apply / `end_change`
= one undo step → `[focus]` line). Tiers (`FocusOps.Kind`): APPLY (apply on the clone), GHOST (Simplify: an in-place ghost on
After), FIELDS (Outline fields written on the clone). Each tab wraps its tool's own planner (`TargetOps`, `ShapeSimplify.plan_tol`,
`ShapeSubtract`, `OutlineExpand`, `LayerEditOps.move_shape_to_layer` / `delete_shape`); a missing pick is GUIDANCE (`guide`), not a
refusal. Component masters / instances are refused for Move / Remove. Hull / Grow / Subtract receive every MEMBER face of the operand shapes (never the picked shape's own); an Outline that writes nothing new is a refusal (no empty undo step); Subtract's cutter never joins the step.

## Session (`FocusSession`)
Clusters keep their ORIGINAL membership; `sync` drops vanished ids and brings back ids an undo restored. Per-tab operands are
a subset of the focus (default = all). The clone is snapshotted once per live change (`reclone`) and restored (`fresh_clone`)
only after a preview dirtied it. The live `doc.changed` (an Accept, an undo, a Layers-panel edit) drives `_resync` through a
trailing 0.15 s debounce (`RESYNC_DELAY_SEC`: a Paint drag changes the document every frame, a resync re-snapshots the clone); the live selection mirrors the focus set so the Paint column acts on it.

## Clicks (Before canvas)
Plain click toggles the shape in the active tab's operands; Ctrl+click adds / removes a shape in the focus; on Select,
Shift+click toggles its red mark; while Ctrl is held the cursor is a green "+" over a shape outside the step and a red "-" over one inside it (`FocusCursor`; none with a Pick armed or on Bridge); leaving Before clears its hover highlight; with a Pick armed (Hull / Grow / Bridge / Subtract) the next click sets the green target / cutter
and disarms. Bridge picks 4 vertices (`Picker.MODE_VERTEX`). Esc disarms a pick, then finishes. PageUp / PageDown step, 1–7 pick tabs;
Ctrl+Z / Ctrl+Y / Ctrl+S pass through to the shell.

## Select tab
Colour chips + "Same colour" add shapes to the focus (tolerance slider); Move to layer (existing, New layer, New sub-layer in X —
`LayerTargets.NEW_SUB_LAYER`); Remove deletes the MARKED small shapes (Mark all / Unmark all).

## Standing decision
- The bench previews on a scratch clone and commits the same `FocusOps.plan` + `apply` on the live document — never a second
  code path for preview. Every Accept / Move / Remove is exactly one undo step; a refusal pushes none.
- It never owns a dock page and is closed by every document switch (`_refresh_for_document`) and by Trace opening.
- Only the live document is ever mutated; the clone is disposable and re-snapshotted on every live change.
- Every action logs one `[focus]` line (`SESSION_LOG.md` "Toolbar coverage").
