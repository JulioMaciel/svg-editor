# Gradient fills — per-face inline `FaceGradient`, axis on-canvas + a Figma-style panel embedded in the Paint column

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections).

## What it is

Faces-only gradients, stored inline on `FaceData.gradient` (nullable) rather
than a shared named library like Textures — a gradient's geometry is inherently
per-shape, so there's nothing to usefully share across faces. A face becomes a gradient via the Paint
column's one-shot **"Set to Gradient"** action (`PaintApply.apply_gradient`, applied to the current
selection — see CLAUDE.md's "Paint column" standing decision, 2026-08-12); once it has one,
on-canvas interaction is narrowed to just dragging the p0/p1 axis handles (`GradientHandleTool`,
auto-activated whenever the sole selected face is a gradient) — everything
else (type, stops, per-stop color/offset, add/remove, reverse) is edited in a `GradientPanel`
embedded in the Paint column, contextually visible while a gradient face is targeted. Rendered natively via
`GradientTexture2D` (`GradientBaker`), and exported as a real SVG `<linearGradient>`/
`<radialGradient>`.

**Edges never had their own gradients — the one attempt (`EdgeGradient`, 2026-08-13/14) was removed
outright 2026-08-18 alongside the rest of the Outline styles / edge-stroke-rendering system**, see
`documents/asset_document.gd`'s `FORMAT_VERSION` 41 history comment for the full removal record. An
edge has no visual of its own at all now (no stroke, so nothing to gradient) — this doc covers only
`FaceGradient` fill gradients, unaffected by that removal. (A grid *face* CAN paint a real stroke
again since, and a standalone open path — a Line — since one feature later; neither is edge-owned,
see `.claude/docs/STROKES.md`/`LINES.md`.)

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

**Gradient fills = per-face inline `FaceGradient`, no shared library — unlike
Texturized colors.** Faces-only; geometry is inherently per-shape, so there's nothing to
usefully share across faces the way a named `TextureRecipe` is. Mirrors how flat-color paint already works — the toolbar's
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
prior fully-on-canvas design (lazy undo, mirrors `EditTool`'s Curve-mode handle state).

**Handle angle snap** — `GradientSnapPanel` (bottom-left floating overlay, Gradient tool only)
holds one "Snap Handle Angle" checkbox controlling `ctx.gradient_angle_snap` (default on): while
dragging p1 (the direction/radius handle), its angle around p0 rounds to the nearest
`ctx.handle_angle_snap_deg` instead of the usual unconditional decimal-grid rounding — p0 itself is
never angle-snapped, it's the pivot, not a direction. The increment is adjustable via the
bottom-right Angle panel's second gauge (`ChainSelectAnglePanel.set_handle_angle_snap_deg`), shared
with `EditTool`'s own Curve-mode bend-handle angle snap (`ctx.curve_angle_snap`, CurveKindPanel) —
both round through the same `HandleAlign.snap_angle(origin, world, step_deg)` helper. See
`.claude/docs/CURVES.md`'s own "Handle angle snap" section for the full write-up; this checkbox was
originally a button in the top-right View Options panel (unrelated at a glance to the Gradient tool
it actually affects) and moved here alongside the tool it changes.

Stop markers no longer render or hit-test on the shape at all — `CanvasView._draw_gradient_handles`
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
   established "no shader for a problem geometry can solve" preference): `FaceGradient.clip_linear_regions(pts)` (Sutherland-Hodgman, world space)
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


## Bug: the Gradient panel came up blank over a gradient-tinted shape (2026-09-06)

Reported against an INNER_BORDER face: the shape was selected, the Paint column's "Use Gradient"
checkbox showed checked, and the panel below it showed the default "Linear" over an empty stop list
and a bare checkerboard bar. Kind-agnostic in the end — the seeding path never looked at the kind.

Root cause: **two different sources drove the two halves of the same panel.** The "Use Gradient"
checkbox and the panel's editing-enabled gate come from the SELECTION
(`_refresh_use_gradient_checkbox`, run on every selection and model change), but which face's stops
the panel actually shows came only from `GradientHandleTool.gradient_target_changed` — emitted from
`activate()` and `on_hover`, nowhere else. Two routine paths therefore enabled the panel without
ever seeding it:

1. **A canvas click on a gradient shape.** `EditTool.on_pressed` sets `ctx.selecting_for_move` right
   before arming a drag, and `_sync_paint_target_from_selection`'s auto-switch to the Gradient tool
   is deliberately suppressed while that's true (stealing the tool mid-press would silently cancel
   the move — see its own doc comment). No switch → no `activate()` → no emit → panel blank from
   boot until the user picked the Gradient tool by hand.
2. **Selecting a second gradient face with the tool already active.** The auto-switch is guarded on
   the tool not already being GRADIENT, and `GradientHandleTool.on_hover` early-returns once
   `CanvasView.gradient_handle_face_id() != -1` (its target is locked on purpose, so reaching for a
   handle outside the polygon can't drop tracking). The panel kept editing the previous face.

Fix: `editor_shell._sync_gradient_panel_target_from_selection()`, called at the tail of
`_sync_paint_target_from_selection`, makes **selection the primary source** of the panel's target —
sole selected face carrying a `gradient` → seed `_gradient_panel_face_id` + `set_gradient`. The
tool's own emit still covers hover-previewing an *unselected* gradient face, since this only runs on
a selection change. Two deliberate limits: it re-points `CanvasView.set_gradient_handles` only while
the Gradient tool is actually active (those handles are that tool's overlay; drawing them in
Shape/Vertex mode would be new clutter, not a fix), and it never CLEARS the target on a multi-select
or edge-only selection — same "sole selected face wins, otherwise keep what's there" rule
`GradientHandleTool._gradient_handle_target` already follows.
## File map

Data (`documents/`):
- `FaceGradient` — linear/radial, N-stop `Stop{offset,color}` list, absolute fractional grid-space
  `p0`/`p1` axis points, `to_gradient()`/`uv_for()`/`handle_points()`/`next_stop_offset()` (largest-
  gap midpoint, used by the panel's "+" button). `FaceData.gradient` (nullable). `clip_linear_regions`
  (2026-08-10) — Sutherland-Hodgman clip of a boundary polygon at this LINEAR gradient's `t=0`/`t=1`
  lines, see the bug writeup above; `raw_axis_t` is `axis_t` without the clamp, needed by the clip.

Feature (`features/`):
- `GradientEditSession` — live preview/commit/cancel shape (mirrors `RecolorSession`), only ever
  touches `kind`/`stops`, never axis geometry — driven by both the panel's discrete stop/kind edits
  now (previously just its single-stop-color popup use).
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
  precedent (the old `ToolContext.curve_snap`, a Settings-backed toggle that rounded a dragged curve
  handle to the whole grid and defaulted OFF — since retired outright; curve handles now round to
  the 0.1 decimal grid instead, switchable via CurveKindPanel's "Snap Handle Grid", while the
  gradient handle still rounds to it unconditionally, see `.claude/docs/CURVES.md`'s "Handle grid
  snap") — this snaps angle rather than grid position, and
  per the user's explicit ask sits in the top-right canvas panel instead.
- **Handle dim/solid + transparency checkboxes (2026-08-24)** — `_draw_gradient_handles` dims the
  axis line + both p0/p1 handles to a shared rest alpha (`CanvasView.GRADIENT_HANDLE_DIM_ALPHA`,
  0.2) that ramps to fully solid as the cursor nears either handle
  (`GRADIENT_HANDLE_APPROACH_RADIUS`, 40px; `_gradient_handle_approach_alpha`) — one shared value
  (`maxf` of both handles' own proximity) so approaching one end solidifies the whole axis, not just
  the nearer corner. `GradientPanel` adds two checkboxes below its header wired straight to
  `CanvasView`, both default OFF, persisted via `SettingsKeys.UI_GRADIENT_HANDLES_TRANSPARENT`/
  `UI_GRADIENT_HANDLES_TRANSPARENT_ON_APPROACH`: "Transparent handles"
  (`set_gradient_handles_fully_transparent`) drops rest alpha to 0.0 instead of 0.2; "Stay
  transparent on approach" (`set_gradient_handles_transparent_on_approach`) additionally disables
  the proximity ramp entirely, pinning the handles at rest alpha no matter how close the cursor
  gets. Same viewing-aid framing as the Layers panel's per-row preview alpha (CLAUDE.md) — app-only,
  never persisted into the document or exported.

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
  Inner `_GradientBar` class is the draggable preview strip.
- `ColorEditPopup`'s plain `edit(color)` mode now handles only the layer color-tag editor, see
  CLAUDE.md's `ColorEditPopup` architecture-map entry — plain face recolor moved to the middle-click
  eyedrop + selection-driven Flat-section live-recolor instead.

## Related precedent this feature departs from

- `TEXTURES.md` — a shared, game-wide, id-linked library; Gradients
  deliberately isn't one (see Standing decision above for why).
