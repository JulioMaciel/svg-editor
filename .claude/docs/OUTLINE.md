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

## The selection silhouette — `OutlineSilhouette`

A ONE-SHOT outline of an explicit set of shapes (`OutlineSource.of_faces`): the generated silhouette — the art grown by
the recipe's rings — minted as ordinary solid shapes **directly behind the backmost shape** (`FaceStore.place_behind`,
exactly where a layer's border sits at the back of its layer, so the art paints over the rim and only the rim shows).
Nothing is remembered on any layer: no flag, no recipe, no "Update" — they are just shapes (named `outline`,
`outline_ring_2`, …, deduped per layer). One pure `OutlineSilhouette.plan` (= `LayerBorder.plan_source` plus `host` /
`anchor`) drives ghost AND commit; the shell refuses BEFORE `begin_change()`. Known limit: shapes of OTHER layers that
paint between the anchor and the higher selected art can cover part of the rim.

## Expand to Shapes — `OutlineExpand`

The Outline section's **Expand to Shapes** turns a live OUTSIDE outline (a face stroke) into an ordinary solid shape
behind its parent and clears the stroke — what the retired Border was used for by hand (a rim you can then edit vertex by
vertex), one click from a live outline. A thin wrapper over the silhouette generator:

- **Outside only.** An Outside band IS the shape grown by the width minus the shape, so a solid grown shape behind the
  parent looks identical when both are opaque. An Inside or Center band lies over the shape itself and cannot be replaced
  by something behind it: refused with the reason (a band-piece Expand is in TODO.md).
- Legal = stroked, `OUTSIDE`, a real loop, visible, `instance_of == -1`, not `component_master` (its stroke propagates to
  every instance — clearing it would strip them all), not on a Component INSTANCE layer, not a Layer Border shape
  (`OutlineExpand.targets` / `refusal` — ONE predicate for the button's enablement/tooltip and the op).
- One job per **stroke group** (`CompoundStroke`'s grouping: a compound's members sharing one identical stroke are
  stroked as their union, so the silhouette follows the union too — no slit at the cut; selecting one part expands the
  group). Per job the recipe is exactly the stroke's: one ring of `stroke_width * px_per_cell` px, the stroke's colour and
  corner style, `gap_fill = KEEP` (`RegionBool.grow`'s plain Minkowski semantics), nothing merged or dropped, and the
  art's own strokes / Lines NOT wrapped (the band would be grown twice); planned with `clamp = false` (the recipe's
  0.25–32 px clamp must not alter an exact width).
- `plan` plans every job BEFORE `begin_change()`; a job that cannot run is skipped and named in the status line; the rest
  apply as ONE undo step and the new shapes are selected. A see-through shape or outline is flagged on the status line (the
  outline now shows behind it). Log `[stroke] expand shapes=N out=M`.
- Fidelity: curves within the fit tolerance (`clamp(0.1 w, 0.001, 0.05)` cells), anchors on 0.01; an opaque band over an
  opaque parent looks identical.
