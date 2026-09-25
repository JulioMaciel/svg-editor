# Scale — the removed wheel-driven Scale button, and the Reference-image scale that shares its name

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**).

> **2026-09-20: the wheel-driven Scale button was replaced outright by Fit Canvas**
> (`FIT_CANVAS.md`). Its toolbar slot, glyph and `TopologyOps.scale_whole_document` live on; everything
> else described below as "the Scale button" — the wheel/Ctrl+Wheel gestures, `ScaleWeightPopup`, the
> F1/F2 shortcuts, per-selection scaling — is gone. This doc now keeps (1) the design discussion, which
> is still the reasoning behind whole-document scaling and `px_per_cell` compensation, (2) a record of
> what the old feature was and why it went, and (3) the unrelated Reference-image scale buttons.

## What it was (2026-09-12 .. 2026-09-20)

Formerly "Grid resolution scale" (`GRID_SCALE.md`): a fixed `Grid+`/`Grid-` pair that doubled or halved
the whole document's coordinate resolution, then a single armed toggle driven by the mouse wheel that
grew/shrank whatever was selected (shapes, a layer, or the whole asset when nothing was), about its own
bbox centre, snapped to the 0.1 grid, with a right-click 10-100% per-notch weight
(`ScaleWeightPopup`, `SettingsKeys.UI_SCALE_WHEEL_PCT`) and a Ctrl+Wheel always-on shortcut.

**Why it went:** it had no target, no preview and no idea what size an asset SHOULD be. Assets are baked
through `sdf_bake_dims` (longest side in cells x 8, capped at 256 texels), so the real question is "which
power-of-two frame does this fit in, and what does it cost me to get there" — and a wheel notch answers
neither. It also silently mis-scaled: face/Line **stroke widths**, Component **`instance_offset`**
anchors and Border **`border_offsets`** were never scaled, and its weld test refused every whole-document
scale on any asset holding one Split's twin vertices. Fit Canvas fixes all three (`FIT_CANVAS.md`).
**Accepted loss:** there is no longer any way to scale one shape or one layer.

## Discussion history (carried from the original Grid Scale design)

1. **Atlas export evaluation** (the trigger for the original half-cell-vertex line of questioning) —
   is the atlas packed as tight as the SDF/crisp-edges technique allows, and is a 0.5-precision
   vertex worth adding? Confirmed per-asset bake dims already come from `ExportBounds.compute(doc)`
   (content bbox, not a fixed canvas) and `AtlasPacker` already shelf-packs tight — no waste there.
2. **Decimal vertices vs. rescaling the grid** — the original framing of "how would I even place a
   point at half a cell." Decimal (float) vertex storage was flagged as invasive at the time:
   `VertexStore.find_at`'s exact `Vector2i` equality (vertex dedup/reuse), Mirror mode's
   integer-exact doubled-axis math, a format version bump, and touching every consumer of a vertex
   position. Rescaling the whole grid (multiply every coordinate by a factor, keep everything
   integer) was cheaper architecturally but, if applied broadly, inflates every scaled asset's
   SDF-bake texel footprint. **This is now moot** — `VertexStore` has stored plain floats since
   Duplicate & Scale's Free mode shipped, so a genuinely fractional vertex (here, 0.1-decimal) costs
   nothing extra; Scale still uses the "rescale, keep it opt-in per document" shape below for the
   whole-document case specifically, because that's the one case with a pixel-size contract to keep.
3. **Re-evaluation from the shipped shader/atlas pipeline's runtime perspective** — the crisp-edges
   fragment shader does zero per-vertex work; its cost is purely a function of on-screen pixel
   coverage, decoupled from authoring precision. The real runtime lever is SDF-bake texel footprint
   (`bake_longest = clampi(longest_cells * 8, 1, 256)`, `features/game_preview_renderer.gd:252`) —
   quadratic in an asset's content-bbox cell count, capped at 256 texels/side. `ExportBounds.compute`
   (`features/export_bounds.gd:44-47`) always rounds outward to whole cells regardless of whether a
   vertex sits at an integer or fractional position — so growing a SHAPE (not the whole document)
   costs nothing extra in bake footprint beyond the shape's own new size, while growing the WHOLE
   document via `scale_whole_document` still grows its content bbox cell count, same tradeoff the
   original Grid+ always had.

## Why the whole-document case still compensates px_per_cell

(Still true, now driven by Fit Canvas — `FIT_CANVAS.md`. "Wheel weight" below means the old per-notch
factor; Fit's factor comes from its frame search instead.)

`TopologyOps.scale_whole_document(doc, factor)` is `whole_document_target` + `scale_target`, plus
`px_per_cell = maxi(1, roundi(px_per_cell / factor))` and (only when already `> 0`)
`tile_period = maxi(1, roundi(tile_period * factor))` — exactly what `scale_grid_up`/`scale_grid_down`
used to do, generalized from a fixed ×2/÷2 to an arbitrary `factor`. Two reasons this survives as its
own case rather than folding into plain `scale_target`:

- **A per-shape/per-layer scale has no document-wide pixel contract to preserve.** Resizing one
  shape is supposed to make it visibly bigger or smaller in the exported atlas — compensating
  `px_per_cell` for a partial selection would silently cancel out the very resize the user asked for.
- **The whole-document case is the one that inherits Grid+/Grid-'s original promise**: "make my
  editing grid finer/coarser without changing what ships." An arbitrary `factor` (not just 2.0) means
  `px_per_cell`'s floor-divide drift (documented below) is now possible at ANY weight, not just an
  odd `px_per_cell` at the old fixed ×2 step — accepted for the same reason the original tradeoff was
  accepted: `ExportBounds`'s existing `SLACK_CELLS` padding already absorbs sub-pixel concerns
  elsewhere in this pipeline.

## What survives of the mechanism

`TopologyOps.whole_document_target`, `can_scale_target`, `scale_target` and
`scale_whole_document` are all still here — `scale_whole_document` gained a `pivot`, a `checked` flag and
the stroke/anchor/reference "extras", `can_scale_target` a source-position (not vertex-id) weld test with
a coincidence epsilon. Detail in `FIT_CANVAS.md` "The whole-document scale". `scale_target`
also backs Mirror/Flip. (`with_holes`, the grid-Hole fold-in, went with Holes.) `snap_decimal` and `_bbox` are unchanged.

## Tradeoffs that still apply

- **`px_per_cell`/`tile_period` drift.** `scale_whole_document` rounds both to the nearest int via
  `roundi`, so a `factor` that doesn't divide/multiply them evenly loses a fraction of intended scale.
  Not guarded against; `ExportBounds`'s `SLACK_CELLS` padding absorbs sub-pixel concerns elsewhere in
  the pipeline.
- **A Shape Component instance's own geometry can't be scaled independently** — it is re-derived from
  its master every tick. A whole-document scale scales master, instance and the instance's absolute
  anchor together, so the pair stays consistent.

## Related but separate: Reference image scale, move + crop

`ui/reference_panel.gd`'s scale row (`_scale_up_big`/`_scale_up`/`_scale_down`/`_scale_down_big`,
icon-only buttons — no "Grow"/"Shrink" text since 2026-07-30's icon pass, glyphs drawn by the
panel's own inner `_Icon` class, same "draw-only child Control" idiom as `ToolButton._Glyph` but
trimmed to just the glyph) do **not** touch document grid coordinates **unless** the row's trailing
toggle button (`_link_drawing`, chain-link glyph) is pressed. Un-toggled (the default), a click only
grows/shrinks `ReferenceImage.rect` (a fractional-cell placement rect, see `../../CLAUDE.md`
"Reference image = embedded tracing guide") by `REFERENCE_SCALE_STEP` (×1.1 / ÷1.1, `main
/editor_shell.gd`) around its own center, floored at `ReferenceTool.MIN_SIZE` (0.5 cells) on shrink —
the ++/-- buttons raise the step to its 10th power (`pow(REFERENCE_SCALE_STEP, 10.0)`, ≈×2.59) for a
bigger jump instead of a fixed different constant. `_link_drawing` itself has **no handler of its
own** — it's a pure state flag the other four buttons read (`_link_drawing.button_pressed`) at click
time and pass along as `scale_requested`'s third argument, `scale_drawing`. When true,
`editor_shell._on_ref_scale` also calls `TopologyOps.scale_document_around(_doc, center, factor)` —
same `center`/`factor` as the reference rect's own scale, so the drawing stays aligned under the
guide — as part of the same undo step. Document vertices stay integer-grid by convention (see
`../../CLAUDE.md` "Vertices stay integer grid coords, by convention") for THIS op specifically —
unlike `scale_target`'s 0.1 decimal-grid rounding, `scale_document_around` always rounds each scaled
vertex to the nearest WHOLE cell; a 1.1×/2.59× factor is essentially never exact, so this stays
deliberately lossy, unlike the reference rect's own free float resize. Handled by
`editor_shell._on_ref_scale`, undo-tracked like the panel's `Clear` button (`ctx.begin_change()`/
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
`(0, 0)` without touching `rect.size`, handled by `editor_shell._on_ref_move_to_origin` (undo-
tracked, no-op if already there or empty). Added because Crop never re-centers the placement —
confirm() moves `rect` to exactly the dragged selection's own position (see Mechanism below), which
after a corner-crop can land anywhere. `Clear` itself moved onto the opacity row as a small icon
button (✕, tinted `Color("e57373")` — the same danger-red idiom `ui/color_edit_popup.gd`'s delete
button already used) rather than sitting next to `Origin`.

**Move and Crop are both toggles that hand off to on-canvas mouse gestures instead of doing
anything themselves** — unlike Grow/Shrink, which are plain button+math. Move started life as a
4-button nudge pad (`_move_up`/`_move_down`/`_move_left`/`_move_right`, one grid-cell per click) but
was replaced (2026-07-30) by a single `Move` toggle: pressing it on calls `editor_shell
._on_ref_move_toggled(true)`, which just activates the Reference tool — the same tool that's always
supported press-and-drag-the-body-to-move / drag-a-corner-to-rescale, so the button adds no new
mechanic, only a discoverable on-ramp into the existing one from the panel. Pressing it off
(re-click, or Esc/tool-switch via the sync helper below) leaves the tool entirely
(`_tools.deactivate_all()`) since a drag already commits live — there's no pending state to apply,
unlike Crop.

**Crop** is a genuine interactive gesture with actual pending state. The panel's `Crop` button is a
toggle (`toggle_mode = true`,
`crop_toggled(on: bool)` signal): pressing it on calls `editor_shell._on_ref_crop_toggled(true)`,
which activates the Reference tool (if not already) and calls `ReferenceTool.start_crop()` — this
seeds a `_crop_rect` selection (initially the whole current placement) and shows it via
`CanvasView.set_crop_preview`/`clear_crop_preview` (dims the image, redraws just the selected
sub-region at full opacity via `draw_texture_rect_region`, outlines it). While cropping,
`ReferenceTool.on_pressed`/`on_dragged`/`on_released` branch to drag `_crop_rect` instead of the
live placement — reusing the exact same static `_pick_grab`/`_resized_rect` corner/body-grab
helpers already used for normal move/resize — clamped to never extend past the current placement
rect (`_clamp_crop_rect`, since a crop can only keep a sub-region of what's already shown).

Three things all converge on applying the pending selection, and all three end with the button
un-pressed: pressing the toggle button off again (`_on_ref_crop_toggled(false)` calls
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
`editor_shell._sync_reference_toggles()`, rather than each caller guessing what state to force:
```
func _sync_reference_toggles() -> void:
    var ref_tool := _tools.reference_tool()
    var ref_active := _tools.active_id() == ToolController.Id.REFERENCE
    _reference.set_move_active(ref_active and not ref_tool.is_cropping())
    _reference.set_crop_active(ref_tool.is_cropping())
```
Both `ReferencePanel.set_move_active`/`set_crop_active` (mirror `ToolBar.set_scale_active`'s idiom)
recompute from ground truth every time, so callers can freely mix `_on_toolbar` (which fires this
indirectly via `_refresh_tool_ui`/`ToolController.changed`) with an explicit follow-up call, in any
order, and always land correct. Called from `_refresh_tool_ui()` (covers any tool switch), the
`GESTURE_CONFIRM` dispatch entry, `_on_escape()`'s cancel branch, and the tail of both
`_on_ref_move_toggled`/`_on_ref_crop_toggled`. One deliberate subtlety: Move reads as "the tool is
active and not specifically cropping," which stays **true** after an Esc/Enter that ends a crop
without leaving the tool — intentional, since dragging really does go back to plain move/resize at
that point, and the button should say so.

## File map

- `features/topology_ops.gd` — `whole_document_target`, `can_scale_target`,
  `scale_target`, `scale_whole_document`, `snap_decimal`, `_bbox` (see `FIT_CANVAS.md`), and
  `scale_document_around` (the Reference panel's separate arbitrary-factor, round-to-WHOLE-cell scale).
- `ui/tool_button.gd` — `Glyph.RESIZE`, now the toolbar's Fit button's glyph.
- `ui/reference_panel.gd` — icon-only `_scale_up_big`/`_scale_up`/`_scale_down`/`_scale_down_big` +
  `_link_drawing` toggle (own `_Icon` inner class for the glyphs), `Move`/`Crop` toggle buttons,
  `Origin` button, `_clear` (danger-red icon button), `scale_requested(up, big, scale_drawing)`/
  `move_toggled`/`crop_toggled`/`move_to_origin_requested`/`clear_requested` signals,
  `set_move_active`/`set_crop_active` (the Reference-image half, see above).
- `main/editor_shell.gd` — `_on_ref_scale`/`_on_ref_move_toggled`/`_on_ref_crop_toggled`/
  `_on_ref_move_to_origin`, `_sync_reference_toggles()` (called from `_refresh_tool_ui`/
  `GESTURE_CONFIRM`/`_on_escape` and the tail of both toggle handlers), `REFERENCE_SCALE_STEP`.
- `documents/reference_image.gd` — `crop_px_rect`, `crop_to`.
- `features/reference_tool.gd` — crop sub-state (`start_crop`/`is_cropping`/`_crop_rect`/
  `_clamp_crop_rect`), branches in `on_pressed`/`on_dragged`/`on_released`/`confirm`/`cancel`/
  `deactivate`.
- `features/tool_controller.gd` — `reference_tool()` getter.
- `ui/canvas_view.gd` — `set_crop_preview`/`clear_crop_preview`/`has_crop_preview`,
  `_draw_crop_preview`.
