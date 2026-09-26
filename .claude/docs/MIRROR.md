# Mirror Shape

The grid toolbar's Mirror Shape button opens a 4-direction popup (`DirectionPickerPopup`). Picking a
direction replaces one side of the selection with the mirror image of the other. It works in Shape,
Face and Layer mode, and the four `MIRROR_SHAPE_*` shortcuts do the same thing without the popup.
Hovering a direction previews the result on the canvas first.

Code: `features/shape_mirror.gd` (`ShapeMirror`, pure), `main/editor_shell.gd`
(`_on_mirror_shape_requested`, `_on_mirror_shape_hovered`, `_mirror_summary`),
`ui/direction_picker_popup.gd` (`dir_hovered`), `ui/canvas_view.gd` (`set_ghost_axis`). Tests:
`tests/unit/shape_mirror_test.gd`. Timing on the real store: `tools/bench_mirror.gd`.

It replaced `TopologyOps.mirror_shape` (2026-09-26). That op always mirrored about the selection's
bbox midline, looked mirrored points up document-wide with `VertexStore.find_at`, and ignored any
face lying wholly on one side. The bug list it left behind is the reason for most of the rules below.

## The axis (`ShapeMirror.axis_for`)

The axis comes from the eligible selection's vertices. Borders are excluded, since they are rebuilt,
not mirrored. `c` is the coordinate across the axis and `u` the one along it. Checks run in order:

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

## What happens to each part (`_Mirror.run`)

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
    de Casteljau sub-curve (`TopologyOps.split_edge_exact`, which threads faces AND Lines). The new
    vertex sits exactly on the axis, unsnapped. Like Subtract's junctions it is a curve crossing,
    one of the documented exceptions to the 0.1 grid.
- **Touching the axis only** (KEEP + ON_AXIS, nothing across). If a replace-side part overlaps its
  image, the part is **paired** (a Split's halves, a compound's pieces cut around a hole). Otherwise
  it is **extended** across the axis, which is the CUT case.
- **Whole-keep.** The part is paired with the replace-side part its mirrored bbox overlaps most
  (greedy by IoU, across layers), or **copied** as a new face when none overlaps.
  - A paired part keeps its id, name, tags, layer, paint, stroke, `part_of` and z-slot. Only its
    outline is rewritten.
  - A copy takes the source's paint, stroke and pattern, and its gradient axis is reflected. It
    joins the source's compound as a part. Standing alone, it instead takes the opposite side tag
    (or directional name, `opposite_directional_name`), deduped. It sits right behind its source.
    A bordered source gives its copy a Border too.
- **Whole-replace.** Paired, or deleted through `TopologyOps.delete_outlines` (compound primary
  handover, Border rides along).
- **Crosses the axis more than twice** (two or more KEEP runs). Left exactly as it was, since
  nothing is split before the plan is known, and counted in `skipped_complex`.
- **Standalone edges.** A keep one is mirrored, a replace one dropped, a crossing one split first.

Faces left alone and counted in `skipped_ineligible`:
- Borders;
- Shape Component masters and instances;
- anything in a Layer Component tree (their ids are mapped by the instances);
- locked layers.

A non-Border one lying wholly on the replace side is a **blocker**: an unpaired keep part whose image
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

## Borders

A rewritten face whose loop changed size gets its Border rebuilt: deleted, then `add_border`, keeping
the Border's own fill, `border_width` and hidden flag. Otherwise `resync_borders` would skip the size
mismatch and freeze it.

## Preview

`ShapeMirror.preview` clones the document (`snapshot()` with the reference stripped, FitCanvas's
idiom), runs `mirror` on the clone, and returns a `set_shape_ghost_in_place` payload plus the axis
segment. It is the same function on the same input, so the preview is the commit.
- A copied face has no id in the real document, so its ring is concatenated into its source's slot.
- The shell arms it on `dir_hovered(dir)`. It never steals a ghost another panel (Subtract, Simplify,
  Fit) owns, and it hides the selection outline while shown.
- It clears on `dir_hovered(-1)`. The popup emits that on leaving a button, on closing, and before
  `dir_chosen`.
- One plan per direction per popup session (`_mirror_preview_cache`).

Measured 2026-09-26 (`tools/bench_mirror.gd`): biggest single shape 142 ms, whole asset (the
Layer-mode worst case) 210 ms on maga4_copy_grid. Most of it is the clone.

## Known gaps

- An edge whose endpoints are both on the keep side but whose bow crosses the axis is not split. Its
  image overlaps it (reported as `self_crossing` when the loop stops being simple).
- A face crossing the axis more than twice is skipped rather than clipped. That would need
  Clipper plus an exact rebuild, the `ShapeSubtract` machinery.
- Pairing is by bbox overlap only. A replace-side part that overlaps the image of the wrong keep part
  more than its own gets paired with it.
- A mirror of an already-symmetric shape still pushes an (identical) undo step.
