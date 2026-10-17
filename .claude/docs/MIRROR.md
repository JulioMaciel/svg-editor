# Mirror Shape

The grid toolbar's Mirror Shape button opens a 4-direction popup (`DirectionPickerPopup`). Picking a
direction replaces one side of the selection with the mirror image of the other. It works in Shape,
Face and Layer mode, and the four `MIRROR_SHAPE_*` shortcuts do the same thing without the popup.
Hovering a direction previews the result on the canvas first.

Code: `features/shape_mirror.gd` (`ShapeMirror`, pure), `main/controllers/shape_ops_controller.gd`
(`mirror`, `on_mirror_hovered`, `_mirror_summary`),
`ui/direction_picker_popup.gd` (`dir_hovered`), `ui/canvas_view.gd` (`set_ghost_axis`). Tests:
`tests/unit/shape_mirror_test.gd`. Timing on the real store: `tools/bench_mirror.gd`.

It replaced `TopologyOps.mirror_shape` (2026-09-26). That op always mirrored about the selection's
bbox midline, looked mirrored points up document-wide with `VertexStore.find_at`, and ignored any
face lying wholly on one side. The bug list it left behind is the reason for most of the rules below.

## The axis (`ShapeMirror.axis_for`)

The axis comes from the eligible selection's vertices. `c` is the coordinate across the axis and `u` the one along it. Checks run in order:

1. **CUT: complete a half.** This applies when the replace-facing extreme (max x for Left→Right) has
   straight edges lying on it spanning at least half the shape's height, AND the shape is not
   already symmetric about its middle (asymmetry > `SYM_TOL`, 10% of the width). The axis is that
   flat side. A half-disc or half-heart drawn up to a straight cut becomes the whole shape.
2. **APEX.** The centre of the top-most vertices (a flat top counts as its midpoint) and of the
   bottom-most ones agree within 0.05 and lie strictly inside the shape. The axis runs through
   them. This is the usual case: a creature body with its nose and tail on the centreline. The
   apexes win over the bbox, which a lopsided replace side drags over (the old behaviour's main
   failure).
3. **BEST_FIT.** Otherwise, the candidate among {bbox middle, top apex, bottom apex} the shape is
   most symmetric about.

"Asymmetry" is the mean distance from each reflected boundary sample to the nearest original sample
(≤ 400 samples, curves sampled, spatial hash), as a share of the width. A rectangle is symmetric
about its middle, so it is never "completed" across a flat side: Mirror leaves it unchanged.

Refusals are checked before `begin_change()`, so a refusal pushes no undo step:
- nothing eligible;
- zero width (Left/Right) or zero height (Top/Bottom);
- nothing strictly on the keep side.

## What happens to each part (`MirrorBuild.run`, `features/mirror_build.gd`)

Every vertex is KEEP, REPLACE or ON_AXIS (within `EPS` = 0.005, `COINCIDENT_EPS`). Each face loop
and Line chain is then planned on its untouched geometry:

- **Splice.** One run of KEEP vertices between two boundary points. The new loop is the kept run
  plus its mirror image, and everything else is dropped. A boundary point is one of:
  - an ON_AXIS vertex;
  - a **bridge**: the KEEP end's side runs to a REPLACE vertex already at its image, like a
    rectangle's top side. It is kept and made symmetric: a QUAD control is pulled onto the axis, and
    a CUBIC's far slot becomes the near slot reflected.
  - a side to **split**. It is cut exactly where it crosses the axis (nearest the keep end, via
    sampling plus bisection), and the new ON_AXIS vertex closes the loop. The kept half is the exact
    de Casteljau sub-curve (`VertexEdgeOps.split_edge_exact`, which threads faces AND Lines). The new
    vertex sits exactly on the axis, unsnapped. Like Subtract's junctions it is a curve crossing,
    one of the documented exceptions to the 0.1 grid.
- **Touching the axis only** (KEEP + ON_AXIS, nothing across). If a replace-side part overlaps its
  image, the part is **paired** (a Split's halves, a compound's pieces cut around a hole). Otherwise
  it is **extended** across the axis, which is the CUT case.
- **Whole-keep.** The part is paired with the replace-side part its mirrored bbox overlaps most
  (greedy by IoU, across layers), or **copied** as a new face when none overlaps.
  - A paired part keeps its id, name, tags, layer, paint, outline, `part_of` and z-slot. Only its
    outline is rewritten.
  - A copy takes the source's paint, outline and pattern, and its gradient axis is reflected. It
    joins the source's compound as a part. Standing alone, it instead takes the opposite side tag
    (or directional name, `opposite_directional_name`), deduped. It sits right behind its source.
- **Whole-replace.** Paired, or deleted through `TopologyOps.delete_parts` (compound primary
  handover).
- **Crosses the axis more than twice** (two or more KEEP runs). Left exactly as it was, since
  nothing is split before the plan is known, and counted in `skipped_complex`.
- **Standalone edges.** A keep one is mirrored, a replace one dropped, a crossing one split first.

Faces left alone and counted in `skipped_ineligible`:
- Shape Component masters and instances;
- anything in a Layer Component tree (their ids are mapped by the instances);
- locked layers.

One lying wholly on the replace side is a **blocker**: an unpaired keep part whose image
lands on it is neither copied nor extended. Its mirror already exists some other way, e.g. a locked
counterpart. A blocker spanning the axis (a locked body under the eyes) blocks nothing.

## Images are minted per id, never looked up by position

`image(k)` gives each KEEP vertex one image vertex, shared by every face using it, so the kept side's
id-sharing structure carries over.
- It reuses only a REPLACE-side vertex of the selection itself, within EPS of the image, that nothing
  outside the selection uses. That keeps ids stable, so mirroring an already-symmetric shape
  changes nothing.
- Otherwise it mints a vertex. The old document-wide `find_at` welded a mirrored corner onto
  whatever unrelated shape sat there.
- A whole-part copy's ON_AXIS vertex gets a **twin** only when every face and Line using it is itself
  being copied. Two parts meeting at the axis (Split halves, compound pieces) must share no vertex id
  (`.claude/docs/COMPOUND_SHAPES.md`). The twin reuses the paired part's own vertex there.
- An image takes its source's explicit vertex colour, or has any colour cleared.

## Curves

`_copy_mirrored_curve` writes a source side's curve, reflected, onto its image side. A CUBIC slot
(and its extra force handles) lands on the image of the endpoint it is anchored at, whichever way
either edge is stored. The old op dropped the extras and never swapped slots on a reversed edge. A
QUAD's chord-midpoint offset needs no orientation. A straight source straightens the destination.


## Preview

`ShapeMirror.preview` clones the document (`snapshot()` with the reference stripped, FitCanvas's
idiom), runs `mirror` on the clone, and returns a `set_shape_ghost_in_place` payload plus the axis
segment. It is the same function on the same input, so the preview is the commit.
- A copied face has no id in the real document, so its ring is concatenated into its source's slot.
- The shell arms it on `dir_hovered(dir)`. It never steals a ghost another panel (Subtract, Simplify,
  Fit) owns, and it hides the selection outline while shown.
- It clears on `dir_hovered(-1)`. The popup emits that on leaving a button, on closing, and before
  `dir_chosen`.
- One plan per direction per popup session (`ShapeOpsController._mirror_preview_cache`).

Measured 2026-09-26 (`tools/bench_mirror.gd`): biggest single shape 142 ms, whole asset (the
Layer-mode worst case) 210 ms on maga4_copy_grid. Most of it is the clone.

## Holes (2026-10-10)

A holed face (`FaceData.holes`, `HOLES.md`) is mirrored ring by ring. Every ring's vertices and sides are in the scope, so the
split / pool / cleanup see them, and the symmetry samples include the hole rings. `_plan_face` plans the outer ring; only when
that is a SPLICE do the holes get plans of their own (`"holes"`, each with its `"slot"`):

| Hole | Result |
|---|---|
| wholly on the keep side | kept, PLUS its image appended as one more hole (`_image_sequence`; an already-symmetric shape reuses the replace-side hole's vertex ids, so nothing is minted) |
| wholly on the replace side | dropped -- the keep side's image stands in for it (its sides are cleaned up like any unwalked edge) |
| across the axis | spliced like the outer (`_spliced_ring`: kept run + image, the brackets split exactly on the axis) |
| touching the axis at a point, crossing it more than twice, or unplannable | the WHOLE face is COMPLEX: skipped, untouched |

A face copied or paired whole images every ring (`_copy_face`, `_rewrite_paired_face`: the paired part's own holes are replaced by the
image of the keep part's); a face deleted whole needs no hole plans. `_emit_sides` connects every ring; `self_crossing` counts a touched
face whose rings stop being simple or leave each other (`HoleFit.rings_fit`); the ghost fills with `FillTriangulator.holed`.

## Known gaps

- An edge whose endpoints are both on the keep side but whose bow crosses the axis is not split. Its
  image overlaps it (reported as `self_crossing` when the loop stops being simple).
- A face crossing the axis more than twice is skipped rather than clipped. That would need
  Clipper plus an exact rebuild, the `ShapeSubtract` machinery.
- Pairing is by bbox overlap only. A replace-side part that overlaps the image of the wrong keep part
  more than its own gets paired with it.
- A mirror of an already-symmetric shape still pushes an (identical) undo step.

## Standing decision (moved from CLAUDE.md, 2026-09-26)

The full text CLAUDE.md carried before it was condensed; CLAUDE.md now keeps a one-to-three-line
invariant pointing here.

**Mirror Shape picks its own axis and mirrors whole parts; images are minted per vertex ID, never
looked up by position.** `ShapeMirror` (`features/shape_mirror.gd`, pure) replaced
`TopologyOps.mirror_shape`, which always used the bbox midline (a lopsided replace side dragged it
over, a half-drawn shape got garbled), looked images up with the document-wide `VertexStore.find_at`
(welding a mirrored corner onto whatever unrelated shape sat there), dropped CUBIC extras/slot
orientation, collapsed a face touching the axis to a 2-vertex loop, ignored parts wholly on one side,
and pruned Line chain vertices (`_prune_if_orphaned` now checks `doc.lines` too). The axis is CUT
(complete a half across its flat side, only when the shape is not already symmetric), else APEX
(agreeing top/bottom apexes), else BEST_FIT (reflected-sample symmetry). A face is SPLICED around one
KEEP run, a whole part PAIRED with the replace-side part its image overlaps (which keeps its id, name
and paint) or COPIED, an unpaired replace part deleted, a part only touching the axis paired if its
counterpart exists else extended. A crossing side is split EXACTLY on the axis (only for a face that is
actually spliced — a skipped face is left untouched), a side already ending at its own image is a
BRIDGE made symmetric instead (a rectangle keeps 4 vertices). Two parts meeting at the axis get twin
vertices, never a shared id. Shape, Face and Layer mode; refusal checked before `begin_change()`; the
hover preview is `mirror` run on a scratch clone (FitCanvas's idiom), so preview == commit. Full
detail in `.claude/docs/MIRROR.md`.

**A holed face is mirrored ring by ring** (2026-10-10): holes on the keep side are kept and imaged, on the replace side dropped, across the axis spliced; one that cannot be planned makes the face COMPLEX (skipped untouched). See "Holes".
