# Scale — one wheel-driven toggle button, replacing Grid+/Grid-

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just a short pointer). Like
`PREVIEW_CRISP_EDGES.md`, the point of this doc is the discussion history — the design only makes
sense in light of what was considered and rejected first.

Formerly "Grid resolution scale" (this doc replaces `GRID_SCALE.md`, 2026-09-12) — that feature was
a fixed `Grid+`/`Grid-` button pair that only ever doubled or halved the WHOLE document's coordinate
resolution. It's now a single toggle button: arm it, then spin the mouse wheel (over the button, or
over the canvas) to grow or shrink whatever is selected — shapes, a layer, or the whole asset when
nothing is selected. The wheel's per-notch weight (10%-100%) is user-settable via right-click.

## What it is

One `Scale` toolbar button (`ToolButton.Glyph.RESIZE`, next to Flip Shape, full-width), a toggle
rather than a momentary action. While pressed:

- **Wheel over the button, or over the canvas** grows (wheel up) or shrinks (wheel down) the current
  scope by one notch. **Ctrl+Wheel scales too, whether or not the toggle is armed** — the same
  always-on shortcut the old Grid+/Grid- pair had.
- Turning the toggle back off releases the canvas's plain wheel back to zoom, and the button ignores
  its own wheel again.

**Right-click the button** (armed or not) opens `ScaleWeightPopup` — a slider, 10%-100% in 10%
steps, persisted in Settings (`SettingsKeys.UI_SCALE_WHEEL_PCT`, default 100%). This is the wheel
weight `w`: one notch multiplies the scope by `1 + w` (growing) or divides by it (shrinking) —
symmetric, so growing then shrinking one notch each returns to the exact starting size. `w = 1.0`
(the default) reproduces the old Grid+/Grid- ×2/÷2 jump exactly.

**Scope** follows the current selection, same convention `TopologyOps.selection_target` already
established for Mirror Shape/Flip Shape/Duplicate & Scale: whatever shapes/edges/vertices are
selected (folded through each face's own Holes — see below), or the WHOLE document when nothing is
selected. Only the whole-document case also compensates `px_per_cell`/`tile_period`, since that's
the only scope with a document-wide pixel scale worth preserving — a partial selection has no
"document pixel size" to hold steady, so it just resizes.

**Anchor**: the scope's own bounding-box center, not world origin — the same convention
`flip_shape`/`mirror_shape` use via `selection_target`. A selection scales in place; the whole asset
scales in place around its own drawing, not around `(0, 0)`.

**Floor**: every scaled vertex snaps to the 0.1 decimal grid (`TopologyOps.snap_decimal`, the same
minimum resolution Border/Hole offsets and curve/gradient handles already round to). A shrink is
**refused outright** — no-op, no undo entry — if it would land two distinct scope vertices on the
identical 0.1 point; that's the "minimum size" the feature was asked to guarantee.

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

## Mechanism

- `TopologyOps.whole_document_target(doc)` — every vertex/edge/face in the document, in
  `selection_target`'s own `{"vertices", "edges", "faces"}` shape. The scope a Scale step falls back
  to when `_selection` is empty.
- `TopologyOps.with_holes(doc, target)` — folds every Hole (`FaceData.hole_of`) of every face already
  in `target` into it. A Hole's vertices are freshly minted and share nothing with their parent (see
  `../../CLAUDE.md` "An asset has a kind" / `HOLES.md`), so `connected_component`/`selection_target`
  never reach them on their own — without this call, scaling a parent shape would leave its cutout
  behind at the old size and position. A Border needs no equivalent: `end_change()`'s resync
  re-derives it from the moved parent for free.
- `TopologyOps.can_scale_target(doc, target, factor) -> bool` — the shared legality predicate. False
  when `target` has fewer than 2 vertices, `factor` isn't positive, or the shrink would land two
  distinct target vertices on the identical `snap_decimal` point. Both `editor_shell`'s step handler
  and `scale_target` itself call this, so a step can never be accepted in one place and refused in
  the other (same discipline as `split_candidate_face`/`hull_candidate_faces`).
- `TopologyOps.scale_target(doc, target, factor) -> bool` — scales `target` about its own bbox center
  via `_bbox` (the same helper `flip_shape` uses), snapping every vertex result to 0.1. Curve control
  offsets (`cp1`/`cp2` AND the CUBIC-only `extra_cp1`/`extra_cp2` handles) scale by the same factor,
  left fractional. A face gradient's `p0`/`p1` (absolute world points, see `FaceGradient`'s own header
  comment) scale center-relative too. Returns `false` and mutates nothing when `can_scale_target` is
  false.
- `TopologyOps.scale_whole_document(doc, factor) -> bool` — see above.
- `ui/toolbar.gd`'s single `Scale` button emits three signals: `scale_toggled(on)` (armed/disarmed),
  `scale_step_requested(up)` (a wheel notch over the button, only while `button_pressed`), and
  `scale_weight_menu_requested(global_rect)` (right-click, any time). `ui/canvas_view.gd`'s
  `scale_step_requested(up)` fires from Ctrl+Wheel unconditionally, and from a plain wheel notch only
  while `CanvasView.set_scale_wheel_mode(true)` — pushed by `editor_shell._on_scale_toggled` from the
  toolbar signal. `main/editor_shell.gd._on_scale_step_requested` resolves scope, checks
  `can_scale_target`, and wraps the mutation in one normal undoable step
  (`ctx.begin_change()`/`end_change()`) — a refused step pushes nothing (see `../../CLAUDE.md`
  "Every persisted document mutation is an undo step").
- `ScaleWeightPopup` (`ui/scale_weight_popup.gd`) is a near-copy of `PreviewAlphaPopup`'s shape (a
  single slider, no undo, edits an app-only `Settings` value not the document) — `weight_changed(pct)`
  writes `_scale_wheel_pct` and persists it.
- `ToolBar.set_scale_active(bool)` forces the button's pressed state without re-emitting
  `scale_toggled` — same idiom as `ReferencePanel.set_move_active`/`set_crop_active`. `editor_shell`
  calls it to disarm the toggle on Esc and on every document switch/kind change
  (`_apply_document_kind`), since an SVG document hides the whole grid tool column and a new
  document's selection means something else entirely.
- Shortcut ids kept their old string values on purpose: `ShortcutActions.SCALE_UP`/`SCALE_DOWN` are
  `&"grid_scale_up"`/`&"grid_scale_down"` still — that string is the persisted rebind key, and
  changing it would silently drop a user's existing F1/F2 rebind. Both feed the ONE button's keycap
  badges (`ToolBar.refresh_keycaps` concatenates both `display_strings` arrays into one `set_keys`
  call) since there's no longer a separate Up/Down button to show them on individually.
- Ctrl+Wheel could not go through `ShortcutActions`/`ShortcutMap` — that system is keyboard-
  `InputEventKey`-only end to end (`editor_shell._unhandled_key_input` filters out non-key events
  before `ShortcutMap.resolve` is ever reached, and its persistence round-trips through a
  `Key`-enum-only string codec). Hand-wired directly in `CanvasView._handle_button`, ahead of both
  zoom and the shape-preview-resize routing — the plain-wheel `scale_wheel_mode` branch sits right
  after it, same ordering rationale.

## Known accepted tradeoffs

- **SDF-bake footprint growth on a whole-document grow.** A grown asset's content bbox grows in cell
  count on both axes, so its baked SDF/color texel footprint grows accordingly (up to the 256-texel/
  side cap) — exactly the cost flagged in the original discussion above, scoped to only the assets
  that actually opt into a whole-document scale (a per-shape/per-layer scale has no such cost, since
  it doesn't touch `px_per_cell`).
- **`px_per_cell`/`tile_period` drift.** `scale_whole_document` rounds both to the nearest int via
  `roundi`, so a `factor` that doesn't divide/multiply them evenly loses a fraction of intended
  scale — worse than the old fixed ×2 case (which only drifted on an odd `px_per_cell`), since any
  wheel weight other than exactly 100% risks this on every step. Not guarded against;
  `ExportBounds`'s existing `SLACK_CELLS` padding already absorbs sub-pixel concerns elsewhere in
  this pipeline.
- **A Shape Component instance can't be scaled independently.** Scaling an instance's own geometry
  is pointless — the next `end_change()` re-derives it from its master (see `COMPONENTS.md`). Scale
  the master instead. `can_scale_target`/`scale_target` don't special-case this; the instance simply
  snaps back on the next resync, same as any other direct edit to instance-locked geometry.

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

- `features/topology_ops.gd` — `whole_document_target`, `with_holes`, `can_scale_target`,
  `scale_target`, `scale_whole_document`, `scale_document_around` (separate feature, arbitrary-factor
  + round-to-WHOLE-cell, see above), `snap_decimal`, `_bbox` (shared with `flip_shape`).
- `ui/scale_weight_popup.gd` — the right-click weight slider (`ScaleWeightPopup`).
- `core/settings_keys.gd` — `UI_SCALE_WHEEL_PCT`/`DEFAULT_SCALE_WHEEL_PCT`.
- `ui/tool_button.gd` — `Glyph.RESIZE` (shared with nothing else; drawn as nested frames + a
  diagonal).
- `ui/toolbar.gd` — the single `Scale` button, `scale_toggled`/`scale_step_requested`/
  `scale_weight_menu_requested` signals, `set_scale_active`.
- `ui/canvas_view.gd` — `scale_step_requested` signal, `set_scale_wheel_mode`, the Ctrl+Wheel and
  plain-wheel-while-armed branches in `_handle_button`.
- `main/editor_shell.gd` — wiring + `_on_scale_step_requested`/`_on_scale_toggled`/
  `_open_scale_weight_popup`/`_on_scale_weight_changed`, the Esc/`_apply_document_kind` disarm.
- `features/shortcut_actions.gd` — `SCALE_UP`/`SCALE_DOWN` (F2/F1 defaults, string values kept as
  `"grid_scale_up"`/`"grid_scale_down"` to preserve an existing rebind).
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
