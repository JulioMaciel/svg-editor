# Layer Outlines — generated silhouette shapes behind a layer's art (one per separate piece)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

Pick a layer in the Layers panel and enter **Outline mode** (the Mode bar's last button, or key **0**) on its **Layer**
face: the page of the bottom dock names that ACTIVE layer, previews the rim as a ghost, and its main button reads **Add Outline** /
**Update Outline** / **Recolor**, next to **Export as Shape** and **Remove Outline** (greyed while the layer has none). (The layer row's badge and its right-click
**"Layer Outline…"** open the Outline on the Layer face too, "UI" below.)
The editor
mints the silhouette of every visible shape in the layer **family** (the layer plus its direct sub-layers)
grown by `width` grid units (0.3 `#0a0906` by default), sent to the **back** of the layer. The art paints over it, so
only the grown rim shows — an outline around the art. A layer with nothing in it (an empty new sub-layer) has
nothing to outline: the panel says so and where the art is, instead of a bare refusal.

What the outline does is the layer's **recipe** (`OutlineRecipe`, "Recipe" below): up to four stacked
**rings** (each its own width and colour, each wrapping the one before it), the corner style, what an
enclosed gap does, a merge distance and a minimum piece size applied to the art first, which sources count
(sub-layers, face outlines, Lines), per-shape exclusion, the crack rule and the fit Smoothness. The defaults are the plain
0.3-unit dark round rim, so a layer nobody configured behaves as it always did.

**One outline SHAPE per separate piece of the silhouette** (2026-09-26): a grid shape is one connected
piece, never a compound of disjoint outlines (`COMPOUND_SHAPES.md` "What it is"). A belt's segments that
do not touch get one outline shape each — `outline`, `outline_2`, ... — all flagged `layer_outline`, and none of
them listed in the Layers panel (below). Pieces closer than 2w still fuse into one outline (the silhouette's final
union), so they are one shape. A piece with an enclosed gap is ONE shape split into touching parts.

After that each is an **ordinary shape** on the canvas. The user may drag its vertices, bend its edges, repaint it,
rename it, delete it (a canvas pick in Shape mode selects it) — **but it has no Layers-panel row or tile** (user rule,
2026-10-07, the screenshot of a "robe" layer listing its own black silhouette beside the robe): the layer's **badge**
stands for it, and everything that acts on the layer's outline as a whole lives on the Outline page's Layer face:

- **Layer Outline…** (the layer row's menu and badge) — open the settings page on the layer's recipe ("The
  settings panel" below).
- **Update Outline** (the page's main button while its draft is the layer's recipe) — deletes every outline shape of
  the layer and regenerates them from the layer's recipe. Every hand edit (geometry *and* paint) is discarded. This is
  the only way it ever follows the art: there is **no live link**.
- **Ring colour / width** — the page's Rings column edits the draft; a colour-only change commits as **Recolor**
  (geometry untouched, so a hand-edited outline survives it).
- **Remove Outline** (the page's Actions column, next to Export as Shape; greyed while the layer has no outline, hidden on
  the Selection wrap — it sat as a small "Remove" in the Style row until 2026-10-08, where it was not found) — deletes every
  ring's shapes, "Style clipboard and Remove" below. Copy / Paste Outline Style live in the page.
- **Export as Shape** (the page's Actions column, Layer wrap only; user request, 2026-10-08) — turns the outline into
  ordinary shapes of the layer: same pixels, but the layer keeps no outline and the shapes get Layers-panel rows,
  "Export as Shape" below.

`LayersPanel._refresh_layer_shapes` filters `FaceData.layer_outline` primaries out of every list it builds, so
the List rows, the Grid tiles, the auto-expand test and the "Shape N" numbering all skip them; a canvas selection of one
lights no row. A hand-deleted outline shape is removed on the canvas (it has no row to delete from).

**The contrast with a face's outline** (`SHAPE_OUTLINES.md`; the per-shape Border that used to be the other live
outline was retired into it, 2026-10-06): an outline is a property resolved at draw/bake time. A Layer Outline is
generated once and then left alone — generated, then an ordinary authored shape.

## History — why not v1

The first version (commit `5655c83`) minted a **band** (offset ring minus the art) per disconnected
piece of art, each its own face with its own Hole face where the art was. On a converted SVG layer of
16 separate pieces that meant 16 `outline_N` rows plus 16 `hole` rows — rejected. v2 made the whole
layer's silhouette ONE compound shape, its separate pieces disjoint parts of it. v3 (2026-09-26, the
user's "a shape cannot be separated pieces") keeps v2's solid silhouette — no bands, no holes — but
mints one shape per separate piece. The 16-segment belt is 16 `outline_N` rows again, the cost of the
rule; the 16 hole rows that sank v1 do not come back (a kept gap is a hole RING of its piece's one face now, 2026-10-10 --
not a second row).

## Data model

- `FaceData.layer_outline: bool` — this face is an outline shape's **primary**; a layer has one per
  separate piece of each ring (`LayerOutline.primaries_of(doc, layer, ring = -1)`; `primary_of` is the
  first in paint order, `outline_faces` every face of every one, `ring_of` a face's ring). Sparse in JSON.
- `FaceData.layer_outline_ring: int` — which ring of the recipe an outline primary is (0 = the rim next to
  the art). Primary only: a part reads it through its primary. Sparse in JSON.
- `FaceData.part_of: int` — set only on an OLD file's outline: a gap used to split its piece into compound **parts**
  of the piece's primary (`COMPOUND_SHAPES.md`); a new outline never has one. Sparse in JSON.
- `FaceData.layer_outline_excluded: bool` — the user excluded this SHAPE from its layer's outline (`FaceStore
  .set_layer_outline_excluded`; `OutlineContent.is_excluded`). Set on a compound's primary, its parts
  inherit it at read time. Only a SHAPE: a Line is left out through the recipe's `include_lines`, as a group.
  Takes effect on the next Update/Apply (the outline is generated, never live). Carried wherever
  `tint_target` is (Subtract, Mirror, Split, layer duplicate, compound primary hand-over) and a compound
  merge refuses two pieces that differ in it. Sparse in JSON.
- `LayerData.outline: OutlineRecipe` (`documents/outline_recipe.gd`) — the **recipe**. `rings[0]`
  is the rim next to the art: `width_cells` 0.3 / `color` #0a0906 by default (changed from 1.0/WHITE
  2026-09-21). It lives on the layer, not the faces, so Update genuinely overwrites a hand repaint too,
  and the settings outlive the outline being deleted. JSON is **flat and sparse**: ring 0 keeps its original
  keys `outline_width_cells` / `outline_color`, every other field is a `outline_*` key beside them, and a
  default layer writes none of them -- so existing documents load unchanged (no migration, no
  `FORMAT_VERSION` bump). `duplicate()` is deep, `equals()` compares everything, `geometry_equals()`
  everything but the ring colours, `normalized()` clamps (what `plan` runs on).
- A **genuine enclosed gap** of the silhouette (the inside of a belt ring, a donut's hole) stays open as a HOLE RING
  of its region's one outline face (`FaceData.holes`, `HOLES.md`; 2026-10-10 -- it used to split the piece into
  compound parts). A gap the rule fills is no hole.
- **The gap rule** (`OutlineRecipe.gap_fill`, `LayerOutline._keeps_gap`). AUTO, the default, fills a gap
  **narrower than the ring's own width** (`RegionBool.narrower_than`: the hole can't hold a disk of
  diameter `w` anywhere, i.e. `offset_polygon(hole, -w/2)` is empty). A gap only slightly wider than 2w
  before the grow survives as a speck or a sliver, which reads as noise next to a rim of that same width.
  A shape test rather than an area floor, so a long thin sliver goes too, not just a tiny speck; the floor
  scales with the width (a 4px outline fills gaps a 1px one keeps). KEEP fills nothing (only a Clipper
  sliver under `MIN_AREA`), UP_TO runs the same test at the recipe's own `gap_fill_px`, FILL_ALL fills
  every gap and absorbs an island that sat in one (`_solid`: otherwise a second, overlapping shape).
- No `FORMAT_VERSION` bump — the outline precedent: absent sparse fields keep every existing
  document byte-identical, so no content hash or export cache entry shifts.

## Recipe — `documents/outline_recipe.gd` (`OutlineRecipe`)

| Field | Values | Default | Effect |
|---|---|---|---|
| `rings[]` | 1–4 × {`width_cells` 0.02–4, `color`} | [{0.3, #0a0906}] | ring k = ring k-1's silhouette grown by its own width; each ring is its own set of outline shapes |
| `join` | `FaceData.OutlineJoin`: Round / Miter / Bevel | Round | the corner of the grown rim (`FaceOutline.geometry_join`) |
| `gap_fill`, `gap_fill_cells` | Auto / Keep / Fill all / Up to N units (default 0.15) | Auto | the gap rule above |
| `merge_cells` | 0–4 | 0 (off) | `OutlineContent.close`: pieces closer than this fuse, notches and gaps narrower fill |
| `min_piece_cells2` | 0–16 (cells²) | 0 (off) | `OutlineContent.drop_small`: a piece of art under it (after any merge) gets no rim |
| `cracks`, `cracks_cells` | Off / Auto / Up to N units (0.02–4, default 1) | Off | `CrackSeal`: bridge the thin V where two shapes meet ("Crack seal" below) |
| `smoothness` | 0–1 | 0.5 = the original fit | `LayerOutline.fit_tol`: the fit tolerance from ×1/5 to ×5 of the default |
| `include_sublayers/outlines/lines` | bool | true | which sources `OutlineContent` collects |

Every distance is in grid CELLS ("units", 2026-10-13; it was export px ÷ `px_per_cell`), so an asset rescale carries the recipe: `TopologyOps.scale_whole_document` calls `OutlineRecipe.scale(factor)` on every layer (min piece × factor²), then Fit rebuilds the rim from it. The UI suffix is `OutlineRecipe.UNIT_SUFFIX` (" u"). Stored data was migrated once (FORMAT_VERSION 59; every layer that had a recipe or a generated outline got explicit `*_cells` keys). `plan` runs on
`normalized()`, so a stray spin value or a hand-edited document never reaches the geometry.

## Units and the 0.01 grid — the one exception to `snap_decimal`

A rim is a few hundredths to a few tenths of a cell -- finer than the 0.1 vertex grid every other feature snaps to
(`TopologyOps.snap_decimal`), which would crush a rim that thin to 0 or 0.1 cells. So the outline's rings snap to
**0.01** (`LayerOutline.SNAP_PER_CELL`, `RingRefit.snap_point`). The only vertex-placing feature
allowed below 0.1. Off-grid vertices stay fully editable.

## Geometry — `features/layer_outline.gd` (`LayerOutline`) + `features/region_bool.gd` (`RegionBool`)

`LayerOutline.plan(doc, layer_id, recipe = null)` is **pure** (null = the layer's own recipe, otherwise a
draft — the panel's); `apply(doc, layer_id, plan)` commits it, records the plan's recipe on the layer and
returns ring 0's largest primary id — ShapeSubtract's split, so the shell can refuse BEFORE
`begin_change()`.

**Content** (`OutlineContent.collect`): every face in `family()` passing `is_content_face` (not hidden,
not a member of ANY layer's outline compound, 3+ loop, not excluded by the user) as its sampled boundary;
plus, as the recipe's source
toggles allow, the band of every face Outline (`FaceOutline.resolve` — an OUTSIDE/CENTER outline reaches past
the fill; a HOLED face contributes `FaceOutline.covered` instead, its fill grown by the reach, so the band rims its
hole rings as the canvas and the bake paint it, 2026-10-10) and every Line (`FaceOutline.resolve_open`). A sub-layer whose own `visible` flag is off is skipped
(and all of them when `include_sublayers` is off); the target layer's own visibility is ignored. Curves are
sampled **adaptively** (`FaceBoundarySampler.face_polygon(doc, f, flatness)`, the shared `Bezier` flatness
rule) to within a quarter of the *finest* ring's fit tolerance — the frozen `CURVE_STEPS` (12) leaves more
chord sag than a 1px rim tolerates, and a fixed higher count paid 4x the points on every big shape.

**The silhouette**: the art is `U = drop_small(close(union(content), merge_px / 2), min_piece_px2)` (`close`
and `drop_small` are the identity at their defaults). Ring 0 wraps `U`; every further ring wraps the previous
ring's silhouette **with its filtered gaps already dropped**. A ring of width `w` is `O = union(grow(s, w)
for s in what it wraps)`. Growing each *merged* region (not each face) is what shrinks the wrapped region's
own holes correctly; the final union fuses the rims of two pieces closer than 2w into one outline. Each
region's remaining gaps (those the gap rule keeps) stay its holes, so `plan` emits one
`{"outer": SvgSubpath, "holes": Array[SvgSubpath], "area", "ring", "tol"}` region per separate piece of the
silhouette: `ring` is the recipe ring, `area` the NET area (outer minus holes), regions largest first within a ring,
ring 0 first; each carries its own ring's fit tolerance. One region = one outline shape.

**True round corners** (2026-10-03). Godot's Clipper flattens a round join's arc to a fixed ~0.25-unit
tolerance and never finer than a quarter of the offset, so at 1x a rim of half a cell or less rounds a sharp
90° corner off as a single **chamfer** 0.29 × the offset inside the true arc (a 5px rim at 16 px/cell: ~1.5px).
`RegionBool.grow`/`shrink` take a `detail` factor that offsets in a `detail`-times scaled space (ring and
offset multiplied, result divided back): the arc tolerance falls to 0.25/`detail`. `LayerOutline.arc_detail(tol)`
asks for a sag of a quarter of the fit tolerance (`1/tol`, capped at 1000). Only the Layer Outline uses it —
`FaceOutline`'s own bands keep `detail` 1, so a lone face's outline is unchanged. This changed the default
output of a layer whose art has sharp corners (rounder rim), the one place the new defaults differ from the old.

**Crack seal** (`features/crack_seal.gd` `CrackSeal`; recipe `cracks`; user request, 2026-10-08, after hand-cleaning
`maga5.5/robe`'s outline). Where two shapes of the art meet on the silhouette (a shoulder, a waist side) the grown rim keeps
the sharp concave corner the art has there, so a thin V of background cuts into the rim — a "crack". `_plan_ring` seals it
right after the union of the grown regions: `CrackSeal.seal_region` per region, a re-union when anything was bridged, THEN
`_solid` / the gap rule / the hole split, so the next ring wraps the sealed silhouette and every ring seals with its OWN
width (`crack_mouth`: Auto = `AUTO_MOUTH_PER_WIDTH` 3 × the ring's width, Up to = the recipe's px). A crack is a run of the
ring, between two (densified, `densify_step`) vertices, that:
1. has a chord of at most `mouth` and keeps every point between on the material side of it (the unwrapped turning angle of
   `p_k - p_i` stays in a half-turn window — O(1) per step);
2. does not **flare**: no point lies past either end of the chord by more than `FLARE_TOL` (25%) of it — a bottle-necked bay
   would otherwise be filled whole through its neck;
3. dips at least `MIN_DEPTH_PER_WIDTH` (¼ ring width) below the chord;
4. holds one **sharp concave vertex** (`SHARP_TURN` 60° turned at one vertex): the rim's sides cross at an apex where two
   shapes meet, while the smooth bottom of a notch in the art itself turns over many small steps. Measured on the robe: its
   six cracks turn 85–173° at the apex, its two neckline notch bottoms 21° at most. Without this rule Auto at 3× flattened the
   neckline notches.

The run is replaced by its chord; the longest run goes first, runs may not overlap or be crossed by a chord (bbox prefilter),
and the ring is swept again up to `MAX_PASSES` 6 (a double crease). The path is bounded by `MAX_PATH_PER_MOUTH` 8 mouths (a
bound on the work: a thin V's two sides are several mouths long — at 3 a V under ~40° only half-sealed, in a staircase of
passes). A crack that reaches a HOLE is a thin spike of the hole: holes are sealed reversed. An **inner corner of the art**
(an L, a plus) is a crack too once it is narrower than `mouth`: it comes out chamfered — the setting is Off by default for that
reason, and Up to is the dial. Why not the neighbours: **Merge** closes the ART, so the crease where two shapes meet stays;
a morphological close of the RIM wide enough for the crease also fills the neckline notches (1.5× left a dip, 2× filled
them). OFF (the default) takes no code path (`mouth > 0.0`), so plans, goldens and stored documents are byte-identical; the
robe plans in ~45 ms and seals in ~60 ms (`tools/bench_layer_outline.gd -- --seal`). The plan reports `cracks` (the bridges
made, all rings) for the logs; `OutlineSilhouette` (Wrap = Selection) seals from the same draft.

**Band** (`OutlineRecipe.band`, the panel's "Band" box on the Gaps row; 2026-10-10, once a band could be ONE face
with hole rings, `HOLES.md`). Off (the default) takes no new code path: plans, goldens and stored documents are
byte-identical. On, `_plan_ring` still computes the SOLID silhouette `kept` (it is what the next ring wraps, what
the gap rule and Cracks act on), and only what is MINTED changes (`_band`): `kept` minus what the ring wraps eroded
by an underlap (`RegionBool.shrink`), one region per separate piece of that, each refit like a solid one. The inner
edge therefore lies a hair UNDER the art -- `BAND_UNDERLAP` (0.0625 cells, never less than 2 x the fit tolerance, capped at
half the ring so a thin rim keeps a body) -- so no crack of background shows between the art and its rim, and a
translucent art shows only that margin of the rim colour. A belt's art gives its outer rim (a hole = the art) AND a
rim round the gap (a hole = the open gap): two shapes; a gap the rule filled is no hole and mints as a solid piece.
A ring wraps the previous ring's SOLID silhouette, so ring 1's band reaches under ring 0's. A band whose refit rings do
not hold (`HoleFit.rings_fit`, `_refit_regions(checked)`) mints that ring SOLID instead and the plan counts it in
`"band_fallbacks"` (logged ` band=1 fallbacks=N`). Expand to Shapes builds its own recipe, so it is never a band. Cost (`tools/bench_layer_outline.gd -- --band`): about 1.2-2.5x the solid plan (human/body 50 -> 92 ms, maga5.5/head 2.0 -> 2.5 s).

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
   still winds as a hole. `LayerOutline._drop_collinear` then removes the split point left on a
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
width, never finer than 4×tol), fitted at `tol = LayerOutline.fit_tol(w, smoothness)` (at the default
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
a handful of anchors — pinned by `layer_outline_test.gd::test_a_curved_shape_gets_an_even_curved_rim`.
Typical layers of the shipped library plan in 0.1–0.3 s, the heaviest converted-SVG layer
(`maga4_copy_grid/hair`, ~14k content points) ~1.7 s — fine for an explicit action, far too slow for a
live link. `tools/bench_layer_outline.gd` times `plan` against every layer of the real store (`-- --rings`,
`-- --merge` add the heavier recipes): the true-round arcs cost 0–20% on the mid-size layers and nothing
measurable on the heavy ones, and one huge imported layer (`testing/Imported`, minutes) is unchanged — which
is why the panel never plans such a layer unasked (`OutlineSession`).

## Apply — z-order

`apply`:
1. records the plan's recipe on the layer;
2. deletes every outline shape on the layer, every ring (every `layer_outline` primary; `delete_shape` takes
   its parts along), noting which rings had a hidden shape;
3. mints one shape per plan region of each ring (`OutlineMint.mint_ring`; `layer_outline`,
   `layer_outline_ring`, name deduped from `LayerOutline.ring_name`: `outline`, `outline_2`, ... for ring 0,
   `outline_ring_2`, ... for the next), a kept gap a hole ring (`FaceStore.set_holes`) of that one face; all **fresh**
   vertices (`RingRefit.mint_loop`), never shared with the art, filled with the ring's colour; returns ring 0's
   largest face;
4. a ring whose old shapes were hidden stays hidden (a ring that is new comes up visible);
5. `send_to_back`s every new face, so they sit behind every face of the layer — and, sub-layers
   always painting above their parent (`LayerStore.add_sub_layer`), behind the whole family. Rings are
   minted outermost first, so ring 0 ends up frontmost of the outline, the art in front of it.

`LayerOutline.remove(doc, layer)` deletes every ring and keeps the recipe; `recolor_ring` /
`set_ring_fills` repaint one ring (geometry untouched) — the row swatch edits its own ring.

Picking: the art is in front, so a click on the art picks the art. A click inside an enclosed gap
hits no outline piece at all -- there is nothing there -- so the body showing through a belt ring
stays clickable.

## Drawing — history of the holed outline (2026-09-20)

Until FORMAT_VERSION 55 an enclosed gap was an alpha-0 `hole_of` face, and an outline with several of
them drew through the canvas's bridged hole fill. Two real bugs came out of that: a bridge that ran
through the wrong copy of an earlier bridge's corner (fixed in `SvgFlatten.bridged_polygon`, which
still serves the SVG kind), and refit hole rings that looped at sub-0.1-cell features and so failed
ear clipping only at some zooms. The second is why `LayerOutline._refit` judges its result *as
`mint_loop` will store it* (`_minted_ring`) at `SIMPLE_CHECK_UNIT` (1024 px/cell) and walks a ladder:
the fit, the fit with only its crossing segments straightened (`RingRefit.untangle`), each snapped to
0.01 and then left unsnapped; the flat ring (snapped, else verbatim) is the last resort. That rule
still holds for every ring (outer and hole). A gap is a hole ring of its face (`HOLES.md`), so the canvas fills it
through `FillTriangulator.holed` (the ghost does too, `OutlineGhost`).

## UI

One home, a few entry points. The Outline page's **Layer face** (the Outline merge, 2026-10-06; its own block of the Paint
column's section until the dock move, 2026-10-07) is the settings page below: where a layer's outline is added, updated,
removed, edited, recoloured, copied and pasted. Everything else only opens the Outline on that face.

- **The Outline page's Layer face** (`LayerOutlinePanel`; the Mode bar's "Layer Outline" toggle it replaced sat under Outline in
  the ToolBar column until 2026-10-05 and in the Mode bar until 2026-10-06): titled "Outline" with the Shape | Layer switch in
  the title bar, it names the **active layer** (the one highlighted in the Layers panel and named in the status bar) and what
  it wraps (`OutlineText.scope_line`, or why there is nothing to wrap), and its main button is **Add / Update Outline** /
  **Recolor** (`LayerOutline.refusal` says when it cannot; one undo step, `LayerOutlineFace.rebuild`). Opening it PLANS the
  active layer's draft at once (the manual-Preview guard keeps a huge layer from planning unasked). The face is the page of
  **Outline mode** (`OUTLINE.md` "Outline mode"): the mode's Shape | Layer switch picks it (and makes canvas clicks pick
  layers). It stays open while the mode lasts: **Apply / Create / Remove re-open it fresh** on the active layer (the main
  button then reads Update), **Cancel reverts the draft**, **Esc** reverts an edited draft; the page's X, another Edit mode or
  another op page ends the mode and closes it. **Key**: `ShortcutActions.MODE_OUTLINE`, default the non-numpad **0**
  (rebindable like every action) enters / leaves Outline mode; bare 0 used to be "Cycle curve kind": that default moved to
  **Shift+0** (`test_defaults_have_no_cross_action_combo_collisions` forbids two defaults on one combo).
- **Layer row badge** (`LayersPanel._Row.set_layer_outline`, fed in `_make_row` from `LayerOutline.has_outline` +
  `OutlineRecipe.summary()`): a ring around a core in its own always-reserved slot left of the
  Component/Instance badge (`_layer_outline_badge_cx`, `_right_reserved_w`). It shows on a COLLAPSED layer too — the
  outline's own rows are hidden then. Tooltip "Layer Outline: 0.3 u -- click to edit"; a left click on it emits
  `layer_outline_settings_requested(layer_id)` before the row selects or drags (like the eye); the shell answers with
  `OutlineController.show_on_layer` (the Outline on the Layer face, held). The shape row's Outline
  badge is a square; this one is a circle.
- **Layer row menu**: ONE item, "Layer Outline…" (grid docs, never an instance layer) →
  `layer_outline_settings_requested(id)`. A multi-layer menu keeps the two batch-only items: "Add Layer Outline"
  (only layers that have art under their own recipe and no outline yet — it never offers what would be refused) →
  `layers_outline_add_requested(ids)` and "Paste Outline Style" (only with a clipboard) →
  `layers_outline_paste_requested(ids)` (`LAYERS_PANEL.md` "Multi-select context menus").

- **Plain shape menu**: "Exclude from Layer Outline" / "Include in Layer Outline" next to Tint Target
  (`shape_layer_outline_excluded_requested(seed_id, value)`; the multi menu emits `shapes_…(ids, value)` for just
  the shapes it applies to). An excluded shape's row/tile draws a small slash over its thumbnail
  (`ShapeItem.set_layer_outline_excluded`, `_draw_excluded_mark`) and its tooltip says so.
- `main/controllers/layer_outline_face.gd`: `LayerOutlineFace.rebuild(layer, recipe, ready_plan = {})` is the one mint
  path behind the page's Apply — plan (or the page's already-cached one), refuse (flash + status line,
  no undo step), else `begin_change` → `apply` → `end_change` and select every new outline shape on the canvas.
  `LayerOutlineFace.apply_layers(ids, recipe, what)` is its multi-layer twin (the multi menu's Add and
  Paste): it plans EVERY target first, skips the refused (named in the status line) and applies the rest as ONE
  undo step.
- **Feedback goes through the status line**, the app's one transient-message channel
  (`_status.set_action_result("Layer Outline: ...")`, 4 s): added / updated / recolored / removed / style copied,
  every refusal ("Nothing to outline in 'Layer 6'") and a batch's skipped layers. The row flash
  (`PanelRow.flash_warning`, a red outline for 1.6 s whose text is only a tooltip) stays but was never enough on
  its own: a menu item that "did nothing" is what this fixed.

### The settings panel

`ui/layer_outline_panel.gd` (`LayerOutlinePanel`) is the dense (TALL) operation page of the bottom `ContextDock`
(`CONTEXT_DOCK.md`; it was a top-left floating overlay), mutually exclusive with the other op pages
(`editor_shell._close_op_pages`; Esc cancels it; every document
switch and every undo closes it, because its draft, plan and ghost describe a document that just changed). It
holds no document: the shell seeds it (`open`), reads the draft back (`recipe()`), feeds it the report and owns
the ring-colour `ColorEditPopup` (`LayerOutlineFace._color_popup`, draft only; `LayerOutlineFace._color_ring` -1 = disarmed, cleared BEFORE
a hide because the popup commits on a PENDING one). Layout, left to right: the title bar names the layer with a
dim **scope line** after it ("robe · Wraps 14 shapes, 2 Lines · robe, borded", `OutlineText.scope_line`);
the Controls zone runs THREE columns -- **Rings** (swatch, width spin, × — ring 0 has no ×; "Add ring" up to 4) |
**Corners** (Round / Miter / Bevel; no header label), **Gaps** (Auto / Keep all / Fill all / Up to + px spin; the **Band** check shares its header line), **Cracks**
(Off / Auto / Up to + px spin — the same idiom as Gaps), **Smooth** slider and **Copy style / Paste style** (no header label: the
Corners and Style labels went when Cracks needed the height, 2026-10-08) | **Wrap** (Sub-layers / Outlines / Lines), **Merge** (px), **Min piece** (px²) and an "N shapes
excluded — Include all" row (only while some are); the report line is the page's readout (`READOUT_W_NARROW` 160 px,
`ContextPage.set_readout_width`); and the Actions column holds **Preview** (only while the preview is manual), Reset, **Export as Shape**, **Remove Outline**,
Cancel and the main button. Every control edits the draft and, after a 0.15 s debounce, emits `changed`.

**The page must fit a ~900 px canvas column with nothing scrolling** (user report, 2026-10-05: four sections at
190-200 px plus a 240 px readout overflowed it -- Merge / Min piece / Smooth were clipped and Wrap / Style hidden
behind a sideways scroll). Three columns of 170-195 px and the narrow readout need ~580 px of the ~600 px the Controls
zone gets at 905 px, and every column stays under the 200 px body height even with four rings, the Up to box and
the exclusions row. `layer_outline_panel_test.gd` pins both axes at 905 px (`_overflow`); a new control must fit
there or go in an existing column.

- **The panel follows the active layer.** `_set_active_layer` ends with `OutlineController.follow_active_layer`:
  an open panel on another layer retargets (`LayerOutlineFace._show(id, "retarget")`, `[outline] layer retarget L5 ->
  L2`) — a layer row click, a shape row click, a new layer. An unapplied draft is dropped, like Cancel.
  `OutlineController.show_on_layer(id)` (badge, menus: enters Outline mode on the Layer face) and `LayerOutlineFace.open(id)` make `id` active FIRST, so the panel, the status bar and
  the Layers highlight always agree on one layer. `_refresh_for_document` closes the panel before anything else, so
  a document swap never retargets.
- **An empty layer is explained, never silently refused.** `LayerOutline.refusal` is checked cheaply (no plan)
  on every refresh: nothing to wrap (an empty layer, every shape excluded) shows `OutlineText.empty_hint` in
  the report line in the NORMAL colour — what an outline wraps and where the art is ("'Layer 6' has no shapes or
  Lines yet … Its parent 'robe' has 14 shapes: click it in the Layers panel", or "Sub-layers is off though they
  have art", or "Include all") — with no ghost and the main button disabled. A real problem (an instance layer,
  every piece under the minimum size) keeps the warning colour. `OutlineContent.scope` counts the art by the
  very predicates `collect` samples by, without sampling.
- **The main button says what it will do** (`LayerOutlinePanel.ApplyMode`, worked out by the shell from the
  session): **Add Outline** (no outline yet), **Update Outline** (the draft IS the layer's recipe: regenerate from the
  current art — an outline is generated, so this is how it follows edited art), **Recolor** (only ring colours
  changed: hand edits survive) or **Apply** (geometry settings changed: regenerate). The report line says what each
  does to hand edits. `OutlineSession.paint_only` excludes the unchanged draft, so the four are disjoint.
- **`OutlineSession`** (`features/outline_session.gd`, pure, unit-testable) holds the layer, the DRAFT
  and the plan for it: cached until the draft or the document changes, and TIMED (`last_ms`).
  `paint_only(doc)` = the layer has an outline, the draft is `geometry_equals` its recipe and not `equals`;
  `unchanged(doc)` = `equals`.
- **The preview is a ghost, never a document edit.** `LayerOutline.plan(doc, layer, draft)` is pure, so each tick
  re-plans the draft and `OutlineGhost.build(doc, layer, plan)` turns it into canvas arrays — the plan's own
  regions (`RingRefit.sample_ring`, the subpaths `apply` will mint) filled through `FillTriangulator`,
  outermost ring first. `CanvasView.set_layer_outline_ghost(layer, rings, colors, indices, hidden_fids)` draws
  them at the BACK of that layer's face loop (`_ghost_layer_back`: the exact z-slot `apply` sends the real
  outline to, so the art paints over the rim as it will) and hides the layer's current outline faces
  (`_ghost_hidden`) for as long as it is armed. A ring whose current shapes are hidden gets no ghost (Apply
  keeps it hidden); a refused plan builds nothing and hides nothing. Every other ghost setter,
  `clear_shape_ghost` and a document switch reset it.
- **A plan can take minutes on a huge imported layer** (the bench table: `testing/Imported`), so a preview only
  runs UNASKED while the art is small and the last plan was fast: `OutlineSession.auto_ok` judges the art
  BEFORE planning with `OutlineContent.stats` (regions ≤ `AUTO_PREVIEW_REGIONS` 64, sampled points ≤
  `AUTO_PREVIEW_POINTS` 8000 — anchors do NOT predict the cost: a 1024-anchor layer took 160 s, a 1772-anchor one
  6 s) and `last_ms ≤ PREVIEW_BUDGET_MS` 400. Past either the ghost drops, the report says why and the **Preview**
  button plans on demand; the main button always plans (a deliberate wait) — and reuses the plan the preview
  already made.
- **Apply** (`LayerOutlineFace.on_apply`): a colour-only draft recolours through `LayerOutline.recolor_ring` per changed ring
  (hand edits survive); anything else refuses on the panel first (no undo step, the panel stays) or generates
  through `LayerOutlineFace.rebuild` with the cached plan — Add, Update and Apply alike. One undo step either way, and
  the panel closes. **Cancel / Esc / × / closing the Outline** leave the document untouched.
- **A model change under the open panel** (a shape excluded, an edit on the canvas) queues one coalesced
  re-plan (`LayerOutlineFace.queue_replan`, the `FitController.queue_replan` idiom) and refreshes the excluded count; the panel
  closes when its layer is gone.

### Style clipboard and Remove

- **Copy style** (the panel) copies the DRAFT the controls show into `LayerOutlineFace.style_clip` — session-only, never
  the document, so no undo step. **Paste style** loads it into the draft (`LayerOutlinePanel.load_recipe`): an edit
  like any other — the ghost previews it, the main button commits it. The multi-layer menu's **Paste Outline
  Style** instead commits at once: it sets each target's recipe and **generates** the outline (added where there is
  none, regenerated where there is — a hand-edited outline is replaced, as by Update), one undo step; a layer whose
  plan refuses (nothing to wrap) is skipped and named in the status line, the rest still paste.
- **Remove** (the page's button) = `LayerOutline.remove`: deletes every ring's
  shapes in ONE undo step; the recipe stays on the layer, so adding the outline again comes back with its
  settings. With no outline it is a no-op that costs no undo step. It closes the settings panel when it is open
  on that layer.

**No ghost after Remove / Export** (user report, 2026-10-08: "still shows an outline after I click remove" — the log said the
shapes were gone; the page re-opened on the layer with the "Add Outline" ghost drawn at once, which looks exactly like the
outline). `reopen(true)` (`LayerOutlineFace._quiet`) re-opens the face with the preview held: no ghost, the Preview button
shown, the report "No outline is showing…". A control moving (`on_panel_changed`), Preview, Cancel or closing the face
clears it. Every other entry (opening the mode on an un-outlined layer, Apply, Cancel, undo) still previews as before.

### Export as Shape

`LayerOutline.release` clears `layer_outline` / `layer_outline_ring` on every primary of the layer (what
`TopologyOps._clear_layer_outline` does for a moved shape): geometry, fill, stacking, hidden state and names are
untouched, so the canvas does not change; the shapes stop being filtered out of the Layers panel (`_refresh_layer_shapes`)
and no Update / Remove / Fit Canvas strip touches them. The recipe stays on the layer, like Remove, so the main button
reads **Add Outline** again. Gotcha: the next Add wraps the released rim as ordinary art (it grows around it).

`LayerOutlineFace.on_export` (the panel's `export_requested`) decides what is released, ONE undo step, refusal BEFORE
`begin_change()`: an outlined layer whose draft is untouched (`unchanged`) or colour-only (`paint_only`) exports the shapes
**as they are** (colour-only recolours first; hand edits survive, nothing regenerates); a layer with no outline, or a draft
that changes geometry, is generated from the draft (`LayerOutline.apply`, records the recipe) and then released. The button
shares the main button's enablement (`set_apply_mode`'s `enabled`) and is hidden on the Selection wrap (Create Outline
already mints plain shapes). The released shapes come up selected; the face re-opens (`reopen`). Log
`[outline] layer export L<id>: N shape(s)[ as is]`, status line `Layer Outline: exported '<layer>' as N shape(s)`.

### Per-shape exclusion

"Exclude from Layer Outline" sets `FaceData.layer_outline_excluded` on the shape (`LayerOutlineFace.on_shapes_excluded`:
`record_change`, `_mark_dirty`, a `[layers] layer_outline_excluded` line; a no-op costs no undo step). The outline is
generated, never live, so the flag takes effect on the NEXT Update / Apply — the open panel's ghost does follow
it (the model change re-plans). A Line cannot be excluded on its own: only the **Lines** source toggle governs
them (a known gap).

### The page in selection mode (the Outline merge, 2026-10-06)

The same page also outlines a SELECTION (`LayerOutlinePanel.open_selection`, `OUTLINE.md` "Wrap = Selection"): the title reads "Outline
Selection", the main button "Create Outline" (`ApplyMode.CREATE`), Sub-layers / exclusions / Remove are hidden, the session holds the
frozen `OutlineSource` (`OutlineSession.open_selection`, `is_selection()` — `paint_only` / `unchanged` are false), the ghost sits
directly behind the backmost shape (`CanvasView.set_outline_selection_ghost`) and Create mints ordinary shapes (`OutlineSilhouette`),
nothing remembered on a layer.

### Logging

`[outline] layer open L<id> rings=N outline=<bool>` ("Settings…"), `[outline] layer retarget L<old> -> L<new>`, `[outline] layer cancel` (X, Esc,
Cancel; closing the Outline closes the page without a line, `[outline] close` is logged; the Outline's own scope changes log `[outline] scope=shape|layer auto|manual|request`), `[outline] layer apply L<id>` (`: recolored` / ` refused: <why>`),
`[outline] layer export L<id>: N shape(s)[ as is]` / ` refused: <why>`, `[outline] layer style copied L<id>: N ring(s)`, `[outline] layer style pasted into L<id>`, and — Verbose log only —
`[outline] layer preview L<id> N shape(s) <ms>ms[ cracks=N]` / `preview L<id> refused: <why>` (` cracks=N`, also at the end of
`[layers] layer outline L<id>: …`, only while the recipe seals cracks); the layer-side actions keep `[layers]
layer outline …` lines (`added`, `removed`, per-shape `layer_outline_excluded`, the multi menu's `layer outline x2:
L[..]`). `SESSION_LOG.md` "Toolbar coverage".

## Cascades

Everything a compound shape does (`COMPOUND_SHAPES.md`) applies. On top of that:
- `TopologyOps.duplicate_layer` copies the flag, its ring and the recipe onto the copy;
  `promote_compound_primary` and `split_disconnected_compound` carry the ring with the flag.
- `move_shape_to_layer`, `move_selection_to_layer` (only on a real layer change) and
  `merge_layer_down` clear the flag and the ring (`TopologyOps._clear_layer_outline`) — on another layer it
  outlines nothing, and that layer's Update would otherwise silently delete it. It stays one shape (an old
  outline keeps its parts, if it was gap-split).
- Fit Canvas strips every ring and rebuilds them from the recipe, keeping each ring's hidden state.
- Clipboard paste copies only specific fields, so a pasted outline is a plain shape.

## Known gaps

- **Translucent art shows the outline colour through it** — by default the silhouette is solid behind the art (the
  user's call over a ring-with-holes). Turn **Band** on ("Band" below) and it does not.
- **Layer Component instances**: `ComponentOps` remaps `part_of` but not the flag, so an instance's copy
  is one plain compound.
- **Split / Hull / Subtract**: Hull and Subtract refuse compound members; Split keeps both halves in
  the compound (`COMPOUND_SHAPES.md`).
- **Lines cannot be excluded one by one** — only as a group, through the recipe's Lines toggle. Excluding
  a shape (a persisted flag) takes effect on the next Update / Apply, never live.
- **Miter** is Clipper's own, limit 2: a very sharp corner is squared off, not run to a point.
- **Cracks Auto also chamfers a sharp inner corner of the art** narrower than 3 × the width (an L's inside corner): it
  cannot tell it from the crease between two shapes, which is the same geometry (the robe's 85° crack). Up to is the dial.
- **Merge distance and stacked rings are slower** on big layers (an extra union + shrink, about N× the plan
  for N rings). The panel times the plan and stops previewing unasked past `PREVIEW_BUDGET_MS`; a huge
  imported layer is never planned unasked at all (its plan is minutes — measured, unchanged by this work).
- **Paste and Update regenerate**: the multi-layer menu's Paste Outline Style and the panel's "Update Outline"
  discard hand edits to the outline (the panel's Paste style only loads the draft, so it commits like any Apply:
  a colour-only difference recolours, anything else regenerates). The button's label and the report line say so.
- **The outline is not told the art changed**: it is generated, so editing the art leaves it stale until Update
  Outline. There is no staleness marker on the row badge (a "outline is out of date" signal would need a stored art
  signature).
- **An unapplied draft is dropped when the active layer changes** (the open panel follows it): the ghost makes
  the draft visible, Apply / Cancel are one click away, and keeping drafts per layer was judged not worth it.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**A Layer Outline is generated, never live-linked — one shape per separate piece of the silhouette;
Update rebuilds them all from the layer's recipe.** (Amended 2026-09-26: it was ONE compound shape for
the whole layer, separate pieces as disjoint parts — which broke the rule that a shape is one connected
piece.) The settings panel's "Add Outline" unions the layer family's visible art (faces, their outlines,
Lines) and grows it by `width` export px (÷ `px_per_cell`), sent to the BACK of the layer so the art
paints over it and only the rim shows. Each separate piece of that silhouette is its own outline shape
(primary `FaceData.layer_outline`, one row each, `outline`, `outline_2`, ...); a genuine enclosed gap at
least as wide as the outline itself is a hole ring of that piece's ONE face (`FaceData.holes`, `HOLES.md`; a
narrower one is filled in, `LayerOutline._narrower_than`). v1 minted a band plus a linked Hole FACE per piece (16
outline rows + 16 hole rows on a belt) and was rejected — never go back to bands and linked hole faces. Each is then
an ordinary, freely-editable shape: "Update Outline" and the settings panel's Apply regenerate from
the layer's `LayerData.outline` recipe (discarding hand edits), the row's colour swatch only repaints.
(Amended 2026-10-03: the recipe grew from width + colour to rings, corner style, gap rule, merge distance,
minimum piece, smoothness, source toggles and per-shape exclusion, edited in the settings page of the bottom dock on a
DRAFT with a live GHOST preview — the preview never touches the document. Amended 2026-10-04: ONE home — a
Mode bar "Layer Outline" toggle opens that panel on the ACTIVE layer, which it follows (2026-10-06: the Outline page's Layer face is that panel); a row badge
marks an outlined layer; the layer menu keeps one "Layer Outline…" item; an empty layer is explained in the panel
(never a bare refusal) and every outcome and refusal reaches the status line, the app's one transient-message
channel — a refusal shown only as a row flash read as "Add does nothing".) Deliberately never live-linked
(never resynced every tick). `LayerOutline.plan` is pure — it drives the ghost AND Apply — and runs BEFORE
`begin_change()` so a refusal pushes no undo step. **One of three vertex-placing features allowed below
`snap_decimal`'s 0.1 grid** (the others are Subtract's exact junctions and Mirror Shape's on-axis
splits, both curve crossings): its rings snap to 0.01, since 1px is 1/8–1/16 of a cell. Chained booleans
go through `RegionBool` (keyholes between steps, holes read off Clipper's WINDING -- never a
nesting-depth point probe, which filled a whole hole back in on real art -- a split of Clipper's
self-touching output), never `FaceOutline.difference`'s ring-by-ring loop. `RegionBool.grow` is one
`classify` over the offset rings, no boolean chain. Full detail in `.claude/docs/LAYER_OUTLINES.md`.

Amended 2026-10-10: the recipe gained **Band** (Off by default; "Band" above) -- a ring minted as ONE face whose hole rings are what
it wraps, never v1's linked Hole faces; and a HOLED art face's own Outline is wrapped at its hole rims too
(`FaceOutline.covered`).

Amended 2026-10-08: the recipe gained the **Cracks** rule (Off by default; `CrackSeal`, "Crack seal" above) — the rim's thin V
where two shapes meet is bridged at generation time, so it is part of Update / Apply and never a hand edit that Update would
discard. A crack is told from a notch of the art by its sharp apex, never by size alone.
