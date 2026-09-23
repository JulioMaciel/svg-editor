# Holes — an authored, non-live-linked cutout face

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base layout" — **read on demand**, only
when working on this feature; `../../CLAUDE.md` itself keeps just short pointers in its Architecture
map and Standing decisions sections).

## What it is

A Hole is a second **face** that cuts a real, transparent hole through its parent's own fill — a
donut/eyelet/window authored as two faces, the grid model's only way to express a cutout since one
face is always a single closed loop. Added/removed via the parent shape's own Layers-panel row:
right-click → "Add Hole" (offered any number of times — unlike Border, there is no one-per-shape cap)
/ a Hole's own row → "Remove Hole".

`hole_of` first landed as a side effect of `SvgToGrid` converting an SVG asset with a real hole
(`.claude/docs/SVG_ASSETS.md`) — that's still one way a Hole is minted, but `TopologyOps.add_hole` (the
Layers panel's "Add Hole") is now the other, first-class one. An import through `SvgGridPipeline`
(Copy as Grid / Paste as Grid) prunes every cutting hole smaller than one bake texel² right after
conversion (`SvgGridPipeline.prune_holes`, the same `delete_shape` "Remove Hole" runs) — it cannot read
in the bake, and bridging it still costs the canvas. Real holes are kept, not split into hole-free
pieces; `SVG_ASSETS.md` "The pipeline" says why.

**The key contrast with Border (`.claude/docs/BORDER_SHAPES.md`): a Border is derived, a Hole is
authored.** A Border is re-derived from its parent on every `end_change()`/`emit_live_change()` tick
(`resync_borders`), so it always tracks the parent's current shape and its vertex count is locked. A
Hole is seeded from its parent ONCE, at creation, and from that point on is an ordinary, freely
editable face — move/insert/dissolve its vertices, bend its edges, nothing anywhere ever re-derives
it. `hole_of` is a semantic link only: which face it cuts, its own Layers-panel row, and the
delete/hide/move-to-layer cascades below. This is deliberate — a window or an eye socket is meant to
be shaped by hand, not kept as a scaled ghost of the wall or face it sits in — and it buys a much
smaller feature: no offsets/derived-position dictionaries, no resync pass, no loop-size lock, no
EditTool gates.

## Data model

`FaceData.hole_of: int` (`documents/face_data.gd`, default `-1` = not a hole; otherwise the id of the
parent face this face is a cutout inside). No reverse-lookup field on the parent — same
cheap-linear-scan idiom Border's `find_border` uses, here `TopologyOps.find_holes` (plural: a shape
can have several holes at once, unlike Border's one-max). Serialized sparsely in `to_json`/`from_json`
(field omitted when `-1`). A Hole face's own `fill` starts as its parent's RGB with alpha forced to
`0.0` — see "The two predicates" below for why that alpha matters and what recoloring it does.

## Creation — `TopologyOps.add_hole(doc, face_id) -> int`

1. Refuses (`-1`, no-op) if `face_id` is itself a Border (`is_border_face`) or already a Hole
   (`is_hole_face`), or its loop has fewer than 3 points. Does NOT refuse when the shape already has a
   hole — several holes per shape are supported end to end (canvas bridging, export) via arrays.
2. Seed geometry: every one of the parent's loop points is scaled by `HOLE_SEED_SCALE` (`0.5`) about
   the parent's own centroid (`TopologyOps.centroid_and_radius`) — the same "scale about center"
   primitive Duplicate & Scale's `_scaled_positions` already uses, just at a fixed factor and with no
   preview/commit split. Each corner is rounded to the nearest 0.1 grid cell (`snap_decimal`), same
   fractional-placement cap every other feature here follows.
3. **Always a fresh vertex** (`doc.vertices.add`), never `vertex_at_or_create` — a Hole's seeded corner
   routinely lands on a cell some other shape already occupies (its parent's own centroid region,
   another nearby shape), and sharing that vertex would drag an unrelated shape along on any later
   edit of either one. Same reasoning `add_border` documents for its own corners.
4. Builds a fresh closed face + boundary edges from those points, then per edge copies the matching
   parent edge's curve kind/control points scaled by `HOLE_SEED_SCALE` (`_copy_hole_edge_curve` — the
   one-shot counterpart of `_copy_border_edge_curve`, no live resync twin).
5. `doc.faces.add(loop, f.layer, Color(f.fill.r, f.fill.g, f.fill.b, 0.0))` — parent's own RGB, alpha
   forced to 0 (see "The two predicates"); `hf.hole_of = face_id`; `hf.name = "hole"`.
6. **No `place_behind`** — unlike a Border, a Hole belongs ON TOP of its parent (where `faces.add`
   already puts it), matching `SvgToGrid`'s own output. Z-order stops mattering for the bake once
   `StrokeBoundarySampler` skips a cutting Hole's own polygon entirely (see "Export" below), and for
   the canvas because the bridged draw reads the hole's geometry directly, not its paint order.

## The two predicates — keep them distinct

- **Structural** (`TopologyOps.is_hole_face`/`find_holes`, `hole_of != -1`): panel rows, `layer_shapes`
  exclusion (a Hole is never its own top-level row), the delete/hide/move-to-layer cascades, clipboard
  remap, and "can't become a shape component".
- **Cutting** (`TopologyOps.cutting_holes_by_parent`, `hole_of != -1 AND fill.a <= 0.0001`): the canvas
  bridged draw AND export both key off this ONE shared function, so they can never disagree about
  which faces actually cut. A Hole only counts once its own fill is still fully transparent — the
  moment it's recolored it reverts to being an ordinary translucent face stacked on its parent (plain
  alpha-over compositing already draws that correctly with zero special-casing).

`cutting_holes_by_parent(doc) -> Dictionary` (parent fid → `Array[int]` of cutting hole fids) is a
single linear pass over the whole document — the same "batched sweep, not a per-face query" discipline
CLAUDE.md's "The per-frame draw path must stay linear" standing decision requires. `CanvasView
._holes_by_parent()` is now a one-line delegate to it, so the draw path and the export bake are
provably reading the same set.

## Cascades (structural)

- `TopologyOps.layer_shapes` skips `hole_of != -1` (alongside `border_of != -1`) — a Hole is never a
  top-level Layers-panel row, only ever a nested child of its parent's.
- `delete_shape` deletes every one of the parent's holes alongside its Border.
- `set_shape_hidden` cascades hidden-state to every hole face + its boundary edges (same reasoning as
  the Border cascade: a Hole is an ordinary child face, so hiding only the parent would leave its
  cutouts visible/pickable on their own).
- `move_shape_to_layer` carries every hole face + its boundary edges to the target layer.
- `duplicate_layer` already remapped `hole_of` onto the copy before this feature (the commit that
  introduced the field) — unchanged.
- The Layers panel's per-shape "Duplicate" (`editor_shell._on_layer_shape_duplicate`) unions each
  `find_holes` result into the copied component, same as it already did for a Border.
- `ClipboardOps` remaps `hole_of` to a blob-local face index on copy (mirroring `border_of`) and
  re-resolves it against the pasted faces on paste; a hole whose parent isn't part of the same copy
  comes out unlinked (`hole_of == -1`) rather than pointing at a face in a different document.

## Rendering

`CanvasView._draw_bridged_face_fill` (unchanged by this feature — already existed from the SvgToGrid
work) cuts a hole via `SvgFlatten.bridged_polygon`'s keyhole technique: the hole ring is spliced into
the outer ring with a zero-width bridge, then triangulated as one polygon, so overlapping-but-cut
geometry actually shows through rather than the invisible no-op plain alpha-over compositing would
give a transparent face drawn on top of an opaque one. **Flat color only** — a gradient/pattern-filled
face with a hole still falls back to its plain flat fill on canvas (known gap, unaffected by this
feature). Multiple holes per parent are bridged in one pass (largest first). Nested holes are not
modeled: a hole's own hole would need to point at the outer hole, and nothing here understands that.

## Export — `StrokeBoundarySampler.build`'s grid branch

This is the actual functional gain of this feature. Before it, a Hole face baked as an ordinary solid
polygon — its alpha-0 fill only affected the COLOR bake (via `PolygonSdf.nearest_polygon_index`'s
topmost-containing-wins rule reading it as transparent), but the face still contributed full solid
coverage to the SDF, so the exported silhouette was never actually cut. Every already-converted
SvgToGrid asset baked wrong.

Now: `StrokeBoundarySampler.build`'s grid branch computes `TopologyOps.cutting_holes_by_parent(doc)`
once, skips every cutting hole face's own polygon unconditionally, and for each face it DOES append,
appends a parallel `holes[i]` entry (empty array normally, or one polygon per cutting hole, built via
`FaceBoundarySampler.face_polygon` + the same `offset` translation the outer polygon gets). This is
the identical `holes[i]: Array[PackedVector2Array]`, index-parallel-with-`polygons` shape
`SvgFlatten.build` already returns for an SVG document — everything downstream
(`PolygonSdf.union_signed_distance`/`bake`/`bake_color`, `TerrainWrap`'s seam-wrap carry-through,
`AtlasExportCoordinator`, `AssetPreviewRenderer`) already handles it unchanged. A hole-free grid
document still returns `holes == []` (not N empty arrays) so its returned dictionary stays
byte-identical to before this feature.

`ExportBounds.compute` needs no change — a hole sits inside its parent's own bounds by construction,
so it never moves the bounds.

## Layers-panel row

A Hole's row shares Border's dim (0.5 alpha) + fake-italic name styling, marking it visually as a
child row of its parent — unlike Border's, its name stays user-editable (`_rename_enabled`), since a
Hole is ordinary user-owned geometry, not derived. It draws NO eye/visibility icon at all
(`_ShapeRow._eye_rect` returns an empty rect on a Hole row, so there's nothing to hit-test either) —
decluttering the row mattered more than that affordance for a rarely-hidden child face. That is the
ONLY way to reach `FaceData.hidden` on a Hole from this UI, so a Hole can't currently be hidden at
all through the Layers panel (a known, accepted gap — see below).

## Turn into Shape — `TopologyOps.hole_to_shape(doc, hole_id) -> bool`

A Hole row's second context-menu item (after "Remove Hole"): detaches the hole and keeps its outline
as an ordinary shape, one undo step (`editor_shell._on_shape_hole_to_shape_requested`, result comes
up selected). Only `hole_of` flips to `-1` — a Hole already owns fresh vertices/edges and sits on its
parent's layer above it, so nothing moves and the new shape simply reappears as a sibling row of its
old parent. A still-transparent (cutting) fill becomes opaque in the same RGB (else the shape is
invisible); a recolored hole keeps its paint. An auto-stamped `hole`/`hole_N` name is cleared, a
hand-typed one is kept and deduped against the layer's shapes (`NAME_UNIQUENESS.md`).

## Known gaps (deliberately out of scope for this feature)

- **No gradient/pattern on a holed face's canvas preview** — `_draw_bridged_face_fill` stays
  flat-color-only; export is unaffected (export reads `colors`/`paint` per polygon same as always,
  the hole's own polygon just never enters `polygons` at all).
- **No grid→SVG export of holes** — `documents/svg_exporter.gd` still writes one `<polygon>` per face;
  a holed face would need an evenodd `<path>` with two subpaths to export a real cutout there.
- **No Shape Component sync** — `ShapeComponentOps.can_become_shape_component` refuses on
  `hole_of != -1` (a Hole itself can't become a component master), but a shape WITH holes can still
  become one; `add_shape_instance` has no `_sync_hole` twin of `_sync_border`, so an instance simply
  doesn't get its master's holes. No crash, just a silently missing cutout on the instance.
- **No Layer Component sync either** — `ComponentOps`' face sync remaps `border_of` (and, since
  `COMPOUND_SHAPES.md`, `part_of`) onto an instance but not `hole_of` (`features/component_ops.gd`,
  the second pass after minting), so an instance of a master layer holding a holed shape gets a
  transparent, non-cutting copy of the hole and a solid parent.
- **No nested holes.**
- ~~Picking a cut hole selects the hole~~ — **fixed** (`COMPOUND_SHAPES.md`'s "Picker"):
  `Picker.topmost_face` now skips a cutting hole face and passes a click inside a face's cutting hole
  through to whatever shows there, like `SvgPicker._node_contains` does for an SVG node. A hole face is
  still reachable from its Layers-panel row and in Vertex/Edge mode; a RECOLORED (non-cutting) hole is
  an ordinary pickable face again.
