# Layer Borders — generated silhouette shapes behind a layer's art (one per separate piece)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

Pick a layer in the Layers panel and open the Outline section (the toolbar's **Outline** toggle, or key **0**) on its **Layer**
scope: the block names that ACTIVE layer and offers **Add Border** / **Update Border**, **Settings…** and **Remove Border**.
**Settings…** opens the settings page of the bottom dock on the layer, which previews the rim as a ghost and **Add Border** mints
it. (The layer row's badge and its right-click **"Layer Border…"** open the Outline section on the Layer scope too, "UI" below.)
The editor
mints the silhouette of every visible shape in the layer **family** (the layer plus its direct sub-layers)
grown by `width` px (5px `#0a0906` by default), sent to the **back** of the layer. The art paints over it, so
only the grown rim shows — an outline around the art. A layer with nothing in it (an empty new sub-layer) has
nothing to outline: the panel says so and where the art is, instead of a bare refusal.

What the border does is the layer's **recipe** (`LayerBorderRecipe`, "Recipe" below): up to four stacked
**rings** (each its own width and colour, each wrapping the one before it), the corner style, what an
enclosed gap does, a merge distance and a minimum piece size applied to the art first, which sources count
(sub-layers, face strokes, Lines), per-shape exclusion, and the fit Smoothness. The defaults are the plain
5px dark round rim, so a layer nobody configured behaves as it always did.

**One border SHAPE per separate piece of the silhouette** (2026-09-26): a grid shape is one connected
piece, never a compound of disjoint outlines (`COMPOUND_SHAPES.md` "What it is"). A belt's segments that
do not touch get one border shape each — `border`, `border_2`, ... — each its own Layers-panel row, all
flagged `layer_border`. Pieces closer than 2w still fuse into one outline (the silhouette's final
union), so they are one shape. A piece with an enclosed gap is ONE shape split into touching parts.

After that each is an **ordinary shape**. The user may drag its vertices, bend its edges, repaint it,
rename it. Its row carries two buttons left of the eye — a **colour swatch** and the **width number**
(px, no trailing zeros; both read the shape's own ring) — and its context menu offers recipe actions
instead of Add Border / Open Path (colour is deliberately NOT a menu item — it is the row's swatch —
except in the Layers panel's Grid view, whose tiles have no swatch/number, so there the menu adds "Border
Color…", emitting the same request; LAYERS_PANEL.md "Grid view"). Every one of them acts on the layer's
border as a whole — all its shapes and rings:

- **Layer Border…** (menu) and the **width number** (click) — open the settings panel on the layer's
  recipe ("The settings panel" below). The old width popup is gone: the panel supersedes it.
- **Update Border** (menu; also the panel's main button while its draft is the layer's recipe) — deletes
  every border shape of the layer and regenerates them from the layer's recipe. Every hand edit (geometry
  *and* paint) is discarded. This is the only way it ever follows the art: there is **no live link**.
- **Colour swatch** (click) — `ColorEditPopup` with live preview; commits as one undo step. Recolours that
  ring of the recipe and every outline of its border shapes. Geometry is untouched, so a hand-edited border
  survives a recolour.
- **Remove Layer Border** (menu; also the panel's Remove) — deletes every ring's shapes, "Style clipboard and
  Remove" below. Copy / Paste Border Style live in the panel.

Deleting one border row removes that shape only; the others stay.

**The contrast with a face's stroke** (`STROKES.md`; the per-shape Border that used to be the other live
outline was retired into it, 2026-10-06): a stroke is a property resolved at draw/bake time. A Layer Border is
generated once and then left alone — generated, then an ordinary authored shape.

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
  separate piece of each ring (`LayerBorder.primaries_of(doc, layer, ring = -1)`; `primary_of` is the
  first in paint order, `border_faces` every face of every one, `ring_of` a face's ring). Sparse in JSON.
- `FaceData.layer_border_ring: int` — which ring of the recipe a border primary is (0 = the rim next to
  the art). Primary only: a part reads it through its primary. Sparse in JSON.
- `FaceData.part_of: int` — the touching pieces of a gap-split piece are compound **parts** of that
  piece's primary (`COMPOUND_SHAPES.md`). Sparse in JSON.
- `FaceData.layer_border_excluded: bool` — the user excluded this SHAPE from its layer's border (`FaceStore
  .set_layer_border_excluded`; `LayerBorderContent.is_excluded`). Set on a compound's primary, its parts
  inherit it at read time. Only a SHAPE: a Line is left out through the recipe's `include_lines`, as a group.
  Takes effect on the next Update/Apply (the border is generated, never live). Carried wherever
  `tint_target` is (Subtract, Mirror, Split, layer duplicate, compound primary hand-over) and a compound
  merge refuses two pieces that differ in it. Sparse in JSON.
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
- **The gap rule** (`LayerBorderRecipe.gap_fill`, `LayerBorder._keeps_gap`). AUTO, the default, fills a gap
  **narrower than the ring's own width** (`RegionBool.narrower_than`: the hole can't hold a disk of
  diameter `w` anywhere, i.e. `offset_polygon(hole, -w/2)` is empty). A gap only slightly wider than 2w
  before the grow survives as a speck or a sliver, which reads as noise next to a rim of that same width.
  A shape test rather than an area floor, so a long thin sliver goes too, not just a tiny speck; the floor
  scales with the width (a 4px border fills gaps a 1px one keeps). KEEP fills nothing (only a Clipper
  sliver under `MIN_AREA`), UP_TO runs the same test at the recipe's own `gap_fill_px`, FILL_ALL fills
  every gap and absorbs an island that sat in one (`_solid`: otherwise a second, overlapping shape).
- No `FORMAT_VERSION` bump — the stroke precedent: absent sparse fields keep every existing
  document byte-identical, so no content hash or export cache entry shifts.

## Recipe — `documents/layer_border_recipe.gd` (`LayerBorderRecipe`)

| Field | Values | Default | Effect |
|---|---|---|---|
| `rings[]` | 1–4 × {`width_px` 0.25–32, `color`} | [{5, #0a0906}] | ring k = ring k-1's silhouette grown by its own width; each ring is its own set of border shapes |
| `join` | `FaceData.StrokeJoin`: Round / Miter / Bevel | Round | the corner of the grown rim (`FaceStroke.geometry_join`) |
| `gap_fill`, `gap_fill_px` | Auto / Keep / Fill all / Up to N px | Auto | the gap rule above |
| `merge_px` | 0–64 | 0 (off) | `LayerBorderContent.close`: pieces closer than this fuse, notches and gaps narrower fill |
| `min_piece_px2` | 0–4096 | 0 (off) | `LayerBorderContent.drop_small`: a piece of art under it (after any merge) gets no rim |
| `smoothness` | 0–1 | 0.5 = the original fit | `LayerBorder.fit_tol`: the fit tolerance from ×1/5 to ×5 of the default |
| `include_sublayers/strokes/lines` | bool | true | which sources `LayerBorderContent` collects |

Every distance is export px (÷ `px_per_cell`), so a Fit Canvas rescale needs nothing. `plan` runs on
`normalized()`, so a stray spin value or a hand-edited document never reaches the geometry.

## Units and the 0.01 grid — the one exception to `snap_decimal`

Width is in **export pixels**: `px / AssetDocument.px_per_cell` = cells (`LayerBorder.width_cells`).
"Pixel" means the asset's own `px_per_cell` setting (also the SVG import/export scale) — NOT the SDF
atlas bake's texel density (`sdf_bake_dims`). This project's assets run 8–16 px/cell, so 1px is
1/8–1/16 of a cell — finer than the 0.1 vertex grid every other feature snaps to
(`TopologyOps.snap_decimal`), which would crush a 1px rim to 0 or 1.6px. So the border's rings snap to
**0.01** (`LayerBorder.SNAP_PER_CELL`, `RingRefit.snap_point`). The only vertex-placing feature
allowed below 0.1. Off-grid vertices stay fully editable.

## Geometry — `features/layer_border.gd` (`LayerBorder`) + `features/region_bool.gd` (`RegionBool`)

`LayerBorder.plan(doc, layer_id, recipe = null)` is **pure** (null = the layer's own recipe, otherwise a
draft — the panel's); `apply(doc, layer_id, plan)` commits it, records the plan's recipe on the layer and
returns ring 0's largest primary id — ShapeSubtract's split, so the shell can refuse BEFORE
`begin_change()`.

**Content** (`LayerBorderContent.collect`): every face in `family()` passing `is_content_face` (not hidden,
not a member of ANY layer's border compound, 3+ loop, not excluded by the user) as its sampled boundary;
plus, as the recipe's source
toggles allow, the band of every face Stroke (`FaceStroke.resolve` — an OUTSIDE/CENTER stroke reaches past
the fill) and every Line (`FaceStroke.resolve_open`). A sub-layer whose own `visible` flag is off is skipped
(and all of them when `include_sublayers` is off); the target layer's own visibility is ignored. Curves are
sampled **adaptively** (`FaceBoundarySampler.face_polygon(doc, f, flatness)`, the shared `Bezier` flatness
rule) to within a quarter of the *finest* ring's fit tolerance — the frozen `CURVE_STEPS` (12) leaves more
chord sag than a 1px rim tolerates, and a fixed higher count paid 4x the points on every big shape.

**The silhouette**: the art is `U = drop_small(close(union(content), merge_px / 2), min_piece_px2)` (`close`
and `drop_small` are the identity at their defaults). Ring 0 wraps `U`; every further ring wraps the previous
ring's silhouette **with its filtered gaps already dropped**. A ring of width `w` is `O = union(grow(s, w)
for s in what it wraps)`. Growing each *merged* region (not each face) is what shrinks the wrapped region's
own holes correctly; the final union fuses the rims of two pieces closer than 2w into one outline. Each
region's remaining gaps (those the gap rule keeps) are split away with `RegionBool.split_holes`, so `plan`
emits hole-free `{"outer", "area", "group", "ring", "tol"}` pieces only: `ring` is the recipe ring, `group`
the silhouette region of that ring the piece came from (one border shape each), groups numbered per ring,
largest first, each group's pieces largest first — a group's first piece is its primary. Regions come ring 0
first; each carries its own ring's fit tolerance.

**True round corners** (2026-10-03). Godot's Clipper flattens a round join's arc to a fixed ~0.25-unit
tolerance and never finer than a quarter of the offset, so at 1x a rim of half a cell or less rounds a sharp
90° corner off as a single **chamfer** 0.29 × the offset inside the true arc (a 5px rim at 16 px/cell: ~1.5px).
`RegionBool.grow`/`shrink` take a `detail` factor that offsets in a `detail`-times scaled space (ring and
offset multiplied, result divided back): the arc tolerance falls to 0.25/`detail`. `LayerBorder.arc_detail(tol)`
asks for a sag of a quarter of the fit tolerance (`1/tol`, capped at 1000). Only the Layer Border uses it —
`FaceStroke`'s own bands keep `detail` 1, so a lone face's stroke is unchanged. This changed the default
output of a layer whose art has sharp corners (rounder rim), the one place the new defaults differ from the old.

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
3. **`grow`** is the exact Minkowski sum: `offset_polygon(outer, +w, join)` minus
   `offset_polygon(hole, -w, join)` per hole, never an offset of a keyhole (`join` is the recipe's corner
   style; a ROUND one at the `detail` "True round corners" above describes). `RegionBool.shrink` is its
   inverse and needs a real boolean.
   - It is ONE `classify` over the grown outer's rings plus every inset hole ring reversed. That
     works because a region's holes are disjoint and inside its outer, so their insets cannot touch
     anything else.
   - It used to be `difference(grown, insets)`, one cut per hole with an ever-holier subject
     re-keyholed each time: 4–18 s on a 75-hole outline, now ~14 ms, with an identical net area.

`union` caches each accumulated region's bbox (a full ring walk) instead of recomputing it per pair.

**Refit** (`_refit`): each outline is densified (`RingRefit.densify`, sides ≤ `densify_step` = one rim
width, never finer than 4×tol), fitted at `tol = LayerBorder.fit_tol(w, smoothness)` (at the default
smoothness `clamp(w * 0.1, 0.001, RingRefit.DEFAULT_TOL)`; the Smoothness slider moves both the 0.1 and the
upper clamp by up to ×5 either way), then anchors snapped to 0.01 with the rounding absorbed into the
handles. Each step fixed a measured wobble:
- **No snapping before the fit** (unlike `ShapeSubtract._normalize_ring`): pre-snap noise (±0.007) is
  as large as the tolerance, and the fitter chases it.
- **Densify first**: `BezierFit` samples a STRAIGHT source segment only at its two endpoints, so a
  flattened ring leaves the fit unconstrained mid-chord — it bulged ±0.03 cells between vertices.
  The step is tied to the WIDTH, not the tolerance: the fit costs ~0.1 ms per densified point, and a
  tolerance-tied step made a big asset's silhouette tens of thousands of points.
- **Mint at the plan's own tolerance** (`RingRefit.mint_loop(..., straight_eps)`):
  `RingRefit.STRAIGHT_EPS` (0.02 cells) is a third of a 1px rim.
- **`RimFit` first** (`features/rim_fit.gd`, 2026-10-03): `RingRefit.fit_ring` fits the whole ring to the
  fewest cubics, and a rounded rim round a boxy shape has no sharp corner for BezierFit to break at
  (`CORNER_ANGLE_DEG`), so one cubic spans a corner arc AND the straight side beside it, bowing the side by
  up to the tolerance — a square's true-round rim came out lopsided, six anchors. `RimFit` cuts the ring at
  the ends of every straight SIDE, makes each side one straight segment and fits what lies between (a corner
  arc, a curve) alone as an open chain: a rounded square is exactly four sides and four arcs, eight anchors.
  A run of edges is a side when it is `RUN_MIN_STEPS` rim widths long AND the ring turns by `SIDE_MIN_TURN`
  (20°) to the next long run on either side — a flattened curve turns a few degrees per facet (a polygon's
  offset is its facets joined by tiny round-join chords), so a circle of art is no sides and falls back to the
  whole-ring fit (hundreds of "sides" would have been hundreds of anchors). It also declines a ring that
  would come out under three anchors, or past `RingRefit.within_drift`.

Measured on a radius-3 circle at 16 px/cell: rim 0.05–0.075 cells off the true curve (target 0.0625),
a handful of anchors — pinned by `layer_border_test.gd::test_a_curved_shape_gets_an_even_curved_rim`.
Typical layers of the shipped library plan in 0.1–0.3 s, the heaviest converted-SVG layer
(`maga4_copy_grid/hair`, ~14k content points) ~1.7 s — fine for an explicit action, far too slow for a
live link. `tools/bench_layer_border.gd` times `plan` against every layer of the real store (`-- --rings`,
`-- --merge` add the heavier recipes): the true-round arcs cost 0–20% on the mid-size layers and nothing
measurable on the heavy ones, and one huge imported layer (`testing/Imported`, minutes) is unchanged — which
is why the panel never plans such a layer unasked (`LayerBorderSession`).

## Apply — z-order

`apply`:
1. records the plan's recipe on the layer;
2. deletes every border shape on the layer, every ring (every `layer_border` primary; `delete_shape` takes
   its parts along), noting which rings had a hidden shape;
3. mints one shape per plan group of each ring: the group's first region the primary (`layer_border`,
   `layer_border_ring`, name deduped from `LayerBorder.ring_name`: `border`, `border_2`, ... for ring 0,
   `border_ring_2`, ... for the next), its other regions — the pieces of a gap-split region — parts of it
   (`part_of`); all **fresh** vertices (`RingRefit.mint_loop`), never shared with the art, filled with the
   ring's colour; returns ring 0's largest primary;
4. a ring whose old shapes were hidden stays hidden (a ring that is new comes up visible);
5. `send_to_back`s every new face, so they sit behind every face of the layer — and, sub-layers
   always painting above their parent (`LayerStore.add_sub_layer`), behind the whole family. Rings are
   minted outermost first, so ring 0 ends up frontmost of the border, the art in front of it.

`LayerBorder.remove(doc, layer)` deletes every ring and keeps the recipe; `recolor_ring` /
`set_ring_fills` repaint one ring (geometry untouched) — the row swatch edits its own ring.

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

One home, a few entry points. The Outline section's **Layer scope** (the Outline merge, 2026-10-06) is where a layer's
border is added, updated and removed at a click; the settings page (below) is where its recipe is edited, recoloured, copied
and pasted. Everything else only opens the Outline section on that scope.

- **The Outline section's Layer scope** (`OutlinePanel` Layer block; the Mode bar's "Layer Border" toggle it replaced sat
  under Outline in the ToolBar column until 2026-10-05 and in the Mode bar until 2026-10-06): the block names the **active
  layer** (the one highlighted in the Layers panel and named in the status bar), its recipe in words, and offers **Add /
  Update Border** (`LayerBorder.refusal` says when it cannot, as the button's tooltip; with the settings page open on that
  layer it applies the page's DRAFT, else it regenerates from the layer's recipe — `_rebuild_layer_border`, one undo step),
  **Settings…** (`_open_layer_border_panel`, off for an instance layer) and **Remove Border** (only while the layer has
  one). A hint line says what the border wraps (`LayerBorderText.scope_line`) or why there is nothing to wrap. The scope
  follows the Edit mode (Layer mode opens it; Face/Shape mode shows the shape's own outline) unless the user flipped it or
  asked for it, `OUTLINE.md` "Scopes". Closing the section cancels the page; the page's Apply / Cancel / Esc leave the
  section open. The section is live on every grid document, so SVG docs refuse it (`_on_outline_toggled`).
  **Key**: `ShortcutActions.LAYER_BORDER` (user request, 2026-10-05; the id kept, the label now "Open the Outline section on the
  Layer scope"), default the non-numpad **0**, rebindable in Settings → Keyboard Shortcuts like every action.
  `editor_shell._on_layer_border_shortcut`: closed → opens the section on the Layer scope for the active layer; open on the
  Shape scope → flips it to Layer; open on the Layer scope → closes the section (and the page). Bare 0 used to be "Cycle
  curve kind": that default moved to **Shift+0** (`test_defaults_have_no_cross_action_combo_collisions` forbids two defaults on
  one combo).
- **Layer row badge** (`LayersPanel._Row.set_layer_border`, fed in `_make_row` from `LayerBorder.has_border` +
  `LayerBorderRecipe.summary()`): a ring around a core in its own always-reserved slot left of the
  Component/Instance badge (`_border_badge_cx`, `_right_reserved_w`). It shows on a COLLAPSED layer too — the
  border's own rows are hidden then. Tooltip "Layer Border: 5 px -- click to edit"; a left click on it emits
  `layer_border_settings_requested(layer_id)` before the row selects or drags (like the eye); the shell answers with
  `_show_outline_on_layer` (the Outline section on the Layer scope, held), NOT with the page. The shape row's Outline
  badge is a square; this one is a circle.
- **Layer row menu**: ONE item, "Layer Border…" (grid docs, never an instance layer) →
  `layer_border_settings_requested(id)`. A multi-layer menu keeps the two batch-only items: "Add Layer Border"
  (only layers that have art under their own recipe and no border yet — it never offers what would be refused) →
  `layers_border_add_requested(ids)` and "Paste Border Style" (only with a clipboard) →
  `layers_border_paste_requested(ids)` (`LAYERS_PANEL.md` "Multi-select context menus").
- **Border row menu**: "Layer Border…", "Update Border" / "Simplify"
  (`layer_border_update_requested(seed_id)` / `layer_border_simplify_requested(seed_id)`), grid tiles' "Border
  Color…", "Remove Layer Border" (`layer_border_remove_requested`). Every request names the LAYER (the shell
  never resolves a border face).
- **Plain shape menu**: "Exclude from Layer Border" / "Include in Layer Border" next to Tint Target
  (`shape_layer_border_excluded_requested(seed_id, value)`; the multi menu emits `shapes_…(ids, value)` for just
  the shapes it applies to). An excluded shape's row/tile draws a small slash over its thumbnail
  (`ShapeItem.set_layer_border_excluded`, `_draw_excluded_mark`) and its tooltip says so.
- **Colour and width** are the border row's own buttons: `ShapeItem.set_border_recipe(color, width_px)` (fed from
  the shape's OWN ring of `LayerData.border` in `_make_shape_item`) — `_ShapeRow` draws a swatch + number just
  left of the eye. A click on the swatch emits `border_color_requested(at)` (a screen position, anchoring the
  popup), re-emitted as `layer_border_color_requested(seed_id, at)`; a click on the number emits
  `border_settings_requested`, re-emitted as `layer_border_settings_requested(layer_id)`. `_border_ctl_w()`
  shifts the tint/badge/side slots and `_right_reserved_w` left by the buttons' width (0 on any other row);
  neither button starts a drag or selects the row. The swatch shows the **recipe** colour, not the shape's own
  paint, so a hand-repainted border still shows the recipe colour (what the popup edits). The row
  (`_ShapeRow.is_layer_border`) draws dim-italic like a Border row but stays a top-level, renameable,
  draggable row.
- `main/editor_shell.gd`: `_rebuild_layer_border(layer, recipe, flash_seed, ready_plan = {})` is the one mint
  path behind Update / the panel's Apply — plan (or the panel's already-cached one), refuse (flash + status line,
  no undo step), else `begin_change` → `apply` → `end_change` and select every new border shape (a lone one
  through its row). `_apply_layer_borders(ids, recipe, what)` is its multi-layer twin (the multi menu's Add and
  Paste): it plans EVERY target first, skips the refused (named in the status line) and applies the rest as ONE
  undo step. Colour uses the rewind idiom (`RecolorSession.commit`), snapshotting fill AND gradient of every
  outline (`FaceStore.set_fill` drops a gradient).
- **Feedback goes through the status line**, the app's one transient-message channel
  (`_status.set_action_result("Layer Border: ...")`, 4 s): added / updated / recolored / removed / style copied,
  every refusal ("Nothing to outline in 'Layer 6'") and a batch's skipped layers. The row flash
  (`PanelRow.flash_warning`, a red outline for 1.6 s whose text is only a tooltip) stays but was never enough on
  its own: a menu item that "did nothing" is what this fixed.

### The settings panel

`ui/layer_border_panel.gd` (`LayerBorderPanel`) is the dense (TALL) operation page of the bottom `ContextDock`
(`CONTEXT_DOCK.md`; it was a top-left floating overlay), mutually exclusive with the other op pages
(`editor_shell._close_op_pages`; Esc cancels it; every document
switch and every undo closes it, because its draft, plan and ghost describe a document that just changed). It
holds no document: the shell seeds it (`open`), reads the draft back (`recipe()`), feeds it the report and owns
the ring-colour `ColorEditPopup` (`_lb_color_popup`, draft only; `_lb_color_ring` -1 = disarmed, cleared BEFORE
a hide because the popup commits on a PENDING one). Layout, left to right: the title bar names the layer with a
dim **scope line** after it ("robe · Wraps 14 shapes, 2 Lines · robe, borded", `LayerBorderText.scope_line`);
the Controls zone runs THREE columns -- **Rings** (swatch, width spin, × — ring 0 has no ×; "Add ring" up to 4) |
**Corners** (Round / Miter / Bevel), **Gaps** (Auto / Keep all / Fill all / Up to + px spin), **Smooth** slider and
**Copy / Paste / Remove** | **Wrap** (Sub-layers / Strokes / Lines), **Merge** (px), **Min piece** (px²) and an "N shapes
excluded — Include all" row (only while some are); the report line is the page's readout (`READOUT_W_NARROW` 160 px,
`ContextPage.set_readout_width`); and the Actions column holds **Preview** (only while the preview is manual), Reset,
Cancel and the main button. Every control edits the draft and, after a 0.15 s debounce, emits `changed`.

**The page must fit a ~900 px canvas column with nothing scrolling** (user report, 2026-10-05: four sections at
190-200 px plus a 240 px readout overflowed it -- Merge / Min piece / Smooth were clipped and Wrap / Style hidden
behind a sideways scroll). Three columns of 170-195 px and the narrow readout need ~580 px of the ~600 px the Controls
zone gets at 905 px, and every column stays under the 200 px body height even with four rings, the Up to box and
the exclusions row. `layer_border_panel_test.gd` pins both axes at 905 px (`_overflow`); a new control must fit
there or go in an existing column.

- **The panel follows the active layer.** `_set_active_layer` ends with `_follow_active_layer_in_border_panel`:
  an open panel on another layer retargets (`_show_layer_border_panel(id, "retarget")`, `[lborder] retarget L5 ->
  L2`) — a layer row click, a shape row click, a new layer. An unapplied draft is dropped, like Cancel.
  `_show_outline_on_layer(id)` (badge, menus, key 0) and `_open_layer_border_panel(id)` (Settings…) make `id` active FIRST, so the panel, the status bar and
  the Layers highlight always agree on one layer. `_refresh_for_document` closes the panel before anything else, so
  a document swap never retargets.
- **An empty layer is explained, never silently refused.** `LayerBorder.refusal` is checked cheaply (no plan)
  on every refresh: nothing to wrap (an empty layer, every shape excluded) shows `LayerBorderText.empty_hint` in
  the report line in the NORMAL colour — what a border wraps and where the art is ("'Layer 6' has no shapes or
  Lines yet … Its parent 'robe' has 14 shapes: click it in the Layers panel", or "Sub-layers is off though they
  have art", or "Include all") — with no ghost and the main button disabled. A real problem (an instance layer,
  every piece under the minimum size) keeps the warning colour. `LayerBorderContent.scope` counts the art by the
  very predicates `collect` samples by, without sampling.
- **The main button says what it will do** (`LayerBorderPanel.ApplyMode`, worked out by the shell from the
  session): **Add Border** (no border yet), **Update Border** (the draft IS the layer's recipe: regenerate from the
  current art — a border is generated, so this is how it follows edited art), **Recolor** (only ring colours
  changed: hand edits survive) or **Apply** (geometry settings changed: regenerate). The report line says what each
  does to hand edits. `LayerBorderSession.paint_only` excludes the unchanged draft, so the four are disjoint.
- **`LayerBorderSession`** (`features/layer_border_session.gd`, pure, unit-testable) holds the layer, the DRAFT
  and the plan for it: cached until the draft or the document changes, and TIMED (`last_ms`).
  `paint_only(doc)` = the layer has a border, the draft is `geometry_equals` its recipe and not `equals`;
  `unchanged(doc)` = `equals`.
- **The preview is a ghost, never a document edit.** `LayerBorder.plan(doc, layer, draft)` is pure, so each tick
  re-plans the draft and `LayerBorderGhost.build(doc, layer, plan)` turns it into canvas arrays — the plan's own
  regions (`RingRefit.sample_ring`, the subpaths `apply` will mint) filled through `FillTriangulator`,
  outermost ring first. `CanvasView.set_layer_border_ghost(layer, rings, colors, indices, hidden_fids)` draws
  them at the BACK of that layer's face loop (`_ghost_layer_back`: the exact z-slot `apply` sends the real
  border to, so the art paints over the rim as it will) and hides the layer's current border faces
  (`_ghost_hidden`) for as long as it is armed. A ring whose current shapes are hidden gets no ghost (Apply
  keeps it hidden); a refused plan builds nothing and hides nothing. Every other ghost setter,
  `clear_shape_ghost` and a document switch reset it.
- **A plan can take minutes on a huge imported layer** (the bench table: `testing/Imported`), so a preview only
  runs UNASKED while the art is small and the last plan was fast: `LayerBorderSession.auto_ok` judges the art
  BEFORE planning with `LayerBorderContent.stats` (regions ≤ `AUTO_PREVIEW_REGIONS` 64, sampled points ≤
  `AUTO_PREVIEW_POINTS` 8000 — anchors do NOT predict the cost: a 1024-anchor layer took 160 s, a 1772-anchor one
  6 s) and `last_ms ≤ PREVIEW_BUDGET_MS` 400. Past either the ghost drops, the report says why and the **Preview**
  button plans on demand; the main button always plans (a deliberate wait) — and reuses the plan the preview
  already made.
- **Apply** (`_on_lb_apply`): a colour-only draft recolours through `LayerBorder.recolor_ring` per changed ring
  (hand edits survive); anything else refuses on the panel first (no undo step, the panel stays) or generates
  through `_rebuild_layer_border` with the cached plan — Add, Update and Apply alike. One undo step either way, and
  the panel closes. **Cancel / Esc / × / closing the Outline section** leave the document untouched.
- **A model change under the open panel** (a shape excluded, an edit on the canvas) queues one coalesced
  re-plan (`_queue_lb_replan`, the `_queue_fit_replan` idiom) and refreshes the excluded count; the panel
  closes when its layer is gone.

### Style clipboard and Remove

- **Copy style** (the panel) copies the DRAFT the controls show into `_border_style_clip` — session-only, never
  the document, so no undo step. **Paste style** loads it into the draft (`LayerBorderPanel.load_recipe`): an edit
  like any other — the ghost previews it, the main button commits it. The multi-layer menu's **Paste Border
  Style** instead commits at once: it sets each target's recipe and **generates** the border (added where there is
  none, regenerated where there is — a hand-edited border is replaced, as by Update), one undo step; a layer whose
  plan refuses (nothing to wrap) is skipped and named in the status line, the rest still paste.
- **Remove** (the panel, or the border row's "Remove Layer Border") = `LayerBorder.remove`: deletes every ring's
  shapes in ONE undo step; the recipe stays on the layer, so adding the border again comes back with its
  settings. With no border it is a no-op that costs no undo step. It closes the settings panel when it is open
  on that layer.

### Per-shape exclusion

"Exclude from Layer Border" sets `FaceData.layer_border_excluded` on the shape (`_on_shapes_layer_border_excluded`:
`record_change`, `_mark_dirty`, a `[layers] layer_border_excluded` line; a no-op costs no undo step). The border is
generated, never live, so the flag takes effect on the NEXT Update / Apply — the open panel's ghost does follow
it (the model change re-plans). A Line cannot be excluded on its own: only the **Lines** source toggle governs
them (a known gap).

### The page in selection mode (the Outline merge, 2026-10-06)

The same page also outlines a SELECTION (`LayerBorderPanel.open_selection`, `OUTLINE.md` "Wrap = Selection"): the title reads "Outline
Selection", the main button "Create Outline" (`ApplyMode.CREATE`), Sub-layers / exclusions / Remove are hidden, the session holds the
frozen `OutlineSource` (`LayerBorderSession.open_selection`, `is_selection()` — `paint_only` / `unchanged` are false), the ghost sits
directly behind the backmost shape (`CanvasView.set_outline_selection_ghost`) and Create mints ordinary shapes (`OutlineSilhouette`),
nothing remembered on a layer.

### Logging

`[lborder] open L<id> rings=N border=<bool>` ("Settings…"), `[lborder] retarget L<old> -> L<new>`, `[lborder] cancel` (X, Esc,
Cancel; closing the Outline section closes the page without a line, `[stroke] close` is logged; the Outline's own scope changes log `[outline] scope=shape|layer auto|manual|request`), `[lborder] apply L<id>` (`: recolored` / ` refused: <why>`),
`[lborder] style copied L<id>: N ring(s)`, `[lborder] style pasted into L<id>`, and — Verbose log only —
`[lborder] preview L<id> N outline(s) <ms>ms` / `preview L<id> refused: <why>`; the layer-side actions keep `[layers]
layer border …` lines (`added`, `removed`, per-shape `layer_border_excluded`, the multi menu's `layer border x2:
L[..]`). `SESSION_LOG.md` "Toolbar coverage".

## Cascades

Everything a compound shape does (`COMPOUND_SHAPES.md`) applies. On top of that:
- `TopologyOps.duplicate_layer` copies the flag, its ring and the recipe onto the copy;
  `promote_compound_primary` and `split_disconnected_compound` carry the ring with the flag.
- `move_shape_to_layer`, `move_selection_to_layer` (only on a real layer change) and
  `merge_layer_down` clear the flag and the ring (`TopologyOps._clear_layer_border`) — on another layer it
  outlines nothing, and that layer's Update would otherwise silently delete it. It stays one shape (with
  its parts, if it was gap-split).
- Fit Canvas strips every ring and rebuilds them from the recipe, keeping each ring's hidden state.
- Clipboard paste copies only specific fields, so a pasted border is a plain shape.

## Known gaps

- **Translucent art shows the border colour through it** — the silhouette is solid behind the art, by
  design (the user's call over a ring-with-holes).
- **Layer Component instances**: `ComponentOps` remaps `part_of` but not the flag, so an instance's copy
  is one plain compound.
- **Split / Hull / Subtract**: Hull and Subtract refuse compound members; Split keeps both halves in
  the compound (`COMPOUND_SHAPES.md`).
- **Lines cannot be excluded one by one** — only as a group, through the recipe's Lines toggle. Excluding
  a shape (a persisted flag) takes effect on the next Update / Apply, never live.
- **Miter** is Clipper's own, limit 2: a very sharp corner is squared off, not run to a point.
- **Merge distance and stacked rings are slower** on big layers (an extra union + shrink, about N× the plan
  for N rings). The panel times the plan and stops previewing unasked past `PREVIEW_BUDGET_MS`; a huge
  imported layer is never planned unasked at all (its plan is minutes — measured, unchanged by this work).
- **Paste and Update regenerate**: the multi-layer menu's Paste Border Style and the panel's "Update Border"
  discard hand edits to the border (the panel's Paste style only loads the draft, so it commits like any Apply:
  a colour-only difference recolours, anything else regenerates). The button's label and the report line say so.
- **The border is not told the art changed**: it is generated, so editing the art leaves it stale until Update
  Border. There is no staleness marker on the row badge (a "border is out of date" signal would need a stored art
  signature).
- **An unapplied draft is dropped when the active layer changes** (the open panel follows it): the ghost makes
  the draft visible, Apply / Cancel are one click away, and keeping drafts per layer was judged not worth it.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**A Layer Border is generated, never live-linked — one shape per separate piece of the silhouette;
Update rebuilds them all from the layer's recipe.** (Amended 2026-09-26: it was ONE compound shape for
the whole layer, separate pieces as disjoint parts — which broke the rule that a shape is one connected
piece.) The settings panel's "Add Border" unions the layer family's visible art (faces, their strokes,
Lines) and grows it by `width` export px (÷ `px_per_cell`), sent to the BACK of the layer so the art
paints over it and only the rim shows. Each separate piece of that silhouette is its own border shape
(primary `FaceData.layer_border`, one row each, `border`, `border_2`, ...); a genuine enclosed gap at
least as wide as the border itself splits its piece into hole-free parts of that piece's ONE compound
(`RegionBool.split_holes` — the grid model has no holes; a narrower one is filled in,
`LayerBorder._narrower_than`). v1 minted a band plus a Hole per piece (16 border rows + 16 hole rows on
a belt) and was rejected — never go back to bands and holes. Each is then
an ordinary, freely-editable shape: "Update Border" and the settings panel's Apply regenerate from
the layer's `LayerData.border` recipe (discarding hand edits), the row's colour swatch only repaints.
(Amended 2026-10-03: the recipe grew from width + colour to rings, corner style, gap rule, merge distance,
minimum piece, smoothness, source toggles and per-shape exclusion, edited in the settings page of the bottom dock on a
DRAFT with a live GHOST preview — the preview never touches the document. Amended 2026-10-04: ONE home — a
Mode bar "Layer Border" toggle opens that panel on the ACTIVE layer, which it follows (2026-10-06: the Outline section's Layer scope, whose "Settings…" opens it); a row badge
marks a bordered layer; the layer menu keeps one "Layer Border…" item; an empty layer is explained in the panel
(never a bare refusal) and every outcome and refusal reaches the status line, the app's one transient-message
channel — a refusal shown only as a row flash read as "Add does nothing".) Deliberately never live-linked
(never resynced every tick). `LayerBorder.plan` is pure — it drives the ghost AND Apply — and runs BEFORE
`begin_change()` so a refusal pushes no undo step. **One of three vertex-placing features allowed below
`snap_decimal`'s 0.1 grid** (the others are Subtract's exact junctions and Mirror Shape's on-axis
splits, both curve crossings): its rings snap to 0.01, since 1px is 1/8–1/16 of a cell. Chained booleans
go through `RegionBool` (keyholes between steps, holes read off Clipper's WINDING -- never a
nesting-depth point probe, which filled a whole hole back in on real art -- a split of Clipper's
self-touching output), never `FaceStroke.difference`'s ring-by-ring loop. `RegionBool.grow` is one
`classify` over the offset rings, no boolean chain. Full detail in `.claude/docs/LAYER_BORDERS.md`.
