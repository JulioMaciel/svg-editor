# Holes — a hole is a ring on the face (grid) / a subpath (SVG)

Per-feature deep-dive doc (see `../../CLAUDE.md`'s "Knowledge base" — **read on demand**, via `grep -n "^#"` then
the section you need).

**Status (2026-10-10, in progress).** Rings, cascades and refusals (Phase 1) and drawing / picking / the bake feed /
outline bands (Phase 2) are in. Make/Release Hole, the SVG→grid / Subtract / Layer Outline producers and Simplify follow, in that order
(`COMPOUND_SHAPES.md` "Holes become pieces" stays true for the producers until they switch).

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

## Refusals — `TopologyOps.holed_refusal(doc, fid)`

One shared predicate ("has holes -- release them first") for every op that cannot keep a face's holes:
Bridge, Grow, Split (`split_candidate_face`), Open Path (`open_face_candidate`), Mirror (`_face_eligible`),
Shape Component masters (`can_become_shape_component`), CompoundMerge (`_mergeable_face`), and Simplify
(`ShapeSimplify._is_target`) until it works per ring. Kept beside `plain_shape_refusal`, not inside it: Make
Hole's encloser may already be holed. Hull stays outer-only (a hull fills holes by definition).

## Cascades (Phase 1)

| Op | Rule |
|---|---|
| `boundary_edge_ids`, `faces_along_edge`, `_edge_owned_by_any_face`, `face_owning_edge` | walk `rings()` — hole edges belong to their face (so `edge_visible`, `delete_shape`, hide, move-to-layer work unchanged) |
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
| `OutlineContent._collect_face` | the region carries the holes (`RegionBool.make(outer, holes)`) |
| `SnapRepair.draws` | every hole ring must draw too; a broken hole is reported by the audit, not repaired (v1) |
| `GridFilter.stats` | area is net of the holes, anchors count every ring |

`FaceBoundarySampler.hole_polygons(doc, f, flatness)` samples the hole rings like `face_polygon`;
`FaceBoundarySampler.ring_sides(doc, ring)` is `face_sides` for any ring.

## Draw, pick, bake, outline (Phase 2)

- **Fill**: `FillTriangulator.holed(outer, holes)` -- bridge (`SvgFlatten.bridged_polygon`) + ear clip, then
  `carved_pieces`; NEVER `planarized` (a self-union collapses the bridge channels and refills the holes). Its
  `rings` are the outer plus every hole, so hover / selection outlines never trace the bridge slit.
  `CanvasView._face_entry` and `FlatArt.push_fill` (thumbnails, the Fit ghost) both go through it.
- **Linear gradient** on a holed face clips each cached triangle (`_draw_linear_gradient_fill(…, tris)`) -- clipping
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

## Standing decision

- A hole is a RING on the face (`FaceData.holes`), never a linked face. Role from the slot, never the winding
  (the SVG kind excepted: under NONZERO the winding is the role).
- Written only through `FaceStore.set_loop` / `set_holes` / `set_ring`; read through `rings()` whenever the answer
  depends on every boundary. Outer-only readers (bbox, origin, box select) stay on `loop`.
- Any op that cannot keep holes refuses through `TopologyOps.holed_refusal` -- never silently drops them.
- No data migration: existing `part_of` compounds stay valid; producers switch to holes phase by phase.
