# Layer Borders — generated silhouette shapes behind a layer's art (one per separate piece)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

Right-click a layer or sub-layer row → **"Add Layer Border"**. The editor mints the silhouette of every
visible shape in the layer **family** (the layer plus its direct sub-layers) grown by `width` px (5px
`#0a0906` by default), sent to the **back** of the layer. The art paints over it, so only the grown rim
shows — an outline around the art.

**One border SHAPE per separate piece of the silhouette** (2026-09-26): a grid shape is one connected
piece, never a compound of disjoint outlines (`COMPOUND_SHAPES.md` "What it is"). A belt's segments that
do not touch get one border shape each — `border`, `border_2`, ... — each its own Layers-panel row, all
flagged `layer_border`. Pieces closer than 2w still fuse into one outline (the silhouette's final
union), so they are one shape. A piece with an enclosed gap is ONE shape split into touching parts.

After that each is an **ordinary shape**. The user may drag its vertices, bend its edges, repaint it,
rename it. Its row carries two buttons left of the eye — a **colour swatch** and the **width number**
(px, no trailing zeros) — and its context menu offers recipe actions instead of Add Border /
Open Path (colour/width are deliberately NOT menu items any more; they moved onto the row — except in
the Layers panel's Grid view, whose tiles have no swatch/number, so there the menu adds "Border
Color…" / "Border Width…", emitting the same two requests; LAYERS_PANEL.md "Grid view"). Every one
of them acts on the layer's border as a whole — all its shapes:

- **Update Border** (menu) — deletes every border shape of the layer and regenerates them from the
  layer's recipe. Every hand edit (geometry *and* paint) is discarded. This is the only way it ever
  follows the art: there is **no live link**.
- **Colour swatch** (click) — `ColorEditPopup` with live preview; commits as one undo step. Recolours the
  recipe and every outline of every border shape. Geometry is untouched, so a hand-edited border
  survives a recolour.
- **Width number** (click) — `LayerBorderWidthPopup` (SpinBox, px). A changed width regenerates (same as
  Update); an unchanged one is a no-op.

Deleting one border row removes that shape only; the others stay.

**The contrast with the per-shape Border** (`BORDER_SHAPES.md`): that one is derived and resynced every
tick (`resync_borders`), one per shape, locked vertex count. A Layer Border is generated once and then
left alone — generated, then an ordinary authored shape.
`border_of` is deliberately NOT reused: `resync_borders` re-runs `place_behind(fid, border_of)` on
every such face every tick.

## History — why not v1

The first version (commit `5655c83`) minted a **band** (offset ring minus the art) per disconnected
piece of art, each its own face with its own Hole face where the art was. On a converted SVG layer of
16 separate pieces that meant 16 `border_N` rows plus 16 `hole` rows — rejected. v2 made the whole
layer's silhouette ONE compound shape, its separate pieces disjoint parts of it. v3 (2026-09-26, the
user's "a shape cannot be separated pieces") keeps v2's solid silhouette — no bands, no holes — but
mints one shape per separate piece. The 16-segment belt is 16 `border_N` rows again, the cost of the
rule; the 16 hole rows that sank v1 do not come back.

## Data model

- `FaceData.layer_border: bool` — this face is a border shape's **primary**; a layer has one per
  separate piece (`LayerBorder.primaries_of`; `primary_of` is the first, `border_faces` every face of
  every one). Sparse in JSON.
- `FaceData.part_of: int` — the touching pieces of a gap-split piece are compound **parts** of that
  piece's primary (`COMPOUND_SHAPES.md`). Sparse in JSON.
- `LayerData.border: LayerBorderRecipe` (`documents/layer_border_recipe.gd`) — the **recipe**. `rings[0]`
  is the rim next to the art: `width_px` 5.0 / `color` #0a0906 by default (changed from 1.0/WHITE
  2026-09-21). It lives on the layer, not the faces, so Update genuinely overwrites a hand repaint too,
  and the settings outlive the border being deleted. JSON is **flat and sparse**: ring 0 keeps its original
  keys `border_width_px` / `border_color`, every other field is a `border_*` key beside them, and a
  default layer writes none of them -- so existing documents load unchanged (no migration, no
  `FORMAT_VERSION` bump). `duplicate()` is deep, `equals()` compares everything, `geometry_equals()`
  everything but the ring colours, `normalized()` clamps (what `plan` runs on).
- A **genuine enclosed gap** of the silhouette (the inside of a belt ring, a donut's hole) splits its
  region into hole-free pieces (`RegionBool.split_holes`), all parts of that region's one border shape --
  the grid model has no holes (`COMPOUND_SHAPES.md` "Holes become pieces"), so the gap stays open.
- **A gap narrower than the border width is filled in, not kept open** (`LayerBorder._narrower_than`: the
  hole can't hold a disk of diameter `w` anywhere, i.e. `offset_polygon(hole, -w/2)` is empty). A gap
  only slightly wider than 2w before the grow survives as a speck or a sliver, which reads as noise
  next to a rim of that same width. A shape test rather than an area floor, so a long thin sliver
  goes too, not just a tiny speck; the floor scales with the width (a 4px border fills gaps a 1px one
  keeps).
- No `FORMAT_VERSION` bump — the stroke precedent: absent sparse fields keep every existing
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
member of ANY layer's border compound, 3+ loop) as its sampled boundary; plus the band of every
face Stroke (`FaceStroke.resolve` — an OUTSIDE/CENTER
stroke reaches past the fill) and every Line (`FaceStroke.resolve_open`). A sub-layer whose own
`visible` flag is off is skipped; the target layer's own visibility is ignored. Curves are sampled
**adaptively** (`FaceBoundarySampler.face_polygon(doc, f, flatness)`, the shared `Bezier` flatness
rule) to within a quarter of the fit tolerance — the frozen `CURVE_STEPS` (12) leaves more chord sag
than a 1px rim tolerates, and a fixed higher count paid 4x the points on every big shape.

**The silhouette**: `U = union(content)`, `O = union(grow(u, w) for u in U)`. Growing each *merged*
region (not each face) is what shrinks U's own holes correctly; the final union fuses the rims of two
pieces closer than 2w into one outline. Each region's remaining gaps (those not `_narrower_than` the
width) are split away with `RegionBool.split_holes`, so `plan` emits hole-free `{"outer", "area",
"group"}` pieces only: `group` is the silhouette region the piece came from (one border shape each),
groups numbered largest first and each group's pieces largest first — a group's first piece is its
primary.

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
Typical layers of the shipped library plan in 0.1–0.3 s, the heaviest converted-SVG layer
(`maga4_copy_grid/hair`, ~14k content points) ~1.7 s — fine for an explicit action, far too slow for a
live link.

## Apply — z-order

`apply`:
1. records the plan's width into the recipe;
2. deletes every border shape on the layer (every `layer_border` primary; `delete_shape` takes its parts
   along);
3. mints one shape per plan group: the group's first region the primary (`layer_border`, name deduped
   from `"border"`: `border`, `border_2`, ...), its other regions — the pieces of a gap-split region —
   parts of it (`part_of`); all **fresh** vertices (`RingRefit.mint_loop`), never shared with the art;
   returns the largest shape's primary;
4. carries a hidden border's hidden state over;
5. `send_to_back`s every new face, so they sit behind every face of the layer — and, sub-layers
   always painting above their parent (`LayerStore.add_sub_layer`), behind the whole family.

Picking: the art is in front, so a click on the art picks the art. A click inside an enclosed gap
hits no border piece at all -- there is nothing there -- so the body showing through a belt ring
stays clickable.

## Drawing — history of the holed border (2026-09-20)

Until FORMAT_VERSION 55 an enclosed gap was an alpha-0 `hole_of` face, and a border with several of
them drew through the canvas's bridged hole fill. Two real bugs came out of that: a bridge that ran
through the wrong copy of an earlier bridge's corner (fixed in `SvgFlatten.bridged_polygon`, which
still serves the SVG kind), and refit hole rings that looped at sub-0.1-cell features and so failed
ear clipping only at some zooms. The second is why `LayerBorder._refit` judges its result *as
`mint_loop` will store it* (`_minted_ring`) at `SIMPLE_CHECK_UNIT` (1024 px/cell) and walks a ladder:
the fit, the fit with only its crossing segments straightened (`RingRefit.untangle`), each snapped to
0.01 and then left unsnapped; the flat ring (snapped, else verbatim) is the last resort. That rule
still holds for every piece. Holes themselves are gone: a gap now splits the border into hole-free
compound pieces (`COMPOUND_SHAPES.md` "Holes become pieces"), so the canvas fills each piece as an
ordinary face.

## UI

- `ui/layers_panel.gd`: layer menu `_MenuId.ADD_LAYER_BORDER` (only while `LayerBorder.has_border` is
  false, never on an instance layer, grid docs only) → `layer_border_add_requested(id)`. Border row menu
  `_ShapeMenuId.UPDATE_LAYER_BORDER`/`SIMPLIFY_LAYER_BORDER` →
  `layer_border_update_requested(seed_id)` / `layer_border_simplify_requested(seed_id)`. Colour and
  width are the row's own buttons: `ShapeItem.set_border_recipe(color, width_px)` (fed from ring 0 of
  `LayerData.border` in `_make_shape_item`) — `_ShapeRow` draws a swatch + number just left of the
  eye, and a left click on either emits `border_color_requested`/`border_width_requested(at)` (a screen
  position, anchoring the popup), which the panel re-emits as `layer_border_color_requested(seed_id, at)` /
  `layer_border_width_requested(seed_id, at)`. `_border_ctl_w()` shifts the tint/badge/side slots and
  `_right_reserved_w` left by the buttons' width (0 on any other row); neither button starts a drag or
  selects the row. The swatch shows the **recipe** colour, not the shape's own paint, so a hand-repainted
  border still shows the recipe colour (what the popup edits). The row
  (`_ShapeRow.is_layer_border`) draws dim-italic like a Border row but stays a top-level,
  renameable, draggable row.
- `ui/layer_border_width_popup.gd` (`LayerBorderWidthPopup`): LayerOpacityPopup's shape with a SpinBox
  (0.25–32px, step 0.25, `update_on_text_changed` so a click-outside commit takes typed text). No live
  preview — a regenerate per keystroke is too heavy.
- `main/editor_shell.gd`: `_rebuild_layer_border` is the one path behind Add/Update/Width — plan,
  refuse with a flashed row warning (no undo step), else `begin_change` → `apply` → `end_change` and
  select every new border shape (a lone one through its row). Colour uses the rewind idiom
  (`RecolorSession.commit`), snapshotting fill AND gradient of every outline (`FaceStore.set_fill`
  drops a gradient). Both popups are disarmed in `_cancel_live_sessions` by clearing their layer id
  before `hide()` (both commit on a PENDING hide).

## Cascades

Everything a compound shape does (`COMPOUND_SHAPES.md`) applies. On top of that:
- `TopologyOps.duplicate_layer` copies the flag and the recipe onto the copy.
- `move_shape_to_layer`, `move_selection_to_layer` (only on a real layer change) and
  `merge_layer_down` clear the flag (`TopologyOps._clear_layer_border`) — on another layer it outlines
  nothing, and that layer's Update would otherwise silently delete it. It stays one shape (with its
  parts, if it was gap-split).
- Clipboard paste copies only specific fields, so a pasted border is a plain shape.

## Known gaps

- **Translucent art shows the border colour through it** — the silhouette is solid behind the art, by
  design (the user's call over a ring-with-holes).
- **Layer Component instances**: `ComponentOps` remaps `part_of` but not the flag, so an instance's copy
  is one plain compound.
- **Split / Hull / Subtract**: Hull and Subtract refuse compound members; Split keeps both halves in
  the compound (`COMPOUND_SHAPES.md`).
- **No live preview for width**, and **no "Remove Layer Border"** item — deleting a border row removes
  that shape only; removing them all is one delete per row; the recipe stays on the layer.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**A Layer Border is generated, never live-linked — one shape per separate piece of the silhouette;
Update rebuilds them all from the layer's recipe.** (Amended 2026-09-26: it was ONE compound shape for
the whole layer, separate pieces as disjoint parts — which broke the rule that a shape is one connected
piece.) The layer row's "Add Layer Border" unions the layer family's visible art (faces, their strokes,
Lines) and grows it by `width` export px (÷ `px_per_cell`), sent to the BACK of the layer so the art
paints over it and only the rim shows. Each separate piece of that silhouette is its own border shape
(primary `FaceData.layer_border`, one row each, `border`, `border_2`, ...); a genuine enclosed gap at
least as wide as the border itself splits its piece into hole-free parts of that piece's ONE compound
(`RegionBool.split_holes` — the grid model has no holes; a narrower one is filled in,
`LayerBorder._narrower_than`). v1 minted a band plus a Hole per piece (16 border rows + 16 hole rows on
a belt) and was rejected — never go back to bands and holes. Each is then
an ordinary, freely-editable shape: "Update Border" and the row's width-number button regenerate from
the layer's `LayerData.border` recipe (discarding hand edits), the row's colour swatch only repaints.
Deliberately NOT `border_of` (resynced every tick). `LayerBorder.plan` is pure and runs BEFORE
`begin_change()` so a refusal pushes no undo step. **One of three vertex-placing features allowed below
`snap_decimal`'s 0.1 grid** (the others are Subtract's exact junctions and Mirror Shape's on-axis
splits, both curve crossings): its rings snap to 0.01, since 1px is 1/8–1/16 of a cell. Chained booleans
go through `RegionBool` (keyholes between steps, holes read off Clipper's WINDING -- never a
nesting-depth point probe, which filled a whole hole back in on real art -- a split of Clipper's
self-touching output), never `FaceStroke.difference`'s ring-by-ring loop. `RegionBool.grow` is one
`classify` over the offset rings, no boolean chain. Full detail in `.claude/docs/LAYER_BORDERS.md`.
