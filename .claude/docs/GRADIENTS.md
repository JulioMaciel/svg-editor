# Gradient fills — per-face inline `FaceGradient`, Figma-style on-canvas editing

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture map
and Standing decisions sections).

## What it is

Faces-only (v1) linear/radial gradients, stored inline on `FaceData.gradient` (nullable) rather
than a shared named library like Textures/Outline styles — a gradient's geometry is inherently
per-shape, so there's nothing to usefully share across faces. Painting is its own dedicated pair
of toolbar tools (**Gradient Linear** / **Gradient Radial**, both routed through the same
`PaintTool` instance flat-color Paint uses) and, once a face has a gradient, `PaintTool` owns its
entire on-canvas interaction Figma-style — dragging the axis handles, dragging/inserting/removing
stops directly on the canvas — there is no popup stop-list editor. Rendered natively via
`GradientTexture2D` (`GradientBaker`), and exported as a real SVG `<linearGradient>`/
`<radialGradient>`.

## Standing decision

**Gradient fills = per-face inline `FaceGradient`, no shared library — unlike Outline styles/
Texturized colors.** Faces-only (v1); geometry is inherently per-shape, so there's nothing to
usefully share across faces the way a named `OutlineStyle`/`TextureRecipe` is (edge-stroke
gradients deferred, see `../../TODO.md`). Mirrors how flat-color paint already works — the toolbar's
swatch is just "current color," no named-swatch list — rather than the game-wide-library pattern.
**No remembered template — every gradient paint is always [current color → solid black]**
(reversed 2026-07-23, see `../../DEVLOG.md`; was previously a live "paint next" template synced
from whatever stops the user last touched on-canvas, persisted across restarts, with preview
swatches on the toolbar). `PaintTool._paint_gradient` builds `[Stop(0.0, ctx.color), Stop(1.0,
Color.BLACK)]` fresh on every single paint — the exact same `ctx.color` the color bar shows (see
`../../CLAUDE.md`'s `ColorBar` entry), so a gradient paint can never drift from what the color bar
displays, and there is nothing gradient-specific to show on that bar at all. Manual on-canvas stop
edits (drag/insert/remove/recolor) still work exactly as before and stay live on that one face —
they just no longer feed back into what the *next* gradient paint starts from, anywhere:
`ToolContext.sync_gradient_template`/`gradient_template_changed` and the `UI_GRADIENT_TEMPLATE`
Settings key are gone outright, not deprecated. The only thing still tracked is **which kind**
(Linear/Radial) the brush paints next — `ToolContext.gradient_kind`, an `int`, set by whichever of
the two toolbar buttons was last pressed, persisted via `SettingsKeys.UI_GRADIENT_KIND` (an `int`,
not a whole gradient) so the GG-double-tap/keyboard jump still lands on whichever kind was last
used rather than always resetting to Linear. `p0`/`p1`
are **absolute** fractional grid-space points (like `ReferenceImage.rect` — "a guide, not art
geometry"), not vertex-relative offsets like `EdgeData.cp1`/`cp2`: a fill gradient's axis has no
natural anchor vertex, so dragging the face's vertices does not re-fit it (Illustrator-like).
Rendered via a native `Gradient`/`GradientTexture2D` (`GradientBaker`, cached by content hash) —
no shader/SubViewport bake pipeline needed, unlike Texturized colors' procedural recipes (see
`TEXTURES.md`), since `GradientTexture2D` builds its own N-stop image natively.
`FaceGradient.uv_for`'s RADIAL branch preserves the full 2D offset direction from `p0` (not just
distance) — a genuine affine function of world position within the radius, which `CanvasView`'s
per-vertex-only UV computation (fed to `draw_colored_polygon`, which linearly interpolates across
triangle interiors) reconstructs *exactly* everywhere, letting the GPU's per-pixel sample of the
already-correct 2D radially-symmetric baked texture show a real circular falloff. A first cut
collapsed direction to a fixed ray (only distance, like `axis_t` — a genuinely 1D concept used for
scalar stop placement, unaffected by this): nonlinear, so per-vertex interpolation reconstructed
it only at the vertices themselves, and since the default radius (half the bbox width) is smaller
than most shapes' corner distance, every vertex clamped to the same outer-stop color — a radial
gradient rendered as a flat fill with no visible center at all. Exported as a real SVG
`<linearGradient>`/`<radialGradient>` in one `<defs>` block + `fill="url(#gradN)"`
(`SvgExporter._gradient_defs`, omitted entirely with no gradients) — **not** the marker-color +
shared-shader trick, since (unlike procedural noise patterns) a gradient is natively expressible
in the SVG spec, and Godot's thorvg importer rasterizes `<linearGradient>`/`<radialGradient>`
correctly at game asset import time. **All of a gradient face's editing is `PaintTool`'s job, not
a 6th `EditTool` mode** — a gradient axis/stops are a paint concern (same category as flat fill,
already entirely outside `EditTool`), Figma-style direct manipulation instead of a popup stop-list
editor (reversed a first-cut popup-based design this same day — see `../../DEVLOG.md`). Gradient painting
is its own dedicated pair of **Gradient Linear**/**Gradient Radial** toolbar tools (default keys
`U`/`Shift+U`), separate from flat **Paint** — both buttons route to the same shared `PaintTool`
instance (`ToolController.Id.PAINT`/`.GRADIENT` force
`ctx.paint_mode` on every switch), and all gradient handle/stop interaction is gated on that mode:
the flat tool never shows or grabs a gradient face's handles, even one it's hovering/clicking,
full stop. Both hide shape vertices like Face edit-mode already does (`editor_shell._refresh_tool_ui`'s
`hide_vertices` check, broadened from Face-mode-only) — painting was showing them, which read as a
topology-editing affordance neither tool actually offers. `activate()` shows handles immediately on switching to the Gradient tool over an
already-selected gradient face, without waiting for a hover event. Dragging the `p0`/`p1` axis
handle repositions the whole axis (mirrors `EditTool`'s Curve-mode handle state) — `p0` (origin)
draws as a circle, `p1` (direction+radius) as a square, mirroring how Figma's own on-canvas
gradient handles differentiate the two roles; dragging an existing stop marker (drawn as a
diamond, the nearest one to the cursor gets an accent outline as a hover cue) changes its offset
along the axis; clicking a stop with **no** drag, or middle-clicking it (`EditorShell
._on_canvas_middle_clicked` hit-testing the stop directly, tool-independent — see `../../CLAUDE.md`
"Color popup = middle-click"), emits `PaintTool.stop_color_edit_requested`/routes straight to
`_begin_stop_color_edit` for the shell to open a `ColorEditPopup.edit` popup anchored at the
click for just that one stop's RGBA (routed through
`GradientEditSession`, mirroring `RecolorSession`'s live-preview/commit/cancel shape, but touching
only that stop's color — axis geometry is never part of a popup session); clicking empty space on
the axis line inserts a stop there (color interpolated via `Gradient.sample(t)`) and immediately
starts dragging it, one undo
step regardless of further movement, mirroring `EditTool`'s Vertex-mode "press edge → insert
vertex, drag it" gesture; right-click a stop marker removes it (mirrors right-click-dissolve-
vertex/right-click-straighten-curve elsewhere in this app), no-op below 2 stops. Grabbing a stop
vs. the axis handle vs. "empty space" is disambiguated by `Picker.nearest_gradient_stop`/
`nearest_gradient_handle`/`gradient_axis_hit` (all scoped to one face) — a stop's screen position
is nudged `Picker.GRADIENT_STOP_OFFSET_PX` (20px) perpendicular off the raw axis line
(`gradient_stop_screen_points`) so a stop sitting at the common default offset 0.0/1.0 never
hit-test-collides with the `p0`/`p1` handle, which would otherwise be permanently ungrabbable —
this offset must stay comfortably bigger than `CanvasView.GRADIENT_PICK_TOL` (14px, gradient
interactions get their own more generous tolerance than the shared `PICK_TOL` since handles were
too fiddly to land a click on), or the nudged stop's own hit-test circle reaches back and
swallows clicks meant for the raw axis point. Click-vs-drag on a stop is told apart the same way
`EditTool` tells a plain click from a vertex move (comparing the press cell to the current cell)
rather than a pixel-distance threshold, since `CanvasView`'s `pointer_dragged` fires on every
motion event, not gated on the cell changing. There's no popup for picking the starting stops
either — every gradient paint starts from current-color→black and gets customized on-canvas
per-face afterward; kind selection is just clicking the Linear or Radial toolbar button — which
brush is active is the Paint/Gradient toolbar buttons' job.
`FaceStore.set_fill` clears any gradient it overwrites — flat paint always fully replaces one.

**Not mirrored by Mirror mode**: `mirror_across_axis` only ever copies a face's flat `fill` to its
slave twin, so a gradient's on-canvas handles stay purely master-side — see `../../CLAUDE.md`
"Mirror mode" (candidate follow-up, see `../../TODO.md`).

## File map

Data (`documents/`):
- `FaceGradient` — linear/radial, N-stop `Stop{offset,color}` list, absolute fractional grid-space
  `p0`/`p1` axis points, `to_gradient()`/`uv_for()`/`handle_points()`. `FaceData.gradient`
  (nullable).

Feature (`features/`):
- `GradientEditSession` — live preview/commit/cancel shape (mirrors `RecolorSession`), but only
  ever asked to change one stop's color at a time, since add/remove/move-offset all happen
  directly on-canvas.
- `GradientBaker` — per-face-id-cached `GradientTexture2D`, native linear/radial fill — no shader/
  SubViewport bake needed, unlike `TextureBaker`.
- `Picker.nearest_gradient_handle`/`nearest_gradient_stop`/`gradient_axis_hit` — scoped to one
  face, for `PaintTool`'s on-canvas gradient editing (see Standing decision above for the offset/
  tolerance tuning).
- `PaintTool` — one shared instance backs both `Id.PAINT` (flat) and `Id.GRADIENT`; `ctx.paint_mode`
  (forced by `ToolController.set_active` on every switch) picks which behavior applies. In
  `GRADIENT` mode it paints a `FaceGradient` (fresh bbox-fit default, or same-kind restyle keeping
  existing geometry) and owns a gradient face's entire on-canvas interaction (see Standing decision
  above for the full gesture list).

UI (`ui/`):
- `ToolBar` — two Gradient buttons, **Linear** (default key `U`) and **Radial** (default key
  `Shift+U`) — distinct `Btn`/`Glyph` pairs (`GRADIENT_LINEAR`/`GRADIENT_RADIAL`), both routed to
  the same shared `PaintTool` instance via `ToolController.Id.GRADIENT`
  (`editor_shell._on_toolbar` also sets `ctx.gradient_kind` from which of the two was pressed;
  `_current_btn`/`_gradient_btn_for_kind` reflect it back for the pressed-button highlight and the
  GG/keyboard jump). No preview swatch on either button — see `../../CLAUDE.md`'s `ColorBar` entry
  for why gradients carry no state there at all.
- `CanvasView.set_gradient_baker` wires a `GradientBaker` so a face with `gradient != null` draws
  its `GradientTexture2D` pattern instead of a flat fill, mutually exclusive with the marker-
  texture path — gradient wins if both are somehow set; draggable axis-handle overlay via
  `set_gradient_handles`/`clear_gradient_handles`, drawn by `_draw_gradient_handles`.
- `ColorEditPopup`'s plain `edit(color)` mode (the same one `RecolorSession` uses) is reused,
  unmodified, to edit a single gradient stop's color — opened via `PaintTool
  .stop_color_edit_requested`, routed through `GradientEditSession` by the shell; there's no third
  popup mode for gradients, since add/remove/move-offset all live on-canvas.

## Related precedent this feature departs from

- `TEXTURES.md` / `OUTLINE_STYLES.md` — both are shared, game-wide, id-linked libraries; Gradients
  deliberately isn't one (see Standing decision above for why).
