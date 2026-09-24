# Layer Borders — ONE generated silhouette shape behind a layer's art

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

Right-click a layer or sub-layer row → **"Add Layer Border"**. The editor mints **one shape** in that
layer: the silhouette of every visible shape in the layer **family** (the layer plus its direct
sub-layers) grown by `width` px (5px `#0a0906` by default), sent to the **back** of the layer. The art
paints over it, so only the grown rim shows — an outline around the art.

The shape is ONE shape even when the art is in separate pieces (a belt's segments): each piece gets its
own exact outline, but all of them are one **compound shape** (`COMPOUND_SHAPES.md`) — one
Layers-panel row, selected/painted/hidden/moved/deleted/duplicated as a unit.

After that it is an **ordinary shape**. The user may drag its vertices, bend its edges, repaint it,
rename it. Its row carries two buttons left of the eye — a **colour swatch** and the **width number**
(px, no trailing zeros) — and its context menu offers recipe actions instead of Add Border / Add Hole /
Open Path (colour/width are deliberately NOT menu items any more; they moved onto the row):

- **Update Border** (menu) — deletes the border shape and regenerates it from the layer's recipe. Every
  hand edit (geometry *and* paint) is discarded. This is the only way it ever follows the art: there is
  **no live link**.
- **Colour swatch** (click) — `ColorEditPopup` with live preview; commits as one undo step. Recolours the
  recipe and every outline. Geometry is untouched, so a hand-edited border survives a recolour.
- **Width number** (click) — `LayerBorderWidthPopup` (SpinBox, px). A changed width regenerates (same as
  Update); an unchanged one is a no-op.

**The contrast with the per-shape Border** (`BORDER_SHAPES.md`): that one is derived and resynced every
tick (`resync_borders`), one per shape, locked vertex count. A Layer Border is generated once and then
left alone — the Hole precedent ("a Border is derived, a Hole is authored") applied to a whole layer.
`border_of` is deliberately NOT reused: `resync_borders` re-runs `place_behind(fid, border_of)` on
every such face every tick.

## History — why not v1

The first version (commit `5655c83`) minted a **band** (offset ring minus the art) per disconnected
piece of art, each its own face with its own Hole face where the art was. On a converted SVG layer of
16 separate pieces that meant 16 `border_N` rows plus 16 `hole` rows — rejected outright: a layer gets
exactly ONE border shape. Holes were only ever a suggestion. v2 replaced it with the compound
silhouette described here. `apply` still collapses a document that holds several separately flagged
`layer_border` faces (v1 output) into one shape on the next Update.

## Data model

- `FaceData.layer_border: bool` — this face is the border's **primary**. Sparse in JSON.
- `FaceData.part_of: int` — every other outline is a compound **part** of that primary
  (`COMPOUND_SHAPES.md`). Sparse in JSON.
- `LayerData.border_width_px: float = 5.0`, `LayerData.border_color: Color = #0a0906` (`DEFAULT_BORDER_*`; changed from 1.0/WHITE 2026-09-21) — the **recipe**,
  sparse (written only when non-default). It lives on the layer, not the faces, so Update genuinely
  overwrites a hand repaint too, and the settings outlive the border being deleted.
- The only Hole faces are **genuine enclosed gaps** of the silhouette (the inside of a belt ring, a
  donut's hole): plain alpha-0 `hole_of` faces of the outline they sit in, so the canvas bridged draw,
  the export `StrokeBoundarySampler` and `Picker` all cut them with no Layer-Border code.
- **A hole narrower than the border width is filled in, not cut** (`LayerBorder._narrower_than`: the
  hole can't hold a disk of diameter `w` anywhere, i.e. `offset_polygon(hole, -w/2)` is empty). A gap
  only slightly wider than 2w before the grow survives as a speck or a sliver, which reads as noise
  next to a rim of that same width. A shape test rather than an area floor, so a long thin sliver
  goes too, not just a tiny speck; the floor scales with the width (a 4px border fills gaps a 1px one
  keeps).
- No `FORMAT_VERSION` bump — the `hole_of`/stroke precedent: absent sparse fields keep every existing
  document byte-identical, so no content hash or export cache entry shifts.

## Units and the 0.01 grid — the one exception to `snap_decimal`

Width is in **export pixels**: `px / AssetDocument.px_per_cell` = cells (`LayerBorder.width_cells`).
"Pixel" means the asset's own `px_per_cell` setting (also the SVG import/export scale) — NOT the SDF
atlas bake's texel density (`sdf_bake_dims`). This project's assets run 8–16 px/cell, so 1px is
1/8–1/16 of a cell — finer than the 0.1 vertex grid every other feature snaps to
(`TopologyOps.snap_decimal`), which would crush a 1px rim to 0 or 1.6px. So the border's rings snap to
**0.01** (`LayerBorder.SNAP_PER_CELL`, `RingRefit.snap_point`). The only vertex-placing feature
allowed below 0.1. Off-grid vertices stay fully editable.

## Geometry — `features/layer_border.gd` (`LayerBorder`) + `features/region_bool.gd` (`RegionBool`)

`LayerBorder.plan(doc, layer_id, width_px = -1)` is **pure**; `apply(doc, layer_id, plan)` commits it
and returns the primary id — ShapeSubtract's split, so the shell can refuse BEFORE `begin_change()`.

**Content** (`content_regions`): every face in `family()` passing `is_content_face` (not hidden, not a
member of ANY layer's border compound, not a hole, 3+ loop) as its sampled boundary with its own
cutting holes as holes; plus the band of every face Stroke (`FaceStroke.resolve` — an OUTSIDE/CENTER
stroke reaches past the fill) and every Line (`FaceStroke.resolve_open`). A sub-layer whose own
`visible` flag is off is skipped; the target layer's own visibility is ignored. Curves are sampled
**adaptively** (`FaceBoundarySampler.face_polygon(doc, f, flatness)`, the shared `Bezier` flatness
rule) to within a quarter of the fit tolerance — the frozen `CURVE_STEPS` (12) leaves more chord sag
than a 1px rim tolerates, and a fixed higher count paid 4x the points on every big shape.

**The silhouette**: `U = union(content)`, `O = union(grow(u, w) for u in U)`. Growing each *merged*
region (not each face) is what shrinks U's own holes correctly; the final union fuses the rims of two
pieces closer than 2w into one outline. Regions are sorted largest first — region 0 is the primary.

**`RegionBool`** exists because Godot's `Geometry2D` booleans take two single rings and can return
hole rings that can't be fed back in. Between steps each region is re-entered as a **keyhole**
(`SvgFlatten.bridged_polygon`) — the two bridge edges run opposite ways over identical points, so they
cancel under either fill rule wherever the bridge runs. Three things are easy to get wrong:

1. **A ring's hole-ness comes from its WINDING** (Clipper winds every output hole clockwise). Which
   outer a hole belongs to is decided as follows:
   - only outers LARGER than the hole are candidates, so an island inside it can never own it;
   - of those, the smallest one containing the hole wins (not `split_outers_and_holes`'s
     first-containing outer);
   - containment is a majority vote over several of the hole's vertices that the outer does not
     share.

   **Why not nesting depth?** It was `SvgFlatten.classify_rings(..., EVENODD)` until 2026-09-23. That
   probe sits 1e-6 of an edge inside a ring's longest edge and is judged by ray parity. Next to a
   small island touching a hole's rim, it read the hole as depth 2 and filled the whole hole back in:
   55 cells² of `maga3`'s line-art outline under one `grow`.
2. **Clipper output is not strictly simple.** When an input bridge crosses what ends up inside the
   result, the hole comes back spliced into the outer ring through a zero-width slit
   (`[A, B, <hole>, B, A, <outer>]`). `RegionBool.split_touching` cuts every ring at its repeated
   vertices before classifying, and each sub-loop keeps its traversal direction, so the spliced hole
   still winds as a hole. `LayerBorder._drop_collinear` then removes the split point left on a
   straight side.
3. **`grow`** is the exact Minkowski sum: `offset_polygon(outer, +w, ROUND)` minus
   `offset_polygon(hole, -w, ROUND)` per hole, never an offset of a keyhole.
   - It is ONE `classify` over the grown outer's rings plus every inset hole ring reversed. That
     works because a region's holes are disjoint and inside its outer, so their insets cannot touch
     anything else.
   - It used to be `difference(grown, insets)`, one cut per hole with an ever-holier subject
     re-keyholed each time: 4–18 s on a 75-hole outline, now ~14 ms, with an identical net area.

`union` caches each accumulated region's bbox (a full ring walk) instead of recomputing it per pair.

**Refit** (`_refit`): each ring is densified (`RingRefit.densify`, sides ≤ `densify_step` = one rim
width, never finer than 4×tol), fitted at `tol = clamp(w * 0.1, 0.001, RingRefit.DEFAULT_TOL)`, then
anchors snapped to 0.01 with the rounding absorbed into the handles. Each step fixed a measured wobble:
- **No snapping before the fit** (unlike `ShapeSubtract._normalize_ring`): pre-snap noise (±0.007) is
  as large as the tolerance, and the fitter chases it.
- **Densify first**: `BezierFit` samples a STRAIGHT source segment only at its two endpoints, so a
  flattened ring leaves the fit unconstrained mid-chord — it bulged ±0.03 cells between vertices.
  The step is tied to the WIDTH, not the tolerance: the fit costs ~0.1 ms per densified point, and a
  tolerance-tied step made a big asset's silhouette tens of thousands of points.
- **Mint at the plan's own tolerance** (`RingRefit.mint_loop(..., straight_eps)`):
  `RingRefit.STRAIGHT_EPS` (0.02 cells) is a third of a 1px rim.

Measured on a radius-3 circle at 16 px/cell: rim 0.05–0.075 cells off the true curve (target 0.0625),
a handful of anchors — pinned by `layer_border_test.gd::test_a_curved_shape_gets_an_even_curved_rim`.
Across every layer of the shipped library each layer yields exactly one border row (the 16-piece
`maga4_copy_grid/belt` included); typical layers plan in 0.1–0.3 s, the heaviest converted-SVG layer
(`maga4_copy_grid/hair`, ~14k content points) ~1.7 s — fine for an explicit action, far too slow for a
live link.

## Apply — z-order

`apply`:
1. records the plan's width into the recipe;
2. deletes every `layer_border` face on the layer (`delete_shape` takes each primary's parts and
   holes along);
3. mints region 0 as the primary (`layer_border`, name deduped from `"border"`), every other region as
   a part (`part_of = primary`), each region's holes as alpha-0 `hole_of` faces of THAT region's face —
   all **fresh** vertices (`RingRefit.mint_loop`), never shared with the art;
4. carries a hidden border's hidden state over;
5. `send_to_back`s the whole compound, so it sits behind every face of the layer — and, sub-layers
   always painting above their parent (`LayerStore.add_sub_layer`), behind the whole family.

Picking: the art is in front, so a click on the art picks the art. A click inside an enclosed-gap hole
falls through (Picker skips cutting holes and passes through a face's cutting holes —
`COMPOUND_SHAPES.md`'s "Picker"), so the body showing through a belt ring stays clickable.

## Drawing — a border with several holes needs a VALID keyhole (2026-09-20)

Symptom: only some of a border's outlines showed (the hood's top arch had its rim, the bottom cape
pieces none). The data was fine — one primary + parts, all present. The cause was on the canvas:
`CanvasView._draw_bridged_face_fill` fills a holed face through `SvgFlatten.bridged_polygon` +
`Geometry2D.triangulate_polygon`, and the primary (the cape, 5 enclosed-gap holes around the clasp)
bridged into a self-crossing ring, so triangulation returned EMPTY and the whole outline drew nothing
(the hole-less part, the arch, drew normally). Not a per-layer single-shape limit.

`bridged_polygon` used to bridge each hole at the closest vertex pair, unchecked. After the first
bridge its two endpoints sit in the ring twice (once per side of the channel), and a later hole
nearest to one of them spliced in at whichever copy came first — the wrong corner half the time. It
now only takes a pair whose channel leaves both corners INTO the polygon (`_in_cone`) and crosses no
edge of the ring, the hole, or a hole still to come (`_bridge_clear`); otherwise it walks the pairs
nearest first, falling back to the old closest pair for a pathological input. Any face with 2+ holes
was exposed, not just borders — SVG nodes and `SvgToGrid` holes too. Pinned by
`svg_flatten_test.gd::test_a_hole_beside_an_earlier_bridge_still_triangulates` and
`test_a_bridge_never_runs_across_a_concave_pocket`.

## Drawing — a border hole that crosses itself (2026-09-20, second bug)

Symptom: `maga_cc/hood`'s border (primary cape + 3 enclosed-gap holes) drew fine at some canvas zooms and
transparent at others — the same "empty triangulation" family as above, different cause. Two of the three
hole rings **crossed themselves**: `LayerBorder._refit` fit each hole to cubics whose handles overshoot into
tiny loops at features down to ~0.001 cells, and even a clean fit could lose its simplicity to the 0.01
snap. `RingRefit.SAMPLE_UNIT` (64 px/cell) samples too coarsely to see such a loop, but the canvas samples
as fine as the zoom asks, so `Geometry2D.triangulate_polygon` on the bridged ring came back EMPTY at every
zoom whose sample exposed a loop (zoomed all the way out it dodged them — hence "comes and goes").

Two fixes, both needed (the stored border stays broken until it is regenerated otherwise):
- **Generation** — `LayerBorder._refit` now judges its result *as `mint_loop` will store it*
  (`_minted_ring`: a side within the plan's `tol` of its chord mints straight, so its handles must not bow
  the checked ring) at `SIMPLE_CHECK_UNIT` (1024 px/cell) and walks a ladder: the fit, the fit with only its
  crossing segments straightened (`RingRefit.untangle`, now taking a sample `unit`), each snapped to 0.01
  and then left unsnapped; the flat ring (snapped, else verbatim) is the last resort. The hood's three
  holes now come out simple (two still curved, one partly straightened), area exact at every zoom 0.05–80.
- **Canvas** — `FillTriangulator.with_holes` (the bridged fill's only triangulation, shared by
  `CanvasView._draw_bridged_face_fill` and Fit Canvas's ghost; it was `CanvasView._triangulated_bridge`): when the keyholed ring fails ear clipping, every hole is planarized and the
  regions are **subtracted from the outer by Clipper** (`RegionBool.difference`), each result region then
  keyholed and triangulated on its own. Two obvious repairs do NOT work, which is why it is not simpler:
  planarizing the keyholed ring (Clipper's self-union of a ring with a bridge through crossing loops came back
  empty at most zooms), and re-bridging the planarized holes (a crossing hole splits into a main lobe plus
  micro-loops that only TOUCH at the crossing, which the bridge then runs through). Lobes are grown by
  `FillTriangulator.HOLE_FUSE_EPS` (1e-4 cells, invisible) so they overlap and union back into one cut --
  since 2026-09-24 across ALL holes at once (`FillTriangulator.cut_regions`), not per hole, so two holes
  that touch each other merge too.
  Fixes any already-stored border without a regenerate; "Update Border" additionally cleans the geometry.

Ear clipping is knife-edge on such rings: a plain bowtie or a circle with one swapped vertex pair still
triangulates (wrongly, silently), and the hood's own hole fails or not depending on float rounding — so the
regression test (`canvas_view_test.gd::test_draw_bridged_face_fill_recovers_a_self_crossing_hole_ring`) uses
an integer-coordinate ring that fails deterministically.

## UI

- `ui/layers_panel.gd`: layer menu `_MenuId.ADD_LAYER_BORDER` (only while `LayerBorder.has_border` is
  false, never on an instance layer, grid docs only) → `layer_border_add_requested(id)`. Border row menu
  `_ShapeMenuId.UPDATE_LAYER_BORDER`/`SIMPLIFY_LAYER_BORDER` →
  `layer_border_update_requested(seed_id)` / `layer_border_simplify_requested(seed_id)`. Colour and
  width are the row's own buttons: `_ShapeRow.set_border_recipe(color, width_px)` (fed from
  `LayerData.border_color`/`border_width_px` in `_make_shape_row`) draws a swatch + number just left of the
  eye, and a left click on either emits `border_color_requested`/`border_width_requested(at)` (a screen
  position, anchoring the popup), which the panel re-emits as `layer_border_color_requested(seed_id, at)` /
  `layer_border_width_requested(seed_id, at)`. `_border_ctl_w()` shifts the tint/badge/side slots and
  `_right_reserved_w` left by the buttons' width (0 on any other row); neither button starts a drag or
  selects the row. The swatch shows the **recipe** colour, not the shape's own paint, so a hand-repainted
  border still shows the recipe colour (what the popup edits). The row
  (`_ShapeRow.is_layer_border`) draws dim-italic like a Border/Hole row but stays a top-level,
  renameable, draggable row.
- `ui/layer_border_width_popup.gd` (`LayerBorderWidthPopup`): LayerOpacityPopup's shape with a SpinBox
  (0.25–32px, step 0.25, `update_on_text_changed` so a click-outside commit takes typed text). No live
  preview — a regenerate per keystroke is too heavy.
- `main/editor_shell.gd`: `_rebuild_layer_border` is the one path behind Add/Update/Width — plan,
  refuse with a flashed row warning (no undo step), else `begin_change` → `apply` → `end_change` and
  select the primary (the row selects the whole compound). Colour uses the rewind idiom
  (`RecolorSession.commit`), snapshotting fill AND gradient of every outline (`FaceStore.set_fill`
  drops a gradient). Both popups are disarmed in `_cancel_live_sessions` by clearing their layer id
  before `hide()` (both commit on a PENDING hide).

## Cascades

Everything a compound shape does (`COMPOUND_SHAPES.md`) applies. On top of that:
- `TopologyOps.duplicate_layer` copies the flag and the recipe onto the copy.
- `move_shape_to_layer`, `move_selection_to_layer` (only on a real layer change) and
  `merge_layer_down` clear the flag (`TopologyOps._clear_layer_border`) — on another layer it outlines
  nothing, and that layer's Update would otherwise silently delete it. It stays one compound shape.
- Clipboard paste copies only specific fields, so a pasted border is a plain compound.

## Known gaps

- **Translucent art shows the border colour through it** — the silhouette is solid behind the art, by
  design (the user's call over a ring-with-holes).
- **Layer Component instances**: `ComponentOps` now remaps `part_of`, but not `hole_of` or the flag, so
  an instance's copy is one plain compound whose enclosed-gap holes don't cut (see `HOLES.md`).
- **Split / Hull / Subtract**: Hull and Subtract refuse compound members; Split keeps both halves in
  the compound (`COMPOUND_SHAPES.md`).
- **No live preview for width**, and **no "Remove Layer Border"** item — deleting the border row
  removes the whole shape; the recipe stays on the layer.
