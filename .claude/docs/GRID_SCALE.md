# Grid resolution scale — toolbar Grid+/Grid- buttons + Ctrl+Wheel, and why it's integer
# doubling/halving, not floats

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer). Like
`PREVIEW_CRISP_EDGES.md`, the point of this doc is the discussion history — the design only makes
sense in light of what was considered and rejected first.

Formerly "Half-cell vertex snap" (this doc replaces `HALF_CELL_VERTICES.md`, 2026-07-30) — that
feature was a one-way toggle (double the doc's coordinate space once, never reverse it) bundled with
a separate runtime "allow drags to land on the finer grid" flag. It's now two plain buttons that each
perform one undoable, fully-reversible step: scale the grid up (finer) or down (coarser). The old
sticky per-doc flag and the drag-time coarsening logic are gone — see "What changed" below.

## What it is

A toolbar button pair (`Grid+`/`Grid-`, next to Curve mode, half-width sharing one slot like
`DUP_SCALE`/`DUP_SCALE_FREE`) plus a Ctrl+MouseWheel shortcut (wheel up = scale up, wheel down =
scale down) that doubles or halves the active document's coordinate resolution — useful for refining
a shape whose existing geometry already uses the full grid resolution and needs a point somewhere in
between, or for undoing that once it's no longer needed.

The Reference image panel has its own, unrelated `Grow`/`Shrink` button pair (see "Related but
separate: Reference image scale" below) — same paired-button UI idiom, completely different math (a
simple ×1.1/÷1.1 rect resize, not grid-coordinate doubling).

## Discussion history (carried from the original half-cell design)

1. **Atlas export evaluation** (the trigger for this whole line of questioning) — is the atlas
   packed as tight as the SDF/crisp-edges technique allows, and is a 0.5-precision vertex worth
   adding? Confirmed per-asset bake dims already come from `ExportBounds.compute(doc)` (content
   bbox, not a fixed canvas) and `AtlasPacker` already shelf-packs tight — no waste there. The one
   real waste found was pages always being written at the full `page_size` square regardless of
   occupancy; fixed separately by `AtlasWriter.trim_pages` (see `ATLAS_EXPORT.md`, unrelated to this
   feature except for sharing the same conversation).
2. **Decimal vertices vs. rescaling the grid** — the original framing of "how would I even place a
   point at half a cell." Decimal (float) vertex storage was flagged as invasive: `VertexStore
   .find_at`'s exact `Vector2i` equality (vertex dedup/reuse), Mirror mode's integer-exact
   `_axis2`/`_is_slave`/`clamp_delta_to_master` doubled-axis math, a format version bump, and touching
   every consumer of a vertex position. Rescaling the whole grid (multiply every coordinate by a
   factor, keep everything integer) was cheaper architecturally but, if applied broadly across many
   assets, inflates every scaled asset's SDF-bake texel footprint for a project-wide adoption that
   was never asked for.
3. **Re-evaluation from the shipped shader/atlas pipeline's runtime perspective** — the crisp-edges
   fragment shader does zero per-vertex work; its cost is purely a function of on-screen pixel
   coverage, completely decoupled from authoring precision. The real runtime lever is SDF-bake texel
   footprint (`bake_longest = clampi(longest_cells * 8, 1, 256)`,
   `features/game_preview_renderer.gd:252`) — quadratic in an asset's content-bbox cell count, capped
   at 256 texels/side. Checked `ExportBounds.compute` (`features/export_bounds.gd:44-47`): its bbox
   always rounds outward to whole cells regardless of whether a vertex sits at an integer or
   fractional position — so *true* fractional vertices add precision with **zero** bake-footprint
   cost, while a grid-scale doubling roughly **quadruples** an asset's footprint (up to the cap) for
   the same visual size, since it doubles the content bbox's cell count on both axes. On pure
   runtime-cost grounds, decimal vertices won this round.

## Why we still built it as integer doubling/halving, not float storage

The runtime-focused conclusion favored true decimal vertices — but this feature is implemented as
per-document coordinate scaling anyway (`TopologyOps.scale_grid_up`/`scale_grid_down`), for two
reasons:

- **None of decimal storage's editor-side correctness risk.** `VertexStore`
  (`documents/vertex_store.gd`), `TopologyOps`'s mirror math (`features/topology_ops.gd:520-622`),
  and `Picker` (`features/picker.gd`, already tolerance-based throughout, never relies on exact
  vertex equality) need **zero** type changes. A "finer" position is just an ordinary integer once a
  document's coordinate space has been doubled — the mirror math's `2 * p.x` doubling trick
  (`_axis2`/`_is_slave`) stays exact under this scheme for free, since doubling an already-doubled
  integer is still an integer.
- **The atlas-footprint cost that made grid-scaling look bad in the runtime discussion was about
  *blanket*, project-wide adoption — not a deliberate, per-asset opt-in.** `scale_grid_up`/
  `scale_grid_down` only ever run when the user clicks the button (or Ctrl+Wheels) on the specific
  document that's open, never automatically and never for every asset in the project. A document
  that never uses this feature never pays any part of the cost.

## What changed from the old half-cell-snap design (2026-07-30)

The original design made elevation **one-way**: `elevate_half_cell` ran at most once per document
(guarded by a sticky `AssetDocument.vertex_elevated` flag) and there was no inverse — turning the
toggle back off only changed whether *future* drags were allowed to land on the finer positions
(`EditTool._snap_cell` coarsened them back to even integers otherwise), it never shrank the
coordinate space back down.

User asked for the button to become a genuine up/down pair instead. Since scale-down is now a real,
always-available inverse, the whole one-way-flag/coarsening-toggle apparatus became unnecessary and
was deleted outright rather than left half-alive:

- `AssetDocument.vertex_elevated` — removed (`FORMAT_VERSION` 28; an old file's key is simply never
  read again).
- `ToolContext.vertex_half_snap` and its Settings key — removed. There's no more "allow drags to
  land on the finer grid" toggle: after a scale-up click, ordinary integer positions **are** the new
  finer grid, so there's nothing left to gate.
- `EditTool._snap_cell`/`_round_even` — removed. Dragging always lands exactly on the cursor's cell;
  no drag-time coarsening exists anymore.

## Mechanism

- `TopologyOps.scale_grid_up(doc)` (`features/topology_ops.gd`) — doubles every vertex position,
  every edge's `cp1`/`cp2` curve control offset (these are raw offsets added straight to `pa`/`pb`,
  not normalized — they must scale alongside the vertices or a curve goes half as bowed), and
  `doc.tile_period` if set; halves `doc.px_per_cell` so the exported pixel size is unchanged. Always
  safe — every vertex position is representable after doubling.
- `TopologyOps.can_scale_grid_down(doc) -> bool` — true only if every vertex's x and y are already
  even integers and `tile_period` is 0 or even. `cp1`/`cp2` are always-fractional offsets already
  (see Domain model in `../../CLAUDE.md`), so halving them is never lossy and doesn't gate this.
- `TopologyOps.scale_grid_down(doc)` — the exact inverse of `scale_grid_up`: halves vertices/`cp1`/
  `cp2`/`tile_period`, doubles `px_per_cell`. Caller must check `can_scale_grid_down` first — calling
  it when false would silently round vertices onto each other.
- `ui/toolbar.gd`'s `Grid+`/`Grid-` buttons and `ui/canvas_view.gd`'s Ctrl+Wheel branches both emit
  `grid_scale_requested(up: bool)`; `main/editor_shell.gd._on_grid_scale_requested` wraps the call in
  one normal undoable step (`ctx.begin_change()`/`end_change()`), no-op on scale-down when
  `can_scale_grid_down` is false.
- `ToolBar.set_grid_scale_down_enabled(bool)` greys out the down button whenever the active doc can't
  be safely halved — refreshed after every model change (`_after_model_change`) and on doc load/
  switch (`_refresh_for_document`).
- Ctrl+Wheel could not go through `ShortcutActions`/`ShortcutMap` — that system is keyboard-
  `InputEventKey`-only end to end (`editor_shell._unhandled_key_input` filters out non-key events
  before `ShortcutMap.resolve` is ever reached, and its persistence round-trips through a
  `Key`-enum-only string codec). Hand-wired directly in `CanvasView._handle_button`, mirroring the
  `f63f2ba` "Scroll to resize the Add tool's shape preview" precedent: checked first, ahead of both
  zoom and the shape-preview-resize routing.

## Known accepted tradeoffs

- **SDF-bake footprint growth on scale-up.** A scaled-up asset's content bbox doubles in cell count
  on both axes, so its baked SDF/color texel footprint grows roughly 4× (up to the 256-texel/side
  cap) — exactly the cost flagged in the runtime discussion above, scoped to only the assets that
  actually opt in (and reversible now via scale-down, unlike the old design).
- **`px_per_cell` drift.** An odd `px_per_cell` loses at most half a pixel of intended scale on
  scale-up (floor division); scaling back down then up again is not guaranteed to return the exact
  original `px_per_cell` if it was ever odd. Not guarded against; `ExportBounds`'s existing
  `SLACK_CELLS` padding already absorbs sub-pixel concerns elsewhere in this pipeline.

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
`../../CLAUDE.md` "Vertices stay integer grid coords, by convention"), so `scale_document_around`
always rounds each scaled vertex to the nearest whole cell; a 1.1×/2.59× factor is essentially never
exact, so this is deliberately lossy, unlike the reference rect's own free float resize. Handled by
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
Both `ReferencePanel.set_move_active`/`set_crop_active` (mirror `ToolBar
.set_grid_scale_down_enabled`'s idiom) recompute from ground truth every time, so callers can freely
mix `_on_toolbar` (which fires this indirectly via `_refresh_tool_ui`/`ToolController.changed`) with
an explicit follow-up call, in any order, and always land correct. Called from
`_refresh_tool_ui()` (covers any tool switch), the `GESTURE_CONFIRM` dispatch entry, `_on_escape()`'s
cancel branch, and the tail of both `_on_ref_move_toggled`/`_on_ref_crop_toggled`. One deliberate
subtlety: Move reads as "the tool is active and not specifically cropping," which stays **true**
after an Esc/Enter that ends a crop without leaving the tool — intentional, since dragging really
does go back to plain move/resize at that point, and the button should say so.

## File map

- `features/topology_ops.gd` — `scale_grid_up`, `scale_grid_down`, `can_scale_grid_down`,
  `scale_document_around` (separate feature, arbitrary-factor + round-to-grid, see above).
- `documents/asset_document.gd` — `FORMAT_VERSION` 28 (removed `vertex_elevated`).
- `ui/tool_button.gd` — `Glyph.GRID_SCALE_UP`/`GRID_SCALE_DOWN` + their `_Glyph._draw()` cases.
- `ui/toolbar.gd` — the button pair, `grid_scale_requested` signal, `set_grid_scale_down_enabled`.
- `ui/canvas_view.gd` — `grid_scale_requested` signal, the Ctrl+Wheel branches in `_handle_button`.
- `main/editor_shell.gd` — wiring + `_on_grid_scale_requested`.
- `ui/reference_panel.gd` — icon-only `_scale_up_big`/`_scale_up`/`_scale_down`/`_scale_down_big` +
  `_link_drawing` toggle (own `_Icon` inner class for the glyphs), `Move`/`Crop` toggle buttons,
  `Origin` button, `_clear` (danger-red icon button), `scale_requested(up, big, scale_drawing)`/
  `move_toggled`/`crop_toggled`/`move_to_origin_requested`/`clear_requested` signals,
  `set_move_active`/`set_crop_active` (separate feature, see above).
- `main/editor_shell.gd` — `_on_ref_scale`/`_on_ref_move_toggled`/`_on_ref_crop_toggled`/
  `_on_ref_move_to_origin`, `_sync_reference_toggles()` (called from `_refresh_tool_ui`/
  `GESTURE_CONFIRM`/`_on_escape` and the tail of both toggle handlers), `REFERENCE_SCALE_STEP`
  (separate feature, see above).
- `documents/reference_image.gd` — `crop_px_rect`, `crop_to`.
- `features/reference_tool.gd` — crop sub-state (`start_crop`/`is_cropping`/`_crop_rect`/
  `_clamp_crop_rect`), branches in `on_pressed`/`on_dragged`/`on_released`/`confirm`/`cancel`/
  `deactivate`.
- `features/tool_controller.gd` — `reference_tool()` getter.
- `ui/canvas_view.gd` — `set_crop_preview`/`clear_crop_preview`/`has_crop_preview`,
  `_draw_crop_preview`.
