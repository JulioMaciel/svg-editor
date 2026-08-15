# Gradient fills — per-face inline `FaceGradient`, axis on-canvas + a Figma-style panel embedded in the Paint column

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections).

## What it is

Faces-only (v1) linear/radial gradients, stored inline on `FaceData.gradient` (nullable) rather
than a shared named library like Textures/Outline styles — a gradient's geometry is inherently
per-shape, so there's nothing to usefully share across faces. A face becomes a gradient via the Paint
column's one-shot **"Set to Gradient"** action (`PaintApply.apply_gradient`, applied to the current
selection — see CLAUDE.md's "Paint column" standing decision, 2026-08-12); once it has one,
on-canvas interaction is narrowed to just dragging the p0/p1 axis handles (`GradientHandleTool`,
auto-activated whenever the sole selected face is a gradient) — everything
else (type, stops, per-stop color/offset, add/remove, reverse) is edited in a `GradientPanel`
embedded in the Paint column, contextually visible while a gradient face is targeted. Rendered natively via
`GradientTexture2D` (`GradientBaker`), and exported as a real SVG `<linearGradient>`/
`<radialGradient>`.

**Edges are a completely separate feature (2026-08-14), sharing only the stop-list UI widget** — no
Paint column, no on-canvas handle, no draggable/stored axis at all; see "Edge stroke gradients"
below.

## History — three iterations, don't re-litigate

This interaction model has been rebuilt twice before landing here:
1. **Original: full popup, slider-based stop list** (offset slider + swatch + delete row per
   stop, "Add stop" button, Linear/Radial dropdown) — reverted the same day for being "clunky next
   to direct manipulation" (`../../DEVLOG.md` 2026-07-02 (2)).
2. **Fully on-canvas, Figma-style direct manipulation** — axis handles AND stops (drag/insert/
   remove/recolor) all lived on the shape itself, no popup at all beyond a bare per-stop color
   picker. This was the design for several weeks; a docked "kind dropdown + inline gradient bar +
   stop rows" panel was explicitly considered and deferred at the time (`../../DEVLOG.md`
   2026-07-02 (3)) in favor of staying canvas-only.
3. **Hybrid, floating panel** — axis positioning stays on-canvas (still undisputedly better as direct
   manipulation), but stops/type/add/remove move into the deferred panel idea from iteration 2,
   now actually built. The key difference from iteration 1's reverted design: this panel has a real
   draggable horizontal gradient **bar** with square stop markers you drag directly on it (mirroring
   what used to be on-canvas), not slider-only rows — the slider-only editing is the likely reason
   iteration 1 felt clunky, not the mere fact of being in a popup. Reworked per explicit user
   request citing Figma's own gradient panel as the reference.
4. **Current: embedded in the Paint column** (2026-08-10) — the painting-tools reorg grouped every
   painting control (color swatch/history, Gradient/Pattern/Paint buttons, this panel, the new Paint
   Selection toggle) into one always-visible dock column right after the canvas. `GradientPanel`'s
   own type/bar/stop-list content, `GradientEditSession` wiring, and contextual show/hide (visible
   only while a gradient face is targeted) are all unchanged from iteration 3 — only the "floating
   `PanelContainer` anchored over the canvas" framing is gone, replaced by a plain embedded child of
   the column. See `../../CLAUDE.md`'s Paint column standing decision.

## Standing decision

**Gradient fills = per-face inline `FaceGradient`, no shared library — unlike Outline styles/
Texturized colors.** Faces-only (v1); geometry is inherently per-shape, so there's nothing to
usefully share across faces the way a named `OutlineStyle`/`TextureRecipe` is. **Edge/stroke
gradients shipped 2026-08-13 — see "Edge stroke gradients" below** for the (deliberately different)
edge design. Mirrors how flat-color paint already works — the toolbar's
swatch is just "current color," no named-swatch list — rather than the game-wide-library pattern.
**No remembered template — every gradient paint is always [current color → solid black]**
(reversed 2026-07-23, see `../../DEVLOG.md`). `PaintTool._paint_gradient` builds `[Stop(0.0,
ctx.color), Stop(1.0, Color.BLACK)]` fresh on every single paint — the exact same `ctx.color` the
color bar shows (see `../../CLAUDE.md`'s `ColorBar` entry), so a gradient paint can never drift
from what the color bar displays, and there is nothing gradient-specific to show on that bar at
all. The only thing still tracked as a "next paint" default is **which kind** (Linear/Radial) —
`ToolContext.gradient_kind`, an `int`, persisted via `SettingsKeys.UI_GRADIENT_KIND` — now set by
the `GradientPanel`'s type dropdown instead of by which of two toolbar buttons was pressed (the
buttons merged into one, see below), so the panel's dropdown doubles as "what the next brand-new
gradient paint starts as." `p0`/`p1` are **absolute** fractional grid-space points (like
`ReferenceImage.rect` — "a guide, not art geometry"), not vertex-relative offsets like
`EdgeData.cp1`/`cp2`: a fill gradient's axis has no natural anchor vertex, so *reshaping* the face
(`EditTool` dragging a subset of its vertices) does not re-fit it (Illustrator-like); switching kind
via the panel's dropdown likewise does not re-fit `p0`/`p1` to the new kind's usual bbox-centered
default — `GradientEditSession` only ever touches `kind`/`stops`, never axis geometry, so a
Linear→Radial switch just reinterprets the existing two points as center/edge-point in place
(deliberate, not a bug). **Whole-shape translation is a separate case, and DOES carry the axis
along (2026-08-11, fixing a real bug)**: `EditTool._begin_move_from_selection` snapshots `p0`/`p1`
for any face whose entire loop is in the drag set (`_orig_gradient`), and `on_dragged` re-adds the
same delta every other dragged vertex gets — matching `mirror_shape`/`flip_shape`/`duplicate_layer`/
`ClipboardOps.paste_selection`, which already transformed the axis in lockstep for their own
whole-shape operations (a gradient face duplicated or mirrored already brought its axis with it;
only a plain drag-the-whole-shape move had been left out). A *partial* drag (reshaping — e.g.
Vertex mode moving just one corner) still leaves the axis exactly where it was, same as always — the
axis handle drag is still the only thing that moves `p0`/`p1` on its own. Rendered via a native `Gradient`/`GradientTexture2D`
(`GradientBaker`, cached by content hash) — no shader/SubViewport bake pipeline needed, unlike
Texturized colors' procedural recipes (see `TEXTURES.md`), since `GradientTexture2D` builds its own
N-stop image natively. `FaceGradient.uv_for`'s RADIAL branch preserves the full 2D offset direction
from `p0` (not just distance) — a genuine affine function of world position within the radius,
which `CanvasView`'s per-vertex-only UV computation (fed to `draw_colored_polygon`, which linearly
interpolates across triangle interiors) reconstructs *exactly* everywhere, letting the GPU's
per-pixel sample of the already-correct 2D radially-symmetric baked texture show a real circular
falloff. A first cut collapsed direction to a fixed ray (only distance, like `axis_t` — a genuinely
1D concept used for scalar stop placement, unaffected by this): nonlinear, so per-vertex
interpolation reconstructed it only at the vertices themselves, and since the default radius (half
the bbox width) is smaller than most shapes' corner distance, every vertex clamped to the same
outer-stop color — a radial gradient rendered as a flat fill with no visible center at all.
Exported as a real SVG `<linearGradient>`/`<radialGradient>` in one `<defs>` block +
`fill="url(#gradN)"` (`SvgExporter._gradient_defs`, omitted entirely with no gradients) — **not**
the marker-color + shared-shader trick, since (unlike procedural noise patterns) a gradient is
natively expressible in the SVG spec, and Godot's thorvg importer rasterizes `<linearGradient>`/
`<radialGradient>` correctly at game asset import time.

**All of a gradient face's editing is still `PaintTool`/`GradientPanel`'s job, not a 6th `EditTool`
mode** — a gradient axis/stops are a paint concern (same category as flat fill, already entirely
outside `EditTool`). `PaintTool` now owns ONLY the p0/p1 axis-handle drag (`HANDLE` state) —
`p0` (origin) draws as a circle, `p1` (direction+radius) as a square, mirroring how Figma's own
on-canvas gradient handles differentiate the two roles; `p0`/`p1` grab/drag is unchanged from the
prior fully-on-canvas design (lazy undo, mirrors `EditTool`'s Curve-mode handle state). Stop
markers no longer render or hit-test on the shape at all — `CanvasView._draw_gradient_handles`
draws only the axis line/RADIAL guide arc/two handle shapes now; `Picker.nearest_gradient_stop`/
`gradient_axis_hit`/`gradient_stop_screen_points`/`GRADIENT_STOP_OFFSET_PX` and
`CanvasView.pick_gradient_stop_at_cursor`/`pick_gradient_axis_at_cursor` were deleted outright, not
just unused — there's nothing left on-canvas for them to hit-test. `PaintTool.gradient_target_changed(face_id)`
(-1: none) is emitted at every point the canvas's axis-handle-target face changes (`activate()`,
`on_hover()`, `deactivate()`, and — new — the tail of `_paint_gradient()` itself, so the panel
appears immediately on the paint click rather than waiting for the next stray hover) — this is the
one signal the shell needs to drive `GradientPanel`'s visibility/content, mirroring the existing
`_gradient_handle_target(hit)` face-selection-priority logic used for the on-canvas overlay itself
(unchanged: the lone selected face wins if it has a gradient, else the directly-hovered face's own
gradient).

**Only shapes get gradients — an edge click while the Gradient brush is active is now a genuine
no-op**, not a fallback flat-stroke recolor (fixed alongside this redesign; previously the `kind ==
EDGE` branch in `PaintTool.on_pressed` ran unconditionally regardless of `ctx.paint_mode`, so
clicking an edge under a tool literally labeled "Gradient" silently flat-recolored it — gated with
`and ctx.paint_mode != PaintMode.GRADIENT` now; FLAT/PATTERN edge-click behavior is untouched).

**The gradient target locks in place once shown — hovering elsewhere never hides the panel/handles
again, only deactivating the Gradient tool does (2026-08-06).** Reverses `on_hover`'s old per-tick
"target = selected-or-hovered gradient face, else clear" behavior, which flickered the panel closed
the instant the cursor left the target face/its selection. Now: `activate()` and a paint click
(`_paint_gradient`) are the only two things that ever set/change the target (unchanged from before);
`on_hover` still resolves an initial target via `_gradient_handle_target` (selected face wins, else
the directly-hovered face's own gradient) but only when nothing is locked yet
(`ctx.canvas.gradient_handle_face_id() == -1`) — once locked, `on_hover` no longer touches it at all.
Matches the requested behavior: toggling the Gradient tool on with a gradient-painted shape already
selected shows the panel + handles immediately and keeps them up; toggling on with a
non-gradient (or no) selection shows nothing until the user actually left-clicks a shape, which
paints it into a gradient (`_paint_gradient`) and locks the target to it right then.

**Every paint-family mode (flat, gradient, pattern) gives the hovered face a distinct cursor
whenever a click there would CHANGE its paint style rather than re-edit it in place (2026-08-06).**
`PaintTool._update_paint_cursor` compares the hovered face's actual kind (`gradient != null` →
GRADIENT, else `pattern_recipe != -1` → PATTERN, else FLAT) against `ctx.paint_mode`: a mismatch sets
`Control.CURSOR_CAN_DROP` (the same "something will be placed/replaced here" affordance a drag-drop
target uses), a match (or non-face hover) resets to plain `CURSOR_ARROW`. Covers all 3×3
combinations symmetrically — e.g. the Gradient brush over a flat/pattern face, or the flat Paint
brush over a gradient face, both flag the coming change; the Gradient brush over an already-gradient
face (a same-style re-edit) stays plain. Set on every `on_hover`/`activate()` tick and reset to
`CURSOR_ARROW` on `deactivate()` (mirrors `MirrorRegionTool`'s own hover-driven cursor-shape
convention — see `../../CLAUDE.md` gotchas' cursor-feedback precedent).

**`GradientPanel` is a plain `PanelContainer` embedded in the Paint column's gradient slot
(`PaintPanel.gradient_slot()`), deliberately NOT a `PopupPanel`** (was a floating overlay docked in
`_canvas_host` before the 2026-08-10 painting-tools reorg — see `../../CLAUDE.md`'s Paint column
standing decision). Every `PopupPanel` in this codebase (`ColorEditPopup`, `TileGridScalePopup`,
etc.) auto-dismisses on the very first click outside its own rect — including a click on the canvas
— which would close the panel the instant the user tries to grab an axis handle while it's open, so
a plain embedded/floating `PanelContainer` was the right shape either way. Shown/hidden purely via
`.visible` (editor_shell's `_on_gradient_target_changed`, unchanged), built entirely in `_init()` per
this codebase's boot-timing rule (see `../../CLAUDE.md` gotchas). Pure view + intent emitter (same contract `ColorEditPopup`/
`SettingsDialog` already use) — it holds no authoritative gradient state itself, just what's needed
to draw/edit; every mutation is a signal up to `editor_shell`, which drives the existing
`GradientEditSession` (unchanged — `begin`/`preview`/`commit`/`cancel` over just `kind`+`stops`,
never axis geometry) and feeds the committed result back down via `set_gradient(kind, stops)`.
Session lifecycle from the shell's side: atomic actions (kind dropdown, reverse, add-stop,
remove-stop) call `begin()`+`commit()` in one handler; live-drag actions (bar stop-offset drag,
swatch color drag) lazily `begin()` on the first `..._previewed` signal of a gesture (tracked via
`editor_shell._gradient_panel_change_open`, mirroring `PaintTool._change_open`'s own lazy-begin
idiom) and `commit()` on the terminal `..._committed` signal. The panel is re-seeded centrally from
`editor_shell._after_model_change()` (not repeated per-handler) whenever it's open — this is what
`GradientEditSession.commit()`'s `end_change()` → `model_changed` already routes through, so a
reseed fires on every commit **and** on Undo/Redo for free, and never during a live preview
(`preview()` deliberately skips `model_changed`, "canvas redraw only").

**Fixed (2026-08-06): the bar's own marker used to sit frozen mid-drag even though the on-canvas
shape's fill correctly live-updated.** Root cause: `GradientEditSession._apply` replaces
`f.gradient.stops` with a brand-new array of cloned `Stop`s on every `preview()` call — the bar's
`_stops` (set once, by reference, at target-lock or commit time) went stale the instant the first
`preview()` ran, since it was still pointing at the now-orphaned pre-drag array. The on-canvas shape
has no equivalent bug (`CanvasView` reads `f.gradient` fresh every redraw), which is why only the
panel's own bar visibly lagged. Fix: `editor_shell`'s `_on_gradient_panel_offset_previewed`/
`_on_gradient_panel_color_previewed` now call the new `GradientPanel.refresh_bar(stops)` right after
`_gradient_edit.preview(...)`, handing the bar the exact same `stops` array just applied to the
model. Deliberately NOT a full `set_gradient()` call — that would tear down and rebuild every stop
row's Controls (`ColorPickerButton`/`LineEdit`/buttons) on every single mouse-motion event; the row
list doesn't need it (each row's own swatch/hex already reflects its own live edit through its own
widget), so `refresh_bar` only touches `_bar._stops` + `queue_redraw()`.

**Stop markers are `MARKER_W`×`MARKER_H` = 16×24px (2x wider, 3x taller than the original 8×8
square, 2026-08-06)** — `_GradientBar`'s two constants replaced the single `MARKER` one that used
to double as width, height, AND the vertical space reserved above the strip for markers to poke
into; `MARKER_TOL` (point-distance hit-test radius) grew from 10 to 16px alongside it so a click
near the bigger marker's corner (half-diagonal ≈14.4px) still registers — otherwise the visible
target would have grown while the effectively-clickable area near its edges didn't.

**Invariant: the Stops list's row order (array order) must always match the bar's actual
left-to-right marker order (offset-ascending), both ways (2026-08-06).** `FaceGradient.add_stop`/
`set_stop` already enforce this as a class invariant (`_sort_stops()`), but `GradientEditSession
._apply()` — the only path the panel's edits actually go through — writes whatever `stops` array
it's handed verbatim, with no sort of its own. Three editor_shell handlers can change stops'
relative offset order and previously didn't re-sort before committing, silently desyncing the list
from the bar: dragging a stop's marker past a neighbor's (`_on_gradient_panel_offset_committed`),
adding a stop at a mid-bar click position that isn't naturally last (`_on_gradient_panel_stop_add
_requested`), and reversing (`_on_gradient_panel_reverse_requested` — flipping every `offset` also
flips the array's ascending order into descending). All three now call a shared
`editor_shell._sort_gradient_stops(stops)` right before `commit()`. `_on_gradient_panel_stop_move
_requested` (the up/down buttons) and the `..._previewed` handlers are deliberately NOT touched:
the move buttons swap `color` only, never `offset`, so they can't desync order in the first place;
resorting mid-drag (on every `..._previewed` tick) was considered and rejected — the bar's own
`_dragging_idx` stays valid for a whole gesture precisely because `_on_gradient_panel_offset
_previewed` always re-derives `stops` from the same frozen `begin()`-time array order (see
`GradientEditSession.seed_stops`), so nothing needs fixing until the drag actually lands. The
offset-drag commit handler also has to keep the SELECTED row pointing at the stop that was actually
dragged: `set_gradient()`/`_bar.set_stops()` only clamp the old numeric `_selected_idx` across a
reseed, they don't relocate it, so after a resort the same index could now belong to a different
stop. New `GradientPanel.select_stop(idx)` lets the handler preset the correct post-sort index
(found via `stops.find(dragged)`, tracking the actual `Stop` object through the sort) BEFORE calling
`commit()` — `commit()` synchronously triggers `_after_model_change()` → `_refresh_gradient_panel()`
→ `set_gradient()` → `_rebuild_stops_list()`, which reads `_bar.selected_idx()` to decide which row
to highlight, so the preset has to land before that chain runs, not after.

`GradientPanel`'s control tree: a header row (`OptionButton` Linear/Radial + a "⇄" reverse button),
a `_GradientBar` (custom-drawn horizontal preview strip with draggable square stop markers — the
panel's own relocation of what used to be the on-canvas stop-marker drawing/hit-testing, just in a
small local 0..1-mapped space instead of world/screen space), a "Stops" header + "+" add button,
and a rebuilt-per-`set_gradient()` stop-row list (`ColorPickerButton` swatch — alpha is edited
there, via its own `edit_alpha=true` popup, no separate opacity field — hex `LineEdit`, up/down
reorder buttons, disabled-at-2-stops remove button). Reorder (2026-08-06) swaps a stop's `color`
with its immediate neighbor's (`GradientPanel.stop_move_requested(idx, delta)`, `delta` ±1) —
offsets are deliberately left untouched: since `FaceGradient.stops` is always kept sorted by
`offset`, swapping which color sits at two already-fixed offset slots is the only edit that both (a)
reads as "these two rows swapped places" from the row-list UI (which has no separate offset field to
show a difference) and (b) survives being kept `_sort_stops()`-safe with zero extra bookkeeping — a
naive index-only array swap would just get silently undone the next time anything re-sorts. The
bar's preview strip reuses
`GradientBaker.get_preview_texture(fg, FaceGradient.Kind.LINEAR)` — previously dead code in
production (only exercised by its own unit test, from an even-earlier abandoned toolbar-swatch-
preview feature) — always forced to LINEAR fill mode regardless of the face's actual kind, since
the bar is always a flat horizontal strip. Clicking the bar's background (not on a marker) adds a
stop at that position, mirroring the old on-canvas "click empty axis line to insert" gesture,
relocated; the "+" button does the same via `FaceGradient.next_stop_offset()` (largest-gap
midpoint) when there's no click position to seed from. "Reverse" flips every stop's `offset` to
`1.0 - offset` (a pure `stops` mutation, doesn't touch `p0`/`p1`) rather than swapping the axis
handles, so it fits within `GradientEditSession`'s existing kind+stops-only scope.

`FaceStore.set_fill` clears any gradient it overwrites — flat paint always fully replaces one.
Middle-click on a gradient face's body is a no-op (`editor_shell._on_canvas_middle_clicked`) rather
than opening anything — a flat middle-click recolor would clobber the gradient via
`FaceStore.set_fill`, and there's nothing left to open on-canvas anymore (stop colors are edited
via the panel's own `ColorPickerButton` rows now, not a shared popup).

**Not mirrored by Mirror mode**: `mirror_across_axis` only ever copies a face's flat `fill` to its
slave twin, so a gradient's on-canvas handles stay purely master-side — see `../../CLAUDE.md`
"Mirror mode" (candidate follow-up, see `../../TODO.md`).

## Bug: "linear gradient painting is confused by edge curves" (2026-08-10) — three separate fixes

Reported against a curved (bowed-boundary) shape's LINEAR gradient: the fill showed hard, straight,
zoom-dependent facets slicing across an otherwise smoothly-curved shape, and a duplicated copy's
gradient looked wrong entirely. Three genuinely independent bugs, found in this order:

1. **`PaintTool._face_bbox` sized a freshly-painted gradient's default axis off the straight vertex
   loop, undersizing it against a bowed boundary's real bulge.** Now samples the curved boundary
   (`FaceBoundarySampler.face_polygon`, made public for this) whenever `doc.curved_faces` is on,
   matching what `CanvasView` actually renders. Only affects a BRAND NEW gradient paint's starting
   geometry.
2. **`ClipboardOps.paste_selection` and `TopologyOps.duplicate_group` offset every duplicated vertex
   but never touched the copied face's `FaceGradient.p0`/`p1`.** Unlike `EdgeData.cp1`/`cp2` (vertex-
   relative offsets that ride along for free), a gradient's axis is **absolute** world position (see
   Standing decision above) — so a duplicate's axis was left stranded exactly where the source
   shape's was, geometrically detached from the new (offset) copy's own boundary. Both call sites now
   add the same offset to the cloned gradient's `p0`/`p1`. `TopologyOps.commit_duplicate_scaled`
   (Duplicate & Scale) already did this correctly (transforms the axis by the same center/factor) —
   only the two offset-based duplicate paths had the gap.
3. **The real rendering bug, and the one that actually explains "confused by edge curves" + the
   zoom-dependence**: `FaceGradient.uv_for`'s LINEAR branch clamps `axis_t` to `[0,1]` **per vertex**,
   but `CanvasView` hands that already-clamped UV array straight to `draw_colored_polygon`, which lets
   the GPU rasterizer linearly interpolate UV **per pixel** across each triangle. A polygon
   edge/triangle whose two endpoints straddle the `t=0` or `t=1` line gets one endpoint's *raw* value
   blended against the other's *clamped* value — not the same function as the true "ramp then flat"
   shape, so the rendered seam is geometrically wrong (not just blurry) exactly along that triangle.
   Since the curved boundary's own sample density is adaptive on **screen** chord length
   (`_edge_world_points`'s `screen_len`-based step count — more samples at higher zoom), the straddling
   triangles shrink at high zoom and grow at low zoom — the observed "pattern changes when you zoom"
   is a direct symptom of this, not a separate bug. Fixed geometrically (matching this codebase's
   established "no shader for a problem geometry can solve" preference — see `OUTLINE_STYLES.md`'s own
   abandoned shader attempt): `FaceGradient.clip_linear_regions(pts)` (Sutherland-Hodgman, world space)
   splits the boundary polygon at the exact `t=0`/`t=1` lines into `before`/`band`/`after` — `before`/
   `after` (if non-degenerate) draw as flat `stops[0]`/`stops[-1]` color, `band` is the only textured
   draw, and every point in it is now provably within `[0,1]` so the interpolation is exact (a linear
   projection is affine; affine functions survive linear interpolation exactly regardless of
   triangulation — the same argument `uv_for`'s own RADIAL comment already makes for *within-radius*
   points). `CanvasView._draw_linear_gradient_fill` is the new call site (`_draw_face_fill` branches to
   it only for `Kind.LINEAR`); RADIAL is untouched — its clamp boundary is a circle, not a line, so
   Sutherland-Hodgman doesn't apply, and the existing per-vertex mitigation (see `uv_for`'s own doc
   comment) stays the only defense there. `raw_axis_t` (new) is `axis_t`'s dot-product projection
   without the clamp, needed by the clip so it can find exactly where a polygon edge crosses the kink.

   **Follow-up same day**: the clip above initially drew `before`/`band`/`after` as up to 3 separate
   `draw_colored_polygon` calls. That left a new, smaller artifact — a faint line exactly along each
   clip seam (visible as two thin lines, one through each axis handle, both parallel to *each other*,
   perpendicular to the axis) — because two same-colored regions submitted as *separate* draw
   primitives can still show a seam where they meet: each primitive's own edge antialiasing resolves
   independently, so a shared edge between two draw calls isn't the same as a shared edge *within*
   one primitive. Fixed by triangulating all three regions (`Geometry2D.triangulate_polygon`) and
   submitting them together as one `RenderingServer.canvas_item_add_triangle_array` call, with an
   explicit per-vertex `Color` instead of a texture+UV — `before`/`after` get one flat color,
   `band` gets `Gradient.sample(axis_t(p))` per vertex (exact, since `band` is already provably
   affine). One draw call means the shared edge is an internal mesh edge, not a seam between
   primitives — this also drops `GradientBaker`/`GradientTexture2D` out of the LINEAR path entirely
   (RADIAL still uses it, see above).

## Edge stroke gradients (linear-only, fixed per-edge perpendicular axis, popup-only) — 2026-08-14

Edges (a standalone line, or a face's boundary — any single `EdgeData`) can carry a **linear-only**
gradient stroke, via `EdgeData.gradient` (nullable `EdgeGradient`, just `stops:
Array[FaceGradient.Stop]`, reusing `FaceGradient.Stop` directly). **This deliberately does NOT reuse
the face-gradient UX at all** — a first attempt modeled it exactly on `FaceGradient` (Paint-column
"Set to Gradient", axis spanning a whole shape's bounding box) and was rejected: lines/outlines must
not be paintable like shapes, and the axis idea itself was wrong. The actual design:

- **Axis is fixed, per-EDGE, never stored, never dragged, no on-canvas handle at all.** For a given
  edge, the axis is a short segment **perpendicular to that edge's own direction, centered at its own
  midpoint (t=0.5), with length equal to its own stroke `width`** — `EdgeData.gradient_axis(pa, pb)`.
  It rotates with the edge's own angle (a vertical edge gets a horizontal axis, a 45° edge gets a
  45°-perpendicular one) and is recomputed fresh from current geometry every render/export, so moving/
  bending/rewidening the edge auto-refits it. `_midpoint`/`_tangent_at_mid` (private helpers on
  `EdgeData`) get the curve's own point/tangent at t=0.5 (straight: trivial; QUAD/CUBIC: the existing
  `_quad`/`_cubic` point evaluators, tangent via a tight finite difference — no new bezier-derivative
  math needed). **When a whole multi-edge shape/chain is edited at once, every edge computes its OWN
  independent axis, all sharing the same stop-color list** — there is no shape-wide bbox concept
  anywhere in this feature.
- **Authored ONLY inside the existing raw-stroke popup (`ColorEditPopup`, `edit_segment`/
  `edit_outline` modes — "the outline popup panel"), never through the Paint column.** The popup gains
  a collapsible "Gradient" section (a `CheckButton` toggle + an embedded real `GradientPanel`, kind
  dropdown hidden via `set_kind_editable(false)` — same stop bar/list/swatch/hex/up-down/remove UI a
  face gradient gets in the Paint column, just relocated). Toggling it on (first time) seeds the
  established "current color → black" 2-stop default; toggling off clears live preview to flat but
  keeps the popup's own scratch stop list cached (toggling back on the same session restores it, no
  data loss). `gradient_previewed(stops)` fires on every stop edit (add/remove/move/reverse/drag),
  mirroring how `width_previewed`/`color_previewed`/etc. already fire on every tick; the final
  `segment_committed`/`outline_committed` signal gained a trailing `gradient_stops` param (empty when
  the section is off, current stops when on) — ONE bundled commit covering every field, gradient
  included. `edit_segment`/`edit_outline` both gained a matching trailing `start_gradient_stops` seed
  param. This is genuinely the ONLY place a stroke gradient is authored anywhere in the app — no
  gradient-editing tool, no Paint-column path, no on-canvas interaction surface for edges at all.
- **`RawStrokeEditSession` (the session behind `LineToolController`'s middle-click segment / shift-
  click whole-line / face-boundary "Edit Outline" editors) folds gradient handling directly in** —
  `_snapshot`/`_apply`/`_restore` all gained a `"gradient"`/`"gradient_stops"` branch:
  `fields["gradient_stops"].size() >= 2` writes a fresh per-edge `EdgeGradient` (own clone per edge,
  via `EdgeStore.set_gradient` — which also resyncs `e.stroke` to stop 0 as a resolved-cache) instead
  of the literal flat `stroke`; fewer than 2 clears back to flat. One session, one undo step, whether
  the edit touched width/color/dash/cap/join/lines, gradient, or all of them together. **`OutlineStyle`
  (the named template library) also gained its own `gradient_stops` field** — `apply_outline_style`
  branches the same way when one-shot-copying a template's fields onto a shape's edges, so a
  gradient-styled template is reusable across shapes; `OutlineStylesController` has no live document
  target to preview against (a template isn't linked to any real edge — see its own class doc), so it
  just carries the popup's final committed stops straight onto the library object, same as every other
  template field already does.
- **Canvas rendering is per-point LOCAL cross-track coloring against the actual drawn centerline, NOT
  a projection onto one fixed axis (reversed 2026-08-14, a real bug in the first cut of this
  section).** The first version colored each point by projecting it onto `EdgeData.gradient_axis`'s
  single fixed segment (computed once at the edge's own midpoint) — correct near the midpoint, but on
  a strongly bowed edge, a point far along the bend (even one sitting exactly ON the centerline) still
  picked up whatever `t` that one infinite-line projection gave it, so the gradient visibly smeared
  length-wise along the whole curve instead of banding across the stroke's own width everywhere (a
  real bug report, screenshot showed a crescent-shaped line reading as a single diagonal wipe end-to-
  end). Fixed by making coloring purely local: `CanvasView._edge_gradient_colors(points, eg,
  centerline, width_px)` colors each `points[i]` by `_cross_track_t` — nearest point on `centerline`
  (the SAME base polyline/dash-segment the stroke geometry was actually built from, e.g. `seg` inside
  `_draw_ribbon_edge`'s own loop, already available there for free) + signed perpendicular offset at
  that nearest point, mapped to 0..1 over `width_px`. A point sitting exactly on the centerline always
  reads as the middle stop, however far along a bend it is — no global axis, no length-wise smear,
  band follows the curve everywhere. `EdgeData.gradient_axis` (perpendicular-at-midpoint) is now used
  **only by SVG export** (`SvgExporter`), which has no way to express a curve-following gradient in a
  single `<linearGradient>` primitive — canvas and export deliberately diverge here, same kind of
  primitive-limited compromise every vector tool's gradient-on-stroke has (SVG gradients are
  inherently linear/radial, not curve-following). `points === centerline` (the plain non-ribbon
  `draw_line`/`draw_polyline` fallback, and the sketchy-only path, neither of which have any
  width-wise point spread) degenerates to a flat middle-stop color at every point, same documented
  fallback as before. `DashSplitter`/`SketchStroke` need zero changes; `draw_line`/`draw_polyline` →
  `draw_polyline_colors` is a trivial swap for the non-ribbon paths. Selected/hovered/read-only-tinted
  edges fall back to the existing flat highlight color, same as a flat `e.stroke` already does.
- **The ribbon-polygon path draws small LOCAL quads/fans instead of one big `draw_polygon()` call
  over the whole flattened ribbon loop (2026-08-14, a second real bug found right after the axis fix
  above).** Symptom: a deformed, zoom-dependent color blob on top of an otherwise-correct curve-
  following gradient (screenshot: a crescent-shaped line, correct black→white band along its length,
  but a wrong-colored bulge at one end that changed shape as the canvas was zoomed). Root cause:
  Godot's `draw_polygon()` triangulates with a generic algorithm that isn't strip-aware — for a
  thin, strongly curved (and, with a round join, densely-pointed — every one of a curve's many
  sampled interior points inserts `StrokeRibbon._ROUND_STEPS - 1` extra join points, regardless of
  how small the actual bend is) ribbon polygon, it can connect geometrically distant vertices with a
  long "bridging" triangle. Invisible with one flat color (every vertex the same), but once vertices
  carry different per-point gradient colors, that triangle's color interpolates across a large chunk
  of the ribbon it has no business spanning — and since point density (curve sample count) scales
  with on-screen chord length, which triangle bridges what changes with zoom. Fixed the same way
  `_draw_linear_gradient_fill` already worked around the identical class of problem for FACE fills
  (see the bug writeup above it in this doc) — bypass the generic triangulator, submit an explicit,
  always-locally-correct triangulation instead. `StrokeRibbon.build_strip(base, width, cap, join)` is
  a new sibling to `build_polygon()` (which is now just `build_strip()`'s pieces flattened into one
  loop, unchanged output — see `test_build_polygon_matches_flattened_build_strip`) exposing the two
  offset rails (`right`/`left`) and the two cap fans (`start_cap`/`end_cap`) as separate pieces.
  `CanvasView._draw_gradient_ribbon` draws `right[i],right[i+1],left[i+1],left[i]` as one small quad
  per centerline segment (each vertex's own local cross-track color, `draw_polygon` on a 4-point
  locally-convex quad can't mis-triangulate), and `_draw_gradient_cap` fan-triangulates each cap
  around its own centerline endpoint the same way. The flat (non-gradient) ribbon path is untouched —
  still one `build_polygon()` + `draw_colored_polygon()` call, since a single flat color makes any
  triangulation of the same loop look identical.
- **Carried through topology ops that duplicate/split/reshape an edge** (a flat `stops` array to
  clone, nothing to transform since there's no stored axis): `duplicate_layer`,
  `commit_duplicate_scaled`, `mirror_shape` (the `mirror_edge` lambda), `ClipboardOps.paste_selection`,
  `insert_vertex_on_edge` (both halves get an independent clone), `dissolve_vertex` (the merged edge),
  and — reversing the first attempt's own exclusion, since there's no shape-wide axis left to break —
  `convert_shape_to_lines` now carries it too.
- **Flat always replaces gradient**: every site that writes a literal flat `e.stroke` also clears
  `e.gradient` — `PaintApply.apply_flat`'s edge branch (flat-color edge painting via the Paint column
  pre-dates this feature and still exists, so this guard still matters), `TopologyOps
  .apply_outline_style`'s flat branch, `clear_outline`.
- **SVG export: one `<linearGradient>` per gradient EDGE, never deduped per shape** — unlike faces
  (and unlike the first attempt's own per-shape dedup), each edge has its own independent axis, so
  there's nothing to share: `SvgExporter._edge_gradient_defs` walks every edge across all visible
  layers, emitting `"gradE<eid>"` per gradient edge, as a SECOND, independent `<defs>` block (multiple
  `<defs>` are valid SVG) — zero changes to the existing face `_gradient_defs`/`_gradient_def_svg`
  code path. `_stroke_attr(e, grad_id)` is threaded through all 4 stroke-emitting call sites
  (`_edge_svg`'s two inline branches, `_sketchy_edge_svg`, `_ribbon_edge_svg`→`_polyline_stroke_svg`):
  a non-empty `grad_id` emits `stroke="url(#...)"` (no `stroke-opacity`, mirroring how a gradient
  `fill` omits `fill-opacity`), else the plain flat `stroke`/`stroke-opacity` pair unchanged.
- **Round-cap coloring is a fixed LOCAL frame (`anchor`+`tangent`), never a whole-centerline search
  (2026-08-15)** — a cap point sits entirely outside the centerline's own span, so on a curved edge
  whose bend radius is comparable to the cap's own radius, `_cross_track_t`'s nearest-point search
  could flip onto an EARLIER segment of the same edge's bend partway across the fan, showing as a
  hard-edged wedge cut into the cap instead of a smooth curve. `CanvasView._cap_gradient_colors`
  (new) colors every cap point directly against `StrokeRibbon.build_strip`'s new
  `"end_tangent"`/`"start_tangent"` keys instead of searching. Batched into one
  `canvas_item_add_triangle_array` draw call (same seam-avoidance fix as the FACE-gradient clip
  regions) and `StrokeRibbon._cap_steps(half)` (radius-scaled step count) were both also applied —
  real fixes, but neither was the actual root cause; see `DEVLOG.md` 2026-08-15 for the full
  three-pass writeup.
- **"Fade corners" — an optional extra length-wise fade at a Butt cap's bare sharp corners, reusing
  the SAME gradient stops, requested 2026-08-15.** A Butt cap has no cap-fan geometry at all
  (ROUND/SQUARE already get their own end treatment via the cap fan, see the round-cap entry above),
  so its two corners otherwise show no variation along the edge's length whatsoever — just whichever
  cross-track color sits at that rail. `EdgeGradient.tip_fade: bool` (default false, `documents
  /edge_gradient.gd`) blends the normal cross-track color toward the gradient's own FIRST stop the
  closer a point sits (straight-line, see below) to whichever of the edge's two endpoint VERTICES is
  nearer, fully faded within `CanvasView.TIP_FADE_WIDTH_RATIO * width_px` (half the stroke's
  on-screen width, chosen to match the SQUARE cap's own extension distance — no separate authored
  distance field) of it; beyond that radius it's the untouched normal band — a genuine circular glow
  centered on each corner, not a length-wise-only fade. Per-point color math lives in `CanvasView
  ._edge_gradient_colors` (a blend against `_dist_to_nearest_corner`) — but that alone isn't
  sufficient, see the two geometry/metric fixes immediately below.
  - **Needs a genuine intermediate vertex at the fade boundary, or it paints the WHOLE stroke the tip
    color (real bug, reported same day the feature shipped).** A straight (or otherwise coarsely-
    sampled) edge's ribbon only has rows at its actual polyline vertices — for a plain 2-point line
    that's just the two endpoints, both of which `_edge_gradient_colors` correctly colors fully
    toward the tip color (both really do sit at arc-length 0 from an end). But the GPU then linearly
    interpolates vertex color across the ENTIRE quad between those two all-tip-colored rows, not just
    near them — so the whole stroke turned solid white the instant tip_fade was checked on a short,
    wide "sample line" test shape (length only ~4x its own width) the user tried it on first. Fixed
    by `CanvasView._subdivide_for_tip_fade(pts, d)` (called from `_draw_ribbon_edge` right before
    `StrokeRibbon.build_strip`, only when `gradient.tip_fade`): inserts one real vertex at arc-length
    `d` from EACH end (`_insert_at_arc_length`, a no-op within 0.01px of an already-existing vertex)
    so the GPU's interpolation stays confined to the fade region itself, leaving the rest of the
    ribbon's own rows — and therefore the whole normal cross-track band between them — untouched.
    Correctly handles a short edge where the two fade regions overlap (both inserts still land at
    their own correct arc-length position, in sorted order, regardless of which was computed first).
  - **A single boundary vertex per end wasn't enough either — it fixed the solid-white bug but the
    fade itself still read as a sharp diagonal facet, not a smooth blend (reported same day, third
    round).** One quad spanning the WHOLE fade region only gives the GPU 2 rows to interpolate
    between, so its (correctly linear) color ramp renders as one flat-shaded diagonal cut — the exact
    same "too coarse a fan/quad" class of bug already fixed for round caps via `_cap_steps`.
    `CanvasView._tip_fade_steps(d)` scales the subdivision count with the fade region's own on-screen
    length (same "~3px per step" density reasoning, clamped `[2, 24]`), and `_subdivide_for_tip_fade`
    now inserts that many intermediate points per end instead of just one, so the ramp is approximated
    by several small quads instead of one big one.
  - **Straight-line (Euclidean) distance to the corner VERTEX, not arc-length along the centerline
    (reported same day, fourth round — the "witch hat" bug).** The original blend measured how far a
    point sat along the edge's LENGTH from the nearest end (`_dist_to_nearest_end`, a nearest-segment
    search) — but that gives every point at a given length position the exact SAME blend factor
    regardless of its cross-track (width) offset, so the fade's iso-color contours were flat
    horizontal bands meeting the centerline's own steeper blend at a sharp vertical ridge: reported as
    looking like a sharp-cornered "witch hat" (one vertical + two horizontal peaks) instead of a soft
    round glow. Replaced with `_dist_to_nearest_corner(p, centerline)` — a plain
    `minf(p.distance_to(centerline[0]), p.distance_to(centerline[-1]))`, no segment search needed at
    all — which varies smoothly in every direction from the vertex at once, producing genuinely
    circular contours. Concrete consequence: a rail point sitting at the SAME arc-length as the
    corner (i.e. the very first row) is no longer automatically fully faded — `TIP_FADE_WIDTH_RATIO`
    being exactly half the stroke's width means that rail point sits precisely on the glow's own
    edge, unfaded, while only the dead-center point right at the vertex is fully faded — the corner
    now reads as a soft dome bulging out from the centerline, not a flat-topped wedge.
  - **Only meaningful when the edge's `cap` is Butt — enforced once, at the authoring choke point,
    never re-checked at render time.** `RawStrokeEditSession._apply` (`eg.tip_fade = fields
    .get("gradient_tip_fade", false) and fields["cap"] == StrokeRibbon.Cap.BUTT`) and `TopologyOps
    .apply_outline_style` (`style.gradient_tip_fade and style.cap == StrokeRibbon.Cap.BUTT`) are the
    two places any code ever WRITES a gradient onto an edge, so gating there means a stale `true`
    left over from a since-changed cap can never actually reach the document — `CanvasView` just
    trusts `eg.tip_fade` outright, same "resolved-cache, single choke point" idiom `e.stroke`'s own
    resync already uses.
  - **UI: a "Fade corners" `CheckButton` inside the Gradient section's own content** (`ColorEditPopup
    ._tip_fade_check`), visible only while the section is open AND the current cap button is Butt
    (`_refresh_tip_fade_visibility`, re-run on every cap toggle and every gradient on/off toggle) —
    ROUND/SQUARE hide it outright rather than showing a control that would silently do nothing.
    `gradient_tip_fade_previewed(on: bool)` is a new signal alongside `gradient_previewed`, wired the
    same live-preview way in `LineToolController`; `outline_committed`/`segment_committed` both grew
    a trailing `gradient_tip_fade: bool` param.
  - **OutlineStyle templates carry the matching `gradient_tip_fade` field** (mirrors `gradient_stops`
    exactly — omitted from JSON when false, no `FORMAT_VERSION` significance of its own since it
    piggybacks on the same v40 bump below) so "Set Outline"/"Copy Outline Style" round-trip it like
    every other stroke field; `OutlineStylesController` has no live-preview wiring at all (templates
    were never live-linked to edges, see "Outline styles" in CLAUDE.md), so it only needed its two
    seed/commit call sites updated, not a preview handler.
  - **Known gap, not fixed here: SVG export doesn't represent this at all.** `SvgExporter`'s stroke
    gradients are a single native `<linearGradient>` along the edge's own fixed perpendicular axis
    (see `_edge_gradient_defs` above) — there's no length-wise dimension in that primitive to fade
    across, and building one (a second gradient/mask per corner, or an approximating mesh) was out of
    scope for what was asked. Canvas-only, same category as Atlas Export's pre-existing "edge strokes
    aren't in the SDF bake at all" gap noted below.
  - `AssetDocument.FORMAT_VERSION` bumped to 40 for `EdgeGradient.tip_fade` — an old file has no
    `"tip_fade"`/`"gradient_tip_fade"` key on any edge/style, falling back to false/no fade, no
    migration needed.
- **Every gradient edge needs the ribbon path — `CanvasView._edge_needs_ribbon` now also returns
  true whenever `e.gradient != null`, regardless of cap/join/dash/line-count (2026-08-15).** The
  axis bands ACROSS the stroke's width, and only ribbon geometry has width to band across —
  `draw_line`/`draw_polyline_colors` (the fast path a plain Butt-cap/Miter-join/no-dash/single-line
  edge used to take) only ever vary color along a polyline's LENGTH, so a gradient edge in that combo
  rendered as one flat fill (whatever stop sits at the gradient's own midpoint) instead of a band.
  See `DEVLOG.md` 2026-08-15 (3).
- **A gradient's cap fan skips itself at a shared "interior chain joint" vertex, not just a true free
  end (2026-08-15, prompted by "Merge Lines" welding two lines and leaving a visible bump).**
  `StrokeRibbon`'s own header comment already says two separate `EdgeData` records meeting at a
  shared vertex are never fused into one ribbon — each independently draws its OWN cap fan at ITS
  end, including at a shared vertex. Invisible for a flat color (two overlapping same-color
  semicircles, a geometric no-op), but not for a gradient: `_append_gradient_cap`'s fan is colored in
  its own LOCAL radial frame (`_cap_gradient_colors`, see the round-cap entry above), so two
  independently-shaded fans overlapping at the joint produce a distinct radial highlight — reads
  exactly as a shaded ball sitting on the joint. `StrokeRibbon.build_strip`/`build_polygon` gained
  optional `start_cap_override`/`end_cap_override` params (default -1 = "use `cap`", every existing
  call site unaffected); `CanvasView._joint_cap_overrides(e, eid)` downgrades whichever end of a
  STANDALONE edge (`TopologyOps.is_standalone_edge`) sits on a vertex touched by exactly one OTHER
  standalone edge on the same layer — an unambiguous mid-chain joint — to `Cap.BUTT`, leaving a true
  free end (degree 1) or a branch point (3+, no single continuation direction to flush against)
  untouched; a face's boundary edge is never standalone, so its corners (a deliberate join, see the
  `join` field) are untouched too. Applies to any interior joint, not just a freshly-merged one — an
  ordinary multi-segment line already had this same latent bug, just invisible until gradient-
  painted. `_draw_ribbon_edge` only applies the override to the true first/last dash sub-segment — an
  interior dash gap's own ends stay `e.cap` regardless, they're real free ends. See `DEVLOG.md`
  2026-08-15 (9).
- **A joint's CONCAVE-side overlap is smoothly blended, not left as a hard "one edge wins" cut
  (2026-08-15, four attempts — see `DEVLOG.md` 2026-08-15 (11)-(14), (16), (17), (18) for the full
  saga).** The convex/gap side of a bend is a genuine geometric gap, filled by a real fan
  (`StrokeRibbon.join_bridge`, see the entry above) — the concave side isn't a gap at all, it's
  covered by BOTH edges' own ribbon bodies at once, each coloring it from its own unrelated local
  frame; painter's-algorithm "whichever draws last wins" is invisible for flat color but a hard,
  straight-edged cut for a gradient. Three closed-form attempts at finding "the correct trim corner"
  (a parallelogram shortcut, then a real bisector-line intersection) each looked right on hand-built
  90-degree test cases and each broke differently on a real shallow-angle asset — a corner formula is
  fragile exactly where the two rail normals nearly coincide. The fix that actually held up (verified
  against a real GPU-rendered probe, not just unit tests, after the first re-attempt this same session
  reused the old "single concave-side half-quad" framing and rendered a spurious black triangle
  displaced down the strip's own body): `CanvasView._append_joint_concave_blend` builds each edge's
  own FULL-width local ribbon rectangle near the joint (`_full_ribbon_quad`, both rails, not one
  side), finds the TRUE overlap via `Geometry2D.intersect_polygons` (exact clipping, correct at any
  angle, nothing that can blow up), and colors every point in it as a blend of both edges' own local
  colors (`_edge_local_point_color`, the cap-coloring local-frame formula applied to an arbitrary
  point) weighted by "how deep inside each edge's own body" containment — 1.0 at that edge's own
  centerline, fading linearly to 0.0 at EITHER of its own two rails — rather than distance to one
  fixed rail line, so it stays continuous with whichever edge is the only one still drawing there at
  every edge of the region, not just one side of it. Flat color is gated out entirely (still an
  invisible no-op, nothing to smooth).
- **Atlas Export is untouched, and this feature has NO effect on it** — `AtlasExportCoordinator` does
  not reuse `CanvasView` or `SvgExporter` at all; it bakes only `FaceBoundarySampler.polygons`/
  `.fill_colors` through `PolygonSdf`. Per `.claude/docs/PREVIEW_CRISP_EDGES.md`'s own "v1 scope"
  section, **edge strokes — flat or gradient — are not part of the SDF/color-atlas bake today**, a
  pre-existing, documented gap (`../../TODO.md`) this feature doesn't touch.

## File map

Data (`documents/`):
- `FaceGradient` — linear/radial, N-stop `Stop{offset,color}` list, absolute fractional grid-space
  `p0`/`p1` axis points, `to_gradient()`/`uv_for()`/`handle_points()`/`next_stop_offset()` (largest-
  gap midpoint, used by the panel's "+" button; the largest-gap-midpoint LOGIC itself is
  `next_stop_offset_for(stops)`, a static factored out so `EdgeGradient` can reuse it without
  duplicating the loop). `FaceData.gradient` (nullable). `clip_linear_regions`
  (2026-08-10) — Sutherland-Hodgman clip of a boundary polygon at this LINEAR gradient's `t=0`/`t=1`
  lines, see the bug writeup above; `raw_axis_t` is `axis_t` without the clamp, needed by the clip.
- `EdgeGradient` (2026-08-13, redesigned 2026-08-14) — linear-only, NO stored axis (see "Edge stroke
  gradients" above) — just `stops: Array[FaceGradient.Stop]`, `clone()`/`to_gradient()`/
  `next_stop_offset()`/`to_json()`/`from_json()`. `EdgeData.gradient` (nullable) and
  `EdgeData.gradient_axis(pa, pb)` (the actual axis math, per-edge perpendicular-to-tangent-at-
  midpoint, see above) + private `_midpoint`/`_tangent_at_mid` helpers. `EdgeStore.set_gradient`/
  `clear_gradient`/`has_gradient` mirror `FaceStore`'s own trio exactly (including the
  resolved-cache `stroke` resync on `set_gradient`). `OutlineStyle.gradient_stops` (2026-08-14) —
  a named template's own optional gradient, applied per-edge on `TopologyOps.apply_outline_style`.

Feature (`features/`):
- `GradientEditSession` — live preview/commit/cancel shape (mirrors `RecolorSession`), only ever
  touches `kind`/`stops`, never axis geometry — driven by both the panel's discrete stop/kind edits
  now (previously just its single-stop-color popup use).
- `RawStrokeEditSession` (2026-08-14) — the actual edge-gradient write path (see "Edge stroke
  gradients" above): folds a `"gradient_stops"` field directly into its existing snapshot/apply/
  restore, no separate session class needed. (An earlier `EdgeGradientEditSession` class, modeled on
  a Paint-column-driven design, was deleted outright when that design was rejected.)
- `GradientBaker` — per-face-id-cached `GradientTexture2D` (`get_texture`, actual face fill), plus
  `get_preview_texture` (per-kind-cached, forced fill mode) now genuinely used by `GradientPanel`'s
  bar strip.
- `Picker.nearest_gradient_handle` — scoped to one face, for `GradientHandleTool`'s on-canvas
  axis-handle grab only; the stop/axis-line hit-testing siblings it used to have were removed with
  on-canvas stop editing.
- `GradientHandleTool` (`features/gradient_handle_tool.gd`, renamed from `PaintTool` 2026-08-12) —
  owns ONLY the on-canvas p0/p1 axis-handle drag + target-locking (`gradient_target_changed`, for the
  shell to drive `GradientPanel`); `Id.PAINT`/`Id.PATTERN` were removed from `ToolController.Id`
  entirely the same day, `Id.GRADIENT` is its sole activation path. A face actually BECOMES a
  gradient via `PaintApply.apply_gradient` (`features/paint_apply.gd`) instead — a one-shot "Set to
  Gradient" action over the current selection (fresh bbox-fit default per face, or same-kind restyle
  keeping existing axis geometry), not a canvas click; `editor_shell` auto-activates
  `Id.GRADIENT` whenever the sole selected face's own `paint_kind()` is GRADIENT, so handles still
  appear without an extra step. See CLAUDE.md's "Paint column" standing decision.
- **15° angle snap (2026-08-12)** — `ViewOptionsPanel`'s 6th toggle (`Option.GRADIENT_ANGLE_SNAP`,
  default ON, `SettingsKeys.UI_VIEW_GRADIENT_ANGLE_SNAP`/`DEFAULT_VIEW_GRADIENT_ANGLE_SNAP`) mirrors
  its value onto `ToolContext.gradient_angle_snap` (also default `true`); `GradientHandleTool
  ._drag_handle()` checks it right before committing the drag, and — only when the dragged handle is
  `p1` (idx 1, direction/radius; `p0`/idx 0 is a pivot with no angle so it's never snapped) — rounds
  `p1`'s angle around `p0` to the nearest 15° via `_snap_to_angle`, preserving the exact radius. Lives
  in `ViewOptionsPanel` (a plain canvas-overlay toggle), not `SettingsDialog`, unlike the closest
  precedent (`ToolContext.curve_snap`, which rounds a dragged curve handle to the grid and defaults
  OFF) — this snaps angle rather than grid position, and per the user's explicit ask sits in the
  top-right canvas panel instead.

UI (`ui/`):
- `ToolBar` — the Gradient action lives in `PaintPanel` now (`Btn.GRADIENT`/`Glyph.GRADIENT`,
  default key `Ctrl+G`), a momentary "Set to Gradient" trigger (no `ButtonGroup`, see CLAUDE.md's
  Paint column standing decision) rather than a tool-switch button — type (Linear/Radial) is chosen
  in `GradientPanel`'s dropdown, not by which button was pressed.
- `CanvasView.set_gradient_baker` wires a `GradientBaker` so a RADIAL-gradient face draws its
  `GradientTexture2D` pattern instead of a flat fill, mutually exclusive with the marker-texture path
  — gradient wins if both are somehow set; draggable axis-handle-only overlay via
  `set_gradient_handles`/`clear_gradient_handles`, drawn by `_draw_gradient_handles` (axis line +
  RADIAL guide arc + p0/p1 handle shapes — no stop markers anymore). `_draw_face_fill` routes a
  LINEAR gradient through `_draw_linear_gradient_fill` instead (2026-08-10, see the bug writeup
  above) — clips + triangulates + submits one `RenderingServer.canvas_item_add_triangle_array` call
  with per-vertex color, no `GradientBaker` involved; RADIAL is unchanged.
- `GradientPanel` (new) — the floating stop/type editor described in the Standing decision above.
  Inner `_GradientBar` class is the draggable preview strip. `set_kind_editable(bool)` (2026-08-13)
  hides the Linear/Radial dropdown entirely for an edge target — everything else unchanged.
- `ColorEditPopup`'s plain `edit(color)` mode is still used for plain face/edge flat recolor (via
  `RecolorSession`). `edit_segment()`/`edit_outline()` (`LineToolController`/`OutlineStylesController`'s
  own popup instances) gained the embedded Gradient section (2026-08-14) — see "Edge stroke
  gradients" above; this is the only place edge/line stroke gradients are authored.
- `CanvasView._edge_gradient_colors`/`_cross_track_t` (2026-08-14, reversed same day from an initial
  fixed-axis-projection version that smeared on strongly bowed edges) — local nearest-centerline
  cross-track color resolution backing edge gradients, see "Edge stroke gradients" above; no
  on-canvas handle overlay exists for edges (nothing draggable). `EdgeData.gradient_axis` is used by
  `SvgExporter` only now, not `CanvasView`.

## Related precedent this feature departs from

- `TEXTURES.md` / `OUTLINE_STYLES.md` — both are shared, game-wide, id-linked libraries; Gradients
  deliberately isn't one (see Standing decision above for why).
