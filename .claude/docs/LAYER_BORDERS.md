# Layer Borders — a generated, never-live-linked outline band around a whole layer's art

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

Right-click a layer or sub-layer row → **"Add Layer Border"**. The editor mints a real shape *in that
layer*: a band `width` px wide (1px white by default) wrapped around the union of every other
visible shape in the layer **family** (the layer plus its direct sub-layers), with real **Hole**
faces (`FaceData.hole_of`, see `HOLES.md`) exactly where the art is — so the band never paints
underneath the art, even translucent art.

After that the band is an **ordinary shape**. The user may drag its vertices, bend its edges,
repaint it, rename it. Its row's context menu offers three recipe actions instead of Add Border /
Add Hole / Open Path:

- **Update Border** — deletes every band of the layer and regenerates from the layer's recipe.
  Every hand edit (geometry *and* paint) is discarded. This is the only way the band ever follows
  the art: there is **no live link**.
- **Border Color…** — `ColorEditPopup` with live preview; commits as one undo step. Recolours the
  recipe and every band's fill. Geometry is untouched, so a hand-edited band survives a recolour.
- **Border Width…** — `LayerBorderWidthPopup` (SpinBox, px). A changed width regenerates the band
  (same as Update); an unchanged one is a no-op.

**The contrast with the per-shape Border** (`BORDER_SHAPES.md`): that one is derived and resynced
every tick (`resync_borders`), one per shape, locked vertex count. A Layer Border is generated once
and then left alone — the Hole precedent (`HOLES.md`: "a Border is derived, a Hole is authored")
applied to a whole layer. `border_of` is deliberately NOT reused: `resync_borders` re-runs
`place_behind(fid, border_of)` on every such face every tick.

## Data model

- `FaceData.layer_border: bool` — this face is its OWN layer's band. Sparse in JSON (written only
  when true). No `FORMAT_VERSION` bump — the `hole_of`/stroke precedent: an absent sparse field
  keeps every existing document byte-identical, so no content hash or export cache entry shifts.
- `LayerData.border_width_px: float = 1.0`, `LayerData.border_color: Color = WHITE` — the
  **recipe**, sparse (written only when non-default). It lives on the layer, not the bands, so
  Update genuinely overwrites a hand repaint too, and the settings outlive the band being deleted
  (re-adding it comes back with them).
- The band's holes are plain `hole_of` faces with alpha-0 fill — which is what makes
  `TopologyOps.cutting_holes_by_parent` count them, so the canvas bridged draw and the export
  `StrokeBoundarySampler` cut them with zero Layer-Border-specific code.
- A band far from the rest (two shapes further apart than 2w) comes out as several band faces, each
  its own top-level row, all flagged. The menu actions always act on the whole layer.

## Units and the 0.01 grid — the one exception to `snap_decimal`

Width is in **export pixels**: `px / AssetDocument.px_per_cell` = cells (`LayerBorder.width_cells`).
"Pixel" means the asset's own `px_per_cell` setting (also the SVG import/export scale) — NOT the
SDF atlas bake's texel density (`sdf_bake_dims`, 8 texels/cell capped at 256 on the longest side),
which the band never consults.
This project's assets run 8–16 px/cell, so 1px is 1/8–1/16 of a cell — finer than the 0.1 vertex
grid every other feature snaps to (`TopologyOps.snap_decimal`), which would crush a 1px band to 0 or
1.6px. So band rings snap to **0.01** (`LayerBorder.SNAP_PER_CELL`, `RingRefit.snap_point`). This is
the only vertex-placing feature allowed below 0.1. Off-grid vertices stay fully editable (EditTool
no longer locks them — see `edit_tool_test.gd`'s off-grid tests).

## Geometry — `features/layer_border.gd` (`LayerBorder`) + `features/region_bool.gd` (`RegionBool`)

`LayerBorder.plan(doc, layer_id, width_px = -1)` is **pure** and `apply(doc, layer_id, plan)`
commits it — ShapeSubtract's split, so the shell can refuse BEFORE `begin_change()`.

**Content** (`content_regions`): every face in `family()` that passes `is_content_face` (not
hidden, not any layer's band, not a hole, 3+ loop) as its sampled boundary with its own cutting
holes as holes; plus the resolved band of every face Stroke (`FaceStroke.resolve` — an
OUTSIDE/CENTER stroke reaches past the fill) and every Line (`FaceStroke.resolve_open`). A sub-layer
whose own `visible` flag is off is skipped; the target layer's own visibility is ignored. Curves are
sampled at `CONTENT_CURVE_STEPS` (48), not `FaceBoundarySampler.CURVE_STEPS` (12): at 12 the chord
sag (~0.01 cells) exceeds a 1px band's fit tolerance, and the band traces the chords instead of the
curve (and needs 5x the anchors to do it).

**The band**: `U = union(content)`, `O = union(grow(u, w) for u in U)`, `band = difference(O, U)`.
Growing each *merged* region (not each face) is what shrinks U's own holes correctly; the final union
fuses the bands of two shapes closer than 2w.

**`RegionBool`** exists because Godot's `Geometry2D` booleans take two single rings and can return
hole rings that can't be fed back in. Between steps each region is re-entered as a **keyhole**
(`SvgFlatten.bridged_polygon`) — the two bridge edges run opposite ways over identical points, so
they cancel under either fill rule wherever the bridge runs. Three things are easy to get wrong:

1. **Classification is by nesting depth** (`SvgFlatten.classify_rings(..., EVENODD)`), not
   `split_outers_and_holes`, which attaches a hole to the FIRST outer containing it — wrong for an
   inner band inside a donut's hole.
2. **Clipper output is not strictly simple.** When an input bridge crosses what ends up inside the
   result, the hole comes back spliced into the outer ring through a zero-width slit
   (`[A, B, <hole>, B, A, <outer>]`). `RegionBool.split_touching` cuts every ring at its repeated
   vertices before classifying; `LayerBorder._drop_collinear` then removes the split point left
   sitting on a straight side.
3. **`grow`** is the exact Minkowski sum: `offset_polygon(outer, +w, ROUND)` minus
   `offset_polygon(hole, -w, ROUND)` per hole, never an offset of a keyhole.

**Refit** (`_refit`): each ring is densified (`RingRefit.densify`, sides ≤ 4×tol), fitted at
`tol = clamp(w * 0.1, 0.001, RingRefit.DEFAULT_TOL)`, then anchors are snapped to 0.01 with the
rounding absorbed into the handles. Order matters and each step fixed a measured 1px wobble:
- **No snapping before the fit** (unlike `ShapeSubtract._normalize_ring`): pre-snap noise (±0.007)
  is as large as the tolerance, and the fitter chases it.
- **Densify first**: `BezierFit` samples a STRAIGHT source segment only at its two endpoints, so a
  flattened ring leaves the fit unconstrained mid-chord — it bulged ±0.03 cells between vertices.
- **Mint at the plan's own tolerance** (`RingRefit.mint_loop(..., straight_eps)`):
  `RingRefit.STRAIGHT_EPS` (0.02 cells) is a third of a 1px band.

Measured on a radius-3 circle at 16 px/cell: band edge 0.056–0.066 cells off the true curve
(target 0.0625), 11 anchors. `layer_border_test.gd::test_a_curved_shape_gets_an_even_curved_band`
pins it. Across every layer in the shipped library the worst plan took ~850ms (a 2k-vertex converted
SVG layer); typical layers take 1–20ms. Fine for an explicit action, far too slow for a live link.

## Apply — z-order and picking

`apply` deletes every old band (`TopologyOps.delete_shape`, its holes ride along), mints each region
with **fresh vertices** (`RingRefit.mint_loop`, never shared with the art), names the band
`"border"` via `dedupe_shape_sibling_name` and each hole via `dedupe_hole_sibling_name`, carries a
hidden band's hidden state over, then `send_to_back`s `[band1, its holes…, band2, …]` in reverse so
the lot sits behind every content face of the layer. Sub-layers always paint above their parent
(`LayerStore.add_sub_layer`), so a parent's band is behind the whole family.

The back is load-bearing, not cosmetic: `Picker.topmost_face` has no hole awareness, and a hole face
covers exactly the art's footprint — left in front, it would swallow every click meant for the art.

## UI

- `ui/layers_panel.gd`: layer menu `_MenuId.ADD_LAYER_BORDER` (only while `LayerBorder.has_border`
  is false, never on an instance layer, grid docs only) → `layer_border_add_requested(id)`. Band row
  menu `_ShapeMenuId.UPDATE_LAYER_BORDER`/`LAYER_BORDER_COLOR`/`LAYER_BORDER_WIDTH` →
  `layer_border_update_requested(seed_id)` / `layer_border_color_requested(seed_id, at)` /
  `layer_border_width_requested(seed_id, at)`; `_shape_ctx_pos` anchors the popups. A band row
  (`_ShapeRow.is_layer_border`) draws dim-italic like a Border/Hole row but stays a top-level,
  renameable, draggable row.
- `ui/layer_border_width_popup.gd` (`LayerBorderWidthPopup`): LayerOpacityPopup's shape with a
  SpinBox (0.25–32px, step 0.25). No live preview — a regenerate per keystroke is too heavy.
- `main/editor_shell.gd`: `_rebuild_layer_border` is the one path behind Add/Update/Width — plan,
  refuse with a flashed row warning (no undo step), else `begin_change` → `apply` → `end_change`
  and select the first band. Colour uses the rewind idiom (`RecolorSession.commit`), snapshotting
  fill AND gradient per band (`FaceStore.set_fill` drops a gradient). Both popups are disarmed in
  `_cancel_live_sessions` by clearing their layer id before `hide()` (both commit on a PENDING hide).

## Cascades

- `TopologyOps.duplicate_layer` copies the flag on each cloned face and the recipe onto the copy.
- `move_shape_to_layer`, `move_selection_to_layer` (only on a real layer change) and
  `merge_layer_down` clear the flag (`TopologyOps._clear_layer_border`) — a band on another layer
  outlines nothing there, and that layer's Update would otherwise silently delete it. Group/ungroup
  go through `move_shape_to_layer`.
- Clipboard paste already copies only specific fields, so a pasted band is a plain shape.

## Known gaps

- **Layer Component instances** (`COMPONENTS.md`): `ComponentOps` remaps `border_of` but not
  `hole_of`, and copies no `layer_border` flag, so an instance's band draws solid behind its art and
  offers no recipe menu. Looks identical unless the art is translucent. Pre-existing Holes gap.
- **An enclosed gap in the band** (a C-shape whose mouth is narrower than 2w) is an ordinary hole
  face; clicking inside it selects that invisible hole — the existing `HOLES.md` picking gap.
- **Split / Hull / Subtract on a band** mint plain (unflagged) faces; the next Update leaves those
  pieces alone and builds a fresh band beside them.
- **No live preview for width**, and **no "Remove Layer Border"** item — deleting the band row(s)
  removes it; the recipe stays on the layer.
