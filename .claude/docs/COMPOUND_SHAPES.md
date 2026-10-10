# Compound shapes — one shape, several closed outlines (`FaceData.part_of`)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

A **compound shape** is a **primary** face plus any number of **part** faces whose `FaceData.part_of` points at
it. **Holes are no reason for one any more** (2026-10-10): a face carries its hole rings itself
(`FaceData.holes`, `HOLES.md`), so a holed region is ONE face. Compounds stay for `split_face`, for a Subtract of a
compound's member, and for every file saved before that change -- there is no migration.

**A shape is one CONNECTED piece — its parts touch** (the user's rule, 2026-09-26). A compound is only
ever pieces of one shape meeting along a seam; separate pieces of art are separate shapes. Two producers used to mint compounds of disjoint outlines and both were changed: `SvgToGrid`
(all outlines of one SVG path, for a day) and `LayerOutline` (the whole layer's silhouette, a belt's
separate segments included — now one outline shape per piece, `LAYER_OUTLINES.md`).

- **One Layers-panel row** (the primary's), one unit for selection, paint, hide, move, delete,
  duplicate and drag-reorder.
- Every part is an **ordinary drawn face** with its own loop and fill — nothing about a part is
  special to the export or the bake. Zero render/export code knows about compounds. The one canvas
  exception is the hover/selection OUTLINE (see "Outlines skip the cuts" below).
- **Parts never chain**: a primary always has `part_of == -1`. The shape's name, side tags and
  `layer_outline` flag live on the primary only.
- Sparse in JSON (written only when set), no `FORMAT_VERSION` bump.

Producers: `split_face` (the new half of a member joins it) and `ShapeSubtract` (a compound member it cuts keeps
its `part_of`). `SvgToGrid`, `LayerOutline` and Subtract's enclosed cutter used to mint one per hole; they mint a holed
face now.

## Moving a cut vertex moves its twin — `SeamTwins`

Pieces meet by POSITION, each with its own vertices, so moving one piece's cut vertex alone opens a
crack the bake cannot seam. `features/seam_twins.gd`: `SeamTwins.of(doc, vids)` is every vertex at
the same position as one of `vids` on another face of the SAME compound; `edge_twin(doc, eid)` the
other piece's side along a cut. EditTool's drag adds the twins of every selected vertex and edge end
(`_begin_move_from_selection`), its Vertex-mode press on a cut edge inserts on BOTH sides and drags
both new vertices, and the shell's nudge does the same. A Face-mode move of one piece does not —
moving a piece alone detaches it; dragging its twins would stretch the neighbours instead. Only
compounds: a Split's halves meet by position too and deliberately stay independent. Simplify pins
seam positions (`ShapeSimplify.seam_positions`) and Fit's `SnapRepair` moves twins together, each its
own way.

## Outlines skip the cuts — `CanvasView._compound_seam_edges`

The pieces of a split region meet along straight cut lines that are not part of the shape's outline,
so a hover or selection outline that traced every piece's loop drew them as lines across the shape —
maga5.5_grid's face showed three vertical lines through it, read as a conversion bug (2026-09-26). A
side is a SEAM when another face of the same compound, also in the hovered/selected set, runs the same
two POSITIONS the other way (pieces meet by position, each with its own vertices and edge);
`_face_outline_paths` then traces that face's other sides only, and the selected-edge chains skip it
too. Only pieces BOTH in the set count, so a lone selected piece (Face mode) still outlines its own cut
sides, and Vertex/Edge mode shows the seam edges as the real, editable edges they are. Selection seams
are computed once per `_ensure_selection_highlight` rebuild, hover seams cached per
[art serial, hovered ids] (`_hover_seam_edges`); a set with no compound part costs one pass over it.
All of them go through `_compound_seam_sides` (face -> its seam sides' edges): positions are matched
first and an edge resolved only for a side with a twin.

**The Edge/Curve wireframe dims seams** (2026-09-29) — the top-right View Options panel's **Seams**
toggle (`ViewOptionsPanel.Option.SEAMS`, `SettingsKeys.UI_VIEW_SHOW_SEAMS`, default OFF,
`[view] seams on|dim`). Off, `CanvasView._draw_faces_and_edges` traces each piece's non-seam runs at
`COLOR_EDGE_WIRE` and every seam ONCE per position pair at `COLOR_EDGE_WIRE_SEAM` (two twins at full
alpha would stack); on, every face its closed ring as before. A converted silhouette cut around 73
holes read as a mesh of stray straight lines otherwise (2026-09-28) — the seams are required (a holed
region needs at least holes + 1 of them), so only their look changes; picking, hover and selection of
a seam edge are untouched. Cost: the seam set is rebuilt per art change (`_wire_seam_sides`, ~2.6 ms on
that 254-seam asset, only while dimming in Edge/Curve mode), and each piece's split runs are kept on
its polygon entry (`wire_seams`/`wire_paths`) until the face or its seams change — a warm re-record
costs what plain rings do. Seams against a hidden piece count as outline.

## Holes are rings now (2026-10-10)

The grid model **has holes again**, as rings on the face (`HOLES.md`). From FORMAT_VERSION 55 until then a holed
region was split into hole-free pieces of one compound (`RegionBool.split_holes`, then `ExactSplit` rebuilt the
pieces exactly along straight cut sources); that cost seams, `SeamTwins` bookkeeping, a straight cut through every
hole and lossy hole fills in SVG -> grid. All of it is deleted: `split_holes` and its cut machinery, `ExactSplit`,
`BoundaryStitch.straight_source`/`subpath_source`, the `compound` plan field, `SvgHoleCover`. The producers:

- **`SvgToGrid._emit_path`**: an outer with holes is one face with hole rings (`SVG_ASSETS.md` "Holes are rings").
- **`ShapeSubtract`**: a target is ONE region (`RegionBool.make(outer, holes)`), a cutter's holes are rings too, and
  every result ring (outer or hole) is traced onto the sources of the rings it came from (`SUBTRACT.md`). A result
  `part_of` comes only from a compound-member target.
- **`LayerOutline._plan_ring`**: one `{outer, holes}` region per separate piece of the silhouette; a kept gap is a hole
  (`LAYER_OUTLINES.md`).

Compounds that already exist keep working exactly as below (`part_of`, `SeamTwins`, `CompoundMerge`,
`CompoundOutline`); `CompoundMerge` refuses a holed face (`_mergeable_face`), so an old compound is never folded into a
holed one -- turning old compounds back into holed faces is deferred (`TODO.md`).

Subtract and Hull take compounds too (see "Subtract and Hull work per outline" below).
## Stroking a compound — `CompoundOutline` + `FaceOutline.resolve_many`

An Outline is a per-face property, and an OLD shape split around a hole is several faces: resolved per
face, every piece would outline its cut lines too. So the members of one compound that share one
IDENTICAL outline (width, colour, align, join, layer) are outlined as ONE shape:

- **`CompoundOutline.plan(doc)`** (`features/compound_outline.gd`, pure) groups them. One pass over the
  faces collecting only outlined, visible parts (a group needs one), so a document without any —
  nearly all of them — returns at once; it runs on every canvas redraw (~76µs on the biggest real
  asset). Each group's ANCHOR is its frontmost member in paint order (`ids_in_layer`), so the band
  paints over every member's fill. A hidden member, an unoutlined one, or one with a different outline
  is not folded in and outlines itself — so an outline set on one piece alone in Face mode still
  outlines that piece.
- **`FaceOutline.resolve_many(rings, width, align, join)`** is the band: the members' rings fused into
  their union (each grown by `FUSE_EPS` = 0.001 cells, unioned, shrunk back — a morphological
  closing, so a cut whose two sides match only to float noise still closes), then per union region
  the exact Minkowski band: INSIDE = region ∖ shrink(w), OUTSIDE = grow(w) ∖ region, CENTER =
  grow(w/2) ∖ shrink(w/2). `RegionBool.shrink` needs a real boolean (grown holes can overlap), unlike
  `RegionBool.grow`. One ring is `resolve` byte for byte, so a lone face is unchanged.
- **Every consumer reads the same plan**: `CanvasView._draw_faces_and_edges` (the band cached in the
  anchor's `_outline_poly_cache` slot, keyed by every member's `_face_signature`; an anchor culled
  off-screen still draws it, since it may outline on-screen siblings), `AtlasBoundarySampler.build`
  (appended after the anchor's fill entry) and FitCanvas's ghost. The other members draw nothing.

`LayerOutline.content_regions` and `ExportBounds`' outline reach stay per face: a per-face band along
a cut lies inside the union's fill anyway, so the silhouette and the reach come out the same.

## Old files

No load-time ports. The grid Holes (`hole_of`) left in the store were ported once and the port
(`LegacyHolePort`) deleted, together with every other load-time legacy port and one-time migration
tool (2026-09-27): stored data is always kept in the current format, never converted on load.

## Lookups — `features/topology_ops.gd`

- `find_parts(doc, primary)` (full scan) / `parts_by_primary(doc)` (batched, one pass — use it in any
  sweep, the batched-sweep rule of CANVAS_PERFORMANCE.md).
- `is_part_face`, `compound_primary(doc, fid)` (a part's primary, else itself),
  `compound_faces(doc, fid)` (primary first, then parts), `is_compound_member` (a part, or a primary
  with parts).
- `shape_component(doc, seed)` — the row's whole unit for copy/reorder: every member, seed first.
- `promote_compound_primary(doc, old, new)` hands the compound to one of its parts: every other part
  re-pointed at it, and the row's identity (name, side tags, `use_parent_name`, `layer_outline`) moved
  across. `delete_parts(doc, fids)` deletes faces one OUTLINE at a time (`delete_shape` each) — a doomed primary with a surviving member first hands the compound to
  the largest survivor, so the rest of the compound stays.

## The one rule that makes Shape mode work: `connected_component` jumps `part_of` links

A compound's outlines share no vertex, so the vertex flood alone never joins them.
`connected_component` builds `parts_by_primary` once per call and, whenever the flood reaches a face,
pulls in every sibling of its compound. Every caller is shape-semantic, so all of them get compounds
for free with no per-caller code: Shape-mode click/hover/box-select (`EditTool`), the align own-shape
exclusion, `selection_target` (Duplicate & Scale, Mirror, Flip), and the Layers panel's edit focus,
hover and "Select Shape". Face mode still selects single faces — the per-face unit, as for any shape.

## Cascades

- `layer_shapes` skips parts; the primary's entry carries `"member_ids"` (primary + parts) and
  `"edge_ids"` as the union of every member's boundary edges.
- `shape_component(primary)` returns every member (primary first); `shape_component(part)` just that
  part, so one outline can still be removed on its own.
- `delete_shape`, `set_shape_hidden`, `move_shape_to_layer` cascade from the primary to every part.
- `move_selection_to_layer` expands every selected face to its whole compound — no part is ever
  stranded on a different layer from its primary.
- `duplicate_layer` remaps `part_of` through `fmap`; `ClipboardOps` remaps it to a blob-local index on
  copy (`_remap_part_of`) and re-resolves it on paste — a part copied without its primary pastes as a
  plain standalone shape. The panel's per-shape Duplicate copies `shape_component`.
- `ComponentOps`' face sync remaps `part_of` in a second pass, after every face is minted.
- `split_face`: the new half joins the compound when the source was a member.
- `ShapeComponentOps.can_become_shape_component` refuses compound members (a Shape Component
  instance syncs one face's loop). Hull and Subtract take them, per outline (below).
- `document_counts` skips parts. Name dedupe skips parts (`dedupe_shape_sibling_name`) — they have no
  row, and every producer mints them nameless.
- The preview-alpha dim cascades to parts (canvas only — parts have no row).

## Subtract and Hull work per outline

Both used to refuse every compound member: they delete what they replace with `delete_shape`, which
on a primary takes every part along. That refused 181 of converted maga5's 377 faces — every shape
that had once had a hole — so it was lifted (2026-09-25):

- **Deletes go through `TopologyOps.delete_parts`**: each replaced face goes alone, and a replaced
  primary first hands the compound to its largest surviving member (`promote_compound_primary`), which
  also takes the row's name and side tags. With no survivor the cascade removes only doomed faces.
- **Subtract, as target**: each outline is cut on its own; every resulting piece of a compound member
  joins THAT compound (`part_of` = the member's primary, before the deletes re-point it), so the shape
  stays one row. A plain target's pieces keep the old rule (each result region its own shape, no name).
  **Then every compound the cut touched is split into its connected groups**
  (`TopologyOps.split_disconnected_compound`, 2026-09-27): a cut through a seam, or a member vanishing
  under the cutter, can leave a compound in islands, and a shape is one connected piece. Outlines are
  connected when they share a vertex or a vertex position; the primary's group keeps the compound,
  each other island becomes its own shape (largest outline the primary, name made unique — `Belt`,
  `Belt_2` — `layer_outline` carried, no side tags). The stored compounds of disjoint outlines older
  code minted were split the same way once, store-wide (2026-09-27). **Last, the seams the cut made
  needless are merged away** — see "Re-merging after a cut" below.
- **Subtract, as cutter**: the cutter is the PICKED face's SHAPE (`TARGET_PICK.md`) — every other outline of
  its compound cuts too, selected or not (`candidates`' `cutters`), and none of them is a target.
- **Hull**: a member's selected outline is hulled; its unselected siblings stay, as a compound.
- **Grow** (2026-10-10) is the opposite: it takes the whole SHAPE, every outline of a compound. The keeper's own
  parts are absorbed (always deleted), a compound among the others stays or goes whole. `TOPOLOGY_OPS.md` "Grow".
- **Seams**: cutting one member of a compound puts junctions on the seams it shares with its siblings.
  The sibling's side must split at the very same points, or the bake loses the exactly shared segment
  `PolygonSdf.seam_masks` needs. `BoundaryStitch.Stitcher` detects TWIN sides (same curve, other face,
  either direction) and registers every junction on each twin; `ShapeSubtract._add_seam_twins` adds an
  unselected twin face as a passive source so it is split too. Pinned by `shape_subtract_test.gd::
  test_an_unpicked_seam_twin_splits_at_the_same_junctions`.

Measured (Subtract Z over the whole asset, `tools/bench_subtract_z.gd --audit`): maga5.5_grid trims 11
shapes instead of 7 and shares 0 cells² instead of 0.65; maga_cc 36 instead of 25, 234 cells² shared
instead of 336. Changed pixels at the 128 px cap: 8 (was 0) and 12 (was 6), all antialiased edge pixels
along the new seams — the seam mask drops a front shape's inside falloff at a shared segment, which
shifts its edge by a fraction of a pixel (see `SUBTRACT.md`). Side by side the renders are identical.

### Re-merging after a cut — `CompoundMerge`

The old `split_holes` merged its pieces back while they stayed hole-free, but only within ONE split. Subtract
cuts each outline of a compound as its own target, each split and re-merged alone, so a seam between
two pieces minted by different outlines' cuts — or between a trimmed piece and an untouched sibling —
survived even when the cut had opened the very hole it protected. Found on a converted portrait
(2026-09-28): after Subtract Z, 9 of its 59 touching piece pairs had a hole-free union.

`ShapeSubtract.apply` therefore ends with `CompoundMerge.merge(doc, primary, fresh)` on every
compound it touched (after `split_disconnected_compound`). A pair merges when:

- it holds at least one **fresh** face (one this apply minted; a survivor that absorbed one is fresh
  too). Two untouched pieces sharing one seam are a user's own Split of a compound piece
  (`split_face` keeps both halves in the compound) and are never merged behind their back;
- the shared sides — same two positions the other way round, same curve — form ONE contiguous run,
  so the union has no hole, and the merged ring is simple with no repeated position (a pinch is not
  one ring) and covers exactly the two pieces' area;
- same layer and paint (fill, gradient, outline, pattern, `tint_target`, `hidden`); no Component
  master/instance or Component layer tree; not a locked layer;
- nothing rides on what is deleted (every doomed vertex/edge belongs to the two pieces alone, no Line,
  no vertex colour);
- no visible face drawn BETWEEN the two in paint order overlaps the absorbed piece, whose area moves
  to the survivor's z-slot.

The merge is IN PLACE (Simplify's idiom): the survivor — the primary when it is one of the pair, else
the larger — keeps its id, identity and z-slot; the absorbed piece's two sides beside the run are
re-pointed at the survivor's run-end vertices (`EdgeStore.set_endpoints`, same positions, so every
handle stays valid), and everything along the run is deleted. No vertex moves, nothing is refit: the
run ends stay as vertices on the outline. It repeats until no pair qualifies. `apply` drops merged ids
from its `faces` and reports `merged` (logged as `merged=` on both apply lines).

Measured on that portrait (Subtract Z, whole asset): 7 merges, seam sides 135 → 127, touching pairs
59 → 47, none left mergeable; apply +~0.5 s. The 16 px/cell render differs in one 2x2 spot inside
black line art (≤ 5/255, the SDF beside a former seam end). The rest of the seams are real: each one
still separates a hole.

## Layers panel

- `_shape_selected` checks every member's face and loop vertices, so selecting any outline on the
  canvas lights the ONE row; `_reconcile_dicts_from_selection` keys a selected part as its primary's
  row (`compound_primary`).

## Reorder — `TopologyOps.reorder_shape` is an explicit splice now

Dragging a row used to step the seed face one notch at a time with `bring_selection_forward`/
`send_selection_backward`, taking the step count from row indices. Those swap with the next same-layer
FACE, and the faces between two rows are not rows — a compound's parts — so it landed short
(or inside another compound's block) as soon as any existed. It now moves the dragged row's whole
`shape_component` (internal order preserved) to directly behind the target unit's backmost face (`before`)
or directly in front of its frontmost one. Pinned by
`topology_ops_test.gd::test_reorder_shape_lands_exactly_past_a_compound_neighbour`.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**A compound shape is a primary plus `part_of` parts, and `connected_component` is what makes it one
shape.** A face is a single loop, so one shape split into several outlines (the touching pieces of a
holed region -- never disjoint islands, see "What it is") is a primary face plus part faces
(`FaceData.part_of = primary`, never chained). Parts are ordinary drawn faces — no render/export code
knows about compounds — with no Layers-panel row of their own. `connected_component` jumps `part_of`
links (an index-driven BFS, O(component) -- `connected_component_using` takes a precomputed
`parts_by_primary` for a caller flooding many shapes), which is the ONE rule that makes every Shape-mode path
(click, hover, box select, align, Duplicate & Scale, Mirror, panel edit focus) treat the compound as
one shape; `shape_component(primary)` carries every part, so delete/move/hide/duplicate cascade
through it. Any new shape-unit cascade must handle `part_of`. An op that REPLACES
individual outlines deletes them with `TopologyOps.delete_parts`, never a bare `delete_shape` (which
on a primary takes every part): a doomed primary first hands the compound -- and its row name and
tags -- to its largest surviving member (`promote_compound_primary`). Subtract and Hull do. Row drag-reorder
(`TopologyOps.reorder_shape`) is now an explicit splice of the row's whole `shape_unit`. The canvas's
hover/selection outline skips the straight sides two hovered/selected pieces of one compound share by
position (`CanvasView._compound_seam_edges`) -- a whole compound outlines its silhouette, never its
cut lines; a lone piece still shows its own. Full detail in `.claude/docs/COMPOUND_SHAPES.md`.

**Holes are rings, not pieces** (user decision, 2026-10-10). A grid face carries its hole rings
(`FaceData.holes`, `HOLES.md`); a holed region is ONE face and nothing splits it. The old split
(`RegionBool.split_holes`, `ExactSplit`, straight cut sources) is deleted. Existing compounds keep every rule above
(`part_of`, `SeamTwins`, `CompoundMerge`, `CompoundOutline`). Any feature that edits vertices must keep BOTH sides of
an old compound seam (they share the point by POSITION): Simplify pins seam positions
(`ShapeSimplify.seam_positions`), Fit's `SnapRepair` moves twin vertices together, and EditTool's vertex/edge drag, its
Vertex-mode insert-on-edge and the shell's nudge carry each moved vertex's twins (`SeamTwins.of`/`edge_twin`, only
within ONE compound, so a Split's halves stay independent; a Face-mode move of one piece deliberately detaches it).
Never add a face that cuts another face. Full detail in `.claude/docs/COMPOUND_SHAPES.md`.
