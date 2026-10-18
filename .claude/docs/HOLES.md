# Holes — a hole is a ring on the face (grid) / a subpath (SVG)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — **read on demand**, via `grep -n "^#"` then
the section you need).

**Status (2026-10-10, all six phases in).** Rings, cascades and refusals (Phase 1), drawing / picking / the bake feed /
outline bands (Phase 2), Make / Release Hole on both kinds with their UI (Phase 3), SvgToGrid (Phase 4) and the
Subtract / Layer Outline producers (Phase 5: an enclosed cutter and a kept gap are hole rings; `split_holes`,
`ExactSplit` and the cut sources are deleted) and Simplify per ring (Phase 6: both rings shrink, `ShapeSimplify`'s `"slot"`) are in.
Bridge carries holes, Split hands each to its half and Grow unions holed shapes, making a hole of an enclosed gap, and Mirror images every ring (2026-10-10). Deferred (`TODO.md`): Bridge joining an island to a hole's rim; `CompoundMerge` folding an old compound into a holed face.

## What it is

A grid face is ONE shape with an OUTER ring (`FaceData.loop`) and any number of HOLE rings (`FaceData.holes:
Array[PackedInt32Array]`, vertex ids). A hole is a real cutout through that shape's own paint — not a second
transparent face (the removed `hole_of` design, commit 31f5d43: every cascade, "cutting" predicate, bridged fill
and panel row existed only for it). Hole edges are ordinary edges, so Vertex/Edge/Curve editing, delete, hide,
move, duplicate and copy/paste reach them through the one face.

- `FaceData.rings()` — the outer first, then the holes. THE walker for any answer that depends on every
  boundary (edge ownership, vertex sets, floods, hit tests). `has_holes()`; `has_vertex` checks every ring.
- A ring's ROLE comes from its slot, never from its winding (every geometry consumer reorients by slot:
  `RegionBool.keyhole`/`classify`, `PolygonSdf.seam_masks`). Make/Release reuse rings verbatim, so they are exact
  inverses; `flip_shape` reverses every ring. The SVG kind is the exception: under NONZERO the role IS the winding.
- JSON: a sparse `"holes"` key (array of vertex-id arrays), written only when non-empty — no `FORMAT_VERSION` bump.
- **Writers**: only `FaceStore.set_loop` / `set_holes` / `set_ring(id, k, ring)` (k = 0 is the outer loop) keep the
  vertex index (`using_vertex`/`touches_vertex` see hole vertices). Never write `f.loop` / `f.holes` directly.
  `FaceStore.place_above(id, target)` is `place_behind`'s mirror.

## Refusals — `CompoundOps.holed_refusal(doc, fid)`

One shared predicate ("has holes -- release them first") for every op that cannot keep a face's holes:
Open Path (`open_face_candidate`), Shape Component masters (`can_become_shape_component`) and CompoundMerge (`_mergeable_face`). Simplify,
Bridge, Split, Grow and Mirror are NOT refused: each carries the rings through (`SIMPLIFY.md`, `TOPOLOGY_OPS.md`, `MIRROR.md`). Kept beside `plain_shape_refusal`, not inside it: Make
Hole's encloser may already be holed. Hull stays outer-only (a hull fills holes by definition).

## Cascades (Phase 1)

| Op | Rule |
|---|---|
| `boundary_edge_ids`, `faces_along_edge`, `TopologyQueries.edge_owned_by_any_face`, `face_owning_edge` | walk `rings()` — hole edges belong to their face (so `edge_visible`, `delete_shape`, hide, move-to-layer work unchanged) |
| `shape_component`, `connected_component(_using)`, `layer_component`, `split_disconnected_compound` | vertex sets and floods include hole rings |
| `delete_vertex` | on the OUTER ring: the face goes (as before). On a hole ring only: that hole is dropped, the shape stays |
| `dissolve_vertex`, `merge_vertices` | per ring; a hole left under 3 corners is dropped, an outer under 3 removes the face |
| `insert_vertex_on_edge`, `split_edge_exact` | splice into whichever ring walks the edge (`set_ring`) |
| `flip_shape` | reverses every ring |
| `duplicate_layer`, Duplicate & Scale, `ClipboardOps` copy/paste | copy the hole rings through the vertex map (`"holes"` remapped like `"loop"` in a blob) |
| Duplicate & Scale preview (`_scaled_positions`, INSET) | a hole insets the other way (shrinking the shape grows its holes) |
| `ComponentOps` instance sync | the master's holes are mapped onto the instance (flip reverses them) |
| `OrphanScan` | hole edges count as used |
| `EditTool` drag sets, `EditCommandsController._selected_vertex_set`, `FitCanvas` pins / revert | include hole vertices; box select stays outer-only |
| `ShapeMirror._edge_walked` / `_walked_outside` | walk `rings()`, so a refused holed face's hole edges are never mirrored as loose edges |
| `SeamTwins._positions`, `ShapeHighlight`, `SelectionReport._faces_on_edge` | walk `rings()` |
| `FaceSignature.slots/write` | hole rings follow the outer behind a size marker (a hole-free face writes none) |
| Paste SVG into an open grid asset (`SvgGridPaste`, `SVG_ASSETS.md`) | the pipeline's hole rings ride the `ClipboardOps` blob onto the active layer |
| `OutlineContent._collect_face` | the region carries the holes (`RegionBool.make(outer, holes)`) |
| `SnapRepair.draws` | every hole ring must draw too; a broken hole is reported by the audit, not repaired (v1) |
| `GridFilter.stats` | area is net of the holes, anchors count every ring |

`FaceBoundarySampler.hole_polygons(doc, f, flatness)` samples the hole rings like `face_polygon`;
`FaceBoundarySampler.ring_sides(doc, ring)` is `face_sides` for any ring.

## Draw, pick, bake, outline (Phase 2)

- **Fill**: `FillTriangulator.holed(outer, holes)` -- bridge (`SvgFlatten.bridged_polygon`) + ear clip, then
  `carved_pieces`; NEVER `planarized` (a self-union collapses the bridge channels and refills the holes). Its
  `rings` are the outer plus every hole, so hover / selection outlines never trace the bridge slit.
  `CanvasPolyCache.face_entry` and `FlatArt.push_fill` (thumbnails, the Fit ghost) both go through it.
- **Linear gradient** on a holed face clips each cached triangle (`CanvasFacePainter.linear_gradient_fill(…, tris)`) -- clipping
  the bridged ring itself would degenerate along the channel. Textured / inner-edge / vertex-colour fills bake a
  raster over the OUTER polygon and are drawn through the holed triangles, so the hole stays cut out (the
  inner-edge fade does not see the hole's rim: known gap).
- **Pick**: `Picker._point_in_face` -- inside the outer and in no hole; a click in a hole falls through.
- **Outline**: `FaceOutline.resolve_regions(regions)` (`resolve_many` = hole-free wrapper). The band rims every
  hole; canvas (`_build_outline_entry`), bake (`AtlasBoundarySampler._append_outline`) and `FlatArt.push_face`
  all build `{outer, holes}` regions from their own sampling. `SHAPE_OUTLINES.md`.
- **Bake**: `AtlasBoundarySampler._append_face` feeds `holes[i] = _hole_polygons(...)` (offset like the outer) and
  sets `any_holes`; `PolygonSdf` / `PolygonIndex` / `seam_masks` / `TerrainWrap` already took per-shape holes.
- **Edit scope / selection**: `is_in_edit_scope` and `_face_in_selection` require EVERY ring's vertices; the
  selection highlight walks `rings()` so a selected hole edge lights.

## Make / Release Hole (Phase 3)

Authoring is the same gesture on both kinds: **Make Hole** is one click — each picked shape becomes a hole of the
shape DIRECTLY BENEATH it (paint order, topmost first) that fully encloses it; the encloser is found, never
picked. **Release Hole** is the inverse: each hole becomes a shape of its own right above its former encloser.
One pure `plan_make` drives the gate AND the commit, all-or-nothing; a refusal mutates nothing, pushes no undo
step and reaches the status line (`Make Hole: 'Name' …`).

- **`HoleFit.classify(inner, region)`** (`features/hole_fit.gd`, shared by both kinds): `ENCLOSED` (inside the solid
  part and clear of every ring), `TOUCHES` (runs along a ring), `OVERLAPS_HOLE`, `IN_HOLE` (the shape beneath shows
  nothing there — the search falls through to the shape below it), `OUTSIDE`.
- **Grid** — `FaceHoles` (`features/face_holes.gd`): `plan_make(doc, fids)`, `make` (the inner's vertices and edges
  are REUSED exactly: `move_loop_edges_to_layer`, ring appended with `set_holes`, inner face removed),
  `touched_holes(doc, selection)` (Face / Shape / Layer pick: every hole; Vertex / Edge pick: the ring it sits on),
  `release_refusal`, `release` (a new face per hole: the encloser's layer, fill, gradient, pattern, tint flag,
  name `"<encloser> hole"` deduped, `place_above`). Refused for the inner: not a plain shape (compound member /
  `plain_shape_refusal`), already holed, hidden, sharing a corner with another shape. Refused overall: an inner
  overlapping a hole or running along the rim of the shape beneath, two picks with one encloser overlapping each
  other, an encloser that is itself being made a hole, nothing beneath that encloses.
- **SVG** — `SvgHoles` (`features/svg_holes.gd`), compared in document space (`tree.world_transform`, the
  `draw_list` paint order): `make` appends the picked path's single subpath (moved into the encloser's space) to
  the encloser and removes the picked node; under NONZERO the ring is reversed when `SvgFlatten.ring_nesting`
  would not read it as a hole (`_wound_as_hole`; EVENODD needs nothing). `release` makes a node per top-level hole
  (the hole subpath plus whatever is nested inside it — an island stays that node's own hole, re-wound if NONZERO
  needs it) right above the encloser, copying transform, opacity, fill, fill rule, gradient and tint flag, with no
  stroke. `count(node)` is free for a single-subpath node (the badge). Refused for the inner: a group, raster
  fallback, locked, clipped, no fill, several subpaths (holed: "release them first"), an open path, hidden. A
  locked or clipped encloser is skipped / refused the same way.
- **UI**: toolbar pair (Hole / Release, a half-width row after Split, grid group only), unbound
  `SEL_MAKE_HOLE` / `SEL_RELEASE_HOLE` (also the canvas arrange menu), the Layers panel shape menu (single and
  multi-select; Make Hole greyed with the refusal as its tooltip), the SVG node menu (ids 7 / 8). A hole-count badge
  (solid square with an empty middle) sits on the shape row / tile and the SVG node row; there are no hole rows.
- **Controllers**: `HolesController` (grid; `make_hole`, `release_holes`, `make_hole_for(fids)`,
  `release_holes_for(fids)` for the row menu, whatever the Edit mode) and `SvgTreeController.make_hole(ids)` /
  `release_holes(ids)`. The shell routes the shortcut by document kind (`_make_hole` / `_release_holes`).
- Log: `[hole] make fI -> fE holes=N`, `release fE.. -> fN..`, `make|release refused: <why>`; SVG `[svg-hole] …`
  (`SESSION_LOG.md` "Toolbar coverage").

## Standing decision

- A hole is a RING on the face (`FaceData.holes`), never a linked face. Role from the slot, never the winding
  (the SVG kind excepted: under NONZERO the winding is the role).
- Written only through `FaceStore.set_loop` / `set_holes` / `set_ring`; read through `rings()` whenever the answer
  depends on every boundary. Outer-only readers (bbox, origin, box select) stay on `loop`.
- Any op that cannot keep holes refuses through `CompoundOps.holed_refusal` -- never silently drops them.
- No data migration: existing `part_of` compounds stay valid; producers switch to holes phase by phase.
- Make Hole finds its encloser (the shape beneath that fully encloses the pick); it is never picked, and a pick with no
  legal encloser is refused with the reason. Make and Release are exact inverses on both kinds.
- Simplify works per ring (`ShapeSimplify` entries carry a `"slot"`, `set_ring` writes them); a hole that would leave the
  simplified outer, or cross another hole, drops that ring's entry (`_keep_rings_valid`). `SIMPLIFY.md`
- Bridge carries holes: both shapes' hole rings end on the keeper (`set_holes`, ids and curves untouched; the absorbed
  shape's hole edges move to the keeper's layer). Corners stay on the outer rings. `HoleFit.rings_fit` / `outside_area` are the
  shared "do these rings still describe a region" tests.
- Split hands every hole ring to the half it lies on (`VertexEdgeOps.split_hole_sides`); a chord that crosses or touches a hole is
  refused, never cuts through. `TOPOLOGY_OPS.md` "Split".
- Grow walks every ring (outer the keeper's way, holes the other way, by slot); the sides left close into cycles: the one winding like
  the keeper is the outline, the rest are holes (`plan.holes`), so a union around a gap is a holed shape, not a refusal. A hole that is
  still exactly a stored ring keeps that ring. `TOPOLOGY_OPS.md` "Grow".
- Mirror works per ring (`ShapeMirror._plan_face`): keep-side holes are kept and imaged, replace-side holes dropped, axis-crossing holes spliced; an unplannable hole makes the face COMPLEX (skipped). `MIRROR.md` "Holes".
