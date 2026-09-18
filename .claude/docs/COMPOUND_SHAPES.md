# Compound shapes — one shape, several closed outlines (`FaceData.part_of`)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers).

## What it is

A grid face is always ONE closed loop, so a shape made of disjoint pieces — a Layer Border around a
belt's separate segments (`LAYER_BORDERS.md`) — cannot be one face. A **compound shape** is a
**primary** face plus any number of **part** faces whose `FaceData.part_of` points at it:

- **One Layers-panel row** (the primary's), one unit for selection, paint, hide, move, delete,
  duplicate and drag-reorder.
- Every part is an **ordinary drawn face** with its own loop and fill — unlike a Hole (`HOLES.md`),
  nothing about a part is special to the canvas, the export or the bake. Zero render/export code knows
  about compounds.
- **Parts never chain**: a primary always has `part_of == -1`. The shape's name, side tags and
  `layer_border` flag live on the primary only.
- Sparse in JSON (written only when set), no `FORMAT_VERSION` bump — the `hole_of` precedent.

Only `LayerBorder.apply` creates compounds today. The model is generic on purpose: `SvgToGrid` (one
SVG node's several outer rings) and `ShapeSubtract` (one target cut into several regions) are the
natural next producers, not wired yet.

## Lookups — `features/topology_ops.gd`

- `find_parts(doc, primary)` (full scan) / `parts_by_primary(doc)` (batched, one pass — use it in any
  sweep, the `holes_by_parent` rule).
- `is_part_face`, `compound_primary(doc, fid)` (a part's primary, else itself),
  `compound_faces(doc, fid)` (primary first, then parts), `is_compound_member` (a part, or a primary
  with parts).
- `shape_unit(doc, seed)` — the row's whole unit for copy/reorder: every member plus each member's own
  Border and Holes, seed first.

## The one rule that makes Shape mode work: `connected_component` jumps `part_of` links

A compound's outlines share no vertex, so the vertex flood alone never joins them.
`connected_component` builds `parts_by_primary` once per call and, whenever the flood reaches a face,
pulls in every sibling of its compound. Every caller is shape-semantic, so all of them get compounds
for free with no per-caller code: Shape-mode click/hover/box-select (`EditTool`), the align own-shape
exclusion, `selection_target` (Duplicate & Scale, Mirror, Flip), and the Layers panel's edit focus,
hover and "Select Shape". Face mode still selects single faces — the per-face unit, as for any shape.

## Cascades (mirroring `hole_of`)

- `layer_shapes` skips parts; the primary's entry carries `"member_ids"` (primary + parts) and
  `"edge_ids"` as the union of every member's boundary edges.
- `shape_component(primary)` returns every member (primary first); `shape_component(part)` just that
  part, so one outline can still be removed on its own.
- `delete_shape`, `set_shape_hidden`, `move_shape_to_layer` cascade from the primary to every part,
  and to each part's own Border/Holes.
- `move_selection_to_layer` expands every selected face to its whole compound — no part is ever
  stranded on a different layer from its primary.
- `duplicate_layer` remaps `part_of` through `fmap`; `ClipboardOps` remaps it to a blob-local index on
  copy (`_remap_part_of`) and re-resolves it on paste — a part copied without its primary pastes as a
  plain standalone shape. The panel's per-shape Duplicate copies `shape_unit`.
- `ComponentOps`' face sync remaps `part_of` in the same second pass as `border_of`.
- `split_face`: the new half joins the compound when the source was a member.
- `hull_candidate_faces`, `ShapeSubtract._is_target`, `ShapeComponentOps.can_become_shape_component`
  refuse compound members (hulling/cutting one outline would, via `delete_shape` on a primary, take
  every sibling with it; a Shape Component instance syncs one face's loop).
- `document_counts` skips parts. Name dedupe needs nothing — parts are nameless.
- The preview-alpha dim cascades to parts (canvas only — parts have no row).

## Layers panel

- `_shape_selected` checks every member's face and loop vertices, so selecting any outline on the
  canvas lights the ONE row; `_reconcile_dicts_from_selection` keys a selected part as its primary's
  row (`compound_primary`).
- `_add_shape_rows` nests the holes of the primary AND of every part under the primary's row.

## Reorder — `TopologyOps.reorder_shape` is an explicit splice now

Dragging a row used to step the seed face one notch at a time with `bring_selection_forward`/
`send_selection_backward`, taking the step count from row indices. Those swap with the next same-layer
FACE, and the faces between two rows are not rows — a Border, a Hole, a compound's parts — so it
landed short (or inside another compound's block) as soon as any existed. It now moves the dragged
row's whole `shape_unit` (internal order preserved) to directly behind the target unit's backmost face
(`before`) or directly in front of its frontmost one. Pinned by
`topology_ops_test.gd::test_reorder_shape_lands_exactly_past_a_holed_neighbour`.

## Picker — cutting holes are see-through now

`Picker.topmost_face` skips a cutting hole face (it paints nothing) and treats a point inside one of a
face's cutting holes as a miss on that face, so the click falls through to what actually shows there.
It reads the same `TopologyOps.cutting_holes_by_parent` set the canvas cuts and the bake subtracts; the
hole polygons are only tested for a face already hit. This retired `HOLES.md`'s "picking a cut hole
selects the hole" gap — and it was needed here: a Layer Border's enclosed-gap hole (inside a belt ring)
sits over other layers' art, and a hole-unaware pick swallowed every click on it.
