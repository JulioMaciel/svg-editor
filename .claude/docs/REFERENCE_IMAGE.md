# Reference image — scale row, Move, Crop, Origin

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — **read on demand**). The whole-document scale this doc used to
share a name with lives in `FIT_CANVAS.md`.

## Scale row, Move, Crop and Origin

`ui/reference_panel.gd`'s scale row (`_scale_up_big`/`_scale_up`/`_scale_down`/`_scale_down_big`,
icon-only buttons — no "Grow"/"Shrink" text since 2026-07-30's icon pass, glyphs drawn by the
panel's own inner `_Icon` class, same "draw-only child Control" idiom as `ToolButton._Glyph` but
trimmed to just the glyph) do **not** touch document grid coordinates **unless** the row's trailing
toggle button (`_link_drawing`, chain-link glyph) is pressed. Un-toggled (the default), a click only
grows/shrinks `ReferenceImage.rect` (a fractional-cell placement rect) by `ReferenceController.SCALE_STEP` (×1.1 / ÷1.1, `main/controllers/reference_controller.gd`) around its own center, floored at `ReferenceTool.MIN_SIZE` (0.5 cells) on shrink —
the ++/-- buttons raise the step to its 10th power (`pow(SCALE_STEP, 10.0)`, ≈×2.59) for a
bigger jump instead of a fixed different constant. `_link_drawing` itself has **no handler of its
own** — it's a pure state flag the other four buttons read (`_link_drawing.button_pressed`) at click
time and pass along as `scale_requested`'s third argument, `scale_drawing`. When true,
`ReferenceController._on_scale` also calls `ScaleOps.scale_document_around(_doc, center, factor)` —
same `center`/`factor` as the reference rect's own scale, so the drawing stays aligned under the
guide — as part of the same undo step. Unlike `scale_target`'s 0.1 decimal-grid rounding, `scale_document_around` always rounds each scaled
vertex to the nearest WHOLE cell; a 1.1×/2.59× factor is essentially never exact, so this stays
deliberately lossy, unlike the reference rect's own free float resize. Handled by
`ReferenceController._on_scale`, undo-tracked like the panel's `Clear` button (`ctx.begin_change()`/
`end_change()`) — unlike the panel's opacity control, which is an untracked live view tweak. The
scale row, the opacity+Clear row, and the Origin/Move/Crop row are three separate `HBoxContainer`s
(`size_flags_horizontal = SIZE_EXPAND_FILL` on each button, so they split their row evenly) —
reshuffled 2026-07-30 from an earlier layout where Clear had its own full-width row with Origin and
the scale row carried a "Scale" text label. The panel also dropped its separate "Show reference"
toggle the same day as the original regroup — opacity dragged to 0 already hides the image, so a
dedicated visibility control was purely redundant; `ReferenceImage.visible` and `CanvasView`'s
`not ref.visible` draw-time check are both untouched (an old file that saved `visible: false` still
loads hidden), only the one UI path that could ever set it false is gone.

`Origin` (a plain momentary button, sharing its row with `Move`/`Crop`) snaps `rect.position` back to
`(0, 0)` without touching `rect.size`, handled by `ReferenceController._on_move_to_origin` (undo-
tracked, no-op if already there or empty). Added because Crop never re-centers the placement —
confirm() moves `rect` to exactly the dragged selection's own position (see Mechanism below), which
after a corner-crop can land anywhere. `Clear` itself moved onto the opacity row as a small icon
button (✕, tinted `Color("e57373")` — the same danger-red idiom `ui/color_edit_popup.gd`'s delete
button already used) rather than sitting next to `Origin`.

**Move and Crop are both toggles that hand off to on-canvas mouse gestures instead of doing
anything themselves** — unlike Grow/Shrink, which are plain button+math. Move started life as a
4-button nudge pad (`_move_up`/`_move_down`/`_move_left`/`_move_right`, one grid-cell per click) but
was replaced (2026-07-30) by a single `Move` toggle: pressing it on calls `editor_shell
._on_move_toggled(true)`, which just activates the Reference tool — the same tool that's always
supported press-and-drag-the-body-to-move / drag-a-corner-to-rescale, so the button adds no new
mechanic, only a discoverable on-ramp into the existing one from the panel. Pressing it off
(re-click, or Esc/tool-switch via the sync helper below) leaves the tool entirely
(`_tools.deactivate_all()`) since a drag already commits live — there's no pending state to apply,
unlike Crop.

**Crop** is a genuine interactive gesture with actual pending state. The panel's `Crop` button is a
toggle (`toggle_mode = true`,
`crop_toggled(on: bool)` signal): pressing it on calls `editor_shell._on_crop_toggled(true)`,
which activates the Reference tool (if not already) and calls `ReferenceTool.start_crop()` — this
seeds a `_crop_rect` selection (initially the whole current placement) and shows it via
`CanvasPreviews.set_crop`/`CanvasPreviews.clear_crop` (dims the image, redraws just the selected
sub-region at full opacity via `draw_texture_rect_region`, outlines it). While cropping,
`ReferenceTool.on_pressed`/`on_dragged`/`on_released` branch to drag `_crop_rect` instead of the
live placement — reusing the exact same static `_pick_grab`/`_resized_rect` corner/body-grab
helpers already used for normal move/resize — clamped to never extend past the current placement
rect (`_clamp_crop_rect`, since a crop can only keep a sub-region of what's already shown).

Three things all converge on applying the pending selection, and all three end with the button
un-pressed: pressing the toggle button off again (`_on_crop_toggled(false)` calls
`ReferenceTool.confirm()` directly), pressing Enter (routed through the same `ToolController
.confirm_active()`/`GESTURE_CONFIRM` path as `LineTool`'s chain-commit), or — as of the toggle-
button redesign — nothing else, since Esc is the only path that *discards* instead. `confirm()`
maps the selection to pixel space (`ReferenceImage.crop_px_rect`, clamped to the image bounds and
floored at 1×1), trims the pixels (`ReferenceImage.crop_to` — rebuilds `png_b64`/`texture` from
`Image.get_region`), and moves `rect` to match the selection, all as one undo step; it's a safe
no-op when nothing is actually being cropped. `cancel()` (Esc) discards the selection and falls
back to normal move/resize — no image data is ever touched. `deactivate()` also exits crop mode
(discarding, same as Esc), so switching tools mid-crop can't leave a stale overlay.

Keeping both buttons' pressed state in sync with the tool (which can change via Enter, Esc, a tool
switch, or the *other* toggle — none of which either button itself initiates) is one shared helper,
``ReferenceController.sync_toggles()``, rather than each caller guessing what state to force:
```
func sync_toggles() -> void:
    var ref_tool := tools.reference_tool()
    var ref_active := tools.active_id() == ToolController.Id.REFERENCE
    panel.set_move_active(ref_active and not ref_tool.is_cropping())
    panel.set_crop_active(ref_tool.is_cropping())
```
Both `ReferencePanel.set_move_active`/`set_crop_active` 
recompute from ground truth every time, so callers can freely mix `ShellToolRouter.on_toolbar` (which fires this
indirectly via `_refresh_tool_ui`/`ToolController.changed`) with an explicit follow-up call, in any
order, and always land correct. Called from `_refresh_tool_ui()` (covers any tool switch), the
`GESTURE_CONFIRM` dispatch entry, `_on_escape()`'s cancel branch, and the tail of both
`_on_move_toggled`/`_on_crop_toggled`. One deliberate subtlety: Move reads as "the tool is
active and not specifically cropping," which stays **true** after an Esc/Enter that ends a crop
without leaving the tool — intentional, since dragging really does go back to plain move/resize at
that point, and the button should say so.

## File map

- `features/topology_ops.gd` — `scale_document_around` (the Reference panel's arbitrary-factor, round-to-WHOLE-cell scale).
- `ui/reference_panel.gd` — icon-only `_scale_up_big`/`_scale_up`/`_scale_down`/`_scale_down_big` +
  `_link_drawing` toggle (own `_Icon` inner class for the glyphs), `Move`/`Crop` toggle buttons,
  `Origin` button, `_clear` (danger-red icon button), `scale_requested(up, big, scale_drawing)`/
  `move_toggled`/`crop_toggled`/`move_to_origin_requested`/`clear_requested` signals,
  `set_move_active`/`set_crop_active` (the Reference-image half, see above).
- `main/controllers/reference_controller.gd` — `_on_scale`/`_on_move_toggled`/`_on_crop_toggled`/
  `_on_move_to_origin`, `sync_toggles()` (called from `_refresh_tool_ui`/`GESTURE_CONFIRM`/`_on_escape` and the tail of both
  toggle handlers), `SCALE_STEP`.
- `documents/reference_image.gd` — `crop_px_rect`, `crop_to`.
- `features/reference_tool.gd` — crop sub-state (`start_crop`/`is_cropping`/`_crop_rect`/
  `_clamp_crop_rect`), branches in `on_pressed`/`on_dragged`/`on_released`/`confirm`/`cancel`/
  `deactivate`.
- `features/tool_controller.gd` — `reference_tool()` getter.
- `ui/canvas_view.gd` — `CanvasPreviews.set_crop`/`CanvasPreviews.clear_crop`/`CanvasPreviews.has_crop`,
  `CanvasBackdropPainter.paint_crop_preview`.
