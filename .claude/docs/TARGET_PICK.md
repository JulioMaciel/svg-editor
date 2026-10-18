# Target pick — the main shape of an op is picked on the canvas, never implied

Grow, Hull, Bridge and Subtract act on a multi-selection around ONE main shape.
That shape used to be implied (Grow: the first selected; Hull: the last in id order or the backmost;
Bridge: the backmost; Subtract: the front-most), so nothing on screen named it and a refusal reached the
user nowhere. Now the toolbar button opens a compact page of the bottom dock; its **Pick** button arms the canvas; one
click on a shape makes it the **target** (outlined green); **Apply** commits around it.

## The flow

1. Select the OTHER shapes (Face or Shape mode), press the op's toolbar button (or its shortcut).
2. The panel opens with the target EMPTY (user decision, 2026-10-03: no pre-fill from the selection).
3. Press **Pick**. The cursor is a crosshair and the shape under it is hovered. Click a shape: it is the
   target, the pick ends (one-shot), the panel names it and reports what Apply would do.
4. **Apply** re-plans, closes the panel and commits as ONE undo step, selecting the result.

**The target is a SHAPE, never one outline of a compound** (user report, 2026-10-10): a click lands on one
part, so `editor_shell._on_canvas_face_picked` stores `CompoundOps.compound_primary`, the panel names that and
`TargetOpController.refresh_preview` outlines every part in green (Subtract resolves its cutter the same way, in
its own planner). Grow takes the whole compound (`TOPOLOGY_OPS.md` "Grow").

**Selection = the other shapes. The target always takes part and need not be selected.** The panel shows both
(`Grows: Body`, `Over: 3 shape(s)`). What the target IS depends on the op:

| Op | The target is | Panel rows |
|---|---|---|
| Grow | the keeper: keeps id, name, tags, paint, layer, slot, and covers the selected shapes linked to it | `Grows` / `Over` |
| Hull | the shape whose paint (fill, gradient, outline) the hull takes; delete mode puts the hull in its place, keep mode behind the backmost shape; it is wrapped too | `Paint from` / `Wraps` |
| Bridge | which of the two shapes keeps its identity (id, name, tags, paint, slot); it must be one of the two the corners sit on. The "selection" is the 4 picked corners (Vertex mode) | `Keeps` / `Joins` |
| Subtract (plain) | the cutter: its whole shape (every outline of a compound, selected or not) is cut out of the selected shapes. It need not be in front, and then the op is no longer render-invariant. Subtract Z has no single cutter and never arms | `Cutter` / `Cuts` |

Bridge's planner answers BEFORE a target is picked (`ShapeBridge.plan(..., -1)` is `provisional`: its geometry
is symmetric in the two shapes), so a real refusal shows at once and only a legal bridge asks for the pick.

## Pieces

| Piece | Where | Job |
|---|---|---|
| `TargetPick` | `features/target_pick.gd` | Pure session state: the target face id, whether the canvas is armed, `others(selected)`. `sync(doc)` drops a target whose face is gone. App-only, never an undo step. |
| `TargetOps` | `features/target_ops.gd` | Pure. `spec(op)` is the panel's text, `plan(op, doc, faces, verts, target, option)` wraps the op's own planner (`ShapeGrow.plan`, `HullOps.hull_refusal`, `ShapeBridge.plan`; Bridge reads `verts`) and drives the panel's report AND the commit, `apply(doc, plan)` runs it. A missing target or missing others is **guidance** (`guide: true`, dim), not a refusal. Subtract is NOT a `TargetOps` op: it keeps its own panel (the min-area slider, the ghost preview) and planner (`ShapeSubtract.plan(doc, cutter, ...)`), and shares only the pick, the row, the canvas mode and the highlight. |
| `TargetPickRow` | `ui/target_pick_row.gd` | Caption, the target's name, a toggle `Pick` button ("Click a shape..." while armed). Shared by the panel and `ShapeSubtractPanel`. |
| `TargetPickPanel` | `ui/target_pick_panel.gd` | ONE instance serves every op via `configure(spec)`. Holds no document reference: the controller pushes the name, the others count and the plan in. |
| `TargetOpController` | `main/controllers/target_op_controller.gd` | The page: Grow / Hull / Bridge gates, open / close / Apply, the sticky delete modes. The pick ROUTING (`_on_target_pick_changed`, `_on_canvas_face_picked`, `_on_canvas_face_pick_cancelled`) stays in the shell because Subtract shares the session. |
| Face pick mode | `CanvasView.set_face_pick_mode` | Takes a left press as a pick. |
| Target highlight | `CanvasHighlights.set_target_faces` | Green outline + tint (`ThemeProvider.COLOR_TARGET`), drawn in `_draw_face_overlays`; compound seams skipped. |

The page is a member of the mutually-exclusive op-page group (`_close_op_pages`);
the Subtract panel is another member, with a `TargetPickRow` of its own for the cutter.

## Face pick mode is canvas-level, never a Tool

While armed, `CanvasInput.button` / `CanvasInput.motion` consume the gesture BEFORE anything is emitted: a
left press on a shape emits `face_picked(fid)` INSTEAD of `pointer_pressed`; a miss emits nothing and stays
armed; a right press emits `face_pick_cancelled` (not `secondary_pressed`, which opens the arrange menu);
motion hovers the shape under the cursor instead of emitting `pointer_hovered`. Pan (middle drag) and wheel
zoom keep working. The press owes its release (`CanvasInput.pick_swallow_release`), and the second press of a fast
double-click lands after the mode ended (`CanvasInput.pick_latch_until_msec`): both are swallowed too.

Why not a Tool: `ToolController._on_pressed` clears the selection on ANY empty-canvas click and `EditTool`
would select, drag or bucket-fill, which would wipe "selection = the other shapes". A Tool would also
deactivate the EDIT tool and mode that the Face/Shape-mode gate needs. The pick uses `Picker.topmost_face`, so
a hidden shape or one on a hidden or locked layer cannot be a target.

## Esc, disarming, closing

- **Esc**: an armed pick disarms first (whichever panel armed it); the next Esc closes the panel
  (`_on_escape`). A right-click while armed is the pick's own cancel.
- **Disarms** on any tool or mode change (`_refresh_tool_ui`); the panel stays open and its report says
  "Switch to Face or Shape mode". Op pages are never closed by a mode change.
- **Closes** on Cancel, X, a sibling op page opening, a document switch or kind switch, and Apply.
- **Undo, redo and deletes** drop a target whose face is gone, synchronously in `_after_model_change`
  (`TargetPick.sync`): undo restores the id counter, so a stale id could alias a shape minted later. The
  re-plan itself is deferred and coalesced (`TargetOpController.queue_replan`), like Subtract's.
- **Apply** re-plans itself (never trusts the cached plan), checks the refusal BEFORE `begin_change` and
  keeps the panel open on a refusal, then closes and disarms BEFORE the mutation (`end_change` fires
  `_after_model_change` synchronously), one undo step.

## Gates are coarse, the panel carries the reason

The toolbar button is enabled by its mode and a shape selected (`TargetOpController.gate`; Bridge: Vertex mode and the
cheap structural `ShapeBridge.pair`): the real legality needs a target, which exists only once the panel is
open. The finer reason shows in the panel (dim for a missing step,
red for a real refusal, with `f<id>` swapped for the shape's own name where it has one), which also fixes the
old problem that a refusal was never shown anywhere.

## Sticky delete modes

Grow's "also delete the others" (`UI_GROW_DELETES`, `TargetOpController.set_grow_delete`) and Hull's "delete the originals"
(`UI_HULL_DELETES`, `TargetOpController.set_hull_delete`) are each ONE state with two controls: the toolbar button's
right-click and the panel's checkbox. The button's glyph variant still shows the mode.

## Logging

`[<op>] open sel=N`, `target fN`, `close` (toggle-off), `cancel` (X, Cancel, Esc), `refused: <why>`, the
apply line, `mode=keep|delete` (`<op>` = `grow` / `hull` / `bridge`; Bridge has no mode). Subtract logs `[subtract] target fN` for its cutter. See SESSION_LOG.md "Toolbar coverage".

## Adopting it for another op

Add a `TargetOps.Op` value with its `spec`, a branch in `plan` / `apply` over the op's own planner, a toolbar
toggle button (`set_target_op_pressed`), and the controller's per-op cases (`TargetOpController.mode_active`,
`TargetOpController.gate`, `TargetOps.tag`, the apply log line). The panel, the pick, the highlight and the Esc rules come
for free. An op with a panel of its own (Subtract) instead embeds a `TargetPickRow`, forwards its
`pick_toggled`, and reads `_target_pick` in its re-plan (see `_on_target_pick_changed`).

## Standing decision

**The main shape of an op is picked on the canvas, never implied by selection order or paint order** (user
rule, 2026-10-03). The target is chosen with one click in face pick mode (never a Tool), outlined green, and
the selection supplies the other shapes. `SelectionModel.face_anchor` stays, but only seeds the Layers panel's
edit focus now.
