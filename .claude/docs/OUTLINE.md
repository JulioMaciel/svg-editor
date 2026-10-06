# Outline — one feature for "a rim around art"

Per-feature deep-dive doc. **Read it before touching the Outline section, `OutlineSource`, `OutlineMint`,
`OutlineSilhouette` or Expand to Shapes.** The two halves keep their own docs: `STROKES.md` (the live stroke — a
face PROPERTY) and `LAYER_BORDERS.md` (the generated Layer Border).

## Why it exists

Three features used to paint "a rim around art" and overlapped: the face **Stroke**, the per-shape **Border**
(a derived live-linked face one cell out, `border_of`) and the **Layer Border** (a generated silhouette of a layer).
The Outline merge (2026-10-06, user-approved) kept the best of each:

| | What it is now |
|---|---|
| **Stroke** (Outline, Shape scope) | live, a face property, `FaceStroke.resolve`; width in **export pixels**; true round corners |
| per-shape **Border** | **retired** into the live stroke (Add Outline = an OUTSIDE band); a one-time migration turned the 11 stored ones into ordinary shapes |
| **Layer Border** (Outline, Layer scope) | generated, `LayerBorder.plan` / `apply`; its settings page is today's dock page, reached from the Outline's Layer block |

## One pipeline, several sources

Everything generated goes through the same four steps, so a preview, a commit and a refusal cannot drift:

1. **`OutlineSource`** (`features/outline_source.gd`) — what is wrapped: `of_layer(id)` (a layer family, the recipe's
   source toggles deciding what counts) or `of_faces(doc, face_ids, line_ids, whole_shapes)` (an explicit set, held
   back to front by `TopologyOps.paint_rank`, the backmost as the `anchor`; hidden / degenerate / Layer-Border faces
   dropped; the per-shape exclusion ignored — an explicit selection is an explicit request). It only dispatches;
   what counts as art stays in `LayerBorderContent` (`is_art_face`, `is_content_face`, `collect`, `collect_faces`).
2. **`LayerBorder.plan_source(doc, source, recipe, clamp)`** — pure: the union of the art, the recipe's merge and
   minimum-piece reshapes, then each ring grown, gap-filtered, split into hole-free pieces and refit
   (`plan_regions`). `LayerBorder.plan(doc, layer, recipe)` is its one-line layer entry. `clamp = false` skips the
   recipe's `normalized()` (Expand needs exact widths; the recipe clamps 0.25–32 px).
3. **`OutlineMint.mint_ring`** (`features/outline_mint.gd`) — mints one ring's regions as shapes on fresh vertices
   (a compound per gap-split piece, names deduped). Flagging (`layer_border`, `layer_border_ring`), stacking and
   what is deleted first are the caller's: `LayerBorder.apply` (back of the layer) and `OutlineSilhouette.apply`
   (directly behind the anchor).
4. The ghost / commit: one `plan` drives both.

The generator works below the 0.1 grid — every ring snaps to 0.01 cells (`LayerBorder.SNAP_PER_CELL`); see
`MOVE_LANDING.md` for the standing exception.

## Width in pixels

A face's `stroke_width` stays **grid cells** (`scale_whole_document` keeps a stroke's export-px width invariant), but
the Outline section's width spin shows and takes **export pixels** (`OutlinePanel.set_px_per_cell`; the signals still
emit cells). The sticky defaults (`ToolContext.stroke_default_width_px` / `line_default_width_px`, factory 5 px, the
Layer Border's own default) are pixels too, converted at use by `ToolContext.px_to_cells`. Details in `STROKES.md`.

## True round corners

`FaceStroke` refines a ROUND join's arcs (`FaceStroke._detail`, the Layer Border's own fit-tolerance rule at its
default Smoothness, through `RegionBool.offset_polygon` / `offset_polyline`), so a thin round-cornered outline is a
true arc instead of Clipper's one-segment chamfer. MITER and BEVEL are byte-identical to the plain call.
`AtlasManifest.VERSION` is 14 for it. Details in `STROKES.md` "True round corners".
